import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/coming_up.dart';
import 'package:cinevora/features/library/episode_tracker.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

import 'app_test.dart' show FakeMetadata;

final _show = FakeMetadata.item(7, MediaType.series);

WatchProgress _watched(int s, int e, DateTime at, {double frac = 1}) =>
    WatchProgress(
      item: _show,
      season: s,
      episode: e,
      position: Duration(minutes: (44 * frac).round()),
      duration: const Duration(minutes: 44),
      updatedAt: at,
    );

ShowAirInfo _info(Episode last, {Map<int, int> counts = const {}}) =>
    ShowAirInfo(
      show: _show,
      lastAired: last,
      seasonCounts: counts,
      fetchedAt: DateTime(2026, 12, 14),
    );

/// Counts details() calls and serves a show with a schedule.
class _CountingMeta extends FakeMetadata {
  int calls = 0;

  @override
  Future<MediaDetails> details(MediaType type, String id) async {
    calls++;
    final now = DateTime.now();
    return MediaDetails(
      item: FakeMetadata.item(7, type),
      seasons: const [
        SeasonSummary(number: 1, name: 'Season 1', episodeCount: 8),
      ],
      episodes: [
        Episode(
          season: 1,
          episode: 4,
          title: 'Aired',
          airDate: now.subtract(const Duration(days: 1)),
        ),
        Episode(
          season: 1,
          episode: 6,
          title: 'Later',
          airDate: now.add(const Duration(days: 14)),
        ),
        Episode(
          season: 1,
          episode: 5,
          title: 'Soon',
          airDate: now.add(const Duration(days: 7)),
        ),
      ],
      lastAired: Episode(
        season: 1,
        episode: 4,
        title: 'Aired',
        airDate: now.subtract(const Duration(days: 1)),
      ),
    );
  }
}

void main() {
  final now = DateTime(2026, 12, 14);

  test('airedBounds picks the newest aired and next upcoming episode', () {
    final eps = [
      Episode(season: 1, episode: 1, title: 'a', airDate: DateTime(2026, 11)),
      Episode(season: 1, episode: 2, title: 'b', airDate: DateTime(2026, 12)),
      Episode(season: 1, episode: 4, title: 'd', airDate: DateTime(2027, 2)),
      Episode(season: 1, episode: 3, title: 'c', airDate: DateTime(2027, 1)),
      const Episode(season: 1, episode: 5, title: 'e'),
    ];
    final b = airedBounds(eps, now);
    expect(b.last?.episode, 2);
    expect(b.next?.episode, 3);
  });

  group('newEpisodesFor', () {
    final last = Episode(
      season: 2,
      episode: 3,
      title: 'Third',
      stillUrl: 'still',
      airDate: DateTime(2026, 12, 12),
    );

    test('counts episodes across a season break', () {
      final n = newEpisodesFor(
        _info(last, counts: {1: 10, 2: 8}),
        _watched(1, 9, DateTime(2026, 12, 1)),
      )!;
      expect(n.count, 4); // S1E10, S2E1..E3
      expect((n.season, n.episode), (1, 10));
      expect(n.title, isNull);
    });

    test('moves to the next season when the season is finished', () {
      final n = newEpisodesFor(
        _info(last, counts: {1: 10, 2: 8}),
        _watched(1, 10, DateTime(2026, 12, 1)),
      )!;
      expect((n.season, n.episode, n.count), (2, 1, 3));
    });

    test('names the episode when the next one is the newest', () {
      final n = newEpisodesFor(
        _info(last),
        _watched(2, 2, DateTime(2026, 12, 10)),
      )!;
      expect((n.season, n.episode, n.count), (2, 3, 1));
      expect(n.title, 'Third');
      expect(n.stillUrl, 'still');
    });

    test('nothing when caught up, mid-episode, or catching up a backlog', () {
      expect(newEpisodesFor(_info(last), _watched(2, 3, now)), isNull);
      expect(
        newEpisodesFor(_info(last), _watched(2, 2, now, frac: 0.5)),
        isNull,
      );
      expect(newEpisodesFor(_info(last), null), isNull);
      // Watched S1E1 long after S2E3 came out: not "new".
      expect(
        newEpisodesFor(_info(last), _watched(1, 1, DateTime(2027, 3))),
        isNull,
      );
    });
  });

  test('furthestPlayed matches by IMDb id and picks the latest episode', () {
    final other = MediaItem(
      id: 'tmdb:99',
      imdbId: _show.imdbId,
      type: MediaType.series,
      title: 'x',
    );
    final h = [
      _watched(1, 2, now),
      WatchProgress(
        item: other,
        season: 2,
        episode: 1,
        position: Duration.zero,
        duration: const Duration(minutes: 1),
        updatedAt: now,
      ),
      _watched(1, 5, now),
    ];
    final f = furthestPlayed(_show, h)!;
    expect((f.season, f.episode), (2, 1));
  });

  test('ShowAirInfo survives a JSON round trip', () {
    final info = ShowAirInfo(
      show: _show,
      lastAired: Episode(
        season: 1,
        episode: 2,
        title: 'T',
        airDate: DateTime(2026, 12, 1),
      ),
      upcoming: [
        Episode(season: 1, episode: 3, title: 'U', airDate: DateTime(2027)),
      ],
      seasonCounts: const {1: 8},
      fetchedAt: now,
    );
    final back = ShowAirInfo.fromJson(info.toJson());
    expect(back.show, _show);
    expect(back.lastAired?.airDate, DateTime(2026, 12, 1));
    expect(back.upcoming.single.title, 'U');
    expect(back.seasonCounts, {1: 8});
    expect(back.fetchedAt, now);
  });

  test(
    'tracker caches schedules and lists upcoming episodes in order',
    () async {
      final db = await databaseFactoryMemory.openDatabase('tracker');
      final meta = _CountingMeta();
      final tracker = EpisodeTracker(db, meta);
      final first = await tracker.load([_show]);
      expect(first.single.lastAired?.episode, 4);
      expect([for (final e in first.single.upcoming) e.episode], [5, 6]);
      expect(first.single.seasonCounts, {1: 8});
      await tracker.load([_show]);
      expect(meta.calls, 1, reason: 'second load is served from the cache');
      await tracker.clear();
      await tracker.load([_show]);
      expect(meta.calls, 2);
      await db.close();
    },
  );

  test('airDayLabel', () {
    final n = DateTime(2026, 12, 14, 15); // a Monday
    expect(airDayLabel(DateTime(2026, 12, 14, 2), n), 'Today');
    expect(airDayLabel(DateTime(2026, 12, 15), n), 'Tomorrow');
    expect(airDayLabel(DateTime(2026, 12, 18), n), 'Friday');
    expect(airDayLabel(DateTime(2026, 12, 25), n), 'Fri, Dec 25');
  });
}
