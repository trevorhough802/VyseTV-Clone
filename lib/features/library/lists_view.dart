import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import 'add_to_list_sheet.dart';
import 'lists_store.dart';

Future<void> _createList(BuildContext context, WidgetRef ref) async {
  final store = ref.read(listsStoreProvider);
  final name = await askListName(context);
  if (name != null) await store.create(name);
}

/// The Library's Lists section.
class ListsSliver extends ConsumerWidget {
  const ListsSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(listsProvider);
    final lists = data.value;
    if (lists == null) {
      return SliverToBoxAdapter(
        child: data.hasError
            ? ErrorView(
                error: data.error!,
                onRetry: () => ref.invalidate(listsProvider),
              )
            : const SizedBox.shrink(),
      );
    }
    if (lists.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.playlist_add_rounded,
                  size: 52,
                  color: AppColors.textFaint,
                ),
                const SizedBox(height: Space.x4),
                Text(
                  'No lists yet.\nMake one for movie night, a marathon, or '
                  'anything else.',
                  textAlign: TextAlign.center,
                  style: AppText.body.copyWith(color: AppColors.textDim),
                ),
                const SizedBox(height: Space.x4),
                GlowButton(
                  label: 'Create your first list',
                  icon: Icons.add_rounded,
                  onPressed: () => _createList(context, ref),
                ),
              ],
            ),
          ).animate().fadeIn(duration: Motion.slow),
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: context.gutter,
        vertical: Space.x2,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Space.x4),
                child: GlassButton(
                  icon: Icons.add_rounded,
                  label: 'New list',
                  onPressed: () => _createList(context, ref),
                ),
              ),
            ),
          ),
          SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 440,
              mainAxisExtent: 148,
              mainAxisSpacing: Space.x4,
              crossAxisSpacing: Space.x4,
            ),
            itemCount: lists.length,
            itemBuilder: (_, i) =>
                _ListCard(key: ValueKey(lists[i].id), list: lists[i])
                    .animate()
                    .fadeIn(
                      delay: (35 * i.clamp(0, 8)).ms,
                      duration: Motion.slow,
                    )
                    .moveY(begin: 12, end: 0, curve: Motion.emphasized),
          ),
        ],
      ),
    );
  }
}

/// A list as a wide glass card with its first posters fanned out.
class _ListCard extends StatefulWidget {
  const _ListCard({super.key, required this.list});
  final MediaList list;

  @override
  State<_ListCard> createState() => _ListCardState();
}

class _ListCardState extends State<_ListCard> {
  bool _hover = false;
  bool _focus = false;

  void _open() => context.push('/list/${Uri.encodeComponent(widget.list.id)}');

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final hot = _hover || _focus;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => _open(),
        ),
      },
      child: Semantics(
        button: true,
        label:
            '${list.name}, ${titleCount(list.items.length)}'
            '${list.pinned ? ', on Home' : ''}',
        excludeSemantics: true,
        onTap: _open,
        child: GestureDetector(
          onTap: _open,
          child: AnimatedScale(
            scale: hot ? 1.02 : 1,
            duration: Motion.base,
            curve: Motion.emphasized,
            child: Glass(
              opacity: hot ? 0.12 : 0.05,
              rim: hot ? AppColors.focusRim : AppColors.rim,
              glow: hot ? AppColors.ice : null,
              padding: const EdgeInsets.symmetric(horizontal: Space.x5),
              child: Row(
                children: [
                  _PosterFan(list: list, spread: hot),
                  const SizedBox(width: Space.x5),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          list.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.title3,
                        ),
                        const SizedBox(height: Space.x1),
                        Text(
                          titleCount(list.items.length),
                          style: AppText.subhead,
                        ),
                      ],
                    ),
                  ),
                  if (list.pinned)
                    const Icon(
                      Icons.push_pin_rounded,
                      size: 18,
                      color: AppColors.ice,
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

class _PosterFan extends StatelessWidget {
  const _PosterFan({required this.list, required this.spread});
  final MediaList list;
  final bool spread;

  static const _w = 68.0;

  @override
  Widget build(BuildContext context) {
    final items = list.items.take(3).toList();
    return SizedBox(
      width: _w + 26.0 * (items.length - 1).clamp(0, 2),
      height: 116,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (items.isEmpty)
            Container(
              width: _w,
              height: _w * 1.5,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(Radii.sm),
                border: Border.all(color: AppColors.hairline),
              ),
              child: const Icon(
                Icons.movie_outlined,
                color: AppColors.textFaint,
              ),
            ),
          // Last first, so the list's first title sits on top.
          for (var i = items.length - 1; i >= 0; i--)
            AnimatedPositioned(
              duration: Motion.base,
              curve: Motion.emphasized,
              left: i * (spread ? 26.0 : 20.0),
              child: Transform.scale(
                scale: 1 - i * 0.1,
                child: Container(
                  width: _w,
                  height: _w * 1.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    boxShadow: const [
                      BoxShadow(color: Color(0x99000000), blurRadius: 12),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: NetImage(items[i].posterUrl),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Home rows for the lists pinned there. Empty lists wait until they have
/// something to show.
class PinnedListRows extends ConsumerWidget {
  const PinnedListRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(listsProvider).value ?? const <MediaList>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in lists)
          if (l.pinned && l.items.isNotEmpty)
            MediaRow(key: ValueKey(l.id), title: l.name, items: l.items),
      ],
    );
  }
}
