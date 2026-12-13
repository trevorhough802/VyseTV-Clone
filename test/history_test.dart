import 'package:cinevora/core/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

const show = MediaItem(
  id: 'tt1',
  type: MediaType.series,
  title: 'Show',
  imdbId: 'tt1',
);
const movie = MediaItem(
  id: 'tt2',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt2',
);

WatchProgress at(MediaItem item, int pos, int dur, int t, {int? s, int? e}) =>
    WatchProgress(
      item: item,
      season: s,
      episode: e,
      position: Duration(minutes: pos),
      duration: Duration(minutes: dur),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(t * 1000),
    );

void main() {
  test('progress fraction, watched and resumable', () {
    expect(at(movie, 50, 100, 1).fraction, 0.5);
    expect(at(movie, 95, 100, 1).watched, isTrue);
    expect(at(movie, 95, 100, 1).resumable, isFalse);
    expect(at(movie, 10, 100, 1).resumable, isTrue);
    expect(
      WatchProgress(
        item: movie,
        position: const Duration(seconds: 20),
        duration: const Duration(minutes: 90),
        updatedAt: DateTime(2026),
      ).resumable,
      isFalse,
    );
  });

  test('store round trip and continue watching', () async {
    final db = await databaseFactoryMemory.openDatabase('h');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(c.dispose);
    final store = c.read(historyStoreProvider);

    await store.save(at(show, 20, 45, 1, s: 1, e: 1));
    await store.save(at(show, 10, 45, 3, s: 1, e: 2)); // latest for show
    await store.save(at(movie, 99, 100, 2)); // finished
    final got = await store.get(
      const StreamRequest(item: show, season: 1, episode: 2),
    );
    expect(got!.position, const Duration(minutes: 10));

    c.listen(historyProvider, (_, _) {});
    await c.read(historyProvider.future);
    await Future<void>.delayed(Duration.zero);
    final cw = c.read(continueWatchingProvider);
    expect(cw, hasLength(1));
    expect(cw.single.episode, 2);
    expect(c.read(progressMapProvider).keys, hasLength(3));

    await store.removeShow(show);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.read(continueWatchingProvider), isEmpty);
  });
}
