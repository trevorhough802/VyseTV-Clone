import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// A horizontal shelf: a title, then items that scroll sideways.
///
/// Drag with a finger, trackpad or the mouse (click and drag), scroll with
/// the wheel, or use the glass chevrons that appear at the edges on hover.
/// The edges fade out so items slide in and out softly instead of being cut.
class Rail extends StatefulWidget {
  const Rail({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.height,
    this.title,
    this.subtitle,
    this.trailing,
    this.spacing = Space.x4,
    this.padding,
    this.controller,
    this.initialScrollOffset = 0,
  });

  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Height of the scrolling area (items plus room for hover lift).
  final double height;
  final double spacing;
  final EdgeInsets? padding;
  final ScrollController? controller;

  /// Where the shelf starts scrolled to when it owns its controller, such
  /// as the next episode to watch. Clamped to the content once laid out.
  final double initialScrollOffset;

  @override
  State<Rail> createState() => _RailState();
}

class _RailState extends State<Rail> {
  late final ScrollController _scroll =
      widget.controller ??
      ScrollController(initialScrollOffset: widget.initialScrollOffset);
  bool _hover = false;
  bool _canBack = false;
  bool _canForward = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A start offset past the end (short shelf, wide window) would
      // leave the items off screen.
      if (mounted && _scroll.hasClients) {
        final p = _scroll.position;
        if (p.pixels > p.maxScrollExtent) _scroll.jumpTo(p.maxScrollExtent);
      }
      _update();
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_update);
    if (widget.controller == null) _scroll.dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    final back = p.pixels > 4;
    final fwd = p.pixels < p.maxScrollExtent - 4;
    if (back != _canBack || fwd != _canForward) {
      setState(() {
        _canBack = back;
        _canForward = fwd;
      });
    }
  }

  void _page(int dir) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final target = (p.pixels + dir * p.viewportDimension * 0.8).clamp(
      0.0,
      p.maxScrollExtent,
    );
    _scroll.animateTo(target, duration: Motion.page, curve: Motion.emphasized);
  }

  @override
  Widget build(BuildContext context) {
    final gutter = context.gutter;
    final pad =
        widget.padding ??
        EdgeInsets.symmetric(horizontal: gutter, vertical: Space.x3);
    final showArrows = context.isWide && _hover;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.title != null)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, Space.x2, gutter, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              flex: 12,
                              child: Semantics(
                                header: true,
                                child: Text(
                                  widget.title!,
                                  style: AppText.title2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: Space.x3),
                            const Expanded(
                              flex: 1,
                              child: ExcludeSemantics(child: TitleRule()),
                            ),
                          ],
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(widget.subtitle!, style: AppText.subhead),
                        ],
                      ],
                    ),
                  ),
                  ?widget.trailing,
                ],
              ),
            ),
          SizedBox(
            height: widget.height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) {
                      // Fade only the edge that has more content behind it.
                      final f = (gutter * 0.75) / r.width;
                      return LinearGradient(
                        colors: [
                          _canBack ? Colors.transparent : Colors.white,
                          Colors.white,
                          Colors.white,
                          _canForward ? Colors.transparent : Colors.white,
                        ],
                        stops: [0, f, 1 - f, 1],
                      ).createShader(r);
                    },
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: (_) {
                        // Sent during layout: update after this frame.
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => _update(),
                        );
                        return false;
                      },
                      child: ListView.separated(
                        controller: _scroll,
                        clipBehavior: Clip.none,
                        padding: pad,
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.itemCount,
                        separatorBuilder: (_, _) =>
                            SizedBox(width: widget.spacing),
                        itemBuilder: widget.itemBuilder,
                      ),
                    ),
                  ),
                ),
                _Chevron(
                  left: true,
                  visible: showArrows && _canBack,
                  onTap: () => _page(-1),
                ),
                _Chevron(
                  left: false,
                  visible: showArrows && _canForward,
                  onTap: () => _page(1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Chevron extends StatefulWidget {
  const _Chevron({
    required this.left,
    required this.visible,
    required this.onTap,
  });
  final bool left;
  final bool visible;
  final VoidCallback onTap;

  @override
  State<_Chevron> createState() => _ChevronState();
}

class _ChevronState extends State<_Chevron> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left ? Space.x3 : null,
      right: widget.left ? null : Space.x3,
      top: 0,
      bottom: 0,
      child: Center(
        // Hidden chevrons are skipped by screen readers as well as pointers.
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: ExcludeSemantics(
            excluding: !widget.visible,
            child: Semantics(
              button: true,
              label: widget.left ? 'Scroll back' : 'Scroll forward',
              onTap: widget.onTap,
              excludeSemantics: true,
              child: AnimatedOpacity(
                opacity: widget.visible ? 1 : 0,
                duration: Motion.base,
                curve: Motion.standard,
                child: AnimatedScale(
                  scale: widget.visible ? (_hot ? 1.08 : 1) : 0.85,
                  duration: Motion.base,
                  curve: Motion.emphasized,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hot = true),
                    onExit: (_) => setState(() => _hot = false),
                    child: GestureDetector(
                      onTap: widget.onTap,
                      child: ClipOval(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(
                                alpha: _hot ? 0.55 : 0.4,
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.8,
                              ),
                            ),
                            child: Icon(
                              widget.left
                                  ? Icons.chevron_left_rounded
                                  : Icons.chevron_right_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hairline that trails off after a row title, with a point of light.
class TitleRule extends StatelessWidget {
  const TitleRule({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: AppColors.ice,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppColors.ice.withValues(alpha: 0.9),
              blurRadius: 8,
            ),
          ],
        ),
      ),
      Expanded(
        child: Container(
          height: 1,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0x668FDBFF), Color(0x14FFFFFF), Color(0x00FFFFFF)],
              stops: [0, 0.35, 1],
            ),
          ),
        ),
      ),
    ],
  );
}
