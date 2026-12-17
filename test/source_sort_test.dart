import 'package:cinevora/features/sources/source_picker.dart';
import 'package:cinevora/sources/models.dart';
import 'package:flutter_test/flutter_test.dart';

StreamSource _s(String provider, String title, {int? size, int? seeders}) =>
    StreamSource(
      provider: provider,
      title: title,
      sizeBytes: size,
      seeders: seeders,
    );

void main() {
  test('provider sort ignores case and puts each provider\'s best first', () {
    final list = [
      _s('torrentio', 'Movie 720p', size: 1),
      _s('Comet', 'Movie 1080p', size: 2),
      _s('torrentio', 'Movie 2160p', size: 3),
      _s('comet', 'Movie 2160p', size: 4),
    ];
    final out = SourceSort.provider.apply(list);
    expect(out.map((s) => '${s.provider} ${s.title}'), [
      'comet Movie 2160p',
      'Comet Movie 1080p',
      'torrentio Movie 2160p',
      'torrentio Movie 720p',
    ]);
  });

  test('seeder ties fall back to quality', () {
    final out = SourceSort.seeders.apply([
      _s('a', 'Movie 720p', seeders: 50),
      _s('a', 'Movie 1080p', seeders: 50),
      _s('a', 'Movie 480p', seeders: 90),
    ]);
    expect(out.map((s) => s.title), [
      'Movie 480p',
      'Movie 1080p',
      'Movie 720p',
    ]);
  });
}
