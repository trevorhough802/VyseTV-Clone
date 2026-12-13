import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/diagnostics.dart';

/// Direct stream URLs for a YouTube trailer, ready for media_kit.
class TrailerStream {
  const TrailerStream({
    required this.video,
    this.audio,
    this.width,
    this.height,
    this.headers = const {},
    this.client = '',
  });

  /// Request headers the stream expects (the resolving client's agent).
  final Map<String, String> headers;

  /// Which YouTube client produced it, for diagnostics.
  final String client;

  /// Video: adaptive video-only, an HLS playlist, or a muxed file.
  final Uri video;

  /// Separate audio track for adaptive streams; null when [video] has audio.
  final Uri? audio;
  final int? width;
  final int? height;

  double get aspectRatio => (width != null && height != null && height! > 0)
      ? width! / height!
      : 16 / 9;
}

/// Resolves YouTube keys to playable streams.
///
/// YouTube changes often, so this tries several player clients in turn and
/// checks that the chosen URL actually serves bytes before using it:
/// adaptive H.264 (hardware-decodes everywhere), then HLS, then muxed.
class YoutubeTrailers {
  YoutubeTrailers({this.maxHeight = 1080, Dio? dio}) : _dio = dio ?? Dio();

  final int maxHeight;
  final Dio _dio;
  final _yt = YoutubeExplode();
  final _cache = <String, TrailerStream?>{};

  /// visionOS client: in late 2026 one of the few that still returns
  /// playable streams without a proof-of-origin token.
  static final _visionOs = YoutubeApiClient({
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '0.1',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice14,1',
        'osName': 'visionOS',
        'osVersion': '1.3.21O771',
        'userAgent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

  static const _vrAgent =
      'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; '
      'Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';

  /// Clients tried together; each name maps to the agent its stream URLs
  /// are fetched with.
  static final _clients = <(String, YoutubeApiClient)>[
    ('ios', YoutubeApiClient.ios),
    ('visionos', _visionOs),
    ('android_vr', YoutubeApiClient.androidVr),
    ('tv', YoutubeApiClient.tv),
    ('android', YoutubeApiClient.androidSdkless),
    ('safari', YoutubeApiClient.safari),
  ];

  static String? _agentOf(String name, YoutubeApiClient c) {
    if (name == 'android_vr') return _vrAgent;
    final ua =
        ((c.payload['context'] as Map?)?['client'] as Map?)?['userAgent'];
    return ua is String ? ua.replaceAll(',gzip(gfe)', '') : null;
  }

  final _inflight = <String, Future<TrailerStream?>>{};

  /// Asks several player clients at once and takes the first that yields
  /// a stream that actually serves bytes. YouTube keeps breaking individual
  /// clients, so one working is enough.
  Future<TrailerStream?> resolve(String key) {
    if (_cache.containsKey(key)) return Future.value(_cache[key]);
    return _inflight.putIfAbsent(key, () async {
      final sw = Stopwatch()..start();
      var r = await _race(key, requireWatchPage: false);
      // Some clients only work with the watch page's visitor data.
      r ??= await _race(key, requireWatchPage: true);
      if (r == null) {
        diag.warn('Trailers', '$key: no client worked (${elapsed(sw)})');
      } else {
        diag.log(
          'Trailers',
          '$key via ${r.client} in ${elapsed(sw)} '
              '(${r.audio == null ? 'muxed' : 'separate audio'}, ${r.height}p)',
        );
      }
      _cache[key] = r;
      _inflight.remove(key);
      return r;
    });
  }

  Future<TrailerStream?> _race(String key, {required bool requireWatchPage}) {
    final done = Completer<TrailerStream?>();
    var pending = _clients.length;
    for (final (name, client) in _clients) {
      () async {
        try {
          final m = await _yt.videos.streams
              .getManifest(
                key,
                ytClients: [client],
                requireWatchPage: requireWatchPage,
              )
              .timeout(const Duration(seconds: 10));
          final ua = _agentOf(name, client);
          final pick = _pick(m, name, {'User-Agent': ?ua});
          if (pick == null) {
            diag.log('Trailers', '$key via $name: no usable formats');
          } else if (await _reachable(pick.video, pick.headers)) {
            if (!done.isCompleted) done.complete(pick);
          } else {
            diag.log('Trailers', '$key via $name: stream URL refused');
          }
        } catch (e) {
          final msg = '$e'.split('\n').first;
          diag.log('Trailers', '$key via $name: $msg');
        } finally {
          if (--pending == 0 && !done.isCompleted) done.complete(null);
        }
      }();
    }
    return done.future;
  }

  /// Prefers streams with sound in one file (HLS, then muxed MP4), which
  /// media_kit plays reliably; falls back to separate video and audio.
  TrailerStream? _pick(
    StreamManifest m,
    String client,
    Map<String, String> headers,
  ) {
    final hls =
        m.hls
            .whereType<HlsMuxedStreamInfo>()
            .where((h) => h.videoResolution.height <= maxHeight)
            .toList()
          ..sort(
            (a, b) =>
                b.videoResolution.height.compareTo(a.videoResolution.height),
          );
    if (hls.isNotEmpty) {
      final h = hls.first;
      return TrailerStream(
        video: h.url,
        width: h.videoResolution.width,
        height: h.videoResolution.height,
        headers: headers,
        client: client,
      );
    }
    final videos =
        m.videoOnly
            .where(
              (v) =>
                  v.videoResolution.height <= maxHeight &&
                  v.container == StreamContainer.mp4,
            )
            .toList()
          ..sort((a, b) {
            int score(VideoOnlyStreamInfo v) =>
                (v.videoCodec.startsWith('avc1') ? 100000 : 0) +
                v.videoResolution.height;
            return score(b).compareTo(score(a));
          });
    final audios =
        m.audioOnly.where((a) => a.container == StreamContainer.mp4).toList()
          ..sort(
            (a, b) =>
                b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
          );
    // A muxed 720p/360p file beats separate streams below 1080p.
    if (m.muxed.isNotEmpty &&
        (videos.isEmpty ||
            audios.isEmpty ||
            videos.first.videoResolution.height <= 720)) {
      final mx = m.muxed.withHighestBitrate();
      return TrailerStream(
        video: mx.url,
        width: mx.videoResolution.width,
        height: mx.videoResolution.height,
        headers: headers,
        client: client,
      );
    }
    if (videos.isNotEmpty) {
      final v = videos.first;
      return TrailerStream(
        video: v.url,
        audio: audios.firstOrNull?.url,
        width: v.videoResolution.width,
        height: v.videoResolution.height,
        headers: headers,
        client: client,
      );
    }
    return null;
  }

  /// A 2-byte ranged GET: googlevideo answers 403 for blocked URLs.
  Future<bool> _reachable(Uri url, Map<String, String> headers) async {
    // HLS playlists are fetched whole; they're small.
    final hls = url.path.contains('.m3u8') || url.path.contains('hls');
    try {
      final r = await _dio.getUri<dynamic>(
        url,
        options: Options(
          headers: {...headers, if (!hls) 'Range': 'bytes=0-1'},
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      return r.statusCode == 200 || r.statusCode == 206;
    } catch (_) {
      return false;
    }
  }

  /// Tries each key in turn (some trailers are region-locked or removed).
  Future<TrailerStream?> resolveFirst(Iterable<String> keys) async {
    for (final k in keys.take(3)) {
      final s = await resolve(k);
      if (s != null) return s;
    }
    return null;
  }

  void dispose() => _yt.close();
}

final youtubeTrailersProvider = Provider<YoutubeTrailers>((ref) {
  final yt = YoutubeTrailers();
  ref.onDispose(yt.dispose);
  return yt;
});
