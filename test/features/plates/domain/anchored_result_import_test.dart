import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_result_import_service.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const service = PlateResultImportService();
  final c4 = WellPosition.fromLabel('C4');
  final plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');

  test('paste preserves blanks and computes overwrites at the destination', () {
    final wells = plate.wells.toList();
    for (final label in ['A1', 'C4', 'C5', 'D4']) {
      final i = wells.indexWhere((well) => well.label == label);
      wells[i] = wells[i].copyWith(resultValue: 0.2, resultUnit: 'OD450');
    }
    final original = plate.copyWith(wells: wells);
    final preview = service.parseMatrix(
        text: '0\t\t0.4\r\n0.2\t0.3\t0.5\r\n', startPosition: c4);
    expect(preview.canApply, isTrue);
    expect(preview.rangeLabel, 'C4:D6');
    expect(preview.hasCoordinates, isFalse);
    expect(preview.valueCount, 5);
    final comparison =
        service.compare(plate: original, preview: preview, resultUnit: 'OD450');
    expect(comparison.count(ResultImportChange.overwritten), 1);
    expect(comparison.count(ResultImportChange.identical), 1);
    expect(comparison.count(ResultImportChange.added), 3);
    final applied =
        service.apply(plate: original, preview: preview, resultUnit: 'OD450');
    for (final label in ['A1', 'C5', 'D4']) {
      final p = WellPosition.fromLabel(label);
      expect(applied.wellAt(p).toJson(), original.wellAt(p).toJson());
    }
    expect(applied.wellAt(c4).resultValue, 0);
    expect(applied.wellAt(WellPosition.fromLabel('D6')).resultValue, 0.5);
  });

  test('leading blank rows and columns are relative to the selected well', () {
    final preview = service.parseMatrix(text: '\t\n\t0.2', startPosition: c4);
    expect(preview.canApply, isTrue);
    expect(preview.rangeLabel, 'D5');
    expect(preview.values, {WellPosition.fromLabel('D5'): 0.2});
  });

  test('row or column labels prevent moving reader coordinates', () {
    for (final text in ['A,0.8,0.9', 'well,1,2\nA,0.8,0.9', ',1,2\n0.8,0.9']) {
      final preview = service.parseMatrix(text: text, startPosition: c4);
      expect(preview.hasCoordinates, isTrue);
      expect(preview.canApply, isTrue);
      expect(preview.rangeLabel, 'A1:A2');
      expect(preview.values, service.parseMatrix(text: text).values);
    }
  });

  test('numeric header ambiguity still blocks partial paste until resolved',
      () {
    const text = '1\t2\n0.1\t0.2';
    final automatic = service.parseMatrix(text: text, startPosition: c4);
    expect(automatic.canApply, isFalse);
    final withHeader = service.parseMatrix(
        text: text, startPosition: c4, headerMode: MatrixHeaderMode.present);
    expect(withHeader.canApply, isTrue);
    expect(withHeader.rangeLabel, 'A1:A2');
    final withoutHeader = service.parseMatrix(
        text: text, startPosition: c4, headerMode: MatrixHeaderMode.absent);
    expect(withoutHeader.canApply, isTrue);
    expect(withoutHeader.rangeLabel, 'C4:D5');
  });

  test('H12 is writable but never clips or wraps a larger paste', () {
    final last = WellPosition.fromLabel('H12');
    final valid = service.parseMatrix(text: '0', startPosition: last);
    expect(valid.canApply, isTrue);
    expect(valid.values, {last: 0});
    for (final text in ['0.1\t0.2', '0.1\n0.2']) {
      final preview = service.parseMatrix(text: text, startPosition: last);
      expect(preview.canApply, isFalse);
      expect(preview.issues.single.message, contains('Plate 범위'));
      expect(
          () => service.apply(
              plate: plate, preview: preview, resultUnit: 'OD450'),
          throwsArgumentError);
    }
  });
}
