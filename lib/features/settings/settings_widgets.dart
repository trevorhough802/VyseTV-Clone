import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../widgets/effects.dart';

/// Rounded, glowing icon tile used for settings categories.
class SettingsIcon extends StatelessWidget {
  const SettingsIcon({
    super.key,
    required this.icon,
    required this.tint,
    this.size = 30,
    this.lit = false,
  });
  final IconData icon;
  final Color tint;
  final double size;
  final bool lit;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Motion.base,
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * 0.3),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(tint, Colors.white, 0.25)!, tint],
      ),
      boxShadow: [
        BoxShadow(
          color: tint.withValues(alpha: lit ? 0.7 : 0.3),
          blurRadius: lit ? 18 : 10,
          spreadRadius: lit ? 0 : -2,
        ),
      ],
    ),
    child: Icon(icon, size: size * 0.58, color: Colors.white),
  );
}

/// An inset group: a small heading, a frosted card holding the rows, and
/// an optional footnote under it (the Settings-app pattern).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    this.title,
    this.footer,
    required this.children,
    this.padded = true,
  });
  final String? title;
  final String? footer;
  final List<Widget> children;

  /// Pads the card's content. Lists of [SettingsTile]s set this false.
  final bool padded;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(left: Space.x1, bottom: Space.x2),
            child: Text(
              title!.toUpperCase(),
              style: AppText.eyebrow.copyWith(letterSpacing: 1.6),
            ),
          ),
        Glass(
          radius: Radii.lg,
          opacity: 0.05,
          blur: 20,
          child: Padding(
            padding: padded
                ? const EdgeInsets.all(Space.x5)
                : const EdgeInsets.symmetric(vertical: Space.x1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x1, 0),
            child: Text(footer!, style: AppText.footnote),
          ),
      ],
    ),
  );
}

/// A settings row that never lets its content get squeezed: the title
/// and subtitle are clamped to fixed line counts and ellipsised, and
/// [trailing] controls keep their natural size.
class SettingsTile extends StatefulWidget {
  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.subtitleLines = 1,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int subtitleLines;

  @override
  State<SettingsTile> createState() => _SettingsTileState();
}

class _SettingsTileState extends State<SettingsTile> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: Space.x3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headline,
                ),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    maxLines: widget.subtitleLines,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote,
                  ),
                ],
              ],
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: Space.x2),
            widget.trailing!,
          ],
        ],
      ),
    );
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hot = true),
      onExit: (_) => setState(() => _hot = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          margin: const EdgeInsets.symmetric(horizontal: Space.x1),
          decoration: BoxDecoration(
            color: Colors.white.withValues(
              alpha: _hot && widget.onTap != null ? 0.05 : 0,
            ),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: row,
        ),
      ),
    );
  }
}

/// Hairline between rows inside a group.
class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key, this.indent = Space.x4});
  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: indent),
    child: const Divider(height: 1, thickness: 0.6),
  );
}

/// A switch row.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SettingsTile(
    title: title,
    subtitle: subtitle,
    subtitleLines: 3,
    onTap: () => onChanged(!value),
    trailing: Switch(value: value, onChanged: onChanged),
  );
}

/// A row that picks one of a few options from a menu.
class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<PopupMenuButtonState<T>>();
    return SettingsTile(
      title: title,
      subtitle: subtitle,
      subtitleLines: 3,
      onTap: () => key.currentState?.showButtonMenu(),
      trailing: PopupMenuButton<T>(
        key: key,
        tooltip: title,
        initialValue: value,
        onSelected: onChanged,
        position: PopupMenuPosition.under,
        itemBuilder: (_) => [
          for (final o in options)
            PopupMenuItem<T>(
              value: o,
              height: 38,
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: o == value
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: AppColors.violet,
                          )
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Text(labelOf(o)),
                ],
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  labelOf(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.subhead.copyWith(color: AppColors.violet),
                ),
              ),
              const Icon(
                Icons.unfold_more_rounded,
                size: 18,
                color: AppColors.textDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Secondary-text paragraph inside a group.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppText.subhead.copyWith(color: color, height: 1.45));
}

/// "⋯" menu for row actions, so rows stay compact on phones.
/// Confirms a removal with an Undo action, so a mis-tap in a row menu
/// never silently throws away an addon, repository or indexer.
void showRemovedSnack(
  BuildContext context,
  String name, {
  required VoidCallback onUndo,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Removed $name'),
        action: SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}

class RowMenu extends StatelessWidget {
  const RowMenu({super.key, required this.actions});
  final List<(String, IconData, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'More',
    icon: const Icon(Icons.more_horiz_rounded),
    position: PopupMenuPosition.under,
    onSelected: (i) => actions[i].$3(),
    itemBuilder: (_) => [
      for (final (i, (label, icon, _)) in actions.indexed)
        PopupMenuItem(
          value: i,
          height: 40,
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textDim),
              const SizedBox(width: Space.x3),
              Text(label, style: AppText.callout),
            ],
          ),
        ),
    ],
  );
}

/// Obscured key input with save, optional validation and a help link.
class KeyField extends StatefulWidget {
  const KeyField({
    super.key,
    required this.label,
    required this.hint,
    required this.value,
    required this.onSave,
    this.validate,
    this.helpUrl,
    this.helpLabel = 'Get a key',
    this.obscure = true,
  });

  final String label;
  final String hint;
  final String value;
  final ValueChanged<String> onSave;
  final Future<bool> Function(String)? validate;
  final String? helpUrl;
  final String helpLabel;
  final bool obscure;

  @override
  State<KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<KeyField> {
  late final _c = TextEditingController(text: widget.value);
  late bool _obscure = widget.obscure;
  bool _busy = false;
  bool? _ok;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = _c.text.trim();
    if (v.isNotEmpty && widget.validate != null) {
      setState(() => _busy = true);
      final ok = await widget.validate!(v);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ok = ok;
      });
      if (!ok) return;
    }
    widget.onSave(v);
    if (mounted) {
      setState(() => _ok = v.isEmpty ? null : true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(v.isEmpty ? 'Cleared' : 'Saved')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _c,
          obscureText: _obscure,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            errorText: _ok == false ? 'That key did not work' : null,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_ok == true)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.green,
                  ).animate().scale(curve: Motion.emphasized),
                if (widget.obscure)
                  IconButton(
                    tooltip: _obscure ? 'Show' : 'Hide',
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded),
              label: const Text('Save'),
            ),
            if (widget.helpUrl != null)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(widget.helpUrl!)),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(widget.helpLabel),
              ),
          ],
        ),
      ],
    );
  }
}
