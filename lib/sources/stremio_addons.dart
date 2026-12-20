import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast_io.dart';

import '../features/library/library_store.dart';
import 'models.dart';

/// An installed Stremio-protocol addon.
class AddonManifest {
  const AddonManifest({
    required this.transportUrl,
    required this.id,
    required this.name,
    required this.version,
    this.description,
    this.logo,
    this.types = const [],
    this.resources = const [],
    this.idPrefixes = const [],
    this.enabled = true,
  });

  /// Base URL without `/manifest.json`.
  final String transportUrl;
  final String id;
  final String name;
  final String version;
  final String? description;
  final String? logo;
  final List<String> types;
  final List<String> resources;
  final List<String> idPrefixes;
  final bool enabled;

  bool get hasStreams => resources.contains('stream');
  bool get hasSubtitles => resources.contains('subtitles');

  bool servesStreams(String type, String id) {
    if (!hasStreams) return false;
    if (types.isNotEmpty && !types.contains(type)) return false;
    if (idPrefixes.isNotEmpty && !idPrefixes.any(id.startsWith)) return false;
    return true;
  }

  AddonManifest copyWith({bool? enabled}) => AddonManifest(
    transportUrl: transportUrl,
    id: id,
    name: name,
    version: version,
    description: description,
    logo: logo,
    types: types,
    resources: resources,
    idPrefixes: idPrefixes,
    enabled: enabled ?? this.enabled,
  );

  /// Parses a manifest. `resources` entries are strings or objects with
  /// their own `types`/`idPrefixes`; we fold the stream entry's filters in.
  factory AddonManifest.parse(String transportUrl, Map<String, dynamic> j) {
    final resources = <String>[];
    var types = _strings(j['types']);
    var prefixes = _strings(j['idPrefixes']);
    for (final r in (j['resources'] as List? ?? const [])) {
      if (r is String) {
        resources.add(r);
      } else if (r is Map && r['name'] is String) {
        resources.add(r['name'] as String);
        if (r['name'] == 'stream') {
          if (r['types'] is List) types = _strings(r['types']);
          if (r['idPrefixes'] is List) prefixes = _strings(r['idPrefixes']);
        }
      }
    }
    return AddonManifest(
      transportUrl: transportUrl,
      id: _str(j['id']) ?? transportUrl,
      name: _str(j['name']) ?? 'Addon',
      version: _str(j['version']) ?? '',
      description: _str(j['description']),
      logo: _str(j['logo']),
      types: types,
      resources: resources,
      idPrefixes: prefixes,
    );
  }

  /// Manifests in the wild carry nulls or numbers in string lists; keep
  /// only the strings instead of failing the whole install.
  static List<String> _strings(Object? v) =>
      v is List ? v.whereType<String>().toList() : const <String>[];

  static String? _str(Object? v) => switch (v) {
    final String s => s,
    num() || bool() => '$v',
    _ => null,
  };

  Map<String, dynamic> toJson() => {
    'transportUrl': transportUrl,
    'id': id,
    'name': name,
    'version': version,
    'description': description,
    'logo': logo,
    'types': types,
    'resources': resources,
    'idPrefixes': idPrefixes,
    'enabled': enabled,
  };

  factory AddonManifest.fromJson(Map<String, dynamic> j) => AddonManifest(
    transportUrl: j['transportUrl'] as String,
    id: j['id'] as String,
    name: j['name'] as String,
    version: j['version'] as String? ?? '',
    description: j['description'] as String?,
    logo: j['logo'] as String?,
    types: _strings(j['types']),
    resources: _strings(j['resources']),
    idPrefixes: _strings(j['idPrefixes']),
    enabled: j['enabled'] as bool? ?? true,
  );
}

/// Talks the Stremio addon protocol over HTTP.
class StremioClient {
  StremioClient({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options = _dio.options.copyWith(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 25),
    );
  }

  final Dio _dio;

  /// Accepts `https://.../manifest.json`, the base URL, or a
  /// `stremio://` install link.
  static String normalize(String input) {
    var u = input.trim();
    if (u.startsWith('stremio://')) u = 'https://${u.substring(10)}';
    if (!u.startsWith('http')) u = 'https://$u';
    u = u.replaceFirst(RegExp(r'/manifest\.json/?(\?.*)?$'), '');
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  /// GETs a JSON object. Many self-hosted addons (Cloudflare workers,
  /// static hosts, GitHub pages) serve JSON as `text/plain` or
  /// `application/octet-stream`, which Dio hands back as a String, so
  /// decode that too instead of failing with a type error.
  Future<Map<String, dynamic>?> _getJson(String url) async {
    final res = await _dio.get<Object?>(url);
    return asJsonObject(res.data);
  }

  /// Turns a response body into a JSON object, or null when it isn't one.
  static Map<String, dynamic>? asJsonObject(Object? data) {
    if (data is Map) return data.cast<String, dynamic>();
    if (data is List<int>) data = utf8.decode(data, allowMalformed: true);
    if (data is String) {
      final t = data.trim();
      if (!t.startsWith('{')) return null;
      try {
        final v = jsonDecode(t);
        return v is Map ? v.cast<String, dynamic>() : null;
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  Future<AddonManifest> fetchManifest(String input) async {
    final base = normalize(input);
    final data = await _getJson('$base/manifest.json');
    if (data == null || data['id'] == null) {
      throw const FormatException('That URL is not a Stremio addon manifest.');
    }
    return AddonManifest.parse(base, data);
  }

  /// External subtitles from an addon's `subtitles` resource.
  Future<List<ExternalSubtitle>> subtitles(
    AddonManifest addon,
    String type,
    String id,
  ) async {
    final data = await _getJson(
      '${addon.transportUrl}/subtitles/$type/${Uri.encodeComponent(id)}.json',
    );
    return [
      for (final s in (data?['subtitles'] as List? ?? const []))
        if (s is Map && s['url'] is String)
          ExternalSubtitle(
            url: s['url'] as String,
            language: switch (s['lang'] ?? s['language']) {
              final String l when l.trim().isNotEmpty => l.trim(),
              _ => 'und',
            },
            provider: addon.name,
          ),
    ];
  }

  Future<List<StreamSource>> streams(
    AddonManifest addon,
    String type,
    String id,
  ) async {
    final data = await _getJson(
      '${addon.transportUrl}/stream/$type/${Uri.encodeComponent(id)}.json',
    );
    final raw = data?['streams'];
    return [
      if (raw is List)
        for (final s in raw)
          if (s is Map) ?parseStream(addon.name, s.cast<String, dynamic>()),
    ];
  }

  /// Converts one Stremio stream object. Returns null for kinds we can't
  /// play (external links, YouTube ids).
  ///
  /// Never throws: a single malformed entry (a number where a string is
  /// expected, an odd behaviorHints shape) is skipped rather than costing
  /// the user every other stream from that addon.
  static StreamSource? parseStream(String addonName, Map<String, dynamic> s) {
    try {
      return _parseStream(addonName, s);
    } catch (_) {
      return null;
    }
  }

  static String? _text(Object? v) => switch (v) {
    final String s => s,
    num() => '$v',
    _ => null,
  };

  static int? _int(Object? v) => switch (v) {
    final num n => n.toInt(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };

  static StreamSource? _parseStream(String addonName, Map<String, dynamic> s) {
    final url = _text(s['url'])?.trim();
    final hash = _text(s['infoHash'])?.trim();
    final hasUrl = url != null && url.isNotEmpty;
    final hasHash = hash != null && hash.isNotEmpty;
    if (!hasUrl && !hasHash) return null;
    final rawHints = s['behaviorHints'];
    final hints = rawHints is Map
        ? rawHints.cast<String, dynamic>()
        : const <String, dynamic>{};
    final proxyHeaders = hints['proxyHeaders'];
    final proxy = proxyHeaders is Map ? proxyHeaders['request'] : null;
    final name = _text(s['name'])?.trim();
    final title = (_text(s['title']) ?? _text(s['description']))?.trim();
    final text = '${name ?? ''}\n${title ?? ''}';
    return StreamSource(
      provider: addonName,
      title: name?.isNotEmpty == true ? name! : addonName,
      description: title,
      url: hasUrl ? url : null,
      infoHash: hasHash ? hash.toLowerCase() : null,
      fileIdx: _int(s['fileIdx']),
      filename: _text(hints['filename']),
      sizeBytes: _int(hints['videoSize']) ?? _parseSize(text),
      seeders: _parseSeeders(text),
      cached: _parseCached(text),
      headers: proxy is Map
          ? proxy.map((k, v) => MapEntry('$k', '$v'))
          : const {},
    );
  }

  static int? _parseSize(String t) {
    final m = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(TB|GB|MB)',
      caseSensitive: false,
    ).firstMatch(t);
    if (m == null) return null;
    final v = double.parse(m.group(1)!.replaceAll(',', '.'));
    final mult = switch (m.group(2)!.toUpperCase()) {
      'TB' => 1 << 40,
      'GB' => 1 << 30,
      _ => 1 << 20,
    };
    return (v * mult).round();
  }

  static int? _parseSeeders(String t) {
    final m = RegExp(
      r'👤\s*(\d+)|seeders?:?\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(t);
    if (m == null) return null;
    return int.tryParse(m.group(1) ?? m.group(2)!);
  }

  /// Debrid addons mark cached results with ⚡ or [TB+]-style tags.
  static bool? _parseCached(String t) {
    if (t.contains('⚡') || RegExp(r'\[(TB|RD|AD|PM|DL)\+\]').hasMatch(t)) {
      return true;
    }
    if (RegExp(r'\[(TB|RD|AD|PM|DL) download\]|⏳').hasMatch(t)) return false;
    return null;
  }
}

class ExternalSubtitle {
  const ExternalSubtitle({
    required this.url,
    required this.language,
    required this.provider,
  });
  final String url;
  final String language;
  final String provider;
}

final stremioClientProvider = Provider<StremioClient>((ref) => StremioClient());

/// Installed addons, persisted in the app database in install order.
class AddonsNotifier extends Notifier<List<AddonManifest>> {
  final _store = stringMapStoreFactory.store('addons');
  Database get _db => ref.read(databaseProvider);

  @override
  List<AddonManifest> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    final snaps = await _store.find(
      _db,
      finder: Finder(sortOrders: [SortOrder('order')]),
    );
    state = [
      for (final s in snaps)
        AddonManifest.fromJson(
          (s.value['manifest'] as Map).cast<String, dynamic>(),
        ),
    ];
  }

  Future<void> _save() async {
    await _db.transaction((txn) async {
      await _store.delete(txn);
      for (final (i, a) in state.indexed) {
        await _store.record(a.transportUrl).put(txn, {
          'order': i,
          'manifest': a.toJson(),
        });
      }
    });
  }

  /// Fetches and installs (or updates) an addon. Throws on bad URLs.
  Future<AddonManifest> install(String url) async {
    final m = await ref.read(stremioClientProvider).fetchManifest(url);
    final i = state.indexWhere((a) => a.transportUrl == m.transportUrl);
    state = i < 0 ? [...state, m] : [...state.take(i), m, ...state.skip(i + 1)];
    await _save();
    return m;
  }

  /// Removes [m] and returns the position it had (-1 if absent), so an
  /// undo can [restore] it in place.
  Future<int> remove(AddonManifest m) async {
    final i = state.indexWhere((a) => a.transportUrl == m.transportUrl);
    state = state.where((a) => a.transportUrl != m.transportUrl).toList();
    await _save();
    return i;
  }

  /// Puts back an addon that [remove] took out, at [index] when possible.
  Future<void> restore(AddonManifest m, int index) async {
    if (state.any((a) => a.transportUrl == m.transportUrl)) return;
    state = [...state]..insert(index.clamp(0, state.length), m);
    await _save();
  }

  Future<void> setEnabled(AddonManifest m, bool enabled) async {
    state = [
      for (final a in state)
        a.transportUrl == m.transportUrl ? a.copyWith(enabled: enabled) : a,
    ];
    await _save();
  }

  /// [to] is the final index (already adjusted for the removal).
  Future<void> reorder(int from, int to) async {
    final list = [...state];
    final a = list.removeAt(from);
    list.insert(to, a);
    state = list;
    await _save();
  }
}

final addonsProvider = NotifierProvider<AddonsNotifier, List<AddonManifest>>(
  AddonsNotifier.new,
);
