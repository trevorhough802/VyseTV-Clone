import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/sources/models.dart';
import 'package:cinevora/sources/stremio_addons.dart';
import 'package:cinevora/sources/torbox.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

const show = MediaItem(
  id: 'tmdb:1',
  type: MediaType.series,
  title: 'Show',
  imdbId: 'tt100',
);

void main() {
  group('StreamRequest', () {
    test('builds Stremio ids', () {
      expect(const StreamRequest(item: show).stremioId, 'tt100');
      expect(
        const StreamRequest(item: show, season: 2, episode: 5).stremioId,
        'tt100:2:5',
      );
      expect(
        const StreamRequest(item: show, season: 2, episode: 5).label,
        'Show · S02E05',
      );
    });
  });

  group('StreamQuality', () {
    test('parses common release names', () {
      expect(StreamQuality.parse('Movie.2023.2160p.WEB-DL'), StreamQuality.uhd);
      expect(StreamQuality.parse('4K HDR'), StreamQuality.uhd);
      expect(StreamQuality.parse('x 1080p x'), StreamQuality.fhd);
      expect(StreamQuality.parse('720p'), StreamQuality.hd);
      expect(StreamQuality.parse('HDCAM'), StreamQuality.cam);
      expect(StreamQuality.parse('mystery'), StreamQuality.unknown);
    });

    test('instant results outrank bigger uncached ones', () {
      final cached1080 = StreamSource(
        provider: 'a',
        title: '1080p',
        infoHash: 'x',
        cached: true,
      );
      final uncached4k = StreamSource(
        provider: 'a',
        title: '2160p',
        infoHash: 'y',
        cached: false,
        sizeBytes: 60 << 30,
      );
      expect(cached1080.score, greaterThan(uncached4k.score));
    });
  });

  group('Stremio addons', () {
    test('normalizes install links', () {
      expect(
        StremioClient.normalize('stremio://addon.example/abc/manifest.json'),
        'https://addon.example/abc',
      );
      expect(
        StremioClient.normalize('https://a.b/manifest.json/'),
        'https://a.b',
      );
      expect(StremioClient.normalize('a.b/'), 'https://a.b');
    });

    test('parses manifests with object resources', () {
      final m = AddonManifest.parse('https://a.b', {
        'id': 'x',
        'name': 'X',
        'version': '1.0.0',
        'types': ['movie', 'series', 'channel'],
        'resources': [
          'catalog',
          {
            'name': 'stream',
            'types': ['movie', 'series'],
            'idPrefixes': ['tt'],
          },
        ],
      });
      expect(m.hasStreams, isTrue);
      expect(m.servesStreams('series', 'tt1:1:1'), isTrue);
      expect(m.servesStreams('series', 'kitsu:1'), isFalse);
      expect(m.servesStreams('channel', 'tt1'), isFalse);
      expect(AddonManifest.fromJson(m.toJson()).idPrefixes, ['tt']);
    });

    test('parses stream objects', () {
      final torrent = StremioClient.parseStream('Addon', {
        'name': 'Addon\n1080p',
        'title': 'Show.S01E02.1080p.WEB.x265\n👤 42 💾 1.5 GB ⚙️ Tracker',
        'infoHash': 'ABCDEF',
        'fileIdx': 3,
        'behaviorHints': {'filename': 'Show.S01E02.mkv'},
      })!;
      expect(torrent.isTorrent, isTrue);
      expect(torrent.infoHash, 'abcdef');
      expect(torrent.seeders, 42);
      expect(torrent.sizeBytes, (1.5 * (1 << 30)).round());
      expect(torrent.quality, StreamQuality.fhd);
      expect(torrent.tags, contains('HEVC'));

      final direct = StremioClient.parseStream('Debrid', {
        'name': '[TB+] 4K',
        'url': 'https://cdn/x.mkv',
        'behaviorHints': {
          'proxyHeaders': {
            'request': {'Referer': 'https://r'},
          },
        },
      })!;
      expect(direct.cached, isTrue);
      expect(direct.headers['Referer'], 'https://r');
      expect(direct.quality, StreamQuality.uhd);

      expect(
        StremioClient.parseStream('x', {'externalUrl': 'https://x'}),
        isNull,
      );
    });

    test('fetches streams from the addon', () async {
      final adapter = FakeAdapter({
        '/stream/series/tt100:1:2.json': {
          'streams': [
            {'url': 'https://a/1.mp4', 'name': '720p'},
          ],
        },
      });
      final c = StremioClient(dio: Dio()..httpClientAdapter = adapter);
      const addon = AddonManifest(
        transportUrl: 'https://addon',
        id: 'a',
        name: 'A',
        version: '1',
      );
      final s = await c.streams(addon, 'series', 'tt100:1:2');
      expect(s.single.url, 'https://a/1.mp4');
    });
  });

  group('TorBox', () {
    final r = const StreamRequest(item: show, season: 1, episode: 2);

    test('search maps torrents with cache state', () async {
      final adapter = FakeAdapter({
        '/torrents/imdb:tt100': {
          'success': true,
          'data': {
            'torrents': [
              {
                'hash': 'AAA',
                'raw_title': 'Show.S01E02.2160p.HDR',
                'size': 4000000000,
                'last_known_seeders': 9,
                'cached': true,
              },
            ],
          },
        },
      });
      final c = TorboxClient('k', dio: Dio()..httpClientAdapter = adapter);
      final res = await c.search(r);
      expect(res.single.infoHash, 'aaa');
      expect(res.single.cached, isTrue);
      expect(res.single.quality, StreamQuality.uhd);
      final q = adapter.requests.single;
      expect(q.queryParameters['season'], 1);
      expect(q.headers['Authorization'], 'Bearer k');
    });

    test('resolve adds, picks the episode file and requests a link', () async {
      final adapter = FakeAdapter({
        '/createtorrent': {
          'success': true,
          'data': {'torrent_id': 77},
        },
        '/mylist': {
          'success': true,
          'data': {
            'download_present': true,
            'files': [
              {'id': 0, 'short_name': 'Show.S01E01.mkv', 'size': 900},
              {'id': 1, 'short_name': 'Show.S01E02.mkv', 'size': 800},
              {'id': 2, 'short_name': 'sample.mkv', 'size': 10},
            ],
          },
        },
        '/requestdl': {'success': true, 'data': 'https://dl.torbox/x'},
      });
      final c = TorboxClient('k', dio: Dio()..httpClientAdapter = adapter);
      final url = await c.resolve(
        StreamSource(provider: 'x', title: 't', infoHash: 'aaa'),
        r,
      );
      expect(url, 'https://dl.torbox/x');
      final dl = adapter.requests.last;
      expect(dl.queryParameters['file_id'], 1);
      expect(dl.queryParameters['torrent_id'], 77);
    });

    test('resolve reports torrents that are still downloading', () async {
      final adapter = FakeAdapter({
        '/createtorrent': {
          'success': true,
          'data': {'torrent_id': 5},
        },
        '/mylist': {
          'success': true,
          'data': {'download_present': false, 'files': []},
        },
      });
      final c = TorboxClient('k', dio: Dio()..httpClientAdapter = adapter);
      expect(
        c.resolve(
          StreamSource(provider: 'x', title: 't', infoHash: 'b'),
          const StreamRequest(item: show),
        ),
        throwsA(isA<TorboxNotReady>()),
      );
    });

    test('pickFile prefers largest video for movies', () {
      final f = TorboxClient.pickFile(
        [
          {'id': 1, 'name': 'a/readme.txt', 'size': 99999},
          {'id': 2, 'name': 'a/movie.mkv', 'size': 500},
          {'id': 3, 'name': 'a/extras.mp4', 'size': 100},
        ],
        StreamSource(provider: 'x', title: 't', infoHash: 'h'),
        const StreamRequest(item: show),
      );
      expect(f['id'], 2);
    });
  });
}
