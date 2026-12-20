import 'dart:convert';

import 'package:dio/dio.dart';

import 'metadata_provider.dart';
import 'models.dart';

/// Keyless metadata from Cinemeta, the public Stremio metadata addon.
/// Used when no TMDB key is configured, so the app works out of the box.
class CinemetaClient implements MetadataProvider {
  CinemetaClient({Dio? dio, this.baseUrl = 'https://v3-cinemeta.strem.io'})
    : _dio = dio ?? Dio() {
    _dio.options = _dio.options.copyWith(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
    );
  }

  final Dio _dio;
  final String baseUrl;

  @override
  String get name => 'Cinemeta';

  @override
  bool get supportsPeople => false;

  static const _genres = [
    'Action',
    'Adventure',
    'Animation',
    'Biography',
    'Comedy',
    'Crime',
    'Documentary',
    'Drama',
    'Family',
    'Fantasy',
    'History',
    'Horror',
    'Mystery',
    'Romance',
    'Sci-Fi',
    'Sport',
    'Thriller',
    'War',
    'Western',
  ];

  Future<Map<String, dynamic>> _get(String path) async {
    // Read the body untyped: mirrors and proxies sometimes serve the JSON as
    // text/plain, which a typed Map request would reject with a cast error.
    final res = await _dio.get<Object?>('$baseUrl$path');
    return jsonObject(res.data) ?? const {};
  }

  /// A response body as a JSON object, or null when it isn't one.
  static Map<String, dynamic>? jsonObject(Object? data) {
    if (data is Map) return data.cast<String, dynamic>();
    if (data is List<int>) data = utf8.decode(data, allowMalformed: true);
    if (data is! String || !data.trimLeft().startsWith('{')) return null;
    try {
      final v = jsonDecode(data);
      return v is Map ? v.cast<String, dynamic>() : null;
    } on FormatException {
      return null;
    }
  }

  // Cinemeta is community-maintained data, so a field can arrive as the
  // wrong type (a number as a string, a null inside a list). These readers
  // turn anything unexpected into "missing" instead of throwing, so one odd
  // entry can't take down a whole catalog, search or details page.
  static String? _str(Object? v) => switch (v) {
    String s when s.trim().isNotEmpty => s,
    num n => '$n',
    _ => null,
  };

  static int? _int(Object? v) => switch (v) {
    int i => i,
    num n => n.toInt(),
    String s => int.tryParse(s.trim()),
    _ => null,
  };

  static List<String> _strList(Object? v) => [
    if (v is List)
      for (final e in v) ?_str(e),
  ];

  static Iterable<Map<String, dynamic>> _maps(Object? v) sync* {
    if (v is! List) return;
    for (final e in v) {
      if (e is Map) yield e.cast<String, dynamic>();
    }
  }

  /// Stremio's "extra" path segment, e.g. `genre=Action&skip=100`.
  static String _extra(Map<String, String> extra) => extra.isEmpty
      ? ''
      : '/${extra.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

  Future<List<MediaItem>> _catalog(
    MediaType type,
    String id, [
    Map<String, String> extra = const {},
  ]) async {
    final j = await _get('/catalog/${type.stremio}/$id${_extra(extra)}.json');
    return [for (final m in _maps(j['metas'])) ?_item(m, type)];
  }

  static int? _year(Map<String, dynamic> m) {
    final r = _str(m['year'] ?? m['releaseInfo']);
    if (r == null || r.length < 4) return null;
    return int.tryParse(r.substring(0, 4));
  }

  static String? _img(Object? url) =>
      url is String && url.isNotEmpty ? url : null;

  static MediaType _type(Object? t, MediaType fallback) =>
      t is String && t.isNotEmpty ? MediaType.parse(t) : fallback;

  /// A catalog or meta entry as an item, or null when it has no usable id.
  static MediaItem? _item(Map<String, dynamic> m, MediaType fallback) {
    final id = _str(m['imdb_id']) ?? _str(m['id']);
    if (id == null) return null;
    return MediaItem(
      id: id,
      type: _type(m['type'], fallback),
      title: _str(m['name']) ?? '',
      imdbId: id.startsWith('tt') ? id : null,
      overview: _str(m['description']),
      posterUrl: _img(m['poster']),
      backdropUrl: _img(m['background']),
      logoUrl: _img(m['logo']),
      year: _year(m),
      rating: double.tryParse(_str(m['imdbRating']) ?? ''),
      genres: _strList(m['genres'] ?? m['genre']),
    );
  }

  @override
  Future<List<MediaItem>> catalog(
    MediaType type,
    CatalogKind kind, {
    int page = 1,
  }) {
    final skip = {if (page > 1) 'skip': '${(page - 1) * 100}'};
    return switch (kind) {
      CatalogKind.trending ||
      CatalogKind.popular => _catalog(type, 'top', skip),
      CatalogKind.topRated => _catalog(type, 'imdbRating', skip),
      CatalogKind.newReleases => _catalog(type, 'year', {
        'genre': '${DateTime.now().year}',
        ...skip,
      }),
    };
  }

  @override
  Future<List<Genre>> genres(MediaType type) async => [
    for (final g in _genres) Genre(g, g),
  ];

  @override
  Future<List<MediaItem>> byGenre(
    MediaType type,
    Genre genre, {
    int page = 1,
    SortMode sort = SortMode.popular,
  }) async {
    // Cinemeta offers popularity and rating orderings per genre; the rest
    // are sorted on the page we got.
    final items = await _catalog(
      type,
      sort == SortMode.rating ? 'imdbRating' : 'top',
      {'genre': genre.id, if (page > 1) 'skip': '${(page - 1) * 100}'},
    );
    return sort == SortMode.rating ? items : sort.apply(items);
  }

  @override
  Future<List<MediaItem>> search(String query) async {
    if (query.trim().isEmpty) return const [];
    // One kind failing (a timeout, a 5xx) still shows the other kind's
    // results; only when both fail is the search an error.
    Object? firstError;
    StackTrace? firstStack;
    Future<List<MediaItem>> kind(MediaType t) =>
        _catalog(t, 'top', {'search': query}).catchError((
          Object e,
          StackTrace st,
        ) {
          firstError ??= e;
          firstStack ??= st;
          return <MediaItem>[];
        });
    final results = await Future.wait([
      kind(MediaType.movie),
      kind(MediaType.series),
    ]);
    if (results.every((r) => r.isEmpty) && firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
    // Interleave so both kinds show near the top.
    final out = <MediaItem>[];
    for (var i = 0; i < 40; i++) {
      for (final r in results) {
        if (i < r.length) out.add(r[i]);
      }
    }
    return out;
  }

  @override
  Future<MediaDetails> details(MediaType type, String id) async {
    final j = await _get('/meta/${type.stremio}/$id.json');
    final meta = j['meta'];
    final m = meta is Map ? meta.cast<String, dynamic>() : <String, dynamic>{};
    if (m.isEmpty) {
      throw StateError('Cinemeta has no details for this title.');
    }
    final item = _item({...m, 'id': id}, type)!;

    // Newer Cinemeta responses carry cast with photos in app_extras.
    final appExtras = m['app_extras'];
    final extras = appExtras is Map ? appExtras['cast'] : null;
    final cast = extras is List
        ? [
            for (final c in _maps(extras))
              if (_str(c['name']) case final name?)
                CastMember(
                  name: name,
                  character: _str(c['character']),
                  photoUrl: _img(c['photo']),
                ),
          ]
        : [for (final n in _strList(m['cast'])) CastMember(name: n)];

    final trailers = <String>[
      for (final t in _maps(m['trailerStreams'])) ?_str(t['ytId']),
      for (final t in _maps(m['trailers'])) ?_str(t['source']),
    ];

    final episodes =
        [
          for (final v in _maps(m['videos']))
            if (_int(v['season']) case final season? when season > 0)
              Episode(
                season: season,
                episode: _int(v['episode'] ?? v['number']) ?? 0,
                title: _str(v['name']) ?? _str(v['title']) ?? 'Episode',
                overview: _str(v['overview']) ?? _str(v['description']),
                stillUrl: _img(v['thumbnail']),
                airDate: DateTime.tryParse(_str(v['released']) ?? ''),
              ),
        ]..sort(
          (a, b) => a.season != b.season
              ? a.season.compareTo(b.season)
              : a.episode.compareTo(b.episode),
        );

    final seasonNumbers = {for (final e in episodes) e.season}.toList()..sort();
    final aired = airedBounds(episodes, DateTime.now());

    return MediaDetails(
      item: item,
      runtime: int.tryParse(
        RegExp(r'\d+').firstMatch('${m['runtime'] ?? ''}')?.group(0) ?? '',
      ),
      releaseDate: _str(m['released']),
      cast: cast,
      directors: _strList(m['director']),
      trailerYoutubeKeys: trailers.toSet().toList(),
      seasons: [
        for (final s in seasonNumbers)
          SeasonSummary(
            number: s,
            name: 'Season $s',
            episodeCount: episodes.where((e) => e.season == s).length,
          ),
      ],
      episodes: episodes,
      lastAired: aired.last,
      nextAired: aired.next,
    );
  }

  @override
  Future<List<Episode>> season(String id, int season) async {
    final d = await details(MediaType.series, id);
    return d.episodes.where((e) => e.season == season).toList();
  }

  @override
  Future<Person> person(String id) =>
      throw UnsupportedError('Cinemeta has no person pages');
}
