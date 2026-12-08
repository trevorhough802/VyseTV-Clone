import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import 'library_store.dart';

enum _Sort { recent, title, year }

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  MediaType? _type;
  _Sort _sort = _Sort.recent;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final all = ref.watch(libraryProvider).value ?? const <LibraryEntry>[];
    final entries = all
        .where((e) => _type == null || e.item.type == _type)
        .toList();
    switch (_sort) {
      case _Sort.recent:
        break;
      case _Sort.title:
        entries.sort(
          (a, b) =>
              a.item.title.toLowerCase().compareTo(b.item.title.toLowerCase()),
        );
      case _Sort.year:
        entries.sort((a, b) => (b.item.year ?? 0).compareTo(a.item.year ?? 0));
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      GradientText(
                        'Library',
                        style: t.displaySmall,
                      ).animate().fadeIn(duration: 500.ms).slideX(begin: -0.1),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          transitionBuilder: (c, a) =>
                              ScaleTransition(scale: a, child: c),
                          child: Text(
                            '${all.length}',
                            key: ValueKey(all.length),
                            style: const TextStyle(
                              color: AppColors.textDim,
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ),
                    ],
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
                              ChoiceChip(
                                label: Text(label),
                                selected: _type == type,
                                showCheckmark: false,
                                selectedColor: AppColors.violet,
                                onSelected: (_) => setState(() => _type = type),
                              ),
                          ],
                        ),
                      ),
                      PopupMenuButton<_Sort>(
                        tooltip: 'Sort',
                        initialValue: _sort,
                        onSelected: (s) => setState(() => _sort = s),
                        icon: const Icon(Icons.sort_rounded),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: _Sort.recent,
                            child: Text('Recently added'),
                          ),
                          PopupMenuItem(
                            value: _Sort.title,
                            child: Text('Title'),
                          ),
                          PopupMenuItem(value: _Sort.year, child: Text('Year')),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (entries.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (r) => AppColors.accent.createShader(r),
                        child: const Icon(Icons.bookmarks_rounded, size: 72),
                      )
                      .animate(onPlay: (c) => c.repeat(reverse: true))
                      .scaleXY(
                        begin: 0.95,
                        end: 1.05,
                        duration: 1600.ms,
                        curve: Curves.easeInOut,
                      ),
                  const SizedBox(height: 16),
                  const Text(
                    'Your library is empty.\nSave movies and shows to find them here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textDim, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  GlowButton(
                    label: 'Discover something',
                    icon: Icons.explore_rounded,
                    onPressed: () => context.go('/discover'),
                  ),
                ],
              ).animate().fadeIn(duration: 500.ms),
            ),
          )
        else
          PosterGrid(items: [for (final e in entries) e.item]),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}
