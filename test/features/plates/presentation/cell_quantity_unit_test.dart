import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/presentation/widgets/cell_condition_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mixed in [false, true]) {
    testWidgets(
        'bulk quantity editing selects only a common unit (mixed: $mixed)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = Plate(id: 'p', experimentId: 'e', name: 'P');
      final wells = [
        p.wells[0].copyWith(
            cellCondition: const CellCondition(
                name: 'HeLa', density: 5000, unit: 'cells/well')),
        p.wells[1].copyWith(
            cellCondition: CellCondition(
                name: 'HeLa',
                density: 10000,
                unit: mixed ? 'cells/mL' : 'cells/well')),
      ];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CellConditionSheet(wells: wells, available: const []))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cell-density-input')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cell-quantity-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('입력값으로 변경').last);
      await tester.pumpAndSettle();
      final field = tester.widget<DropdownButtonFormField<String>>(
          find.byType(DropdownButtonFormField<String>));
      expect(field.initialValue, mixed ? null : 'cells/well');
      if (mixed) {
        await tester.enterText(
            find.byKey(const ValueKey('cell-density-input')), '2');
        final apply = find.byKey(const ValueKey('apply-cell-condition'));
        await tester.ensureVisible(apply);
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(find.textContaining('적용할 세포 단위를 선택'), findsWidgets);
      }
    });
  }
}
