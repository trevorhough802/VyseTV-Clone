import 'package:cinevora/app.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/source_aggregator.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Offline provider with image-less items so no network is touched.
class FakeMetadata implements MetadataProvider {
  static MediaItem item(int i, MediaType t) => MediaItem(
    id: 'tt$i',
    imdbId: 'tt$i',
    type: t,
    title: '${t.label} number $i with a long title',
    overview: 'Overview $i. ' * 10,
    year: 2000 + i,
    rating: 7.2,
    backdropUrl: 'https://example.invalid/b$i.jpg',
    posterUrl: 'https://example.invalid/p$i.jpg',
    genres: const ['Drama', 'Sci-Fi'],
  );

  @override
  String get name => 'Fake';
  @override
  bool get supportsPeople => true;

  @override
  Future<List<MediaItem>> catalog(
    MediaType type,
    CatalogKind kind, {
    int page = 1,
  }) async => [for (var i = 0; i < 12; i++) item(i + page * 100, type)];

  @override
  Future<List<Genre>> genres(MediaType type) async => const [
    Genre('Drama', 'Drama'),
    Genre('Comedy', 'Comedy'),
  ];

  @override
  Future<List<MediaItem>> byGenre(
    MediaType type,
    Genre genre, {
    int page = 1,
    SortMode sort = SortMode.popular,
  }) => catalog(type, CatalogKind.popular, page: page);

  @override
  Future<List<MediaItem>> search(String query) async => [
    item(1, MediaType.movie),
    item(2, MediaType.series),
  ];

  @override
  Future<MediaDetails> details(MediaType type, String id) async => MediaDetails(
    item: item(int.parse(id.substring(2)), type),
    tagline: 'A tagline',
    runtime: 125,
    cast: const [
      CastMember(id: 'tmdb:1', name: 'Some Actor', character: 'Lead'),
      CastMember(name: 'Other Actor'),
    ],
    directors: const ['Director'],
    seasons: type == MediaType.series
        ? const [SeasonSummary(number: 1, name: 'Season 1')]
        : const [],
    episodes: type == MediaType.series
        ? [
            for (var e = 1; e <= 3; e++)
              Episode(season: 1, episode: e, title: 'Ep $e'),
          ]
        : const [],
    recommendations: [item(5, type)],
    franchise: const FranchiseRef(
      collectionId: 1,
      universeName: 'Marvel Cinematic Universe',
      keywordId: 1,
    ),
  );

  @override
  Future<List<Episode>> season(String id, int season) async => const [];

  @override
  Future<Person> person(String id) async => Person(
    id: id,
    name: 'Some Actor',
    biography: 'Bio ' * 80,
    knownFor: 'Acting',
    credits: [item(3, MediaType.movie)],
  );
}

Future<void> pumpApp(
  WidgetTester tester,
  Size size, {
  bool withAddons = false,
  List<String> recentSearches = const [],
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SourcesNotifier.cacheFor = Duration.zero;
  SharedPreferences.setMockInitialValues({
    'autoplayTrailers': false,
    if (recentSearches.isNotEmpty) 'recentSearches': recentSearches,
  });
  final prefs = await SharedPreferences.getInstance();
  final db = await databaseFactoryMemory.openDatabase('test-${size.width}');
  await tester.runAsync(
    () => HistoryStore(db).save(
      WatchProgress(
        item: FakeMetadata.item(7, MediaType.series),
        season: 1,
        episode: 3,
        position: const Duration(minutes: 12),
        duration: const Duration(minutes: 44),
        updatedAt: DateTime(2026, 12, 1),
      ),
    ),
  );

  if (withAddons) {
    await tester.runAsync(() async {
      final store = stringMapStoreFactory.store('addons');
      for (final (i, (name, types)) in [
        ('Torrentio', ['movie', 'series']),
        (
          'A Very Long Addon Name\nThat Wraps Across Lines | 4K | HDR | Multi',
          ['movie', 'series', 'anime', 'tv', 'channel', 'other'],
        ),
        ('OpenSubtitles', ['movie', 'series']),
      ].indexed) {
        await store.record('https://addon$i.invalid').put(db, {
          'order': i,
          'manifest': {
            'transportUrl': 'https://addon$i.invalid',
            'id': 'addon$i',
            'name': name,
            'version': '1.$i.0',
            'types': types,
            'resources': i == 2 ? ['subtitles'] : ['stream'],
            'enabled': i != 2,
          },
        });
      }
    });
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        metadataProvider.overrideWithValue(FakeMetadata()),
        ...overrides,
        franchiseProvider.overrideWith(
          (ref, d) async => Franchise(
            name: 'Marvel Cinematic Universe',
            items: [
              for (var i = 40; i < 48; i++)
                FakeMetadata.item(
                  i,
                  i.isEven ? MediaType.movie : MediaType.series,
                ),
            ],
          ),
        ),
      ],
      child: const CinevoraApp(googleFonts: false),
    ),
  );
}

/// Lets entrance animations and delayed effects finish.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

Future<void> visitEverything(WidgetTester tester) async {
  appRouter.go('/home');
  await settle(tester);
  expect(find.textContaining('IN MOVIES TODAY'), findsOneWidget);
  await tester.scrollUntilVisible(
    find.text('Continue watching'),
    200,
    scrollable: _vertical,
  );
  await tester.scrollUntilVisible(
    find.text('Top 10 movies today'),
    200,
    scrollable: _vertical,
  );

  for (final path in ['/discover', '/search', '/library', '/settings']) {
    appRouter.go(path);
    await settle(tester);
  }
  // Settings: categories open their own pages (sidebar on desktop,
  // pushed sub-pages on phones).
  Future<void> openCategory(String name) async {
    await tester.tap(find.text(name).first);
    await settle(tester);
  }

  Future<void> back() async {
    final b = find.widgetWithText(GlassButton, 'Settings');
    if (b.evaluate().isNotEmpty) {
      await tester.tap(b);
      await settle(tester);
    }
  }

  await openCategory('Streaming');
  expect(find.text('TorBox API key'), findsOneWidget);
  await back();
  await openCategory('Stremio addons');
  expect(find.text('Addon manifest URL'), findsOneWidget);
  await back();
  for (final c in [
    'Metadata',
    'Plugins',
    'Sync and presence',
    'Player',
    'Trailers and look',
    'Updates',
    'Diagnostics',
  ]) {
    await openCategory(c);
    await back();
  }

  appRouter.go('/search');
  await settle(tester);
  await tester.enterText(find.byType(TextField).first, 'number');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settle(tester);
  expect(find.textContaining('number 1'), findsWidgets);

  appRouter.push('/title/series/tt7');
  await settle(tester);
  expect(find.text('A tagline'), findsOneWidget);
  await tester.ensureVisible(find.text('Add to library'));
  await settle(tester);

  await tester.tap(find.text('Add to library'));
  await settle(tester);
  expect(find.text('In library'), findsOneWidget);

  await tester.ensureVisible(find.text('Resume S1 E3'));
  await settle(tester);
  await tester.tap(find.text('Resume S1 E3'));
  await settle(tester);
  expect(find.textContaining('No sources set up yet'), findsOneWidget);
  await tester.tap(find.byIcon(Icons.close_rounded).last);
  await settle(tester);
  await tester.scrollUntilVisible(
    find.text('Some Actor'),
    300,
    scrollable: _vertical,
  );
  await tester.scrollUntilVisible(
    find.textContaining('S01E02'),
    300,
    scrollable: _vertical,
  );
  expect(find.textContaining('S01E02'), findsOneWidget);

  appRouter.push('/genre/movie/Sci-Fi');
  await settle(tester);
  expect(find.text('Sci-Fi'), findsWidgets);
  expect(find.byType(PosterCard), findsWidgets);
  appRouter.pop();
  await settle(tester);

  appRouter.push('/person/tmdb:1');
  await settle(tester);
  expect(find.text('Known for'), findsOneWidget);

  appRouter.go('/library');
  await settle(tester);
  expect(find.textContaining('Series number 7'), findsWidgets);

  // Unmount so repeating animations stop before the test ends.
  await tester.pumpWidget(const SizedBox());
  await settle(tester);
}

void main() {
  testWidgets('desktop layout: every page renders', (tester) async {
    await pumpApp(tester, const Size(1600, 1000));
    await visitEverything(tester);
  });

  testWidgets('phone layout: every page renders', (tester) async {
    await pumpApp(tester, const Size(400, 860));
    await visitEverything(tester);
  });
}
