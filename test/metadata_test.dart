import 'package:cinevora/metadata/cinemeta_client.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/metadata/tmdb_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

void main() {
  test('MediaItem survives a JSON round trip', () {
    const item = MediaItem(
      id: 'tmdb:42',
      type: MediaType.series,
      title: 'Example',
      imdbId: 'tt0000042',
      year: 2024,
      rating: 8.1,
      genres: ['Drama'],
    );
    final back = MediaItem.fromJson(item.toJson());
    expect(back, item);
    expect(back.imdbId, 'tt0000042');
    expect(back.type, MediaType.series);
    expect(back.genres, ['Drama']);
  });

  group('TmdbClient', () {
    late FakeAdapter adapter;
    late TmdbClient client;

    setUp(() {
      adapter = FakeAdapter({
        '/trending/movie/week': {
          'results': [
            {
              'id': 1,
              'title': 'Alpha',
              'release_date': '2023-05-01',
              'poster_path': '/a.jpg',
              'backdrop_path': '/b.jpg',
              'vote_average': 7.5,
              'genre_ids': [28, 12],
            },
          ],
        },
        '/tv/7': {
          'id': 7,
          'name': 'Show',
          'first_air_date': '2020-01-01',
          'genres': [
            {'id': 18, 'name': 'Drama'},
          ],
          'external_ids': {'imdb_id': 'tt777'},
          'episode_run_time': [45],
          'seasons': [
            {'season_number': 0, 'name': 'Specials'},
            {'season_number': 1, 'name': 'Season 1', 'episode_count': 8},
          ],
          'created_by': [
            {'name': 'Creator'},
          ],
          'aggregate_credits': {
            'cast': [
              {
                'id': 9,
                'name': 'Actor',
                'roles': [
                  {'character': 'Hero'},
                ],
              },
            ],
          },
          'videos': {
            'results': [
              {'site': 'YouTube', 'type': 'Featurette', 'key': 'feat'},
              {
                'site': 'YouTube',
                'type': 'Trailer',
                'key': 'trail',
                'official': true,
              },
            ],
          },
          'images': {
            'logos': [
              {'iso_639_1': 'en', 'file_path': '/logo.png'},
            ],
          },
        },
      });
      final dio = Dio()..httpClientAdapter = adapter;
      client = TmdbClient('abc123', dio: dio);
    });

    test('maps list results and uses api_key for v3 keys', () async {
      final items = await client.catalog(MediaType.movie, CatalogKind.trending);
      expect(items, hasLength(1));
      final a = items.single;
      expect(a.id, 'tmdb:1');
      expect(a.year, 2023);
      expect(a.posterUrl, 'https://image.tmdb.org/t/p/w500/a.jpg');
      expect(a.genres, ['Action', 'Adventure']);
      expect(adapter.requests.single.queryParameters['api_key'], 'abc123');
    });

    test('maps series details: trailers first, specials dropped', () async {
      final d = await client.details(MediaType.series, 'tmdb:7');
      expect(d.item.imdbId, 'tt777');
      expect(d.item.logoUrl, contains('/logo.png'));
      expect(d.trailerYoutubeKeys.first, 'trail');
      expect(d.seasons.map((s) => s.number), [1]);
      expect(d.cast.single.character, 'Hero');
      expect(d.directors, ['Creator']);
      expect(d.runtime, 45);
    });

    test('uses a bearer header for v4 read tokens', () async {
      final token = 'eyJ${'x' * 80}';
      final dio = Dio()..httpClientAdapter = adapter;
      final c = TmdbClient(token, dio: dio);
      await c.catalog(MediaType.movie, CatalogKind.trending);
      final req = adapter.requests.last;
      expect(req.headers['Authorization'], 'Bearer $token');
      expect(req.queryParameters.containsKey('api_key'), isFalse);
    });
  });

  group('CinemetaClient', () {
    test('parses catalog and series meta with episodes', () async {
      final adapter = FakeAdapter({
        '/catalog/movie/top.json': {
          'metas': [
            {
              'id': 'tt1',
              'type': 'movie',
              'name': 'One',
              'releaseInfo': '1999',
              'imdbRating': '8.4',
              'poster': 'https://img/p.jpg',
            },
          ],
        },
        '/meta/series/tt2.json': {
          'meta': {
            'id': 'tt2',
            'type': 'series',
            'name': 'Two',
            'cast': ['A', 'B'],
            'trailerStreams': [
              {'ytId': 'yt1'},
            ],
            'videos': [
              {'season': 1, 'episode': 2, 'name': 'Second'},
              {'season': 1, 'episode': 1, 'name': 'First'},
              {'season': 0, 'episode': 1, 'name': 'Special'},
              {'season': 2, 'episode': 1, 'name': 'Next'},
            ],
          },
        },
      });
      final c = CinemetaClient(dio: Dio()..httpClientAdapter = adapter);

      final top = await c.catalog(MediaType.movie, CatalogKind.popular);
      expect(top.single.year, 1999);
      expect(top.single.rating, 8.4);
      expect(top.single.imdbId, 'tt1');

      final d = await c.details(MediaType.series, 'tt2');
      expect(d.trailerYoutubeKeys, ['yt1']);
      expect(d.cast.map((e) => e.name), ['A', 'B']);
      expect(d.seasons.map((s) => s.number), [1, 2]);
      expect(d.episodes.first.title, 'First');
      expect(d.episodes.first.code, 'S01E01');
    });

    test('builds Stremio extra paths for genre search', () async {
      final adapter = FakeAdapter({});
      final c = CinemetaClient(dio: Dio()..httpClientAdapter = adapter);
      await c
          .byGenre(MediaType.series, const Genre('Sci-Fi', 'Sci-Fi'), page: 2)
          .catchError((_) => <MediaItem>[]);
      expect(
        Uri.decodeFull(adapter.requests.single.uri.path),
        '/catalog/series/top/genre=Sci-Fi&skip=100.json',
      );
    });
  });
}
