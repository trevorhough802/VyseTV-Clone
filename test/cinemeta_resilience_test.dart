import 'dart:typed_data';

import 'package:cinevora/metadata/cinemeta_client.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

/// Serves a fixed body as text/plain, the way some mirrors serve JSON.
class _TextAdapter implements HttpClientAdapter {
  _TextAdapter(this.body);
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    200,
    headers: {
      Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// Fails every request whose path contains [failing].
class _FailingAdapter extends FakeAdapter {
  _FailingAdapter(super.routes, this.failing);
  final String failing;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (options.uri.path.contains(failing)) {
      throw DioException.connectionTimeout(
        timeout: const Duration(seconds: 1),
        requestOptions: options,
      );
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

CinemetaClient _client(HttpClientAdapter a) =>
    CinemetaClient(dio: Dio()..httpClientAdapter = a);

void main() {
  group('Cinemeta tolerates messy data', () {
    test('a malformed catalog entry is skipped, not fatal', () async {
      final c = _client(
        FakeAdapter({
          '/catalog/movie/top.json': {
            'metas': [
              {'name': 'No id at all'},
              'not even a map',
              {
                'id': 'tt1',
                'name': 'Good',
                'genres': ['Drama', null, 7],
                'imdbRating': 7.5,
                'year': 2001,
              },
            ],
          },
        }),
      );
      final items = await c.catalog(MediaType.movie, CatalogKind.popular);
      expect(items.single.id, 'tt1');
      expect(items.single.genres, ['Drama', '7']);
      expect(items.single.rating, 7.5);
      expect(items.single.year, 2001);
    });

    test('details survive odd episode and cast fields', () async {
      final c = _client(
        FakeAdapter({
          '/meta/series/tt2.json': {
            'meta': {
              'id': 'tt2',
              'type': 'series',
              'name': 'Two',
              'director': ['Someone', null],
              'app_extras': {
                'cast': [
                  {'name': 'Lead', 'character': 'Hero'},
                  {'character': 'No name'},
                ],
              },
              'trailerStreams': [
                {'ytId': null},
                {'ytId': 'yt1'},
              ],
              'videos': [
                {'season': '1', 'episode': '2', 'name': null},
                {'season': 1, 'number': 1, 'title': 'First'},
                {'season': 'x', 'episode': 1},
                null,
              ],
            },
          },
        }),
      );
      final d = await c.details(MediaType.series, 'tt2');
      expect(d.directors, ['Someone']);
      expect(d.cast.map((m) => m.name), ['Lead']);
      expect(d.trailerYoutubeKeys, ['yt1']);
      expect(d.episodes.map((e) => e.code), ['S01E01', 'S01E02']);
      expect(d.episodes.last.title, 'Episode');
    });

    test('details for an unknown title fail with a clear message', () async {
      final c = _client(
        FakeAdapter({
          '/meta/movie/tt9.json': {'meta': null},
        }),
      );
      await expectLater(
        c.details(MediaType.movie, 'tt9'),
        throwsA(isA<StateError>()),
      );
    });

    test('JSON served as text/plain still parses', () async {
      final c = _client(
        _TextAdapter('{"metas":[{"id":"tt3","name":"Plain"}]}'),
      );
      final items = await c.catalog(MediaType.movie, CatalogKind.popular);
      expect(items.single.title, 'Plain');
    });

    test('a non-JSON body reads as empty instead of throwing', () async {
      final c = _client(_TextAdapter('<html>busy</html>'));
      expect(await c.catalog(MediaType.movie, CatalogKind.popular), isEmpty);
    });
  });

  group('partial failures', () {
    final routes = <String, Object>{
      '/catalog/movie/top/search=dune.json': {
        'metas': [
          {'id': 'tt5', 'name': 'Dune', 'type': 'movie'},
        ],
      },
      '/catalog/movie/top.json': {
        'metas': [
          {'id': 'tt6', 'name': 'Movie', 'background': 'https://img/b.jpg'},
        ],
      },
      '/meta/movie/tt6.json': {
        'meta': {
          'id': 'tt6',
          'name': 'Movie',
          'background': 'https://img/b.jpg',
        },
      },
    };

    test('search keeps movie results when the series lookup fails', () async {
      final c = _client(_FailingAdapter(routes, '/series/'));
      final r = await c.search('dune');
      expect(r.single.title, 'Dune');
    });

    test('search errors only when both kinds fail', () async {
      final c = _client(_FailingAdapter(routes, '/catalog/'));
      await expectLater(c.search('dune'), throwsA(isA<DioException>()));
    });

    test('the hero still loads when one trending list fails', () async {
      final c = _client(_FailingAdapter(routes, '/series/'));
      final container = ProviderContainer(
        overrides: [metadataProvider.overrideWithValue(c)],
      );
      addTearDown(container.dispose);
      final hero = await container.read(heroItemsProvider.future);
      expect(hero.single.item.id, 'tt6');
    });

    test('the hero errors when both trending lists fail', () async {
      final MetadataProvider c = _client(_FailingAdapter(routes, '/catalog/'));
      final container = ProviderContainer(
        overrides: [metadataProvider.overrideWithValue(c)],
        // Riverpod retries failed providers by default; surface the error.
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);
      await expectLater(
        container.read(heroItemsProvider.future),
        throwsA(isA<DioException>()),
      );
    });
  });
}
