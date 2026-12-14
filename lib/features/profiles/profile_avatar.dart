import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/theme.dart';

/// A profile's round avatar: its gradient, a soft specular highlight and
/// its initial. [lit] blooms it with its own colours (focus / hover).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.profile,
    this.size = 42,
    this.lit = false,
    this.badge,
  });

  final Profile profile;
  final double size;
  final bool lit;

  /// Small widget pinned to the bottom-right (a lock or a sync dot).
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final c = profile.colors;
    final circle = AnimatedContainer(
      duration: Motion.base,
      curve: Motion.emphasized,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: c,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: lit ? 0.85 : 0.14),
          width: size > 80 ? 3 : 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: c.first.withValues(alpha: lit ? 0.55 : 0.0),
            blurRadius: size * 0.45,
            spreadRadius: lit ? size * 0.02 : -size * 0.2,
          ),
          BoxShadow(
            color: c.last.withValues(alpha: lit ? 0.45 : 0.12),
            blurRadius: size * 0.6,
            spreadRadius: -size * 0.12,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Specular highlight, like light on glass.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.45, -0.55),
                  radius: 0.75,
                  colors: [
                    Colors.white.withValues(alpha: 0.32),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Text(
            profile.initial,
            style: TextStyle(
              fontFamily: 'InterDisplay',
              fontSize: size * 0.42,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1,
              shadows: const [Shadow(color: Color(0x55000000), blurRadius: 8)],
            ),
          ),
        ],
      ),
    );
    if (badge == null) return circle;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          Positioned(right: -2, bottom: -2, child: badge!),
        ],
      ),
    );
  }
}
