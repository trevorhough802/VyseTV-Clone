import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Direct stream URLs for a YouTube trailer, ready for media_kit.
class TrailerStream {
  const TrailerStream({
    required this.video,
    this.audio,
    this.width,
    this.height,
  });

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

  static const _clients = [
    [YoutubeApiClient.androidSdkless],
    [YoutubeApiClient.androidVr],
    [YoutubeApiClient.safari],
    [YoutubeApiClient.tv],
  ];

  final _inflight = <String, Future<TrailerStream?>>{};

  /// Asks every player client at once and takes the first that yields a
  /// working stream, instead of trying them one after another (which could
  /// take most of a minute when the first clients are blocked).
  Future<TrailerStream?> resolve(String key) {
    if (_cache.containsKey(key)) return Future.value(_cache[key]);
    return _inflight.putIfAbsent(key, () async {
      final done = Completer<TrailerStream?>();
      var pending = _clients.length;
      for (final clients in _clients) {
        () async {
          try {
            final m = await _yt.videos.streams
                .getManifest(key, ytClients: clients)
                .timeout(const Duration(seconds: 10));
            final pick = _pick(m);
            if (pick != null && await _reachable(pick.video)) {
              if (!done.isCompleted) done.complete(pick);
            }
          } catch (e) {
            debugPrint('Trailer $key via ${clients.first}: $e');
          } finally {
            if (--pending == 0 && !done.isCompleted) done.complete(null);
          }
        }();
      }
      final r = await done.future;
      _cache[key] = r;
      _inflight.remove(key);
      return r;
    });
  }

  TrailerStream? _pick(StreamManifest m) {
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
    if (videos.isNotEmpty && audios.isNotEmpty) {
      final v = videos.first;
      return TrailerStream(
        video: v.url,
        audio: audios.first.url,
        width: v.videoResolution.width,
        height: v.videoResolution.height,
      );
    }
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
      );
    }
    if (m.muxed.isNotEmpty) {
      final mx = m.muxed.withHighestBitrate();
      return TrailerStream(
        video: mx.url,
        width: mx.videoResolution.width,
        height: mx.videoResolution.height,
      );
    }
    return null;
  }

  /// A 2-byte ranged GET: googlevideo answers 403 for blocked URLs.
  Future<bool> _reachable(Uri url) async {
    try {
      final r = await _dio.getUri<dynamic>(
        url,
        options: Options(
          headers: {'Range': 'bytes=0-1'},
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
