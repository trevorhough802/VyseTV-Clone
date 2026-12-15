import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../metadata/metadata_repository.dart';
import '../metadata/models.dart';
import '../metadata/tmdb_client.dart';
import 'models.dart';
import 'plugins/plugin_repos.dart';
import 'stremio_addons.dart';
import 'torbox.dart';
import 'torznab.dart';
import 'plugins/js_plugin_runner.dart';
import 'source_prefs.dart';
import '../core/diagnostics.dart';

enum ProviderState { loading, done, failed }

enum SourceKind { addon, plugin, indexer }

class ProviderStatus {
  const ProviderStatus(
    this.state, {
    this.count = 0,
    this.error,
    this.elapsed,
    this.kind = SourceKind.addon,
  });
  final ProviderState state;
  final int count;
  final String? error;

  /// How long the source took to answer.
  final Duration? elapsed;
  final SourceKind kind;
}

class SourcesState {
  const SourcesState({
    this.sources = const [],
    this.providers = const {},
    this.missingImdb = false,
    this.hidden = const [],
  });

  /// Ranked best first, after the user's source preferences.
  final List<StreamSource> sources;

  /// Sources the preferences hid (CAM, too big, excluded words...).
  final List<HiddenSource> hidden;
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
  final _pluginNames = <String>{};
  final _kinds = <String, SourceKind>{};
  final _status = <String, ProviderStatus>{};
  bool _disposed = false;

  @override
  SourcesState build() {
    ref.onDispose(() => _disposed = true);
    // Re-rank cached results right away when the preferences change.
    ref.listen(sourcePrefsProvider, (_, _) => _emit());
    // Keep results for a few minutes so reopening the picker (or coming
    // back from the player) is instant instead of searching again.
    final link = ref.keepAlive();
    Timer? release;
    ref.onCancel(() {
      if (cacheFor == Duration.zero) return link.close();
      release = Timer(cacheFor, link.close);
    });
    ref.onResume(() => release?.cancel());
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

    final indexers = ref.read(torznabProvider).where((i) => i.enabled);
    final torznab = ref.read(torznabClientProvider);
    final jobs = <String, Future<List<StreamSource>> Function()>{
      for (final a in addons)
        a.name: () => stremio.streams(a, request.item.type.stremio, id!),
      ..._pluginJobs(),
      for (final ix in indexers)
        if (torbox != null) ix.name: () => torznab.search(ix, request),
    };
    for (final ix in indexers) {
      _kinds[ix.name] = SourceKind.indexer;
    }
    for (final n in _pluginNames) {
      _kinds[n] = SourceKind.plugin;
    }
    diag.log(
      'Sources',
      'Searching ${request.label}: ${addons.length} addons, '
          '${_pluginNames.length} plugins, '
          '${torbox == null ? 0 : indexers.length} indexers'
          '${torbox == null ? ' (no TorBox key)' : ''}',
    );
    if (jobs.isEmpty && id == null) {
      return const SourcesState(missingImdb: true);
    }
    for (final name in jobs.keys) {
      _status[name] = ProviderStatus(
        ProviderState.loading,
        kind: _kinds[name] ?? SourceKind.addon,
      );
    }
    // Start after build returns so state updates land.
    Future.microtask(() => _run(jobs, torbox));
    return SourcesState(providers: Map.of(_status));
  }

  /// How long one addon or plugin may take before it is marked as timed
  /// out. Results from everyone else keep arriving in the meantime.
  /// How long results stay cached after the picker closes.
  static Duration cacheFor = const Duration(minutes: 10);

  static const addonTimeout = Duration(seconds: 15);
  static const pluginTimeout = Duration(seconds: 20);

  Future<void> _run(
    Map<String, Future<List<StreamSource>> Function()> jobs,
    TorboxClient? torbox,
  ) async {
    final all = Stopwatch()..start();
    await Future.wait(
      jobs.entries.map((e) async {
        final kind = _kinds[e.key] ?? SourceKind.addon;
        final sw = Stopwatch()..start();
        try {
          final results = await e.value().timeout(
            kind == SourceKind.addon ? addonTimeout : pluginTimeout,
            onTimeout: () => throw TimeoutException('Timed out'),
          );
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
          _status[e.key] = ProviderStatus(
            ProviderState.done,
            count: added,
            elapsed: sw.elapsed,
            kind: kind,
          );
          diag.log(
            'Sources',
            '${e.key} (${kind.name}): ${results.length} results '
                '($added new) in ${elapsed(sw)}',
          );
          // Show these results right away; the TorBox cache check only
          // re-ranks them when it answers.
          _emit();
          if (torbox != null && results.any((s) => s.isTorrent)) {
            final c = Stopwatch()..start();
            await _annotateCache(torbox, results);
            diag.log('TorBox', 'Cache check for ${e.key} in ${elapsed(c)}');
            _emit();
          }
        } catch (err) {
          if (_disposed) return;
          final msg = err is TimeoutException
              ? 'Timed out after ${elapsed(sw)}'
              : _describe(err);
          _status[e.key] = ProviderStatus(
            ProviderState.failed,
            error: msg,
            elapsed: sw.elapsed,
            kind: kind,
          );
          diag.warn('Sources', '${e.key} (${kind.name}) failed: $msg');
          _emit();
        }
      }),
    );
    diag.log(
      'Sources',
      'All sources answered in ${elapsed(all)}: ${_byKey.length} streams',
    );
    if (_disposed) return;
    final hidden = state.hidden;
    if (hidden.isNotEmpty) {
      diag.log(
        'Sources',
        'Preferences hid ${hidden.length}: ${describeHidden(hidden)}',
      );
    }
  }

  static String _describe(Object err) {
    if (err is DioException) {
      final code = err.response?.statusCode;
      return [
        err.type.name,
        if (code != null) 'HTTP $code',
        if (err.message != null) err.message!,
      ].join(' · ');
    }
    return err.toString();
  }

  /// Provider scripts from plugin repositories: direct HTTP streams that
  /// work without TorBox or addons.
  Map<String, Future<List<StreamSource>> Function()> _pluginJobs() {
    final type = request.item.type == MediaType.movie ? 'movie' : 'tv';
    final repos = ref.read(pluginReposProvider);
    final cache = ref.read(pluginScriptCacheProvider);
    final jobs = <String, Future<List<StreamSource>> Function()>{};
    Future<String?>? tmdb;
    for (final repo in repos) {
      for (final s in repo.scrapers) {
        if (!repo.isEnabled(s) || !s.supportedTypes.contains(type)) continue;
        var name = s.name;
        if (jobs.containsKey(name)) name = '$name (${repo.name})';
        _pluginNames.add(name);
        jobs[name] = () async {
          // Download the script and look up the TMDB id before taking a
          // slot, so slots are only held while scripts actually run.
          final script = cache.get(repo.scriptUrl(s));
          final id = await (tmdb ??= _tmdbId());
          if (id == null) {
            throw StateError('Needs a TMDB id (add a TMDB key in Settings)');
          }
          final code = await script;
          return _pluginSlots.run(() async {
            final raw = await JsPluginRunner.runIsolated(
              code,
              tmdbId: id,
              mediaType: type,
              season: request.season,
              episode: request.episode,
              timeout: pluginTimeout,
            );
            return pluginStreamsToSources(s.name, raw);
          });
        };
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
      final found = await meta
          .findByImdb(imdb)
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (found != null && found.id.startsWith('tmdb:')) {
        return found.id.substring(5);
      }
    }
    // Cinemeta records carry the TMDB id for most titles.
    try {
      final r =
          await Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
            ),
          ).get<Map<String, dynamic>>(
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
        .map((s) => s.infoHash!.toLowerCase())
        .toSet();
    if (unknown.isEmpty) return;
    try {
      final checked = <String>{};
      final cached = await torbox.checkCached(unknown, checked: checked);
      if (checked.length < unknown.length) {
        diag.warn(
          'TorBox',
          'Cache check answered for ${checked.length} of ${unknown.length}',
        );
      }
      for (final s in _byKey.values) {
        // Hashes TorBox couldn't check stay unknown rather than "not cached".
        if (s.isTorrent &&
            checked.contains(s.infoHash?.toLowerCase()) &&
            s.cached == null) {
          s.cached = cached.contains(s.infoHash!.toLowerCase());
        }
      }
    } catch (e) {
      diag.warn('TorBox', 'Cache check failed: ${_describe(e)}');
    }
  }

  void _emit() {
    if (_disposed) return;
    final ranked = rankSources(_byKey.values, ref.read(sourcePrefsProvider));
    state = SourcesState(
      sources: ranked.visible,
      hidden: ranked.hidden,
      providers: Map.of(_status),
      missingImdb: state.missingImdb,
    );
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

/// Scripts mostly wait on the network, so a generous cap keeps them from
/// queueing behind each other without flooding the UI isolate.
final _pluginSlots = _Slots(10);

final sourcesProvider = NotifierProvider.autoDispose
    .family<SourcesNotifier, SourcesState, StreamRequest>(SourcesNotifier.new);

/// Turns a picked source into something the player can open.
///
/// Results are remembered for a while, so a source resolved in the
/// background (the Sources panel pre-resolves the best one) opens at once
/// when it is picked, and replaying it skips the TorBox round trips.
class StreamResolver {
  StreamResolver(this._torbox);
  final TorboxClient? _torbox;

  static final _cache = <String, (DateTime, Future<PlayableStream>)>{};

  @visibleForTesting
  static int get cacheSize => _cache.length;

  @visibleForTesting
  static void clearCache() => _cache.clear();
  static const _ttl = Duration(minutes: 45);

  static String _key(StreamSource s, StreamRequest r) =>
      '${s.dedupeKey}|${r.item.key}|${r.season}|${r.episode}';

  /// True when [s] is already resolved (or resolving).
  bool isWarm(StreamSource s, StreamRequest r) {
    final hit = _cache[_key(s, r)];
    return hit != null && DateTime.now().difference(hit.$1) < _ttl;
  }

  Future<PlayableStream> resolve(StreamSource s, StreamRequest r) {
    final key = _key(s, r);
    final now = DateTime.now();
    // Drop expired links so the cache doesn't grow for the whole session.
    _cache.removeWhere((_, v) => now.difference(v.$1) >= _ttl);
    final hit = _cache[key];
    if (hit != null) return hit.$2;
    final future = _resolve(s, r);
    final entry = (now, future);
    _cache[key] = entry;
    future.catchError((Object _) {
      // Only forget this attempt, never a newer one for the same source.
      if (identical(_cache[key], entry)) _cache.remove(key);
      return PlayableStream(url: '', request: r, source: s);
    });
    return future;
  }

  Future<PlayableStream> _resolve(StreamSource s, StreamRequest r) async {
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
