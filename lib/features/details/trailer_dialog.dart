import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:url_launcher/url_launcher.dart';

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

class _TrailerDialogState extends ConsumerState<_TrailerDialog> {
  late final _player = Player();
  late final _video = VideoController(_player);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await ref.read(youtubeTrailersProvider).resolveFirst(widget.keys);
    if (!mounted) return;
    if (s == null) {
      setState(() => _failed = true);
      return;
    }
    await openTrailer(_player, s);
  }

  Future<void> _openOnYouTube() async {
    final key = widget.keys.firstOrNull;
    if (key == null) return;
    await launchUrl(
      Uri.parse('https://www.youtube.com/watch?v=$key'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Material(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_failed)
                        Center(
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
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _openOnYouTube,
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('Watch on YouTube'),
                              ),
                            ],
                          ),
                        )
                      else
                        Video(controller: _video, controls: NoVideoControls),
                      if (!_failed) SimplePlayerControls(player: _player),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: GlassButton(
                          icon: Icons.close_rounded,
                          onPressed: () => Navigator.of(context).pop(),
                        ).animate().fadeIn(delay: 300.ms),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
