import 'dart:convert';
import 'dart:io';

import 'package:easycheck/features/backup/data/file_backup_recovery_service.dart';
import 'package:easycheck/features/backup/domain/easycheck_backup_service.dart';
import 'package:easycheck/features/experiments/data/deleted_experiment_repository.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/plates/data/file_plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const codec = EasyCheckBackupService();
  final at = DateTime.utc(2026, 12, 14, 9);
  final experiment =
      Experiment(id: 'e', title: 'Test', createdAt: at, updatedAt: at);
  // Pin the payload shape independently of the current Plate serializer.
  final legacy = {
    'id': 'p',
    'experimentId': experiment.id,
    'name': 'Plate',
    'wells': [
      for (var i = 0; i < 96; i++)
        {
          'rowIndex': i ~/ 12,
          'columnIndex': i % 12,
          if (i == 0) ...{
            'role': 'sample',
            'resultValue': 0,
            'resultUnit': 'U'
          },
        },
    ],
  };
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('plate-rounds-');
    addTearDown(() => root.delete(recursive: true));
  });

  test('v6 file, v13 backup and v2 deletion open as a single round', () async {
    final file = File('${root.path}/plates/e.json');
    await file.create(recursive: true);
    await file.writeAsString(jsonEncode({'schemaVersion': 6, 'data': legacy}));
    final backup = codec.decode(jsonEncode({
      'schemaVersion': 13,
      'format': EasyCheckBackupService.backupFormat,
      'exportedAt': at.toIso8601String(),
      'experiments': [experiment.toJson()],
      'plates': [legacy],
      'templates': [],
      'attachmentFiles': {},
    }));
    await File('${root.path}/deleted_experiments.json')
        .writeAsString(jsonEncode({
      'schemaVersion': 2,
      'data': [
        {
          'experiment': experiment.toJson(),
          'plate': legacy,
          'deletedAt': at.toIso8601String()
        }
      ],
    }));
    final deleted =
        await FileDeletedExperimentRepository(rootDirectory: root.path).load();
    for (final plate in [
      (await FilePlateRepository(rootDirectory: root.path).loadPlate('e'))!,
      backup.plates.single,
      deleted.single.plate!,
    ]) {
      expect(plate.roundNumber, 1);
      expect(plate.previousRounds, isEmpty);
      expect(plate.roundStartedAt, isNull);
      expect(plate.wells.first.resultValue, 0);
      expect(plate.wells.first.resultUnit, 'U');
    }
  });

  test('v7 file, v3 deletion and fresh v14 recovery retain both rounds',
      () async {
    final next = Plate.fromJson(legacy)
        .startNextRound(label: 'Follow-up', startedAt: at);
    final current = next.copyWith(wells: [
      next.wells.first.copyWith(resultValue: -0.125, resultUnit: 'U'),
      ...next.wells.skip(1),
    ]);
    await FilePlateRepository(rootDirectory: root.path).savePlate(current);
    final file = File('${root.path}/plates/e.json');
    expect(jsonDecode(await file.readAsString())['schemaVersion'], 7);
    final saved =
        (await FilePlateRepository(rootDirectory: root.path).loadPlate('e'))!;

    await FileDeletedExperimentRepository(rootDirectory: root.path).save(
      DeletedExperiment(experiment: experiment, plate: saved, deletedAt: at),
    );
    final trash = File('${root.path}/deleted_experiments.json');
    expect(jsonDecode(await trash.readAsString())['schemaVersion'], 3);
    final deleted =
        await FileDeletedExperimentRepository(rootDirectory: root.path).load();

    final backup =
        codec.decode(codec.encode(experiments: [experiment], plates: [saved]));
    expect(backup.schemaVersion, 14);
    final fresh = await root.createTemp('restored-');
    await FileBackupRecoveryService(rootDirectory: fresh.path).recover(backup);
    final restored =
        (await FilePlateRepository(rootDirectory: fresh.path).loadPlate('e'))!;
    for (final plate in [
      saved,
      deleted.single.plate!,
      backup.plates.single,
      restored
    ]) {
      expect(plate.roundNumber, 2);
      expect(plate.roundStartedAt, at);
      expect(plate.roundLabel, 'Follow-up');
      final first = plate.previousRounds.single.snapshot.wells.first;
      expect(first.resultValue, 0);
      expect(first.resultUnit, 'U');
      expect(plate.wells.first.resultValue, -0.125);
      expect(plate.toJson(), current.toJson());
    }
  });
}
