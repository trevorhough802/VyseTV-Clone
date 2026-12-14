import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/features/profiles/whos_watching.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sync/simkl.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' as app;

const movie = MediaItem(
  id: 'tt2',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt2',
);

Future<ProviderContainer> container({
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final db = await databaseFactoryMemory.openDatabase(
    'profiles-${DateTime.now().microsecondsSinceEpoch}',
  );
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(p),
      databaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('first run has one default profile and no picker', () async {
    final c = await container();
    final s = c.read(profilesProvider);
    expect(s.profiles.single.id, Profile.defaultId);
    expect(s.multiple, isFalse);
    expect(c.read(profileGateProvider), ProfileGate.hidden);
  });

  test('default profile keeps existing data where it is', () async {
    expect(Profile.scopedKey('library', Profile.defaultId), 'library');
    expect(Profile.scopedKey('history', 'p1'), 'history@p1');

    final c = await container();
    // Data saved before profiles existed (bare store names).
    final db = c.read(databaseProvider);
    await LibraryStore(db).add(movie);
    c.listen(localLibraryProvider, (_, _) {});
    final lib = await c.read(localLibraryProvider.future);
    expect(lib.single.item.key, movie.key);
  });

  test('each profile has its own library, history and Simkl', () async {
    final c = await container(
      prefs: {
        'simklSession': '{"access":"a","expires":4102444800000,"user":"Dad"}',
      },
    );
    await c.read(libraryStoreProvider).add(movie);
    expect(c.read(simklProvider)?.user, 'Dad');

    final kid = c.read(profilesProvider.notifier).add('Kid')!;
    c.read(profilesProvider.notifier).select(kid.id);
    expect(c.read(currentProfileProvider).name, 'Kid');

    c.listen(localLibraryProvider, (_, _) {});
    c.listen(historyProvider, (_, _) {});
    expect(await c.read(localLibraryProvider.future), isEmpty);
    expect(await c.read(historyProvider.future), isEmpty);
    expect(c.read(simklProvider), isNull);

    // Switching back shows the first profile's data again.
    c.read(profilesProvider.notifier).select(Profile.defaultId);
    expect((await c.read(localLibraryProvider.future)).single.item, movie);
    expect(c.read(simklProvider)?.user, 'Dad');
  });

  test('profiles persist and the picker opens at launch', () async {
    final c = await container();
    final n = c.read(profilesProvider.notifier);
    final kid = n.add('Kid', palette: 3)!;
    n.update(kid.copyWith(pin: '1234'));
    n.select(kid.id);

    final prefs = c.read(sharedPrefsProvider);
    final c2 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(c.read(databaseProvider)),
      ],
    );
    addTearDown(c2.dispose);
    final s = c2.read(profilesProvider);
    expect(s.profiles.map((p) => p.name), ['Me', 'Kid']);
    expect(s.current.id, kid.id);
    expect(s.current.palette, 3);
    expect(s.current.locked, isTrue);
    expect(c2.read(profileGateProvider), ProfileGate.launch);
  });

  test('deleting a profile removes its data; the last one stays', () async {
    final c = await container();
    final n = c.read(profilesProvider.notifier);
    expect(await n.delete(Profile.defaultId), isFalse);

    final kid = n.add('Kid')!;
    n.select(kid.id);
    await c.read(libraryStoreProvider).add(movie);
    await c.read(sharedPrefsProvider).setStringList(
      'recentSearches@${kid.id}',
      ['dune'],
    );

    expect(await n.delete(kid.id), isTrue);
    expect(c.read(currentProfileIdProvider), Profile.defaultId);
    expect(
      c.read(sharedPrefsProvider).getStringList('recentSearches@${kid.id}'),
      isNull,
    );
    final left = await LibraryStore(
      c.read(databaseProvider),
      name: 'library@${kid.id}',
    ).watchAll().first;
    expect(left, isEmpty);
  });

  testWidgets("Who's watching asks for the PIN of a locked profile", (
    tester,
  ) async {
    await app.pumpApp(tester, const Size(1440, 900));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final n = c.read(profilesProvider.notifier);
    final kid = n.add('Kid')!;
    n.update(kid.copyWith(pin: '2468'));
    c.read(profileGateProvider.notifier).open();
    await app.settle(tester);

    expect(find.text("Who's watching?"), findsOneWidget);
    await tester.tap(find.text('Kid'));
    await app.settle(tester);
    expect(find.text('Enter PIN for Kid'), findsOneWidget);

    for (final d in '1111'.split('')) {
      await tester.tap(find.text(d).last);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await app.settle(tester);
    expect(find.text('Wrong PIN'), findsOneWidget);
    expect(c.read(currentProfileIdProvider), Profile.defaultId);

    // Keyboard digits work too.
    for (final k in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit8,
    ]) {
      await tester.sendKeyEvent(k);
    }
    await app.settle(tester);
    expect(c.read(currentProfileIdProvider), kid.id);
    expect(c.read(profileGateProvider), ProfileGate.hidden);
    expect(find.byType(WhosWatching), findsNothing);
  });
}
