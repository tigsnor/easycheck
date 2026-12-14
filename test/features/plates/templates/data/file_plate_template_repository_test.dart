import 'dart:io';

import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/templates/data/file_plate_template_repository.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late FilePlateTemplateRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('easycheck-templates-');
    repository = FilePlateTemplateRepository(rootDirectory: directory.path);
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test(
      'unowned records, account A and account B stay separate even with the same id',
      () async {
    FilePlateTemplateRepository scoped(String user) =>
        FilePlateTemplateRepository.forAccount(user * 64,
            rootDirectory: directory.path);
    final a = scoped('a'), b = scoped('b');
    await repository
        .saveTemplate(_template('same', 'previous', DateTime.utc(2026)));
    expect(await a.loadTemplates(), isEmpty);
    await a.saveTemplate(_template('same', 'A', DateTime.utc(2026)));
    expect(await b.loadTemplates(), isEmpty);
    await b.saveTemplate(_template('same', 'B', DateTime.utc(2026)));
    await b.deleteTemplate('same');
    expect((await scoped('a').loadTemplates()).single.name, 'A');
    expect((await repository.loadTemplates()).single.name, 'previous');
    expect(() => FilePlateTemplateRepository.forAccount('../'),
        throwsArgumentError);
  });

  test('persists, updates, sorts, and deletes templates', () async {
    final older = _template('older', 'Older', DateTime.utc(2026, 6, 10));
    final newer = _template('newer', 'Newer', DateTime.utc(2026, 6, 12));
    await repository.saveTemplate(older);
    await repository.saveTemplate(newer);

    expect((await repository.loadTemplates()).map((item) => item.id), [
      'newer',
      'older',
    ]);

    await repository.saveTemplate(
      PlateTemplate(
        id: newer.id,
        name: 'Renamed',
        createdAt: newer.createdAt,
        updatedAt: DateTime.utc(2026, 6, 13),
        rowCount: newer.rowCount,
        columnCount: newer.columnCount,
        wells: newer.wells,
        groups: newer.groups,
      ),
    );
    expect((await repository.loadTemplates()).first.name, 'Renamed');

    await repository.deleteTemplate('older');
    expect((await repository.loadTemplates()).single.id, 'newer');
  });
}

PlateTemplate _template(String id, String name, DateTime date) {
  return PlateTemplate.fromPlate(
    id: id,
    name: name,
    plate: Plate(id: 'plate-$id', experimentId: 'experiment-$id', name: name),
    createdAt: date,
  );
}
