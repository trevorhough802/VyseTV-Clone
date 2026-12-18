import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics.dart';
import '../core/profiles.dart';
import '../core/settings.dart';
import '../features/history/history_store.dart';
import '../features/library/library_store.dart';
import '../metadata/models.dart';
import '../sources/models.dart';

/// Simkl (simkl.com) tracking: device sign-in, the user's watchlist as the
/// Library, paused playbacks as Continue watching, and scrobbling.
///
/// Uses Simkl AUTH V2 (OAuth device flow): the app shows a short code, the
/// user approves it at simkl.com/pin, and we get an access token (7 days)
/// plus a refresh token (180 days, renewed on use). Needs a V2 client id
/// from simkl.com/settings/developer, set in Settings or at build time with
/// `--dart-define=SIMKL_CLIENT_ID=...`.
const _api = 'https://api.simkl.com';
const _appName = 'cinevora';
const _appVersion = '1.0';

class SimklException implements Exception {
  SimklException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Signed-in state, persisted in shared preferences.
class SimklSession {
  const SimklSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.user,
  });

  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;
  final String? user;

  bool get expired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(hours: 1)));

  Map<String, dynamic> toJson() => {
    'access': accessToken,
    'refresh': refreshToken,
    'expires': expiresAt.millisecondsSinceEpoch,
    'user': user,
  };

  static SimklSession? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return SimklSession(
        accessToken: j['access'] as String,
        refreshToken: j['refresh'] as String?,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(j['expires'] as int),
        user: j['user'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  SimklSession copyWith({String? user}) => SimklSession(
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    user: user ?? this.user,
  );
}

/// A code for the user to approve at [verificationUri].
class SimklDeviceCode {
  const SimklDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresIn,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final String? verificationUriComplete;
  final Duration expiresIn;
  final Duration interval;
}

/// Thin HTTP client for the endpoints Cinevora uses.
class SimklApi {
  SimklApi(this.clientId, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              validateStatus: (_) => true,
              headers: {'User-Agent': '$_appName/$_appVersion'},
            ),
          );

  final String clientId;
  final Dio _dio;

  Map<String, dynamic> get _common => {
    'client_id': clientId,
    'app-name': _appName,
    'app-version': _appVersion,
  };

  Future<SimklDeviceCode> startDevice() async {
    final r = await _dio.post<dynamic>(
      '$_api/oauth2/device',
      data: {'client_id': clientId, 'scope': 'media:read media:write'},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final j = _map(r.data);
    if (r.statusCode != 200 || j['user_code'] == null) {
      throw SimklException(
        r.statusCode == 401
            ? 'Simkl rejected the client id. It must be an AUTH V2 app from '
                  'simkl.com/settings/developer.'
            : 'Simkl sign-in failed (${j['error'] ?? r.statusCode}).',
      );
    }
    return SimklDeviceCode(
      deviceCode: '${j['device_code']}',
      userCode: '${j['user_code']}',
      verificationUri: '${j['verification_uri'] ?? 'https://simkl.com/pin'}',
      verificationUriComplete: j['verification_uri_complete'] as String?,
      expiresIn: Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 900),
      interval: Duration(seconds: (j['interval'] as num?)?.toInt() ?? 5),
    );
  }

  /// One poll. Returns null while pending; throws on a final error.
  /// [onSlowDown] is called when Simkl asks us to back off.
  Future<SimklSession?> pollDevice(
    String deviceCode, {
    VoidCallback? onSlowDown,
  }) async {
    final r = await _dio.post<dynamic>(
      '$_api/oauth2/token',
      data: {
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'client_id': clientId,
        'device_code': deviceCode,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final j = _map(r.data);
    if (r.statusCode == 200 && j['access_token'] != null) return _session(j);
    switch (j['error']) {
      case 'authorization_pending':
        return null;
      case 'slow_down':
        onSlowDown?.call();
        return null;
      case 'expired_token':
        throw SimklException('The code expired. Start again.');
      default:
        throw SimklException(
          'Simkl sign-in failed (${j['error'] ?? r.statusCode}).',
        );
    }
  }

  Future<SimklSession> refresh(SimklSession s) async {
    final r = await _dio.post<dynamic>(
      '$_api/oauth2/token',
      data: {
        'grant_type': 'refresh_token',
        'client_id': clientId,
        'refresh_token': s.refreshToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final j = _map(r.data);
    if (r.statusCode != 200 || j['access_token'] == null) {
      throw SimklException('Simkl session expired. Sign in again.');
    }
    return _session(j, fallbackRefresh: s.refreshToken, user: s.user);
  }

  SimklSession _session(
    Map<String, dynamic> j, {
    String? fallbackRefresh,
    String? user,
  }) => SimklSession(
    accessToken: '${j['access_token']}',
    refreshToken: (j['refresh_token'] as String?) ?? fallbackRefresh,
    expiresAt: DateTime.now().add(
      Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 7 * 86400),
    ),
    user: user,
  );

  Future<Response<dynamic>> get(
    String token,
    String path, [
    Map<String, dynamic>? query,
  ]) => _dio.get<dynamic>(
    '$_api$path',
    queryParameters: {..._common, ...?query},
    options: Options(headers: {'Authorization': 'Bearer $token'}),
  );

  Future<Response<dynamic>> post(String token, String path, Object body) =>
      _dio.post<dynamic>(
        '$_api$path',
        data: body,
        queryParameters: _common,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer $token'},
        ),
      );

  Future<Response<dynamic>> delete(String token, String path) =>
      _dio.delete<dynamic>(
        '$_api$path',
        queryParameters: _common,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

  static Map<String, dynamic> _map(Object? data) {
    if (data is Map) return data.cast<String, dynamic>();
    if (data is String && data.isNotEmpty) {
      try {
        final d = jsonDecode(data);
        if (d is Map) return d.cast<String, dynamic>();
      } catch (_) {}
    }
    return const {};
  }
}

/// Converts a Simkl `show`/`movie`/`anime` object to a [MediaItem] that the
/// rest of the app can open (IMDb id when known, else TMDB).
MediaItem? simklToItem(Map<String, dynamic> m, MediaType type) {
  final ids = (m['ids'] as Map?)?.cast<String, dynamic>() ?? const {};
  final imdb = ids['imdb'] as String?;
  final tmdb = ids['tmdb']?.toString();
  final id = imdb != null && imdb.startsWith('tt')
      ? imdb
      : (tmdb != null && tmdb.isNotEmpty ? 'tmdb:$tmdb' : null);
  if (id == null) return null;
  final poster = m['poster'] as String?;
  final fanart = m['fanart'] as String?;
  return MediaItem(
    id: id,
    type: type,
    title: '${m['title'] ?? ''}',
    imdbId: imdb,
    year: (m['year'] as num?)?.toInt(),
    posterUrl: poster == null
        ? null
        : 'https://simkl.in/posters/${poster}_m.jpg',
    backdropUrl: fanart == null
        ? null
        : 'https://simkl.in/fanart/${fanart}_medium.jpg',
  );
}

/// Simkl ids payload for an item: IMDb or TMDB.
Map<String, dynamic> simklIds(MediaItem item) => {
  if (item.imdbId != null) 'imdb': item.imdbId,
  if (item.id.startsWith('tt') && item.imdbId == null) 'imdb': item.id,
  if (item.id.startsWith('tmdb:')) 'tmdb': int.tryParse(item.id.substring(5)),
};

/// The signed-in session plus everything that talks to Simkl.
class SimklNotifier extends Notifier<SimklSession?> {
  static const _envClient = String.fromEnvironment('SIMKL_CLIENT_ID');
  static const _prefKey = 'simklSession';

  String get clientId {
    final s = ref.read(settingsProvider).simklClientId;
    return s.isNotEmpty ? s : _envClient;
  }

  SimklApi get api => ref.read(simklApiFactoryProvider)(clientId);

  /// The refresh in flight, shared by every caller that needs a token at the
  /// same time. Simkl rotates refresh tokens, so two parallel refreshes with
  /// the same token would leave the second one rejected and the session
  /// stuck on an expired access token.
  Future<String?>? _refreshing;

  @override
  SimklSession? build() {
    return SimklSession.fromJson(
      ref
          .watch(sharedPrefsProvider)
          .getString(
            profileScoped(_prefKey, ref.watch(currentProfileIdProvider)),
          ),
    );
  }

  bool get hasClientId => clientId.isNotEmpty;

  void _save(SimklSession? s) {
    final p = ref.read(sharedPrefsProvider);
    final key = profileScoped(_prefKey, ref.read(currentProfileIdProvider));
    s == null ? p.remove(key) : p.setString(key, jsonEncode(s.toJson()));
    state = s;
  }

  Future<void> signedIn(SimklSession s) async {
    _save(s);
    try {
      final r = await api.get(s.accessToken, '/users/settings');
      // Some Simkl responses come back as text/plain JSON strings.
      final user = (SimklApi._map(r.data)['user'] as Map?)?['name'];
      if (user is String && user.isNotEmpty && state == s) {
        _save(s.copyWith(user: user));
      }
    } catch (e) {
      diag.warn('Simkl', 'Could not load the account name: $e');
    }
  }

  void signOut() => _save(null);

  /// A valid access token, refreshing it when it is about to expire.
  Future<String?> token() async {
    final s = state;
    if (s == null) return null;
    if (!s.expired || s.refreshToken == null) return s.accessToken;
    return _refreshing ??= _refresh(s).whenComplete(() => _refreshing = null);
  }

  Future<String?> _refresh(SimklSession s) async {
    try {
      final fresh = await api.refresh(s);
      // Signed out or switched profile meanwhile: don't resurrect it.
      if (state?.accessToken != s.accessToken) return state?.accessToken;
      _save(fresh.copyWith(user: s.user));
      return fresh.accessToken;
    } catch (e) {
      diag.warn('Simkl', 'Token refresh failed: $e');
      return s.accessToken;
    }
  }

  /// Logs a failed write (watchlist, scrobble) to Diagnostics, since these
  /// run in the background and would otherwise fail without a trace.
  void _check(Response<dynamic> r, String what) {
    final code = r.statusCode ?? 0;
    if (code >= 200 && code < 300) return;
    final err = SimklApi._map(r.data)['error'];
    diag.warn('Simkl', '$what failed (${err ?? code}).');
  }

  // ---- Library (watchlist) ----

  Future<List<LibraryEntry>> fetchLibrary() async {
    final t = await token();
    if (t == null) return const [];
    final r = await api.get(t, '/sync/all-items/', {'extended': 'full'});
    if (r.statusCode != 200) {
      throw SimklException('Simkl library failed (${r.statusCode}).');
    }
    final data = r.data is Map ? (r.data as Map).cast<String, dynamic>() : {};
    final out = <LibraryEntry>[];
    void take(String key, String field, MediaType type) {
      for (final e in (data[key] as List? ?? const [])) {
        if (e is! Map) continue;
        final status = e['status'] as String?;
        if (status == 'dropped' || status == 'completed') continue;
        final m = (e[field] as Map?)?.cast<String, dynamic>();
        final item = m == null ? null : simklToItem(m, type);
        if (item == null) continue;
        final added =
            DateTime.tryParse(
              '${e['added_to_watchlist_at'] ?? e['last_watched_at'] ?? ''}',
            ) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        out.add(LibraryEntry(item, added));
      }
    }

    take('movies', 'movie', MediaType.movie);
    take('shows', 'show', MediaType.series);
    take('anime', 'show', MediaType.series);
    out.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return out;
  }

  Future<void> addToWatchlist(MediaItem item) async {
    final t = await token();
    if (t == null) return;
    final key = item.type == MediaType.movie ? 'movies' : 'shows';
    _check(
      await api.post(t, '/sync/add-to-list', {
        key: [
          {'to': 'plantowatch', 'title': item.title, 'ids': simklIds(item)},
        ],
      }),
      'Adding "${item.title}" to the watchlist',
    );
  }

  Future<void> removeFromWatchlist(MediaItem item) async {
    final t = await token();
    if (t == null) return;
    final key = item.type == MediaType.movie ? 'movies' : 'shows';
    _check(
      await api.post(t, '/sync/history/remove', {
        key: [
          {'ids': simklIds(item)},
        ],
      }),
      'Removing "${item.title}" from the watchlist',
    );
  }

  // ---- Continue watching (paused playbacks) ----

  Future<List<WatchProgress>> fetchPlayback() async {
    final t = await token();
    if (t == null) return const [];
    final r = await api.get(t, '/sync/playback');
    if (r.statusCode != 200 || r.data is! List) {
      throw SimklException('Simkl playback failed (${r.statusCode}).');
    }
    final out = <WatchProgress>[];
    for (final e in r.data as List) {
      if (e is! Map) continue;
      final movie = (e['movie'] as Map?)?.cast<String, dynamic>();
      final show = ((e['show'] ?? e['anime']) as Map?)?.cast<String, dynamic>();
      final item = movie != null
          ? simklToItem(movie, MediaType.movie)
          : show != null
          ? simklToItem(show, MediaType.series)
          : null;
      if (item == null) continue;
      final ep = (e['episode'] as Map?)?.cast<String, dynamic>();
      final pct = ((e['progress'] as num?) ?? 0).toDouble().clamp(0, 100);
      out.add(
        WatchProgress(
          item: item,
          season: (ep?['season'] as num?)?.toInt(),
          episode: (ep?['number'] as num?)?.toInt(),
          episodeTitle: ep?['title'] as String?,
          // Simkl only knows a percentage.
          position: Duration(milliseconds: (pct * 1000).round()),
          duration: const Duration(seconds: 100),
          updatedAt: DateTime.tryParse('${e['paused_at']}') ?? DateTime.now(),
          remoteId: (e['id'] as num?)?.toInt(),
        ),
      );
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<void> deletePlayback(int id) async {
    final t = await token();
    if (t == null) return;
    _check(await api.delete(t, '/sync/playback/$id'), 'Clearing a playback');
  }

  // ---- Scrobble ----

  Future<void> scrobble(
    String action,
    StreamRequest r,
    double progressPct,
  ) async {
    final t = await token();
    if (t == null) return;
    final item = r.item;
    final body = <String, dynamic>{
      'progress': double.parse(progressPct.clamp(0, 100).toStringAsFixed(2)),
      if (r.isEpisode) ...{
        'show': {
          'title': item.title,
          if (item.year != null) 'year': item.year,
          'ids': simklIds(item),
        },
        'episode': {'season': r.season, 'number': r.episode},
      } else
        'movie': {
          'title': item.title,
          if (item.year != null) 'year': item.year,
          'ids': simklIds(item),
        },
    };
    try {
      _check(await api.post(t, '/scrobble/$action', body), 'Scrobble $action');
    } catch (e) {
      diag.warn('Simkl', 'Scrobble $action failed: $e');
    }
  }
}

/// Builds the HTTP client for a client id. Overridden in tests.
final simklApiFactoryProvider = Provider<SimklApi Function(String clientId)>(
  (ref) =>
      (id) => SimklApi(id),
);

final simklProvider = NotifierProvider<SimklNotifier, SimklSession?>(
  SimklNotifier.new,
);

final simklConnectedProvider = Provider<bool>(
  (ref) => ref.watch(simklProvider.select((s) => s != null)),
);

/// The user's Simkl watchlist, loaded on sign-in and on refresh, and
/// updated in place when the user adds or removes a title here.
class SimklLibraryNotifier extends AsyncNotifier<List<LibraryEntry>> {
  @override
  Future<List<LibraryEntry>> build() async {
    if (!ref.watch(simklProvider.select((s) => s != null))) return const [];
    return ref.read(simklProvider.notifier).fetchLibrary();
  }

  void replace(List<LibraryEntry> entries) => state = AsyncData(entries);
}

final simklLibraryProvider =
    AsyncNotifierProvider<SimklLibraryNotifier, List<LibraryEntry>>(
      SimklLibraryNotifier.new,
    );

/// The user's paused playbacks on Simkl.
final simklPlaybackProvider = FutureProvider<List<WatchProgress>>((ref) async {
  if (!ref.watch(simklProvider.select((s) => s != null))) return const [];
  return ref.read(simklProvider.notifier).fetchPlayback();
});

/// Reports playback to Simkl on user actions only (play, pause, stop), as
/// Simkl asks, and never more than once per state change.
class SimklScrobbler {
  SimklScrobbler(this._simkl, this.request);
  final SimklNotifier _simkl;
  final StreamRequest request;
  String? _last;
  DateTime _lastAt = DateTime(0);

  void playing(bool playing, double pct) {
    final action = playing ? 'start' : 'pause';
    // Simkl locks a user for 20 s; skip repeats inside that window.
    if (action == _last &&
        DateTime.now().difference(_lastAt) < const Duration(seconds: 20)) {
      return;
    }
    _send(action, pct);
  }

  void stop(double pct) {
    if (_last == 'stop' || _last == null) return;
    _send('stop', pct);
  }

  void _send(String action, double pct) {
    _last = action;
    _lastAt = DateTime.now();
    unawaited(_simkl.scrobble(action, request, pct));
  }
}
