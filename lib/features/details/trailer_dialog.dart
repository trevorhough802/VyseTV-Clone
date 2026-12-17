import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../core/diagnostics.dart';
import '../../metadata/trailer_playback.dart';
import '../../metadata/youtube_trailers.dart';
import '../../widgets/effects.dart';
import '../../widgets/player_controls.dart';

/// Plays a YouTube trailer in a modal using the built-in player.
Future<void> showTrailer(BuildContext context, List<String> keys) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close trailer',
    barrierColor: Colors.black87,
    transitionDuration: const Duration(milliseconds: 350),
    transitionBuilder: (_, a, _, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(
          begin: 0.92,
          end: 1.0,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: c,
      ),
    ),
    pageBuilder: (_, _, _) => _TrailerDialog(keys: keys),
  );
}

class _TrailerDialog extends ConsumerStatefulWidget {
  const _TrailerDialog({required this.keys});
  final List<String> keys;

  @override
  ConsumerState<_TrailerDialog> createState() => _TrailerDialogState();
}

bool get _isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

class _TrailerDialogState extends ConsumerState<_TrailerDialog> {
  late final _player = Player();
  late final _video = VideoController(_player);
  final _focus = FocusNode(debugLabel: 'trailer');
  bool _failed = false;

  /// Fills the window (and the screen, on desktop and phones).
  bool _full = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await ref
          .read(youtubeTrailersProvider)
          .resolveFirst(widget.keys);
      if (!mounted) return;
      if (s == null) {
        setState(() => _failed = true);
        return;
      }
      await openTrailer(_player, s);
    } catch (e) {
      // A throw here used to leave a black box with a spinner forever.
      diag.warn('Trailers', 'Trailer dialog could not play: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _openOnYouTube() async {
    final key = widget.keys.firstOrNull;
    if (key == null) return;
    await launchUrl(
      Uri.parse('https://www.youtube.com/watch?v=$key'),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _setFull(bool v) async {
    if (v == _full) return;
    setState(() => _full = v);
    if (_isDesktop) {
      v
          ? await defaultEnterNativeFullscreen()
          : await defaultExitNativeFullscreen();
    } else if (!kIsWeb) {
      // Phones: landscape, no system bars, like the main player.
      await SystemChrome.setEnabledSystemUIMode(
        v ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
      await SystemChrome.setPreferredOrientations(
        v
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [],
      );
    }
  }

  void _toggleFull() => _setFull(!_full);

  void _close() {
    if (_full) _setFull(false);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    if (_full) {
      if (_isDesktop) {
        defaultExitNativeFullscreen();
      } else if (!kIsWeb) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations(const []);
      }
    }
    _focus.dispose();
    _player.dispose();
    super.dispose();
  }

  Widget _failedView() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.movie_filter_outlined,
          size: 44,
          color: Colors.white54,
        ),
        const SizedBox(height: 14),
        const Text(
          "YouTube didn't hand over this trailer.",
          style: TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Settings › Diagnostics shows why.',
          style: TextStyle(color: Colors.white60),
        ),
        if (widget.keys.isNotEmpty) ...[
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _openOnYouTube,
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Watch on YouTube'),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final stage = Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_failed)
            _failedView()
          else
            Video(
              controller: _video,
              controls: NoVideoControls,
              fit: BoxFit.contain,
            ),
          if (!_failed)
            SimplePlayerControls(
              player: _player,
              fullscreen: _full,
              onFullscreen: _toggleFull,
            ),
          Positioned(
            top: _full ? MediaQuery.paddingOf(context).top + 16 : 12,
            right: _full ? 16 : 12,
            child: GlassButton(
              icon: Icons.close_rounded,
              tooltip: 'Close trailer',
              onPressed: _close,
            ).animate().fadeIn(delay: 300.ms),
          ),
        ],
      ),
    );

    // One tree for both modes so the player surface is never rebuilt:
    // the frame animates between a centred 16:9 card and the full window.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF): _toggleFull,
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFull,
        const SingleActivator(LogicalKeyboardKey.space): _player.playOrPause,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _full ? _setFull(false) : _close(),
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, c) {
            const pad = 24.0;
            final maxW = (c.maxWidth - pad * 2).clamp(0.0, 1280.0);
            final maxH = c.maxHeight - pad * 2;
            var w = maxW;
            var h = w * 9 / 16;
            if (h > maxH) {
              h = maxH;
              w = h * 16 / 9;
            }
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 420),
                  curve: const Cubic(0.2, 0, 0, 1),
                  left: _full ? 0 : (c.maxWidth - w) / 2,
                  top: _full ? 0 : (c.maxHeight - h) / 2,
                  width: _full ? c.maxWidth : w,
                  height: _full ? c.maxHeight : h,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: const Cubic(0.2, 0, 0, 1),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(_full ? 0 : 20),
                      boxShadow: _full
                          ? const []
                          : [
                              BoxShadow(
                                color: const Color(0xFF7C8CFF)
                                    .withValues(alpha: 0.25),
                                blurRadius: 80,
                                spreadRadius: -10,
                              ),
                            ],
                    ),
                    child: stage,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
