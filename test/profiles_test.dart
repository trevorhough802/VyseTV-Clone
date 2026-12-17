import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/features/player/player_prefs.dart';
import 'package:cinevora/features/profiles/profile_picker_page.dart';
import 'package:cinevora/features/search/search_page.dart';
import 'package:cinevora/features/settings/profiles_section.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sync/simkl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show pumpApp, settle;

const movie = MediaItem(
  id: 'tt9',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt9',
);

Future<ProviderContainer> _container(
  Map<String, Object> prefs, {
  String db = 'profiles',
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final d = await databaseFactoryMemory.openDatabase(
    '$db-${DateTime.now().microsecondsSinceEpoch}',
  );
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
  test(
    'existing installs get a default profile that keeps their data',
    () async {
      final c = await _container({
        'trailerSound': true,
        'player.subLang': 'English',
      });
      // Data saved before profiles existed lives in the un-suffixed store.
      await LibraryStore(c.read(databaseProvider)).add(movie);

      final s = c.read(profilesProvider);
      expect(s.profiles, hasLength(1));
      expect(s.current.isDefault, isTrue);
      expect(s.hasMany, isFalse);
      expect(c.read(settingsProvider).trailerSound, isTrue);
      expect(c.read(playerPrefsProvider).subtitleLanguage, 'English');
      final lib = await c.read(libraryStoreProvider).watchAll().first;
      expect(lib.single.item.key, movie.key);
    },
  );

  test('each profile has its own library, history and preferences', () async {
    final c = await _container({
      'simklSession': '{"accessToken":"abc","user":"dana"}',
    });
    await c.read(libraryStoreProvider).add(movie);
    c.read(settingsProvider.notifier).setTrailerSound(true);
    c.read(playerPrefsProvider.notifier).setSubtitleLanguage('French');
    final hadSimkl = c.read(simklConnectedProvider);

    final kid = c.read(profilesProvider.notifier).add('Kid', pin: '1234');
    expect(kid.locked, isTrue);
    c.read(profilesProvider.notifier).select(kid.id);

    expect(c.read(currentProfileProvider).name, 'Kid');
    expect(await c.read(libraryStoreProvider).watchAll().first, isEmpty);
    expect(await c.read(historyStoreProvider).watchAll().first, isEmpty);
    expect(c.read(settingsProvider).trailerSound, isFalse);
    expect(c.read(playerPrefsProvider).subtitleLanguage, isNot('French'));
    expect(c.read(simklConnectedProvider), isFalse);

    // Shared settings stay shared.
    c.read(settingsProvider.notifier).setTmdbKey('k');
    c.read(profilesProvider.notifier).select(Profile.defaultId);
    expect(c.read(settingsProvider).tmdbKey, 'k');
    expect(c.read(settingsProvider).trailerSound, isTrue);
    expect(c.read(playerPrefsProvider).subtitleLanguage, 'French');
    expect(c.read(simklConnectedProvider), hadSimkl);
    final lib = await c.read(libraryStoreProvider).watchAll().first;
    expect(lib.single.item.key, movie.key);
  });

  test('profiles persist, and deleting one removes its data', () async {
    final c = await _container({});
    final n = c.read(profilesProvider.notifier);
    final guest = n.add('Guest', color: 3);
    n.select(guest.id);
    await c.read(libraryStoreProvider).add(movie);
    c.read(settingsProvider.notifier).setTrailerSound(true);
    final prefs = c.read(sharedPrefsProvider);
    expect(prefs.getBool('trailerSound@${guest.id}'), isTrue);

    // A fresh container (a relaunch) reads the same profiles back.
    final again = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(c.read(databaseProvider)),
      ],
    );
    addTearDown(again.dispose);
    expect(again.read(profilesProvider).current.name, 'Guest');
    expect(again.read(profilesProvider).current.color, 3);

    final db = c.read(databaseProvider);
    await n.remove(
      guest.id,
      onDeleteStores: (name) => stringMapStoreFactory.store(name).drop(db),
    );
    expect(c.read(profilesProvider).profiles, hasLength(1));
    expect(c.read(currentProfileProvider).isDefault, isTrue);
    expect(prefs.getBool('trailerSound@${guest.id}'), isNull);
    expect(
      await stringMapStoreFactory.store('library@${guest.id}').count(db),
      0,
    );
    // The default profile can't be deleted.
    await n.remove(Profile.defaultId);
    expect(c.read(profilesProvider).profiles, hasLength(1));
  });

  test('a corrupt profile list falls back to the default profile', () async {
    final c = await _container({
      'profiles': 'not json',
      'profiles.current': 'gone',
    });
    expect(c.read(currentProfileProvider).isDefault, isTrue);
  });

  testWidgets('switching profiles from the picker, with a PIN', (tester) async {
    await pumpApp(tester, const Size(1600, 1000));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final kid = c.read(profilesProvider.notifier).add('Kid', pin: '4321');

    // The toolbar avatar opens "Who's watching?".
    await tester.tap(find.byType(ProfileAvatar).first);
    await settle(tester);
    expect(find.text('Who’s watching?'), findsOneWidget);
    expect(find.text('Kid'), findsOneWidget);

    await tester.tap(find.text('Kid'));
    await settle(tester);
    expect(find.textContaining('Enter PIN'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '1111');
    await settle(tester);
    expect(find.text('Wrong PIN, try again'), findsOneWidget);
    expect(c.read(currentProfileIdProvider), Profile.defaultId);

    await tester.enterText(find.byType(TextField).last, '4321');
    await settle(tester);
    expect(c.read(currentProfileIdProvider), kid.id);
    expect(find.byType(ProfilePickerPage), findsNothing);
  });

  testWidgets('adding a profile from Manage profiles', (tester) async {
    await pumpApp(tester, const Size(1600, 1000));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    appRouter.push('/profiles');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Add profile'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Sam');
    await tester.tap(find.text('Add'));
    await settle(tester);
    expect(c.read(profilesProvider).profiles.map((p) => p.name), ['Me', 'Sam']);
    expect(find.text('Sam'), findsOneWidget);
  });

  test(
    'recent searches belong to a profile and go when it is deleted',
    () async {
      final c = await _container({});
      final q = c.read(searchQueryProvider.notifier);
      q.remember('Dune');
      final n = c.read(profilesProvider.notifier);
      final kid = n.add('Kid');
      n.select(kid.id);
      q.remember('Bluey');

      final prefs = c.read(sharedPrefsProvider);
      expect(prefs.getStringList('recentSearches'), ['Dune']);
      expect(prefs.getStringList('recentSearches@${kid.id}'), ['Bluey']);

      c.read(searchQueryProvider.notifier).set('Bluey');
      n.select(Profile.defaultId);
      // A switch starts with an empty search box.
      expect(c.read(searchQueryProvider), '');

      await n.remove(kid.id);
      expect(prefs.getStringList('recentSearches@${kid.id}'), isNull);
      expect(prefs.getStringList('recentSearches'), ['Dune']);
    },
  );

  testWidgets('Settings → Profiles switches and opens Manage profiles', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1600, 1000));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final sam = c.read(profilesProvider.notifier).add('Sam');
    appRouter.go('/settings');
    await settle(tester);
    await tester.tap(find.text('Profiles').first);
    await settle(tester);
    expect(find.byType(ProfilesSection), findsOneWidget);
    expect(find.text('Watching now'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('settings-profile-${sam.id}')));
    await settle(tester);
    expect(c.read(currentProfileIdProvider), sam.id);

    await tester.tap(find.text('Manage profiles'));
    await settle(tester);
    expect(find.byType(ProfilePickerPage), findsOneWidget);
    // Opens straight into editing.
    expect(find.text('Done'), findsOneWidget);
  });
}
