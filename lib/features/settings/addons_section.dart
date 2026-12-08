import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../sources/stremio_addons.dart';
import '../../widgets/media_cards.dart';

/// Install, enable, reorder and remove Stremio-protocol addons.
class AddonsSection extends ConsumerStatefulWidget {
  const AddonsSection({super.key});

  @override
  ConsumerState<AddonsSection> createState() => _AddonsSectionState();
}

class _AddonsSectionState extends ConsumerState<AddonsSection> {
  final _url = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final v = _url.text.trim();
    if (v.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final m = await ref.read(addonsProvider.notifier).install(v);
      if (!mounted) return;
      _url.clear();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Installed ${m.name}')));
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException
              ? e.message
              : 'Could not load that manifest. Check the URL.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final addons = ref.watch(addonsProvider);
    final n = ref.read(addonsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _url,
          onSubmitted: (_) => _install(),
          decoration: InputDecoration(
            labelText: 'Addon manifest URL',
            hintText: 'https://…/manifest.json or stremio://…',
            errorText: _error,
            prefixIcon: const Icon(Icons.extension_rounded),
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
                    tooltip: 'Install',
                    icon: const Icon(Icons.add_circle_rounded),
                    onPressed: _install,
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (addons.isEmpty)
          const Text(
            'No addons installed. Paste any Stremio addon manifest URL to add '
            'its streams to the source list.',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: addons.length,
            onReorderItem: n.reorder,
            itemBuilder: (_, i) {
              final a = addons[i];
              return Padding(
                key: ValueKey(a.transportUrl),
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: a.logo == null
                            ? const ColoredBox(
                                color: AppColors.surfaceHigh,
                                child: Icon(Icons.extension_rounded),
                              )
                            : NetImage(a.logo, fit: BoxFit.contain),
                      ),
                    ),
                    title: Text(
                      a.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      [
                        if (a.version.isNotEmpty) 'v${a.version}',
                        a.hasStreams ? 'streams' : 'no streams',
                        if (a.types.isNotEmpty) a.types.join(', '),
                      ].join('  ·  '),
                      style: const TextStyle(
                        color: AppColors.textDim,
                        fontSize: 12,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: a.enabled,
                          onChanged: (v) => n.setEnabled(a, v),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => n.remove(a),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: const Icon(Icons.drag_indicator_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ).animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.05);
            },
          ),
      ],
    );
  }
}
