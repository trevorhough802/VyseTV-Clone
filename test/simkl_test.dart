import 'dart:async';
import 'dart:convert';

import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/settings/simkl_section.dart';
import 'package:cinevora/sync/simkl.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records calls and answers from scripted results.
class _FakeApi extends SimklApi {
  _FakeApi() : super('id');

  int refreshes = 0;
  Completer<SimklSession>? refreshGate;
  Object userBody = const {};
  final polls = <Object? Function()>[];
  int pollCount = 0;

  @override
  Future<SimklSession> refresh(SimklSession s) async {
    refreshes++;
    return refreshGate!.future;
  }

  @override
  Future<Response<dynamic>> get(
    String token,
    String path, [
    Map<String, dynamic>? query,
  ]) async => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: userBody,
  );

  @override
  Future<SimklDeviceCode> startDevice() async => const SimklDeviceCode(
    deviceCode: 'dev',
    userCode: 'AB12',
    verificationUri: 'https://simkl.com/pin',
    verificationUriComplete: null,
    expiresIn: Duration(minutes: 10),
    interval: Duration(seconds: 1),
  );

  @override
  Future<SimklSession?> pollDevice(
    String deviceCode, {
    VoidCallback? onSlowDown,
  }) async {
    final next = polls[pollCount.clamp(0, polls.length - 1)];
    pollCount++;
    final r = next();
    if (r is Exception) throw r;
    return r as SimklSession?;
  }
}

SimklSession _session(String token, {Duration expiresIn = Duration.zero}) =>
    SimklSession(
      accessToken: token,
      refreshToken: 'r-$token',
      expiresAt: DateTime.now().add(expiresIn),
    );

Future<(ProviderContainer, _FakeApi)> _container({
  SimklSession? session,
}) async {
  SharedPreferences.setMockInitialValues({
    if (session != null) 'simklSession': jsonEncode(session.toJson()),
  });
  final p = await SharedPreferences.getInstance();
  final api = _FakeApi();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(p),
      simklApiFactoryProvider.overrideWithValue((_) => api),
    ],
  );
  addTearDown(c.dispose);
  return (c, api);
}

void main() {
  test('parallel callers share one token refresh', () async {
    final (c, api) = await _container(session: _session('old'));
    api.refreshGate = Completer();
    final n = c.read(simklProvider.notifier);

    final a = n.token();
    final b = n.token();
    api.refreshGate!.complete(
      _session('new', expiresIn: const Duration(days: 7)),
    );

    expect(await a, 'new');
    expect(await b, 'new');
    expect(api.refreshes, 1);
    expect(c.read(simklProvider)!.accessToken, 'new');
    // A later call uses the fresh token without refreshing again.
    expect(await n.token(), 'new');
    expect(api.refreshes, 1);
  });

  test('a refresh that lands after sign-out does not sign back in', () async {
    final (c, api) = await _container(session: _session('old'));
    api.refreshGate = Completer();
    final n = c.read(simklProvider.notifier);

    final t = n.token();
    n.signOut();
    api.refreshGate!.complete(
      _session('new', expiresIn: const Duration(days: 7)),
    );
    await t;
    expect(c.read(simklProvider), isNull);
    expect(c.read(sharedPrefsProvider).getString('simklSession'), isNull);
  });

  test('account name is read from a text/plain JSON body', () async {
    final (c, api) = await _container();
    api.userBody = '{"user":{"name":"dana"}}';
    await c
        .read(simklProvider.notifier)
        .signedIn(_session('t', expiresIn: const Duration(days: 7)));
    expect(c.read(simklProvider)!.user, 'dana');
  });

  testWidgets('sign-in keeps polling through a brief network error', (
    tester,
  ) async {
    final (c, api) = await _container();
    final signedIn = _session('t', expiresIn: const Duration(days: 7));
    api.polls.addAll([
      () => DioException(requestOptions: RequestOptions()),
      () => null, // authorization_pending
      () => signedIn,
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSimklSignIn(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('AB12'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            w.properties.label == 'Code A B 1 2. Activate to copy',
      ),
      findsOneWidget,
    );

    // 1 s: network error, then 3 s (backed off): pending, then 3 s: approved.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 3));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(api.pollCount, 3);
    expect(c.read(simklProvider)?.accessToken, 't');
    expect(find.text('AB12'), findsNothing);
  });

  testWidgets('a final Simkl error stops polling and offers Try again', (
    tester,
  ) async {
    final (c, api) = await _container();
    api.polls.add(() => SimklException('The code expired. Start again.'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSimklSignIn(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('The code expired. Start again.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(api.pollCount, 1);
    // Close the dialog so no animation is left running.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
