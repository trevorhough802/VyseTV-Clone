import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../metadata/metadata_repository.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _query = '';
  MediaType? _typeFilter;

  List<String> get _recent =>
      ref.read(sharedPrefsProvider).getStringList('recentSearches') ?? const [];

  void _remember(String q) {
    final list = [q, ..._recent.where((e) => e != q)].take(10).toList();
    ref.read(sharedPrefsProvider).setStringList('recentSearches', list);
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  void _submit(String v) {
    _debounce?.cancel();
    setState(() => _query = v.trim());
    if (v.trim().isNotEmpty) _remember(v.trim());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final results = _query.isEmpty ? null : ref.watch(searchProvider(_query));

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
                8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GradientText(
                    'Search',
                    style: t.displaySmall,
                  ).animate().fadeIn(duration: 500.ms).slideX(begin: -0.1),
                  const SizedBox(height: 18),
                  ListenableBuilder(
                    listenable: _focus,
                    builder: (_, child) => AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          if (_focus.hasFocus)
                            BoxShadow(
                              color: AppColors.violet.withValues(alpha: 0.45),
                              blurRadius: 30,
                            ),
                        ],
                      ),
                      child: child,
                    ),
                    child: Glass(
                      radius: 20,
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: context.isWide,
                        onChanged: _onChanged,
                        onSubmitted: _submit,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(fontSize: 18),
                        decoration: InputDecoration(
                          hintText: 'Movies, shows…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          fillColor: Colors.transparent,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 20,
                          ),
                          suffixIcon: _controller.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _controller.clear();
                                    _submit('');
                                  },
                                ),
                        ),
                      ),
                    ),
                  ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.2),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, type) in [
                        ('All', null),
                        ('Movies', MediaType.movie),
                        ('Series', MediaType.series),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _typeFilter == type,
                          showCheckmark: false,
                          selectedColor: AppColors.violet,
                          onSelected: (_) => setState(() => _typeFilter = type),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (results == null)
          _Recent(
            recent: _recent,
            onTap: (q) {
              _controller.text = q;
              _submit(q);
            },
          )
        else
          ...results.when(
            data: (items) {
              final filtered = _typeFilter == null
                  ? items
                  : items.where((e) => e.type == _typeFilter).toList();
              if (filtered.isEmpty) {
                return [
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Empty(
                      icon: Icons.sentiment_dissatisfied_rounded,
                      text: 'Nothing found. Try another title.',
                    ),
                  ),
                ];
              }
              return [PosterGrid(items: filtered)];
            },
            loading: () => [
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            ],
            error: (e, _) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorView(
                  error: e,
                  onRetry: () => ref.invalidate(searchProvider(_query)),
                ),
              ),
            ],
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent({required this.recent, required this.onTap});
  final List<String> recent;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    if (recent.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: _Empty(
          icon: Icons.travel_explore_rounded,
          text: 'Find any movie or show.\nSources come from TorBox and your addons.',
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter, vertical: 16),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Recent',
              style: TextStyle(
                color: AppColors.textDim,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, q) in recent.indexed)
                  ActionChip(
                    avatar: const Icon(Icons.history_rounded, size: 16),
                    label: Text(q),
                    onPressed: () => onTap(q),
                  ).animate().fadeIn(delay: (40 * i).ms).scale(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => AppColors.accent.createShader(r),
              child: Icon(icon, size: 72),
            )
            .animate(onPlay: (c) => c.repeat(reverse: true))
            .moveY(
              begin: -4,
              end: 4,
              duration: 1800.ms,
              curve: Curves.easeInOut,
            ),
        const SizedBox(height: 16),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textDim, height: 1.5),
        ),
      ],
    ).animate().fadeIn(duration: 500.ms),
  );
}
