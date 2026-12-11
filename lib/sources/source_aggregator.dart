import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'stremio_addons.dart';
import 'torbox.dart';

enum ProviderState { loading, done, failed }

class ProviderStatus {
  const ProviderStatus(this.state, {this.count = 0, this.error});
  final ProviderState state;
  final int count;
  final String? error;
}

class SourcesState {
  const SourcesState({
    this.sources = const [],
    this.providers = const {},
    this.missingImdb = false,
  });

  /// Ranked best first.
  final List<StreamSource> sources;
  final Map<String, ProviderStatus> providers;

  /// No IMDb id, so addons and TorBox can't be queried.
  final bool missingImdb;

  bool get loading =>
      providers.values.any((p) => p.state == ProviderState.loading);
  bool get noProviders => providers.isEmpty && !missingImdb;
}

/// Queries every enabled source in parallel and streams results into the
/// UI as each one answers. Torrent results from addons are checked against
/// the TorBox cache so instant ones float to the top.
class SourcesNotifier extends Notifier<SourcesState> {
  SourcesNotifier(this.request);
  final StreamRequest request;

  final _byKey = <String, StreamSource>{};
  final _status = <String, ProviderStatus>{};
  bool _disposed = false;

  @override
  SourcesState build() {
    ref.onDispose(() => _disposed = true);
    final id = request.stremioId;
    if (id == null) return const SourcesState(missingImdb: true);

    final addons = ref
        .read(addonsProvider)
        .where(
          (a) => a.enabled && a.servesStreams(request.item.type.stremio, id),
        )
        .toList();
    final torbox = ref.read(torboxProvider);
    final stremio = ref.read(stremioClientProvider);

    final jobs = <String, Future<List<StreamSource>> Function()>{
      if (torbox != null) 'TorBox': () => torbox.search(request),
      for (final a in addons)
        a.name: () => stremio.streams(a, request.item.type.stremio, id),
    };
    for (final name in jobs.keys) {
      _status[name] = const ProviderStatus(ProviderState.loading);
    }
    // Start after build returns so state updates land.
    Future.microtask(() => _run(jobs, torbox));
    return SourcesState(providers: Map.of(_status));
  }

  Future<void> _run(
    Map<String, Future<List<StreamSource>> Function()> jobs,
    TorboxClient? torbox,
  ) async {
    await Future.wait(
      jobs.entries.map((e) async {
        try {
          final results = await e.value();
          if (_disposed) return;
          var added = 0;
          for (final s in results) {
            final existing = _byKey[s.dedupeKey];
            // Keep the better-described copy, but remember cache state.
            if (existing == null) {
              _byKey[s.dedupeKey] = s;
              added++;
            } else if (s.cached == true) {
              existing.cached = true;
            }
          }
          _status[e.key] = ProviderStatus(ProviderState.done, count: added);
          if (torbox != null && e.key != 'TorBox') {
            await _annotateCache(torbox, results);
          }
        } catch (err) {
          if (_disposed) return;
          _status[e.key] = ProviderStatus(
            ProviderState.failed,
            error: err.toString(),
          );
        }
        _emit();
      }),
    );
  }

  Future<void> _annotateCache(
    TorboxClient torbox,
    List<StreamSource> results,
  ) async {
    final unknown = results
        .where((s) => s.isTorrent && s.cached == null)
        .map((s) => s.infoHash!)
        .toSet();
    if (unknown.isEmpty) return;
    try {
      final cached = await torbox.checkCached(unknown);
      for (final s in _byKey.values) {
        if (s.isTorrent && unknown.contains(s.infoHash) && s.cached == null) {
          s.cached = cached.contains(s.infoHash);
        }
      }
    } catch (_) {
      // Cache check is best effort.
    }
  }

  void _emit() {
    if (_disposed) return;
    final ranked = _byKey.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    state = SourcesState(sources: ranked, providers: Map.of(_status));
  }
}

final sourcesProvider = NotifierProvider.autoDispose
    .family<SourcesNotifier, SourcesState, StreamRequest>(SourcesNotifier.new);

/// Turns a picked source into something the player can open.
class StreamResolver {
  StreamResolver(this._torbox);
  final TorboxClient? _torbox;

  Future<PlayableStream> resolve(StreamSource s, StreamRequest r) async {
    if (s.url != null) {
      return PlayableStream(
        url: s.url!,
        request: r,
        source: s,
        headers: s.headers,
      );
    }
    final torbox = _torbox;
    if (torbox == null) {
      throw const TorboxException(
        'This is a torrent result. Add your TorBox API key in Settings to stream it.',
      );
    }
    final url = await torbox.resolve(s, r);
    return PlayableStream(url: url, request: r, source: s);
  }
}

final streamResolverProvider = Provider<StreamResolver>(
  (ref) => StreamResolver(ref.watch(torboxProvider)),
);
