import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../metadata/metadata_repository.dart';
import '../details/season_pick.dart';
import '../library/episode_tracker.dart';
import '../library/library_store.dart';
import 'history_store.dart';

/// Next episodes the viewer removed from Continue watching, as
/// [WatchProgress.key]s. Only the card goes: their watch history stays, and
/// the show comes back once they watch another episode.
class NextUpHidden extends Notifier<Set<String>> {
  static const _max = 200;

  String get _prefsKey =>
      profileScoped('nextUpHidden', ref.read(currentProfileIdProvider));

  @override
  Set<String> build() {
    ref.watch(currentProfileIdProvider);
    return {...?ref.read(sharedPrefsProvider).getStringList(_prefsKey)};
  }

  void hide(String key) {
    final all = [
      for (final k in state)
        if (k != key) k,
      key,
    ];
    final kept = all.length > _max ? all.sublist(all.length - _max) : all;
    state = kept.toSet();
    ref.read(sharedPrefsProvider).setStringList(_prefsKey, kept);
  }
}

final nextUpHiddenProvider = NotifierProvider<NextUpHidden, Set<String>>(
  NextUpHidden.new,
);

const _maxShows = 8;
const _maxAge = Duration(days: 90);

/// Shows whose most recent episode was finished lately, newest first.
List<WatchProgress> finishedLately(List<WatchProgress> history, DateTime now) {
  final seen = <String>{};
  return [
    for (final p in history)
      if (p.season != null &&
          p.episode != null &&
          seen.add(p.item.key) &&
          p.watched &&
          now.difference(p.updatedAt) < _maxAge)
        p,
  ].take(_maxShows).toList();
}

/// [finishedLately], rebuilt only when a different episode is finished and
/// not on every progress save while something plays.
final _finishedProvider = Provider<List<WatchProgress>>((ref) {
  List<WatchProgress> read(AsyncValue<List<WatchProgress>> h) =>
      finishedLately(h.value ?? const [], DateTime.now());
  ref.watch(historyProvider.select((h) => read(h).map((p) => p.key).join('|')));
  return read(ref.read(historyProvider));
});

/// The next episode of each show the viewer is part-way through, so a
/// series doesn't drop off Home between episodes. Shows that are already
/// in the New episodes row are left to it.
final nextUpProvider = Provider<List<WatchProgress>>((ref) {
  final finished = ref.watch(_finishedProvider);
  if (finished.isEmpty) return const [];
  final hidden = ref.watch(nextUpHiddenProvider);
  final tracked = ref.watch(trackedShowsProvider);
  final inNewRow = {
    for (final n in ref.watch(newEpisodesProvider)) n.info.show.key,
  };
  // Until the schedules are in, a library show could still turn out to
  // belong in the New episodes row; wait rather than have it jump rows.
  final undecided = tracked.isLoading && !tracked.hasValue
      ? ref.watch(libraryKeysProvider)
      : const <String>{};
  final out = <WatchProgress>[];
  for (final p in finished) {
    final key = p.item.key;
    if (inNewRow.contains(key) || undecided.contains(key)) continue;
    final d = ref
        .watch(detailsProvider((type: p.item.type, id: p.item.id)))
        .value;
    if (d == null) continue;
    final next = episodeAfter(d, p.season!, p.episode!);
    if (next == null) continue;
    final entry = WatchProgress(
      item: p.item,
      season: next.season,
      episode: next.episode,
      episodeTitle: next.title.isEmpty ? null : next.title,
      position: Duration.zero,
      duration: Duration.zero,
      updatedAt: p.updatedAt,
    );
    if (!hidden.contains(entry.key)) out.add(entry);
  }
  return out;
});

/// The Continue watching row: unfinished titles plus next episodes, most
/// recently watched first.
final continueRowProvider = Provider<List<WatchProgress>>((ref) {
  final resume = ref.watch(continueWatchingProvider);
  final next = ref.watch(nextUpProvider);
  if (next.isEmpty) return resume;
  final keys = {for (final p in resume) p.item.key};
  return [
    ...resume,
    for (final p in next)
      if (!keys.contains(p.item.key)) p,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
});
