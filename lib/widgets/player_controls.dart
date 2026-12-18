import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../core/theme.dart';

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Mute button logic: remembers the volume it muted from, so a trailer the
/// user turned down to 30% doesn't come back at full blast on unmute.
class MuteToggle {
  double _restore = 100;

  /// The volume to set when the button is pressed at [current].
  double next(double current) {
    if (current > 0) {
      _restore = current;
      return 0;
    }
    return _restore;
  }
}

/// Lightweight auto-hiding controls (play/pause, seek, time, mute) drawn
/// over a media_kit Video. Built with our own widgets so it follows the
/// app theme; the full player gets a richer version later.
class SimplePlayerControls extends StatefulWidget {
  const SimplePlayerControls({
    super.key,
    required this.player,
    this.fullscreen = false,
    this.onFullscreen,
  });
  final Player player;

  /// Shows a fullscreen button and enables double-tap/double-click to
  /// toggle when set.
  final VoidCallback? onFullscreen;
  final bool fullscreen;

  @override
  State<SimplePlayerControls> createState() => _SimplePlayerControlsState();
}

class _SimplePlayerControlsState extends State<SimplePlayerControls> {
  bool _visible = true;
  Timer? _hide;
  double? _dragValue;

  Player get _p => widget.player;

  void _poke() {
    setState(() => _visible = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _p.state.playing) setState(() => _visible = false);
    });
  }

  StreamSubscription<bool>? _playing;

  final _mute = MuteToggle();

  @override
  void initState() {
    super.initState();
    _poke();
    // Bring the controls back whenever playback stops (paused from the
    // keyboard, or the trailer ended) so the user is never left staring
    // at a frozen frame with no visible way to restart it.
    _listen();
  }

  void _listen() {
    _playing?.cancel();
    _playing = _p.stream.playing.listen((playing) {
      if (!playing && mounted && !_visible) _poke();
    });
  }

  @override
  void didUpdateWidget(SimplePlayerControls old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) _listen();
  }

  @override
  void dispose() {
    _playing?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (_) => _poke(),
      // The pointer fades away with the controls so it doesn't sit on top
      // of the picture.
      cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          // While the controls are hidden, the first tap only brings them
          // back (the usual touch convention), so a phone user reaching
          // for the seek bar doesn't pause the trailer by accident.
          final wasVisible = _visible;
          _poke();
          if (wasVisible) _p.playOrPause();
        },
        onDoubleTap: widget.onFullscreen == null
            ? null
            : () {
                _poke();
                widget.onFullscreen!();
              },
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          // Invisible buttons must not swallow taps (an unseen mute or
          // full-screen toggle) or keep keyboard focus.
          child: IgnorePointer(
            ignoring: !_visible,
            child: ExcludeFocus(
              excluding: !_visible,
              child: Stack(
                children: [
                  Center(
                    child: StreamBuilder<bool>(
                      stream: _p.stream.buffering,
                      initialData: _p.state.buffering,
                      builder: (_, s) => s.data == true
                          ? const CircularProgressIndicator()
                          : const SizedBox.shrink(),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
                        child: StreamBuilder<Duration>(
                          stream: _p.stream.position,
                          initialData: _p.state.position,
                          builder: (_, snap) {
                            final pos = snap.data ?? Duration.zero;
                            final dur = _p.state.duration;
                            final max = dur.inMilliseconds.toDouble().clamp(
                              1.0,
                              double.infinity,
                            );
                            return Row(
                              children: [
                                StreamBuilder<bool>(
                                  stream: _p.stream.playing,
                                  initialData: _p.state.playing,
                                  builder: (_, s) => IconButton(
                                    tooltip: s.data == true ? 'Pause' : 'Play',
                                    onPressed: () {
                                      _poke();
                                      _p.playOrPause();
                                    },
                                    icon: Icon(
                                      s.data == true
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatDuration(pos),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppColors.violet,
                                      thumbColor: Colors.white,
                                      trackHeight: 3,
                                    ),
                                    child: Slider(
                                      max: max,
                                      semanticFormatterCallback: (v) =>
                                          '${formatDuration(Duration(milliseconds: v.round()))}'
                                          ' of ${formatDuration(dur)}',
                                      value:
                                          (_dragValue ??
                                                  pos.inMilliseconds.toDouble())
                                              .clamp(0, max),
                                      onChanged: (v) {
                                        _poke();
                                        setState(() => _dragValue = v);
                                      },
                                      onChangeEnd: (v) {
                                        _p.seek(
                                          Duration(milliseconds: v.round()),
                                        );
                                        setState(() => _dragValue = null);
                                      },
                                    ),
                                  ),
                                ),
                                Text(
                                  formatDuration(dur),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                StreamBuilder<double>(
                                  stream: _p.stream.volume,
                                  initialData: _p.state.volume,
                                  builder: (_, s) => IconButton(
                                    tooltip: (s.data ?? 100) > 0
                                        ? 'Mute'
                                        : 'Unmute',
                                    onPressed: () {
                                      _poke();
                                      _p.setVolume(_mute.next(s.data ?? 100));
                                    },
                                    icon: Icon(
                                      (s.data ?? 100) > 0
                                          ? Icons.volume_up_rounded
                                          : Icons.volume_off_rounded,
                                    ),
                                  ),
                                ),
                                if (widget.onFullscreen != null)
                                  IconButton(
                                    tooltip: widget.fullscreen
                                        ? 'Exit full screen (F)'
                                        : 'Full screen (F)',
                                    onPressed: () {
                                      _poke();
                                      widget.onFullscreen!();
                                    },
                                    icon: Icon(
                                      widget.fullscreen
                                          ? Icons.fullscreen_exit_rounded
                                          : Icons.fullscreen_rounded,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
