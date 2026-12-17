import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/assay_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final wells =
      Plate(id: 'p', experimentId: 'e', name: 'Plate').wells.take(2).toList();
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, Widget sheet) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => sheet,
                ),
                child: const Text('Open'),
              )),
    )));
    await tap(tester, find.text('Open'));
  }

  testWidgets(
      'cell edits preserve invalid input, emit one preset and wait for discard confirmation',
      (tester) async {
    const preset = CellCondition(name: 'B', density: 8, unit: 'cells/well');
    final events = <(CellConditionDraft?, String)>[];
    await open(
        tester,
        CellConditionSheet(
          wells: wells,
          available: const [preset],
          onDraftChanged: (draft, raw) => events.add((draft, raw)),
        ));
    expect(events, isEmpty);
    await tester.enterText(key('cell-name-input'), 'A');
    await tester.enterText(key('cell-density-input'), '1.2');
    await tester.enterText(key('cell-exponent-input'), '-');
    expect(events.length, 3);
    expect(events.last.$1, isNull);
    expect(events.last.$2, contains('1.2 × 10^- cells/mL'));
    await tester.enterText(key('cell-exponent-input'), '2');
    expect(events.last.$1!.applyTo(null),
        const CellCondition(name: 'A', density: 120, unit: 'cells/mL'));
    events.clear();
    await tap(tester, find.widgetWithText(ActionChip, preset.label));
    expect(events.single.$1!.applyTo(null), preset);
    expect(events.single.$2, contains('cells/well'));
    await tap(tester, key('close-cell-condition'));
    await tap(tester, find.text('계속 편집'));
    expect(events, hasLength(1));
    await tap(tester, key('close-cell-condition'));
    await tap(tester, find.text('입력 버리고 닫기'));
    expect(events.last, (null, ''));
    expect(find.byType(CellConditionSheet), findsNothing);
  });

  testWidgets('assay changes keep raw values until confirmed discard or save',
      (tester) async {
    final events = <(AssayConditionDraft?, String)>[];
    var success = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AssayConditionSheet(
        wells: wells,
        available: const [],
        onApply: (_) async => success,
        onDraftChanged: (draft, raw) => events.add((draft, raw)),
      ),
    )));
    expect(events, isEmpty);
    await tester.enterText(key('assay-medium-input'), 'M');
    await tester.enterText(key('assay-vehicle-input'), 'V');
    await tester.enterText(key('assay-percent-input'), '1e');
    expect(events.last.$1, isNull);
    expect(events.last.$2, contains('V · 1e%'));
    await tester.enterText(key('assay-percent-input'), '0.5');
    expect(
        events.last.$1!.applyTo(null),
        const AssayCondition(
          medium: 'M',
          vehicle: 'V',
          vehiclePercent: 0.5,
        ));
    await tap(tester, key('assay-no-vehicle'));
    expect(events.last.$1!.applyTo(null),
        const AssayCondition(medium: 'M', vehiclePercent: 0));
    final count = events.length;
    await tap(tester, key('apply-assay-condition'));
    expect(events, hasLength(count));
    await tap(tester, key('reset-assay-condition'));
    expect(events, hasLength(count + 1));
    expect(events.last, (null, ''));
    await tester.enterText(key('assay-medium-input'), 'N');
    await tap(tester, key('assay-no-vehicle'));
    expect(events.last.$1!.applyTo(null)?.medium, 'N');
    success = true;
    await tap(tester, key('apply-assay-condition'));
    expect(events.last, (null, ''));
  });

  testWidgets(
      'mixed assignment stays copy-only on a failed merge and survives teardown',
      (tester) async {
    final events = <(CellConditionDraft?, String)>[];
    await open(
        tester,
        CellConditionSheet(
          wells: [
            wells.first.copyWith(cellCondition: const CellCondition(name: 'A')),
            wells.last
          ],
          available: const [],
          onDraftChanged: (draft, raw) => events.add((draft, raw)),
        ));
    await tap(tester, key('cell-quantity-action'));
    await tap(tester, find.text('입력값으로 변경').last);
    await tester.enterText(key('cell-density-input'), '0');
    expect(events.last.$1, isNull);
    expect(events.last.$2, contains('0 cells/mL'));
    final count = events.length;
    await tester.pumpWidget(const SizedBox());
    expect(events, hasLength(count));
  });
}
