import 'dart:typed_data';

import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/stremio_addons.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

/// Serves a fixed body with a fixed content type, like a static host
/// that sends JSON as text/plain.
class _PlainAdapter implements HttpClientAdapter {
  _PlainAdapter(this.body);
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

const _addon = AddonManifest(
  transportUrl: 'https://addon',
  id: 'a',
  name: 'A',
  version: '1',
);

const _movie = MediaItem(id: 'tt2', type: MediaType.movie, title: 'Movie');

void main() {
  group('Stremio addon resilience', () {
    test('installs a manifest served as text/plain', () async {
      final c = StremioClient(
        dio: Dio()
          ..httpClientAdapter = _PlainAdapter(
            '{"id":"x.addon","name":"X","version":"1.0.0",'
            '"resources":["stream"],"types":["movie",null,3]}',
          ),
      );
      final m = await c.fetchManifest('https://x.example/manifest.json');
      expect(m.id, 'x.addon');
      expect(m.types, ['movie']);
      expect(m.hasStreams, isTrue);
    });

    test('non-JSON body is reported as not a manifest', () async {
      final c = StremioClient(
        dio: Dio()..httpClientAdapter = _PlainAdapter('<html>nope</html>'),
      );
      expect(
        c.fetchManifest('https://x.example'),
        throwsA(isA<FormatException>()),
      );
    });

    test('one malformed stream does not drop the others', () async {
      final c = StremioClient(
        dio: Dio()
          ..httpClientAdapter = _PlainAdapter(
            '{"streams":['
            '"junk",'
            '{"url":"https://a/1.mp4","name":1080,"behaviorHints":"x"},'
            '{"infoHash":"ABC","fileIdx":"2",'
            '"behaviorHints":{"videoSize":"1024","proxyHeaders":5}},'
            '{"url":"","infoHash":""}'
            ']}',
          ),
      );
      final s = await c.streams(_addon, 'movie', 'tt2');
      expect(s, hasLength(2));
      expect(s[0].url, 'https://a/1.mp4');
      expect(s[0].title, '1080');
      expect(s[1].infoHash, 'abc');
      expect(s[1].fileIdx, 2);
      expect(s[1].sizeBytes, 1024);
    });

    test('subtitles tolerate missing or odd language fields', () async {
      final c = StremioClient(
        dio: Dio()
          ..httpClientAdapter = _PlainAdapter(
            '{"subtitles":[{"url":"https://s/1.srt","lang":7},'
            '{"url":"https://s/2.srt","lang":"eng"},"bad"]}',
          ),
      );
      final subs = await c.subtitles(_addon, 'movie', 'tt2');
      expect(subs.map((s) => s.language), ['und', 'eng']);
    });
  });

  group('Stored history and library', () {
    test('a corrupt history record is skipped, not fatal', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('h.db');
      final store = HistoryStore(db);
      await store.save(
        WatchProgress(
          item: _movie,
          position: const Duration(minutes: 20),
          duration: const Duration(minutes: 90),
          updatedAt: DateTime(2026),
        ),
      );
      await stringMapStoreFactory.store('history').record('broken').put(db, {
        'item': 'not a map',
      });
      final all = await store.watchAll().first;
      expect(all.single.item.id, 'tt2');
    });

    test('a corrupt library record is skipped, not fatal', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('l.db');
      final store = LibraryStore(db);
      await store.add(_movie);
      await stringMapStoreFactory.store('library').record('broken').put(db, {
        'addedAt': 'yesterday',
      });
      final all = await store.watchAll().first;
      expect(all.single.item.id, 'tt2');
    });
  });
}
