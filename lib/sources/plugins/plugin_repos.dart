import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart';

import '../../features/library/library_store.dart';
import '../models.dart';
import 'js_plugin_runner.dart';

/// One provider script listed in a repository manifest.
class PluginScraper {
  const PluginScraper({
    required this.id,
    required this.name,
    required this.filename,
    this.description,
    this.version,
    this.logo,
    this.supportedTypes = const ['movie', 'tv'],
    this.formats = const [],
    this.enabledByRepo = true,
  });

  factory PluginScraper.fromJson(Map<String, dynamic> j) => PluginScraper(
    id: '${j['id']}',
    name: '${j['name'] ?? j['id']}',
    filename: '${j['filename']}',
    description: j['description'] as String?,
    version: j['version']?.toString(),
    logo: j['logo'] as String?,
    supportedTypes: [
      for (final t in (j['supportedTypes'] as List?) ?? const ['movie', 'tv'])
        '$t',
    ],
    formats: [for (final f in (j['formats'] as List?) ?? const []) '$f'],
    enabledByRepo: j['enabled'] != false,
  );

  final String id;
  final String name;
  final String filename;
  final String? description;
  final String? version;
  final String? logo;

  /// Nuvio uses `movie` and `tv`.
  final List<String> supportedTypes;
  final List<String> formats;
  final bool enabledByRepo;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'filename': filename,
    'description': description,
    'version': version,
    'logo': logo,
    'supportedTypes': supportedTypes,
    'formats': formats,
    'enabled': enabledByRepo,
  };
}

/// A plugin repository: a `manifest.json` URL listing provider scripts.
class PluginRepo {
  const PluginRepo({
    required this.url,
    required this.name,
    required this.scrapers,
    this.version,
    this.disabled = const {},
  });

  factory PluginRepo.fromManifest(String url, Map<String, dynamic> j) =>
      PluginRepo(
        url: url,
        name: '${j['name'] ?? Uri.parse(url).host}',
        version: j['version']?.toString(),
        scrapers: [
          for (final s in (j['scrapers'] as List?) ?? const [])
            if (s is Map && s['filename'] != null)
              PluginScraper.fromJson(s.cast<String, dynamic>()),
        ],
      );

  factory PluginRepo.fromJson(Map<String, dynamic> j) => PluginRepo(
    url: j['url'] as String,
    name: j['name'] as String,
    version: j['version'] as String?,
    scrapers: [
      for (final s in j['scrapers'] as List)
        PluginScraper.fromJson((s as Map).cast<String, dynamic>()),
    ],
    disabled: {for (final d in (j['disabled'] as List?) ?? const []) '$d'},
  );

  final String url;
  final String name;
  final String? version;
  final List<PluginScraper> scrapers;

  /// Scraper ids the user switched off.
  final Set<String> disabled;

  bool isEnabled(PluginScraper s) =>
      disabled.contains(s.id) ? false : s.enabledByRepo;

  /// Script URL, relative to the manifest.
  Uri scriptUrl(PluginScraper s) => Uri.parse(url).resolve(s.filename);

  PluginRepo copyWith({
    Set<String>? disabled,
    List<PluginScraper>? scrapers,
    String? name,
    String? version,
  }) => PluginRepo(
    url: url,
    name: name ?? this.name,
    version: version ?? this.version,
    scrapers: scrapers ?? this.scrapers,
    disabled: disabled ?? this.disabled,
  );

  Map<String, dynamic> toJson() => {
    'url': url,
    'name': name,
    'version': version,
    'scrapers': [for (final s in scrapers) s.toJson()],
    'disabled': disabled.toList(),
  };
}

/// Normalises what users paste: a repo page, a raw manifest, or a folder.
String normalizeRepoUrl(String input) {
  var u = input.trim();
  if (!u.startsWith('http')) u = 'https://$u';
  final gh = RegExp(r'^https://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?$')
      .firstMatch(u);
  if (gh != null) {
    return 'https://raw.githubusercontent.com/${gh[1]}/${gh[2]}/main/manifest.json';
  }
  final ghTree = RegExp(
    r'^https://github\.com/([^/]+)/([^/]+)/(?:tree|blob)/(.+)$',
  ).firstMatch(u);
  if (ghTree != null) {
    var path = ghTree[3]!;
    if (!path.endsWith('.json')) path = '$path/manifest.json';
    return 'https://raw.githubusercontent.com/${ghTree[1]}/${ghTree[2]}/$path';
  }
  if (!u.endsWith('.json')) {
    u = u.endsWith('/') ? '${u}manifest.json' : '$u/manifest.json';
  }
  return u;
}

class PluginReposNotifier extends Notifier<List<PluginRepo>> {
  final _store = stringMapStoreFactory.store('plugin_repos');
  Database get _db => ref.read(databaseProvider);
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );

  @override
  List<PluginRepo> build() {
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
        PluginRepo.fromJson((s.value['repo'] as Map).cast<String, dynamic>()),
    ];
  }

  Future<void> _save() async {
    await _db.transaction((txn) async {
      await _store.delete(txn);
      for (final (i, r) in state.indexed) {
        await _store.record(r.url).put(txn, {'order': i, 'repo': r.toJson()});
      }
    });
  }

  Future<PluginRepo> _fetch(String url) async {
    final r = await _dio.get<dynamic>(url);
    var data = r.data;
    // raw.githubusercontent.com serves JSON as text/plain.
    if (data is String) data = jsonDecode(data);
    if (data is! Map) {
      throw const FormatException('Not a plugin repository manifest');
    }
    final repo = PluginRepo.fromManifest(url, data.cast<String, dynamic>());
    if (repo.scrapers.isEmpty) {
      throw const FormatException('This repository lists no providers');
    }
    return repo;
  }

  /// Adds (or refreshes) a repository. Throws on bad URLs.
  Future<PluginRepo> add(String input) async {
    final url = normalizeRepoUrl(input);
    final fresh = await _fetch(url);
    final i = state.indexWhere((r) => r.url == url);
    final repo = i < 0 ? fresh : fresh.copyWith(disabled: state[i].disabled);
    state = i < 0
        ? [...state, repo]
        : [...state.take(i), repo, ...state.skip(i + 1)];
    await _save();
    ref.read(pluginScriptCacheProvider).clear();
    return repo;
  }

  Future<void> refreshAll() async {
    for (final r in [...state]) {
      try {
        await add(r.url);
      } catch (_) {}
    }
  }

  /// Removes [repo] and returns the position it had (-1 if absent).
  Future<int> remove(PluginRepo repo) async {
    final i = state.indexWhere((r) => r.url == repo.url);
    state = state.where((r) => r.url != repo.url).toList();
    await _save();
    return i;
  }

  /// Puts back a repository that [remove] took out, at [index] when
  /// possible, without fetching it again.
  Future<void> restore(PluginRepo repo, int index) async {
    if (state.any((r) => r.url == repo.url)) return;
    state = [...state]..insert(index.clamp(0, state.length), repo);
    await _save();
  }

  Future<void> setScraperEnabled(
    PluginRepo repo,
    PluginScraper s,
    bool enabled,
  ) async {
    state = [
      for (final r in state)
        if (r.url == repo.url)
          r.copyWith(
            disabled: enabled
                ? ({...r.disabled}..remove(s.id))
                : {...r.disabled, s.id},
          )
        else
          r,
    ];
    await _save();
  }
}

final pluginReposProvider =
    NotifierProvider<PluginReposNotifier, List<PluginRepo>>(
      PluginReposNotifier.new,
    );

/// Downloaded scripts, kept for the session.
class PluginScriptCache {
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      responseType: ResponseType.plain,
    ),
  );
  final _cache = <String, Future<String>>{};

  Future<String> get(Uri url) => _cache
      .putIfAbsent(url.toString(), () async {
        final r = await _dio.getUri<String>(url);
        return r.data ?? '';
      })
      .catchError((Object e) {
        _cache.remove(url.toString());
        throw e;
      });

  void clear() => _cache.clear();
}

final pluginScriptCacheProvider = Provider((_) => PluginScriptCache());
final jsPluginRunnerProvider = Provider((_) => JsPluginRunner());

/// Parses sizes like "1.4 GB" or numbers of bytes.
int? parseSize(Object? v) {
  if (v is num) return v.toInt();
  if (v is! String) return null;
  final m = RegExp(
    r'([\d.,]+)\s*([KMGT]i?B)',
    caseSensitive: false,
  ).firstMatch(v);
  if (m == null) return null;
  final n = double.tryParse(m[1]!.replaceAll(',', '.'));
  if (n == null) return null;
  const units = {'K': 1, 'M': 2, 'G': 3, 'T': 4};
  final p = units[m[2]![0].toUpperCase()]!;
  return (n * (1 << (10 * p))).round();
}

/// Converts plugin output into [StreamSource]s.
List<StreamSource> pluginStreamsToSources(
  String providerName,
  List<Map<String, dynamic>> raw,
) {
  final out = <StreamSource>[];
  for (final s in raw) {
    final url = s['url'];
    if (url is! String || !url.startsWith('http')) continue;
    final name = '${s['name'] ?? providerName}';
    final title = '${s['title'] ?? s['name'] ?? ''}';
    final quality = s['quality']?.toString();
    final headers = <String, String>{
      for (final e in ((s['headers'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    };
    out.add(
      StreamSource(
        provider: providerName,
        title: title.isEmpty ? name : title,
        description: [
          if (name != title && name != providerName) name,
          ?quality,
          if (s['size'] is String) s['size'] as String,
        ].join(' · '),
        url: url,
        sizeBytes: parseSize(s['size']),
        headers: headers,
      ),
    );
  }
  return out;
}
