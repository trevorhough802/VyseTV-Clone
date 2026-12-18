import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../widgets/effects.dart';
import 'skip_segments.dart';

/// The floating "Skip intro" / "Next episode" pill. For an automatic next
/// episode it counts down with a filling glow, then fires by itself.
class SkipPill extends StatefulWidget {
  const SkipPill({
    super.key,
    required this.action,
    required this.onPressed,
    required this.onDismiss,
  });

  final SkipAction action;
  final VoidCallback onPressed;
  final VoidCallback onDismiss;

  @override
  State<SkipPill> createState() => _SkipPillState();
}

class _SkipPillState extends State<SkipPill>
    with SingleTickerProviderStateMixin {
  static const _countdown = Duration(seconds: 8);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _countdown,
  );
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  bool get _counts => widget.action.next && widget.action.auto;

  @override
  void initState() {
    super.initState();
    if (_counts) {
      _c.forward();
      _c.addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) widget.onPressed();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  IconData get _icon {
    final a = widget.action;
    if (a.hint != null) return Icons.auto_awesome_rounded;
    if (a.next) return Icons.skip_next_rounded;
    if (a.segment.kind == SegmentKind.credits && a.seekTo != null) {
      return Icons.movie_filter_rounded;
    }
    return Icons.fast_forward_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    if (!a.actionable) {
      // A heads-up, not a button: "There's a scene after the credits".
      return Glass(
        radius: 99,
        glow: AppColors.gold.withValues(alpha: 0.35),
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icon, size: 18, color: AppColors.gold),
            const SizedBox(width: 10),
            Text(
              a.hint ?? a.label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 4),
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              tooltip: 'Dismiss',
              onPressed: widget.onDismiss,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_counts)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: GlassButton(
              icon: Icons.close_rounded,
              tooltip: 'Dismiss',
              onPressed: () {
                _c.stop();
                widget.onDismiss();
              },
            ),
          ),
        FocusableActionDetector(
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed();
                return null;
              },
            ),
          },
          child: GestureDetector(
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: _hot ? 1.06 : 1,
              duration: Motion.fast,
              curve: Motion.emphasized,
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) => Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.violet.withValues(
                          alpha: _hot ? 0.55 : 0.3,
                        ),
                        blurRadius: _hot ? 34 : 22,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ColoredBox(
                            color: Colors.white.withValues(
                              alpha: _hot ? 1 : 0.92,
                            ),
                          ),
                        ),
                        if (_counts)
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: _c.value,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0x558FDBFF),
                                      Color(0x667E86FF),
                                      Color(0x66CF8DFF),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_icon, size: 20, color: Colors.black),
                              const SizedBox(width: 8),
                              Text(
                                _counts
                                    ? '${a.label} in '
                                          '${((1 - _c.value) * _countdown.inSeconds).ceil()}'
                                    : a.label,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
