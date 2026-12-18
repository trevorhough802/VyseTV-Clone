import 'dart:async';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import 'effects.dart';

/// Checks for updates shortly after launch and shows a small glass card
/// while one downloads and installs (or offers it when auto-update is off).
class UpdateBanner extends ConsumerStatefulWidget {
  const UpdateBanner({super.key});

  @override
  ConsumerState<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends ConsumerState<UpdateBanner> {
  Timer? _t;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      ref
          .read(updaterProvider.notifier)
          .checkOnLaunch(auto: ref.read(settingsProvider).autoUpdate);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(updaterProvider);
    final info = s.info;
    final busy =
        s.phase == UpdatePhase.downloading || s.phase == UpdatePhase.installing;
    final offer = info != null && s.phase == UpdatePhase.idle;
    final failed = info != null && s.phase == UpdatePhase.failed;
    final show = !_dismissed && (busy || offer || failed);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.4),
            end: Offset.zero,
          ).animate(a),
          child: c,
        ),
      ),
      child: !show
          ? const SizedBox.shrink()
          : ConstrainedBox(
              key: const ValueKey('update'),
              constraints: const BoxConstraints(maxWidth: 360),
              child: Glass(
                radius: 18,
                opacity: 0.14,
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: AppColors.accent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _UpdateIcon(
                        bobbing: busy && !context.reduceMotion,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(switch (s.phase) {
                            UpdatePhase.downloading =>
                              'Downloading update ${progressPercent(s.progress)}%',
                            UpdatePhase.installing => 'Installing update…',
                            UpdatePhase.failed => 'Update failed',
                            _ => 'Update available',
                          }, style: const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 6),
                          if (busy)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: s.phase == UpdatePhase.installing
                                    ? null
                                    : s.progress,
                                minHeight: 4,
                                semanticsLabel: 'Update progress',
                                semanticsValue:
                                    s.phase == UpdatePhase.installing
                                    ? 'Installing'
                                    : '${progressPercent(s.progress)}%',
                              ),
                            )
                          else
                            Text(
                              failed
                                  ? (s.error ?? 'Something went wrong.')
                                  : 'Build ${info!.build} is ready to install.',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textDim,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (offer || failed)
                      TextButton(
                        onPressed: () =>
                            ref.read(updaterProvider.notifier).install(info),
                        child: Text(failed ? 'Retry' : 'Update'),
                      ),
                    if (!busy)
                      IconButton(
                        tooltip: 'Dismiss',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setState(() => _dismissed = true),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The banner's badge icon, gently bobbing while an update downloads or
/// installs. Built fresh when [bobbing] flips: flutter_animate only calls
/// `onPlay` once per widget, so toggling inside one Animate left the icon
/// still when you pressed Install and still bobbing after a failure.
class _UpdateIcon extends StatelessWidget {
  const _UpdateIcon({required this.bobbing});
  final bool bobbing;

  static const _icon = Icon(
    Icons.system_update_alt_rounded,
    size: 20,
    key: ValueKey('updateIcon'),
  );

  @override
  Widget build(BuildContext context) {
    if (!bobbing) return _icon;
    return _icon
        .animate(onPlay: (c) => c.repeat())
        .moveY(begin: -2, end: 2, duration: 600.ms)
        .then()
        .moveY(begin: 2, end: -2, duration: 600.ms);
  }
}
