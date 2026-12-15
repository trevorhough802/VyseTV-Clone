// ignore_for_file: invalid_use_of_visible_for_testing_member
// Renders the new-episode tracking screens (Home row, poster badges,
// Library → Coming up) to PNGs for design review (not part of CI).
//   flutter test test_screens --update-goldens
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cinevora/app.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/app_test.dart' as app;

/// Every series has a newest episode that aired yesterday and a few
/// scheduled over the coming weeks.
class _AiringMeta extends app.FakeMetadata {
  @override
  Future<MediaDetails> details(MediaType type, String id) async {
    final base = await super.details(type, id);
    if (type != MediaType.series) return base;
    final n = int.parse(id.substring(2));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final eps = [
      for (var e = 1; e <= 8; e++)
        Episode(
          season: 2,
          episode: e,
          title: [
            'Signal',
            'Undertow',
            'Glass House',
            'The Long Night',
            'Northern Lights',
            'Static',
            'Afterglow',
            'Homecoming',
          ][e - 1],
          airDate: today.add(Duration(days: (e - 4) * 7 + n % 5)),
        ),
    ];
    final aired = airedBounds(eps, now);
    return MediaDetails(
      item: base.item,
      seasons: const [
        SeasonSummary(number: 1, name: 'Season 1', episodeCount: 10),
        SeasonSummary(number: 2, name: 'Season 2', episodeCount: 8),
      ],
      episodes: eps,
      lastAired: aired.last,
      nextAired: aired.next,
    );
  }
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter';
  await load('MaterialIcons', [
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  final fonts = Directory('assets/fonts')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttf'));
  final text = [
    for (final f in fonts)
      if (!f.path.contains('Display')) f.path,
  ];
  await load('Inter', text);
  await load('InterDisplay', [
    for (final f in fonts)
      if (f.path.contains('Display')) f.path,
  ]);
  await load('Roboto', text);
}

final _cache = <String, ui.Image>{};

ui.Image _art(String url) => _cache.putIfAbsent(url, () {
  final h = url.hashCode;
  final poster = url.contains('/p');
  final w = poster ? 400 : 1280;
  final ht = poster ? 600 : 720;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final hue = (h % 360).toDouble();
  c.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), ht.toDouble()),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w.toDouble(), ht.toDouble()),
        [
          HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor(),
          HSLColor.fromAHSL(1, (hue + 50) % 360, 0.55, 0.12).toColor(),
        ],
      ),
  );
  return rec.endRecording().toImageSync(w, ht);
});

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'autoplayTrailers': false});
  final prefs = await SharedPreferences.getInstance();
  final db = await databaseFactoryMemory.openDatabase('eps-${size.width}');
  await tester.runAsync(() async {
    final lib = LibraryStore(db);
    final history = HistoryStore(db);
    for (final i in [7, 11, 12, 13]) {
      final show = app.FakeMetadata.item(i, MediaType.series);
      await lib.add(show);
      await history.save(
        WatchProgress(
          item: show,
          season: 2,
          episode: i == 7 ? 3 : 1,
          position: const Duration(minutes: 44),
          duration: const Duration(minutes: 44),
          updatedAt: DateTime.now().subtract(const Duration(days: 9)),
        ),
      );
    }
    await lib.add(app.FakeMetadata.item(3, MediaType.movie));
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        metadataProvider.overrideWithValue(_AiringMeta()),
        franchiseProvider.overrideWith((ref, d) async => null),
      ],
      child: const CinevoraApp(googleFonts: false),
    ),
  );
}

Future<void> _shot(WidgetTester tester, String name) async {
  // Schedules load through sembast and the fake provider: let real async
  // work run between frames.
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await app.settle(tester);
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('out/$name.png'),
  );
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    NetImage.debugBuilder = (url, fit) => RawImage(image: _art(url), fit: fit);
    AmbientArtwork.debugBuilder = (url) =>
        RawImage(image: _art(url), fit: BoxFit.cover);
  });

  for (final (label, size) in [
    ('desktop', const Size(1440, 900)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('$label new episodes', (tester) async {
      await _pump(tester, size);
      appRouter.go('/home');
      await _shot(tester, '$label-home-new-episodes');
      expect(find.text('New episodes'), findsOneWidget);
      await tester.drag(
        find.byType(CustomScrollView).first,
        Offset(0, -size.height * 0.45),
      );
      await _shot(tester, '$label-home-new-episodes-row');
      appRouter.go('/library');
      await _shot(tester, '$label-library-badges');
      await tester.tap(find.text('Coming up'));
      await _shot(tester, '$label-library-coming-up');
      await tester.pumpWidget(const SizedBox());
      await app.settle(tester);
    });
  }
}
