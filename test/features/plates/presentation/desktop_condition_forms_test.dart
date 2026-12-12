import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/well.dart';
import 'package:easycheck/features/plates/presentation/widgets/assay_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const first = Well(position: WellPosition(rowIndex: 0, columnIndex: 0));
  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> panel(WidgetTester tester, Widget form) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: Scaffold(
        body: Center(child: SizedBox(width: 260, height: 360, child: form)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shortcut(
      WidgetTester tester, LogicalKeyboardKey modifier) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'inline cell entry applies by keyboard and retains failed changes',
      (tester) async {
    final dirty = <bool>[];
    final attempts = <CellCondition?>[];
    await panel(
        tester,
        CellConditionSheet(
          wells: const [first],
          available: const [],
          onDirtyChanged: dirty.add,
          onApply: (draft) async {
            attempts.add(draft.applyTo(null));
            return attempts.length > 1;
          },
        ));
    expect(key('close-cell-condition'), findsNothing);
    await tester.enterText(key('cell-name-input'), 'A');
    expect(dirty, [true]);
    await tester.enterText(key('cell-density-input'), '2');
    await tester.enterText(key('cell-exponent-input'), '4');
    await shortcut(tester, LogicalKeyboardKey.controlLeft);
    expect(attempts.single,
        const CellCondition(name: 'A', density: 20000, unit: 'cells/mL'));
    expect(dirty, [true]);
    expect(key('reset-cell-condition'), findsOneWidget);
    await tester.tap(key('apply-cell-condition'));
    await tester.pumpAndSettle();
    expect(dirty, [true, false]);
    expect(attempts.last, attempts.first);
    expect(key('reset-cell-condition'), findsNothing);
    expect(find.byType(CellConditionSheet), findsOneWidget);
  });

  testWidgets('mixed cell settings can be restored after loading a condition',
      (tester) async {
    final dirty = <bool>[];
    const value = CellCondition(name: 'A', density: 20, unit: 'cells/well');
    await panel(
        tester,
        CellConditionSheet(
          wells: [
            first.copyWith(cellCondition: value),
            const Well(position: WellPosition(rowIndex: 0, columnIndex: 1))
          ],
          available: const [value],
          onDirtyChanged: dirty.add,
          onApply: (_) async => false,
        ));
    await tester.tap(key('reuse-cell-condition'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value.label));
    await tester.pumpAndSettle();
    expect(dirty, [true]);
    expect(tester.widget<TextField>(key('cell-name-input')).enabled, isTrue);
    await tester.tap(key('reset-cell-condition'));
    await tester.pumpAndSettle();
    expect(dirty, [true, false]);
    expect(tester.widget<TextField>(key('cell-name-input')).enabled, isFalse);
    expect(key('cell-density-input'), findsNothing);
  });

  testWidgets('inline medium form validates, resets, and submits via Command+S',
      (tester) async {
    final dirty = <bool>[];
    final saved = <AssayCondition?>[];
    await panel(
        tester,
        AssayConditionSheet(
          wells: const [first],
          available: const [],
          onDirtyChanged: dirty.add,
          onApply: (draft) async {
            saved.add(draft.applyTo(null));
            return true;
          },
        ));
    expect(key('close-assay-condition'), findsNothing);
    await tester.enterText(key('assay-medium-input'), 'A');
    await tester.enterText(key('assay-percent-input'), '101');
    await shortcut(tester, LogicalKeyboardKey.metaLeft);
    expect(saved, isEmpty);
    expect(find.textContaining('0~100'), findsOneWidget);
    await tester.tap(key('reset-assay-condition'));
    await tester.pumpAndSettle();
    expect(dirty, [true, false]);
    expect(find.textContaining('0~100'), findsNothing);
    expect(tester.widget<TextField>(key('assay-medium-input')).controller!.text,
        isEmpty);
    await tester.enterText(key('assay-medium-input'), 'B');
    await tester.enterText(key('assay-percent-input'), '0');
    await shortcut(tester, LogicalKeyboardKey.metaLeft);
    expect(saved.single, const AssayCondition(medium: 'B', vehiclePercent: 0));
    expect(dirty, [true, false, true, false]);
    expect(find.byType(AssayConditionSheet), findsOneWidget);
  });
}
