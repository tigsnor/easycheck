import 'dart:ui' show Color;

import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/templates/domain/default_plate_templates.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps setup fields but removes notes and measured results by default',
      () {
    final plate = Plate(
      id: 'plate-source',
      experimentId: 'experiment-source',
      name: 'Source plate',
      notes: 'private plate note',
      wells: [
        const Well(
          position: WellPosition(rowIndex: 0, columnIndex: 0),
          role: WellRole.treatment,
          concentrationValue: 10,
          volumeValue: 100,
          note: 'private well note',
          resultValue: 1.25,
          resultUnit: 'OD',
          excluded: true,
        ),
      ],
    );

    final template = PlateTemplate.fromPlate(
      id: 'template-1',
      name: 'CCK-8 template',
      plate: plate,
      createdAt: DateTime.utc(2026, 6, 12),
    );
    final instantiated = template.instantiate(
      plateId: 'plate-target',
      experimentId: 'experiment-target',
    );
    final well = instantiated.wells.single;

    expect(instantiated.id, 'plate-target');
    expect(instantiated.experimentId, 'experiment-target');
    expect(well.concentrationValue, 10);
    expect(well.volumeValue, 100);
    expect(well.note, isEmpty);
    expect(instantiated.notes, isEmpty);
    expect(template.hasNotes, isFalse);
    expect(template.toJson().toString(), isNot(contains('private')));
    expect(plate.notes, 'private plate note');
    expect(plate.wells.single.note, 'private well note');
    expect(well.resultValue, isNull);
    expect(well.resultUnit, isNull);
    expect(well.excluded, isFalse);
  });

  test(
      'group-only notes also require opt-in and are recognised on legacy templates',
      () {
    const group = WellGroup(
        id: 'g',
        name: 'group',
        shortLabel: 'G',
        color: Color(0xFFAABBCC),
        notes: 'private');
    final plate =
        Plate(id: 'p', experimentId: 'e', name: 'source', groups: [group]);
    PlateTemplate make(bool include) => PlateTemplate.fromPlate(
        id: 'template', name: 'template', plate: plate, includeNotes: include);
    final clean = make(false);
    expect(clean.groups.single.toJson(), {...group.toJson(), 'notes': ''});
    expect(clean.hasNotes, isFalse);
    final explicit = PlateTemplate.fromJson(make(true).toJson());
    expect(explicit.hasNotes, isTrue);
    expect(explicit.groups.single.notes, 'private');
  });

  test('explicit notes survive storage, rename and reuse without results', () {
    final plate =
        Plate(id: 'p', experimentId: 'e', name: 'source', notes: 'plate note');
    final template = PlateTemplate.fromPlate(
      id: 'template',
      name: 'original',
      includeNotes: true,
      plate: plate.copyWith(wells: [
        plate.wells.first.copyWith(
            note: 'well note',
            resultValue: 0,
            resultUnit: 'unit',
            excluded: true),
        ...plate.wells.skip(1),
      ]),
    );
    final loaded = PlateTemplate.fromJson(template.toJson());
    expect(loaded.hasNotes, isTrue);
    final reused = loaded
        .copyWith(name: 'renamed')
        .instantiate(plateId: 'p2', experimentId: 'e2');
    expect(reused.notes, 'plate note');
    expect(reused.wells.first.note, 'well note');
    expect(reused.wells.first.resultValue, isNull);
    expect(reused.wells.first.resultUnit, isNull);
    expect(reused.wells.first.excluded, isFalse);
  });

  test('renames a template while preserving the captured plate setup', () {
    final template = PlateTemplate.fromPlate(
      id: 'template-rename',
      name: 'Original name',
      plate:
          Plate(id: 'plate-source', experimentId: 'experiment', name: 'Plate'),
      createdAt: DateTime.utc(2026, 6, 12),
    );

    final renamed = template.copyWith(
      name: 'Renamed template',
      updatedAt: DateTime.utc(2026, 6, 16),
    );

    expect(renamed.id, template.id);
    expect(renamed.name, 'Renamed template');
    expect(renamed.createdAt, template.createdAt);
    expect(renamed.updatedAt, DateTime.utc(2026, 6, 16));
    expect(renamed.wells, template.wells);
    expect(renamed.groups, template.groups);
  });

  test('provides a CCK-8 default template with triplicate setup wells', () {
    final template = DefaultPlateTemplates.all.single;
    final plate = template.instantiate(
      plateId: 'plate-default',
      experimentId: 'experiment-default',
    );

    expect(template.name, contains('CCK-8'));
    expect(template.groups.map((group) => group.shortLabel),
        containsAll(['BLK', 'VC', 'A', 'B']));
    expect(
      plate
          .wellAt(const WellPosition(rowIndex: 0, columnIndex: 6))
          .concentrationValue,
      100,
    );
    expect(
      plate
          .wellAt(const WellPosition(rowIndex: 7, columnIndex: 11))
          .concentrationValue,
      0,
    );
    expect(plate.wellAt(const WellPosition(rowIndex: 0, columnIndex: 0)).role,
        WellRole.blank);
  });

  test('keeps saved templates before default examples and avoids duplicate ids',
      () {
    final saved = DefaultPlateTemplates.all.single.copyWith(name: '내 기본 템플릿');
    final merged = DefaultPlateTemplates.mergeWithSaved([saved]);

    expect(merged, hasLength(1));
    expect(merged.single.name, '내 기본 템플릿');
  });
}
