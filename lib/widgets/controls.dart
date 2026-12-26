import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'effects.dart';

/// Filter capsule. Idle: quiet translucent fill. Selected: solid white with
/// dark label (the system's selected-segment look).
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
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    final fg = sel ? Colors.black : (_hot ? Colors.white : AppColors.label);
    // Screen readers hear the pill as a button and whether it is the
    // current filter, not just its text.
    return Semantics(
      button: true,
      selected: sel,
      enabled: widget.onTap != null,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          child: AnimatedScale(
            scale: _down ? 0.95 : 1,
            duration: Motion.fast,
            curve: Motion.emphasized,
            child: AnimatedContainer(
              duration: Motion.base,
              curve: Motion.emphasized,
              height: widget.dense ? 28 : 34,
              padding: EdgeInsets.symmetric(horizontal: widget.dense ? 11 : 14),
              decoration: BoxDecoration(
                color: sel
                    ? Colors.white
                    : Colors.white.withValues(alpha: _hot ? 0.14 : 0.07),
                borderRadius: BorderRadius.circular(99),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ice.withValues(
                      alpha: sel ? 0.35 : (_hot ? 0.18 : 0),
                    ),
                    blurRadius: sel || _hot ? 18 : 0,
                    spreadRadius: -4,
                  ),
                ],
              ),
              foregroundDecoration: sel
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: _hot
                            ? AppColors.ice.withValues(alpha: 0.55)
                            : Colors.white.withValues(alpha: 0.09),
                        width: 0.9,
                      ),
                    ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(
                      widget.icon,
                      size: widget.dense ? 13 : 15,
                      color: sel ? Colors.black : AppColors.textDim,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: Motion.base,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: widget.dense ? 12 : 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: fg,
                      ),
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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

/// Compact menu button for choosing a sort order (or any option).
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
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem(
            value: o,
            height: 38,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: o == value
                      ? const Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: AppColors.label,
                        )
                      : null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    labelOf(o),
                    style: AppText.callout.copyWith(
                      fontWeight: o == value
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
                if (iconOf != null)
                  Icon(iconOf!(o), size: 17, color: AppColors.textDim),
              ],
            ),
          ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.swap_vert_rounded,
              size: 16,
              color: AppColors.textDim,
            ),
            if (!context.isCompact) ...[
              const SizedBox(width: 6),
              AnimatedSwitcher(
                duration: Motion.base,
                switchInCurve: Motion.emphasized,
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.3),
                      end: Offset.zero,
                    ).animate(a),
                    child: c,
                  ),
                ),
                child: Text(
                  labelOf(value),
                  key: ValueKey(value),
                  style: AppText.callout.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 2),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: AppColors.textDim,
            ),
          ],
        ),
      ),
    );
  }
}

/// Large page title with optional subtitle and trailing controls.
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
    final big = !context.isCompact;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GradientText(
                    title,
                    style: AppText.largeTitle.copyWith(
                      fontSize: big ? 42 : 32,
                      letterSpacing: big ? -1.3 : -0.9,
                    ),
                  )
                  .animate()
                  .fadeIn(duration: Motion.slow, curve: Motion.emphasized)
                  .moveY(begin: 8, end: 0, curve: Motion.emphasized),
              const SizedBox(height: Space.x2),
              const AccentLine(width: 56).animate().scaleX(
                begin: 0,
                alignment: Alignment.centerLeft,
                delay: 120.ms,
                duration: Motion.page,
                curve: Motion.emphasized,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: Space.x1),
                Text(
                  subtitle!,
                  style: AppText.callout.copyWith(color: AppColors.textDim),
                ).animate().fadeIn(delay: 80.ms, duration: Motion.slow),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: Space.x4), trailing!],
      ],
    );
  }
}

/// A short glowing stroke of the accent, used under titles and as the
/// selection marker in lists.
class AccentLine extends StatelessWidget {
  const AccentLine({super.key, this.width = 48, this.height = 3});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      gradient: AppColors.accent,
      borderRadius: BorderRadius.circular(height),
      boxShadow: [
        BoxShadow(
          color: AppColors.indigo.withValues(alpha: 0.7),
          blurRadius: 10,
        ),
      ],
    ),
  );
}

/// Text clamped to [collapsedLines]. "Read more" only appears when the text
/// is actually cut off, and expanding animates the height. With null lines
/// the text is always shown in full.
class ExpandableText extends StatefulWidget {
  const ExpandableText(
    this.text, {
    super.key,
    required this.collapsedLines,
    this.style,
  });
  final String text;
  final int? collapsedLines;
  final TextStyle? style;

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final lines = widget.collapsedLines;
    if (lines == null) return Text(widget.text, style: widget.style);
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: DefaultTextStyle.of(context).style.merge(widget.style),
          ),
          maxLines: lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: c.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: Motion.base,
              curve: Motion.emphasized,
              alignment: Alignment.topCenter,
              child: Text(
                widget.text,
                maxLines: _expanded ? null : lines,
                overflow: _expanded ? null : TextOverflow.fade,
                style: widget.style,
              ),
            ),
            if (overflows)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? 'Show less' : 'Read more'),
              ),
          ],
        );
      },
    );
  }
}
