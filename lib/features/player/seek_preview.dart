import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/diagnostics.dart';
import '../../sources/models.dart';
import 'player_engine.dart';
import 'player_prefs.dart';

/// Seek-bar thumbnails from a second, silent, tiny mpv instance on the
/// same stream (the approach mpv's "thumbfast" script uses). It only
/// decodes the keyframe nearest the hovered time, at 320x180, so it needs
/// no pre-generated sprite sheets and works with any source.
class SeekPreview {
  SeekPreview(this.stream, this.prefs);
  final PlayableStream stream;
  final PlayerPrefs prefs;

  Player? _player;
  VideoController? _video;
  Timer? _throttle;
  StreamSubscription<int?>? _widthSub;
  Duration? _pending;
  bool _seeking = false;
  bool _disposed = false;

  /// True once a thumbnail frame is showing.
  final ready = ValueNotifier<bool>(false);

  VideoController? get video => _video;

  /// Starts the preview player. Called a few seconds after playback
  /// starts so it never competes with the main stream's start.
  Future<void> start() async {
    if (_player != null || _disposed) return;
    try {
      final player = _player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 16 * 1024 * 1024,
          logLevel: MPVLogLevel.error,
          muted: true,
        ),
      );
      _video = VideoController(
        player,
        configuration: VideoControllerConfiguration(
          width: 320,
          height: 180,
          enableHardwareAcceleration: prefs.hardwareDecoding,
          hwdec: hwdecFor(prefs),
        ),
      );
      final p = player.platform;
      if (p is NativePlayer) {
        final hasUa = stream.headers.keys.any(
          (k) => k.toLowerCase() == 'user-agent',
        );
        final props = {
          if (!hasUa) 'user-agent': playerUserAgent,
          'ytdl': 'no',
          'aid': 'no',
          'sid': 'no',
          'audio': 'no',
          'cache': 'yes',
          'cache-on-disk': 'no',
          'demuxer-max-bytes': '16MiB',
          'demuxer-max-back-bytes': '16MiB',
          'demuxer-readahead-secs': '1',
          'hr-seek': 'no',
          'force-seekable': 'yes',
          'vd-lavc-skiploopfilter': 'all',
          'vd-lavc-fast': 'yes',
          'stream-lavf-o':
              'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
        };
        for (final e in props.entries) {
          try {
            await p.setProperty(e.key, e.value);
          } catch (_) {}
        }
      }
      await player.open(
        Media(stream.url, httpHeaders: stream.headers),
        play: false,
      );
      if (_disposed) return;
      _widthSub = player.stream.width.listen((w) {
        if ((w ?? 0) > 0 && !_disposed) ready.value = true;
      });
    } catch (e) {
      diag.warn('Player', 'Seek preview unavailable: $e');
    }
  }

  /// Shows the frame nearest [t]. Throttled: at most one seek in flight.
  void show(Duration t) {
    _pending = t;
    if (_seeking || _throttle?.isActive == true) return;
    _seekNow();
  }

  Future<void> _seekNow() async {
    final t = _pending;
    final p = _player?.platform;
    if (t == null || p is! NativePlayer || _disposed) return;
    _pending = null;
    _seeking = true;
    try {
      await p.command([
        'seek',
        (t.inMilliseconds / 1000).toStringAsFixed(2),
        'absolute+keyframes',
      ]);
    } catch (_) {}
    _seeking = false;
    _throttle = Timer(const Duration(milliseconds: 120), () {
      if (_pending != null) _seekNow();
    });
  }

  void dispose() {
    _disposed = true;
    _throttle?.cancel();
    _widthSub?.cancel();
    _player?.dispose();
    ready.dispose();
  }
}
