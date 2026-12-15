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
