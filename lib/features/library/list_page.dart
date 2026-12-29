import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart' show compareTitles;
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import 'add_to_list_sheet.dart';
import 'lists_store.dart';

enum _Sort {
  mine('My order', Icons.format_list_numbered_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded),
  newest('Newest release', Icons.new_releases_rounded),
  oldest('Oldest release', Icons.history_rounded),
  rating('Highest rated', Icons.star_rounded);

  const _Sort(this.label, this.icon);
  final String label;
  final IconData icon;

  List<MediaItem> apply(List<MediaItem> items) => switch (this) {
    mine => items,
    title => [...items]..sort(compareTitles),
    newest => [...items]..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0)),
    oldest => [
      ...items,
    ]..sort((a, b) => (a.year ?? 9999).compareTo(b.year ?? 9999)),
    rating => [
      ...items,
    ]..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0)),
  };
}

enum _Action { pin, edit, rename, delete }

/// One of the viewer's lists: its posters, sorting, and an edit mode for
/// ordering and removing titles.
class ListPage extends ConsumerStatefulWidget {
  const ListPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ListPage> createState() => _ListPageState();
}

class _ListPageState extends ConsumerState<ListPage> {
  _Sort _sort = _Sort.mine;
  bool _editing = false;

  Future<void> _run(_Action action, MediaList list) async {
    final store = ref.read(listsStoreProvider);
    switch (action) {
      case _Action.pin:
        await store.setPinned(list.id, !list.pinned);
      case _Action.edit:
        setState(() => _editing = true);
      case _Action.rename:
        final name = await askListName(context, current: list.name);
        if (name != null) await store.rename(list.id, name);
      case _Action.delete:
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).pop();
        await store.delete(list.id);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Deleted ${list.name}'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => store.save(list),
              ),
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lists = ref.watch(listsProvider);
    final list = lists.value?.where((l) => l.id == widget.id).firstOrNull;
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    final editing = _editing && list != null && list.items.isNotEmpty;
    return PopScope(
      // Back leaves edit mode first.
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _editing = false);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(child: AmbientBackground(animate: !reduceMotion)),
            if (list != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 420,
                child: _Mosaic(items: list.items),
              ),
            if (list != null)
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _header(context, list, editing)),
                  if (list.items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(Space.x6),
                          child: Text(
                            'Nothing here yet.\nLong-press or right-click any '
                            'poster, or use Add to list on its page.',
                            textAlign: TextAlign.center,
                            style: AppText.body.copyWith(
                              color: AppColors.textDim,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (editing)
                    _EditSliver(list: list)
                  else
                    PosterGrid(items: _sort.apply(list.items)),
                  const SliverToBoxAdapter(child: SizedBox(height: 80)),
                ],
              )
            else if (lists.hasValue || lists.hasError)
              const Center(
                child: Text('This list is gone.', style: AppText.subhead),
              ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + Space.x4,
              left: context.gutter - Space.x2,
              child: GlassButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, MediaList list, bool editing) =>
      SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            context.gutter,
            84,
            context.gutter,
            Space.x5,
          ),
          child: PageHeader(
            title: list.name,
            subtitle: [
              titleCount(list.items.length),
              if (list.pinned) 'On Home',
            ].join('  ·  '),
            trailing: editing
                ? GlowButton(
                    label: 'Done',
                    icon: Icons.check_rounded,
                    onPressed: () => setState(() => _editing = false),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (list.items.length > 1)
                        SortMenu<_Sort>(
                          value: _sort,
                          options: _Sort.values,
                          labelOf: (s) => s.label,
                          iconOf: (s) => s.icon,
                          onChanged: (s) => setState(() => _sort = s),
                        ),
                      PopupMenuButton<_Action>(
                        tooltip: 'List options',
                        icon: const Icon(Icons.more_horiz_rounded),
                        position: PopupMenuPosition.under,
                        onSelected: (a) => _run(a, list),
                        itemBuilder: (_) => [
                          for (final (action, icon, label) in [
                            (
                              _Action.pin,
                              list.pinned
                                  ? Icons.push_pin_rounded
                                  : Icons.push_pin_outlined,
                              list.pinned ? 'Remove from Home' : 'Show on Home',
                            ),
                            if (list.items.isNotEmpty)
                              (
                                _Action.edit,
                                Icons.reorder_rounded,
                                'Reorder and remove',
                              ),
                            (_Action.rename, Icons.edit_rounded, 'Rename'),
                            (
                              _Action.delete,
                              Icons.delete_outline_rounded,
                              'Delete list',
                            ),
                          ])
                            PopupMenuItem(
                              value: action,
                              height: 42,
                              child: Row(
                                children: [
                                  Icon(
                                    icon,
                                    size: 18,
                                    color: AppColors.textDim,
                                  ),
                                  const SizedBox(width: Space.x3),
                                  Flexible(
                                    child: Text(label, style: AppText.callout),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      );
}

/// Rows that can be dragged by the handle, or moved with buttons where
/// dragging is awkward (remotes, screen readers).
class _EditSliver extends ConsumerStatefulWidget {
  const _EditSliver({required this.list});
  final MediaList list;

  @override
  ConsumerState<_EditSliver> createState() => _EditSliverState();
}

class _EditSliverState extends ConsumerState<_EditSliver> {
  /// Shown at once; the store catches up a moment later.
  late List<MediaItem> _items = widget.list.items;

  @override
  void didUpdateWidget(_EditSliver old) {
    super.didUpdateWidget(old);
    if (old.list != widget.list) _items = widget.list.items;
  }

  void _move(int from, int to) {
    if (to < 0 || to >= _items.length || from == to) return;
    final item = _items[from];
    setState(() {
      _items = [..._items]
        ..removeAt(from)
        ..insert(to, item);
    });
    ref.read(listsStoreProvider).move(widget.list.id, item, to);
  }

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: context.gutter),
    sliver: SliverReorderableList(
      itemCount: _items.length,
      onReorderItem: _move,
      itemBuilder: (context, i) {
        final item = _items[i];
        return Material(
          key: ValueKey(item.key),
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.x1),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        0,
                        Space.x3,
                        Space.x3,
                        Space.x3,
                      ),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        color: AppColors.textDim,
                      ),
                    ),
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.sm),
                  child: SizedBox(
                    width: 44,
                    height: 66,
                    child: NetImage(item.posterUrl),
                  ),
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.headline,
                      ),
                      Text(
                        [
                          item.type.label,
                          if (item.year != null) '${item.year}',
                        ].join('  ·  '),
                        style: AppText.footnote,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Move ${item.title} up',
                  onPressed: i == 0 ? null : () => _move(i, i - 1),
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                IconButton(
                  tooltip: 'Move ${item.title} down',
                  onPressed: i == _items.length - 1
                      ? null
                      : () => _move(i, i + 1),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
                IconButton(
                  tooltip: 'Remove ${item.title}',
                  onPressed: () => ref
                      .read(listsStoreProvider)
                      .setContains(widget.list.id, item, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The list's posters side by side, blurred into a wash of their colours.
class _Mosaic extends StatelessWidget {
  const _Mosaic({required this.items});
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    final posters = [
      for (final i in items)
        if (i.posterUrl != null) i.posterUrl!,
    ].take(5).toList();
    if (posters.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x8C000000), Color(0x00000000)],
          ).createShader(r),
          // The blur spreads past its box, where the fade doesn't reach.
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 40,
                sigmaY: 40,
                tileMode: TileMode.clamp,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in posters) Expanded(child: NetImage(p)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
