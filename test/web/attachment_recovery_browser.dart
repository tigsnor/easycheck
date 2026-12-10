import 'dart:js_interop';
import 'dart:typed_data';

import 'package:easycheck/features/attachments/data/browser_attachment_file_store.dart';
import 'package:easycheck/features/backup/data/browser_backup_recovery_service.dart';
import 'package:easycheck/features/backup/domain/easycheck_backup_service.dart';
import 'package:easycheck/features/experiments/data/deleted_experiment_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/data/browser_repositories.dart';
import 'package:easycheck/shared/data/browser_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/attachment_fixture.dart';

void main() {
  const files = BrowserAttachmentFileStore();
  const recovery = BrowserBackupRecoveryService();
  const experiments = BrowserExperimentRepository();
  const plates = BrowserPlateRepository();
  const templates = BrowserPlateTemplateRepository();
  const deleted = BrowserDeletedExperimentRepository();
  final now = DateTime.utc(2026);
  final empty = EasyCheckBackup(
      schemaVersion: EasyCheckBackupService.currentSchemaVersion,
      exportedAt: now,
      experiments: [],
      plates: []);

  setUp(() => recovery.recover(empty));
  tearDown(() => recovery.recover(empty));

  test(
      'IndexedDB verifies attachment bytes and can repair a corrupted original',
      () async {
    final blob = attachmentBlob();
    final metadata = attachment(blob: blob);
    await expectLater(files.read(metadata), throwsFormatException);
    await files.write(blob);
    await files.write(blob);
    expect(await files.read(metadata), orderedEquals(blob.bytes));
    final changed = Uint8List.fromList(blob.bytes);
    changed[0] ^= 1;
    await BrowserStore.write([BrowserStore.attachments], (tx) {
      tx
          .objectStore(BrowserStore.attachments)
          .put(changed.toJS, blob.digest.toJS);
    });
    await expectLater(files.read(metadata), throwsFormatException);
    await files.write(blob);
    expect(await files.read(metadata), orderedEquals(blob.bytes));
  });

  test(
      'full restore publishes associated data and originals; v1 preserves templates',
      () async {
    final blob = attachmentBlob();
    final experiment = attachedExperiment();
    final plate = Plate(id: 'p', experimentId: experiment.id, name: 'Assay');
    final template =
        PlateTemplate.fromPlate(id: 't', name: 'Template', plate: plate);
    await deleted.save(DeletedExperiment(
        experiment: attachedExperiment(id: 'old', attachments: []),
        deletedAt: now,
        plate: null));
    final backup = EasyCheckBackup(
      schemaVersion: EasyCheckBackupService.currentSchemaVersion,
      exportedAt: now,
      experiments: [experiment],
      templates: [template],
      plates: [plate],
      attachmentFiles: {blob.digest: blob},
    );
    await recovery.recover(backup);
    expect((await experiments.loadExperiments()).single.toJson(),
        experiment.toJson());
    expect((await plates.loadPlate(experiment.id))!.toJson(), plate.toJson());
    expect(
        (await templates.loadTemplates()).single.toJson(), template.toJson());
    expect(await files.read(experiment.attachments.single),
        orderedEquals(blob.bytes));
    expect(await deleted.load(), isEmpty);

    await expectLater(
        recovery.recover(EasyCheckBackup(
          schemaVersion: backup.schemaVersion,
          exportedAt: now,
          experiments: [experiment],
          plates: [plate],
        )),
        throwsFormatException);
    expect(await files.read(experiment.attachments.single),
        orderedEquals(blob.bytes));

    await recovery.recover(EasyCheckBackup(
        schemaVersion: 1, exportedAt: now, experiments: [], plates: []));
    expect(await experiments.loadExperiments(), isEmpty);
    expect(await plates.loadPlate(experiment.id), isNull);
    await expectLater(
        files.read(experiment.attachments.single), throwsFormatException);
    expect((await templates.loadTemplates()).single.id, template.id);
  });
}
