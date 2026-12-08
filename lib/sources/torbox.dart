import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings.dart';
import 'models.dart';

class TorboxException implements Exception {
  const TorboxException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Thrown when a torrent was queued on TorBox but isn't ready to stream.
class TorboxNotReady extends TorboxException {
  const TorboxNotReady(super.message);
}

/// TorBox: cached-torrent search, cache checks, and turning a hash into a
/// direct HTTPS stream link.
class TorboxClient {
  TorboxClient(this.apiKey, {Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options = _dio.options.copyWith(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Authorization': 'Bearer $apiKey'},
      // TorBox reports errors in the JSON body with 4xx codes.
      validateStatus: (s) => s != null && s < 500,
    );
  }

  final String apiKey;
  final Dio _dio;

  static const api = 'https://api.torbox.app/v1/api';
  static const searchApi = 'https://search-api.torbox.app';

  static const _videoExt = [
    '.mkv',
    '.mp4',
    '.avi',
    '.m4v',
    '.mov',
    '.webm',
    '.ts',
    '.wmv',
  ];

  Map<String, dynamic> _ok(Response<dynamic> res) {
    final body = res.data;
    if (body is! Map) {
      throw TorboxException('TorBox returned ${res.statusCode}');
    }
    final j = body.cast<String, dynamic>();
    if (j['success'] == false) {
      throw TorboxException(
        (j['detail'] ?? j['error'] ?? 'TorBox request failed').toString(),
      );
    }
    return j;
  }

  Future<bool> validate() async {
    try {
      _ok(await _dio.get<dynamic>('$api/user/me'));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Torrents TorBox's search index knows for this title, with cache state.
  Future<List<StreamSource>> search(StreamRequest r) async {
    final imdb = r.item.imdbId;
    if (imdb == null) return const [];
    final res = await _dio.get<dynamic>(
      '$searchApi/torrents/imdb:$imdb',
      queryParameters: {
        'check_cache': true,
        'metadata': false,
        if (r.isEpisode) 'season': r.season,
        if (r.isEpisode) 'episode': r.episode,
      },
    );
    final data = _ok(res)['data'] as Map?;
    return [
      for (final t in (data?['torrents'] as List? ?? const []))
        if ((t as Map)['hash'] != null)
          StreamSource(
            provider: 'TorBox',
            title: (t['raw_title'] ?? t['title'] ?? 'Torrent') as String,
            description: [
              (t['title_parsed_data'] as Map?)?['codec'],
              (t['title_parsed_data'] as Map?)?['audio'],
              t['tracker'],
            ].whereType<String>().join(' · '),
            infoHash: (t['hash'] as String).toLowerCase(),
            sizeBytes: (t['size'] as num?)?.toInt(),
            seeders: (t['last_known_seeders'] as num?)?.toInt(),
            cached: t['cached'] as bool?,
          ),
    ];
  }

  /// Which of [hashes] are cached on TorBox (instant).
  Future<Set<String>> checkCached(Iterable<String> hashes) async {
    final list = hashes.map((h) => h.toLowerCase()).toSet().toList();
    final cached = <String>{};
    for (var i = 0; i < list.length; i += 90) {
      final chunk = list.sublist(i, (i + 90).clamp(0, list.length));
      final res = await _dio.get<dynamic>(
        '$api/torrents/checkcached',
        queryParameters: {'hash': chunk.join(','), 'format': 'object'},
      );
      final data = _ok(res)['data'];
      if (data is Map) {
        cached.addAll(data.keys.map((k) => '$k'.toLowerCase()));
      } else if (data is List) {
        for (final e in data) {
          if (e is Map && e['hash'] != null) {
            cached.add('${e['hash']}'.toLowerCase());
          }
        }
      }
    }
    return cached;
  }

  /// Adds the torrent (instant when cached), picks the right file and
  /// returns a direct download URL that media_kit can stream.
  Future<String> resolve(StreamSource s, StreamRequest r) async {
    final hash = s.infoHash;
    if (hash == null) throw const TorboxException('Not a torrent result');

    final created = _ok(
      await _dio.post<dynamic>(
        '$api/torrents/createtorrent',
        data: FormData.fromMap({
          'magnet': 'magnet:?xt=urn:btih:$hash',
          'seed': 3, // don't seed after download
          'allow_zip': false,
        }),
      ),
    );
    final cd = created['data'] as Map?;
    final torrentId = (cd?['torrent_id'] ?? cd?['id']) as num?;
    if (torrentId == null) {
      throw TorboxException(
        (created['detail'] ?? 'TorBox did not accept the torrent').toString(),
      );
    }

    final info =
        _ok(
              await _dio.get<dynamic>(
                '$api/torrents/mylist',
                queryParameters: {
                  'id': torrentId.toInt(),
                  'bypass_cache': true,
                },
              ),
            )['data']
            as Map?;
    final files = ((info?['files'] as List?) ?? const [])
        .cast<Map>()
        .map((f) => f.cast<String, dynamic>())
        .toList();
    final ready =
        info?['download_present'] == true || info?['download_finished'] == true;
    if (files.isEmpty || !ready) {
      throw const TorboxNotReady(
        'Not cached yet. TorBox started downloading it; try again when it finishes.',
      );
    }

    final file = pickFile(files, s, r);
    final link = _ok(
      await _dio.get<dynamic>(
        '$api/torrents/requestdl',
        queryParameters: {
          'token': apiKey,
          'torrent_id': torrentId.toInt(),
          'file_id': file['id'],
        },
      ),
    )['data'];
    if (link is! String || !link.startsWith('http')) {
      throw const TorboxException('TorBox did not return a stream link');
    }
    return link;
  }

  /// Chooses the file to play: the addon's filename, then the episode code,
  /// then the largest video.
  static Map<String, dynamic> pickFile(
    List<Map<String, dynamic>> files,
    StreamSource s,
    StreamRequest r,
  ) {
    String nameOf(Map<String, dynamic> f) =>
        ((f['short_name'] ?? f['name'] ?? '') as String).toLowerCase();
    final videos = files
        .where(
          (f) =>
              _videoExt.any(nameOf(f).endsWith) &&
              !nameOf(f).contains('sample'),
        )
        .toList();
    final pool = videos.isEmpty ? files : videos;

    if (s.filename != null) {
      final want = s.filename!.toLowerCase();
      final hit = pool.where((f) => nameOf(f).endsWith(want)).toList();
      if (hit.isNotEmpty) return hit.first;
    }
    if (r.isEpisode) {
      final pattern = RegExp(
        's0*${r.season}[ ._-]?e0*${r.episode}(?!\\d)|\\b0*${r.season}x0*${r.episode}(?!\\d)',
      );
      final hit = pool.where((f) => pattern.hasMatch(nameOf(f))).toList();
      if (hit.isNotEmpty) return hit.first;
    }
    pool.sort(
      (a, b) => ((b['size'] as num?) ?? 0).compareTo((a['size'] as num?) ?? 0),
    );
    return pool.first;
  }
}

final torboxProvider = Provider<TorboxClient?>((ref) {
  final key = ref.watch(settingsProvider.select((s) => s.torboxKey));
  return key.trim().isEmpty ? null : TorboxClient(key.trim());
});
