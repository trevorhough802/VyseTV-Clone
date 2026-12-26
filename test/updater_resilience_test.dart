import 'dart:io';

import 'package:cinevora/core/updater.dart';
import 'package:cinevora/widgets/update_banner.dart';
import 'package:dio/dio.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _info = UpdateInfo(
  tag: 'v1.0.0-build.42',
  build: 42,
  pageUrl: 'https://example.com/release',
  assetName: 'Cinevora-Setup.exe',
  assetUrl: 'https://example.com/Cinevora-Setup.exe',
);

class _FakeUpdater extends UpdaterNotifier {
  _FakeUpdater(this.initial);
  final UpdateState initial;
  final installs = <UpdateInfo>[];

  @override
  UpdateState build() => initial;

  @override
  Future<void> checkOnLaunch({required bool auto}) async {}

  @override
  Future<void> install(UpdateInfo info) async => installs.add(info);
}

DioException _http(int code) {
  final req = RequestOptions(path: '/releases/latest');
  return DioException(
    requestOptions: req,
    response: Response(requestOptions: req, statusCode: code),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  group('describeUpdateError', () {
    test('explains GitHub rate limits instead of dumping the exception', () {
      expect(describeUpdateError(_http(403)), contains('limiting'));
      expect(describeUpdateError(_http(429)), contains('limiting'));
    });

    test('names offline, timeouts and stalls', () {
      final req = RequestOptions(path: '/');
      expect(
        describeUpdateError(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionError,
          ),
        ),
        'You appear to be offline.',
      );
      expect(
        describeUpdateError(
          DioException(
            requestOptions: req,
            type: DioExceptionType.receiveTimeout,
          ),
        ),
        contains('stalled'),
      );
      expect(
        describeUpdateError(const SocketException('no route')),
        'You appear to be offline.',
      );
      expect(describeUpdateError(_http(502)), contains('502'));
    });

    test('strips the Exception: prefix from other errors', () {
      expect(
        describeUpdateError(Exception('No app in the download')),
        'No app in the download',
      );
    });
  });

  test('download progress only changes in whole percents', () {
    expect(progressPercent(0), 0);
    expect(progressPercent(0.0049), 0);
    expect(progressPercent(0.371), 37);
    expect(progressPercent(0.379), 37);
    expect(progressPercent(1), 100);
    expect(progressPercent(1.2), 100);
    expect(progressPercent(-1), 0);
  });

  testWidgets('a failed update shows the reason and can be retried', (
    tester,
  ) async {
    final fake = _FakeUpdater(
      const UpdateState(
        phase: UpdatePhase.failed,
        info: _info,
        error: 'You appear to be offline.',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updaterProvider.overrideWith(() => fake)],
        child: const MaterialApp(home: Scaffold(body: UpdateBanner())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Update failed'), findsOneWidget);
    expect(find.text('You appear to be offline.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(fake.installs, [_info]);
  });

  testWidgets('download progress is announced to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fake = _FakeUpdater(
      const UpdateState(
        phase: UpdatePhase.downloading,
        info: _info,
        progress: 0.426,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updaterProvider.overrideWith(() => fake)],
        child: const MaterialApp(home: Scaffold(body: UpdateBanner())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Downloading update 42%'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.bySemanticsLabel('Update progress'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the badge bobs only while an update is in progress', (
    tester,
  ) async {
    final fake = _FakeUpdater(const UpdateState(info: _info));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updaterProvider.overrideWith(() => fake)],
        child: const MaterialApp(home: Scaffold(body: UpdateBanner())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final badge = find.ancestor(
      of: find.byIcon(Icons.system_update_alt_rounded),
      matching: find.byType(Animate),
    );
    // Offered, not yet installing: still.
    expect(badge, findsNothing);

    fake.state = const UpdateState(
      phase: UpdatePhase.downloading,
      info: _info,
      progress: 0.1,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(badge, findsOneWidget);

    fake.state = const UpdateState(
      phase: UpdatePhase.failed,
      info: _info,
      error: 'You appear to be offline.',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(badge, findsNothing);
  });
}
