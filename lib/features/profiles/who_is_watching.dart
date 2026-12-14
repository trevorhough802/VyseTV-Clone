import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/effects.dart';
import 'profile_widgets.dart';

/// Full-screen "Who's watching?" picker, shown over the app at launch when
/// the device has more than one profile. Large glowing avatars that lift
/// on focus; arrow keys, Tab and a TV remote move between them.
class WhoIsWatching extends ConsumerWidget {
  const WhoIsWatching({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(profilesProvider);
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final size = context.isCompact ? 96.0 : 136.0;

    Future<void> pick(Profile p) async {
      if (await switchToProfile(context, ref, p)) {
        ref.read(profilePickerProvider.notifier).dismiss();
      }
    }

    return Material(
      color: AppColors.background,
      child: Stack(
        children: [
          Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Space.x6),
                child: FocusTraversalGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GradientText(
                            "Who's watching?",
                            style: AppText.largeTitle.copyWith(
                              fontSize: context.isCompact ? 32 : 46,
                            ),
                          )
                          .animate()
                          .fadeIn(duration: Motion.page)
                          .moveY(begin: 10, end: 0, curve: Motion.emphasized),
                      SizedBox(
                        height: context.isCompact ? Space.x8 : Space.x12,
                      ),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: context.isCompact ? Space.x5 : Space.x10,
                        runSpacing: Space.x6,
                        children: [
                          for (final (i, p) in s.profiles.indexed)
                            _PickerTile(
                                  profile: p,
                                  size: size,
                                  autofocus: p.id == s.currentId,
                                  onTap: () => pick(p),
                                )
                                .animate()
                                .fadeIn(
                                  delay: (80 + 60 * i).ms,
                                  duration: Motion.slow,
                                )
                                .scaleXY(
                                  begin: 0.9,
                                  end: 1,
                                  curve: Motion.emphasized,
                                ),
                        ],
                      ),
                      const SizedBox(height: Space.x12),
                      GlassButton(
                        icon: Icons.edit_rounded,
                        label: 'Manage profiles',
                        onPressed: () {
                          ref.read(profilePickerProvider.notifier).dismiss();
                          GoRouter.of(context).push('/profiles');
                        },
                      ).animate().fadeIn(delay: 300.ms),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerTile extends StatefulWidget {
  const _PickerTile({
    required this.profile,
    required this.size,
    required this.onTap,
    this.autofocus = false,
  });
  final Profile profile;
  final double size;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_PickerTile> createState() => _PickerTileState();
}

class _PickerTileState extends State<_PickerTile> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.profile.locked
        ? '${widget.profile.name}, PIN protected'
        : widget.profile.name,
    excludeSemantics: true,
    child: FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hot = v),
      onShowFocusHighlight: (v) => setState(() => _hot = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.size + Space.x6,
          child: Column(
            children: [
              AnimatedScale(
                scale: _hot ? 1.08 : 1,
                duration: Motion.base,
                curve: Motion.emphasized,
                child: AnimatedSlide(
                  offset: Offset(0, _hot ? -0.04 : 0),
                  duration: Motion.base,
                  curve: Motion.emphasized,
                  child: ProfileAvatar(
                    profile: widget.profile,
                    size: widget.size,
                    glow: _hot ? 1 : 0.15,
                  ),
                ),
              ),
              const SizedBox(height: Space.x4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: Motion.fast,
                      style: AppText.headline.copyWith(
                        color: _hot ? AppColors.label : AppColors.textDim,
                      ),
                      child: Text(
                        widget.profile.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (widget.profile.locked) ...[
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.lock_rounded,
                      size: 14,
                      color: AppColors.textDim,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
