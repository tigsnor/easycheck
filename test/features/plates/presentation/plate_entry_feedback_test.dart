import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/desktop_result_form.dart';
import 'package:easycheck/features/plates/presentation/widgets/medium_change_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/sequential_result_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  final well = plate.wells.first;
  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> show(WidgetTester tester, Widget child,
      {Size size = const Size(375, 660), double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), disableAnimations: true),
          child: child!),
      home: Scaffold(resizeToAvoidBottomInset: false, body: child),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  bool focused(WidgetTester tester, String name) => tester
      .widget<EditableText>(
          find.descendant(of: key(name), matching: find.byType(EditableText)))
      .focusNode
      .hasFocus;

  testWidgets('reviewing a medium volume preserves confirmation until an edit',
      (tester) async {
    await show(tester, MediumChangeSheet(wells: [well]));
    await tap(tester, 'medium-only-replacement');
    final volume = key('medium-change-incoming-volume');
    await tester.enterText(volume, '150');
    await tester.enterText(key('medium-change-medium'), 'A');
    await tap(tester, 'calculate-medium-change');
    await tap(tester, 'confirm-medium-change');
    await tap(tester, 'medium-change-incoming-volume');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(key('medium-change-final-volume'), findsOneWidget);
    expect(tester.widget<FilledButton>(key('apply-medium-change')).onPressed,
        isNotNull);
    await tester.enterText(volume, '151');
    await tester.pumpAndSettle();
    expect(key('apply-medium-change'), findsNothing);
  });

  testWidgets(
      'medium calculation brings an invalid number and its error into view',
      (tester) async {
    await show(tester, MediumChangeSheet(wells: [well]), scale: 1.6);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    await tester.enterText(key('medium-change-initial-volume'), 'abc');
    await tap(tester, 'calculate-medium-change');
    expect(focused(tester, 'medium-change-initial-volume'), isTrue);
    expect(key('medium-change-initial-volume').hitTestable(), findsOneWidget);
    expect(key('medium-change-error').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(key('medium-change-error')).dy,
        lessThanOrEqualTo(410));
    await tester.enterText(key('medium-change-initial-volume'), '12.5');
    await tester.pumpAndSettle();
    expect(key('medium-change-error'), findsNothing);
  });

  testWidgets(
      'mixed cell units direct keyboard correction to the unit selector',
      (tester) async {
    await show(
        tester,
        CellConditionSheet(available: const [], wells: [
          for (var i = 0; i < 2; i++)
            plate.wells[i].copyWith(
                cellCondition: CellCondition(
                    name: 'A', density: 10, unit: CellCondition.units[i])),
        ]));
    await tap(tester, 'cell-quantity-action');
    await tester.tap(find.text('입력값으로 변경').last);
    await tester.pumpAndSettle();
    await tester.enterText(key('cell-density-input'), '20');
    await tap(tester, 'apply-cell-condition');
    final unit = find.byType(DropdownButtonFormField<String>);
    expect(
        find.descendant(of: unit, matching: find.textContaining('적용할 세포 단위')),
        findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('cells/mL').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('적용할 세포 단위'), findsNothing);
    expect(tester.widget<TextField>(key('cell-density-input')).controller!.text,
        '20');
  });

  testWidgets(
      'desktop result submission focuses the invalid unit for correction',
      (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await show(
        tester,
        DesktopResultForm(
            well: well,
            valueFocus: focus,
            defaultUnit: '',
            hasNext: true,
            onDirtyChanged: (_) {},
            onSave: (_) async => fail('Invalid unit saved')),
        size: const Size(1200, 800));
    await tester.enterText(key('desktop-result-unit'), 'a' * 65);
    await tester.enterText(key('desktop-result-value'), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(focused(tester, 'desktop-result-unit'), isTrue);
    await tester.enterText(key('desktop-result-value'), '1');
    await tester.pumpAndSettle();
    expect(find.textContaining('64자'), findsOneWidget);
    await tester.enterText(key('desktop-result-unit'), 'OD');
    await tester.pumpAndSettle();
    expect(find.textContaining('64자'), findsNothing);
  });

  testWidgets(
      'failed sequential save from the bottom reveals the failure and keeps input',
      (tester) async {
    await show(
        tester,
        SequentialResultSheet(
          plate: plate,
          start: well.position,
          onSave: (_) async => false,
          onPositionChanged: (_) {},
        ),
        size: const Size(700, 320));
    await tester.enterText(key('sequential-value'), '0.25');
    await tap(tester, 'sequential-save-close');
    expect(key('sequential-save-error').hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(key('sequential-value')).controller!.text,
        '0.25');
  });
}
