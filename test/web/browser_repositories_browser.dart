@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:easycheck/features/experiments/data/deleted_experiment_repository.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/data/browser_repositories.dart';
import 'package:easycheck/shared/data/browser_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const experiments = BrowserExperimentRepository();
  const plates = BrowserPlateRepository();
  const templates = BrowserPlateTemplateRepository();
  const deleted = BrowserDeletedExperimentRepository();

  Experiment experiment(String id, int day) => Experiment(
      id: id,
      title: id,
      createdAt: DateTime.utc(2026, 12, day),
      updatedAt: DateTime.utc(2026, 12, day));

  setUp(() => BrowserStore.write([
        BrowserStore.experiments,
        BrowserStore.plates,
        BrowserStore.templates,
        BrowserStore.deleted
      ], (tx) {
        for (final name in [
          BrowserStore.experiments,
          BrowserStore.plates,
          BrowserStore.templates,
          BrowserStore.deleted
        ]) {
          tx.objectStore(name).clear();
        }
      }));

  test('concurrent saves preserve each experiment and order by latest edit',
      () async {
    final a = experiment('first', 1);
    final b = experiment('second', 2);
    await Future.wait(
        [experiments.saveExperiment(a), experiments.saveExperiment(b)]);
    final records = await const BrowserExperimentRepository().loadExperiments();
    expect(records.map((e) => e.toJson()), [b.toJson(), a.toJson()]);

    final edited = experiment(a.id, 3);
    await experiments.saveExperiment(edited);
    expect(
        (await experiments.loadExperiments()).map((e) => e.id), [a.id, b.id]);
    await experiments.deleteExperiment(a.id);
    expect((await experiments.loadExperiments()).single.id, b.id);
  });

  test(
      'plate, template and deletion snapshot retain well data across connections',
      () async {
    final e = experiment('note', 3);
    final empty = Plate(id: 'p', experimentId: e.id, name: 'Plate');
    final plate = empty.copyWith(wells: [
      empty.wells.first.copyWith(resultValue: 0, resultUnit: 'RFU'),
      ...empty.wells.skip(1)
    ]);
    expect(await plates.loadPlate(e.id), isNull);
    await plates.savePlate(plate);
    expect((await plates.loadPlate(e.id))!.toJson(), plate.toJson());
    final template = PlateTemplate.fromPlate(id: 't', name: 'T', plate: plate);
    await templates.saveTemplate(template);
    expect(
        (await templates.loadTemplates()).single.toJson(), template.toJson());
    final entry =
        DeletedExperiment(experiment: e, plate: plate, deletedAt: e.updatedAt);
    await deleted.save(entry);
    await plates.deletePlate(e.id);
    expect(await plates.loadPlate(e.id), isNull);
    expect((await deleted.load()).single.toJson(), entry.toJson());
    await templates.deleteTemplate(template.id);
    await deleted.remove(e.id);
    expect(await templates.loadTemplates(), isEmpty);
    expect(await deleted.load(), isEmpty);
  });

  test(
      'an aborted multi-store transaction leaves the pre-existing records intact',
      () async {
    final e = experiment('original', 1);
    final p = Plate(id: 'p', experimentId: e.id, name: 'P');
    await experiments.saveExperiment(e);
    await plates.savePlate(p);
    await expectLater(
        BrowserStore.write([BrowserStore.experiments, BrowserStore.plates],
            (tx) {
          tx.objectStore(BrowserStore.experiments).clear();
          // An add with the already occupied key fails asynchronously.
          tx.objectStore(BrowserStore.plates).add('duplicate'.toJS, e.id.toJS);
        }),
        throwsStateError);
    expect((await experiments.loadExperiments()).single.id, e.id);
    expect((await plates.loadPlate(e.id))!.id, p.id);
  });
}
