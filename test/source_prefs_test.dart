import 'package:cinevora/core/settings.dart';
import 'package:cinevora/sources/models.dart';
import 'package:cinevora/sources/source_prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

StreamSource src(
  String title, {
  int? gb,
  bool cached = true,
  String? description,
}) => StreamSource(
  provider: 'p',
  title: title,
  description: description,
  infoHash: title.hashCode.toString(),
  cached: cached,
  sizeBytes: gb == null ? null : gb << 30,
);

List<String> titles(Iterable<StreamSource> list) => [
  for (final s in list) s.title,
];

void main() {
  group('StreamQuality.parse', () {
    test('cam rips win over their claimed resolution', () {
      expect(StreamQuality.parse('Movie 1080p HDCAM'), StreamQuality.cam);
      expect(StreamQuality.parse('Movie.2024.HDTS.720p'), StreamQuality.cam);
      expect(StreamQuality.parse('Movie CAMRip'), StreamQuality.cam);
    });

    test('a .ts file extension is not a telesync', () {
      expect(StreamQuality.parse('movie.1080p.ts'), StreamQuality.fhd);
    });
  });

  group('rankSources', () {
    test('hides CAM, over-size and excluded words, with reasons', () {
      final r = rankSources([
        src('Movie 1080p'),
        src('Movie HDCAM'),
        src('Movie 2160p Remux', gb: 60),
        src('Movie 1080p HC'),
      ], const SourcePrefs(maxSizeGb: 15, excluded: ['hc']));
      expect(titles(r.visible), ['Movie 1080p']);
      expect(
        {for (final h in r.hidden) h.source.title: h.reason},
        {
          'Movie HDCAM': 'CAM/TS',
          'Movie 2160p Remux': 'Over 15 GB',
          'Movie 1080p HC': 'Contains "hc"',
        },
      );
      expect(describeHidden(r.hidden), contains('1 CAM/TS'));
    });

    test('excluded words match whole words only', () {
      final r = rankSources([
        src('Movie 1080p HCHC'),
      ], const SourcePrefs(excluded: ['hc']));
      expect(r.hidden, isEmpty);
    });

    test('preferred quality ranks closest first, higher before lower', () {
      final r = rankSources([
        src('A 720p'),
        src('B 2160p'),
        src('C 1080p'),
      ], const SourcePrefs(quality: PreferredQuality.fhd));
      expect(titles(r.visible), ['C 1080p', 'B 2160p', 'A 720p']);
    });

    test('best available keeps highest quality first', () {
      final r = rankSources([
        src('A 720p'),
        src('B 2160p'),
      ], const SourcePrefs());
      expect(titles(r.visible), ['B 2160p', 'A 720p']);
    });

    test('preferences never lift an uncached source above instant ones', () {
      final r = rankSources([
        src('A 720p'),
        src('B 1080p HDR', cached: false),
      ], const SourcePrefs(quality: PreferredQuality.fhd, preferHdr: true));
      expect(titles(r.visible).first, 'A 720p');
    });

    test('audio language prefers matches and multi, demotes other dubs', () {
      final r = rankSources([
        src('A 1080p', description: '🇮🇹 ITA'),
        src('B 1080p'),
        src('C 1080p MULTI'),
        src('D 1080p FRENCH'),
      ], const SourcePrefs(audioLanguage: 'French'));
      expect(titles(r.visible), [
        'D 1080p FRENCH',
        'C 1080p MULTI',
        'B 1080p',
        'A 1080p',
      ]);
    });

    test('HDR preference lifts HDR within the same quality', () {
      final r = rankSources([
        src('A 2160p'),
        src('B 2160p DV'),
      ], const SourcePrefs(preferHdr: true));
      expect(titles(r.visible).first, 'B 2160p DV');
    });
  });

  group('SourcePrefsNotifier', () {
    test('persists rules and counts active ones', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      final n = c.read(sourcePrefsProvider.notifier);
      expect(c.read(sourcePrefsProvider).hideCam, isTrue);
      n.setQuality(PreferredQuality.fhd);
      expect(n.addExcluded(' Dubbed '), isTrue);
      expect(n.addExcluded('dubbed'), isFalse);
      n.setMaxSizeGb(8);

      final again = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(again.dispose);
      final p = again.read(sourcePrefsProvider);
      expect(p.quality, PreferredQuality.fhd);
      expect(p.excluded, ['dubbed']);
      expect(p.maxSizeGb, 8);
      expect(p.activeRules, 4); // quality, size, hide CAM, excluded
    });
  });
}
