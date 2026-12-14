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
    return [
      for (final m in (j['metas'] as List? ?? const []))
        _item((m as Map).cast<String, dynamic>(), type),
    ];
  }

  static int? _year(Map<String, dynamic> m) {
    final r = (m['year'] ?? m['releaseInfo'])?.toString();
    if (r == null || r.length < 4) return null;
    return int.tryParse(r.substring(0, 4));
  }

  static String? _img(String? url) => (url == null || url.isEmpty) ? null : url;

  static MediaItem _item(Map<String, dynamic> m, MediaType fallback) {
    final id = (m['imdb_id'] ?? m['id']) as String;
    return MediaItem(
      id: id,
      type: m['type'] == null ? fallback : MediaType.parse(m['type'] as String),
      title: (m['name'] ?? '') as String,
      imdbId: id.startsWith('tt') ? id : null,
      overview: m['description'] as String?,
      posterUrl: _img(m['poster'] as String?),
      backdropUrl: _img(m['background'] as String?),
      logoUrl: _img(m['logo'] as String?),
      year: _year(m),
      rating: double.tryParse('${m['imdbRating'] ?? ''}'),
      genres:
          ((m['genres'] ?? m['genre']) as List?)?.cast<String>() ?? const [],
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
              CastMember(
                name: (c as Map)['name'] as String,
                character: c['character'] as String?,
                photoUrl: _img(c['photo'] as String?),
              ),
          ]
        : [
            for (final n in (m['cast'] as List? ?? const []))
              CastMember(name: n as String),
          ];

    final trailers = <String>[
      for (final t in (m['trailerStreams'] as List? ?? const []))
        if ((t as Map)['ytId'] != null) t['ytId'] as String,
      for (final t in (m['trailers'] as List? ?? const []))
        if ((t as Map)['source'] != null) t['source'] as String,
    ];

    final episodes =
        [
          for (final v in (m['videos'] as List? ?? const []))
            if ((v as Map)['season'] != null && (v['season'] as num) > 0)
              Episode(
                season: (v['season'] as num).toInt(),
                episode: ((v['episode'] ?? v['number'] ?? 0) as num).toInt(),
                title: (v['name'] ?? v['title'] ?? 'Episode') as String,
                overview: (v['overview'] ?? v['description']) as String?,
                stillUrl: _img(v['thumbnail'] as String?),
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
      releaseDate: m['released'] as String?,
      cast: cast,
      directors: (m['director'] as List?)?.cast<String>() ?? const [],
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
