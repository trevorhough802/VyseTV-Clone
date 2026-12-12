import 'package:cinevora/sources/plugins/plugin_repos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes repository URLs', () {
    expect(
      normalizeRepoUrl('https://github.com/someone/my-providers'),
      'https://raw.githubusercontent.com/someone/my-providers/main/manifest.json',
    );
    expect(
      normalizeRepoUrl('github.com/a/b/tree/dev/sub'),
      'https://raw.githubusercontent.com/a/b/dev/sub/manifest.json',
    );
    expect(
      normalizeRepoUrl('https://x.dev/repo/'),
      'https://x.dev/repo/manifest.json',
    );
    expect(normalizeRepoUrl('https://x.dev/m.json'), 'https://x.dev/m.json');
  });

  test('parses a manifest and resolves script URLs', () {
    final repo = PluginRepo.fromManifest(
      'https://raw.example.com/u/r/main/manifest.json',
      {
        'name': 'Test repo',
        'version': '1.0.0',
        'scrapers': [
          {
            'id': 'a',
            'name': 'Alpha',
            'filename': 'providers/a.js',
            'supportedTypes': ['movie'],
            'enabled': true,
          },
          {'id': 'b', 'name': 'Beta', 'filename': 'b.js', 'enabled': false},
          {'id': 'broken'},
        ],
      },
    );
    expect(repo.scrapers.map((s) => s.id), ['a', 'b']);
    expect(
      repo.scriptUrl(repo.scrapers.first).toString(),
      'https://raw.example.com/u/r/main/providers/a.js',
    );
    expect(repo.isEnabled(repo.scrapers[0]), isTrue);
    expect(repo.isEnabled(repo.scrapers[1]), isFalse);
    final off = repo.copyWith(disabled: {'a'});
    expect(off.isEnabled(off.scrapers[0]), isFalse);
    final round = PluginRepo.fromJson(off.toJson());
    expect(round.disabled, {'a'});
    expect(round.scrapers.first.supportedTypes, ['movie']);
  });

  test('converts plugin streams to sources', () {
    expect(parseSize('1.5 GB'), (1.5 * (1 << 30)).round());
    expect(parseSize('700 MB'), 700 * (1 << 20));
    expect(parseSize(1234), 1234);
    expect(parseSize('unknown'), isNull);

    final out = pluginStreamsToSources('Alpha', [
      {
        'name': 'Alpha',
        'title': 'Movie 2160p HDR',
        'url': 'https://cdn.example/v.m3u8',
        'quality': '4K',
        'size': '12 GB',
        'headers': {'Referer': 'https://example/'},
      },
      {'name': 'Alpha', 'title': 'no url'},
      {'url': 'magnet:?xt=urn:btih:abc'},
    ]);
    expect(out, hasLength(1));
    expect(out.first.url, 'https://cdn.example/v.m3u8');
    expect(out.first.headers['Referer'], 'https://example/');
    expect(out.first.sizeBytes, 12 * (1 << 30));
    expect(out.first.quality.label, '4K');
  });
}
