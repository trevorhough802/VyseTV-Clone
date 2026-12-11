import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast_io.dart';

import '../../metadata/models.dart';
import '../../sources/models.dart';
import '../library/library_store.dart';

/// Playback progress for one movie or episode.
class WatchProgress {
  const WatchProgress({
    required this.item,
    required this.position,
    required this.duration,
    required this.updatedAt,
    this.season,
    this.episode,
    this.episodeTitle,
  });

  final MediaItem item;
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  static const watchedThreshold = 0.9;

  double get fraction => duration.inMilliseconds <= 0
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  bool get watched => fraction >= watchedThreshold;

  /// Worth offering "resume": past the intro, not at the credits.
  bool get resumable => position.inSeconds > 30 && !watched;

  String get key => keyFor(item, season, episode);

  StreamRequest get request => StreamRequest(
    item: item,
    season: season,
    episode: episode,
    episodeTitle: episodeTitle,
  );

  static String keyFor(MediaItem item, int? season, int? episode) =>
      season == null ? item.key : '${item.key}:$season:$episode';

  Map<String, dynamic> toJson() => {
    'item': item.toJson(),
    'showKey': item.key,
    'season': season,
    'episode': episode,
    'episodeTitle': episodeTitle,
    'position': position.inMilliseconds,
    'duration': duration.inMilliseconds,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory WatchProgress.fromJson(Map<String, dynamic> j) => WatchProgress(
    item: MediaItem.fromJson((j['item'] as Map).cast<String, dynamic>()),
    season: j['season'] as int?,
    episode: j['episode'] as int?,
    episodeTitle: j['episodeTitle'] as String?,
    position: Duration(milliseconds: j['position'] as int),
    duration: Duration(milliseconds: j['duration'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(j['updatedAt'] as int),
  );
}

class HistoryStore {
  HistoryStore(this._db);
  final Database _db;
  final _store = stringMapStoreFactory.store('history');

  Future<WatchProgress?> get(StreamRequest r) async {
    final v = await _store
        .record(WatchProgress.keyFor(r.item, r.season, r.episode))
        .get(_db);
    return v == null ? null : WatchProgress.fromJson(v);
  }

  Future<void> save(WatchProgress p) =>
      _store.record(p.key).put(_db, p.toJson());

  Future<void> remove(String key) => _store.record(key).delete(_db);

  /// Removes every entry for a show (or a movie) from Continue watching.
  Future<void> removeShow(MediaItem item) => _store.delete(
    _db,
    finder: Finder(filter: Filter.equals('showKey', item.key)),
  );

  Stream<List<WatchProgress>> watchAll() => _store
      .query(finder: Finder(sortOrders: [SortOrder('updatedAt', false)]))
      .onSnapshots(_db)
      .map((s) => [for (final r in s) WatchProgress.fromJson(r.value)]);
}

final historyStoreProvider = Provider<HistoryStore>(
  (ref) => HistoryStore(ref.watch(databaseProvider)),
);

final historyProvider = StreamProvider<List<WatchProgress>>(
  (ref) => ref.watch(historyStoreProvider).watchAll(),
);

/// Progress keyed by [WatchProgress.key] for episode lists and cards.
final progressMapProvider = Provider<Map<String, WatchProgress>>((ref) {
  final all = ref.watch(historyProvider).value ?? const [];
  return {for (final p in all) p.key: p};
});

/// Continue watching: the latest unfinished entry per show or movie.
/// A finished episode is replaced by "next episode" only when the player
/// saved the next one, so we simply skip finished entries here.
final continueWatchingProvider = Provider<List<WatchProgress>>((ref) {
  final all = ref.watch(historyProvider).value ?? const [];
  final seen = <String>{};
  final out = <WatchProgress>[];
  for (final p in all) {
    if (!seen.add(p.item.key)) continue;
    if (!p.watched && p.position.inSeconds > 15) out.add(p);
  }
  return out;
});
