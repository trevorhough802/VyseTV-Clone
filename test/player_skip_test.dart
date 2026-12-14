import 'package:cinevora/features/player/player_engine.dart';
import 'package:cinevora/features/player/player_prefs.dart';
import 'package:cinevora/features/player/skip_segments.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(int seconds) => Duration(seconds: seconds);

void main() {
  const prefs = PlayerPrefs();
  final dur = s(3000);

  group('chapter names', () {
    test('recognises common chapter titles', () {
      expect(kindOfChapter('Intro'), SegmentKind.intro);
      expect(kindOfChapter('Opening'), SegmentKind.intro);
      expect(kindOfChapter('OP'), SegmentKind.intro);
      expect(kindOfChapter('Previously On'), SegmentKind.recap);
      expect(kindOfChapter('End Credits'), SegmentKind.credits);
      expect(kindOfChapter('ED'), SegmentKind.credits);
      expect(kindOfChapter('Post-Credits Scene'), SegmentKind.postCredits);
      expect(kindOfChapter('Mid-credits'), SegmentKind.postCredits);
      expect(kindOfChapter('Preview'), SegmentKind.preview);
      expect(kindOfChapter('Chapter 3'), isNull);
      expect(kindOfChapter('The Opening Night Gala'), isNull);
    });

    test('chapters become segments ending at the next chapter', () {
      final segs = segmentsFromChapters([
        Chapter(s(0), 'Prologue'),
        Chapter(s(60), 'Opening'),
        Chapter(s(150), 'Part A'),
        Chapter(s(2800), 'Credits'),
        Chapter(s(2950), 'Post-credits'),
      ]);
      expect(segs.map((e) => e.kind), [
        SegmentKind.intro,
        SegmentKind.credits,
        SegmentKind.postCredits,
      ]);
      expect(segs.first.start, s(60));
      expect(segs.first.end, s(150));
      expect(segs[1].end, s(2950));
      expect(segs.last.end, isNull);
    });

    test('chapter index follows the playhead', () {
      final c = [Chapter(s(0), 'A'), Chapter(s(100), 'B')];
      expect(chapterIndexAt(c, s(50)), 0);
      expect(chapterIndexAt(c, s(100)), 1);
      expect(chapterIndexAt(const [], s(5)), -1);
    });
  });

  group('online parsers', () {
    test('TheIntroDB arrays, null start/end', () {
      final segs = SegmentLookup.parseTheIntroDb({
        'intro': [
          {'start_ms': null, 'end_ms': 45000},
        ],
        'credits': [
          {'start_ms': 2700000, 'end_ms': null},
        ],
        'recap': <Object>[],
      });
      expect(segs.length, 2);
      expect(segs[0].kind, SegmentKind.intro);
      expect(segs[0].start, Duration.zero);
      expect(segs[0].end, s(45));
      expect(segs[1].end, isNull);
    });

    test('IntroDB objects incl. post credits', () {
      final segs = SegmentLookup.parseIntroDb({
        'intro': {'start_ms': 10000, 'end_ms': 70000},
        'outro': {'start_sec': 2800.0, 'end_sec': 2900.0},
        'post_credits': {'start_ms': 2900000, 'end_ms': 2990000},
        'recap': null,
      });
      expect(segs.map((e) => e.kind), [
        SegmentKind.intro,
        SegmentKind.credits,
        SegmentKind.postCredits,
      ]);
      expect(segs[1].start, s(2800));
    });

    test('chapters win over online times for the same kind', () {
      final merged = mergeSegments([
        [SkipSegment(SegmentKind.intro, s(60), s(150), 'chapters')],
        [
          SkipSegment(SegmentKind.intro, s(0), s(40), 'TheIntroDB'),
          SkipSegment(SegmentKind.credits, s(2800), null, 'TheIntroDB'),
        ],
        [SkipSegment(SegmentKind.credits, s(2700), null, 'IntroDB')],
      ]);
      expect(merged.length, 2);
      expect(merged[0].source, 'chapters');
      expect(merged[1].source, 'TheIntroDB');
    });
  });

  group('skip decisions', () {
    SkipAction? at(
      int pos,
      List<SkipSegment> segs, {
      PlayerPrefs p = prefs,
      bool hasNext = false,
      Stingers st = const Stingers(),
    }) => skipActionAt(
      segments: segs,
      pos: s(pos),
      duration: dur,
      prefs: p,
      hasNext: hasNext,
      stingers: st,
    );

    final intro = SkipSegment(SegmentKind.intro, s(60), s(150), 'x');

    test('intro offers a skip to its end', () {
      final a = at(70, [intro])!;
      expect(a.label, 'Skip intro');
      expect(a.seekTo, s(150));
      expect(a.auto, isFalse);
      expect(at(40, [intro]), isNull);
      expect(at(150, [intro]), isNull);
    });

    test('auto mode and off mode', () {
      expect(
        at(70, [intro], p: const PlayerPrefs(skipIntro: SkipMode.auto))!.auto,
        isTrue,
      );
      expect(
        at(70, [intro], p: const PlayerPrefs(skipIntro: SkipMode.off)),
        isNull,
      );
    });

    test('credits to the end go to the next episode', () {
      final credits = SkipSegment(SegmentKind.credits, s(2900), null, 'x');
      final a = at(2910, [credits], hasNext: true)!;
      expect(a.next, isTrue);
      expect(a.auto, isTrue); // autoNext defaults on
      final movie = at(2910, [credits])!;
      expect(movie.finish, isTrue);
    });

    test('a scene after the credits is never skipped past', () {
      final credits = SkipSegment(SegmentKind.credits, s(2700), s(2900), 'x');
      final a = at(2750, [credits], hasNext: true)!;
      expect(a.next, isFalse);
      expect(a.seekTo, s(2900));
      expect(a.label, 'Skip to scene after credits');
    });

    test('known post-credits segment is the target', () {
      final segs = [
        SkipSegment(SegmentKind.credits, s(2700), null, 'x'),
        SkipSegment(SegmentKind.postCredits, s(2880), s(2990), 'x'),
      ];
      final a = at(2750, segs, hasNext: true)!;
      expect(a.seekTo, s(2880));
      expect(a.label, 'Skip to post-credits scene');
      // Inside the scene itself nothing is offered.
      expect(at(2900, segs), isNull);
    });

    test('TMDB stinger blocks skipping to the end', () {
      final credits = SkipSegment(SegmentKind.credits, s(2800), null, 'x');
      final a = at(2850, [credits], st: const Stingers(after: true))!;
      expect(a.actionable, isFalse);
      expect(a.hint, contains('after the credits'));
      final off = at(
        2850,
        [credits],
        st: const Stingers(after: true),
        p: const PlayerPrefs(protectPostCredits: false),
      )!;
      expect(off.finish, isTrue);
    });

    test('credits followed by a preview go to the next episode', () {
      final segs = [
        SkipSegment(SegmentKind.credits, s(2800), s(2940), 'x'),
        SkipSegment(SegmentKind.preview, s(2940), null, 'x'),
      ];
      expect(at(2850, segs, hasNext: true)!.next, isTrue);
    });
  });

  group('mpv tuning', () {
    test('languages map to mpv options', () {
      final t = tuningFor(
        const PlayerPrefs(
          audioLanguage: 'Japanese',
          subtitleLanguage: 'English',
        ),
      );
      expect(t['alang'], 'ja,jpn');
      expect(t['slang'], 'en,eng');
      expect(
        tuningFor(const PlayerPrefs(subtitleLanguage: subsOff))['sid'],
        'no',
      );
      expect(tuningFor(const PlayerPrefs())['subs-fallback-forced'], 'always');
    });

    test('instant mode starts without waiting on the cache', () {
      final t = tuningFor(const PlayerPrefs());
      expect(t['cache-pause-initial'], 'no');
      expect(t['demuxer-seekable-cache'], 'yes');
      expect(t['user-agent'], isNotNull);
      expect(
        tuningFor(const PlayerPrefs(), hasUserAgent: true)['user-agent'],
        isNull,
      );
    });

    test('language matching', () {
      final en = languageByName('English')!;
      expect(en.matches('eng'), isTrue);
      expect(en.matches('en-US'), isTrue);
      expect(en.matches('ger'), isFalse);
      expect(en.matches(null), isFalse);
    });
  });
}
