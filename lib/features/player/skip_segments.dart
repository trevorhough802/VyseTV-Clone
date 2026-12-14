import 'package:dio/dio.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/diagnostics.dart';
import '../../metadata/models.dart';
import '../../metadata/tmdb_client.dart';
import '../../sources/models.dart';
import 'player_prefs.dart';

/// A chapter of the playing file.
class Chapter {
  const Chapter(this.start, this.title);
  final Duration start;
  final String title;

  @override
  String toString() => 'Chapter($start, $title)';
}

/// Reads the file's chapters from mpv.
Future<List<Chapter>> readChapters(Player player) async {
  final p = player.platform;
  if (p is! NativePlayer) return const [];
  try {
    final n = int.tryParse(await p.getProperty('chapter-list/count')) ?? 0;
    final out = <Chapter>[];
    for (var i = 0; i < n; i++) {
      final t = double.tryParse(await p.getProperty('chapter-list/$i/time'));
      if (t == null) continue;
      final title = (await p.getProperty('chapter-list/$i/title')).trim();
      out.add(
        Chapter(
          Duration(milliseconds: (t * 1000).round()),
          title.isEmpty ? 'Chapter ${i + 1}' : title,
        ),
      );
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  } catch (e) {
    diag.warn('Player', 'Chapters: $e');
    return const [];
  }
}

/// Index of the chapter playing at [pos], or -1.
int chapterIndexAt(List<Chapter> chapters, Duration pos) {
  var idx = -1;
  for (var i = 0; i < chapters.length; i++) {
    if (chapters[i].start <= pos + const Duration(milliseconds: 250)) {
      idx = i;
    } else {
      break;
    }
  }
  return idx;
}

enum SegmentKind { intro, recap, credits, preview, postCredits }

/// A stretch of the video that can be skipped (or must not be).
class SkipSegment {
  const SkipSegment(this.kind, this.start, this.end, this.source);
  final SegmentKind kind;
  final Duration start;

  /// Null means it runs to the end of the video.
  final Duration? end;

  /// Where the times came from ("chapters", "TheIntroDB", "IntroDB").
  final String source;

  Duration endOr(Duration duration) => end ?? duration;

  String get id => '${kind.name}@${start.inSeconds}';

  @override
  String toString() => 'SkipSegment($kind, $start-$end, $source)';
}

final _postCreditsName = RegExp(
  r'post[\s._-]?credit|after[\s._-]?credit|mid[\s._-]?credit|stinger|'
  r'bonus scene|end tag',
  caseSensitive: false,
);
final _creditsName = RegExp(
  r'credits|^ending|ending theme|^ed\b|^ed\d|closing|outro|end title',
  caseSensitive: false,
);
final _introName = RegExp(
  r'^(intro|opening|op\b|op\d|title sequence|main title|theme song)|'
  r'opening (credits|theme|song)|\bintro\b',
  caseSensitive: false,
);
final _recapName = RegExp(r'recap|previously', caseSensitive: false);
final _previewName = RegExp(
  r'preview|next episode|next time|coming up',
  caseSensitive: false,
);

SegmentKind? kindOfChapter(String title) {
  if (_postCreditsName.hasMatch(title)) return SegmentKind.postCredits;
  if (_recapName.hasMatch(title)) return SegmentKind.recap;
  if (_previewName.hasMatch(title)) return SegmentKind.preview;
  if (_creditsName.hasMatch(title)) return SegmentKind.credits;
  if (_introName.hasMatch(title)) return SegmentKind.intro;
  return null;
}

/// Segments named by the file's own chapter markers. These match the exact
/// cut being played, so they win over online times.
List<SkipSegment> segmentsFromChapters(List<Chapter> chapters) {
  final out = <SkipSegment>[];
  for (var i = 0; i < chapters.length; i++) {
    final kind = kindOfChapter(chapters[i].title);
    if (kind == null) continue;
    final end = i + 1 < chapters.length ? chapters[i + 1].start : null;
    // Merge with a directly preceding chapter of the same kind
    // ("Credits 1", "Credits 2").
    if (out.isNotEmpty &&
        out.last.kind == kind &&
        out.last.end == chapters[i].start) {
      out[out.length - 1] = SkipSegment(kind, out.last.start, end, 'chapters');
    } else {
      out.add(SkipSegment(kind, chapters[i].start, end, 'chapters'));
    }
  }
  return out;
}

/// Combines sources: chapters first, then TheIntroDB, then IntroDB, one
/// source per kind so overlapping guesses never stack.
List<SkipSegment> mergeSegments(List<List<SkipSegment>> bySource) {
  final out = <SkipSegment>[];
  final taken = <SegmentKind>{};
  for (final list in bySource) {
    final kinds = list.map((s) => s.kind).toSet();
    for (final s in list) {
      if (!taken.contains(s.kind)) out.add(s);
    }
    taken.addAll(kinds);
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

/// What the Skip button offers right now.
class SkipAction {
  const SkipAction({
    required this.segment,
    required this.label,
    this.seekTo,
    this.next = false,
    this.finish = false,
    this.hint,
    this.auto = false,
  });

  final SkipSegment segment;
  final String label;
  final Duration? seekTo;

  /// Go to the next episode.
  final bool next;

  /// Jump to the end (nothing worth watching after).
  final bool finish;

  /// A warning instead of an action ("Scene after the credits").
  final String? hint;

  /// The user asked for this kind to be skipped automatically.
  final bool auto;

  bool get actionable => seekTo != null || next || finish;
}

/// Whether TMDB says a movie has a scene during or after the credits.
class Stingers {
  const Stingers({this.during = false, this.after = false});
  final bool during;
  final bool after;
  bool get any => during || after;
}

/// Decides what to offer at [pos]. Pure, so it is unit tested.
SkipAction? skipActionAt({
  required List<SkipSegment> segments,
  required Duration pos,
  required Duration duration,
  required PlayerPrefs prefs,
  required bool hasNext,
  Stingers stingers = const Stingers(),
}) {
  if (duration <= Duration.zero) return null;
  for (final s in segments) {
    var end = s.endOr(duration);
    if (s.kind == SegmentKind.credits) {
      // Credits stop where a known post-credits scene starts.
      for (final o in segments) {
        if (o.kind == SegmentKind.postCredits &&
            o.start > s.start &&
            o.start < end) {
          end = o.start;
        }
      }
    }
    if (pos < s.start || pos >= end - const Duration(milliseconds: 800)) {
      continue;
    }
    switch (s.kind) {
      case SegmentKind.intro || SegmentKind.recap:
        final mode = s.kind == SegmentKind.intro
            ? prefs.skipIntro
            : prefs.skipRecap;
        if (mode == SkipMode.off) continue;
        return SkipAction(
          segment: s,
          label: s.kind == SegmentKind.intro ? 'Skip intro' : 'Skip recap',
          seekTo: end,
          auto: mode == SkipMode.auto,
        );
      case SegmentKind.postCredits:
        continue; // never skipped
      case SegmentKind.preview:
        if (prefs.skipCredits == SkipMode.off) continue;
        if (_runsToEnd(end, duration)) {
          if (hasNext) {
            return SkipAction(
              segment: s,
              label: 'Next episode',
              next: true,
              auto: prefs.autoNext,
            );
          }
          continue;
        }
        return SkipAction(
          segment: s,
          label: 'Skip preview',
          seekTo: end,
          auto: prefs.skipCredits == SkipMode.auto,
        );
      case SegmentKind.credits:
        if (prefs.skipCredits == SkipMode.off) continue;
        final auto = prefs.skipCredits == SkipMode.auto;
        // A known scene after these credits: jump straight to it.
        final scene = segments
            .where(
              (o) =>
                  o.kind == SegmentKind.postCredits &&
                  o.start >= s.start &&
                  o.start <= end + const Duration(seconds: 5),
            )
            .firstOrNull;
        if (scene != null) {
          return SkipAction(
            segment: s,
            label: 'Skip to post-credits scene',
            seekTo: scene.start,
            auto: auto,
          );
        }
        // Something other than a "next time" preview follows the credits:
        // treat it as a scene and land on it, never past it.
        final previewAfter = segments.any(
          (o) =>
              o.kind == SegmentKind.preview &&
              (o.start - end).abs() <= const Duration(seconds: 5),
        );
        if (!_runsToEnd(end, duration) && !previewAfter) {
          return SkipAction(
            segment: s,
            label: prefs.protectPostCredits
                ? 'Skip to scene after credits'
                : 'Skip credits',
            seekTo: end,
            auto: auto,
          );
        }
        // Credits run to the end (or into a preview).
        if (prefs.protectPostCredits && stingers.any) {
          return SkipAction(
            segment: s,
            label: 'Keep watching',
            hint: stingers.during
                ? 'There\'s a scene during the credits'
                : 'There\'s a scene after the credits',
          );
        }
        if (hasNext) {
          return SkipAction(
            segment: s,
            label: 'Next episode',
            next: true,
            auto: prefs.autoNext,
          );
        }
        return SkipAction(segment: s, label: 'Skip credits', finish: true);
    }
  }
  return null;
}

bool _runsToEnd(Duration end, Duration duration) =>
    duration - end <= const Duration(seconds: 20);

/// Online intro/credits databases and TMDB's credits-scene keywords.
class SegmentLookup {
  SegmentLookup({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: {'Accept': 'application/json'},
            ),
          );
  final Dio _dio;

  static Duration? _ms(Object? v) =>
      v is num ? Duration(milliseconds: v.round()) : null;

  static final _theIntroDbKinds = {
    'intro': SegmentKind.intro,
    'recap': SegmentKind.recap,
    'credits': SegmentKind.credits,
    'preview': SegmentKind.preview,
  };

  /// Parses TheIntroDB `GET /v4/media`. Times are milliseconds; a null
  /// start means the very beginning, a null end means the end of the video.
  static List<SkipSegment> parseTheIntroDb(Map<String, dynamic> j) {
    final out = <SkipSegment>[];
    for (final e in _theIntroDbKinds.entries) {
      final list = j[e.key];
      if (list is! List) continue;
      for (final t in list.whereType<Map>()) {
        final start = _ms(t['start_ms'] ?? t['startMs']) ?? Duration.zero;
        final end = _ms(t['end_ms'] ?? t['endMs']);
        if (end != null && end <= start) continue;
        out.add(SkipSegment(e.value, start, end, 'TheIntroDB'));
      }
    }
    return out;
  }

  static final _introDbKinds = {
    'intro': SegmentKind.intro,
    'recap': SegmentKind.recap,
    'outro': SegmentKind.credits,
    'post_credits': SegmentKind.postCredits,
  };

  /// Parses IntroDB `GET /segments`: one object (or null) per kind.
  static List<SkipSegment> parseIntroDb(Map<String, dynamic> j) {
    final out = <SkipSegment>[];
    for (final e in _introDbKinds.entries) {
      final t = j[e.key];
      if (t is! Map) continue;
      var start = _ms(t['start_ms']);
      var end = _ms(t['end_ms']);
      start ??= (t['start_sec'] as num?)?.let(
        (s) => Duration(milliseconds: (s * 1000).round()),
      );
      end ??= (t['end_sec'] as num?)?.let(
        (s) => Duration(milliseconds: (s * 1000).round()),
      );
      if (start == null) continue;
      if (end != null && end <= start) continue;
      out.add(SkipSegment(e.value, start, end, 'IntroDB'));
    }
    return out;
  }

  Future<List<SkipSegment>> theIntroDb(
    StreamRequest r,
    Duration duration,
  ) async {
    final imdb = r.item.imdbId;
    final tmdb = tmdbIdOf(r.item);
    if (imdb == null && tmdb == null) return const [];
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://api.theintrodb.org/v4/media',
        queryParameters: {
          if (tmdb != null) 'tmdb_id': tmdb else 'imdb_id': imdb,
          if (r.isEpisode) 'season': r.season,
          if (r.isEpisode) 'episode': r.episode,
          if (duration > Duration.zero) 'duration_ms': duration.inMilliseconds,
        },
      );
      return parseTheIntroDb(res.data ?? const {});
    } catch (e) {
      _quiet('TheIntroDB', e);
      return const [];
    }
  }

  Future<List<SkipSegment>> introDb(StreamRequest r) async {
    final imdb = r.item.imdbId;
    if (imdb == null) return const [];
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://api.introdb.app/segments',
        queryParameters: {
          'imdb_id': imdb,
          if (r.isEpisode) ...{
            'season': r.season,
            'episode': r.episode,
          } else
            'is_movie': true,
        },
      );
      return parseIntroDb(res.data ?? const {});
    } catch (e) {
      _quiet('IntroDB', e);
      return const [];
    }
  }

  /// TMDB tags movies with "duringcreditsstinger" / "aftercreditsstinger".
  Future<Stingers> stingers(StreamRequest r, String tmdbKey) async {
    if (r.isEpisode || r.item.type != MediaType.movie) return const Stingers();
    if (tmdbKey.trim().isEmpty) return const Stingers();
    final dio = Dio();
    // TmdbClient sets base URL and credentials on the Dio it is given.
    TmdbClient(tmdbKey.trim(), dio: dio);
    try {
      var id = tmdbIdOf(r.item);
      if (id == null && r.item.imdbId != null) {
        final f = await dio.get<Map<String, dynamic>>(
          '/find/${r.item.imdbId}',
          queryParameters: {'external_source': 'imdb_id'},
        );
        id =
            ((f.data?['movie_results'] as List?)?.firstOrNull as Map?)?['id']
                as int?;
      }
      if (id == null) return const Stingers();
      final res = await dio.get<Map<String, dynamic>>('/movie/$id/keywords');
      final names = ((res.data?['keywords'] as List?) ?? const [])
          .whereType<Map>()
          .map((k) => '${k['name']}'.toLowerCase().replaceAll(' ', ''))
          .toSet();
      return Stingers(
        during: names.contains('duringcreditsstinger'),
        after: names.contains('aftercreditsstinger'),
      );
    } catch (e) {
      _quiet('TMDB keywords', e);
      return const Stingers();
    } finally {
      dio.close();
    }
  }

  static void _quiet(String what, Object e) {
    // 404 just means nobody has timed this title yet.
    if (e is DioException && e.response?.statusCode == 404) return;
    diag.warn('Skip', '$what: ${e is DioException ? e.message : e}');
  }
}

int? tmdbIdOf(MediaItem item) =>
    item.id.startsWith('tmdb:') ? int.tryParse(item.id.substring(5)) : null;

extension<T extends Object> on T {
  R let<R>(R Function(T) f) => f(this);
}
