import 'package:dio/dio.dart';

import 'metadata_provider.dart';
import 'models.dart';

/// TMDB v3 client. Accepts either a v3 API key or a v4 read access token
/// (the long `eyJ...` string), whichever the user pastes into Settings.
class TmdbClient implements MetadataProvider {
  TmdbClient(String credential, {Dio? dio, this.language = 'en-US'})
    : _dio = dio ?? Dio() {
    _dio.options = _dio.options.copyWith(
      baseUrl: 'https://api.themoviedb.org/3',
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        if (_isBearer(credential)) 'Authorization': 'Bearer $credential',
        'Accept': 'application/json',
      },
      queryParameters: {
        if (!_isBearer(credential)) 'api_key': credential,
        'language': language,
      },
    );
  }

  final Dio _dio;
  final String language;

  static bool _isBearer(String c) => c.startsWith('eyJ') && c.length > 60;

  static const _img = 'https://image.tmdb.org/t/p';
  static String? poster(String? p) => p == null ? null : '$_img/w500$p';
  static String? backdrop(String? p) => p == null ? null : '$_img/w1280$p';
  static String? profile(String? p) => p == null ? null : '$_img/w185$p';
  static String? still(String? p) => p == null ? null : '$_img/w500$p';
  static String? logo(String? p) => p == null ? null : '$_img/w500$p';

  @override
  String get name => 'TMDB';

  @override
  bool get supportsPeople => true;

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, dynamic>? query,
  ]) async {
    final res = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: query,
    );
    return res.data ?? const {};
  }

  /// Quick check used by the Settings page.
  Future<bool> validate() async {
    try {
      await _get('/configuration');
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _id(int id) => 'tmdb:$id';
  static int _num(String id) => int.parse(id.replaceFirst('tmdb:', ''));

  static int? _year(String? date) => (date == null || date.length < 4)
      ? null
      : int.tryParse(date.substring(0, 4));

  MediaItem _item(Map<String, dynamic> j, [MediaType? forced]) {
    final type =
        forced ??
        ((j['media_type'] == 'tv' || j.containsKey('first_air_date'))
            ? MediaType.series
            : MediaType.movie);
    final ids = j['external_ids'] as Map<String, dynamic>?;
    return MediaItem(
      id: _id(j['id'] as int),
      type: type,
      title: (j['title'] ?? j['name'] ?? '') as String,
      imdbId: (j['imdb_id'] ?? ids?['imdb_id']) as String?,
      overview: j['overview'] as String?,
      posterUrl: poster(j['poster_path'] as String?),
      backdropUrl: backdrop(j['backdrop_path'] as String?),
      logoUrl: _bestLogo(j),
      year: _year((j['release_date'] ?? j['first_air_date']) as String?),
      rating: (j['vote_average'] as num?)?.toDouble(),
      genres: [
        for (final g in (j['genres'] as List? ?? const []))
          (g as Map)['name'] as String,
        for (final g in (j['genre_ids'] as List? ?? const []))
          if (_genreNames[g] != null) _genreNames[g]!,
      ],
    );
  }

  static String? _bestLogo(Map<String, dynamic> j) {
    final logos = (j['images'] as Map?)?['logos'] as List?;
    if (logos == null || logos.isEmpty) return null;
    final en = logos.cast<Map>().firstWhere(
      (l) => l['iso_639_1'] == 'en',
      orElse: () => logos.first as Map,
    );
    return logo(en['file_path'] as String?);
  }

  List<MediaItem> _results(Map<String, dynamic> j, [MediaType? t]) => [
    for (final r in (j['results'] as List? ?? const []))
      if ((r as Map)['media_type'] != 'person')
        _item(r.cast<String, dynamic>(), t),
  ];

  @override
  Future<List<MediaItem>> catalog(
    MediaType type,
    CatalogKind kind, {
    int page = 1,
  }) async {
    final t = type.tmdb;
    final path = switch (kind) {
      CatalogKind.trending => '/trending/$t/week',
      CatalogKind.popular => '/$t/popular',
      CatalogKind.topRated => '/$t/top_rated',
      CatalogKind.newReleases =>
        type == MediaType.movie ? '/movie/now_playing' : '/tv/on_the_air',
    };
    return _results(await _get(path, {'page': page}), type);
  }

  @override
  Future<List<Genre>> genres(MediaType type) async {
    final j = await _get('/genre/${type.tmdb}/list');
    return [
      for (final g in (j['genres'] as List? ?? const []))
        Genre('${(g as Map)['id']}', g['name'] as String),
    ];
  }

  @override
  Future<List<MediaItem>> byGenre(
    MediaType type,
    Genre genre, {
    int page = 1,
    SortMode sort = SortMode.popular,
  }) async {
    final date = type == MediaType.movie
        ? 'primary_release_date'
        : 'first_air_date';
    final j = await _get('/discover/${type.tmdb}', {
      'with_genres': genre.id,
      'sort_by': switch (sort) {
        SortMode.popular => 'popularity.desc',
        SortMode.rating => 'vote_average.desc',
        SortMode.newest => '$date.desc',
        SortMode.oldest => '$date.asc',
        SortMode.title => type == MediaType.movie ? 'title.asc' : 'name.asc',
      },
      'vote_count.gte': sort == SortMode.rating ? 300 : 50,
      if (sort == SortMode.newest)
        '$date.lte': DateTime.now().toIso8601String().substring(0, 10),
      'page': page,
    });
    return _results(j, type);
  }

  @override
  Future<List<MediaItem>> search(String query) async {
    if (query.trim().isEmpty) return const [];
    final j = await _get('/search/multi', {
      'query': query,
      'include_adult': false,
    });
    return _results(j);
  }

  @override
  Future<MediaDetails> details(MediaType type, String id) async {
    final isTv = type == MediaType.series;
    final j = await _get('/${type.tmdb}/${_num(id)}', {
      'append_to_response':
          '${isTv ? 'aggregate_credits' : 'credits'},videos,images,external_ids,recommendations',
      'include_image_language': 'en,null',
      'include_video_language': 'en,null',
    });
    final item = _item(j, type);

    final credits =
        (j[isTv ? 'aggregate_credits' : 'credits'] as Map?) ?? const {};
    final cast = [
      for (final c in (credits['cast'] as List? ?? const []).take(30))
        CastMember(
          id: _id((c as Map)['id'] as int),
          name: c['name'] as String,
          character:
              c['character'] as String? ??
              ((c['roles'] as List?)?.isNotEmpty == true
                  ? (c['roles'] as List).first['character'] as String?
                  : null),
          photoUrl: profile(c['profile_path'] as String?),
        ),
    ];
    final directors = isTv
        ? [
            for (final c in (j['created_by'] as List? ?? const []))
              (c as Map)['name'] as String,
          ]
        : [
            for (final c in (credits['crew'] as List? ?? const []))
              if ((c as Map)['job'] == 'Director') c['name'] as String,
          ];

    final videos =
        ((j['videos'] as Map?)?['results'] as List? ?? const [])
            .cast<Map>()
            .where((v) => v['site'] == 'YouTube')
            .toList()
          ..sort((a, b) => _videoScore(b).compareTo(_videoScore(a)));

    final seasons = [
      for (final s in (j['seasons'] as List? ?? const []))
        if (((s as Map)['season_number'] as int) > 0)
          SeasonSummary(
            number: s['season_number'] as int,
            name: s['name'] as String? ?? 'Season ${s['season_number']}',
            episodeCount: s['episode_count'] as int?,
            posterUrl: poster(s['poster_path'] as String?),
          ),
    ];

    final runtimes = j['episode_run_time'] as List?;
    return MediaDetails(
      item: item,
      tagline: j['tagline'] as String?,
      runtime:
          j['runtime'] as int? ??
          (runtimes != null && runtimes.isNotEmpty
              ? runtimes.first as int
              : null),
      releaseDate: (j['release_date'] ?? j['first_air_date']) as String?,
      status: j['status'] as String?,
      cast: cast,
      directors: directors,
      trailerYoutubeKeys: [for (final v in videos) v['key'] as String],
      seasons: seasons,
      recommendations: _results(
        (j['recommendations'] as Map?)?.cast<String, dynamic>() ?? const {},
        type,
      ),
    );
  }

  static int _videoScore(Map v) {
    var s = 0;
    if (v['type'] == 'Trailer') s += 4;
    if (v['type'] == 'Teaser') s += 2;
    if (v['official'] == true) s += 1;
    return s;
  }

  @override
  Future<List<Episode>> season(String id, int season) async {
    final j = await _get('/tv/${_num(id)}/season/$season');
    return [
      for (final e in (j['episodes'] as List? ?? const []))
        Episode(
          season: season,
          episode: (e as Map)['episode_number'] as int,
          title: e['name'] as String? ?? 'Episode ${e['episode_number']}',
          overview: e['overview'] as String?,
          stillUrl: still(e['still_path'] as String?),
          airDate: DateTime.tryParse(e['air_date'] as String? ?? ''),
          runtime: e['runtime'] as int?,
          rating: (e['vote_average'] as num?)?.toDouble(),
        ),
    ];
  }

  @override
  Future<Person> person(String id) async {
    final j = await _get('/person/${_num(id)}', {
      'append_to_response': 'combined_credits',
    });
    final cast =
        ((j['combined_credits'] as Map?)?['cast'] as List? ?? const [])
            .cast<Map>()
            .where((c) => c['poster_path'] != null)
            .toList()
          ..sort(
            (a, b) => ((b['popularity'] as num?) ?? 0).compareTo(
              (a['popularity'] as num?) ?? 0,
            ),
          );
    final seen = <int>{};
    return Person(
      id: id,
      name: j['name'] as String? ?? '',
      biography: j['biography'] as String?,
      photoUrl: j['profile_path'] == null
          ? null
          : '$_img/h632${j['profile_path']}',
      birthday: j['birthday'] as String?,
      placeOfBirth: j['place_of_birth'] as String?,
      knownFor: j['known_for_department'] as String?,
      credits: [
        for (final c in cast)
          if (seen.add(c['id'] as int)) _item(c.cast<String, dynamic>()),
      ],
    );
  }

  /// Maps an IMDb id to a TMDB item (used to open library items that were
  /// saved while Cinemeta was the active provider).
  Future<MediaItem?> findByImdb(String imdbId) async {
    final j = await _get('/find/$imdbId', {'external_source': 'imdb_id'});
    final movie = (j['movie_results'] as List?)?.cast<Map>();
    if (movie != null && movie.isNotEmpty) {
      return _item(movie.first.cast<String, dynamic>(), MediaType.movie);
    }
    final tv = (j['tv_results'] as List?)?.cast<Map>();
    if (tv != null && tv.isNotEmpty) {
      return _item(tv.first.cast<String, dynamic>(), MediaType.series);
    }
    return null;
  }

  /// TMDB genre ids for list endpoints that only return `genre_ids`.
  static const Map<int, String> _genreNames = {
    28: 'Action',
    12: 'Adventure',
    16: 'Animation',
    35: 'Comedy',
    80: 'Crime',
    99: 'Documentary',
    18: 'Drama',
    10751: 'Family',
    14: 'Fantasy',
    36: 'History',
    27: 'Horror',
    10402: 'Music',
    9648: 'Mystery',
    10749: 'Romance',
    878: 'Science Fiction',
    10770: 'TV Movie',
    53: 'Thriller',
    10752: 'War',
    37: 'Western',
    10759: 'Action & Adventure',
    10762: 'Kids',
    10763: 'News',
    10764: 'Reality',
    10765: 'Sci-Fi & Fantasy',
    10766: 'Soap',
    10767: 'Talk',
    10768: 'War & Politics',
  };
}
