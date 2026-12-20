import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/assay_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  final wells =
      Plate(id: 'p', experimentId: 'n', name: 'P').wells.take(2).toList();

  for (final height in [520.0, 640.0]) {
    testWidgets(
        'vertical form drag dismisses keyboard but preserves cell draft at $height',
        (t) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              resizeToAvoidBottomInset: false,
              body: MediaQuery(
                  data: const MediaQueryData(
                      viewInsets: EdgeInsets.only(bottom: 300)),
                  child: SizedBox(
                      width: 320,
                      height: height,
                      child: CellConditionSheet(
                          wells: wells, available: const []))))));
      final field = find.byKey(const ValueKey('cell-name-input'));
      await t.enterText(field, '초안');
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isTrue);
      final form = find.byType(SingleChildScrollView).first;
      await t.dragFrom(t.getCenter(form), const Offset(0, -90));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(t.widget<TextField>(field).controller!.text, '초안');
      expect(find.textContaining('A1'), findsOneWidget);
    }, variant: phones);
  }

  testWidgets(
      'scrolling the horizontal condition picker keeps the active input',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 320,
                height: 430,
                child: AssayConditionSheet(wells: wells, available: const [
                  AssayCondition(
                      medium: 'Existing condition one', vehiclePercent: 0),
                  AssayCondition(
                      medium: 'Existing condition two', vehiclePercent: 0),
                ])))));
    await t.enterText(find.byKey(const ValueKey('assay-medium-input')), '초안');
    await t.pumpAndSettle();
    final chips = find.byKey(const ValueKey('reuse-assay-condition'));
    final before = t.getTopLeft(find.byType(ActionChip).first).dx;
    await t.drag(chips, const Offset(-100, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.byType(ActionChip).first).dx, lessThan(before));
    expect(t.testTextInput.isVisible, isTrue);
    final form = find.byType(SingleChildScrollView).first;
    await t.dragFrom(t.getCenter(form), const Offset(0, -80));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.text('초안'), findsOneWidget);
  }, variant: phones);
}
