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
  static int _num(String id) {
    final n = int.tryParse(id.replaceFirst('tmdb:', ''));
    if (n == null) {
      throw ArgumentError(
        'This title comes from another catalog and can\'t be opened with '
        'TMDB.',
      );
    }
    return n;
  }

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

  /// List results, skipping people and any entry too malformed to show
  /// (one bad record shouldn't blank a whole row or search).
  List<MediaItem> _results(Map<String, dynamic> j, [MediaType? t]) => [
    for (final r in (j['results'] as List? ?? const []))
      if (r is Map && r['media_type'] != 'person')
        ?_tryItem(r.cast<String, dynamic>(), t),
  ];

  MediaItem? _tryItem(Map<String, dynamic> j, [MediaType? t]) {
    try {
      return _item(j, t);
    } catch (_) {
      return null;
    }
  }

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
          '${isTv ? 'aggregate_credits' : 'credits'},videos,images,external_ids,recommendations,keywords',
      'include_image_language': 'en,null',
      'include_video_language': 'en,null',
    });
    final item = _item(j, type);

    final credits =
        (j[isTv ? 'aggregate_credits' : 'credits'] as Map?) ?? const {};
    final cast = [
      for (final c in (credits['cast'] as List? ?? const []).take(30))
        if (c is Map && c['id'] is int && c['name'] is String)
          CastMember(
            id: _id(c['id'] as int),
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
              if (c is Map && c['name'] is String) c['name'] as String,
          ]
        : [
            for (final c in (credits['crew'] as List? ?? const []))
              if (c is Map && c['job'] == 'Director' && c['name'] is String)
                c['name'] as String,
          ];

    final videos =
        ((j['videos'] as Map?)?['results'] as List? ?? const [])
            .cast<Map>()
            .where((v) => v['site'] == 'YouTube')
            .toList()
          ..removeWhere((v) => v['key'] is! String)
          ..sort((a, b) => _videoScore(b).compareTo(_videoScore(a)));

    final seasons = [
      for (final s in (j['seasons'] as List? ?? const []))
        if (s is Map &&
            s['season_number'] is int &&
            (s['season_number'] as int) > 0)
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
      franchise: franchiseRefFrom(j),
      lastAired: _episode(j['last_episode_to_air']),
      nextAired: _episode(j['next_episode_to_air']),
    );
  }

  static Episode? _episode(Object? e) {
    if (e is! Map || e['season_number'] is! int) return null;
    return Episode(
      season: e['season_number'] as int,
      episode: e['episode_number'] as int? ?? 0,
      title: e['name'] as String? ?? 'Episode ${e['episode_number']}',
      overview: e['overview'] as String?,
      stillUrl: still(e['still_path'] as String?),
      airDate: DateTime.tryParse(e['air_date'] as String? ?? ''),
      runtime: e['runtime'] as int?,
    );
  }

  /// Franchise keywords on TMDB, matched by name (ids come from the data).
  /// Value is the name shown on the row.
  static const _universeKeywords = <String, String>{
    'marvel cinematic universe': 'Marvel Cinematic Universe',
    'dc extended universe': 'DC Universe',
    'dc universe': 'DC Universe',
    'dcu': 'DC Universe',
    'wizarding world': 'Wizarding World',
    'monsterverse': 'MonsterVerse',
    'the conjuring universe': 'The Conjuring Universe',
    'conjuring universe': 'The Conjuring Universe',
    'middle-earth': 'Middle-earth',
    'star wars': 'Star Wars',
    'star trek': 'Star Trek',
    'transformers': 'Transformers',
    'x-men': 'X-Men',
    'james bond': 'James Bond',
    'jurassic park': 'Jurassic Park',
    'fast and furious': 'Fast & Furious',
    'alien franchise': 'Alien',
    'predator franchise': 'Predator',
    'spider-verse': 'Spider-Verse',
    "sony's spider-man universe": 'Spider-Man Universe',
    'dark universe': 'Dark Universe',
    'wizarding world of harry potter': 'Wizarding World',
  };

  /// Studios whose whole slate is one shared universe.
  static const _universeStudios = <String, String>{
    'marvel studios': 'Marvel Cinematic Universe',
    'dc studios': 'DC Universe',
    'dc films': 'DC Universe',
    'marvel television': 'Marvel Cinematic Universe',
  };

  /// Visible for tests.
  static FranchiseRef? franchiseRefFrom(Map<String, dynamic> j) {
    final col = j['belongs_to_collection'] as Map?;
    final kw = (j['keywords'] as Map?) ?? const {};
    final keywords = ((kw['keywords'] ?? kw['results']) as List? ?? const [])
        .cast<Map>();
    int? keywordId;
    String? universe;
    for (final k in keywords) {
      // TMDB spells some with an abbreviation: "... universe (mcu)".
      final name = (k['name'] as String? ?? '')
          .toLowerCase()
          .replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '')
          .trim();
      var hit = _universeKeywords[name];
      if (hit == null &&
          RegExp(r'^.+ (cinematic|extended|shared) universe$').hasMatch(name)) {
        hit = _titleCase(name);
      }
      if (hit != null) {
        keywordId = k['id'] as int?;
        universe = hit;
        break;
      }
    }
    int? companyId;
    if (keywordId == null) {
      for (final c
          in (j['production_companies'] as List? ?? const []).cast<Map>()) {
        final hit =
            _universeStudios[(c['name'] as String? ?? '').toLowerCase()];
        if (hit != null) {
          companyId = c['id'] as int?;
          universe = hit;
          break;
        }
      }
    }
    if (col == null && keywordId == null && companyId == null) return null;
    return FranchiseRef(
      collectionId: col?['id'] as int?,
      collectionName: col?['name'] as String?,
      universeName: universe,
      keywordId: keywordId,
      companyId: companyId,
    );
  }

  static String _titleCase(String s) => s
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');

  /// Everything in [ref]'s franchise: the collection's films in release
  /// order first, then the rest of the shared universe (movies and shows)
  /// in release order. [self] is left out.
  Future<Franchise?> franchise(FranchiseRef ref, {String? self}) async {
    Future<List<MediaItem>> safe(Future<List<MediaItem>> f) =>
        f.catchError((_) => <MediaItem>[]);

    Future<List<MediaItem>> collection() async {
      final j = await _get('/collection/${ref.collectionId}');
      final parts = _results({
        'results': j['parts'] ?? const [],
      }, MediaType.movie)..sort(_byYear);
      return parts;
    }

    Future<List<MediaItem>> universe(MediaType t, int page) async {
      final date = t == MediaType.movie
          ? 'primary_release_date'
          : 'first_air_date';
      final j = await _get('/discover/${t.tmdb}', {
        if (ref.keywordId != null) 'with_keywords': ref.keywordId,
        if (ref.keywordId == null) 'with_companies': ref.companyId,
        'sort_by': 'popularity.desc',
        '$date.lte': DateTime.now()
            .add(const Duration(days: 120))
            .toIso8601String()
            .substring(0, 10),
        'page': page,
      });
      return _results(j, t);
    }

    final lists = await Future.wait([
      if (ref.collectionId != null) safe(collection()),
      if (ref.hasUniverse) ...[
        safe(universe(MediaType.movie, 1)),
        safe(universe(MediaType.movie, 2)),
        safe(universe(MediaType.series, 1)),
      ],
    ]);
    final first = ref.collectionId != null ? lists.first : <MediaItem>[];
    final rest = [
      for (final l in lists.skip(ref.collectionId != null ? 1 : 0)) ...l,
    ]..sort(_byYear);
    final seen = <String>{?self};
    final items = [
      for (final i in [...first, ...rest])
        if (i.posterUrl != null && seen.add(i.key)) i,
    ];
    if (items.isEmpty) return null;
    return Franchise(name: ref.name, items: items);
  }

  static int _byYear(MediaItem a, MediaItem b) =>
      (a.year ?? 9999).compareTo(b.year ?? 9999);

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
        if (e is Map && e['episode_number'] is int)
          Episode(
            season: season,
            episode: e['episode_number'] as int,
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
          if (c['id'] is int && seen.add(c['id'] as int))
            ?_tryItem(c.cast<String, dynamic>()),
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
