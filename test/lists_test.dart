import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/features/library/list_page.dart';
import 'package:cinevora/features/library/lists_store.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart' hide Finder;

import 'app_test.dart' show FakeMetadata, pumpApp, settle;

MediaItem _m(int i) => FakeMetadata.item(i, MediaType.movie);

Finder _tooltip(String m) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == m);

void main() {
  group('ListsStore', () {
    late Database db;
    late ListsStore store;
    var n = 0;
    setUp(() async {
      db = await databaseFactoryMemory.openDatabase('lists-${n++}');
      store = ListsStore(db);
    });
    Future<MediaList> only() async => (await store.watchAll().first).single;
    Future<List<String>> ids() async => [
      for (final i in (await only()).items) i.id,
    ];

    test('add, remove, reorder, rename and pin', () async {
      final l = await store.create('  Weekend ', first: _m(1));
      expect((await only()).name, 'Weekend');
      // Quick changes in a row all stick.
      await Future.wait([
        store.setContains(l.id, _m(2), true),
        store.setContains(l.id, _m(3), true),
        store.setContains(l.id, _m(3), true),
        store.setPinned(l.id, true),
        store.rename(l.id, 'Marathon'),
      ]);
      expect(await ids(), [_m(1).id, _m(2).id, _m(3).id]);
      expect((await only()).pinned, isTrue);
      expect((await only()).name, 'Marathon');

      await store.move(l.id, _m(1), 2);
      expect(await ids(), [_m(2).id, _m(3).id, _m(1).id]);
      await store.move(l.id, _m(1), 0);
      await store.setContains(l.id, _m(2), false);
      expect(await ids(), [_m(1).id, _m(3).id]);
    });

    test('a deleted list can be restored', () async {
      await store.create('A', first: _m(1));
      final before = await only();
      await store.delete(before.id);
      expect(await store.watchAll().first, isEmpty);
      await store.save(before);
      expect((await only()).toJson(), before.toJson());
    });

    test('TMDB and Cinemeta copies of a title count as one', () async {
      const tmdb = MediaItem(
        id: 'tmdb:5',
        type: MediaType.movie,
        title: 'X',
        imdbId: 'tt5',
      );
      const cinemeta = MediaItem(
        id: 'tt5',
        type: MediaType.movie,
        title: 'X',
        imdbId: 'tt5',
      );
      final l = await store.create('A', first: tmdb);
      expect((await only()).contains(cinemeta), isTrue);
      await store.setContains(l.id, cinemeta, true);
      expect((await only()).items, hasLength(1));
      await store.setContains(l.id, cinemeta, false);
      expect((await only()).items, isEmpty);
    });

    test('unreadable records are skipped', () async {
      await store.create('Good', first: _m(1));
      final raw = stringMapStoreFactory.store(ListsStore.storeName);
      await raw.record('bad').put(db, {'createdAt': 1});
      await raw.record('half').put(db, {
        'name': 'Half',
        'createdAt': 2,
        'items': ['nope', _m(4).toJson()],
      });
      final all = await store.watchAll().first;
      expect(all.map((l) => l.name), ['Half', 'Good']);
      expect(all.first.items.single.id, _m(4).id);
    });

    test('belongs to a profile', () async {
      await store.create('Mine');
      expect(await ListsStore(db, 'kid').watchAll().first, isEmpty);
      expect(ProfilesNotifier.scopedStores, contains(ListsStore.storeName));
    });
  });

  testWidgets('make a list, fill it, pin it, reorder and delete it', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1280, 900));
    appRouter.go('/library');
    await settle(tester);
    await tester.tap(find.text('Lists'));
    await settle(tester);
    await tester.tap(find.text('Create your first list'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Weekend');
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(find.text('Weekend'), findsOneWidget);
    expect(find.text('0 titles'), findsOneWidget);

    // Right-click a poster, and tick the list.
    appRouter.go('/discover');
    await settle(tester);
    final posters = find.byType(PosterCard).hitTestable();
    final first = tester.widget<PosterCard>(posters.at(0)).item;
    final second = tester.widget<PosterCard>(posters.at(1)).item;
    await tester.tap(posters.at(0), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Weekend'));
    await settle(tester);
    expect(find.text('1 title'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    await tester.longPress(posters.at(1));
    await settle(tester);
    await tester.tap(find.text('Weekend'));
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);

    appRouter.go('/library');
    await settle(tester);
    await tester.tap(find.text('Weekend'));
    await settle(tester);
    final page = find.byType(ListPage);
    expect(page, findsOneWidget);
    expect(find.text('2 titles'), findsOneWidget);

    await tester.tap(_tooltip('List options'));
    await settle(tester);
    await tester.tap(find.text('Show on Home'));
    await settle(tester);
    expect(find.text('2 titles  ·  On Home'), findsOneWidget);

    final c = ProviderScope.containerOf(tester.element(page));
    List<MediaItem> items() => c.read(listsProvider).value!.single.items;
    expect(items(), [first, second]);
    await tester.tap(_tooltip('List options'));
    await settle(tester);
    await tester.tap(find.text('Reorder and remove'));
    await settle(tester);
    await tester.tap(_tooltip('Move ${second.title} up'));
    await settle(tester);
    expect(items(), [second, first]);
    // Drag it back down by its handle.
    final handle = find.byIcon(Icons.drag_indicator_rounded).first;
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await settle(tester);
    expect(items(), [first, second]);
    await tester.tap(_tooltip('Remove ${second.title}'));
    await settle(tester);
    expect(items(), [first]);
    await tester.tap(find.text('Done'));
    await settle(tester);

    appRouter.go('/home');
    await settle(tester);
    expect(find.text('Weekend', skipOffstage: false), findsWidgets);

    appRouter.go('/library');
    await settle(tester);
    await tester.tap(find.text('Weekend').hitTestable());
    await settle(tester);
    await tester.tap(_tooltip('List options'));
    await settle(tester);
    await tester.tap(find.text('Delete list'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(listsProvider).value, isEmpty);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(items(), [first]);
    expect(tester.takeException(), isNull);
  });
}
