import 'dart:convert';
import 'dart:typed_data';

import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/metadata/tmdb_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves canned TMDB JSON by path.
class _Fake implements HttpClientAdapter {
  _Fake(this.routes);
  final Map<String, Object> routes;
  final seen = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    seen.add(o.uri);
    final hit = routes[o.uri.path.replaceFirst('/3', '')];
    return ResponseBody.fromString(
      jsonEncode(hit ?? {'results': []}),
      hit == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object> movie(int id, String title, String date) => {
  'id': id,
  'title': title,
  'release_date': date,
  'poster_path': '/p$id.jpg',
  'media_type': 'movie',
};

void main() {
  test('movie details → collection + MCU universe', () async {
    final fake = _Fake({
      '/movie/1726': {
        ...movie(1726, 'Iron Man', '2008-05-02'),
        'belongs_to_collection': {'id': 131292, 'name': 'Iron Man Collection'},
        'keywords': {
          'keywords': [
            {'id': 180547, 'name': 'marvel cinematic universe (mcu)'},
          ],
        },
        'production_companies': [
          {'id': 420, 'name': 'Marvel Studios'},
        ],
      },
      '/collection/131292': {
        'parts': [
          movie(68721, 'Iron Man 3', '2013-04-18'),
          movie(1726, 'Iron Man', '2008-05-02'),
          movie(10138, 'Iron Man 2', '2010-04-28'),
        ],
      },
      '/discover/movie': {
        'results': [movie(1724, 'The Incredible Hulk', '2008-06-12')],
      },
      '/discover/tv': {'results': []},
    });
    final dio = Dio()..httpClientAdapter = fake;
    final c = TmdbClient('k' * 32, dio: dio);
    final d = await c.details(MediaType.movie, 'tmdb:1726');
    expect(d.franchise, isNotNull);
    final f = await c.franchise(d.franchise!, self: d.item.key);
    expect(f, isNotNull, reason: fake.seen.join('\n'));
    expect(f!.items.map((i) => i.title), [
      'Iron Man 2',
      'Iron Man 3',
      'The Incredible Hulk',
    ]);
  });
}
