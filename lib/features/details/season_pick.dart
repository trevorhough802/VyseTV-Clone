import '../../metadata/models.dart';
import '../history/history_store.dart';

/// The season the episode shelf opens on: the one holding the episode the
/// viewer watched most recently, or the next season when that was the
/// last episode of its season and they finished it. Falls back to the
/// first season for shows they haven't started.
///
/// [history] is newest first, as [HistoryStore.watchAll] returns it.
int initialSeason(MediaDetails details, List<WatchProgress> history) {
  final seasons = details.seasons;
  if (seasons.isEmpty) return 1;
  final first = seasons.first.number;
  final key = details.item.key;
  final last = history
      .where((p) => p.item.key == key && p.season != null)
      .firstOrNull;
  if (last == null) return first;
  final i = seasons.indexWhere((s) => s.number == last.season);
  if (i < 0) return first;
  final season = seasons[i];
  final count =
      season.episodeCount ??
      details.episodes.where((e) => e.season == season.number).length;
  final finishedSeason =
      last.watched && count > 0 && (last.episode ?? 0) >= count;
  if (finishedSeason && i + 1 < seasons.length) return seasons[i + 1].number;
  return season.number;
}

/// Index in [episodes] (one season, in order) of the episode to continue
/// with: the one watched most recently, or the one after it when it was
/// finished. 0 when the viewer hasn't watched any of them.
int resumeEpisodeIndex(
  MediaItem show,
  List<Episode> episodes,
  List<WatchProgress> history,
) {
  if (episodes.isEmpty) return 0;
  final season = episodes.first.season;
  final last = history
      .where(
        (p) =>
            p.item.key == show.key && p.season == season && p.episode != null,
      )
      .firstOrNull;
  if (last == null) return 0;
  final i = episodes.indexWhere((e) => e.episode == last.episode);
  if (i < 0) return 0;
  return last.watched ? (i + 1).clamp(0, episodes.length - 1) : i;
}

/// The episode that follows S[season] E[episode], moving on to the next
/// season after a finale. Null when there isn't one, or it hasn't aired.
Episode? episodeAfter(
  MediaDetails details,
  int season,
  int episode, {
  DateTime? now,
}) {
  final at = Episode(season: season, episode: episode, title: '');
  if (details.episodes.isNotEmpty) {
    // Cinemeta: every episode is known.
    Episode? next;
    for (final e in details.episodes) {
      if (e.isAfter(at) && (next == null || next.isAfter(e))) next = e;
    }
    final aired = next?.airDate;
    if (aired != null && aired.isAfter(now ?? DateTime.now())) return null;
    return next;
  }
  // TMDB: only episode counts per season, plus the newest aired episode.
  final i = details.seasons.indexWhere((s) => s.number == season);
  if (i < 0) return null;
  final count = details.seasons[i].episodeCount;
  final Episode next;
  if (count == null || episode < count) {
    next = Episode(season: season, episode: episode + 1, title: '');
  } else if (i + 1 < details.seasons.length) {
    next = Episode(
      season: details.seasons[i + 1].number,
      episode: 1,
      title: '',
    );
  } else {
    return null;
  }
  final last = details.lastAired;
  if (last == null) return count == null ? null : next;
  if (next.isAfter(last)) return null;
  // The newest aired episode is the one we know the title of.
  return last.isAfter(next) ? next : last;
}

/// What the Play button on a show's page starts: the episode the viewer is
/// on, the one after it when they finished it, or the very first one for a
/// show they haven't started or have fully caught up with.
Episode episodeToPlay(
  MediaDetails details,
  List<WatchProgress> history, {
  DateTime? now,
}) {
  final last = history
      .where(
        (p) =>
            p.item.key == details.item.key &&
            p.season != null &&
            p.episode != null,
      )
      .firstOrNull;
  if (last != null) {
    if (!last.watched) {
      return Episode(
        season: last.season!,
        episode: last.episode!,
        title: last.episodeTitle ?? '',
      );
    }
    final next = episodeAfter(details, last.season!, last.episode!, now: now);
    if (next != null) return next;
  }
  return details.episodes.firstOrNull ??
      Episode(
        season: details.seasons.firstOrNull?.number ?? 1,
        episode: 1,
        title: '',
      );
}
