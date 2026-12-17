import 'dart:convert';

import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_recovery.dart';
import 'package:easycheck/features/plates/domain/plate_result_import_service.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/condition_review_fixture.dart';

PlateRecovery _reopen(PlateRecovery draft) =>
    PlateRecovery.fromJson(jsonDecode(jsonEncode(draft.toJson())));

void main() {
  final a1 = WellPosition.fromLabel('A1');
  final a2 = WellPosition.fromLabel('A2');
  final a3 = WellPosition.fromLabel('A3');
  final at = DateTime.utc(2026, 12, 15);
  final base = measuredPlate();
  const importer = PlateResultImportService();
  final mine = importer.apply(
      plate: base,
      preview: importer.parseMatrix(text: '-1.5\t0\t2.75'),
      resultUnit: 'U');
  final batch = _reopen(PlateRecovery.capture(base, mine)!);

  test('replays only selected wells over the latest data and history', () {
    final server =
        replaceWell(base, 'H12', (w) => w.copyWith(resultValue: 7)).copyWith(
      notes: 'latest',
      revisions: [PlateRevision(id: 'r', changedAt: at, summary: 'server')],
      importHistory: [
        PlateResultImportRecord(
            id: 'i',
            sourceName: 'server',
            importedAt: at,
            valueCount: 1,
            resultUnit: 'U')
      ],
      groups: [
        WellGroup.fromJson({...base.groups.single.toJson(), 'notes': 'new'})
      ],
    );
    final latest = replaceWell(
        server,
        'A1',
        (w) => w.copyWith(
            note: 'server note',
            observations: [Observation(recordedAt: at, text: 'server memo')]));
    final restored = batch.applyTo(latest, {a1, a2})!;
    final wanted = replaceWell(
        replaceWell(latest, 'A1',
            (w) => w.copyWith(resultValue: -1.5, resultUnit: 'U')),
        'A2',
        (w) => w.copyWith(resultValue: 0, resultUnit: 'U'));
    expect(restored.toJson(), wanted.toJson());
    expect(latest.wellAt(a1).resultValue, 0);
    expect(batch.compare(restored).map((e) => e.alreadySaved),
        [true, true, false]);
    expect(batch.applyTo(restored, {a1, a3}), isNull);
    expect(batch.applyTo(latest, {}), isNull);
    expect(batch.applyTo(latest, {a2, WellPosition.fromLabel('H12')}), isNull);
  });

  test('keeps blocked and unselected edits with their original baseline', () {
    final changed = replaceWell(base, 'A1', (w) => w.copyWith(resultValue: 8));
    final items = batch.compare(changed);
    expect(items.map((e) => e.canApply), [false, true, true]);
    expect(items.first.reason, isNotEmpty);
    expect(batch.applyTo(changed, {a1, a2}), isNull);
    final latest = batch.applyTo(changed, {a2})!;
    final rest = _reopen(batch.remaining({a2})!);
    expect(rest.compare(latest).map((e) => e.mine.label), ['A1', 'A3']);
    expect(rest.compare(latest).first.before.resultValue, 0);
    expect(rest.applyTo(latest, {a1}), isNull);
    expect(rest.applyTo(latest, {a3})!.wellAt(a1).resultValue, 8);
    final finalDraft = _reopen(rest.remaining({a1})!);
    expect(finalDraft.toJson()['groups'], isEmpty);
    expect(finalDraft.remaining({a3}), isNull);
    expect(finalDraft.remaining({}), same(finalDraft));
  });

  test('retains cell and medium edits while checking new values per well', () {
    const cell = CellCondition(name: 'C');
    const medium = AssayCondition(medium: 'M', vehiclePercent: 0);
    final next = base.copyWith(wells: [
      for (final w in base.wells)
        w.copyWith(cellCondition: cell, assayCondition: medium)
    ]);
    final all = _reopen(PlateRecovery.capture(base, next)!);
    expect(all.compare(base), hasLength(96));
    expect(
        all.applyTo(base, base.wells.map((w) => w.position).toSet())!.toJson(),
        next.toJson());
    for (final updated in [
      base.wellAt(a1).copyWith(cellCondition: cell),
      base.wellAt(a1).copyWith(assayCondition: medium),
      base.wellAt(a1).copyWith(groupId: null),
      base.wellAt(a1).copyWith(excluded: true),
      base.wellAt(a1).copyWith(resultUnit: 'changed'),
      base.wellAt(a1).copyWith(volumeValue: null),
    ]) {
      final latest = replaceWell(base, 'A1', (_) => updated);
      expect(all.applyTo(latest, {a1}), isNull);
      expect(batch.applyTo(latest, {a1}), isNull);
      expect(all.applyTo(latest, {a2})!.wellAt(a2).cellCondition, cell);
    }
  });

  test('group definitions must be known and unchanged at both ends', () {
    final changed =
        WellGroup.fromJson({...base.groups.single.toJson(), 'name': 'new'});
    final latest = base.copyWith(groups: [changed]);
    expect(batch.applyTo(latest, {a1}), isNull);
    final copied =
        _reopen(PlateRecovery.capture(base, mine.copyWith(groups: [changed]))!);
    expect(copied.compare(base).first.canApply, isFalse);
    expect(copied.applyTo(base, {a1}), isNull);
    final assigned = replaceWell(base, 'A2', (w) => w.copyWith(groupId: 'g'));
    final assign = _reopen(PlateRecovery.capture(base, assigned)!);
    expect(assign.applyTo(base, {a2})!.wellAt(a2).groupId, 'g');
    expect(assign.applyTo(latest, {a2}), isNull);
  });

  test('rejects wrong experiments, malformed layouts and closed or new rounds',
      () {
    final next = base.startNextRound(label: 'next', startedAt: at);
    final nextEdit = replaceWell(next, 'A1', (w) => w.copyWith(resultValue: 1));
    final second = _reopen(PlateRecovery.capture(next, nextEdit)!);
    final alternate = base.startNextRound(
        label: 'next', startedAt: at.add(const Duration(minutes: 1)));
    expect(second.applyTo(alternate, {a1}), isNull);
    expect(second.applyTo(next, {a1})!.toJson(), nextEdit.toJson());
    for (final invalid in [
      base.copyWith(id: 'other'),
      base.copyWith(experimentId: 'other'),
      base.copyWith(wells: [...base.wells.skip(1)]),
      base.copyWith(wells: [base.wellAt(a2), ...base.wells.skip(1)]),
      base.copyWith(groups: const []),
      next,
      next.roundAt(1),
    ]) {
      expect(PlateRecovery.capture(base, invalid), isNull);
      expect(batch.applyTo(invalid, {a1}), isNull);
    }
    expect(PlateRecovery.capture(base, base), isNull);
  });

  test('old notes and observations stay private and appends are idempotent',
      () {
    final old = Observation(recordedAt: at, text: 'old observation');
    final added = Observation(
        recordedAt: at.add(const Duration(minutes: 2)), text: 'new');
    final original = replaceWell(base, 'A1',
        (w) => w.copyWith(note: 'private note', observations: [old]));
    final edit = replaceWell(
        original, 'A1', (w) => w.copyWith(observations: [old, added]));
    final draft = _reopen(PlateRecovery.capture(original, edit)!);
    final encoded = jsonEncode(draft.toJson());
    expect(encoded, isNot(contains('private note')));
    expect(encoded, isNot(contains('old observation')));
    final other = Observation(
        recordedAt: at.add(const Duration(minutes: 1)), text: 'other');
    final latest = replaceWell(
        original, 'A1', (w) => w.copyWith(observations: [old, other]));
    final merged = draft.applyTo(latest, {a1})!;
    expect(merged.wellAt(a1).observations.map((o) => o.text),
        ['old observation', 'other', 'new']);
    expect(draft.compare(merged).single.alreadySaved, isTrue);
    expect(draft.applyTo(merged, {a1}), isNull);
    expect(PlateRecovery.capture(original, base), isNull);
    final collision = replaceWell(
        original,
        'A1',
        (w) => w.copyWith(observations: [
              old,
              Observation(recordedAt: added.recordedAt, text: 'other')
            ]));
    expect(draft.applyTo(collision, {a1}), isNull);
  });

  test('preserves explicit clears, never replays exclusions or changed notes',
      () {
    final original = replaceWell(base, 'A1', (w) => w.copyWith(note: 'old'));
    final cleared = replaceWell(original, 'A1',
        (w) => w.copyWith(resultUnit: null, resultValue: null, note: ''));
    final draft = _reopen(PlateRecovery.capture(original, cleared)!);
    expect(draft.applyTo(original, {a1})!.toJson(), cleared.toJson());
    expect(draft.applyTo(base, {a1}), isNull);
    for (final well in [
      base.wellAt(a1).copyWith(excluded: true),
      base.wellAt(a1).copyWith(resultTarget: true),
    ]) {
      final edit = replaceWell(base, 'A1', (_) => well);
      final change = _reopen(PlateRecovery.capture(base, edit)!);
      expect(change.compare(base).single.canApply, isFalse);
      expect(change.applyTo(base, {a1}), isNull);
    }
  });

  test('malformed or incomplete drafts cannot silently change a well', () {
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (json) => json['version'] = 0,
      (json) => json['round'] = 2,
      (json) => json['plateId'] = '',
      (json) => json['groups'].clear(),
      (json) => json['groups']['g'] = 'invalid',
      (json) => json['edits'] = [],
      (json) => json['edits'].add(json['edits'][0]),
      (json) => json['edits'][0]['mine']['columnIndex'] = 1,
      (json) => json['edits'][0]['mine']['rowIndex'] = -1,
      (json) => json['edits'][0]['mine']['role'] = 'unknown',
      (json) => json['edits'][0]['mine']['volumeUnit'] = null,
      (json) => json['edits'][0]['mine']['resultValue'] = double.nan,
      (json) => json['edits'][0]['mine']['volumeValue'] = -1,
      (json) => json['edits'][0]['mine'].remove('excluded'),
    ]) {
      final raw =
          jsonDecode(jsonEncode(batch.toJson())) as Map<String, dynamic>;
      mutate(raw);
      expect(() => PlateRecovery.fromJson(raw), throwsFormatException);
    }
  });
}
