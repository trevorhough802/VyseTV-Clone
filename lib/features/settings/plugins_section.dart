import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'settings_widgets.dart';
import '../../sources/plugins/plugin_repos.dart';
import '../../widgets/media_cards.dart';

/// Add Nuvio/VyseTV-style plugin repositories and pick which providers run.
/// These give direct HTTP streams, so playback works without TorBox.
class PluginsSection extends ConsumerStatefulWidget {
  const PluginsSection({super.key});

  @override
  ConsumerState<PluginsSection> createState() => _PluginsSectionState();
}

class _PluginsSectionState extends ConsumerState<PluginsSection> {
  final _url = TextEditingController();
  bool _busy = false;
  String? _error;
  final _open = <String>{};

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final v = _url.text.trim();
    // Enter can still submit while the spinner shows; one fetch at a time.
    if (v.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(pluginReposProvider.notifier).add(v);
      if (!mounted) return;
      _url.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added ${r.name}: ${r.scrapers.length} providers'),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException
              ? e.message
              : 'Could not load that repository. Check the URL.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(PluginRepo r) async {
    final n = ref.read(pluginReposProvider.notifier);
    final at = await n.remove(r);
    if (!mounted || at < 0) return;
    showRemovedSnack(context, r.name, onUndo: () => n.restore(r, at));
  }

  @override
  Widget build(BuildContext context) {
    final repos = ref.watch(pluginReposProvider);
    final n = ref.read(pluginReposProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _url,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            labelText: 'Plugin repository URL',
            hintText: 'GitHub repo or …/manifest.json',
            errorText: _error,
            prefixIcon: const Icon(Icons.hub_rounded),
            suffixIcon: _busy
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Add',
                    icon: const Icon(Icons.add_circle_rounded),
                    onPressed: _add,
                  ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Fallback HTTP streams that need no debrid account. Works with '
          'repositories made for Nuvio and VyseTV (providers with '
          'getStreams). Cinevora ships none; add repositories you trust.',
          style: TextStyle(color: AppColors.textDim, fontSize: 13),
        ),
        const SizedBox(height: 12),
        for (final (i, r) in repos.indexed)
          Padding(
            key: ValueKey(r.url),
            padding: const EdgeInsets.only(bottom: 8),
            child: _RepoCard(
              repo: r,
              open: _open.contains(r.url),
              onToggleOpen: () => setState(
                () => _open.contains(r.url)
                    ? _open.remove(r.url)
                    : _open.add(r.url),
              ),
              onRefresh: () => n.add(r.url),
              onRemove: () => _remove(r),
              onToggle: (s, v) => n.setScraperEnabled(r, s, v),
            ),
          ).animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.05),
      ],
    );
  }
}

class _RepoCard extends StatelessWidget {
  const _RepoCard({
    required this.repo,
    required this.open,
    required this.onToggleOpen,
    required this.onRefresh,
    required this.onRemove,
    required this.onToggle,
  });

  final PluginRepo repo;
  final bool open;
  final VoidCallback onToggleOpen;
  final VoidCallback onRefresh;
  final VoidCallback onRemove;
  final void Function(PluginScraper, bool) onToggle;

  @override
  Widget build(BuildContext context) {
    final on = repo.scrapers.where(repo.isEnabled).length;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: open ? 0.07 : 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: open
              ? AppColors.violet.withValues(alpha: 0.4)
              : Colors.transparent,
        ),
      ),
      child: Column(
        children: [
          SettingsTile(
            onTap: onToggleOpen,
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: AppColors.accent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.hub_rounded, size: 20),
            ),
            title: repo.name,
            subtitle: [
              if (repo.version != null) 'v${repo.version}',
              '$on of ${repo.scrapers.length} providers on',
            ].join('  ·  '),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                RowMenu(
                  actions: [
                    ('Update', Icons.refresh_rounded, onRefresh),
                    ('Remove', Icons.delete_outline_rounded, onRemove),
                  ],
                ),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: const Icon(Icons.expand_more_rounded),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Column(
                    children: [
                      for (final s in repo.scrapers)
                        SwitchListTile(
                          dense: true,
                          value: repo.isEnabled(s),
                          onChanged: (v) => onToggle(s, v),
                          secondary: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: s.logo == null
                                  ? const Icon(Icons.public_rounded, size: 20)
                                  : NetImage(s.logo, fit: BoxFit.contain),
                            ),
                          ),
                          title: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            [
                              ?s.description,
                              if (s.formats.isNotEmpty) s.formats.join(', '),
                            ].join('  ·  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textDim,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
