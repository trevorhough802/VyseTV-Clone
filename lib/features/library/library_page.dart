import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart' show compareTitles;
import '../../metadata/models.dart';
import '../../widgets/controls.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import 'coming_up.dart';
import 'library_store.dart';
import 'lists_view.dart';

enum _View { titles, lists, comingUp }

enum _Sort {
  recent('Recently added', Icons.schedule_rounded),
  oldestAdded('First added', Icons.history_toggle_off_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded),
  newest('Newest release', Icons.new_releases_rounded),
  oldest('Oldest release', Icons.history_rounded),
  rating('Highest rated', Icons.star_rounded);

  const _Sort(this.label, this.icon);
  final String label;
  final IconData icon;
}

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  MediaType? _type;
  _Sort _sort = _Sort.recent;
  _View _view = _View.titles;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(libraryProvider).value ?? const <LibraryEntry>[];
    final entries = all
        .where((e) => _type == null || e.item.type == _type)
        .toList();
    switch (_sort) {
      case _Sort.recent:
        break;
      case _Sort.oldestAdded:
        entries.setAll(0, entries.reversed.toList());
      case _Sort.title:
        entries.sort((a, b) => compareTitles(a.item, b.item));
      case _Sort.newest:
        entries.sort((a, b) => (b.item.year ?? 0).compareTo(a.item.year ?? 0));
      case _Sort.oldest:
        entries.sort(
          (a, b) => (a.item.year ?? 9999).compareTo(b.item.year ?? 9999),
        );
      case _Sort.rating:
        entries.sort(
          (a, b) => (b.item.rating ?? 0).compareTo(a.item.rating ?? 0),
        );
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                context.gutter,
                28,
                context.gutter,
                12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageHeader(
                    title: 'Library',
                    subtitle: all.isEmpty
                        ? null
                        : '${all.length} saved title${all.length == 1 ? '' : 's'}',
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (label, type) in [
                              ('All', null),
                              ('Movies', MediaType.movie),
                              ('Series', MediaType.series),
                            ])
                              Pill(
                                label: label,
                                selected:
                                    _view == _View.titles && _type == type,
                                onTap: () => setState(() {
                                  _type = type;
                                  _view = _View.titles;
                                }),
                              ),
                            for (final (label, view) in [
                              ('Lists', _View.lists),
                              ('Coming up', _View.comingUp),
                            ])
                              Pill(
                                label: label,
                                selected: _view == view,
                                onTap: () => setState(() => _view = view),
                              ),
                          ],
                        ),
                      ),
                      if (_view == _View.titles)
                        SortMenu<_Sort>(
                          value: _sort,
                          options: _Sort.values,
                          labelOf: (s) => s.label,
                          iconOf: (s) => s.icon,
                          onChanged: (s) => setState(() => _sort = s),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_view == _View.comingUp)
          const ComingUpSliver()
        else if (_view == _View.lists)
          const ListsSliver()
        else if (entries.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyLibrary(
              // Saved titles exist, just none of this type.
              filteredType: all.isEmpty ? null : _type,
              onShowAll: () => setState(() => _type = null),
            ),
          )
        else
          PosterGrid(items: [for (final e in entries) e.item]),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

/// The empty Library, or an empty Movies / Series filter of a library
/// that has other things saved.
class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary({required this.filteredType, required this.onShowAll});

  final MediaType? filteredType;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = ref.watch(settingsProvider.select((s) => s.reduceMotion));
    final filtered = filteredType != null;
    final kind = filteredType == MediaType.movie ? 'movies' : 'series';
    Widget icon = Icon(
      filtered
          ? (filteredType == MediaType.movie
                ? Icons.movie_outlined
                : Icons.tv_rounded)
          : Icons.video_library_outlined,
      size: 52,
      color: AppColors.textFaint,
    );
    if (!still) {
      icon = icon
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(
            begin: 0.95,
            end: 1.05,
            duration: 1600.ms,
            curve: Curves.easeInOut,
          );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: icon),
            const SizedBox(height: 16),
            Text(
              filtered
                  ? 'No $kind saved yet.\nEverything else you saved is under All.'
                  : 'Your library is empty.\nSave movies and shows to find them here.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textDim, height: 1.5),
            ),
            const SizedBox(height: 16),
            if (filtered)
              GlowButton(
                label: 'Show all',
                icon: Icons.grid_view_rounded,
                onPressed: onShowAll,
              )
            else
              GlowButton(
                label: 'Discover something',
                icon: Icons.explore_rounded,
                onPressed: () => context.go('/discover'),
              ),
          ],
        ),
      ).animate().fadeIn(duration: 500.ms),
    );
  }
}
