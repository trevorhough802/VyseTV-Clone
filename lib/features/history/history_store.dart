import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast_io.dart';

import '../../core/profiles.dart';
import '../../metadata/models.dart';
import '../../sources/models.dart';
import '../../sync/simkl.dart';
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
    this.remoteId,
  });

  final MediaItem item;

  /// Simkl playback id when this entry came from Simkl (only a percentage
  /// is known then, not real times).
  final int? remoteId;
  bool get isRemote => remoteId != null;

  /// The episode after a finished one, not started yet.
  bool get isNext => !isRemote && position == Duration.zero;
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

  /// Like [WatchProgress.fromJson] but returns null for a record that
  /// can't be read (written by an older build, or half-written when the
  /// app was killed), so one bad entry can't take down Continue watching
  /// and every progress bar with it.
  static WatchProgress? tryParse(Map<String, Object?> j) {
    try {
      return WatchProgress.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  factory WatchProgress.fromJson(Map<String, dynamic> j) => WatchProgress(
    item: MediaItem.fromJson((j['item'] as Map).cast<String, dynamic>()),
    season: j['season'] as int?,
    episode: j['episode'] as int?,
    episodeTitle: j['episodeTitle'] as String?,
    position: Duration(milliseconds: (j['position'] as num).toInt()),
    duration: Duration(milliseconds: (j['duration'] as num).toInt()),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      (j['updatedAt'] as num).toInt(),
    ),
  );
}

class HistoryStore {
  HistoryStore(this._db, [String profileId = Profile.defaultId])
    : _store = stringMapStoreFactory.store(profileScoped('history', profileId));
  final Database _db;
  final StoreRef<String, Map<String, Object?>> _store;

  Future<WatchProgress?> get(StreamRequest r) async {
    final v = await _store
        .record(WatchProgress.keyFor(r.item, r.season, r.episode))
        .get(_db);
    return v == null ? null : WatchProgress.tryParse(v);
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
      .map((s) => [for (final r in s) ?WatchProgress.tryParse(r.value)]);
}

final historyStoreProvider = Provider<HistoryStore>(
  (ref) => HistoryStore(
    ref.watch(databaseProvider),
    ref.watch(currentProfileIdProvider),
  ),
);

final historyProvider = StreamProvider<List<WatchProgress>>(
  (ref) => ref.watch(historyStoreProvider).watchAll(),
);

/// Progress keyed by [WatchProgress.key] for episode lists and cards.
final progressMapProvider = Provider<Map<String, WatchProgress>>((ref) {
  final all = ref.watch(historyProvider).value ?? const [];
  return {for (final p in all) p.key: p};
});

/// Continue watching from local history: the latest unfinished entry per
/// show or movie.
final localContinueWatchingProvider = Provider<List<WatchProgress>>((ref) {
  final all = ref.watch(historyProvider).value ?? const [];
  final seen = <String>{};
  final out = <WatchProgress>[];
  for (final p in all) {
    if (!seen.add(p.item.key)) continue;
    if (!p.watched && p.position.inSeconds > 15) out.add(p);
  }
  return out;
});

/// Continue watching. With Simkl connected it comes from Simkl's paused
/// playbacks (so it follows the user across devices); anything played here
/// more recently than Simkl knows about is merged in on top.
final continueWatchingProvider = Provider<List<WatchProgress>>((ref) {
  final local = ref.watch(localContinueWatchingProvider);
  if (!ref.watch(simklConnectedProvider)) return local;
  final remote = ref.watch(simklPlaybackProvider).value;
  if (remote == null) return local;
  final byShow = <String, WatchProgress>{};
  for (final p in remote) {
    byShow.putIfAbsent(p.item.key, () => p);
  }
  for (final p in local) {
    final r = byShow[p.item.key];
    if (r == null || p.updatedAt.isAfter(r.updatedAt)) byShow[p.item.key] = p;
  }
  return byShow.values.toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
});
