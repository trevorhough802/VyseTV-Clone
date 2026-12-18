import 'package:cinevora/widgets/effects.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Pressable is reachable by keyboard and activates on Enter', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Pressable(
              semanticLabel: 'Search',
              onTap: () => taps++,
              builder: (hot, _) => Text(hot ? 'hot' : 'cold'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('cold'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.text('hot'), findsOneWidget, reason: 'focus lights it up');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);

    await tester.tap(find.text('hot'));
    expect(taps, 2);
  });

  testWidgets('Pressable is announced as a labelled button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Pressable(
            semanticLabel: 'Add a TMDB key in Settings',
            onTap: () {},
            builder: (_, _) => const Text('Long banner text'),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(Pressable)),
      matchesSemantics(
        label: 'Add a TMDB key in Settings',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
