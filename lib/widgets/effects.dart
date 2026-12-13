import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../core/theme.dart';

/// The canvas behind every page: near-black with a faint, slow-moving
/// light source, like a dim room lit by the screen.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, this.animate = true});
  final bool animate;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(AmbientBackground old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) _c.repeat();
    if (!widget.animate) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _GlowPainter(_c),
      child: const SizedBox.expand(),
    ),
  );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.t) : super(repaint: t);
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
      AppColors.violet,
      0.2 + 0.05 * math.sin(a),
      -0.1 + 0.04 * math.cos(a),
      0.7,
      0.07,
    );
    glow(
      AppColors.cyan,
      0.95 + 0.04 * math.cos(a),
      1.05 + 0.04 * math.sin(a),
      0.6,
      0.04,
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => false;
}

/// Translucent dark material with a hairline edge and a soft top light,
/// for bars, panels, sheets and floating controls.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = Radii.lg,
    this.blur = 30,
    this.opacity = 0.08,
    this.padding,
  });

  final Widget child;
  final double radius;
  final double blur;

  /// 0 = darkest material, higher = lighter and more opaque.
  final double opacity;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final fill = Color.lerp(
      const Color(0xFF16161B),
      const Color(0xFF3A3A44),
      (opacity * 3).clamp(0.0, 1.0),
    )!;
    return ClipRSuperellipse(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: r,
              side: const BorderSide(color: Color(0x1FFFFFFF), width: 0.8),
            ),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                fill.withValues(alpha: 0.72),
                fill.withValues(alpha: 0.6),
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
    );
  }
}

/// Large title text with a barely-there vertical sheen.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (r) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.white, Color(0xFFD4D4DC)],
    ).createShader(r),
    child: Text(text, style: style),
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

/// Shared press/hover behaviour: gentle lift on hover, settle on press.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.builder, required this.onTap});
  final Widget Function(bool hot, bool down) builder;
  final VoidCallback? onTap;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _hot = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (v) => setState(() => _hot = v),
      onShowFocusHighlight: (v) => setState(() => _hot = v),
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
          scale: _down ? 0.96 : (_hot ? 1.02 : 1),
          duration: Motion.fast,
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

/// Primary action: solid white with dark label, like a system play button.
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
  Widget build(BuildContext context) => _Pressable(
    onTap: onPressed,
    builder: (hot, _) => AnimatedContainer(
      duration: Motion.fast,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: ShapeDecoration(
        color: hot ? Colors.white : const Color(0xFFF2F2F5),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: hot ? 0.45 : 0.3),
            blurRadius: hot ? 24 : 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: Colors.black, size: 24),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w600,
              fontSize: 15,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Secondary action on translucent material.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.label,
    this.active = false,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String? label;
  final bool active;

  @override
  Widget build(BuildContext context) => _Pressable(
    onTap: onPressed,
    builder: (hot, _) => ClipRSuperellipse(
      borderRadius: BorderRadius.circular(Radii.md),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: AnimatedContainer(
          duration: Motion.fast,
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: label == null ? 11 : 18),
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: hot ? 0.2 : 0.12),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(Radii.md),
              side: const BorderSide(color: Color(0x1AFFFFFF), width: 0.8),
            ),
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
                    scale: Tween(begin: 0.7, end: 1.0).animate(a),
                    child: c,
                  ),
                ),
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  color: active ? AppColors.violet : Colors.white,
                  size: 22,
                ),
              ),
              if (label != null) ...[
                const SizedBox(width: 8),
                Text(
                  label!,
                  style: const TextStyle(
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
  );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 40,
            color: AppColors.textFaint,
          ),
          const SizedBox(height: Space.x3),
          Text(
            _friendly(error),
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
  );

  static String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('401')) {
      return 'The TMDB key was rejected. Check it in Settings.';
    }
    if (s.contains('SocketException') || s.contains('connection')) {
      return 'Could not reach the server. Check your connection.';
    }
    return s.replaceFirst('Bad state: ', '');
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
