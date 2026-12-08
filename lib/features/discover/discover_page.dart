import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../metadata/metadata_provider.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';

/// A filter is either one of the built-in catalogs or a genre.
class _Filter {
  const _Filter.kind(this.label, this.kind) : genre = null;
  _Filter.genre(Genre g) : label = g.name, genre = g, kind = null;

  final String label;
  final CatalogKind? kind;
  final Genre? genre;
}

const _kinds = [
  _Filter.kind('Popular', CatalogKind.popular),
  _Filter.kind('Trending', CatalogKind.trending),
  _Filter.kind('Top rated', CatalogKind.topRated),
  _Filter.kind('New', CatalogKind.newReleases),
];

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  final _scroll = ScrollController();
  MediaType _type = MediaType.movie;
  _Filter _filter = _kinds.first;
  final List<MediaItem> _items = [];
  int _page = 0;
  bool _loading = false;
  bool _done = false;
  Object? _error;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 800) _loadMore();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _reset());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _gen++;
      _items.clear();
      _page = 0;
      _done = false;
      _error = null;
      _loading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    final gen = _gen;
    setState(() => _loading = true);
    try {
      final p = ref.read(metadataProvider);
      final next = _page + 1;
      final res = _filter.genre != null
          ? await p.byGenre(_type, _filter.genre!, page: next)
          : await p.catalog(_type, _filter.kind!, page: next);
      if (gen != _gen || !mounted) return;
      final seen = _items.map((e) => e.key).toSet();
      setState(() {
        _page = next;
        _items.addAll(res.where((e) => seen.add(e.key)));
        _done = res.isEmpty || next >= 25;
        _loading = false;
      });
    } catch (e) {
      if (gen != _gen || !mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Re-run when the metadata provider changes (TMDB key added/removed).
    ref.listen(metadataProvider, (_, _) => _reset());
    final genres = ref.watch(genresProvider(_type)).value ?? const [];
    final filters = [..._kinds, for (final g in genres) _Filter.genre(g)];
    final t = Theme.of(context).textTheme;

    return CustomScrollView(
      controller: _scroll,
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
              child: Row(
                children: [
                  Expanded(
                    child: GradientText(
                      'Discover',
                      style: t.displaySmall,
                    ).animate().fadeIn(duration: 500.ms).slideX(begin: -0.1),
                  ),
                  _TypeToggle(
                    value: _type,
                    onChanged: (v) {
                      setState(() {
                        _type = v;
                        _filter = _kinds.first;
                      });
                      _reset();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: context.gutter),
              scrollDirection: Axis.horizontal,
              itemCount: filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = filters[i];
                final sel = f.label == _filter.label;
                return ChoiceChip(
                  label: Text(f.label),
                  selected: sel,
                  showCheckmark: false,
                  selectedColor: AppColors.violet,
                  labelStyle: TextStyle(
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                  ),
                  onSelected: (_) {
                    setState(() => _filter = f);
                    _reset();
                  },
                ).animate().fadeIn(delay: (20 * i.clamp(0, 15)).ms);
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        if (_items.isEmpty && _loading)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: context.gutter),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: context.isCompact ? 130 : 180,
                childAspectRatio: 2 / 3,
                mainAxisSpacing: 18,
                crossAxisSpacing: 16,
              ),
              itemCount: 18,
              itemBuilder: (_, _) => const Skeleton(radius: 16),
            ),
          )
        else if (_items.isEmpty && _error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorView(error: _error!, onRetry: _reset),
          )
        else
          PosterGrid(items: _items),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 120),
            child: Center(
              child: _loading && _items.isNotEmpty
                  ? const CircularProgressIndicator()
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Movies / Series switch with a sliding gradient thumb.
class _TypeToggle extends StatelessWidget {
  const _TypeToggle({required this.value, required this.onChanged});
  final MediaType value;
  final ValueChanged<MediaType> onChanged;

  @override
  Widget build(BuildContext context) {
    const w = 96.0;
    return Glass(
      radius: 99,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        width: w * 2,
        height: 40,
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: value == MediaType.movie
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutBack,
              child: Container(
                width: w,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppColors.accent,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                for (final t in MediaType.values)
                  SizedBox(
                    width: w,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => onChanged(t),
                      child: Center(
                        child: Text(
                          t == MediaType.movie ? 'Movies' : 'Series',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
