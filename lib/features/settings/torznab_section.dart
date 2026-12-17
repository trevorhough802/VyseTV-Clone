import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import 'settings_widgets.dart';
import '../../sources/torznab.dart';

/// Torznab indexers (Prowlarr or Jackett) searched directly for torrents,
/// which TorBox then turns into streams. Replaces TorBox's own search,
/// which TorBox shut down.
class TorznabSection extends ConsumerStatefulWidget {
  const TorznabSection({super.key});

  @override
  ConsumerState<TorznabSection> createState() => _TorznabSectionState();
}

class _TorznabSectionState extends ConsumerState<TorznabSection> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _key = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  void _add() {
    final url = _url.text.trim();
    final u = Uri.tryParse(url);
    if (u == null || !u.hasScheme || u.host.isEmpty) {
      setState(() => _error = 'Enter the full Torznab URL, with http://');
      return;
    }
    if (ref.read(torznabProvider).any((i) => i.url == url)) {
      setState(() => _error = 'That indexer is already added');
      return;
    }
    final name = _name.text.trim();
    ref
        .read(torznabProvider.notifier)
        .add(
          TorznabIndexer(
            name: name.isEmpty ? u.host : name,
            url: url,
            apiKey: _key.text.trim(),
          ),
        );
    _name.clear();
    _url.clear();
    _key.clear();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(torznabProvider);
    final n = ref.read(torznabProvider.notifier);
    final hasTorbox = ref.watch(settingsProvider).torboxKey.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TorBox shut down its own torrent search, so the app can no longer '
          'search TorBox by itself. Instead, point it at a Torznab indexer '
          'such as Prowlarr or Jackett: the app searches it for every title '
          'and TorBox streams the results, no Stremio addon needed.',
          style: TextStyle(color: AppColors.textDim, fontSize: 13),
        ),
        if (!hasTorbox) ...[
          const SizedBox(height: 8),
          const Text(
            'Add your TorBox key above first; indexers only run with it.',
            style: TextStyle(color: Color(0xFFFF9F0A), fontSize: 13),
          ),
        ],
        const SizedBox(height: Space.x4),
        for (final ix in list)
          SettingsTile(
            leading: const Icon(Icons.travel_explore_rounded),
            title: ix.name,
            subtitle: ix.url,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: 'Search ${ix.name}',
                  child: Switch(
                    value: ix.enabled,
                    onChanged: (v) => n.setEnabled(ix, v),
                  ),
                ),
                RowMenu(
                  actions: [
                    (
                      'Remove',
                      Icons.delete_outline_rounded,
                      () {
                        final at = n.remove(ix);
                        if (at >= 0) {
                          showRemovedSnack(
                            context,
                            ix.name,
                            onUndo: () => n.restore(ix, at),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (list.isNotEmpty) const SizedBox(height: Space.x3),
        TextField(
          controller: _url,
          decoration: InputDecoration(
            labelText: 'Torznab URL',
            hintText: 'http://192.168.1.10:9696/1/api',
            errorText: _error,
            prefixIcon: const Icon(Icons.link_rounded),
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: TextField(
                controller: _key,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'API key'),
              ),
            ),
            const SizedBox(width: Space.x3),
            FilledButton(onPressed: _add, child: const Text('Add')),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Prowlarr: Indexers → an indexer → copy its Torznab feed URL, or '
          'use …/{id}/api. Jackett: …/api/v2.0/indexers/all/results/torznab/'
          'api. The API key is on each app\'s settings page. Prowlarr and '
          'Jackett run on your own PC or server.',
          style: TextStyle(color: AppColors.textDim, fontSize: 12),
        ),
      ],
    );
  }
}
