import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../core/theme.dart';

/// Slowly drifting colour blobs behind every page.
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
    duration: const Duration(seconds: 40),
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
      painter: _BlobPainter(_c),
      child: const SizedBox.expand(),
    ),
  );
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.t) : super(repaint: t);
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.background);
    final a = t.value * 2 * math.pi;
    void blob(Color c, double x, double y, double r) {
      final center = Offset(size.width * x, size.height * y);
      final radius = size.shortestSide * r;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [c.withValues(alpha: 0.22), c.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    blob(
      AppColors.violet,
      0.15 + 0.08 * math.sin(a),
      0.2 + 0.1 * math.cos(a),
      0.9,
    );
    blob(
      AppColors.cyan,
      0.85 + 0.07 * math.cos(a * 2),
      0.75 + 0.08 * math.sin(a),
      0.8,
    );
    blob(
      AppColors.pink,
      0.55 + 0.12 * math.sin(a * 3),
      0.05 + 0.05 * math.cos(a),
      0.5,
    );
  }

  @override
  bool shouldRepaint(_BlobPainter old) => false;
}

/// Frosted glass surface.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 20,
    this.blur = 24,
    this.opacity = 0.08,
    this.padding,
  });

  final Widget child;
  final double radius;
  final double blur;
  final double opacity;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            color: Colors.white.withValues(alpha: opacity),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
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

/// Text painted with the accent gradient.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (r) => AppColors.accent.createShader(r),
    child: Text(text, style: style),
  );
}

/// Skeleton block with a moving sheen.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 14});
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
    baseColor: Colors.white.withValues(alpha: 0.05),
    highlightColor: Colors.white.withValues(alpha: 0.14),
    period: const Duration(milliseconds: 1400),
    child: Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

/// Small rating chip with a star.
class RatingPill extends StatelessWidget {
  const RatingPill(this.rating, {super.key});
  final double rating;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 14, color: AppColors.gold),
        const SizedBox(width: 3),
        Text(
          rating.toStringAsFixed(1),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

/// Button with the accent gradient and a glow that grows on hover.
class GlowButton extends StatefulWidget {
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
  State<GlowButton> createState() => _GlowButtonState();
}

class _GlowButtonState extends State<GlowButton> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _hot ? 1.04 : 1,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        decoration: BoxDecoration(
          gradient: AppColors.accent,
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
              color: AppColors.violet.withValues(alpha: _hot ? 0.6 : 0.3),
              blurRadius: _hot ? 28 : 14,
              spreadRadius: _hot ? 2 : 0,
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: widget.onPressed,
            onHover: (v) => setState(() => _hot = v),
            onFocusChange: (v) => setState(() => _hot = v),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    widget.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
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

/// Translucent pill button used next to [GlowButton].
class GlassButton extends StatefulWidget {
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
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _hot ? 1.06 : 1,
      duration: const Duration(milliseconds: 160),
      child: Glass(
        radius: 99,
        opacity: _hot ? 0.18 : 0.1,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onPressed,
            onHover: (v) => setState(() => _hot = v),
            onFocusChange: (v) => setState(() => _hot = v),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.label == null ? 12 : 18,
                vertical: 12,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, a) =>
                        ScaleTransition(scale: a, child: c),
                    child: Icon(
                      widget.icon,
                      key: ValueKey(widget.icon),
                      color: widget.active ? AppColors.cyan : Colors.white,
                      size: 22,
                    ),
                  ),
                  if (widget.label != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      widget.label!,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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
            Icons.cloud_off_rounded,
            size: 48,
            color: AppColors.textDim,
          ),
          const SizedBox(height: 12),
          Text(
            _friendly(error),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textDim),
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
