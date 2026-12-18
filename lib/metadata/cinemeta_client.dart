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
    final res = await _dio.get<Map<String, dynamic>>('$baseUrl$path');
    return res.data ?? const {};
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
    // One broken entry (no id, odd field types) shouldn't blank a whole
    // row or search, so malformed metas are skipped rather than thrown.
    return [
      for (final m in (j['metas'] as List? ?? const []))
        if (m is Map) ?_tryItem(m.cast<String, dynamic>(), type),
    ];
  }

  static MediaItem? _tryItem(Map<String, dynamic> m, MediaType fallback) {
    try {
      return _item(m, fallback);
    } catch (_) {
      return null;
    }
  }

  /// [v] when it's a non-empty string, else null.
  static String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

  /// The strings in [v] when it's a list, skipping anything else.
  static List<String> _strings(Object? v) => [
    if (v is List)
      for (final x in v)
        if (x is String && x.isNotEmpty) x,
  ];

  static int? _year(Map<String, dynamic> m) {
    final r = (m['year'] ?? m['releaseInfo'])?.toString();
    if (r == null || r.length < 4) return null;
    return int.tryParse(r.substring(0, 4));
  }

  static String? _img(Object? url) => _str(url);

  static MediaItem _item(Map<String, dynamic> m, MediaType fallback) {
    final id = _str(m['imdb_id']) ?? _str(m['id']);
    if (id == null) throw const FormatException('Cinemeta meta without an id');
    final type = _str(m['type']);
    return MediaItem(
      id: id,
      type: type == null ? fallback : MediaType.parse(type),
      title: _str(m['name']) ?? '',
      imdbId: id.startsWith('tt') ? id : null,
      overview: _str(m['description']),
      posterUrl: _img(m['poster']),
      backdropUrl: _img(m['background']),
      logoUrl: _img(m['logo']),
      year: _year(m),
      rating: double.tryParse('${m['imdbRating'] ?? ''}'),
      genres: _strings(m['genres'] ?? m['genre']),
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
    final results = await Future.wait([
      _catalog(MediaType.movie, 'top', {'search': query}),
      _catalog(MediaType.series, 'top', {'search': query}),
    ]);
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
    final m = (j['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
    final item = _item({...m, 'id': id}, type);

    // Newer Cinemeta responses carry cast with photos in app_extras.
    final extras = (m['app_extras'] as Map?)?['cast'] as List?;
    final cast = extras != null
        ? [
            for (final c in extras)
              if (c is Map && _str(c['name']) != null)
                CastMember(
                  name: _str(c['name'])!,
                  character: _str(c['character']),
                  photoUrl: _img(c['photo']),
                ),
          ]
        : [for (final n in _strings(m['cast'])) CastMember(name: n)];

    final trailers = <String>[
      for (final t in (m['trailerStreams'] as List? ?? const []))
        if (t is Map && _str(t['ytId']) != null) _str(t['ytId'])!,
      for (final t in (m['trailers'] as List? ?? const []))
        if (t is Map && _str(t['source']) != null) _str(t['source'])!,
    ];

    final episodes =
        [
          for (final v in (m['videos'] as List? ?? const []))
            if (v is Map && v['season'] is num && (v['season'] as num) > 0)
              Episode(
                season: (v['season'] as num).toInt(),
                episode: _episodeNumber(v),
                title: _str(v['name']) ?? _str(v['title']) ?? 'Episode',
                overview: _str(v['overview']) ?? _str(v['description']),
                stillUrl: _img(v['thumbnail']),
                airDate: DateTime.tryParse('${v['released'] ?? ''}'),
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
      directors: _strings(m['director']),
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

  static int _episodeNumber(Map v) {
    final n = v['episode'] ?? v['number'];
    if (n is num) return n.toInt();
    return int.tryParse('${n ?? ''}') ?? 0;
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
