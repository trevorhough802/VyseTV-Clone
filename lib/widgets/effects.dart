import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../core/friendly_error.dart';
import '../core/theme.dart';

/// The canvas behind every page: deep blue-black, a slow aurora of the
/// accent colours, a fine instrument-grid of dots that fades out toward
/// the edges, and a thin horizon of light along the top.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, this.animate = true});
  final bool animate;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.ambient);

  /// Drifts only when the page wants it and neither the in-app "Reduce
  /// motion" setting nor the OS accessibility switch says otherwise. When
  /// it stops, the aurora freezes where it is rather than jumping.
  void _sync() {
    final animate = widget.animate && !context.reduceMotion;
    if (animate && !_c.isAnimating) _c.repeat();
    if (!animate && _c.isAnimating) _c.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AmbientBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _AuroraPainter(_c)),
        // The grid never moves, so it is painted once and cached.
        const RepaintBoundary(child: CustomPaint(painter: _GridPainter())),
      ],
    ),
  );
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t) : super(repaint: t);
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.background);
    final a = t.value * 2 * math.pi;
    void glow(Color c, double x, double y, double r, double alpha) {
      final center = Offset(size.width * x, size.height * y);
      final radius = size.longestSide * r;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              c.withValues(alpha: alpha),
              c.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(
      AppColors.indigo,
      0.18 + 0.06 * math.sin(a),
      -0.12 + 0.05 * math.cos(a),
      0.72,
      0.17,
    );
    glow(
      AppColors.ice,
      0.82 + 0.05 * math.cos(a + 1),
      -0.05 + 0.04 * math.sin(a + 1),
      0.5,
      0.07,
    );
    glow(
      AppColors.orchid,
      0.95 + 0.04 * math.cos(a),
      1.05 + 0.05 * math.sin(a),
      0.62,
      0.07,
    );

    // Horizon: a hair of light across the very top.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 1),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x00FFFFFF), Color(0x338FDBFF), Color(0x00FFFFFF)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, 1)),
    );
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => false;
}

class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const step = 28.0;
    final center = Offset(size.width * 0.5, size.height * 0.15);
    final reach = size.longestSide * 0.75;
    final paint = Paint()..strokeCap = StrokeCap.round;
    final pts = <Offset>[];
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        pts.add(Offset(x, y));
      }
    }
    // Bucket by distance so the dots fade without a draw call per dot.
    const buckets = 6;
    final groups = List.generate(buckets, (_) => <Offset>[]);
    for (final p in pts) {
      final d = ((p - center).distance / reach).clamp(0.0, 1.0);
      if (d >= 1) continue;
      groups[(d * buckets).floor().clamp(0, buckets - 1)].add(p);
    }
    for (var i = 0; i < buckets; i++) {
      paint
        ..color = Colors.white.withValues(alpha: 0.09 * (1 - i / buckets))
        ..strokeWidth = 1.4;
      canvas.drawPoints(PointMode.points, groups[i], paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

/// Paints a gradient stroke around a rounded rectangle: the "rim" that
/// makes glass and focused cards catch the light.
class RimPainter extends CustomPainter {
  const RimPainter({
    required this.radius,
    this.gradient = AppColors.rim,
    this.width = 1,
    this.opacity = 1,
  });
  final double radius;
  final Gradient gradient;
  final double width;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final rect = (Offset.zero & size).deflate(width / 2);
    final r = RRect.fromRectAndRadius(
      rect,
      Radius.circular(math.min(radius, size.shortestSide / 2)),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = gradient.createShader(Offset.zero & size)
        ..colorFilter = opacity < 1
            ? ColorFilter.mode(
                Colors.white.withValues(alpha: opacity),
                BlendMode.modulate,
              )
            : null,
    );
  }

  @override
  bool shouldRepaint(RimPainter old) =>
      old.radius != radius ||
      old.gradient != gradient ||
      old.width != width ||
      old.opacity != opacity;
}

/// Frosted material with a light-catching rim and a soft inner top light,
/// for bars, panels, sheets and floating controls. [glow] adds a coloured
/// halo behind it.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = Radii.lg,
    this.blur = 30,
    this.opacity = 0.08,
    this.padding,
    this.glow,
    this.rim = AppColors.rim,
  });

  final Widget child;
  final double radius;
  final double blur;

  /// 0 = darkest material, higher = lighter and more opaque.
  final double opacity;
  final EdgeInsetsGeometry? padding;
  final Color? glow;
  final Gradient? rim;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final fill = Color.lerp(
      const Color(0xFF12141C),
      const Color(0xFF363B4E),
      (opacity * 3).clamp(0.0, 1.0),
    )!;
    Widget body = ClipRSuperellipse(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: CustomPaint(
          foregroundPainter: rim == null
              ? null
              : RimPainter(radius: radius, gradient: rim!, width: 0.9),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(fill, Colors.white, 0.04)!.withValues(alpha: 0.74),
                  fill.withValues(alpha: 0.62),
                ],
              ),
            ),
            // Transparent Material so list tiles and ink inside paint here.
            child: Material(
              type: MaterialType.transparency,
              child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
            ),
          ),
        ),
      ),
    );
    if (glow != null) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: [
            BoxShadow(
              color: glow!.withValues(alpha: 0.28),
              blurRadius: 36,
              spreadRadius: -6,
            ),
          ],
        ),
        child: body,
      );
    }
    return body;
  }
}

/// Sweeps a soft diagonal band of light across [child] each time [run]
/// turns true (and every [every] while it stays true, if set).
class LightSweep extends StatefulWidget {
  const LightSweep({
    super.key,
    required this.child,
    required this.run,
    this.radius = 0,
    this.every,
    this.strength = 0.22,
  });
  final Widget child;
  final bool run;
  final double radius;
  final Duration? every;
  final double strength;

  @override
  State<LightSweep> createState() => _LightSweepState();
}

class _LightSweepState extends State<LightSweep>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed &&
          widget.run &&
          widget.every != null) {
        Future.delayed(widget.every!, () {
          if (mounted && widget.run) _c.forward(from: 0);
        });
      }
    });
    if (widget.run) _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(LightSweep old) {
    super.didUpdateWidget(old);
    if (widget.run && !old.run) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                if (!_c.isAnimating) return const SizedBox.shrink();
                final t = Curves.easeInOut.transform(_c.value);
                final x = -1.6 + 3.2 * t;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.6, -1),
                      end: Alignment(x + 0.6, 1),
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: widget.strength),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ],
  );
}

/// A small pulsing dot of accent light ("live" / "now").
class PulseDot extends StatelessWidget {
  const PulseDot({super.key, this.color = AppColors.ice, this.size = 7});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.8), blurRadius: 8),
        ],
      ),
    );
    // A steady dot still reads as "live"; the breathing is decoration.
    if (context.reduceMotion) return dot;
    return dot
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .fade(begin: 1, end: 0.45, duration: 1100.ms, curve: Curves.easeInOut);
  }
}

/// Small outlined capsule for metadata ("spec chips": HD, 2h 5m, TV-MA).
class SpecChip extends StatelessWidget {
  const SpecChip(
    this.label, {
    super.key,
    this.icon,
    this.iconColor,
    this.lit = false,
  });
  final String label;
  final IconData? icon;
  final Color? iconColor;

  /// Lit chips get the accent rim.
  final bool lit;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: RimPainter(
      radius: 7,
      width: 0.9,
      gradient: lit
          ? AppColors.focusRim
          : const LinearGradient(
              colors: [Color(0x40FFFFFF), Color(0x1AFFFFFF)],
            ),
    ),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: lit ? 0.1 : 0.05),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: iconColor ?? AppColors.label),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11.5,
              height: 1.2,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
              color: AppColors.label,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Large title text with a cool metallic sheen (white into ice).
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, this.style, this.maxLines});
  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (r) => const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Colors.white, Color(0xFFE9EEFF), Color(0xFFB9C6FF)],
      stops: [0, 0.55, 1],
    ).createShader(r),
    child: Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    ),
  );
}

/// Loading placeholder with a slow, low-contrast sheen.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = Radii.md});
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
    enabled: !context.reduceMotion,
    baseColor: Colors.white.withValues(alpha: 0.04),
    highlightColor: Colors.white.withValues(alpha: 0.09),
    period: const Duration(milliseconds: 1800),
    child: Container(
      width: width,
      height: height,
      decoration: ShapeDecoration(
        color: Colors.white,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    ),
  );
}

/// Compact rating: gold star and score on a dark translucent capsule.
class RatingPill extends StatelessWidget {
  const RatingPill(this.rating, {super.key});
  final double rating;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: AppColors.hairline, width: 0.8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 13, color: AppColors.gold),
        const SizedBox(width: 3),
        Text(
          rating.toStringAsFixed(1),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.label,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Shared press/hover behaviour: lift on hover/focus, settle on press.
///
/// Also makes any custom tap target reachable with Tab, arrow keys and a
/// TV remote's D-pad (Enter/Select activates it) and announces it as a
/// button to screen readers, which a bare GestureDetector does not.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.builder,
    required this.onTap,
    this.tooltip,
    this.semanticLabel,
    this.hotScale = 1.04,
  });
  final Widget Function(bool hot, bool down) builder;
  final VoidCallback? onTap;

  /// Names an icon-only button: shown on hover and read by screen readers
  /// (TalkBack, Narrator).
  final String? tooltip;

  /// Read by screen readers instead of the child's own text, without a
  /// hover tooltip.
  final String? semanticLabel;

  /// Scale while hovered or focused. Wide targets like a search bar should
  /// lift less than a small button.
  final double hotScale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget out = _detector(enabled);
    out = Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      excludeSemantics: widget.semanticLabel != null,
      // Excluding the child's semantics drops its tap action too, so a
      // screen reader's double tap needs it put back here.
      onTap: widget.semanticLabel != null && enabled ? widget.onTap : null,
      child: out,
    );
    final tip = widget.tooltip;
    if (tip != null) {
      out = Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 500),
        excludeFromSemantics: true,
        child: out,
      );
    }
    return out;
  }

  Widget _detector(bool enabled) {
    return FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap?.call(),
        ),
      },
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.95 : (_hot ? widget.hotScale : 1),
          duration: Motion.base,
          curve: Motion.emphasized,
          child: AnimatedOpacity(
            opacity: enabled ? 1 : 0.4,
            duration: Motion.fast,
            child: widget.builder(_hot, _down),
          ),
        ),
      ),
    );
  }
}

/// Primary action: a white capsule, like the system play button, that
/// blooms with accent light and catches a sweep of light on focus.
class GlowButton extends StatelessWidget {
  const GlowButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onPressed,
    builder: (hot, _) => AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.pill),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: AppColors.ice.withValues(alpha: hot ? 0.55 : 0.0),
            blurRadius: hot ? 30 : 0,
            spreadRadius: hot ? -2 : -10,
          ),
          BoxShadow(
            color: AppColors.indigo.withValues(alpha: hot ? 0.45 : 0.0),
            blurRadius: hot ? 50 : 0,
            spreadRadius: hot ? 2 : -10,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: LightSweep(
        run: hot,
        radius: Radii.pill,
        strength: 0.55,
        child: Container(
          height: 48,
          padding: const EdgeInsets.fromLTRB(20, 0, 24, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.pill),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Color(0xFFE6E9F2)],
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, color: Colors.black, size: 25),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.black,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Secondary action: a frosted capsule with a light-catching rim that
/// lights up in the accent on focus.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.label,
    this.tooltip,
    this.active = false,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String? label;

  /// Names an icon-only button for hover and screen readers.
  final String? tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onPressed,
    tooltip: label == null ? tooltip : null,
    builder: (hot, _) => AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.pill),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigo.withValues(alpha: hot ? 0.4 : 0),
            blurRadius: hot ? 28 : 0,
            spreadRadius: hot ? -4 : -10,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.pill),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: CustomPaint(
            foregroundPainter: RimPainter(
              radius: Radii.pill,
              width: hot ? 1.2 : 0.9,
              gradient: hot || active ? AppColors.focusRim : AppColors.rim,
            ),
            child: AnimatedContainer(
              duration: Motion.base,
              height: 48,
              padding: EdgeInsets.symmetric(
                horizontal: label == null ? 12 : 20,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: hot ? 0.2 : 0.1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: Motion.base,
                    switchInCurve: Motion.emphasized,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: ScaleTransition(
                        scale: Tween(begin: 0.6, end: 1.0).animate(a),
                        child: RotationTransition(
                          turns: Tween(begin: -0.1, end: 0.0).animate(a),
                          child: c,
                        ),
                      ),
                    ),
                    child: Icon(
                      icon,
                      key: ValueKey(icon),
                      color: active ? AppColors.ice : Colors.white,
                      size: 22,
                      shadows: active
                          ? const [Shadow(color: AppColors.ice, blurRadius: 12)]
                          : null,
                    ),
                  ),
                  if (label != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      label!,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        letterSpacing: -0.2,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  static IconData _icon(ErrorKind k) => switch (k) {
    ErrorKind.offline => Icons.wifi_off_rounded,
    ErrorKind.timeout => Icons.hourglass_empty_rounded,
    ErrorKind.auth => Icons.key_off_rounded,
    ErrorKind.notFound => Icons.search_off_rounded,
    ErrorKind.server => Icons.cloud_off_rounded,
    ErrorKind.data || ErrorKind.other => Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final f = describeError(error);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  _icon(f.kind),
                  size: 40,
                  color: AppColors.textFaint,
                ),
              ),
              const SizedBox(height: Space.x3),
              Text(
                f.message,
                textAlign: TextAlign.center,
                style: AppText.callout.copyWith(color: AppColors.textDim),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft, heavily blurred wash of an artwork's colours behind a page, like
/// light spilling from the screen. Cross-fades when the artwork changes.
class AmbientArtwork extends StatelessWidget {
  const AmbientArtwork({super.key, required this.url, this.opacity = 0.55});
  final String? url;
  final double opacity;

  /// Screenshot tests swap network images for generated artwork.
  static Widget Function(String url)? debugBuilder;

  @override
  Widget build(BuildContext context) {
    final u = url;
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 1400),
          switchInCurve: Motion.standard,
          switchOutCurve: Motion.standard,
          layoutBuilder: (cur, prev) =>
              Stack(fit: StackFit.expand, children: [...prev, ?cur]),
          child: u == null
              ? const SizedBox.expand()
              : Opacity(
                  key: ValueKey(u),
                  opacity: opacity,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 80,
                      sigmaY: 80,
                      tileMode: TileMode.clamp,
                    ),
                    child:
                        debugBuilder?.call(u) ??
                        CachedNetworkImage(
                          imageUrl: u,
                          fit: BoxFit.cover,
                          // Colour only: decode tiny.
                          memCacheWidth: 96,
                          fadeInDuration: Duration.zero,
                          errorWidget: (_, _, _) => const SizedBox.expand(),
                        ),
                  ),
                ),
        ),
      ),
    );
  }
}
