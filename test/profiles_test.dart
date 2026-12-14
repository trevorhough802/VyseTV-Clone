import 'dart:convert';

import 'package:cinevora/app.dart';
import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/features/player/player_prefs.dart';
import 'package:cinevora/features/profiles/who_is_watching.dart';
import 'package:cinevora/features/search/search_page.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/source_aggregator.dart';
import 'package:cinevora/sync/simkl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeMetadata, settle;

const movie = MediaItem(
  id: 'tt2',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt2',
);
const show = MediaItem(
  id: 'tt3',
  type: MediaType.series,
  title: 'Show',
  imdbId: 'tt3',
);

String profilesJson(List<Profile> list) =>
    jsonEncode([for (final p in list) p.toJson()]);

Future<ProviderContainer> makeContainer(
  Map<String, Object> prefs, {
  Database? db,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final d = db ?? await databaseFactoryMemory.openDatabase('profiles-unit');
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(p),
      databaseProvider.overrideWithValue(d),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('first run has one default profile that owns existing data', () async {
    final db = await databaseFactoryMemory.openDatabase('legacy');
    // Data saved before profiles existed, under the original store names.
    await LibraryStore(db).add(movie);
    final c = await makeContainer({
      'simklSession': '{"access":"t","expires":0}',
      'recentSearches': ['dune'],
      'trailerSound': true,
    }, db: db);

    final s = c.read(profilesProvider);
    expect(s.profiles, hasLength(1));
    expect(s.current.isDefault, isTrue);
    expect(c.read(profilePickerProvider), isFalse);

    final lib = await c.read(libraryStoreProvider).watchAll().first;
    expect(lib.map((e) => e.item.key), [movie.key]);
    expect(c.read(simklProvider)?.accessToken, 't');
    expect(c.read(settingsProvider).trailerSound, isTrue);
  });

  test('each profile has its own library, history and prefs', () async {
    final db = await databaseFactoryMemory.openDatabase('scoped');
    final c = await makeContainer({}, db: db);
    final notifier = c.read(profilesProvider.notifier);

    await c.read(libraryStoreProvider).add(movie);
    c.read(settingsProvider.notifier).setTrailerSound(true);
    c.read(playerPrefsProvider.notifier).setSubtitleLanguage('French');
    c.read(searchQueryProvider.notifier).remember('dune');

    final kid = notifier.add('Kid')!;
    notifier.select(kid.id);
    expect(c.read(currentProfileIdProvider), kid.id);

    expect(await c.read(libraryStoreProvider).watchAll().first, isEmpty);
    expect(c.read(settingsProvider).trailerSound, isFalse);
    expect(c.read(playerPrefsProvider).subtitleLanguage, isNot('French'));
    await c.read(libraryStoreProvider).add(show);
    await c
        .read(historyStoreProvider)
        .save(
          WatchProgress(
            item: show,
            season: 1,
            episode: 1,
            position: const Duration(minutes: 5),
            duration: const Duration(minutes: 40),
            updatedAt: DateTime(2026),
          ),
        );

    notifier.select(Profile.defaultId);
    final lib = await c.read(libraryStoreProvider).watchAll().first;
    expect(lib.map((e) => e.item.key), [movie.key]);
    expect(await c.read(historyStoreProvider).watchAll().first, isEmpty);
    expect(c.read(settingsProvider).trailerSound, isTrue);
    expect(c.read(playerPrefsProvider).subtitleLanguage, 'French');
    expect(c.read(sharedPrefsProvider).getStringList('recentSearches'), [
      'dune',
    ]);
    expect(
      c
          .read(sharedPrefsProvider)
          .getStringList(profileScoped('recentSearches', kid.id)),
      isNull,
    );
  });

  test('deleting a profile drops its data and switches away', () async {
    final db = await databaseFactoryMemory.openDatabase('delete');
    final c = await makeContainer({}, db: db);
    final notifier = c.read(profilesProvider.notifier);
    final guest = notifier.add('Guest')!;
    notifier.select(guest.id);
    await c.read(libraryStoreProvider).add(movie);
    c.read(searchQueryProvider.notifier).remember('alien');

    await notifier.delete(guest.id);
    expect(c.read(currentProfileIdProvider), Profile.defaultId);
    expect(c.read(profilesProvider).profiles, hasLength(1));
    expect(
      await stringMapStoreFactory
          .store(profileScoped('library', guest.id))
          .count(db),
      0,
    );
    expect(
      c
          .read(sharedPrefsProvider)
          .getStringList(profileScoped('recentSearches', guest.id)),
      isNull,
    );

    // The last profile can't be deleted.
    await notifier.delete(Profile.defaultId);
    expect(c.read(profilesProvider).profiles, hasLength(1));
  });

  test('profiles survive a restart and corrupt data falls back', () async {
    final c = await makeContainer({
      'profiles': profilesJson(const [
        Profile(id: Profile.defaultId, name: 'Trevor'),
        Profile(id: 'pkid', name: 'Kid', color: 2, pin: '1234'),
      ]),
      'currentProfile': 'pkid',
    });
    expect(c.read(currentProfileProvider).name, 'Kid');
    expect(c.read(currentProfileProvider).locked, isTrue);
    expect(c.read(profilePickerProvider), isTrue);

    final bad = await makeContainer({'profiles': 'not json'});
    expect(bad.read(profilesProvider).profiles.single.isDefault, isTrue);
  });

  testWidgets("Who's watching appears at launch and asks for a PIN", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SourcesNotifier.cacheFor = Duration.zero;
    SharedPreferences.setMockInitialValues({
      'autoplayTrailers': false,
      'profiles': profilesJson(const [
        Profile(id: Profile.defaultId, name: 'Trevor'),
        Profile(id: 'pkid', name: 'Kid', color: 2, pin: '1234'),
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('picker');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          metadataProvider.overrideWithValue(FakeMetadata()),
        ],
        child: const CinevoraApp(googleFonts: false),
      ),
    );
    appRouter.go('/home');
    await settle(tester);

    expect(find.byType(WhoIsWatching), findsOneWidget);
    expect(find.text("Who's watching?"), findsOneWidget);

    // Locked profile: wrong PIN keeps the picker, right PIN switches.
    await tester.tap(find.bySemanticsLabel('Kid, PIN protected'));
    await settle(tester);
    expect(find.text('Enter PIN for Kid'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '0000');
    await settle(tester);
    expect(find.text('Wrong PIN, try again'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '1234');
    await settle(tester);

    expect(find.byType(WhoIsWatching), findsNothing);
    expect(prefs.getString('currentProfile'), 'pkid');
  });
}
