import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart';

import '../../core/diagnostics.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../metadata/tmdb_client.dart';
import '../history/history_store.dart';
import 'library_store.dart';

/// What is known about a library show's airing schedule.
class ShowAirInfo {
  const ShowAirInfo({
    required this.show,
    required this.fetchedAt,
    this.lastAired,
    this.upcoming = const [],
    this.seasonCounts = const {},
  });

  /// The show as saved in the library (so history keys match).
  final MediaItem show;

  /// Newest episode that has aired.
  final Episode? lastAired;

  /// Scheduled episodes, soonest first.
  final List<Episode> upcoming;

  /// Episodes per season, for counting what's waiting across seasons.
  final Map<int, int> seasonCounts;
  final DateTime fetchedAt;

  Map<String, dynamic> toJson() => {
    'show': show.toJson(),
    'lastAired': lastAired?.toJson(),
    'upcoming': [for (final e in upcoming) e.toJson()],
    'seasonCounts': {
      for (final MapEntry(:key, :value) in seasonCounts.entries) '$key': value,
    },
    'fetchedAt': fetchedAt.millisecondsSinceEpoch,
  };

  factory ShowAirInfo.fromJson(Map<String, dynamic> j) => ShowAirInfo(
    show: MediaItem.fromJson((j['show'] as Map).cast<String, dynamic>()),
    lastAired: j['lastAired'] == null
        ? null
        : Episode.fromJson((j['lastAired'] as Map).cast<String, dynamic>()),
    upcoming: [
      for (final e in (j['upcoming'] as List? ?? const []))
        Episode.fromJson((e as Map).cast<String, dynamic>()),
    ],
    seasonCounts: {
      for (final MapEntry(:key, :value)
          in ((j['seasonCounts'] as Map?) ?? const {}).entries)
        int.parse('$key'): value as int,
    },
    fetchedAt: DateTime.fromMillisecondsSinceEpoch(j['fetchedAt'] as int),
  );
}

/// A library show with aired episodes the user hasn't seen yet.
class NewEpisodes {
  const NewEpisodes({
    required this.info,
    required this.season,
    required this.episode,
    required this.count,
    this.title,
    this.stillUrl,
  });

  final ShowAirInfo info;

  /// The next episode to watch.
  final int season;
  final int episode;
  final String? title;
  final String? stillUrl;

  /// How many aired episodes are waiting.
  final int count;
}

/// One upcoming episode on the "Coming up" timeline.
class UpcomingEpisode {
  const UpcomingEpisode(this.show, this.episode);
  final MediaItem show;
  final Episode episode;
  DateTime get airDate => episode.airDate!;
}

/// Finds what a show has waiting, given the furthest episode the user has
/// played. Null when nothing new: the user hasn't finished the furthest
/// episode (it's in Continue watching), or no episode aired since they
/// watched it.
NewEpisodes? newEpisodesFor(ShowAirInfo info, WatchProgress? furthest) {
  final last = info.lastAired;
  final s = furthest?.season;
  final e = furthest?.episode;
  if (last == null || s == null || e == null || !furthest!.watched) {
    return null;
  }
  final watched = Episode(season: s, episode: e, title: '');
  if (!last.isAfter(watched)) return null;
  // Only episodes that came out around or after the last watch count as
  // new; a years-old backlog is plain catching up.
  final aired = last.airDate;
  if (aired != null &&
      aired.isBefore(furthest.updatedAt.subtract(const Duration(days: 2)))) {
    return null;
  }
  var count = 0;
  for (var season = s; season <= last.season; season++) {
    final from = season == s ? e + 1 : 1;
    final to = season == last.season
        ? last.episode
        : (info.seasonCounts[season] ?? 0);
    if (to >= from) count += to - from + 1;
  }
  final seasonDone =
      info.seasonCounts[s] != null &&
      e >= info.seasonCounts[s]! &&
      s < last.season;
  final nextS = seasonDone ? s + 1 : s;
  final nextE = seasonDone ? 1 : e + 1;
  final isLast = nextS == last.season && nextE == last.episode;
  return NewEpisodes(
    info: info,
    season: nextS,
    episode: nextE,
    count: count < 1 ? 1 : count,
    title: isLast ? last.title : null,
    stillUrl: isLast ? last.stillUrl : null,
  );
}

/// Fetches and caches each library show's schedule.
class EpisodeTracker {
  EpisodeTracker(this._db, this._meta);

  final Database _db;
  final MetadataProvider _meta;
  final _store = stringMapStoreFactory.store('episode_tracker');

  static const ttl = Duration(hours: 12);
  static const concurrency = 6;

  String _key(MediaItem show) => '${_meta.name}|${show.key}';

  /// Schedules for [shows], from the cache when fresh. Shows that fail to
  /// load are skipped (and logged) rather than failing the whole list.
  Future<List<ShowAirInfo>> load(List<MediaItem> shows) async {
    final out = List<ShowAirInfo?>.filled(shows.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < shows.length) {
        final i = next++;
        try {
          out[i] = await _one(shows[i]);
        } catch (e) {
          diag.warn('Episodes', '"${shows[i].title}": $e');
        }
      }
    }

    await Future.wait([
      for (var w = 0; w < concurrency && w < shows.length; w++) worker(),
    ]);
    return out.whereType<ShowAirInfo>().toList();
  }

  /// Forgets cached schedules so the next load fetches fresh ones.
  Future<void> clear() => _store.delete(_db);

  Future<ShowAirInfo> _one(MediaItem show) async {
    final rec = _store.record(_key(show));
    final cached = await rec.get(_db);
    if (cached != null) {
      final info = ShowAirInfo.fromJson(cached);
      if (DateTime.now().difference(info.fetchedAt) < ttl) return info;
    }
    final info = await _fetch(show);
    await rec.put(_db, info.toJson());
    return info;
  }

  Future<ShowAirInfo> _fetch(MediaItem show) async {
    final p = _meta;
    final d = await _details(p, show);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final last = d.lastAired;
    var upcoming = <Episode>[];
    if (d.episodes.isNotEmpty) {
      upcoming = [
        for (final e in d.episodes)
          if (!(e.airDate?.isBefore(today) ?? true)) e,
      ];
    } else if (d.nextAired != null) {
      final n = d.nextAired!;
      try {
        final season = await p.season(d.item.id, n.season);
        upcoming = [
          for (final e in season)
            if (!(e.airDate?.isBefore(today) ?? true)) e,
        ];
      } catch (_) {}
      if (upcoming.isEmpty) upcoming = [n];
    }
    upcoming.sort((a, b) => a.airDate!.compareTo(b.airDate!));
    return ShowAirInfo(
      show: show,
      lastAired: last,
      upcoming: upcoming,
      seasonCounts: {
        for (final s in d.seasons)
          if (s.episodeCount != null) s.number: s.episodeCount!,
      },
      fetchedAt: now,
    );
  }

  static Future<MediaDetails> _details(
    MetadataProvider p,
    MediaItem show,
  ) async {
    if (p is TmdbClient && !show.id.startsWith('tmdb:')) {
      final found = await p.findByImdb(show.imdbId ?? show.id);
      if (found != null) return p.details(found.type, found.id);
    }
    return p.details(show.type, show.id);
  }
}

final episodeTrackerProvider = Provider<EpisodeTracker>(
  (ref) =>
      EpisodeTracker(ref.watch(databaseProvider), ref.watch(metadataProvider)),
);

/// Library series, by key, so the schedule only reloads when the set of
/// shows changes (not on every library write).
final _librarySeriesProvider = Provider<List<MediaItem>>((ref) {
  final keys = ref.watch(
    libraryProvider.select(
      (a) => [
        for (final e in a.value ?? const <LibraryEntry>[])
          if (e.item.type == MediaType.series) e.item.key,
      ].join('\n'),
    ),
  );
  if (keys.isEmpty) return const [];
  final entries = ref.read(libraryProvider).value ?? const <LibraryEntry>[];
  return [
    for (final e in entries)
      if (e.item.type == MediaType.series) e.item,
  ];
});

/// Airing schedules for every series in the library.
final trackedShowsProvider = FutureProvider<List<ShowAirInfo>>((ref) async {
  final shows = ref.watch(_librarySeriesProvider);
  if (shows.isEmpty) return const [];
  return ref.watch(episodeTrackerProvider).load(shows);
});

/// The furthest-played episode per show, matched by key or IMDb id.
WatchProgress? furthestPlayed(MediaItem show, List<WatchProgress> history) {
  WatchProgress? best;
  for (final p in history) {
    if (p.season == null || p.episode == null) continue;
    final same =
        p.item.key == show.key ||
        (show.imdbId != null && p.item.imdbId == show.imdbId);
    if (!same) continue;
    if (best == null ||
        p.season! > best.season! ||
        (p.season == best.season && p.episode! > best.episode!)) {
      best = p;
    }
  }
  return best;
}

/// Library shows with new episodes waiting, most recently aired first.
final newEpisodesProvider = Provider<List<NewEpisodes>>((ref) {
  final shows = ref.watch(trackedShowsProvider).value ?? const [];
  if (shows.isEmpty) return const [];
  final history = ref.watch(historyProvider).value ?? const [];
  final out = [
    for (final s in shows) ?newEpisodesFor(s, furthestPlayed(s.show, history)),
  ];
  final epoch = DateTime(1970);
  out.sort(
    (a, b) => (b.info.lastAired?.airDate ?? epoch).compareTo(
      a.info.lastAired?.airDate ?? epoch,
    ),
  );
  return out;
});

/// Waiting-episode counts by show key, for poster badges.
final newEpisodeCountsProvider = Provider<Map<String, int>>(
  (ref) => {
    for (final n in ref.watch(newEpisodesProvider)) n.info.show.key: n.count,
  },
);

/// Upcoming episodes of library shows within [window], soonest first.
final upcomingEpisodesProvider = Provider<List<UpcomingEpisode>>((ref) {
  const window = Duration(days: 60);
  final shows = ref.watch(trackedShowsProvider).value ?? const [];
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final out = [
    for (final s in shows)
      for (final e in s.upcoming)
        if (e.airDate != null &&
            !e.airDate!.isBefore(today) &&
            e.airDate!.isBefore(today.add(window)))
          UpcomingEpisode(s.show, e),
  ]..sort((a, b) => a.airDate.compareTo(b.airDate));
  return out;
});
