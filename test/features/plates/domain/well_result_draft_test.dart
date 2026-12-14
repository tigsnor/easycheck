import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_result_draft.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/condition_review_fixture.dart';

void main() {
  final base = measuredPlate();
  final before = base.wells.first;
  final edited = before.copyWith(resultValue: -1.25, resultUnit: 'RFU');
  final draft = WellResultDraft.capture(base, edited)!;

  test('only a change confined to the result and its unit can be replayed', () {
    for (final mixed in [
      before,
      before.copyWith(note: 'draft'),
      edited.copyWith(note: 'draft'),
      edited.copyWith(groupId: null),
      edited.copyWith(role: WellRole.sample),
      edited.copyWith(excluded: true),
      edited.copyWith(replicateIndex: 2),
    ]) {
      expect(WellResultDraft.capture(base, mixed), isNull,
          reason: mixed.toJson().toString());
    }
    expect(draft.before.resultValue, 0);
    expect(draft.mine.resultValue, -1.25);
    expect(WellResultDraft.capture(base, before.copyWith(resultUnit: null)),
        isNotNull);
  });

  test('replay preserves server notes, history and other measurements', () {
    final other = replaceWell(base, 'H12', (w) => w.copyWith(resultValue: 19));
    final latest = replaceWell(
            other, 'A1', (w) => w.copyWith(resultValue: 3, note: 'server well'))
        .copyWith(
      notes: 'server plate',
      groups: [
        WellGroup.fromJson(
            {...base.groups.single.toJson(), 'notes': 'server group'})
      ],
      revisions: [
        PlateRevision(
            id: 'new', changedAt: DateTime.utc(2026), summary: 'server')
      ],
    );
    final expected = replaceWell(
        latest,
        'A1',
        (w) => w.copyWith(
            resultValue: edited.resultValue, resultUnit: edited.resultUnit));
    expect(draft.applyTo(latest)!.toJson(), expected.toJson());
    expect(latest.wells.first.resultValue, 3);
    expect(base.wells.first.resultValue, 0);
  });

  test(
      'an acknowledged result matches both value and unit irrespective of notes',
      () {
    expect(draft.alreadySaved(edited.copyWith(note: 'server')), isTrue);
    expect(draft.alreadySaved(edited.copyWith(resultUnit: null)), isFalse);
    expect(draft.alreadySaved(edited.copyWith(resultValue: 0)), isFalse);
  });

  test('changed conditions, assignment and exclusion block replay', () {
    final changes = {
      'group': before.copyWith(groupId: null),
      'role': before.copyWith(role: WellRole.blank),
      'cell': before.copyWith(cellCondition: const CellCondition(name: 'X')),
      'medium': before.copyWith(
          assayCondition: const AssayCondition(medium: 'Y', vehiclePercent: 0)),
      'concentration': before.copyWith(concentrationValue: null),
      'unit': before.copyWith(concentrationUnit: null),
      'volume': before.copyWith(volumeValue: null),
      'replicate': before.copyWith(replicateIndex: 2),
      'exclusion': before.copyWith(excluded: true),
    };
    for (final entry in changes.entries) {
      final latest = replaceWell(base, 'A1', (_) => entry.value);
      expect(draft.applyTo(latest), isNull, reason: entry.key);
    }
  });

  test('a group with the same id but changed metadata blocks replay', () {
    for (final field in ['name', 'compoundName', 'concentrationUnit']) {
      final changed = WellGroup.fromJson(
          {...base.groups.single.toJson(), field: 'changed'});
      expect(draft.applyTo(base.copyWith(groups: [changed])), isNull,
          reason: field);
    }
  });

  test(
      'wrong plate, experiment, grid dimensions or missing target block replay',
      () {
    expect(draft.applyTo(base.copyWith(id: 'other')), isNull);
    expect(draft.applyTo(base.copyWith(experimentId: 'other')), isNull);
    expect(
        draft.applyTo(
            base.copyWith(rowCount: 1, wells: base.wells.take(12).toList())),
        isNull);
    expect(draft.applyTo(base.copyWith(wells: base.wells.skip(1).toList())),
        isNull);
  });

  test('deleting a zero removes its unit and preserves later server notes', () {
    final cleared = before.copyWith(resultValue: null, resultUnit: null);
    final deletion = WellResultDraft.capture(base, cleared)!;
    final latest = replaceWell(base, 'A1', (w) => w.copyWith(note: 'keep'));
    expect(deletion.alreadySaved(before), isFalse);
    expect(deletion.alreadySaved(cleared), isTrue);
    expect(deletion.applyTo(latest)!.wells.first.toJson(),
        cleared.copyWith(note: 'keep').toJson());
  });
}
