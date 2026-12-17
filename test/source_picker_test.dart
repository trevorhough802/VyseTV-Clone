import 'package:cinevora/core/router.dart';
import 'package:cinevora/features/sources/source_picker.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/models.dart';
import 'package:cinevora/sources/source_aggregator.dart';
import 'package:cinevora/sources/source_prefs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' as app;

/// Fixed results, ranked with the live preferences like the real notifier.
class FakeSources extends SourcesNotifier {
  FakeSources(super.request);

  static final fixtures = [
    StreamSource(
      provider: 'Torrentio',
      title: 'Movie 2160p DV Remux',
      infoHash: 'a',
      cached: true,
      sizeBytes: 58 << 30,
    ),
    StreamSource(
      provider: 'Torrentio',
      title: 'Movie 1080p WEB-DL HDR',
      infoHash: 'b',
      cached: true,
      sizeBytes: 6 << 30,
    ),
    StreamSource(
      provider: 'Torrentio',
      title: 'Movie 720p WEB',
      infoHash: 'c',
      cached: true,
      sizeBytes: 2 << 30,
    ),
    StreamSource(
      provider: 'Torrentio',
      title: 'Movie 2025 HDCAM',
      infoHash: 'd',
      cached: true,
      sizeBytes: 1 << 30,
    ),
  ];

  @override
  SourcesState build() {
    final r = rankSources(fixtures, ref.watch(sourcePrefsProvider));
    return SourcesState(
      sources: r.visible,
      hidden: r.hidden,
      providers: const {
        'Torrentio': ProviderStatus(ProviderState.done, count: 4),
      },
    );
  }
}

const movie = MediaItem(
  id: 'tmdb:9',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt9',
);

Future<void> openPicker(
  WidgetTester tester, {
  Size size = const Size(1440, 900),
  bool autoPlay = false,
}) async {
  await app.pumpApp(
    tester,
    size,
    overrides: [sourcesProvider.overrideWith2(FakeSources.new)],
  );
  appRouter.go('/home');
  await app.settle(tester);
  final context = tester.element(find.byType(Scaffold).first);
  showSourcePicker(
    context,
    const StreamRequest(item: movie),
    autoPlay: autoPlay,
  );
  await app.settle(tester);
}

void main() {
  testWidgets('preferences hide sources behind a footer', (tester) async {
    await openPicker(tester);
    // Tests run as Android: CAM and files over the 15 GB phone default
    // are hidden.
    expect(find.text('Movie 2025 HDCAM'), findsNothing);
    expect(find.text('Movie 2160p DV Remux'), findsNothing);
    expect(find.text('2 hidden by your preferences'), findsOneWidget);
    expect(find.text('BEST MATCH'), findsOneWidget);

    await tester.tap(find.text('Show'));
    await app.settle(tester);
    expect(find.text('Movie 2025 HDCAM'), findsOneWidget);
    expect(find.textContaining('Hidden: CAM/TS'), findsOneWidget);
    expect(find.textContaining('Hidden: Over 15 GB'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await app.settle(tester);
  });

  testWidgets('changing preferences re-ranks the open list', (tester) async {
    await openPicker(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Sources')),
    );
    container.read(sourcePrefsProvider.notifier)
      ..setQuality(PreferredQuality.fhd)
      ..setMaxSizeGb(0);
    await app.settle(tester);
    expect(find.text('1 hidden by your preferences'), findsOneWidget);
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    // Closest to 1080p first, then higher, then lower.
    expect(y('Movie 1080p WEB-DL HDR'), lessThan(y('Movie 2160p DV Remux')));
    expect(y('Movie 2160p DV Remux'), lessThan(y('Movie 720p WEB')));

    await tester.pumpWidget(const SizedBox());
    await app.settle(tester);
  });

  testWidgets('filters that match nothing offer to clear them', (tester) async {
    await openPicker(tester);
    // The only 4K stream is hidden by the phone size limit.
    await tester.tap(find.text('4K'));
    await app.settle(tester);
    expect(find.text('None of the 4 streams match these filters.'), findsOne);

    await tester.tap(find.text('Clear filters'));
    await app.settle(tester);
    expect(find.text('Movie 1080p WEB-DL HDR'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await app.settle(tester);
  });

  testWidgets('a key press cancels up next auto-play', (tester) async {
    await openPicker(tester, autoPlay: true);
    expect(find.text('Up next: playing the best instant source'), findsOne);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.text('Up next: playing the best instant source'), findsNothing);

    // The 12 second auto-pick timer must be gone too.
    await tester.pump(const Duration(seconds: 13));
    expect(find.text('Sources'), findsOneWidget);
    expect(find.textContaining('Could not open'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await app.settle(tester);
  });

  testWidgets('close button has a tooltip', (tester) async {
    await openPicker(tester);
    expect(
      find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Close sources',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await app.settle(tester);
  });
}
