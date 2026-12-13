import 'package:cinevora/sources/torznab.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses Torznab items with infohash, magnet and size', () {
    const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:torznab="http://torznab.com/schemas/2015/feed">
<channel>
  <item>
    <title>Movie.2024.2160p.WEB-DL</title>
    <size>4000000000</size>
    <jackettindexer>1337x</jackettindexer>
    <torznab:attr name="seeders" value="120"/>
    <torznab:attr name="infohash" value="ABCDEF0123456789ABCDEF0123456789ABCDEF01"/>
  </item>
  <item>
    <title>Movie.2024.1080p</title>
    <link>magnet:?xt=urn:btih:VPG66ASDIVHXE2DNFAZDGNJWG44DSQKC&amp;dn=x</link>
  </item>
  <item><title>No hash</title></item>
</channel></rss>''';
    final r = TorznabClient.parse('Prowlarr', xml);
    expect(r, hasLength(2));
    expect(r[0].infoHash, 'abcdef0123456789abcdef0123456789abcdef01');
    expect(r[0].seeders, 120);
    expect(r[0].sizeBytes, 4000000000);
    expect(r[1].infoHash, hasLength(40));
  });

  test('base32 magnet hashes convert to hex', () {
    expect(
      TorznabClient.hashFromMagnet(
        'magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB',
      ),
      '0000000000000000000000000000000000000001',
    );
  });

  test('indexer errors surface their description', () {
    expect(
      () => TorznabClient.parse(
        'x',
        '<error code="100" description="Invalid API key"/>',
      ),
      throwsA(predicate((e) => '$e'.contains('Invalid API key'))),
    );
  });
}
