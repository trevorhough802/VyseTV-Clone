import 'package:cinevora/widgets/controls.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Color? _labelColor(WidgetTester tester) => tester
    .widget<DefaultTextStyle>(
      find
          .ancestor(
            of: find.text('Drama'),
            matching: find.byType(DefaultTextStyle),
          )
          .first,
    )
    .style
    .color;

void main() {
  testWidgets('moving the mouse off a focused pill keeps its highlight', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Pill(label: 'Drama', onTap: () {}),
          ),
        ),
      ),
    );
    final idle = _labelColor(tester);

    // Keyboard focus lights it up.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focused = _labelColor(tester);
    expect(focused, isNot(idle));

    // Hover in and out with the mouse.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Drama')));
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    expect(_labelColor(tester), focused);
  });
}
