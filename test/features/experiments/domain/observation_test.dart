import 'dart:convert';

import 'package:easycheck/features/backup/domain/easycheck_backup_service.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/domain/protocol_editing.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_export_service.dart';
import 'package:easycheck/features/plates/domain/well_result_draft.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime.parse('2026-12-14T16:05:00+09:00');
  final entry = Observation(recordedAt: at, text: '  first\nsecond  ');
  final task = ExperimentTask(id: 't', title: 'phase', observations: [entry]);
  final experiment = Experiment(
      id: 'e', title: 'test', createdAt: at, updatedAt: at, tasks: [task]);
  final base = Plate(id: 'p', experimentId: 'e', name: 'test');
  final plate = base.copyWith(wells: [
    base.wells.first.copyWith(note: 'legacy', observations: [entry]),
    ...base.wells.skip(1),
  ]);

  test(
      'legacy records default to no observations and invalid entries fail closed',
      () {
    expect(ExperimentTask.fromJson({'id': 't', 'title': 'test'}).observations,
        isEmpty);
    expect(Plate.fromJson(base.toJson()).wells.first.observations, isEmpty);
    for (final invalid in [
      'text',
      [null],
      [{}],
      [
        {'recordedAt': 'yesterday', 'text': 'test'}
      ],
      [
        {'recordedAt': '2026-01-01T01:01:00', 'text': 'test'}
      ],
      [
        {'recordedAt': at.toIso8601String(), 'text': '   '}
      ],
    ]) {
      expect(() => Observation.readList(invalid), throwsFormatException);
    }
  });

  test(
      'backup, immutable snapshots and TSV preserve timestamps and legacy notes',
      () {
    const backup = EasyCheckBackupService();
    final encoded = backup.encode(experiments: [experiment], plates: [plate]);
    final restored = backup.decode(encoded);
    expect(restored.schemaVersion, EasyCheckBackupService.currentSchemaVersion);
    expect(restored.experiments.single.tasks.single.observations.single.text,
        'first\nsecond');
    final well = restored.plates.single.wells.first;
    expect(
        well.observations.single.recordedAt, DateTime.utc(2026, 12, 14, 7, 5));
    expect(well.note, 'legacy');
    expect(well.isUsed, isFalse);
    expect(plate.missingResults(), isEmpty);
    final snapshot =
        PlateSnapshot.fromJson(PlateSnapshot.fromPlate(plate).toJson());
    expect(snapshot.wells.first.observations.single.toJson(), entry.toJson());
    final tsv = const PlateExportService().buildTsv(plate);
    expect(tsv, contains('legacy | [2026-12-14T07:05:00.000Z] first second'));
    final legacy = jsonDecode(backup.encode(
        experiments: [experiment.copyWith(tasks: [])], plates: [base])) as Map;
    legacy['schemaVersion'] = 12;
    expect(
        backup
            .decode(jsonEncode(legacy))
            .plates
            .single
            .wells
            .first
            .observations,
        isEmpty);
  });

  test(
      'observations survive label edits and cannot be deleted by protocol replacement',
      () {
    expect(ProtocolEditing.hasExecution(task), isTrue);
    expect(
        ProtocolEditing.validate(experiment, [task.copyWith(title: 'changed')])
            .single
            .observations
            .single
            .text,
        entry.text);
    expect(
        () => ProtocolEditing.validate(
            experiment, [const ExperimentTask(id: 'other', title: 'other')]),
        throwsFormatException);
    expect(
        () => ProtocolEditing.validate(
            experiment, [task.copyWith(observations: [])]),
        throwsFormatException);
  });

  test(
      'templates do not transfer observations even when ordinary notes are requested',
      () {
    for (final notes in [true, false]) {
      final template = PlateTemplate.fromPlate(
          id: 't', name: 'copy', plate: plate, includeNotes: notes);
      expect(template.wells.first.note, notes ? 'legacy' : '');
      expect(template.wells.first.observations, isEmpty);
      expect(jsonEncode(template.toJson()), isNot(contains('observations')));
    }
  });

  test('reapplying a result on a fresh snapshot retains the latest observation',
      () {
    final draft = WellResultDraft.capture(
        base, base.wells.first.copyWith(resultValue: 0))!;
    final well = draft.applyTo(plate)!.wells.first;
    expect(well.observations.single.text, entry.text);
    expect(well.resultValue, 0);
  });
}
