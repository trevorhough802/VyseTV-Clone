import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/diagnostics.dart';
import '../../sources/models.dart';
import 'player_prefs.dart';

/// Browser-like user agent: some hosts and CDNs refuse mpv's default.
const playerUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

/// mpv options for the fastest start and seek that still play smoothly.
///
/// What costs time when a stream opens, and what each option does:
/// * Probing the container: lavf reads up to 5 MB / 5 s by default before
///   it decides what is in the file. Instant mode probes 1 MB / 1 s (the
///   Matroska demuxer most releases use ignores this and is already fast).
/// * Waiting for the cache: playback starts with the first decoded frames
///   (`cache-pause-initial=no`); only a mid-play stall waits a little to
///   refill.
/// * Seeking: the cache keeps data behind the playhead too and is
///   seekable, so jumping back, or forward into what is already buffered,
///   needs no network at all. Keyframe seeks land on the nearest keyframe
///   instead of decoding up to the exact frame, and exact seeks drop frames
///   while they catch up.
/// * The cache lives in RAM, not in a temp file on disk.
Map<String, String> tuningFor(PlayerPrefs prefs, {bool hasUserAgent = false}) {
  final mode = prefs.startup;
  // Forward cache in MiB; phones get less RAM.
  final forward = switch (mode) {
    StartupMode.instant => _isAndroid ? 96 : 192,
    StartupMode.balanced => _isAndroid ? 128 : 384,
    StartupMode.smooth => _isAndroid ? 192 : 768,
  };
  final ahead = switch (mode) {
    StartupMode.instant => 30,
    StartupMode.balanced => 90,
    StartupMode.smooth => 300,
  };
  final audio = prefs.audio;
  final subs = prefs.subtitles;
  return {
    if (!hasUserAgent) 'user-agent': playerUserAgent,
    'ytdl': 'no',
    'network-timeout': '30',
    // Reconnect dropped HTTP connections instead of ending playback.
    'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
    'cache': 'yes',
    'cache-on-disk': 'no',
    'demuxer-max-bytes': '${forward}MiB',
    'demuxer-max-back-bytes': '${forward ~/ 2}MiB',
    'demuxer-readahead-secs': '$ahead',
    'cache-secs': '$ahead',
    'demuxer-seekable-cache': 'yes',
    'force-seekable': 'yes',
    'cache-pause-initial': 'no',
    'cache-pause-wait': switch (mode) {
      StartupMode.instant => '1',
      StartupMode.balanced => '2',
      StartupMode.smooth => '5',
    },
    if (mode == StartupMode.instant) ...{
      'demuxer-lavf-probesize': '1000000',
      'demuxer-lavf-analyzeduration': '1',
    } else if (mode == StartupMode.balanced) ...{
      'demuxer-lavf-analyzeduration': '3',
    },
    // Precise seeks only when asked for; when they happen, drop frames to
    // reach the target sooner.
    'hr-seek': 'default',
    'hr-seek-framedrop': 'yes',
    'demuxer-mkv-subtitle-preroll': 'index',
    // Default tracks.
    'alang': audio?.mpv ?? '',
    if (prefs.subtitleLanguage == subsOff) ...{
      'sid': 'no',
    } else if (subs != null) ...{
      'slang': subs.mpv,
      'subs-fallback': 'default',
      'subs-fallback-forced': 'yes',
    } else ...{
      // Forced only: show the "foreign dialogue" track and nothing else.
      'slang': '',
      'subs-fallback': 'no',
      'subs-fallback-forced': 'always',
    },
  };
}

/// mpv's hwdec value for the setting.
///
/// Android keeps media_kit's own choice (MediaCodec via auto-safe, and
/// software on emulators where MediaCodec is broken). Windows tries D3D11VA
/// first, then any other safe decoder (D3D11VA copy-back, DXVA2, NVDEC).
/// macOS gets VideoToolbox and Linux VA-API or NVDEC through auto-safe.
String? hwdecFor(PlayerPrefs prefs) {
  if (!prefs.hardwareDecoding) return 'no';
  if (_isAndroid) return null;
  if (!kIsWeb && Platform.isWindows) return 'd3d11va,auto-safe';
  return 'auto-safe';
}

/// A Player with its video output, created ahead of time so opening the
/// player screen does not wait for mpv and the GPU surface to start.
class PlayerEngine {
  PlayerEngine._(this.player, this.video, this.hwdec);

  factory PlayerEngine.create(PlayerPrefs prefs) {
    final player = Player(
      configuration: const PlayerConfiguration(
        // The real cache sizes come from [tuningFor].
        bufferSize: 32 * 1024 * 1024,
        logLevel: MPVLogLevel.warn,
      ),
    );
    final hwdec = hwdecFor(prefs);
    final video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: prefs.hardwareDecoding,
        hwdec: hwdec,
      ),
    );
    return PlayerEngine._(player, video, hwdec);
  }

  final Player player;
  final VideoController video;
  final String? hwdec;

  /// The URL this engine opened in the background, if any.
  String? openedUrl;
  final openWatch = Stopwatch();

  Future<void> configure(PlayerPrefs prefs, Map<String, String> headers) async {
    final p = player.platform;
    if (p is! NativePlayer) return;
    final hasUa = headers.keys.any((k) => k.toLowerCase() == 'user-agent');
    for (final e in tuningFor(prefs, hasUserAgent: hasUa).entries) {
      try {
        await p.setProperty(e.key, e.value);
      } catch (err) {
        diag.warn('Player', 'mpv ${e.key}: $err');
      }
    }
  }

  /// Opens [s] paused at [start]; the screen calls play().
  Future<void> open(
    PlayableStream s,
    PlayerPrefs prefs, {
    Duration? start,
    bool play = false,
  }) async {
    openedUrl = s.url;
    openWatch
      ..reset()
      ..start();
    await configure(prefs, s.headers);
    await player.open(
      Media(
        s.url,
        httpHeaders: s.headers,
        start: start != null && start > Duration.zero ? start : null,
      ),
      play: play,
    );
  }

  Future<void> dispose() => player.dispose();
}

/// Keeps one engine ready, and can open the most likely source in the
/// background while the user is still choosing.
class PlayerWarmup {
  PlayerWarmup(this._prefs);
  final PlayerPrefs Function() _prefs;

  PlayerEngine? _spare;

  PlayerEngine? _prepared;
  String? _preparedUrl;
  Timer? _warmTimer;
  Timer? _dropTimer;

  /// Starts a fresh engine in the background (after a short delay so it
  /// never competes with a closing player).
  void warmSoon([Duration delay = const Duration(seconds: 2)]) {
    _warmTimer?.cancel();
    _warmTimer = Timer(delay, () {
      final hw = hwdecFor(_prefs());
      if (_spare != null && _spare!.hwdec != hw) {
        _spare!.dispose();
        _spare = null;
      }
      if (_spare != null) return;
      try {
        _spare = PlayerEngine.create(_prefs());
      } catch (e) {
        diag.warn('Player', 'Warm-up failed: $e');
      }
    });
  }

  PlayerEngine _fresh() {
    final prefs = _prefs();
    final spare = _spare;
    _spare = null;
    if (spare != null && spare.hwdec == hwdecFor(prefs)) return spare;
    spare?.dispose();
    return PlayerEngine.create(prefs);
  }

  /// Opens [s] paused in the background. Calling it again with another
  /// stream reuses the same engine.
  Future<void> prepare(PlayableStream s, {Duration? start}) async {
    if (!_prefs().preload) return;
    _dropTimer?.cancel();
    if (_preparedUrl == s.url) return;
    final engine = _prepared ??= _fresh();
    _preparedUrl = s.url;
    diag.log(
      'Player',
      'Preloading ${s.source.provider} stream from '
          '${Uri.tryParse(s.url)?.host ?? '?'}',
    );
    try {
      await engine.open(s, _prefs(), start: start);
    } catch (e) {
      diag.warn('Player', 'Preload failed: $e');
      if (_prepared == engine) {
        _prepared = null;
        _preparedUrl = null;
        engine.dispose();
      }
    }
  }

  /// Hands over an engine for [s]. `prepared` is true when [s] was already
  /// opened in the background.
  ({PlayerEngine engine, bool prepared}) take(PlayableStream s) {
    _dropTimer?.cancel();
    final prepared = _prepared;
    final hit = prepared != null && _preparedUrl == s.url;
    _prepared = null;
    _preparedUrl = null;
    if (hit) return (engine: prepared, prepared: true);
    prepared?.dispose();
    return (engine: _fresh(), prepared: false);
  }

  /// Stops a background preload nobody used (the Sources panel closed).
  void dropPreparedSoon() {
    _dropTimer?.cancel();
    _dropTimer = Timer(const Duration(seconds: 2), () {
      final p = _prepared;
      _prepared = null;
      _preparedUrl = null;
      p?.dispose();
      warmSoon(Duration.zero);
    });
  }

  /// Cancels pending timers and frees any spare or preloaded engine.
  void dispose() {
    _warmTimer?.cancel();
    _dropTimer?.cancel();
    _spare?.dispose();
    _prepared?.dispose();
    _spare = null;
    _prepared = null;
    _preparedUrl = null;
  }
}

final playerWarmupProvider = Provider<PlayerWarmup>((ref) {
  final w = PlayerWarmup(() => ref.read(playerPrefsProvider));
  // Timers must not fire into a disposed ref (and engines must not leak).
  ref.onDispose(w.dispose);
  return w;
});
