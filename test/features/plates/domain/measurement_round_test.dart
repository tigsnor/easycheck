import 'dart:convert';

import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_analysis_service.dart';
import 'package:easycheck/features/plates/domain/well_result_draft.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime.parse('2026-12-14T15:20:00.123456+09:00');
  final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  final first = base.copyWith(wells: [
    base.wells.first.copyWith(
        resultValue: 0,
        resultUnit: 'U',
        observations: [Observation(recordedAt: at, text: 'saved')]),
    base.wells[1].copyWith(resultValue: -5, excluded: true),
    ...base.wells.skip(2),
  ], importHistory: [
    PlateResultImportRecord(
        id: 'old',
        sourceName: 'original',
        importedAt: at,
        valueCount: 2,
        resultUnit: 'U')
  ]);
  final next = first.startNextRound(label: '  Afternoon  ', startedAt: at);
  final current = next.copyWith(wells: [
    next.wells.first.copyWith(resultValue: -2),
    ...next.wells.skip(1)
  ]);

  test(
      'new round preserves old values, notes, relevant positions and units, isolates import and analysis',
      () {
    expect(next.roundTitle, '2회차 · Afternoon');
    expect(next.roundStartedAt, DateTime.utc(2026, 12, 14, 6, 20, 0, 123));
    expect(next.wells.first.observations.single.text, 'saved');
    expect(next.wells.first.resultUnit, 'U');
    expect(next.wells[1].excluded, isTrue);
    expect(next.wells.every((w) => w.resultValue == null), isTrue);
    expect(next.missingResults().single.label, 'A1');
    expect(next.importHistory, isEmpty);
    expect(next.roundAt(1).importHistory.single.id, 'old');
    expect(current.resultProgress,
        (target: 1, entered: 1, excluded: 1, unused: 94));
    expect(first.wells.first.resultValue, 0);
    const analysis = PlateAnalysisService();
    expect(analysis.analyze(current).series.single.rawMean, -2);
    expect(analysis.analyze(next).measuredWellCount, 0);
    expect(analysis.analyze(current.roundAt(1)).measuredWellCount, 2);
    expect(current.roundAt(1).wells[1].resultValue, -5);
    expect(() => current.roundAt(0), throwsRangeError);
    expect(() => current.roundAt(3), throwsRangeError);
    expect(
        () => next.startNextRound(label: '', startedAt: at), throwsStateError);
    expect(() => current.roundAt(1).startNextRound(label: '', startedAt: at),
        throwsStateError);
    final template = PlateTemplate.fromPlate(
        id: 't', name: 'T', plate: current, includeNotes: true);
    expect(template.wells.first.isUsed, isFalse);
    expect(template.wells.first.resultUnit, isNull);
  });

  test(
      'three rounds round-trip exactly without nested archives, stale draft and cross-round restore are blocked',
      () {
    final snap = PlateSnapshot.fromPlate(current);
    final revision = PlateRevision(
        id: 'r',
        changedAt: at,
        summary: 'edit',
        snapshot: snap,
        roundNumber: 2);
    final third = current.copyWith(revisions: [revision]).startNextRound(
        label: '', startedAt: at.add(const Duration(days: 1)));
    final restored = Plate.fromJson(jsonDecode(jsonEncode(third.toJson())));
    expect(restored.roundTitle, '3회차');
    expect(restored.roundAt(2).roundLabel, 'Afternoon');
    expect(restored.roundAt(2).wells.first.resultValue, -2);
    expect(restored.roundAt(1).wells.first.resultValue, 0);
    expect(restored.toJson(), third.toJson());
    expect('previousRounds'.allMatches(jsonEncode(restored.toJson())),
        hasLength(1));
    expect(() => restored.restoreRevision(revision), throwsStateError);
    expect(
        next.restoreRevision(revision).roundAt(1).wells.first.resultValue, 0);
    final draft = WellResultDraft.capture(
        current, current.wells.first.copyWith(resultValue: 10))!;
    expect(draft.applyTo(restored), isNull);
    expect(draft.applyTo(current.roundAt(1)), isNull);
    expect(draft.applyTo(current)!.roundAt(1).wells.first.resultValue, 0);
  });

  test(
      'reject corrupt round payloads instead of silently discarding archived records',
      () {
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (json) => json['previousRounds'] = null,
      (json) => json['previousRounds'] = [],
      (json) => json.remove('roundLabel'),
      (json) => json.remove('roundStartedAt'),
      (json) => json['roundStartedAt'] = '2026-02-30T00:00:00.000Z',
      (json) => json['previousRounds'][0]['snapshot']['wells'].removeLast(),
      (json) => json['previousRounds'][0]['snapshot']['previousRounds'] = [],
      (json) => json['previousRounds'][0]['snapshot'] =
          PlateSnapshot.fromPlate(base).toJson(),
    ]) {
      final raw = jsonDecode(jsonEncode(next.toJson())) as Map<String, dynamic>;
      mutate(raw);
      expect(() => Plate.fromJson(raw), throwsFormatException);
    }
  });
}
