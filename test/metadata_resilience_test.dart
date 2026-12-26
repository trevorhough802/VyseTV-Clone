import 'dart:async';
import 'dart:io';

import 'package:cinevora/core/friendly_error.dart';
import 'package:cinevora/metadata/cinemeta_client.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/metadata/tmdb_client.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_adapter.dart';

DioException _bad(int code, {String host = 'v3-cinemeta.strem.io'}) =>
    DioException(
      requestOptions: RequestOptions(path: 'https://$host/x'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: 'https://$host/x'),
        statusCode: code,
      ),
    );

void main() {
  group('describeError', () {
    test('explains HTTP failures by status and host', () {
      expect(
        describeError(_bad(401, host: 'api.themoviedb.org')).message,
        contains('TMDB key was rejected'),
      );
      // A 401 from somewhere else must not blame the TMDB key.
      final other = describeError(_bad(401));
      expect(other.kind, ErrorKind.auth);
      expect(other.message, isNot(contains('TMDB')));
      expect(describeError(_bad(404)).kind, ErrorKind.notFound);
      expect(describeError(_bad(429)).message, contains('Too many requests'));
      expect(describeError(_bad(503)).message, contains('(503)'));
    });

    test('explains timeouts and connection problems', () {
      final opts = RequestOptions(path: 'https://x.test/');
      expect(
        describeError(
          DioException(
            requestOptions: opts,
            type: DioExceptionType.receiveTimeout,
          ),
        ).kind,
        ErrorKind.timeout,
      );
      expect(
        describeError(
          DioException(
            requestOptions: opts,
            type: DioExceptionType.connectionError,
          ),
        ).kind,
        ErrorKind.offline,
      );
      expect(
        describeError(
          DioException(
            requestOptions: opts,
            error: const SocketException('Failed host lookup'),
          ),
        ).kind,
        ErrorKind.offline,
      );
      expect(describeError(TimeoutException('x')).kind, ErrorKind.timeout);
    });

    test('hides parser errors and strips exception prefixes', () {
      expect(
        describeError(const FormatException('Unexpected character')).message,
        isNot(contains('Unexpected character')),
      );
      expect(describeError(StateError('Add a key.')).message, 'Add a key.');
      expect(describeError(ArgumentError('Nope.')).message, 'Nope.');
    });
  });

  testWidgets('ErrorView shows a plain sentence, never a Dio dump', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorView(error: _bad(500), onRetry: () {}),
        ),
      ),
    );
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('having trouble (500)'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  group('CinemetaClient tolerates malformed data', () {
    test('a broken meta is skipped, the rest of the row survives', () async {
      final c = CinemetaClient(
        dio: Dio()
          ..httpClientAdapter = FakeAdapter({
            '/catalog/movie/top.json': {
              'metas': [
                {'name': 'No id at all'},
                'not even a map',
                {
                  'id': 'tt1',
                  'name': 'Good',
                  'genres': ['Drama', null, {}],
                },
                {'id': 'tt2', 'name': [], 'poster': ''},
              ],
            },
          }),
      );
      final items = await c.catalog(MediaType.movie, CatalogKind.popular);
      expect(items.map((i) => i.id), ['tt1', 'tt2']);
      expect(items.first.genres, ['Drama']);
      expect(items.last.title, '');
      expect(items.last.posterUrl, isNull);
    });

    test('details survive odd cast, directors and episode numbers', () async {
      final c = CinemetaClient(
        dio: Dio()
          ..httpClientAdapter = FakeAdapter({
            '/meta/series/tt9.json': {
              'meta': {
                'type': 'series',
                'name': 'Odd',
                'director': ['Someone', null],
                'app_extras': {
                  'cast': [
                    {'name': 'Real', 'character': 'Hero'},
                    {'character': 'Nameless'},
                  ],
                },
                'trailerStreams': [
                  {'ytId': null},
                  {'ytId': 'ok'},
                ],
                'videos': [
                  {'season': 1, 'episode': '2', 'name': 'Two'},
                  {'season': 'x', 'episode': 1},
                  {'season': 1, 'number': 1, 'title': 'One'},
                ],
              },
            },
          }),
      );
      final d = await c.details(MediaType.series, 'tt9');
      expect(d.directors, ['Someone']);
      expect(d.cast.map((m) => m.name), ['Real']);
      expect(d.trailerYoutubeKeys, ['ok']);
      expect(d.episodes.map((e) => e.code), ['S01E01', 'S01E02']);
    });
  });

  group('TmdbClient tolerates malformed data', () {
    test('list results skip records without an id', () async {
      final c = TmdbClient(
        'key',
        dio: Dio()
          ..httpClientAdapter = FakeAdapter({
            '/movie/popular': {
              'results': [
                {'title': 'No id'},
                {'id': 1, 'title': 'Fine'},
              ],
            },
          }),
      );
      final items = await c.catalog(MediaType.movie, CatalogKind.popular);
      expect(items.map((i) => i.title), ['Fine']);
    });

    test('details skip cast without names and videos without keys', () async {
      final c = TmdbClient(
        'key',
        dio: Dio()
          ..httpClientAdapter = FakeAdapter({
            '/movie/5': {
              'id': 5,
              'title': 'Five',
              'credits': {
                'cast': [
                  {'id': 1, 'name': 'Named'},
                  {'id': 2},
                ],
                'crew': [
                  {'job': 'Director'},
                  {'job': 'Director', 'name': 'Dee'},
                ],
              },
              'videos': {
                'results': [
                  {'site': 'YouTube', 'type': 'Trailer'},
                  {'site': 'YouTube', 'type': 'Teaser', 'key': 'k'},
                ],
              },
            },
          }),
      );
      final d = await c.details(MediaType.movie, 'tmdb:5');
      expect(d.cast.map((m) => m.name), ['Named']);
      expect(d.directors, ['Dee']);
      expect(d.trailerYoutubeKeys, ['k']);
    });

    test('a non-TMDB id gives a readable error, not a FormatException', () {
      final c = TmdbClient(
        'key',
        dio: Dio()..httpClientAdapter = FakeAdapter({}),
      );
      expect(
        () => c.details(MediaType.movie, 'kitsu:12'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => describeError(e).message,
            'message',
            contains('another catalog'),
          ),
        ),
      );
    });

    test('details for an id TMDB cannot map explain what to do', () async {
      final adapter = FakeAdapter({
        '/find/tt404': {'movie_results': [], 'tv_results': []},
      });
      final container = ProviderContainer(
        overrides: [
          metadataProvider.overrideWithValue(
            TmdbClient('key', dio: Dio()..httpClientAdapter = adapter),
          ),
        ],
      );
      addTearDown(container.dispose);
      for (final id in ['tt404', 'kitsu:1']) {
        await expectLater(
          container.read(
            detailsProvider((type: MediaType.movie, id: id)).future,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Cinemeta'),
            ),
          ),
        );
      }
      // Non-IMDb ids never hit /find.
      expect(
        adapter.requests
            .map((r) => r.uri.path)
            .where((p) => p.contains('kitsu')),
        isEmpty,
      );
    });
  });
}
