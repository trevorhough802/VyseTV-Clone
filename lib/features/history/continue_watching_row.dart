import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../sync/simkl.dart';
import '../../widgets/media_cards.dart';
import '../../widgets/rail.dart';
import '../sources/source_picker.dart';
import 'history_store.dart';
import 'next_up.dart';

/// Landscape cards with progress for unfinished movies and episodes, and
/// the next episode of shows the viewer is part-way through.
/// With Simkl connected this follows the user's Simkl playbacks.
class ContinueWatchingRow extends ConsumerWidget {
  const ContinueWatchingRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueRowProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final simkl = ref.watch(simklConnectedProvider);
    final w = context.isCompact ? 264.0 : 340.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Rail(
        title: 'Continue watching',
        trailing: simkl ? const _SyncedBadge() : null,
        height: w * 9 / 16 + Space.x6,
        itemCount: items.length,
        itemBuilder: (_, i) => ResumeCard(progress: items[i], width: w)
            .animate()
            .fadeIn(
              delay: (50 * i.clamp(0, 8)).ms,
              duration: Motion.slow,
              curve: Motion.emphasized,
            )
            .moveX(begin: 28, end: 0, curve: Motion.emphasized),
      ),
    );
  }
}

class _SyncedBadge extends StatelessWidget {
  const _SyncedBadge();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.sync_rounded, size: 14, color: AppColors.textDim),
      const SizedBox(width: 4),
      Text('Synced with Simkl', style: AppText.footnote),
    ],
  );
}

/// One unfinished title: artwork, a progress capsule and what's next,
/// all inside the card like the TV app's Up Next.
class ResumeCard extends ConsumerStatefulWidget {
  const ResumeCard({super.key, required this.progress, required this.width});
  final WatchProgress progress;
  final double width;

  @override
  ConsumerState<ResumeCard> createState() => _ResumeCardState();
}

class _ResumeCardState extends ConsumerState<ResumeCard> {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;

  /// Lit while the pointer is over the card or it has keyboard focus.
  /// Tracked separately so losing focus doesn't dim a hovered card.
  bool get _hot => _hover || _focus;

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    var item = p.item;
    // Simkl entries carry little artwork: borrow it from full details.
    if (item.backdropUrl == null) {
      final d = ref
          .watch(detailsProvider((type: item.type, id: item.id)))
          .value;
      if (d != null) item = d.item;
    }
    final left = p.duration - p.position;
    final code = p.season != null ? 'S${p.season} E${p.episode}' : null;
    final detail = [
      if (p.isNext) 'Next',
      ?code,
      if (p.episodeTitle != null && !context.isCompact) p.episodeTitle!,
      if (!p.isRemote && left.inMinutes > 0) '${left.inMinutes} min left',
      if (p.isRemote) '${(p.fraction * 100).round()}% watched',
    ].join('  ·  ');
    final radius = BorderRadius.circular(Radii.lg);

    return SizedBox(
      width: widget.width,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        shortcuts: const {
          // The keyboard "menu" key and Shift+F10 open the same menu as a
          // right click or long press.
          SingleActivator(LogicalKeyboardKey.contextMenu): _MenuIntent(),
          SingleActivator(LogicalKeyboardKey.f10, shift: true): _MenuIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => showSourcePicker(context, p.request),
          ),
          _MenuIntent: CallbackAction<_MenuIntent>(
            onInvoke: (_) => _menu(context),
          ),
        },
        child: Semantics(
          button: true,
          label: [item.title, if (detail.isNotEmpty) detail].join(', '),
          hint: p.isNext ? 'Play' : 'Resume',
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Details'): () =>
                context.openTitle(p.item),
            const CustomSemanticsAction(label: 'Remove from Continue watching'):
                _remove,
          },
          excludeSemantics: true,
          onTap: () => showSourcePicker(context, p.request),
          child: GestureDetector(
            onTap: () => showSourcePicker(context, p.request),
            onLongPress: () => _menu(context),
            onSecondaryTap: () => _menu(context),
            onTapDown: (_) => setState(() => _down = true),
            onTapUp: (_) => setState(() => _down = false),
            onTapCancel: () => setState(() => _down = false),
            child: AnimatedScale(
              scale: _down ? 0.97 : (_hot ? 1.035 : 1),
              duration: Motion.base,
              curve: Motion.emphasized,
              child: AnimatedContainer(
                duration: Motion.base,
                curve: Motion.emphasized,
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(borderRadius: radius),
                  shadows: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: _hot ? 0.6 : 0.35),
                      blurRadius: _hot ? 34 : 14,
                      offset: Offset(0, _hot ? 18 : 8),
                    ),
                  ],
                ),
                child: ClipRSuperellipse(
                  borderRadius: radius,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          scale: _hot ? 1.06 : 1,
                          duration: const Duration(milliseconds: 900),
                          curve: Motion.emphasized,
                          child: NetImage(item.backdropUrl ?? item.posterUrl),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x00000000), Color(0xD9000000)],
                              stops: [0.35, 1],
                            ),
                          ),
                        ),
                        // Play glyph on hover.
                        Center(
                          child: AnimatedOpacity(
                            opacity: _hot ? 1 : 0,
                            duration: Motion.base,
                            child: AnimatedScale(
                              scale: _hot ? 1 : 0.8,
                              duration: Motion.base,
                              curve: Motion.emphasized,
                              child: Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: 0.92),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x66000000),
                                      blurRadius: 20,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 34,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: Space.x4,
                          right: Space.x4,
                          bottom: Space.x3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.headline.copyWith(fontSize: 16),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.footnote.copyWith(
                                  color: const Color(0xCCFFFFFF),
                                ),
                              ),
                              if (!p.isNext) ...[
                                const SizedBox(height: Space.x2),
                                _Progress(value: p.fraction),
                              ],
                            ],
                          ),
                        ),
                        // Hairline edge.
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: RoundedSuperellipseBorder(
                                borderRadius: radius,
                                side: BorderSide(
                                  color: Colors.white.withValues(
                                    alpha: _hot ? 0.24 : 0.08,
                                  ),
                                  width: 0.8,
                                ),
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
        ),
      ),
    );
  }

  /// Removes the title locally and from Simkl. Everything needed from
  /// `ref` is read up front: once the local entry is gone the row rebuilds
  /// without this card, and Riverpod throws on `ref` after dispose.
  Future<void> _remove() async {
    final p = widget.progress;
    if (p.isNext) {
      ref.read(nextUpHiddenProvider.notifier).hide(p.key);
      return;
    }
    final history = ref.read(historyStoreProvider);
    final simkl = p.remoteId != null ? ref.read(simklProvider.notifier) : null;
    final container = ProviderScope.containerOf(context, listen: false);
    await history.removeShow(p.item);
    if (simkl != null) {
      await simkl.deletePlayback(p.remoteId!);
      container.invalidate(simklPlaybackProvider);
    }
  }

  void _menu(BuildContext context) {
    final p = widget.progress;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Details'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.openTitle(p.item);
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline_rounded),
              title: const Text('Remove from Continue watching'),
              onTap: () {
                Navigator.of(ctx).pop();
                _remove();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuIntent extends Intent {
  const _MenuIntent();
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 4,
    child: LayoutBuilder(
      builder: (_, c) => Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Container(
            width: c.maxWidth * value.clamp(0.02, 1.0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    ),
  );
}
