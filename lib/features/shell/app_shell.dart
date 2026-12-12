import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/effects.dart';
import '../../widgets/update_banner.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

const _dests = [
  _Dest('Home', Icons.home_outlined, Icons.home_rounded),
  _Dest('Discover', Icons.explore_outlined, Icons.explore_rounded),
  _Dest('Search', Icons.search_rounded, Icons.manage_search_rounded),
  _Dest('Library', Icons.bookmarks_outlined, Icons.bookmarks_rounded),
  _Dest('Settings', Icons.tune_outlined, Icons.tune_rounded),
];

/// Wraps the five top-level tabs: glass side rail on wide screens, glass
/// bottom bar on phones, ambient animated background behind everything.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int i) =>
      shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final wide = context.isWide;
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
          Positioned.fill(
            left: wide ? 92 : 0,
            child: _TabFade(index: shell.currentIndex, child: shell),
          ),
          Positioned(
            right: 16,
            bottom: wide ? 16 : 96,
            child: SafeArea(child: const UpdateBanner()),
          ),
          if (wide)
            Positioned(
              left: 12,
              top: 12,
              bottom: 12,
              child: _SideRail(index: shell.currentIndex, onTap: _go),
            ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : _BottomBar(index: shell.currentIndex, onTap: _go),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) =>
      Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: AppColors.accent,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: AppColors.violet.withValues(alpha: 0.5),
                  blurRadius: 18,
                ),
              ],
            ),
            child: const Icon(Icons.play_arrow_rounded, size: 30),
          )
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .shimmer(duration: 2400.ms, delay: 3.seconds, color: Colors.white24);
}

class _SideRail extends StatelessWidget {
  const _SideRail({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Glass(
      radius: 24,
      opacity: 0.06,
      child: SizedBox(
        width: 68,
        child: Column(
          children: [
            const SizedBox(height: 16),
            const _Logo(),
            const SizedBox(height: 28),
            Stack(
              children: [
                // One indicator that glides between tabs.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  top: 6.0 + 64 * index,
                  left: 8,
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: AppColors.accent,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.violet.withValues(alpha: 0.5),
                          blurRadius: 16,
                        ),
                      ],
                    ),
                  ),
                ),
                Column(
                  children: [
                    for (var i = 0; i < _dests.length; i++)
                      _RailItem(
                            dest: _dests[i],
                            selected: i == index,
                            onTap: () => onTap(i),
                          )
                          .animate()
                          .fadeIn(delay: (60 * i).ms)
                          .slideX(begin: -0.4),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 500.ms).slideX(begin: -0.3);
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.dest,
    required this.selected,
    required this.onTap,
  });
  final _Dest dest;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    return Tooltip(
      message: widget.dest.label,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 400),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hot = v),
          onFocusChange: (v) => setState(() => _hot = v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _hot && !sel ? 0.1 : 0),
              borderRadius: BorderRadius.circular(16),
            ),
            child: AnimatedScale(
              scale: _hot && !sel ? 1.15 : 1,
              duration: const Duration(milliseconds: 180),
              child: Icon(
                sel ? widget.dest.activeIcon : widget.dest.icon,
                color: sel ? Colors.white : AppColors.textDim,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts the page in whenever the tab changes, without
/// rebuilding the tabs (their scroll positions and state survive).
class _TabFade extends StatefulWidget {
  const _TabFade({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<_TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<_TabFade>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_TabFade old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: 0.2 + 0.8 * _curve.value,
      child: Transform.translate(
        offset: Offset(0, 14 * (1 - _curve.value)),
        child: child,
      ),
    ),
  );
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Glass(
        radius: 26,
        opacity: 0.1,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              for (var i = 0; i < _dests.length; i++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => onTap(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutBack,
                          padding: EdgeInsets.symmetric(
                            horizontal: i == index ? 18 : 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            gradient: i == index ? AppColors.accent : null,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Icon(
                            i == index ? _dests[i].activeIcon : _dests[i].icon,
                            size: 22,
                            color: i == index
                                ? Colors.white
                                : AppColors.textDim,
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: i == index
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: i == index
                                ? Colors.white
                                : AppColors.textDim,
                          ),
                          child: Text(_dests[i].label),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.5);
  }
}
