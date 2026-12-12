import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'effects.dart';

/// Animated selectable pill used for filters across the app: glass when
/// idle, accent gradient with glow when selected, lifts on hover/focus.
class Pill extends StatefulWidget {
  const Pill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool dense;

  @override
  State<Pill> createState() => _PillState();
}

class _PillState extends State<Pill> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    return AnimatedScale(
      scale: _hot ? 1.06 : 1,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: sel ? AppColors.accent : null,
          color: sel
              ? null
              : Colors.white.withValues(alpha: _hot ? 0.12 : 0.06),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: sel
                ? Colors.transparent
                : Colors.white.withValues(alpha: _hot ? 0.25 : 0.1),
          ),
          boxShadow: sel
              ? [
                  BoxShadow(
                    color: AppColors.violet.withValues(alpha: 0.45),
                    blurRadius: 16,
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: widget.onTap,
            onHover: (v) => setState(() => _hot = v),
            onFocusChange: (v) => setState(() => _hot = v),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.dense ? 12 : 16,
                vertical: widget.dense ? 6 : 9,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: widget.dense ? 14 : 16),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: widget.dense ? 12 : 13.5,
                        fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                        color: sel || _hot ? Colors.white : Colors.white70,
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

/// Glass dropdown for picking a sort order (or any enum-like option).
class SortMenu<T> extends StatelessWidget {
  const SortMenu({
    super.key,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
  });

  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final IconData Function(T)? iconOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      tooltip: 'Sort',
      initialValue: value,
      onSelected: onChanged,
      color: AppColors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem(
            value: o,
            child: Row(
              children: [
                if (iconOf != null) ...[
                  Icon(
                    iconOf!(o),
                    size: 18,
                    color: o == value ? AppColors.cyan : Colors.white70,
                  ),
                  const SizedBox(width: 10),
                ],
                Text(
                  labelOf(o),
                  style: TextStyle(
                    fontWeight: o == value ? FontWeight.w800 : FontWeight.w500,
                    color: o == value ? AppColors.cyan : null,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Glass(
        radius: 99,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_vert_rounded, size: 18),
            if (!context.isCompact) ...[
              const SizedBox(width: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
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
                child: Text(
                  labelOf(value),
                  key: ValueKey(value),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
            const Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
  }
}

/// Big gradient page title with an animated accent underline.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GradientText(title, style: t.displaySmall)
                  .animate()
                  .fadeIn(duration: 500.ms)
                  .slideX(begin: -0.08, curve: Curves.easeOutCubic)
                  .blurXY(begin: 8, end: 0, duration: 500.ms),
              const SizedBox(height: 6),
              Container(
                height: 4,
                width: 64,
                decoration: BoxDecoration(
                  gradient: AppColors.accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ).animate().scaleX(
                begin: 0,
                alignment: Alignment.centerLeft,
                delay: 200.ms,
                duration: 500.ms,
                curve: Curves.easeOutCubic,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 10),
                Text(
                  subtitle!,
                  style: const TextStyle(color: AppColors.textDim),
                ).animate().fadeIn(delay: 250.ms),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}
