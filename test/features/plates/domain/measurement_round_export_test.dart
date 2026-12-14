import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_analysis_export_service.dart';
import 'package:easycheck/features/plates/domain/plate_analysis_service.dart';
import 'package:easycheck/features/plates/domain/plate_export_service.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const export = PlateExportService();
  String analysisTsv(Plate plate) => const PlateAnalysisExportService()
      .buildTsv(plate, const PlateAnalysisService().analyze(plate));

  Plate record(Plate base, String name, double value, String unit) =>
      base.copyWith(groups: [
        WellGroup(
          id: 'g',
          name: name,
          shortLabel: 'G',
          color: const Color(0xff765432),
          role: WellRole.sample,
        ),
      ], wells: [
        base.wells.first.copyWith(
          groupId: 'g',
          role: WellRole.sample,
          resultValue: value,
          resultUnit: unit,
        ),
        ...base.wells.skip(1),
      ]);

  final first =
      record(Plate(id: 'p', experimentId: 'e', name: 'Test'), 'First', 0, 'OD');
  final started = DateTime.parse('2026-12-14T19:00:00+09:00');
  final second = record(
      first.startNextRound(label: 'Follow-up', startedAt: started),
      'Second',
      -0.123456789012345,
      'RFU');

  test('single round keeps the original plate and analysis headers', () {
    expect(export.buildTsv(first), contains('Columns\t12\n\nGroups\n'));
    expect(analysisTsv(first), contains('Experiment ID\te\nMeasured wells\t1'));
  });

  test('full export repeats group and well tables in round order', () {
    final third = record(
        second.startNextRound(
            label: 'Final', startedAt: started.add(const Duration(hours: 1))),
        'Third',
        1.23456789e30,
        'AU');
    final sections = export.buildTsv(third).split('\nRound\t');
    expect(sections, hasLength(4));
    expect(
        sections[1], startsWith('1\nRound label\t\nRound started (UTC)\t\n'));
    expect(
        sections[2],
        startsWith(
            '2\nRound label\tFollow-up\nRound started (UTC)\t2026-12-14T10:00:00.000Z\n'));
    expect(
        sections[3],
        startsWith(
            '3\nRound label\tFinal\nRound started (UTC)\t2026-12-14T11:00:00.000Z\n'));
    for (final (index, name, value, unit) in [
      (1, 'First', 0.0, 'OD'),
      (2, 'Second', -0.123456789012345, 'RFU'),
      (3, 'Third', 1.23456789e30, 'AU'),
    ]) {
      final section = sections[index];
      expect(section, contains('\nGroups\n'));
      expect(section, contains('\ng\t$name\tG\t'));
      final wells = section.split('\nWells\n').last.trimRight().split('\n');
      expect(wells, hasLength(97));
      final row = wells[1].split('\t');
      expect(row[0], 'A1');
      expect(row[3], name);
      expect(double.parse(row[10]), value);
      expect(row[11], unit);
      expect(wells[2].split('\t')[10], isEmpty);
    }
  });

  test('analysis identifies and includes only the selected round', () {
    final prior = analysisTsv(second.roundAt(1));
    expect(prior, contains('Round\t1\nRound label\t\nRound started (UTC)\t\n'));
    expect(prior, contains('First\tsample'));
    expect(prior, isNot(contains('Second')));
    final current = analysisTsv(second);
    expect(current, contains('Round\t2\nRound label\tFollow-up\n'));
    expect(current, contains('Second\tsample'));
    expect(current, isNot(contains('First')));
  });
}
