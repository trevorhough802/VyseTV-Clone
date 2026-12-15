import 'dart:convert';
import 'dart:typed_data';

import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/models.dart';
import 'package:cinevora/sources/source_aggregator.dart';
import 'package:cinevora/sources/torbox.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const movie = MediaItem(
  id: 'tmdb:9',
  type: MediaType.movie,
  title: 'Movie',
  imdbId: 'tt9',
);

void main() {
  test('a failed resolve is retried, a good one is remembered', () async {
    StreamResolver.clearCache();
    final resolver = StreamResolver(null);
    const r = StreamRequest(item: movie);
    final torrent = StreamSource(provider: 'T', title: 'x', infoHash: 'h');
    await expectLater(
      resolver.resolve(torrent, r),
      throwsA(isA<TorboxException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(resolver.isWarm(torrent, r), isFalse);

    final direct = StreamSource(provider: 'P', title: 'y', url: 'https://a/b');
    final a = resolver.resolve(direct, r);
    expect(identical(a, resolver.resolve(direct, r)), isTrue);
    expect(StreamResolver.cacheSize, 1);
  });

  test('one failed TorBox cache chunk keeps the others', () async {
    final adapter = _ChunkAdapter(failChunk: 1);
    final c = TorboxClient('k', dio: Dio()..httpClientAdapter = adapter);
    final hashes = [for (var i = 0; i < 120; i++) 'H$i'];
    final checked = <String>{};
    final cached = await c.checkCached(hashes, checked: checked);
    // First chunk (90 hashes) answered; the second (30) failed.
    expect(checked.length, 90);
    expect(cached, contains('h0'));
    expect(cached.every(checked.contains), isTrue);
  });

  test('TorBox cache check throws when every chunk fails', () async {
    final adapter = _ChunkAdapter(failChunk: 0);
    final c = TorboxClient('k', dio: Dio()..httpClientAdapter = adapter);
    await expectLater(c.checkCached(['a', 'b']), throwsA(isA<Exception>()));
  });

  test('pickFile leaves the caller\'s file list in order', () {
    final files = [
      {'id': 1, 'name': 'a.nfo', 'size': 1},
      {'id': 2, 'name': 'b.txt', 'size': 9},
    ];
    final f = TorboxClient.pickFile(
      files,
      StreamSource(provider: 'T', title: 'x', infoHash: 'h'),
      const StreamRequest(item: movie),
    );
    expect(f['id'], 2);
    expect(files.first['id'], 1);
  });
}

/// Answers TorBox cache checks, marking every even hash cached, and fails
/// the request whose first hash starts chunk [failChunk] (90 per chunk).
class _ChunkAdapter implements HttpClientAdapter {
  _ChunkAdapter({required this.failChunk});
  final int failChunk;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final hashes = '${options.queryParameters['hash']}'.split(',');
    final first = hashes.first == 'a'
        ? 0
        : int.parse(hashes.first.substring(1));
    if (first ~/ 90 == failChunk) {
      return ResponseBody.fromString('busy', 503);
    }
    final data = {
      for (final h in hashes)
        if ((int.tryParse(h.substring(1)) ?? 0).isEven) h: {'name': h},
    };
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
