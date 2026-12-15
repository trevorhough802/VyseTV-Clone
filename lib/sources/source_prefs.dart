/// The user's source preferences: which streams to hide and which to rank
/// first. Applied to every source list, so the picker, "Preload the best
/// source" and Up next autoplay all pick the same stream.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings.dart';
import 'models.dart';

/// The quality the user would rather watch. [best] keeps the old
/// behaviour: the highest quality wins.
enum PreferredQuality {
  best('Best available', null),
  uhd('4K', StreamQuality.uhd),
  fhd('1080p', StreamQuality.fhd),
  hd('720p', StreamQuality.hd);

  const PreferredQuality(this.label, this.quality);
  final String label;
  final StreamQuality? quality;
}

/// Size caps offered in Settings, in GB. 0 means no limit.
const sourceSizeCaps = <int>[0, 2, 4, 8, 15, 25, 40, 60];

/// True on phones and tablets, which get a lower default size cap.
bool get isHandheld =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class SourcePrefs {
  const SourcePrefs({
    this.quality = PreferredQuality.best,
    this.maxSizeGb = 0,
    this.hideCam = true,
    this.hideUnknown = false,
    this.audioLanguage = '',
    this.preferHdr = false,
    this.excluded = const [],
  });

  final PreferredQuality quality;

  /// Largest file to show, in GB (this device's value). 0 = no limit.
  final int maxSizeGb;
  final bool hideCam;
  final bool hideUnknown;

  /// Language name from [sourceLanguages], or empty for no preference.
  final String audioLanguage;
  final bool preferHdr;

  /// Lower-case words; a source whose name contains one is hidden.
  final List<String> excluded;

  /// How many rules are switched on, for the Settings summary.
  int get activeRules => [
    quality != PreferredQuality.best,
    maxSizeGb > 0,
    hideCam,
    hideUnknown,
    audioLanguage.isNotEmpty,
    preferHdr,
    excluded.isNotEmpty,
  ].where((on) => on).length;

  SourcePrefs copyWith({
    PreferredQuality? quality,
    int? maxSizeGb,
    bool? hideCam,
    bool? hideUnknown,
    String? audioLanguage,
    bool? preferHdr,
    List<String>? excluded,
  }) => SourcePrefs(
    quality: quality ?? this.quality,
    maxSizeGb: maxSizeGb ?? this.maxSizeGb,
    hideCam: hideCam ?? this.hideCam,
    hideUnknown: hideUnknown ?? this.hideUnknown,
    audioLanguage: audioLanguage ?? this.audioLanguage,
    preferHdr: preferHdr ?? this.preferHdr,
    excluded: excluded ?? this.excluded,
  );
}

/// Persists [SourcePrefs]. The size cap is stored per form factor, so a
/// phone and a PC can share a profile later without sharing the cap.
class SourcePrefsNotifier extends Notifier<SourcePrefs> {
  static String get _sizeKey =>
      isHandheld ? 'src.maxGb.handheld' : 'src.maxGb.desktop';

  /// Phones default to 15 GB so a 60 GB remux never autoplays on mobile data.
  static int get defaultMaxGb => isHandheld ? 15 : 0;

  @override
  SourcePrefs build() {
    final p = ref.watch(sharedPrefsProvider);
    final q = p.getString('src.quality');
    return SourcePrefs(
      quality:
          PreferredQuality.values.where((v) => v.name == q).firstOrNull ??
          PreferredQuality.best,
      maxSizeGb: p.getInt(_sizeKey) ?? defaultMaxGb,
      hideCam: p.getBool('src.hideCam') ?? true,
      hideUnknown: p.getBool('src.hideUnknown') ?? false,
      audioLanguage: p.getString('src.audio') ?? '',
      preferHdr: p.getBool('src.preferHdr') ?? false,
      excluded: p.getStringList('src.excluded') ?? const [],
    );
  }

  void setQuality(PreferredQuality v) {
    ref.read(sharedPrefsProvider).setString('src.quality', v.name);
    state = state.copyWith(quality: v);
  }

  void setMaxSizeGb(int v) {
    ref.read(sharedPrefsProvider).setInt(_sizeKey, v);
    state = state.copyWith(maxSizeGb: v);
  }

  void setHideCam(bool v) {
    ref.read(sharedPrefsProvider).setBool('src.hideCam', v);
    state = state.copyWith(hideCam: v);
  }

  void setHideUnknown(bool v) {
    ref.read(sharedPrefsProvider).setBool('src.hideUnknown', v);
    state = state.copyWith(hideUnknown: v);
  }

  void setAudioLanguage(String v) {
    ref.read(sharedPrefsProvider).setString('src.audio', v);
    state = state.copyWith(audioLanguage: v);
  }

  void setPreferHdr(bool v) {
    ref.read(sharedPrefsProvider).setBool('src.preferHdr', v);
    state = state.copyWith(preferHdr: v);
  }

  /// Adds a keyword; returns false when it is empty or already there.
  bool addExcluded(String word) {
    final w = word.trim().toLowerCase();
    if (w.isEmpty || state.excluded.contains(w)) return false;
    _saveExcluded([...state.excluded, w]);
    return true;
  }

  void removeExcluded(String word) =>
      _saveExcluded([...state.excluded]..remove(word));

  void _saveExcluded(List<String> list) {
    ref.read(sharedPrefsProvider).setStringList('src.excluded', list);
    state = state.copyWith(excluded: list);
  }
}

final sourcePrefsProvider = NotifierProvider<SourcePrefsNotifier, SourcePrefs>(
  SourcePrefsNotifier.new,
);

/// Languages that release names commonly carry, with the words and flags
/// that mark them.
class SourceLanguage {
  SourceLanguage(this.name, this.words, this.flags);
  final String name;

  /// Lower-case whole words (names and release-group codes).
  final List<String> words;
  final List<String> flags;

  late final RegExp _re = RegExp(
    '\\b(${words.map(RegExp.escape).join('|')})\\b',
  );

  bool foundIn(String raw, String lower) =>
      flags.any(raw.contains) || _re.hasMatch(lower);
}

final sourceLanguages = <SourceLanguage>[
  SourceLanguage('English', ['english', 'eng'], ['🇬🇧', '🇺🇸']),
  SourceLanguage(
    'Spanish',
    ['spanish', 'español', 'castellano', 'latino', 'spa'],
    ['🇪🇸', '🇲🇽'],
  ),
  SourceLanguage(
    'French',
    ['french', 'français', 'vff', 'vfq', 'truefrench', 'fre'],
    ['🇫🇷'],
  ),
  SourceLanguage('German', ['german', 'deutsch', 'ger'], ['🇩🇪']),
  SourceLanguage('Italian', ['italian', 'italiano', 'ita'], ['🇮🇹']),
  SourceLanguage(
    'Portuguese',
    ['portuguese', 'português', 'dublado', 'por'],
    ['🇵🇹', '🇧🇷'],
  ),
  SourceLanguage('Japanese', ['japanese', 'jpn'], ['🇯🇵']),
  SourceLanguage('Korean', ['korean', 'kor'], ['🇰🇷']),
  SourceLanguage('Chinese', ['chinese', 'mandarin', 'chi'], ['🇨🇳', '🇹🇼']),
  SourceLanguage('Hindi', ['hindi', 'hin'], ['🇮🇳']),
  SourceLanguage('Arabic', ['arabic', 'ara'], ['🇸🇦', '🇦🇪']),
  SourceLanguage('Russian', ['russian', 'rus'], ['🇷🇺']),
  SourceLanguage('Turkish', ['turkish', 'tur'], ['🇹🇷']),
  SourceLanguage('Polish', ['polish', 'pol', 'lektor'], ['🇵🇱']),
  SourceLanguage('Dutch', ['dutch', 'nld'], ['🇳🇱']),
  SourceLanguage('Ukrainian', ['ukrainian', 'ukr'], ['🇺🇦']),
];

/// One source the preferences hid, and why.
class HiddenSource {
  const HiddenSource(this.source, this.reason);
  final StreamSource source;
  final String reason;
}

class SourceRanking {
  const SourceRanking(this.visible, this.hidden);

  /// Best first.
  final List<StreamSource> visible;
  final List<HiddenSource> hidden;
}

/// Why [s] should be hidden under [prefs], or null to keep it.
String? hideReason(StreamSource s, SourcePrefs prefs) {
  if (prefs.hideCam && s.quality == StreamQuality.cam) return 'CAM/TS';
  if (prefs.hideUnknown && s.quality == StreamQuality.unknown) {
    return 'Unknown quality';
  }
  final size = s.sizeBytes;
  if (prefs.maxSizeGb > 0 &&
      size != null &&
      size > prefs.maxSizeGb * (1 << 30)) {
    return 'Over ${prefs.maxSizeGb} GB';
  }
  if (prefs.excluded.isNotEmpty) {
    final text = _text(s).toLowerCase();
    for (final w in prefs.excluded) {
      if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(text)) {
        return 'Contains "$w"';
      }
    }
  }
  return null;
}

String _text(StreamSource s) =>
    '${s.title} ${s.description ?? ''} ${s.filename ?? ''}';

/// Ranking score under [prefs]. Instant sources always stay on top; the
/// preferences only order sources within the same tier.
double preferenceScore(StreamSource s, SourcePrefs prefs) {
  final want = prefs.quality.quality;
  var score = s.score;
  if (want != null && s.quality != StreamQuality.cam) {
    // Swap the plain "higher is better" quality points for closeness to
    // the preferred quality; going over is better than going under.
    final diff = s.quality.rank - want.rank;
    score -= s.quality.rank * 100.0;
    score += 400 - diff.abs() * 100 - (diff < 0 ? 40 : 0);
  }
  if (prefs.preferHdr && s.tags.any(_hdrTags.contains)) score += 60;
  final lang = prefs.audioLanguage;
  if (lang.isNotEmpty) {
    final raw = _text(s);
    final lower = raw.toLowerCase();
    final wanted = sourceLanguages.where((l) => l.name == lang).firstOrNull;
    if (wanted != null && wanted.foundIn(raw, lower)) {
      score += 90;
    } else if (RegExp(r'\b(multi|dual[ .-]?audio)\b').hasMatch(lower)) {
      score += 45;
    } else if (sourceLanguages.any((l) => l.foundIn(raw, lower))) {
      // Names another language but not the preferred one: likely a dub.
      score -= 90;
    }
  }
  return score;
}

const _hdrTags = {'HDR', 'HDR10+', 'Dolby Vision'};

/// Applies [prefs] to [sources]: filters, then ranks best first. Pure, so
/// the picker, preload and autoplay all agree and it is easy to test.
SourceRanking rankSources(Iterable<StreamSource> sources, SourcePrefs prefs) {
  final visible = <(StreamSource, double)>[];
  final hidden = <HiddenSource>[];
  for (final s in sources) {
    final why = hideReason(s, prefs);
    if (why != null) {
      hidden.add(HiddenSource(s, why));
    } else {
      visible.add((s, preferenceScore(s, prefs)));
    }
  }
  visible.sort((a, b) => b.$2.compareTo(a.$2));
  hidden.sort((a, b) => b.source.score.compareTo(a.source.score));
  return SourceRanking([for (final v in visible) v.$1], hidden);
}

/// "3 CAM/TS, 2 Over 15 GB" for the Diagnostics log.
String describeHidden(List<HiddenSource> hidden) {
  final counts = <String, int>{};
  for (final h in hidden) {
    counts[h.reason] = (counts[h.reason] ?? 0) + 1;
  }
  return counts.entries.map((e) => '${e.value} ${e.key}').join(', ');
}
