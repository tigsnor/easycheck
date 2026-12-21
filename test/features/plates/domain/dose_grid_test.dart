import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/dose_grid.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_export_service.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final plate = Plate(id: 'p', experimentId: 'e', name: 'test');
  final pos = WellPosition.fromLabel;
  final all = plate.wells.map((w) => w.position).toSet();
  DoseGrid grid(
          {double start = 100,
          double factor = 2,
          String unit = 'nM',
          Set<WellPosition>? area}) =>
      DoseGrid.create(plate, area ?? all,
          start: start, factor: factor, unit: unit);

  test('two axes share exact diagonal values through JSON and export', () {
    final edit = grid();
    expect(edit.changed, 96);
    expect(edit.overwritten, 0);
    final saved = Plate.fromJson(edit.preview.toJson());
    for (final w in saved.wells) {
      expect(w.concentrationValue,
          100 / (1 << (w.position.rowIndex + w.position.columnIndex)));
      expect(w.concentrationUnit, 'nM');
    }
    expect(saved.wellAt(pos('A4')).concentrationValue, 12.5);
    expect(const PlateExportService().buildTsv(saved),
        contains('0.0003814697265625'));
    expect(plate.wells.every((w) => w.concentrationValue == null), isTrue);
  });

  test('selection order is irrelevant and only dose fields change', () {
    final original = plate.copyWith(wells: [
      for (final w in plate.wells)
        w.copyWith(
            concentrationValue: 0,
            concentrationUnit: 'µM',
            volumeValue: 33,
            replicateIndex: 2,
            assayCondition:
                const AssayCondition(medium: 'M', vehiclePercent: 0),
            resultValue: 0,
            note: 'keep')
    ]);
    final range = {'D4', 'C3', 'D3', 'C4'}.map(pos).toSet();
    final edit =
        DoseGrid.create(original, range, start: 9, factor: 3, unit: ' nM ');
    expect(edit.overwritten, 4);
    expect(edit.preview.wellAt(pos('C3')).concentrationValue, 9);
    expect(edit.preview.wellAt(pos('D4')).concentrationValue, 1);
    for (final w in edit.preview.wells) {
      final old = original.wellAt(w.position);
      if (!range.contains(w.position)) {
        expect(w, same(old));
        continue;
      }
      expect(w.concentrationUnit, 'nM');
      expect(
          w.copyWith(concentrationValue: 0, concentrationUnit: 'µM').toJson(),
          old.toJson());
    }
    expect(
        DoseGrid.create(edit.preview, range, start: 9, factor: 3, unit: 'nM')
            .changed,
        0);
  });
  test(
      'reject gaps, foreign wells, invalid numbers and loss of positive values',
      () {
    for (final labels in [
      <String>{},
      {'A1', 'B2'},
      {'A1', 'A3'},
      {'I1'}
    ]) {
      expect(() => grid(area: labels.map(pos).toSet()), throwsFormatException);
    }
    for (final bad in [
      0.0,
      -1.0,
      double.nan,
      double.infinity,
      double.minPositive
    ]) {
      expect(() => grid(start: bad), throwsFormatException);
      expect(() => grid(factor: bad), throwsFormatException);
    }
    expect(() => grid(factor: 1), throwsFormatException);
    expect(() => grid(unit: ' '), throwsFormatException);
  });

  test('rejects spreadsheet formula prefixes in typed units', () {
    for (final unit in ['=1+1', ' +1', '-1', '@x']) {
      expect(() => grid(unit: unit), throwsFormatException);
    }
  });
}
