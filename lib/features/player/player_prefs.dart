import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';

/// How much the player buffers before and during playback.
enum StartupMode {
  instant(
    'Instant',
    'Starts as soon as the first frames arrive. Best on fast connections.',
  ),
  balanced('Balanced', 'Starts quickly and keeps about a minute buffered.'),
  smooth(
    'Smooth',
    'Buffers more before resuming after a stall. Best on slow or shaky Wi-Fi.',
  );

  const StartupMode(this.label, this.blurb);
  final String label;
  final String blurb;
}

/// What happens when an intro, recap or credits segment starts.
enum SkipMode {
  off('Off'),
  button('Show a Skip button'),
  auto('Skip automatically');

  const SkipMode(this.label);
  final String label;
}

/// A language the user can pick as a default track.
class TrackLanguage {
  const TrackLanguage(this.name, this.codes);
  final String name;

  /// ISO 639-1 and 639-2 codes, as mpv's `alang`/`slang` lists expect.
  final List<String> codes;

  String get mpv => codes.join(',');

  bool matches(String? lang) {
    if (lang == null || lang.isEmpty) return false;
    final l = lang.toLowerCase();
    return codes.any(
      (c) => l == c || l.startsWith('$c-') || l.startsWith('${c}_'),
    );
  }
}

const trackLanguages = <TrackLanguage>[
  TrackLanguage('English', ['en', 'eng']),
  TrackLanguage('Spanish', ['es', 'spa']),
  TrackLanguage('French', ['fr', 'fre', 'fra']),
  TrackLanguage('German', ['de', 'ger', 'deu']),
  TrackLanguage('Italian', ['it', 'ita']),
  TrackLanguage('Portuguese', ['pt', 'por']),
  TrackLanguage('Japanese', ['ja', 'jpn']),
  TrackLanguage('Korean', ['ko', 'kor']),
  TrackLanguage('Chinese', ['zh', 'chi', 'zho']),
  TrackLanguage('Hindi', ['hi', 'hin']),
  TrackLanguage('Arabic', ['ar', 'ara']),
  TrackLanguage('Russian', ['ru', 'rus']),
  TrackLanguage('Turkish', ['tr', 'tur']),
  TrackLanguage('Polish', ['pl', 'pol']),
  TrackLanguage('Dutch', ['nl', 'dut', 'nld']),
  TrackLanguage('Swedish', ['sv', 'swe']),
  TrackLanguage('Norwegian', ['no', 'nor', 'nob']),
  TrackLanguage('Danish', ['da', 'dan']),
  TrackLanguage('Finnish', ['fi', 'fin']),
  TrackLanguage('Greek', ['el', 'gre', 'ell']),
  TrackLanguage('Hebrew', ['he', 'heb']),
  TrackLanguage('Thai', ['th', 'tha']),
  TrackLanguage('Vietnamese', ['vi', 'vie']),
  TrackLanguage('Indonesian', ['id', 'ind']),
  TrackLanguage('Ukrainian', ['uk', 'ukr']),
  TrackLanguage('Czech', ['cs', 'cze', 'ces']),
  TrackLanguage('Hungarian', ['hu', 'hun']),
  TrackLanguage('Romanian', ['ro', 'rum', 'ron']),
];

TrackLanguage? languageByName(String name) =>
    trackLanguages.where((l) => l.name == name).firstOrNull;

/// Subtitle default: a language name, or one of these.
const subsOff = 'off';
const subsForcedOnly = 'forced';

/// Everything the player reads from Settings.
class PlayerPrefs {
  const PlayerPrefs({
    this.startup = StartupMode.instant,
    this.hardwareDecoding = true,
    this.fastSeek = true,
    this.preload = true,
    this.thumbnails = true,
    this.chapterMarks = true,
    this.audioLanguage = '',
    this.subtitleLanguage = subsForcedOnly,
    this.skipIntro = SkipMode.button,
    this.skipRecap = SkipMode.button,
    this.skipCredits = SkipMode.button,
    this.protectPostCredits = true,
    this.autoNext = true,
    this.onlineTimestamps = true,
  });

  final StartupMode startup;
  final bool hardwareDecoding;

  /// Seek-bar jumps land on the nearest keyframe (much faster over the
  /// network) instead of decoding up to the exact frame.
  final bool fastSeek;

  /// Opens the best instant source in the background while the Sources
  /// panel is showing, so pressing Play starts at once.
  final bool preload;
  final bool thumbnails;
  final bool chapterMarks;

  /// Empty means the file's default audio track.
  final String audioLanguage;

  /// A language name, [subsOff] or [subsForcedOnly].
  final String subtitleLanguage;
  final SkipMode skipIntro;
  final SkipMode skipRecap;
  final SkipMode skipCredits;

  /// Never skip past a scene during or after the credits.
  final bool protectPostCredits;

  /// Count down to the next episode when the credits start.
  final bool autoNext;

  /// Look up intro and credits times on IntroDB and TheIntroDB when the
  /// file has no chapter markers for them.
  final bool onlineTimestamps;

  TrackLanguage? get audio => languageByName(audioLanguage);
  TrackLanguage? get subtitles => languageByName(subtitleLanguage);
}

class PlayerPrefsNotifier extends Notifier<PlayerPrefs> {
  SharedPreferences get _p => ref.read(sharedPrefsProvider);
  String _profile = Profile.defaultId;

  static T _enum<T extends Enum>(List<T> values, String? name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  @override
  PlayerPrefs build() {
    final p = ref.watch(sharedPrefsProvider);
    _profile = ref.watch(currentProfileIdProvider);
    const d = PlayerPrefs();
    return PlayerPrefs(
      startup: _enum(
        StartupMode.values,
        p.getString('player.startup'),
        d.startup,
      ),
      hardwareDecoding: p.getBool('player.hwdec') ?? d.hardwareDecoding,
      fastSeek: p.getBool('player.fastSeek') ?? d.fastSeek,
      preload: p.getBool('player.preload') ?? d.preload,
      thumbnails: p.getBool('player.thumbnails') ?? d.thumbnails,
      chapterMarks: p.getBool('player.chapterMarks') ?? d.chapterMarks,
      audioLanguage:
          p.getString(profileScoped('player.audioLang', _profile)) ??
          d.audioLanguage,
      subtitleLanguage:
          p.getString(profileScoped('player.subLang', _profile)) ??
          d.subtitleLanguage,
      skipIntro: _enum(
        SkipMode.values,
        p.getString('player.skipIntro'),
        d.skipIntro,
      ),
      skipRecap: _enum(
        SkipMode.values,
        p.getString('player.skipRecap'),
        d.skipRecap,
      ),
      skipCredits: _enum(
        SkipMode.values,
        p.getString('player.skipCredits'),
        d.skipCredits,
      ),
      protectPostCredits:
          p.getBool('player.protectPostCredits') ?? d.protectPostCredits,
      autoNext: p.getBool('player.autoNext') ?? d.autoNext,
      onlineTimestamps:
          p.getBool('player.onlineTimestamps') ?? d.onlineTimestamps,
    );
  }

  void _bool(String key, bool v) {
    _p.setBool(key, v);
    ref.invalidateSelf();
  }

  void _str(String key, String v) {
    _p.setString(key, v);
    ref.invalidateSelf();
  }

  void setStartup(StartupMode v) => _str('player.startup', v.name);
  void setHardwareDecoding(bool v) => _bool('player.hwdec', v);
  void setFastSeek(bool v) => _bool('player.fastSeek', v);
  void setPreload(bool v) => _bool('player.preload', v);
  void setThumbnails(bool v) => _bool('player.thumbnails', v);
  void setChapterMarks(bool v) => _bool('player.chapterMarks', v);
  // Track languages are per profile; the rest of the player is per device.
  void setAudioLanguage(String v) =>
      _str(profileScoped('player.audioLang', _profile), v);
  void setSubtitleLanguage(String v) =>
      _str(profileScoped('player.subLang', _profile), v);
  void setSkipIntro(SkipMode v) => _str('player.skipIntro', v.name);
  void setSkipRecap(SkipMode v) => _str('player.skipRecap', v.name);
  void setSkipCredits(SkipMode v) => _str('player.skipCredits', v.name);
  void setProtectPostCredits(bool v) => _bool('player.protectPostCredits', v);
  void setAutoNext(bool v) => _bool('player.autoNext', v);
  void setOnlineTimestamps(bool v) => _bool('player.onlineTimestamps', v);
}

final playerPrefsProvider = NotifierProvider<PlayerPrefsNotifier, PlayerPrefs>(
  PlayerPrefsNotifier.new,
);
