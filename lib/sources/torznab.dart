import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xml/xml.dart';

import '../core/settings.dart';
import 'models.dart';

/// A Torznab endpoint (Prowlarr, Jackett, or any Torznab indexer) that the
/// app searches directly by IMDb id. Its torrents are then checked against
/// the TorBox cache like addon results, so TorBox works without an addon.
///
/// TorBox's own search API was shut down in 2026, so a user-run indexer is
/// the way to search torrents without a Stremio addon.
class TorznabIndexer {
  const TorznabIndexer({
    required this.name,
    required this.url,
    this.apiKey = '',
    this.enabled = true,
  });

  final String name;

  /// The full Torznab API URL, e.g.
  /// `http://localhost:9696/1/api` (Prowlarr) or
  /// `http://localhost:9117/api/v2.0/indexers/all/results/torznab/api`
  /// (Jackett).
  final String url;
  final String apiKey;
  final bool enabled;

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'apiKey': apiKey,
    'enabled': enabled,
  };

  factory TorznabIndexer.fromJson(Map<String, dynamic> j) => TorznabIndexer(
    name: j['name'] as String? ?? 'Indexer',
    url: j['url'] as String,
    apiKey: j['apiKey'] as String? ?? '',
    enabled: j['enabled'] as bool? ?? true,
  );

  TorznabIndexer copyWith({bool? enabled}) => TorznabIndexer(
    name: name,
    url: url,
    apiKey: apiKey,
    enabled: enabled ?? this.enabled,
  );
}

class TorznabClient {
  TorznabClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 20),
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          );
  final Dio _dio;

  /// Searches by IMDb id (and season/episode for shows), falling back to a
  /// title search when the indexer doesn't support id search.
  Future<List<StreamSource>> search(TorznabIndexer ix, StreamRequest r) async {
    final imdb =
        r.item.imdbId ?? (r.item.id.startsWith('tt') ? r.item.id : null);
    final base = <String, dynamic>{
      if (ix.apiKey.isNotEmpty) 'apikey': ix.apiKey,
      'extended': 1,
      'limit': 100,
    };
    final idQuery = imdb == null
        ? null
        : r.isEpisode
        ? {
            't': 'tvsearch',
            'imdbid': imdb.replaceFirst('tt', ''),
            'season': r.season,
            'ep': r.episode,
          }
        : {'t': 'movie', 'imdbid': imdb.replaceFirst('tt', '')};
    var out = idQuery == null
        ? const <StreamSource>[]
        : await _query(ix, {...base, ...idQuery});
    if (out.isEmpty) {
      final q = r.isEpisode
          ? '${r.item.title} S${r.season!.toString().padLeft(2, '0')}'
                'E${r.episode!.toString().padLeft(2, '0')}'
          : '${r.item.title} ${r.item.year ?? ''}'.trim();
      out = await _query(ix, {...base, 't': 'search', 'q': q});
    }
    return out;
  }

  Future<List<StreamSource>> _query(
    TorznabIndexer ix,
    Map<String, dynamic> params,
  ) async {
    final res = await _dio.get<String>(ix.url, queryParameters: params);
    final body = res.data ?? '';
    if (res.statusCode != 200) {
      throw StateError('HTTP ${res.statusCode}${_errorText(body)}');
    }
    return parse(ix.name, body);
  }

  static String _errorText(String body) {
    final m = RegExp(r'description="([^"]+)"').firstMatch(body);
    return m == null ? '' : ': ${m[1]}';
  }

  /// Parses a Torznab RSS response into torrent sources.
  static List<StreamSource> parse(String provider, String xml) {
    final doc = XmlDocument.parse(xml);
    final err = doc.findAllElements('error').firstOrNull;
    if (err != null) {
      throw StateError(err.getAttribute('description') ?? 'Indexer error');
    }
    final out = <StreamSource>[];
    for (final item in doc.findAllElements('item')) {
      final attrs = <String, String>{};
      for (final a in item.childElements.where((e) => e.localName == 'attr')) {
        final n = a.getAttribute('name');
        final v = a.getAttribute('value');
        if (n != null && v != null) attrs[n] = v;
      }
      final title = item.getElement('title')?.innerText.trim() ?? '';
      final magnet =
          attrs['magneturl'] ??
          [
                item.getElement('link')?.innerText,
                item.getElement('guid')?.innerText,
                item.getElement('enclosure')?.getAttribute('url'),
              ]
              .whereType<String>()
              .where((s) => s.startsWith('magnet:'))
              .firstOrNull;
      final hash = (attrs['infohash'] ?? hashFromMagnet(magnet))?.toLowerCase();
      if (hash == null || hash.length != 40) continue;
      final size =
          int.tryParse(attrs['size'] ?? '') ??
          int.tryParse(item.getElement('size')?.innerText ?? '') ??
          int.tryParse(
            item.getElement('enclosure')?.getAttribute('length') ?? '',
          );
      final indexer =
          item.getElement('jackettindexer')?.innerText ??
          item.getElement('prowlarrindexer')?.innerText;
      out.add(
        StreamSource(
          provider: provider,
          title: title,
          description: [title, ?indexer].join('\n'),
          infoHash: hash,
          sizeBytes: size,
          seeders: int.tryParse(attrs['seeders'] ?? ''),
        ),
      );
    }
    return out;
  }

  /// Hex info hash from a magnet link (hex or base32 btih).
  static String? hashFromMagnet(String? magnet) {
    if (magnet == null) return null;
    final m = RegExp(r'xt=urn:btih:([a-zA-Z0-9]+)')
        .firstMatch(Uri.decodeFull(magnet));
    if (m == null) return null;
    final v = m[1]!;
    if (v.length == 40) return v.toLowerCase();
    if (v.length == 32) return _base32ToHex(v.toUpperCase());
    return null;
  }

  static String? _base32ToHex(String s) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0, value = 0;
    final bytes = <int>[];
    for (final c in s.split('')) {
      final i = alphabet.indexOf(c);
      if (i < 0) return null;
      value = (value << 5) | i;
      bits += 5;
      if (bits >= 8) {
        bytes.add((value >> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Indexers saved in preferences.
class TorznabNotifier extends Notifier<List<TorznabIndexer>> {
  static const _key = 'torznabIndexers';

  @override
  List<TorznabIndexer> build() {
    final raw = ref.watch(sharedPrefsProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          TorznabIndexer.fromJson((j as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      return const [];
    }
  }

  void _save(List<TorznabIndexer> list) {
    ref
        .read(sharedPrefsProvider)
        .setString(_key, jsonEncode([for (final i in list) i.toJson()]));
    state = list;
  }

  void add(TorznabIndexer ix) => _save([...state, ix]);

  /// Removes [ix] and returns the position it had (-1 if absent).
  int remove(TorznabIndexer ix) {
    final at = state.indexWhere((i) => i.url == ix.url);
    _save([
      for (final i in state)
        if (i.url != ix.url) i,
    ]);
    return at;
  }

  /// Puts back an indexer that [remove] took out, at [index] when possible.
  void restore(TorznabIndexer ix, int index) {
    if (state.any((i) => i.url == ix.url)) return;
    _save([...state]..insert(index.clamp(0, state.length), ix));
  }

  void setEnabled(TorznabIndexer ix, bool v) => _save([
    for (final i in state) i.url == ix.url ? i.copyWith(enabled: v) : i,
  ]);
}

final torznabProvider = NotifierProvider<TorznabNotifier, List<TorznabIndexer>>(
  TorznabNotifier.new,
);

final torznabClientProvider = Provider((_) => TorznabClient());
