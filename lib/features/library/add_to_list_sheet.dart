import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../metadata/models.dart';
import '../../widgets/effects.dart';
import 'lists_store.dart';

const listNameMaxLength = 40;

String titleCount(int n) => '$n title${n == 1 ? '' : 's'}';

/// Ticks [item] in and out of the viewer's lists.
Future<void> showAddToList(BuildContext context, MediaItem item) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => _AddToListSheet(item: item),
    );

class _AddToListSheet extends ConsumerStatefulWidget {
  const _AddToListSheet({required this.item});
  final MediaItem item;

  @override
  ConsumerState<_AddToListSheet> createState() => _AddToListSheetState();
}

class _AddToListSheetState extends ConsumerState<_AddToListSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    if (_name.text.trim().isEmpty) return;
    ref.read(listsStoreProvider).create(_name.text, first: widget.item);
    _name.clear();
  }

  @override
  Widget build(BuildContext context) {
    final lists = ref.watch(listsProvider).value ?? const <MediaList>[];
    final media = MediaQuery.of(context);
    return Padding(
      // Stays above the on-screen keyboard.
      padding: EdgeInsets.fromLTRB(
        Space.x3,
        Space.x3,
        Space.x3,
        Space.x3 + media.viewInsets.bottom + media.padding.bottom,
      ),
      child: Glass(
        radius: Radii.xl,
        opacity: 0.12,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x5,
                  Space.x5,
                  Space.x5,
                  Space.x3,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Add to list', style: AppText.title3),
                    Text(
                      widget.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.subhead,
                    ),
                    const SizedBox(height: Space.x3),
                    TextField(
                      controller: _name,
                      autofocus: lists.isEmpty,
                      maxLength: listNameMaxLength,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'New list',
                        counterText: '',
                        suffixIcon: IconButton(
                          tooltip: 'Create list',
                          onPressed: _create,
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ),
                      onEditingComplete: _create,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: Space.x3),
                  children: [
                    for (final l in lists)
                      CheckboxListTile(
                        value: l.contains(widget.item),
                        title: Text(
                          l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(titleCount(l.items.length)),
                        onChanged: (v) => ref
                            .read(listsStoreProvider)
                            .setContains(l.id, widget.item, v ?? false),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a list name. Null when cancelled or left empty.
Future<String?> askListName(BuildContext context, {String? current}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(current: current),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({this.current});
  final String? current;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.current == null ? 'New list' : 'Rename list'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: listNameMaxLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        hintText: 'Weekend movies',
        counterText: '',
      ),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: Text(widget.current == null ? 'Create' : 'Save'),
      ),
    ],
  );
}
