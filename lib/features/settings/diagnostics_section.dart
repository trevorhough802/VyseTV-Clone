import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics.dart';
import '../../core/theme.dart';

/// Summary row in Settings; opens the full log.
class DiagnosticsSection extends StatelessWidget {
  const DiagnosticsSection({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Diagnostics.instance,
    builder: (context, _) {
      final e = Diagnostics.instance.entries;
      final problems = e.where((x) => x.level != DiagLevel.info).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Every source lookup, stream and trailer attempt is logged here '
            'with how long it took and why it failed. If something is slow or '
            "won't play, open the log and copy it.",
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
          const SizedBox(height: Space.x4),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${e.length} entries · $problems warnings or errors',
                  style: AppText.subhead,
                ),
              ),
              FilledButton.icon(
                onPressed: () => showDiagnosticsLog(context),
                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                label: const Text('Open log'),
              ),
            ],
          ),
        ],
      );
    },
  );
}

Future<void> showDiagnosticsLog(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _LogDialog());

class _LogDialog extends StatefulWidget {
  const _LogDialog();

  @override
  State<_LogDialog> createState() => _LogDialogState();
}

class _LogDialogState extends State<_LogDialog> {
  String _area = 'All';
  bool _problemsOnly = false;

  @override
  Widget build(BuildContext context) {
    final d = Diagnostics.instance;
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 760),
        child: ListenableBuilder(
          listenable: d,
          builder: (context, _) {
            final all = d.entries;
            final areas = {'All', for (final e in all) e.area};
            final shown = [
              for (final e in all.reversed)
                if ((_area == 'All' || e.area == _area) &&
                    (!_problemsOnly || e.level != DiagLevel.info))
                  e,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Diagnostics', style: AppText.title3),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: d.export()));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Log copied')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copy all'),
                      ),
                      TextButton.icon(
                        onPressed: d.clear,
                        icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                        label: const Text('Clear'),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      FilterChip(
                        label: const Text('Problems only'),
                        selected: _problemsOnly,
                        onSelected: (v) => setState(() => _problemsOnly = v),
                      ),
                      const SizedBox(width: 8),
                      for (final a in areas)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(a),
                            selected: _area == a,
                            onSelected: (_) => setState(() => _area = a),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 16),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(
                          child: Text(
                            'Nothing logged yet. Open a title and load '
                            'sources, then come back.',
                            style: TextStyle(color: AppColors.textDim),
                          ),
                        )
                      : SelectionArea(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                            itemCount: shown.length,
                            itemBuilder: (_, i) => _Line(shown[i]),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.e);
  final DiagEntry e;

  @override
  Widget build(BuildContext context) {
    final color = switch (e.level) {
      DiagLevel.info => AppColors.textDim,
      DiagLevel.warn => const Color(0xFFFF9F0A),
      DiagLevel.error => AppColors.pink,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              e.time.toIso8601String().substring(11, 23),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: AppColors.textDim,
              ),
            ),
          ),
          SizedBox(
            width: 84,
            child: Text(
              e.area,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          Expanded(
            child: Text(
              e.message,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: e.level == DiagLevel.info ? Colors.white : color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
