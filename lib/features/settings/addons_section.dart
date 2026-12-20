import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../sources/stremio_addons.dart';
import '../../widgets/effects.dart';
import '../../widgets/media_cards.dart';
import 'settings_widgets.dart';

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
    // Enter can still submit while the spinner shows; one fetch at a time.
    if (v.isEmpty || _busy) return;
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

  Future<void> _remove(AddonManifest a) async {
    final n = ref.read(addonsProvider.notifier);
    final at = await n.remove(a);
    if (!mounted || at < 0) return;
    showRemovedSnack(context, a.name, onUndo: () => n.restore(a, at));
  }

  @override
  Widget build(BuildContext context) {
    final addons = ref.watch(addonsProvider);
    final n = ref.read(addonsProvider.notifier);
    final compact = context.isCompact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Install an addon',
          footer:
              'Any Stremio addon works: paste its manifest URL. Addons are '
              'asked for streams in the order below.',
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
          ],
        ),
        SettingsGroup(
          title: 'Installed · ${addons.length}',
          footer: addons.length > 1
              ? (compact
                    ? 'Press and hold an addon, then drag, to reorder.'
                    : 'Drag the handle to reorder.')
              : null,
          padded: addons.isEmpty,
          children: [
            if (addons.isEmpty)
              const SettingsNote(
                'No addons installed yet. Paste a manifest URL above to add '
                'its streams to the source list.',
              )
            else
              // Fixed-height rows in a non-scrolling list: the page owns
              // the scrolling, so the list can never grow without bound.
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: addons.length,
                onReorderItem: n.reorder,
                proxyDecorator: (child, _, _) => Material(
                  color: Colors.transparent,
                  child: Glass(
                    radius: Radii.md,
                    glow: AppColors.indigo,
                    child: child,
                  ),
                ),
                itemBuilder: (_, i) {
                  final a = addons[i];
                  final tile = SettingsTile(
                    title: a.name.replaceAll(RegExp(r'\s+'), ' ').trim(),
                    subtitle: [
                      if (a.version.isNotEmpty) 'v${a.version}',
                      a.hasStreams ? 'Streams' : 'No streams',
                      if (a.types.isNotEmpty) a.types.join(', '),
                    ].join('  ·  '),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: a.logo == null
                            ? const ColoredBox(
                                color: AppColors.surfaceHigher,
                                child: Icon(Icons.extension_rounded, size: 20),
                              )
                            : NetImage(a.logo, fit: BoxFit.contain),
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: 'Use ${a.name} for streams',
                          child: Switch(
                            value: a.enabled,
                            onChanged: (v) => n.setEnabled(a, v),
                          ),
                        ),
                        RowMenu(
                          actions: [
                            (
                              'Remove',
                              Icons.delete_outline_rounded,
                              () => _remove(a),
                            ),
                          ],
                        ),
                        if (!compact)
                          ReorderableDragStartListener(
                            index: i,
                            child: const MouseRegion(
                              cursor: SystemMouseCursors.grab,
                              child: Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.drag_indicator_rounded,
                                  color: AppColors.textFaint,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                  return KeyedSubtree(
                    key: ValueKey(a.transportUrl),
                    child: compact
                        ? ReorderableDelayedDragStartListener(
                            index: i,
                            child: tile,
                          )
                        : tile,
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}
