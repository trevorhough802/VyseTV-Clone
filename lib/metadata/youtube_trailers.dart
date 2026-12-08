import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Direct stream URLs for a YouTube trailer, ready for media_kit.
class TrailerStream {
  const TrailerStream({required this.video, this.audio});

  /// Video (video-only, or muxed when no adaptive stream was usable).
  final Uri video;

  /// Separate audio track for adaptive streams; null when [video] is muxed.
  final Uri? audio;
}

/// Resolves YouTube keys to playable streams with youtube_explode_dart.
///
/// Prefers H.264 MP4 at or below [maxHeight] since it hardware-decodes on
/// every platform, falling back to any adaptive stream, then muxed.
class YoutubeTrailers {
  YoutubeTrailers({this.maxHeight = 1080});

  final int maxHeight;
  final _yt = YoutubeExplode();
  final _cache = <String, TrailerStream>{};

  Future<TrailerStream?> resolve(String key) async {
    final cached = _cache[key];
    if (cached != null) return cached;
    try {
      final m = await _yt.videos.streams.getManifest(
        key,
        ytClients: [
          YoutubeApiClient.androidVr,
          YoutubeApiClient.androidSdkless,
        ],
      );
      final videos =
          m.videoOnly
              .where((v) => v.videoResolution.height <= maxHeight)
              .toList()
            ..sort((a, b) {
              int score(VideoOnlyStreamInfo v) =>
                  (v.videoCodec.startsWith('avc1') ? 100000 : 0) +
                  v.videoResolution.height;
              return score(b).compareTo(score(a));
            });
      final audios = m.audioOnly.toList()
        ..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        );

      TrailerStream? out;
      if (videos.isNotEmpty) {
        out = TrailerStream(
          video: videos.first.url,
          audio: audios.isEmpty ? null : audios.first.url,
        );
      } else if (m.muxed.isNotEmpty) {
        out = TrailerStream(video: m.muxed.withHighestBitrate().url);
      }
      if (out != null) _cache[key] = out;
      return out;
    } catch (_) {
      return null;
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
