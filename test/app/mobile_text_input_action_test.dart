import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/assay_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/medium_change_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  final wells =
      Plate(id: 'p', experimentId: 'e', name: 'P').wells.take(2).toList();
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> next(WidgetTester t, Finder target) async {
    expect(
        t.testTextInput.setClientArgs!['inputAction'], 'TextInputAction.next');
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.pumpAndSettle();
    final input =
        find.descendant(of: target, matching: find.byType(EditableText));
    expect(t.widget<EditableText>(input).focusNode.hasFocus, isTrue,
        reason: '$target');
  }

  testWidgets(
      'next skips controls, done adds a single resource without saving the note',
      (t) async {
    final saved = <Experiment>[];
    await t.pumpWidget(MaterialApp(
        home: ExperimentDetailScreen(
            experiment: Experiment(
                id: 'e',
                title: 'note',
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026)),
            onChanged: (value) async => saved.add(value))));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, '프로젝트'), 'A');
    await next(t, find.widgetWithText(TextField, '담당자'));
    await next(t, key('note-cell-reference'));
    await t.scrollUntilVisible(find.text('시약·장비 추가'), 300,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text('시약·장비 추가'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, '메모'), '첫 메모');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('이름을 입력해주세요.'), findsOneWidget);
    expect(t.widget<TextField>(key('resource-name-field')).focusNode!.hasFocus,
        isTrue);
    await t.enterText(key('resource-name-field'), 'Item A');
    await next(t, find.widgetWithText(TextField, '제조사'));
    await next(t, find.widgetWithText(TextField, 'Catalog number'));
    await next(t, key('resource-lot-field'));
    await next(t, find.widgetWithText(TextField, '메모'));
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('시약·장비 기록'), findsNothing);
    expect(saved, isEmpty);
    await t.tap(find.widgetWithText(TextButton, '저장'));
    await t.pumpAndSettle();
    expect(saved.single.resources.single.name, 'Item A');
    expect(saved.single.resources.single.note, '첫 메모');
  }, variant: phones);

  testWidgets(
      'cell name, coefficient and exponent follow keyboard order without applying',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CellConditionSheet(wells: wells, available: const []))));
    await t.enterText(key('cell-name-input'), '초안');
    await next(t, key('cell-density-input'));
    await t.enterText(key('cell-density-input'), '2');
    await next(t, key('cell-exponent-input'));
    await t.enterText(key('cell-exponent-input'), '3');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.byType(CellConditionSheet), findsOneWidget);
    expect(
        t.widget<TextField>(key('cell-exponent-input')).controller!.text, '3');
  }, variant: phones);

  testWidgets('assay next skips chips and done never applies to wells',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AssayConditionSheet(wells: wells, available: const []))));
    await t.enterText(key('assay-medium-input'), '조건');
    await next(t, key('assay-percent-input'));
    await next(t, key('assay-vehicle-input'));
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.byType(AssayConditionSheet), findsOneWidget);
    await t.tap(key('assay-no-vehicle'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(key('assay-medium-input')).textInputAction,
        TextInputAction.done);
  }, variant: phones);

  testWidgets('short medium form finishes at final name without applying',
      (t) async {
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: MediumChangeSheet(wells: wells))));
    await t.tap(key('medium-only-replacement'));
    await t.pumpAndSettle();
    await t.enterText(key('medium-change-incoming-volume'), '1');
    await next(t, key('medium-change-medium'));
    expect(
        t.testTextInput.setClientArgs!['inputAction'], 'TextInputAction.done');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.byType(MediumChangeSheet), findsOneWidget);
  }, variant: phones);
}
