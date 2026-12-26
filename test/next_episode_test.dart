import 'package:cinevora/core/dates.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/details/season_pick.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/history/next_up.dart';
import 'package:cinevora/features/library/episode_tracker.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _show = MediaItem(id: 'tt1', type: MediaType.series, title: 'Show');
final _now = DateTime(2026, 6, 1);

/// Cinemeta-style: every episode listed. S1 has 3, S2 airs its second
/// episode in the future.
final _listed = MediaDetails(
  item: _show,
  seasons: const [
    SeasonSummary(number: 1, name: 'Season 1'),
    SeasonSummary(number: 2, name: 'Season 2'),
  ],
  episodes: [
    for (var e = 1; e <= 3; e++)
      Episode(season: 1, episode: e, title: 'One $e', airDate: DateTime(2020)),
    Episode(season: 2, episode: 1, title: 'Two 1', airDate: DateTime(2026, 5)),
    Episode(season: 2, episode: 2, title: 'Two 2', airDate: DateTime(2026, 7)),
  ],
);

/// TMDB-style: only counts per season and the newest aired episode.
const _counted = MediaDetails(
  item: _show,
  seasons: [
    SeasonSummary(number: 1, name: 'Season 1', episodeCount: 3),
    SeasonSummary(number: 2, name: 'Season 2', episodeCount: 8),
  ],
  lastAired: Episode(season: 2, episode: 1, title: 'Two 1'),
);

WatchProgress _at(int s, int e, {bool done = true, DateTime? when}) =>
    WatchProgress(
      item: _show,
      season: s,
      episode: e,
      position: Duration(minutes: done ? 40 : 10),
      duration: const Duration(minutes: 40),
      updatedAt: when ?? DateTime.now(),
    );

void main() {
  for (final (name, d) in [('listed', _listed), ('counted', _counted)]) {
    group('episodeAfter ($name episodes)', () {
      String? after(int s, int e) => episodeAfter(d, s, e, now: _now)?.code;

      test('goes on within a season', () => expect(after(1, 1), 'S01E02'));
      test('crosses into the next season', () => expect(after(1, 3), 'S02E01'));
      test('stops at the newest aired', () => expect(after(2, 1), isNull));
    });
  }

  test('a finished show has no next episode', () {
    const ended = MediaDetails(
      item: _show,
      seasons: [SeasonSummary(number: 1, name: 'S1', episodeCount: 3)],
    );
    expect(episodeAfter(ended, 1, 3), isNull);
  });

  test('Play picks up where the viewer is', () {
    String play(List<WatchProgress> h) =>
        episodeToPlay(_listed, h, now: _now).code;
    expect(play(const []), 'S01E01');
    expect(play([_at(1, 2)]), 'S01E03');
    expect(play([_at(1, 3)]), 'S02E01');
    expect(play([_at(1, 2, done: false)]), 'S01E02');
    expect(play([_at(2, 1)]), 'S01E01', reason: 'caught up: start over');
  });

  test('finishedLately keeps the latest entry per show, and only if done', () {
    final old = DateTime.now().subtract(const Duration(days: 200));
    final now = DateTime.now();
    expect(finishedLately([_at(1, 2), _at(1, 1)], now).single.episode, 2);
    expect(finishedLately([_at(1, 2, done: false), _at(1, 1)], now), isEmpty);
    expect(finishedLately([_at(1, 1, when: old)], now), isEmpty);
  });

  group('Continue watching row', () {
    Future<ProviderContainer> container(List<WatchProgress> history) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          historyProvider.overrideWith((ref) => Stream.value(history)),
          libraryProvider.overrideWithValue(const AsyncData([])),
          trackedShowsProvider.overrideWithValue(const AsyncData([])),
          detailsProvider.overrideWith((ref, a) async => _listed),
        ],
      );
      addTearDown(c.dispose);
      c.listen(continueRowProvider, (_, _) {});
      await c.read(historyProvider.future);
      c.read(continueRowProvider);
      await c.read(detailsProvider((type: _show.type, id: _show.id)).future);
      return c;
    }

    test('offers the next episode after a finished one', () async {
      final c = await container([_at(1, 1)]);
      final p = c.read(continueRowProvider).single;
      expect((p.season, p.episode, p.episodeTitle), (1, 2, 'One 2'));
      expect(p.isNext, isTrue);
    });

    test('an unfinished episode is resumed, not skipped', () async {
      final c = await container([_at(1, 2, done: false), _at(1, 1)]);
      final p = c.read(continueRowProvider).single;
      expect(p.episode, 2);
      expect(p.isNext, isFalse);
    });

    test('removing the card hides it and is remembered', () async {
      final c = await container([_at(1, 1)]);
      final p = c.read(continueRowProvider).single;
      c.read(nextUpHiddenProvider.notifier).hide(p.key);
      expect(c.read(continueRowProvider), isEmpty);
      c.invalidate(nextUpHiddenProvider);
      expect(c.read(continueRowProvider), isEmpty);
    });
  });

  test('dates read naturally', () {
    expect(formatDateText('2010-07-16T00:00:00.000Z'), 'Jul 16, 2010');
    expect(formatDateText('2024-03-01'), 'Mar 1, 2024');
    expect(formatDateText('1999'), '1999');
  });
}
