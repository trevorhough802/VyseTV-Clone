import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/profiles.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../sync/simkl.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/update_banner.dart';
import '../profiles/profile_picker_page.dart';
import '../search/search_page.dart';

/// Branch indexes, matching the router's order.
abstract final class Tabs {
  static const home = 0;
  static const discover = 1;
  static const search = 2;
  static const library = 3;
  static const settings = 4;
}

class _Dest {
  const _Dest(this.index, this.label, this.icon, this.activeIcon);
  final int index;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

const _home = _Dest(Tabs.home, 'Home', Icons.home_outlined, Icons.home_rounded);
const _discover = _Dest(
  Tabs.discover,
  'Discover',
  Icons.explore_outlined,
  Icons.explore_rounded,
);
const _search = _Dest(
  Tabs.search,
  'Search',
  Icons.search_rounded,
  Icons.search_rounded,
);
const _library = _Dest(
  Tabs.library,
  'Library',
  Icons.video_library_outlined,
  Icons.video_library_rounded,
);
const _settings = _Dest(
  Tabs.settings,
  'Settings',
  Icons.settings_outlined,
  Icons.settings_rounded,
);

/// Height of the desktop toolbar, which floats over page content.
const toolbarHeight = 76.0;

/// Kept for pages that used to inset for the sidebar; the toolbar now
/// floats on top, so there is no side inset.
double sidebarWidth(BuildContext context) => 0;

/// The app frame. On wide screens: a floating glass toolbar with the
/// wordmark, a segmented tab control in the middle and an always-there
/// search field, so search is one click (or ⌘/Ctrl+K) from every page.
/// The bar is clear over the hero and turns to frosted glass once you
/// scroll. On phones: a floating tab bar at the bottom.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _scrolled = ValueNotifier(false);
  final _searchFocus = FocusNode(debugLabel: 'toolbar search');

  void _go(int i) =>
      widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex);

  @override
  void initState() {
    super.initState();
    // With more than one profile, ask who's watching once per launch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(profileChosenProvider)) return;
      ref.read(profileChosenProvider.notifier).set();
      if (ref.read(profilesProvider).hasMany) {
        context.push('/profiles?launch=1');
      }
    });
  }

  @override
  void didUpdateWidget(AppShell old) {
    super.didUpdateWidget(old);
    if (old.shell.currentIndex != widget.shell.currentIndex) {
      _scrolled.value = false;
    }
  }

  @override
  void dispose() {
    _scrolled.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final v = n.metrics.pixels > 24;
      if (v == _scrolled.value) return false;
      // Notifications can arrive mid-layout; apply after the frame.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrolled.value = v;
        });
      } else {
        _scrolled.value = v;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final wide = context.isWide;
    final index = widget.shell.currentIndex;
    final mq = MediaQuery.of(context);

    Widget body = _TabFade(index: index, child: widget.shell);
    if (wide) {
      // Pages inset their headers by the top padding, so the toolbar never
      // covers content; Home's hero deliberately runs underneath it.
      body = MediaQuery(
        data: mq.copyWith(
          padding: mq.padding.copyWith(top: mq.padding.top + toolbarHeight),
        ),
        child: body,
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _focusSearch(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _focusSearch(),
      },
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
            Positioned.fill(
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: body,
              ),
            ),
            Positioned(
              right: Space.x4,
              bottom: wide ? Space.x4 : 100,
              child: const SafeArea(child: UpdateBanner()),
            ),
            if (wide)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _scrolled,
                  builder: (_, scrolled, _) => _Toolbar(
                    index: index,
                    scrolled: scrolled,
                    onTap: _go,
                    searchFocus: _searchFocus,
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : _TabBar(
                index: index,
                onTap: _go,
                onProfiles: () => context.push('/profiles'),
              ),
      ),
    );
  }

  void _focusSearch() {
    if (!context.isWide) return _go(Tabs.search);
    _searchFocus.requestFocus();
  }
}

class _Logo extends StatelessWidget {
  const _Logo({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const LogoGlyph(size: 30),
      if (!compact) ...[
        const SizedBox(width: Space.x3),
        const GradientText(
          'Cinevora',
          style: TextStyle(
            fontFamily: 'InterDisplay',
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
      ],
    ],
  );
}

/// The app mark: an aperture of accent light around a play glyph.
class LogoGlyph extends StatelessWidget {
  const LogoGlyph({super.key, this.size = 30});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const SweepGradient(
        colors: [
          AppColors.ice,
          AppColors.indigo,
          AppColors.orchid,
          AppColors.ice,
        ],
      ),
      boxShadow: [
        BoxShadow(
          color: AppColors.indigo.withValues(alpha: 0.6),
          blurRadius: size * 0.6,
        ),
      ],
    ),
    padding: EdgeInsets.all(size * 0.09),
    child: Container(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(-0.3, -0.4),
          colors: [Color(0xFF2A2F45), Color(0xFF07080D)],
        ),
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        size: size * 0.6,
        color: Colors.white,
        shadows: const [Shadow(color: AppColors.ice, blurRadius: 10)],
      ),
    ),
  );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.index,
    required this.scrolled,
    required this.onTap,
    required this.searchFocus,
  });

  final int index;
  final bool scrolled;
  final ValueChanged<int> onTap;
  final FocusNode searchFocus;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final gutter = context.gutter;
    // A floating command bar: one frosted capsule holding the mark, the
    // tabs and search, hovering above every page.
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(
        gutter - Space.x3,
        top + 12,
        gutter - Space.x3,
        8,
      ),
      child: AnimatedContainer(
        duration: Motion.slow,
        curve: Motion.standard,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.pill),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: scrolled ? 0.45 : 0.2),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: AppColors.indigo.withValues(alpha: scrolled ? 0.18 : 0.08),
              blurRadius: 40,
              spreadRadius: -8,
            ),
          ],
        ),
        child: Glass(
          radius: Radii.pill,
          opacity: scrolled ? 0.07 : 0.04,
          blur: 34,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 13),
                      child: Pressable(
                        semanticLabel: 'Cinevora, go to Home',
                        hotScale: 1.03,
                        onTap: () => onTap(Tabs.home),
                        builder: (_, _) =>
                            _Logo(compact: !context.isExpandedNav),
                      ),
                    ),
                  ),
                ),
                _Segmented(
                  dests: const [_home, _discover, _library],
                  index: index,
                  onTap: onTap,
                ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: _ToolbarSearch(
                          focus: searchFocus,
                          onOpen: () => onTap(Tabs.search),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      _RoundButton(
                        icon: index == Tabs.settings
                            ? Icons.settings_rounded
                            : Icons.settings_outlined,
                        selected: index == Tabs.settings,
                        tooltip: 'Settings',
                        onTap: () => onTap(Tabs.settings),
                      ),
                      const _ProfileChip(),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Stack(
          children: [
            // Soft shade so the bar reads over bright artwork.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: scrolled ? 0.0 : 1,
                  duration: Motion.slow,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x80000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            bar,
          ],
        )
        .animate()
        .fadeIn(duration: Motion.slow)
        .moveY(begin: -12, end: 0, curve: Motion.emphasized);
  }
}

/// Glass capsule with a white selection pill that glides between tabs.
class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.dests,
    required this.index,
    required this.onTap,
  });

  final List<_Dest> dests;
  final int index;
  final ValueChanged<int> onTap;

  static const _itemW = 104.0;
  static const _h = 38.0;

  @override
  Widget build(BuildContext context) {
    final sel = dests.indexWhere((d) => d.index == index);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: SizedBox(
          width: _itemW * dests.length,
          height: _h,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: Motion.slow,
                curve: Motion.emphasized,
                left: _itemW * (sel < 0 ? 0 : sel),
                top: 0,
                bottom: 0,
                width: _itemW,
                child: AnimatedOpacity(
                  opacity: sel < 0 ? 0 : 1,
                  duration: Motion.base,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.white, Color(0xFFE3E7F2)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ice.withValues(alpha: 0.45),
                          blurRadius: 18,
                          spreadRadius: -3,
                        ),
                        BoxShadow(
                          color: AppColors.indigo.withValues(alpha: 0.35),
                          blurRadius: 30,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final d in dests)
                    _SegmentItem(
                      dest: d,
                      width: _itemW,
                      selected: d.index == index,
                      onTap: () => onTap(d.index),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentItem extends StatefulWidget {
  const _SegmentItem({
    required this.dest,
    required this.width,
    required this.selected,
    required this.onTap,
  });
  final _Dest dest;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentItem> createState() => _SegmentItemState();
}

class _SegmentItemState extends State<_SegmentItem> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.width,
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: Motion.base,
              curve: Motion.standard,
              style: AppText.callout.copyWith(
                fontWeight: FontWeight.w600,
                color: sel
                    ? Colors.black
                    : (_hot ? AppColors.label : const Color(0xD9FFFFFF)),
              ),
              child: Text(widget.dest.label),
            ),
          ),
        ),
      ),
    );
  }
}

/// Search capsule in the toolbar. Typing searches live on the Search tab.
class _ToolbarSearch extends ConsumerStatefulWidget {
  const _ToolbarSearch({required this.focus, required this.onOpen});
  final FocusNode focus;
  final VoidCallback onOpen;

  @override
  ConsumerState<_ToolbarSearch> createState() => _ToolbarSearchState();
}

class _ToolbarSearchState extends ConsumerState<_ToolbarSearch> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = ref.read(searchQueryProvider);
    widget.focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.focus.removeListener(_onFocus);
    _controller.dispose();
    super.dispose();
  }

  void _changed(String v) {
    ref.read(searchQueryProvider.notifier).set(v);
    if (v.trim().isNotEmpty) widget.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    // Follow changes made on the Search page (recent searches, clear).
    ref.listen(searchQueryProvider, (_, q) {
      if (q != _controller.text) _controller.text = q;
    });
    final focused = widget.focus.hasFocus;
    return AnimatedContainer(
      duration: Motion.slow,
      curve: Motion.emphasized,
      width: focused ? 340 : (context.isExpandedNav ? 280 : 200),
      height: 42,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: focused ? 0.4 : 0.28),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: focused
              ? AppColors.ice.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.ice.withValues(alpha: focused ? 0.3 : 0),
            blurRadius: 20,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            const SizedBox(width: Space.x4),
            const Icon(
              Icons.search_rounded,
              size: 20,
              color: AppColors.textDim,
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: widget.focus,
                onChanged: _changed,
                onSubmitted: (v) {
                  _changed(v);
                  ref.read(searchQueryProvider.notifier).remember(v);
                },
                onTap: () {
                  if (_controller.text.isNotEmpty) widget.onOpen();
                },
                textInputAction: TextInputAction.search,
                style: AppText.callout,
                cursorColor: AppColors.label,
                decoration: const InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  hintText: 'Search movies and shows',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            if (_controller.text.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: () {
                  _controller.clear();
                  ref.read(searchQueryProvider.notifier).set('');
                },
                icon: const Icon(Icons.close_rounded),
              )
            else if (!focused && context.isExpandedNav)
              Padding(
                padding: const EdgeInsets.only(right: Space.x4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.separator),
                  ),
                  child: Text('Ctrl K', style: AppText.footnote),
                ),
              )
            else
              const SizedBox(width: Space.x4),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatefulWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.selected = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool selected;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tooltip,
    waitDuration: const Duration(milliseconds: 500),
    // Focusable so Tab, arrow keys and a TV remote can reach Settings like
    // the other toolbar items; focus lights it up the same as hover.
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.selected
                ? Colors.white
                : (_hot
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.28)),
            border: Border.all(
              color: _hot && !widget.selected
                  ? AppColors.ice.withValues(alpha: 0.6)
                  : Colors.white.withValues(alpha: 0.06),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.ice.withValues(
                  alpha: widget.selected || _hot ? 0.4 : 0,
                ),
                blurRadius: 18,
                spreadRadius: -3,
              ),
            ],
          ),
          child: Icon(
            widget.icon,
            size: 20,
            color: widget.selected ? Colors.black : AppColors.label,
          ),
        ),
      ),
    ),
  );
}

/// The current profile's avatar. Opens "Who's watching?" to switch or
/// manage profiles; a small dot shows when the profile syncs with Simkl.
class _ProfileChip extends ConsumerStatefulWidget {
  const _ProfileChip();

  @override
  ConsumerState<_ProfileChip> createState() => _ProfileChipState();
}

class _ProfileChipState extends ConsumerState<_ProfileChip> {
  // Hover and keyboard focus are tracked apart, so moving the mouse off
  // a focused item doesn't drop its highlight.
  bool _hover = false;
  bool _focus = false;
  bool get _hot => _hover || _focus;

  void _open() => context.push('/profiles');

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final simkl = ref.watch(simklProvider);
    final tip = simkl == null
        ? 'Profile: ${profile.name}'
        : 'Profile: ${profile.name} \u00b7 synced with Simkl as '
              '${simkl.user ?? 'Simkl'}';
    return Padding(
      padding: const EdgeInsets.only(left: Space.x2),
      child: Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 500),
        child: Semantics(
          button: true,
          label: 'Switch profile, current ${profile.name}',
          excludeSemantics: true,
          child: FocusableActionDetector(
            mouseCursor: SystemMouseCursors.click,
            onShowHoverHighlight: (v) => setState(() => _hover = v),
            onShowFocusHighlight: (v) => setState(() => _focus = v),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => _open(),
              ),
            },
            child: GestureDetector(
              onTap: _open,
              child: AnimatedScale(
                scale: _hot ? 1.06 : 1,
                duration: Motion.fast,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ProfileAvatar(
                      profile: profile,
                      size: 42,
                      glow: _hot ? 0.8 : 0,
                    ),
                    if (simkl != null)
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.green,
                            border: Border.all(
                              color: AppColors.background,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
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
      child: Transform.scale(scale: 0.985 + 0.015 * _curve.value, child: child),
    ),
  );
}

/// Floating glass tab bar for phones.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.onTap,
    required this.onProfiles,
  });
  final int index;
  final ValueChanged<int> onTap;

  /// Long-pressing Settings opens "Who's watching?", like holding the
  /// profile tab in other TV apps.
  final VoidCallback onProfiles;

  static const _dests = [_home, _discover, _search, _library, _settings];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
      child: Glass(
        radius: 32,
        opacity: 0.06,
        child: SizedBox(
          height: 64,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth / _dests.length;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: Motion.slow,
                    curve: Motion.emphasized,
                    left: w * index + 5,
                    top: 5,
                    bottom: 5,
                    width: w - 10,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(27),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.indigo.withValues(
                                    alpha: 0.35,
                                  ),
                                  blurRadius: 20,
                                  spreadRadius: -6,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // A filament of light under the active tab.
                        Positioned(
                          left: (w - 10) * 0.3,
                          right: (w - 10) * 0.3,
                          bottom: 3,
                          child: const AccentLine(height: 2.5),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      for (final d in _dests)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: d.index == index,
                            excludeSemantics: true,
                            label: d.label,
                            onTap: () => onTap(d.index),
                            onLongPress: d.index == Tabs.settings
                                ? onProfiles
                                : null,
                            hint: d.index == Tabs.settings
                                ? 'Long press to switch profile'
                                : null,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onTap(d.index),
                              onLongPress: d.index == Tabs.settings
                                  ? onProfiles
                                  : null,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedScale(
                                    scale: d.index == index ? 1.08 : 1,
                                    duration: Motion.base,
                                    curve: Motion.emphasized,
                                    child: Icon(
                                      d.index == index ? d.activeIcon : d.icon,
                                      size: 23,
                                      color: d.index == index
                                          ? AppColors.label
                                          : AppColors.textDim,
                                      shadows: d.index == index
                                          ? const [
                                              Shadow(
                                                color: AppColors.ice,
                                                blurRadius: 14,
                                              ),
                                            ]
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    d.label,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: d.index == index
                                          ? AppColors.label
                                          : AppColors.textDim,
                                    ),
                                  ),
                                ],
                              ),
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
