import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import '../history/continue_watching_row.dart';
import '../library/library_store.dart';
import 'hero_carousel.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);

  static const _rows = <(String, MediaType, CatalogKind)>[
    ('Trending movies', MediaType.movie, CatalogKind.trending),
    ('Trending series', MediaType.series, CatalogKind.trending),
    ('Popular movies', MediaType.movie, CatalogKind.popular),
    ('Popular series', MediaType.series, CatalogKind.popular),
    ('New releases', MediaType.movie, CatalogKind.newReleases),
    ('Top rated movies', MediaType.movie, CatalogKind.topRated),
    ('Top rated series', MediaType.series, CatalogKind.topRated),
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(heroItemsProvider);
    ref.invalidate(catalogProvider);
    await ref
        .read(heroItemsProvider.future)
        .catchError((_) => <MediaDetails>[]);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final heroH = (size.height * (context.isCompact ? 0.68 : 0.82)).clamp(
      420.0,
      880.0,
    );
    final hero = ref.watch(heroItemsProvider);
    final library = ref.watch(libraryProvider).value ?? const [];
    final hasTmdb = ref.watch(settingsProvider.select((s) => s.hasTmdb));

    return RefreshIndicator(
      onRefresh: _refresh,
      edgeOffset: 40,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: hero.when(
              data: (items) => items.isEmpty
                  ? SizedBox(height: heroH * 0.4)
                  : HeroCarousel(
                      items: items,
                      height: heroH,
                      scrollOffset: _offset,
                    ),
              loading: () => HeroSkeleton(height: heroH),
              error: (e, _) => SizedBox(
                height: heroH * 0.6,
                child: ErrorView(
                  error: e,
                  onRetry: () => ref.invalidate(heroItemsProvider),
                ),
              ),
            ),
          ),
          if (!hasTmdb) SliverToBoxAdapter(child: const _TmdbBanner()),
          const SliverToBoxAdapter(child: ContinueWatchingRow()),
          if (library.isNotEmpty)
            SliverToBoxAdapter(
              child: MediaRow(
                title: 'In your library',
                items: [for (final e in library.take(20)) e.item],
              ),
            ),
          for (final (title, type, kind) in _rows)
            SliverToBoxAdapter(
              child: _CatalogRow(title: title, type: type, kind: kind),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

class _CatalogRow extends ConsumerWidget {
  const _CatalogRow({
    required this.title,
    required this.type,
    required this.kind,
  });

  final String title;
  final MediaType type;
  final CatalogKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(catalogProvider((type: type, kind: kind, page: 1)));
    return MediaRow(
      title: title,
      items: data.value ?? const [],
      loading: data.isLoading && !data.hasValue,
      error: data.hasError && !data.hasValue ? data.error : null,
    );
  }
}

class _TmdbBanner extends StatelessWidget {
  const _TmdbBanner();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.gutter, 4, context.gutter, 20),
    child: Glass(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome_rounded, color: AppColors.violet),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Running on Cinemeta. Add a free TMDB key in Settings for '
              'cast photos, person pages, logos and better trailers.',
            ),
          ),
          TextButton(
            onPressed: () => context.go('/settings'),
            child: const Text('Add key'),
          ),
        ],
      ),
    ),
  ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.2);
}
