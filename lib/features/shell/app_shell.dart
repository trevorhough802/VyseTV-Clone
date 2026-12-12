import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
  _Dest('Search', Icons.search_rounded, Icons.search_rounded),
  _Dest('Library', Icons.video_library_outlined, Icons.video_library_rounded),
  _Dest('Settings', Icons.settings_outlined, Icons.settings_rounded),
];

/// Sidebar width for the current window, 0 on phones.
double sidebarWidth(BuildContext context) => !context.isWide
    ? 0
    : (context.isExpandedNav ? 236 : 84);

/// The five top-level tabs: a floating material sidebar on desktop
/// (labels when there's room, icons otherwise) and a floating tab bar on
/// phones, over the ambient canvas.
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
    final side = sidebarWidth(context);
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
          AnimatedPositioned(
            duration: Motion.slow,
            curve: Motion.emphasized,
            top: 0,
            right: 0,
            bottom: 0,
            left: side,
            child: _TabFade(index: shell.currentIndex, child: shell),
          ),
          Positioned(
            right: Space.x4,
            bottom: wide ? Space.x4 : 100,
            child: const SafeArea(child: UpdateBanner()),
          ),
          if (wide)
            Positioned(
              left: Space.x3,
              top: Space.x3,
              bottom: Space.x3,
              child: _Sidebar(
                index: shell.currentIndex,
                onTap: _go,
                expanded: context.isExpandedNav,
              ),
            ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : _TabBar(index: shell.currentIndex, onTap: _go),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.expanded});
  final bool expanded;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 34,
        height: 34,
        decoration: ShapeDecoration(
          gradient: AppColors.accent,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          shadows: [
            BoxShadow(
              color: AppColors.violet.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: const Icon(
          Icons.play_arrow_rounded,
          size: 24,
          color: Colors.white,
        ),
      ),
      if (expanded) ...[
        const SizedBox(width: Space.x3),
        const Flexible(
          child: Text(
            'Cinevora',
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'InterDisplay',
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: AppColors.label,
            ),
          ),
        ),
      ],
    ],
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.index,
    required this.onTap,
    required this.expanded,
  });
  final int index;
  final ValueChanged<int> onTap;
  final bool expanded;

  static const _rowH = 40.0;
  static const _gap = 4.0;

  @override
  Widget build(BuildContext context) {
    final width = expanded ? 212.0 : 60.0;
    return Glass(
          radius: Radii.xl,
          opacity: 0.02,
          child: AnimatedContainer(
            duration: Motion.slow,
            curve: Motion.emphasized,
            width: width,
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Column(
              crossAxisAlignment: expanded
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                const SizedBox(height: Space.x5),
                Padding(
                  padding: EdgeInsets.only(left: expanded ? Space.x2 : 0),
                  child: _Logo(expanded: expanded),
                ),
                const SizedBox(height: Space.x8),
                Stack(
                  children: [
                    // One selection capsule that glides between rows.
                    AnimatedPositioned(
                      duration: Motion.slow,
                      curve: Motion.emphasized,
                      top: (_rowH + _gap) * index,
                      left: 0,
                      right: 0,
                      height: _rowH,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(Radii.md),
                          ),
                        ),
                      ),
                    ),
                    Column(
                      children: [
                        for (var i = 0; i < _dests.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: _gap),
                            child: _SidebarItem(
                              dest: _dests[i],
                              selected: i == index,
                              expanded: expanded,
                              height: _rowH,
                              onTap: () => onTap(i),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        )
        .animate()
        .fadeIn(duration: Motion.slow, curve: Motion.emphasized)
        .moveX(begin: -12, end: 0, curve: Motion.emphasized);
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.dest,
    required this.selected,
    required this.expanded,
    required this.height,
    required this.onTap,
  });
  final _Dest dest;
  final bool selected;
  final bool expanded;
  final double height;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    final color = sel
        ? AppColors.label
        : (_hot ? AppColors.label : AppColors.textDim);
    final item = FocusableActionDetector(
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
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: Motion.fast,
          height: widget.height,
          padding: EdgeInsets.symmetric(
            horizontal: widget.expanded ? Space.x3 : 0,
          ),
          decoration: ShapeDecoration(
            color: _hot && !sel
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.transparent,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
          child: Row(
            mainAxisAlignment: widget.expanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Icon(
                sel ? widget.dest.activeIcon : widget.dest.icon,
                size: 20,
                color: sel ? AppColors.violet : color,
              ),
              if (widget.expanded) ...[
                const SizedBox(width: Space.x3),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.fast,
                    style: AppText.callout.copyWith(
                      color: color,
                      fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                    ),
                    child: Text(widget.dest.label),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return widget.expanded
        ? item
        : Tooltip(
            message: widget.dest.label,
            waitDuration: const Duration(milliseconds: 500),
            child: item,
          );
  }
}

/// Cross-fades and settles the page in when the tab changes, without
/// rebuilding tabs (scroll positions and state survive).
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
    duration: Motion.slow,
    value: 1,
  );
  late final _curve = CurvedAnimation(parent: _c, curve: Motion.emphasized);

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
      opacity: _curve.value,
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - _curve.value)),
        child: child,
      ),
    ),
  );
}

/// Floating material tab bar for phones.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
      child: Glass(
        radius: 30,
        opacity: 0.04,
        child: SizedBox(
          height: 62,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth / _dests.length;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: Motion.slow,
                    curve: Motion.emphasized,
                    left: w * index + 6,
                    top: 6,
                    bottom: 6,
                    width: w - 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < _dests.length; i++)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onTap(i),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  i == index
                                      ? _dests[i].activeIcon
                                      : _dests[i].icon,
                                  size: 22,
                                  color: i == index
                                      ? AppColors.violet
                                      : AppColors.textDim,
                                ),
                                const SizedBox(height: 3),
                                AnimatedDefaultTextStyle(
                                  duration: Motion.fast,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: i == index
                                        ? AppColors.label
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
                ],
              );
            },
          ),
        ),
      ),
    ).animate().fadeIn(duration: Motion.slow).moveY(begin: 16, end: 0);
  }
}
