/// Models shared by every stream source (Stremio addons, TorBox, plugins).
library;

import '../metadata/models.dart';

/// What the user wants to watch.
class StreamRequest {
  const StreamRequest({
    required this.item,
    this.season,
    this.episode,
    this.episodeTitle,
  });

  final MediaItem item;
  final int? season;
  final int? episode;
  final String? episodeTitle;

  bool get isEpisode => season != null && episode != null;

  /// Stremio video id: `tt123` for movies, `tt123:1:2` for episodes.
  String? get stremioId {
    final imdb = item.imdbId;
    if (imdb == null) return null;
    return isEpisode ? '$imdb:$season:$episode' : imdb;
  }

  String get label {
    if (!isEpisode) return item.title;
    final code =
        'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
    return '${item.title} · $code';
  }

  @override
  bool operator ==(Object other) =>
      other is StreamRequest &&
      other.item.key == item.key &&
      other.season == season &&
      other.episode == episode;

  @override
  int get hashCode => Object.hash(item.key, season, episode);
}

enum StreamQuality {
  uhd('4K', 4),
  fhd('1080p', 3),
  hd('720p', 2),
  sd('SD', 1),
  cam('CAM', 0),
  unknown('?', 1);

  const StreamQuality(this.label, this.rank);
  final String label;
  final int rank;

  static StreamQuality parse(String text) {
    final t = text.toLowerCase();
    // Cam rips first: "1080p HDCAM" is still a cam. A ".ts" file
    // extension (HLS segments) is not a telesync.
    if (RegExp(r'\bcam(rip)?\b|hdcam|telesync|\bhdts\b|(?<!\.)\bts\b')
        .hasMatch(t)) {
      return cam;
    }
    if (RegExp(r'2160p|\b4k\b|\buhd\b').hasMatch(t)) return uhd;
    if (t.contains('1080')) return fhd;
    if (t.contains('720')) return hd;
    if (RegExp(r'480p|360p|\bsd\b').hasMatch(t)) return sd;
    return unknown;
  }
}

/// One playable (or resolvable) result.
class StreamSource {
  StreamSource({
    required this.provider,
    required this.title,
    this.description,
    this.url,
    this.infoHash,
    this.fileIdx,
    this.filename,
    this.sizeBytes,
    this.seeders,
    this.cached,
    this.headers = const {},
    StreamQuality? quality,
  }) : quality =
           quality ??
           StreamQuality.parse('$title ${description ?? ''} ${filename ?? ''}');

  /// Addon or service name shown on the card.
  final String provider;
  final String title;
  final String? description;

  /// Direct URL (http/https). Null for torrent results.
  final String? url;

  /// Torrent hash, resolved through TorBox.
  final String? infoHash;
  final int? fileIdx;
  final String? filename;
  final int? sizeBytes;
  final int? seeders;

  /// True when TorBox has it cached (instant), null when unknown.
  bool? cached;
  final Map<String, String> headers;
  final StreamQuality quality;

  bool get isTorrent => url == null && infoHash != null;

  /// Extra tags parsed from the text (HDR, codecs, audio).
  List<String> get tags {
    final t = '$title ${description ?? ''} ${filename ?? ''}'.toLowerCase();
    return [
      if (RegExp(r'\bdv\b|dolby ?vision').hasMatch(t)) 'Dolby Vision',
      if (RegExp(r'hdr10\+').hasMatch(t))
        'HDR10+'
      else if (t.contains('hdr'))
        'HDR',
      if (RegExp(r'x265|hevc|h\.?265').hasMatch(t)) 'HEVC',
      if (t.contains('av1')) 'AV1',
      if (RegExp(r'atmos').hasMatch(t)) 'Atmos',
      if (RegExp(r'remux').hasMatch(t)) 'Remux',
    ];
  }

  /// Higher is better: instant first, then quality, then size/seeders.
  double get score {
    var s = quality.rank * 100.0;
    if (cached == true || url != null) s += 1000;
    if (quality == StreamQuality.cam) s -= 500;
    s += ((sizeBytes ?? 0) / (1 << 30)).clamp(0, 80);
    s += ((seeders ?? 0) / 10).clamp(0, 20);
    return s;
  }

  String get dedupeKey => infoHash != null
      ? '${infoHash!.toLowerCase()}:${fileIdx ?? ''}'
      : url ?? title;
}

String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 10 || i < 3 ? 0 : 1)} ${units[i]}';
}

/// What the player needs.
class PlayableStream {
  const PlayableStream({
    required this.url,
    required this.request,
    required this.source,
    this.headers = const {},
  });

  final String url;
  final StreamRequest request;
  final StreamSource source;
  final Map<String, String> headers;
}
