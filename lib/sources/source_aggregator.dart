import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../metadata/metadata_repository.dart';
import '../metadata/models.dart';
import '../metadata/tmdb_client.dart';
import 'models.dart';
import 'plugins/plugin_repos.dart';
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
    final addons = id == null
        ? const []
        : ref
              .read(addonsProvider)
              .where(
                (a) =>
                    a.enabled && a.servesStreams(request.item.type.stremio, id),
              )
              .toList();
    final torbox = ref.read(torboxProvider);
    final stremio = ref.read(stremioClientProvider);

    final jobs = <String, Future<List<StreamSource>> Function()>{
      for (final a in addons)
        a.name: () => stremio.streams(a, request.item.type.stremio, id!),
      ..._pluginJobs(),
    };
    if (jobs.isEmpty && id == null) {
      return const SourcesState(missingImdb: true);
    }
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
          if (torbox != null) {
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

  /// Provider scripts from plugin repositories: direct HTTP streams that
  /// work without TorBox or addons.
  Map<String, Future<List<StreamSource>> Function()> _pluginJobs() {
    final type = request.item.type == MediaType.movie ? 'movie' : 'tv';
    final repos = ref.read(pluginReposProvider);
    final cache = ref.read(pluginScriptCacheProvider);
    final runner = ref.read(jsPluginRunnerProvider);
    final jobs = <String, Future<List<StreamSource>> Function()>{};
    Future<String?>? tmdb;
    for (final repo in repos) {
      for (final s in repo.scrapers) {
        if (!repo.isEnabled(s) || !s.supportedTypes.contains(type)) continue;
        var name = s.name;
        if (jobs.containsKey(name)) name = '$name (${repo.name})';
        jobs[name] = () => _pluginSlots.run(() async {
          final id = await (tmdb ??= _tmdbId());
          if (id == null) {
            throw StateError('Needs a TMDB id (add a TMDB key in Settings)');
          }
          final code = await cache.get(repo.scriptUrl(s));
          final raw = await runner.run(
            code,
            tmdbId: id,
            mediaType: type,
            season: request.season,
            episode: request.episode,
          );
          return pluginStreamsToSources(s.name, raw);
        });
      }
    }
    return jobs;
  }

  Future<String?> _tmdbId() async {
    final item = request.item;
    if (item.id.startsWith('tmdb:')) return item.id.substring(5);
    final imdb = item.imdbId;
    if (imdb == null) return null;
    final meta = ref.read(metadataProvider);
    if (meta is TmdbClient) {
      final found = await meta.findByImdb(imdb);
      if (found != null && found.id.startsWith('tmdb:')) {
        return found.id.substring(5);
      }
    }
    // Cinemeta records carry the TMDB id for most titles.
    try {
      final r = await Dio().get<Map<String, dynamic>>(
        'https://v3-cinemeta.strem.io/meta/${item.type.stremio}/$imdb.json',
      );
      final v = (r.data?['meta'] as Map?)?['moviedb_id'];
      return v?.toString();
    } catch (_) {
      return null;
    }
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

/// Caps how many plugin scripts run at once: each runs on the UI isolate.
class _Slots {
  _Slots(this.max);
  final int max;
  int _busy = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() job) async {
    if (_busy >= max) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    _busy++;
    try {
      return await job();
    } finally {
      _busy--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }
}

final _pluginSlots = _Slots(4);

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
