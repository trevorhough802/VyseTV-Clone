import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../sources/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/player_controls.dart';

/// Full-screen playback of a resolved stream with hardware decoding.
/// The richer player (tracks, subtitles, resume) is milestone 3.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.stream});
  final PlayableStream stream;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player _player = Player(
    configuration: PlayerConfiguration(
      title: widget.stream.request.label,
      bufferSize: 64 * 1024 * 1024,
    ),
  );
  late final VideoController _video = VideoController(
    _player,
    configuration: const VideoControllerConfiguration(
      enableHardwareAcceleration: true,
    ),
  );
  final _focus = FocusNode();
  StreamSubscription<String>? _errors;
  String? _error;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _errors = _player.stream.error.listen((e) {
      if (mounted && _player.state.duration == Duration.zero) {
        setState(() => _error = e);
      }
    });
    _player.open(Media(widget.stream.url, httpHeaders: widget.stream.headers));
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _errors?.cancel();
    _player.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final pos = _player.state.position;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.mediaPlayPause:
        _player.playOrPause();
      case LogicalKeyboardKey.arrowRight:
        _player.seek(pos + const Duration(seconds: 10));
      case LogicalKeyboardKey.arrowLeft:
        _player.seek(pos - const Duration(seconds: 10));
      case LogicalKeyboardKey.escape:
        Navigator.of(context).maybePop();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.stream.request;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Video(
              controller: _video,
              controls: NoVideoControls,
              fill: Colors.black,
            ),
            if (_error != null)
              ErrorView(error: 'Playback failed: $_error')
            else
              SimplePlayerControls(player: _player),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 12,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  GlassButton(
                    icon: Icons.arrow_back_rounded,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            shadows: [Shadow(blurRadius: 12)],
                          ),
                        ),
                        if (r.episodeTitle != null)
                          Text(
                            r.episodeTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70),
                          ),
                      ],
                    ),
                  ),
                ],
              ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.4),
            ),
          ],
        ),
      ),
    );
  }
}
