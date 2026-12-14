import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/templates/data/plate_template_repository.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/services/document_exchange_service.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';

class FakePlateRepository implements PlateRepository {
  Plate? plate;
  int saveCount = 0;
  bool failNextSave = false;
  bool failNextLoad = false;

  @override
  Future<void> deletePlate(String experimentId) async {
    plate = null;
  }

  @override
  Future<Plate?> loadPlate(String experimentId) async {
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('simulated load failure');
    }
    return plate;
  }

  @override
  Future<void> savePlate(Plate plate) async {
    saveCount++;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('simulated save failure');
    }
    this.plate = plate;
  }
}

class _ConflictingPlateRepository extends FakePlateRepository {
  bool conflict = true;

  @override
  Future<void> savePlate(Plate plate) async {
    if (conflict) {
      saveCount++;
      throw const PlateWriteConflict();
    }
    await super.savePlate(plate);
  }
}

class FakePlateTemplateRepository implements PlateTemplateRepository {
  final List<PlateTemplate> templates = [];

  @override
  Future<void> deleteTemplate(String id) async {
    templates.removeWhere((template) => template.id == id);
  }

  @override
  Future<List<PlateTemplate>> loadTemplates() async => [...templates];

  @override
  Future<void> saveTemplate(PlateTemplate template) async {
    final index = templates.indexWhere((item) => item.id == template.id);
    if (index == -1) {
      templates.add(template);
    } else {
      templates[index] = template;
    }
  }
}

void main() {
  for (final unit in ['RFU', 'RLU', 'OD570', 'OD450', '']) {
    testWidgets(
        'bulk import preserves explicit unit "$unit" without stale wavelength',
        (tester) async {
      final repository = FakePlateRepository()
        ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
      await tester.pumpWidget(MaterialApp(
          home: PlateEditorScreen(experimentId: 'e', repository: repository)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
          find.byKey(const ValueKey('bulk-result-import-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
      await tester.pumpAndSettle();
      final matrix = find.byKey(const ValueKey('bulk-result-matrix-field'));
      await tester.enterText(matrix, 'A\t0.82\t0.79');
      final unitField = find.byKey(const ValueKey('bulk-result-unit-field'));
      await tester.ensureVisible(unitField);
      await tester.enterText(unitField, unit);
      await tester.pumpAndSettle();
      expect(
          tester.widget<TextField>(matrix).controller!.text, 'A\t0.82\t0.79');
      final wavelength = tester.widget<TextField>(
          find.byKey(const ValueKey('bulk-result-wavelength-field')));
      expect(wavelength.controller!.text, isEmpty);
      expect(wavelength.enabled, isFalse);
      expect(find.text(unit.isEmpty ? '단위 없음' : '적용 단위: $unit'), findsWidgets);
      final open = find.byKey(const ValueKey('open-full-import-preview'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('적용 후: 0.82 ${unit.isEmpty ? '(단위 없음)' : unit}'),
          findsOneWidget);
      expect(repository.saveCount, 0);
      await tester.tap(find.byKey(const ValueKey('close-import-preview')));
      await tester.pumpAndSettle();
      final apply = find.byKey(const ValueKey('apply-bulk-results-button'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(repository.plate!.wells[0].resultValue, 0.82);
      expect(repository.plate!.wells[1].resultValue, 0.79);
      expect(repository.plate!.wells[0].resultUnit, unit.isEmpty ? null : unit);
      expect(repository.plate!.importHistory.single.resultUnit, unit);
    });
  }

  testWidgets(
      'switching back to OD retains explicitly entered wavelength and matrix',
      (tester) async {
    final repository = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('bulk-result-matrix-field')), 'A\t0.82');
    final unit = find.byKey(const ValueKey('bulk-result-unit-field'));
    await tester.enterText(unit, 'OD');
    await tester.pumpAndSettle();
    expect(find.text('적용 단위: OD'), findsOneWidget);
    final wavelength =
        find.byKey(const ValueKey('bulk-result-wavelength-field'));
    await tester.ensureVisible(wavelength);
    await tester.enterText(wavelength, '570');
    await tester.enterText(unit, 'RFU');
    await tester.pumpAndSettle();
    expect(find.text('적용 단위: RFU'), findsOneWidget);
    await tester.enterText(unit, 'od');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(wavelength).enabled, isTrue);
    expect(find.text('적용 단위: OD570'), findsOneWidget);
    final apply = find.byKey(const ValueKey('apply-bulk-results-button'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(repository.plate!.wells[0].resultValue, 0.82);
    expect(repository.plate!.wells[0].resultUnit, 'OD570');
  });

  testWidgets(
      'full import preview is read only, refreshes units and matches saved values',
      (tester) async {
    final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    final wells = base.wells.toList();
    wells[0] = wells[0].copyWith(resultValue: 0.5, resultUnit: 'OD450');
    wells[1] =
        wells[1].copyWith(resultValue: 0.9, resultUnit: 'RFU', note: 'keep');
    wells[95] =
        wells[95].copyWith(resultValue: 9, resultUnit: 'OD450', excluded: true);
    final repository = FakePlateRepository()
      ..plate = base.copyWith(wells: wells);
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('bulk-result-matrix-field')),
        'A\t0.5\nH\t${List.filled(11, '').join('\t')}\t0.82');
    await tester.pumpAndSettle();
    final unit = find.byKey(const ValueKey('bulk-result-unit-field'));
    expect(tester.widget<TextField>(unit).controller!.text, isEmpty);
    await tester.enterText(unit, 'OD');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('bulk-result-wavelength-field')), '450');
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('open-full-import-preview'));
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('import-preview-grid')), findsOneWidget);
    expect(find.text('신규 0개 · 덮어쓰기 1개 · 동일 1개 · 유지 94개'), findsWidgets);
    expect(repository.saveCount, 0);
    await tester.tap(find.byKey(const ValueKey('close-import-preview')));
    await tester.pumpAndSettle();
    final wavelength =
        find.byKey(const ValueKey('bulk-result-wavelength-field'));
    await tester.ensureVisible(wavelength);
    await tester.enterText(wavelength, '570');
    await tester.pumpAndSettle();
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('신규 0개 · 덮어쓰기 2개 · 동일 0개 · 유지 94개'), findsWidgets);
    expect(find.text('현재: 0.5 OD450'), findsOneWidget);
    expect(find.text('적용 후: 0.5 OD570'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close-import-preview')));
    await tester.pumpAndSettle();
    final apply = find.byKey(const ValueKey('apply-bulk-results-button'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(repository.saveCount, 0);
    expect(repository.plate!.wells[95].resultValue, 9);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.tap(find.text('덮어쓰기'));
    await tester.pumpAndSettle();
    expect(find.text('측정 후 조건 정정'), findsOneWidget);
    expect(repository.saveCount, 0);
    await tester.enterText(
        find.byKey(const ValueKey('condition-correction-reason')),
        'reader 파장 기록 정정');
    await tester
        .tap(find.byKey(const ValueKey('confirm-condition-correction')));
    await tester.pumpAndSettle();
    expect(repository.saveCount, 1);
    expect(repository.plate!.wells[0].resultValue, 0.5);
    expect(repository.plate!.wells[0].resultUnit, 'OD570');
    expect(repository.plate!.wells[95].resultValue, 0.82);
    expect(repository.plate!.wells[95].resultUnit, 'OD570');
    expect(repository.plate!.wells[95].excluded, isTrue);
    expect(repository.plate!.wells[1].toJson(), wells[1].toJson());
  });

  testWidgets(
      'requires resolving ambiguous headers before full preview and import',
      (tester) async {
    final repository = FakePlateRepository();
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('bulk-result-matrix-field')), '1\t2');
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('open-full-import-preview'));
    expect(tester.widget<OutlinedButton>(open).onPressed, isNull);
    expect(
        tester
            .widget<FilledButton>(
                find.byKey(const ValueKey('apply-bulk-results-button')))
            .onPressed,
        isNull);
    final header = find.byKey(const ValueKey('bulk-result-header-mode'));
    await tester.ensureVisible(header);
    await tester.tap(header);
    await tester.pumpAndSettle();
    await tester.tap(find.text('첫 행부터 측정값').last);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(open).onPressed, isNotNull);
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('적용 후: 1.0 (단위 없음)'), findsOneWidget);
    expect(repository.saveCount, 1); // Only the initial empty Plate creation.
  });

  testWidgets('drag selection assigns a group only to the selected rectangle',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    final gesture = await tester
        .startGesture(tester.getCenter(find.byKey(const ValueKey('well-A1'))));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture
        .moveTo(tester.getCenter(find.byKey(const ValueKey('well-C3'))));
    await tester.pump();
    expect(find.text('9개 well 선택됨 · A1–C3'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(repository.saveCount, 0);
    await tester.ensureVisible(
        find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();
    expect(find.text('9개 well 그룹 지정'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '그룹명'), 'Drag group');
    await tester.tap(find.byKey(const ValueKey('confirm-selected-group')));
    await tester.pumpAndSettle();
    expect(
        repository.plate!.wells
            .where((w) => w.groupId != null)
            .map((w) => w.label)
            .toSet(),
        {'A1', 'A2', 'A3', 'B1', 'B2', 'B3', 'C1', 'C2', 'C3'});
    expect(find.byKey(const ValueKey('start-range-action')), findsNothing);
    expect(find.byKey(const ValueKey('plate-scroll-mode')), findsNothing);
    expect(find.byKey(const ValueKey('plate-drag-selection')), findsNothing);
  });

  testWidgets(
      'selected entry keeps its targets and suggests saved units on reopen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    final gesture = await tester
        .startGesture(tester.getCenter(find.byKey(const ValueKey('well-A1'))));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture
        .moveTo(tester.getCenter(find.byKey(const ValueKey('well-B2'))));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('4개 well 선택됨 · A1–B2'), findsOneWidget);
    final action = find.byKey(const ValueKey('sequential-results-action'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('A1 · 결과 연속 입력'), findsOneWidget);

    Future<void> save(String value) async {
      await tester.enterText(
          find.byKey(const ValueKey('sequential-value')), value);
      final next = find.byKey(const ValueKey('sequential-save-next'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
    }

    await tester.enterText(
        find.byKey(const ValueKey('sequential-unit')), 'RFU');
    await save('1');
    expect(find.text('A2 · 결과 연속 입력'), findsOneWidget);
    final skip = find.byKey(const ValueKey('sequential-skip'));
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(find.text('B1 · 결과 연속 입력'), findsOneWidget);
    await save('2');
    expect(find.text('B2 · 결과 연속 입력'), findsOneWidget);
    await save('3');
    expect(find.text('이번 입력 · 저장 3개 · 건너뜀 1개'), findsOneWidget);
    expect(find.byKey(const ValueKey('sequential-value')), findsNothing);
    expect(repository.saveCount, 3);
    expect(
        repository.plate!.wells
            .where((w) => w.resultValue != null)
            .map((w) => w.label),
        ['A1', 'B1', 'B2']);
    expect(
        repository.plate!.wells
            .where((w) => w.resultValue != null)
            .every((w) => w.resultUnit == 'RFU'),
        isTrue);
    expect(repository.plate!.revisions.length, 3);

    await tester.ensureVisible(find.byKey(const ValueKey('well-A3')));
    await tester.tap(find.byKey(const ValueKey('well-A3')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('A3 · 결과 연속 입력'), findsOneWidget);
    final unit = find.byKey(const ValueKey('sequential-unit'));
    expect(tester.widget<TextField>(unit).controller!.text, isEmpty);
    final recent = find.byKey(const ValueKey('sequential-unit-RFU'));
    await tester.ensureVisible(recent);
    await tester.tap(recent);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(unit).controller!.text, 'RFU');
    expect(repository.saveCount, 3);
  });

  testWidgets('continuous entry persists each well, retries and supports undo',
      (tester) async {
    final repository = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('well-A2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sequential-results-menu')));
    await tester.pumpAndSettle();
    expect(find.text('A2 · 결과 연속 입력'), findsOneWidget);
    repository.failNextSave = true;
    await tester.enterText(find.byKey(const ValueKey('sequential-value')), '0');
    final next = find.byKey(const ValueKey('sequential-save-next'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sequential-save-error')), findsOneWidget);
    expect(repository.plate!.wells[1].resultValue, isNull);
    expect(repository.plate!.revisions, isEmpty);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(repository.plate!.wells[1].resultValue, 0);
    expect(find.text('A3 · 결과 연속 입력'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('sequential-value')), '2');
    final close = find.byKey(const ValueKey('sequential-save-close'));
    await tester.ensureVisible(close);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(repository.plate!.wells[0].resultValue, isNull);
    expect(repository.plate!.wells[1].resultValue, 0);
    expect(repository.plate!.wells[2].resultValue, 2);
    expect(repository.plate!.revisions.map((r) => r.summary),
        ['결과 연속 입력: A2', '결과 연속 입력: A3']);
    expect(find.text('1개 well 선택됨 · A3'), findsOneWidget);
    expect(find.text('이번 입력 · 저장 2개 · 건너뜀 0개'), findsOneWidget);
    await tester.tap(find.byTooltip('마지막 Plate 변경 실행 취소'));
    await tester.pumpAndSettle();
    expect(repository.plate!.wells[1].resultValue, 0);
    expect(repository.plate!.wells[2].resultValue, isNull);
  });

  testWidgets(
      'rejects invalid numeric edits and preserves exact values and roles',
      (tester) async {
    final plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    final wells = plate.wells.toList();
    wells[0] = wells[0].copyWith(
        resultValue: 0.123456789123,
        concentrationValue: 0,
        role: WellRole.blank);
    final repository = FakePlateRepository()
      ..plate = plate.copyWith(wells: wells);
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('well-result-value-field'));
    expect(tester.widget<TextField>(input).controller!.text, '0.123456789123');
    for (final value in ['oops', 'NaN', 'Infinity']) {
      await tester.enterText(input, value);
      await tester
          .ensureVisible(find.byKey(const ValueKey('save-well-record-button')));
      await tester.tap(find.byKey(const ValueKey('save-well-record-button')));
      await tester.pumpAndSettle();
      expect(find.text('유한한 숫자를 입력해주세요.'), findsOneWidget);
      expect(repository.saveCount, 0);
      expect(repository.plate!.wells.first.resultValue, 0.123456789123);
    }
    await tester.enterText(input, '0.123456789123');
    await tester
        .ensureVisible(find.byKey(const ValueKey('save-well-record-button')));
    await tester.tap(find.byKey(const ValueKey('save-well-record-button')));
    await tester.pumpAndSettle();
    expect(repository.plate!.wells.first.resultValue, 0.123456789123);
    expect(repository.plate!.wells.first.role, WellRole.blank);
  });

  testWidgets('a failed plate save blocks exit and preserves its retry draft',
      (tester) async {
    final repository = FakePlateRepository();
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => PlateEditorScreen(
                                  experimentId: 'e', repository: repository))),
                      child: const Text('Open plate')),
                ))));
    await tester.tap(find.text('Open plate'));
    await tester.pumpAndSettle();
    repository.failNextSave = true;
    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('well-result-value-field')), '1.23');
    await tester
        .ensureVisible(find.byKey(const ValueKey('save-well-record-button')));
    await tester.tap(find.byKey(const ValueKey('save-well-record-button')));
    await tester.pumpAndSettle();
    final editButton = find.descendant(
        of: find.byKey(const ValueKey('edit-selected-well-action')),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    expect(tester.widget<ButtonStyleButton>(editButton).onPressed, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('저장되지 않은 Plate 변경이 있습니다'), findsOneWidget);
    await tester.tap(find.text('계속 확인'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 저장'));
    await tester.pumpAndSettle();
    expect(repository.plate!.wells.first.resultValue, 1.23);
    expect(find.text('Open plate'), findsOneWidget);
  });

  testWidgets('shows Plate load failure in place and retries', (tester) async {
    final repository = FakePlateRepository()..failNextLoad = true;
    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-load-retry',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Plate를 불러오지 못했습니다'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-plate-load')), findsOneWidget);
    expect(find.textContaining('simulated load failure'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('retry-plate-load')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('plate-grid')), findsOneWidget);
    expect(find.textContaining('Plate를 불러오지 못했습니다'), findsNothing);
  });

  testWidgets('shows completed experiment plates without editing controls', (
    tester,
  ) async {
    final repository = FakePlateRepository()
      ..plate = Plate(
        id: 'plate-read-only',
        experimentId: 'experiment-read-only',
        name: 'Completed Plate',
      );

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-read-only',
          experimentTitle: 'Completed experiment',
          repository: repository,
          readOnly: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('읽기 전용 Plate'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bulk-result-import-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('plate-context-action-bar')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('plate-results-progress')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    expect(find.text('현재 Plate를 템플릿으로 저장'), findsNothing);
    expect(find.byKey(const ValueKey('bulk-result-import-menu')), findsNothing);
    expect(find.byKey(const ValueKey('sequential-results-menu')), findsNothing);
    expect(find.text('Plate 전체 내보내기'), findsOneWidget);
    expect(repository.saveCount, 0);
  });

  testWidgets('creates an empty plate without saving example data', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          experimentTitle: 'Drug A CCK-8',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Drug A CCK-8'), findsOneWidget);
    expect(find.text('96-well Plate'), findsOneWidget);
    expect(find.textContaining('1000'), findsNothing);
    expect(find.text('빈 Plate · 배치를 시작하세요'), findsOneWidget);
    expect(find.text('준비 점검 완료'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('open-plate-overview')));
    await tester.pumpAndSettle();
    expect(find.text('실험군 · 농도 요약'), findsOneWidget);
    expect(find.text('Drug A (A)'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('plate-validation-card')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('실험 준비 점검'), findsOneWidget);
    expect(find.text('Plate layout이 비어 있습니다'), findsOneWidget);
    expect(repository.plate, isNotNull);
    expect(repository.plate!.wells.length, 96);
    expect(repository.plate!.groups, isEmpty);
    expect(repository.plate!.wells.map((w) => w.role),
        everyElement(WellRole.empty));
    expect(repository.plate!.wells.map((w) => w.concentrationValue),
        everyElement(isNull));
    expect(repository.plate!.wells.map((w) => w.resultValue),
        everyElement(isNull));
  });

  testWidgets('zooms the plate and restores screen fit', (tester) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Plate 전체 보기'), findsOneWidget);
    final fitWidth =
        tester.getSize(find.byKey(const ValueKey('well-A1'))).width;
    final zoomOutAtFit = tester.widget<IconButton>(
      find.byKey(const ValueKey('plate-zoom-out-button')),
    );
    expect(zoomOutAtFit.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('plate-zoom-in-button')));
    await tester.pumpAndSettle();

    expect(find.text('Plate 작업 보기'), findsOneWidget);
    expect(find.textContaining('길게 누르고 끌어 범위 선택'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('well-A1'))).width,
      closeTo(48, 0.1),
    );

    await tester.tap(find.byKey(const ValueKey('plate-zoom-in-button')));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('well-A1'))).width,
        closeTo(56, 0.1));

    await tester.tap(find.byKey(const ValueKey('plate-fit-button')));
    await tester.pumpAndSettle();
    expect(find.text('Plate 전체 보기'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('well-A1'))).width,
        closeTo(fitWidth, 0.1));
  });

  testWidgets('keeps row selection while changing plate zoom', (tester) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('row-header-A')));
    await tester.pumpAndSettle();
    expect(find.text('12개 well 선택됨 · A1–A12'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plate-zoom-in-button')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();

    expect(find.text('12개 well 그룹 지정'), findsOneWidget);
  });

  testWidgets('keeps plate controls usable on a narrow phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: FakePlateRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Plate 전체 보기'), findsOneWidget);
    final viewport =
        tester.getRect(find.byKey(const ValueKey('plate-horizontal-scroll')));
    final actionBar =
        tester.getRect(find.byKey(const ValueKey('plate-context-action-bar')));
    for (final row in 'ABCDEFGH'.split('')) {
      for (var column = 1; column <= 12; column++) {
        final rect = tester.getRect(find.byKey(ValueKey('well-$row$column')));
        expect(rect.left, greaterThanOrEqualTo(viewport.left - 0.1));
        expect(rect.right, lessThanOrEqualTo(viewport.right + 0.1));
        expect(rect.bottom, lessThanOrEqualTo(actionBar.top));
      }
    }
    for (final mode in ['results', 'cells', 'medium']) {
      await tester.tap(find.byKey(ValueKey('plate-$mode-view')));
      await tester.pumpAndSettle();
      expect(find.text('Plate 전체 보기'), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('plate-more-menu')), findsOneWidget);
    expect(find.byTooltip('선택 영역 그룹 지정'), findsNothing);
    expect(find.byTooltip('희석 계산 적용'), findsNothing);
    expect(find.byTooltip('Plate 내보내기'), findsNothing);
    expect(find.text('배지 작업 · well을 선택하세요'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bulk-result-import-button')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('plate-zoom-in-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plate-zoom-in-button')));
    await tester.pumpAndSettle();
    expect(find.text('Plate 작업 보기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone pins two context actions and opens other actions by name',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = FakePlateRepository();
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repo)));
    await tester.pumpAndSettle();
    Finder action(String name) => find.byKey(ValueKey(name)).hitTestable();
    Future<void> press(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press(action('well-C4'));
    expect(action('assign-cell-condition-action'), findsOneWidget);
    expect(action('edit-selected-well-action'), findsOneWidget);
    await press(action('plate-selection-more'));
    await press(find.text('배지·용매').last);
    expect(find.byKey(const ValueKey('assay-medium-input')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await press(action('row-header-A'));
    expect(action('assign-selected-group-action'), findsOneWidget);
    await press(action('plate-results-view'));
    expect(action('sequential-results-action'), findsOneWidget);
    expect(action('bulk-result-import-button'), findsOneWidget);
    expect(action('plate-selection-more'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'phone moves a sequential conflict to review with no silent overwrite',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    final repo = _ConflictingPlateRepository()..plate = base;
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(
            experimentId: 'e',
            repository: repo,
            cloudSync: true,
            initialResultsView: true)));
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> press(String name) async {
      await tester.ensureVisible(key(name));
      await tester.pumpAndSettle();
      await tester.tap(key(name));
      await tester.pumpAndSettle();
    }

    await press('well-A1');
    await press('sequential-results-action');
    await tester.enterText(key('sequential-value'), '2');
    repo.plate = base.copyWith(wells: [
      base.wells.first.copyWith(resultValue: 0),
      ...base.wells.skip(1)
    ]);
    await press('sequential-save-next');
    expect(find.text('A1 결과 비교'), findsOneWidget);
    expect(find.textContaining('내 입력  ·  2.0', findRichText: true),
        findsOneWidget);
    expect(repo.saveCount, 1);
    await press('keep-server-result');
    expect(repo.plate!.wells.first.resultValue, 0);
    expect(repo.saveCount, 1);
    expect(key('compare-plate-result'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selects a row and opens group assignment sheet', (tester) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('row-header-A')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
        find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('assign-selected-group-action')));
    await tester.pumpAndSettle();

    expect(find.text('12개 well 그룹 지정'), findsOneWidget);
    expect(find.widgetWithText(TextField, '그룹명'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '그룹명'), '');
    await tester.tap(find.byKey(const ValueKey('confirm-selected-group')));
    await tester.pump();
    expect(find.text('그룹명을 입력해주세요.'), findsOneWidget);
  });

  testWidgets('applies a custom dilution builder plan to the plate', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    expect(find.text('피펫팅 계획'), findsOneWidget);
    expect(find.text('Master mix 미리보기'), findsOneWidget);
    expect(find.textContaining('Stock 22 + 희석액 198 µL'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '시작 농도'), '90');
    await tester.enterText(find.widgetWithText(TextField, '희석 배수'), '3');
    await tester.enterText(find.widgetWithText(TextField, '단계 수'), '2');
    await tester.enterText(find.widgetWithText(TextField, '반복 well 수'), '1');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('confirm-dilution-apply')),
    );
    await tester.tap(find.byKey(const ValueKey('confirm-dilution-apply')));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells[0].concentrationValue, 90);
    expect(repository.plate!.wells[1].concentrationValue, 30);
    expect(repository.plate!.wells[0].volumeValue, 100);
    expect(repository.plate!.wells[0].volumeUnit, 'µL');
    expect(repository.plate!.wells[2].concentrationValue, isNull);
  });

  testWidgets('blocks dilution when selected wells are insufficient', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('confirm-dilution-apply')),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('confirm-dilution-apply')));
    await tester.pumpAndSettle();

    expect(find.textContaining('사용 가능한 well이 부족합니다.'), findsOneWidget);
    expect(find.byKey(const ValueKey('inline-error-panel')), findsOneWidget);
    expect(find.text('희석 계산 적용'), findsOneWidget);
  });

  testWidgets('requires and persists the chosen zero control role',
      (tester) async {
    final repository = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
      home: PlateEditorScreen(experimentId: 'e', repository: repository),
    ));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '단계 수'), '1');
    await tester.enterText(find.widgetWithText(TextField, '반복 well 수'), '1');
    final apply = find.byKey(const ValueKey('confirm-dilution-apply'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('0 농도 대조군 역할을 선택해주세요.'), findsOneWidget);
    expect(repository.saveCount, 0);
    final role = find.byKey(const ValueKey('zero-control-role-field'));
    await tester.ensureVisible(role);
    await tester.tap(role);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Untreated control').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(repository.saveCount, 1);
    final persisted = Plate.fromJson(repository.plate!.toJson());
    expect(persisted.wells[0].role, WellRole.treatment);
    expect(persisted.wells[0].concentrationValue, 1000);
    expect(persisted.wells[1].role, WellRole.untreatedControl);
    expect(persisted.wells[1].concentrationValue, 0);
    expect(persisted.wells[2].role, WellRole.empty);
  });

  testWidgets('previews a serial transfer plan', (tester) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('연속 희석'));
    await tester.tap(find.text('연속 희석'));
    await tester.pumpAndSettle();

    expect(find.text('연속 희석 미리보기'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('serial-transfer-step-1000.0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('serial-transfer-zero-control')),
      findsOneWidget,
    );
    expect(find.textContaining('다음 단계로'), findsWidgets);
  });

  testWidgets('imports an Excel-style result matrix into wells', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    expect(find.text('1개 well 선택됨 · A1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-result-import-menu')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('bulk-result-matrix-field')),
      '\t1\t2\nA\t0.82\t0.79\nB\t0.75\t0.77',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('숫자 4개 인식'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('apply-bulk-results-button')),
    );
    await tester.tap(find.byKey(const ValueKey('apply-bulk-results-button')));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells[0].resultValue, 0.82);
    expect(repository.plate!.wells[1].resultValue, 0.79);
    expect(repository.plate!.wells[12].resultValue, 0.75);
    expect(repository.plate!.wells[13].resultValue, 0.77);
    expect(repository.plate!.wells[0].resultUnit, isNull);
    expect(repository.plate!.importHistory.single.sourceName, '클립보드');
    expect(repository.plate!.importHistory.single.valueCount, 4);
  });

  testWidgets('loads a result matrix from a picked CSV/TSV file', (
    tester,
  ) async {
    final repository = FakePlateRepository();
    final exchange = FakeDocumentExchangeService()
      ..documentToPick = const ImportedTextDocument(
        name: 'reader-results.tsv',
        content: '\t1\t2\nA\t1.02\t1.04\nB\t0.98\t0.99',
      );

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
          documentExchangeService: exchange,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('pick-bulk-result-file-button')),
    );
    await tester.pumpAndSettle();

    expect(exchange.pickCalls, 1);
    expect(exchange.pickedExtensions, ['csv', 'tsv', 'txt']);
    expect(find.textContaining('reader-results.tsv'), findsOneWidget);
    expect(find.textContaining('숫자 4개 인식'), findsOneWidget);
    final unit = find.byKey(const ValueKey('bulk-result-unit-field'));
    expect(tester.widget<TextField>(unit).controller!.text, isEmpty);
    await tester.enterText(unit, 'OD');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('bulk-result-wavelength-field')),
      '570',
    );
    await tester.pumpAndSettle();
    expect(find.text('적용 단위: OD570'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('apply-bulk-results-button')),
    );
    await tester.tap(find.byKey(const ValueKey('apply-bulk-results-button')));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells[0].resultValue, 1.02);
    expect(repository.plate!.wells[1].resultValue, 1.04);
    expect(repository.plate!.wells[12].resultValue, 0.98);
    expect(repository.plate!.wells[13].resultValue, 0.99);
    expect(repository.plate!.wells[0].resultUnit, 'OD570');
    expect(
      repository.plate!.importHistory.single.sourceName,
      'reader-results.tsv',
    );
    expect(repository.plate!.importHistory.single.resultUnit, 'OD570');
  });

  testWidgets(
    'confirms duplicate result files and overwrites before applying',
    (tester) async {
      final repository = FakePlateRepository();
      final original = Plate(
        id: 'plate-1',
        experimentId: 'experiment-1',
        name: '96-well Plate',
      );
      repository.plate = original.copyWith(
        wells: original.wells.map((well) {
          if (well.position ==
              const WellPosition(rowIndex: 0, columnIndex: 0)) {
            return well.copyWith(resultValue: 0.10, resultUnit: 'OD450');
          }
          if (well.position ==
              const WellPosition(rowIndex: 0, columnIndex: 1)) {
            return well.copyWith(resultValue: 0.20, resultUnit: 'OD450');
          }
          return well;
        }).toList(),
        importHistory: [
          PlateResultImportRecord(
            id: 'import-1',
            sourceName: 'reader-results.tsv',
            importedAt: DateTime.utc(2026, 6, 19, 9),
            valueCount: 2,
            resultUnit: 'OD450',
          ),
        ],
      );
      final exchange = FakeDocumentExchangeService()
        ..documentToPick = const ImportedTextDocument(
          name: 'reader-results.tsv',
          content: '\t1\t2\nA\t1.02\t1.04\nB\t0.98\t0.99',
        );

      await tester.pumpWidget(
        MaterialApp(
          home: PlateEditorScreen(
            experimentId: 'experiment-1',
            repository: repository,
            documentExchangeService: exchange,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
          find.byKey(const ValueKey('bulk-result-import-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bulk-result-import-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('pick-bulk-result-file-button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('“reader-results.tsv” 파일은 이미 가져온 이력이 있습니다.'),
        findsOneWidget,
      );
      expect(find.text('기존 결과 2개를 덮어씁니다.'), findsOneWidget);
      final useExisting =
          find.byKey(const ValueKey('bulk-result-suggested-unit'));
      await tester.ensureVisible(useExisting);
      await tester.tap(useExisting);
      await tester.pumpAndSettle();
      expect(find.text('적용 단위: OD450'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('apply-bulk-results-button')),
      );
      await tester.tap(find.byKey(const ValueKey('apply-bulk-results-button')));
      await tester.pumpAndSettle();

      expect(find.text('결과 가져오기 확인'), findsOneWidget);
      expect(find.textContaining('이미 가져온 이력이 있습니다'), findsWidgets);
      expect(find.textContaining('기존 결과 2개의 값 또는 단위가 바뀝니다'), findsOneWidget);

      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(repository.plate!.wells[0].resultValue, 0.10);
      expect(repository.plate!.importHistory.length, 1);

      await tester.tap(find.byKey(const ValueKey('apply-bulk-results-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('덮어쓰기'));
      await tester.pumpAndSettle();

      expect(repository.plate!.wells[0].resultValue, 1.02);
      expect(repository.plate!.wells[1].resultValue, 1.04);
      expect(repository.plate!.wells[12].resultValue, 0.98);
      expect(repository.plate!.wells[13].resultValue, 0.99);
      expect(repository.plate!.importHistory.length, 2);
      expect(
        repository.plate!.importHistory.first.sourceName,
        'reader-results.tsv',
      );
    },
  );

  testWidgets('records a result, note, and exclusion flag for a well', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('well-result-value-field')),
      '0.82',
    );
    await tester.enterText(
      find.byKey(const ValueKey('well-result-unit-field')),
      'OD450',
    );
    await tester.enterText(
      find.byKey(const ValueKey('well-note-field')),
      '기포 확인',
    );
    await tester.tap(find.byKey(const ValueKey('well-excluded-switch')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('well-exclusion-reason-field')), '기포 확인');
    await tester.ensureVisible(
      find.byKey(const ValueKey('save-well-record-button')),
    );
    await tester.tap(find.byKey(const ValueKey('save-well-record-button')));
    await tester.pumpAndSettle();

    final savedWell = repository.plate!.wells.first;
    expect(savedWell.resultValue, 0.82);
    expect(savedWell.resultUnit, 'OD450');
    expect(savedWell.note, '기포 확인');
    expect(savedWell.excluded, isTrue);
    expect(repository.plate!.revisions.last.summary,
        'well 수정: A1\n분석 제외: 포함 → 제외\n사유: 기포 확인');
    await tester
        .ensureVisible(find.byKey(const ValueKey('show-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('show-selected-well-action')));
    await tester.pumpAndSettle();
    expect(find.text('결과 · 0.82 OD450'), findsOneWidget);
    expect(find.text('분석 제외'), findsOneWidget);
    Navigator.of(tester.element(find.text('A1 상세'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체 변경 이력'));
    await tester.pumpAndSettle();
    final restoreButton = find.text('이 시점으로 복원').first;
    await tester.pumpAndSettle();
    await tester.tap(restoreButton);
    await tester.pumpAndSettle();
    expect(find.text('이 Plate 상태로 복원할까요?'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('confirm-restore-plate-revision')),
    );
    await tester.pumpAndSettle();
    expect(repository.plate!.wells.first.resultValue, isNull);
    expect(repository.plate!.revisions.last.summary, '이력 복원: well 수정: A1');
  });

  testWidgets('shows save status and undoes the last plate change', (
    tester,
  ) async {
    final repository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('저장됨'), findsOneWidget);
    final undoButton = find.widgetWithIcon(IconButton, Icons.undo);
    expect(tester.widget<IconButton>(undoButton).onPressed, isNull);

    await tester
        .ensureVisible(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-dilution-action')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '시작 농도'), '90');
    await tester.enterText(find.widgetWithText(TextField, '희석 배수'), '3');
    await tester.enterText(find.widgetWithText(TextField, '단계 수'), '2');
    await tester.enterText(find.widgetWithText(TextField, '반복 well 수'), '1');
    await tester.tap(find.byType(SwitchListTile));
    await tester.ensureVisible(
      find.byKey(const ValueKey('confirm-dilution-apply')),
    );
    await tester.tap(find.byKey(const ValueKey('confirm-dilution-apply')));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells[0].concentrationValue, 90);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.byTooltip('마지막 Plate 변경 실행 취소'));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells[0].concentrationValue, isNull);
    expect(repository.plate!.revisions, hasLength(2));
    expect(repository.plate!.revisions.last.summary, '마지막 Plate 변경 실행 취소');
    expect(find.text('마지막 Plate 변경을 취소했습니다.'), findsOneWidget);
  });

  testWidgets('keeps a failed Plate save visible and retries it', (
    tester,
  ) async {
    final repository = FakePlateRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-save-retry',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    repository.failNextSave = true;
    await tester.tap(find.byKey(const ValueKey('well-A1')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-selected-well-action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('well-result-value-field')),
      '1.23',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('save-well-record-button')),
    );
    await tester.tap(find.byKey(const ValueKey('save-well-record-button')));
    await tester.pumpAndSettle();

    expect(find.text('저장 실패'), findsWidgets);
    expect(find.byKey(const ValueKey('retry-save-button')), findsOneWidget);
    expect(repository.plate!.wells.first.resultValue, isNull);

    await tester.tap(find.byKey(const ValueKey('retry-save-button')));
    await tester.pumpAndSettle();

    expect(repository.plate!.wells.first.resultValue, 1.23);
    expect(find.text('저장 실패'), findsNothing);
    expect(find.textContaining('저장됨'), findsOneWidget);
  });

  testWidgets(
      'an account Plate keeps a conflict draft until a successful refresh',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final plate = Plate(id: 'p', experimentId: 'cloud', name: 'Account Plate');
    final repository = _ConflictingPlateRepository()..plate = plate;
    await tester.pumpWidget(MaterialApp(
      home: PlateEditorScreen(
        experimentId: 'cloud',
        repository: repository,
        cloudSync: true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('서버 기록 확인됨'), findsOneWidget);
    expect(repository.saveCount, 0);

    Future<void> tap(Key key) async {
      final finder = find.byKey(key);
      if (finder.evaluate().isEmpty) {
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        position.jumpTo(position.minScrollExtent);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> record(String value) async {
      await tap(const ValueKey('edit-selected-well-action'));
      final field = find.byKey(const ValueKey('well-result-value-field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
      await tap(const ValueKey('save-well-record-button'));
    }

    await tap(const ValueKey('well-A1'));
    await record('1.23');
    expect(repository.plate!.wells.first.resultValue, isNull);
    expect(find.text('서버 저장 실패'), findsWidgets);
    expect(find.byKey(const ValueKey('retry-save-button')), findsNothing);
    const refresh = ValueKey('resolve-plate-conflict');
    const confirm = ValueKey('confirm-reload-cloud-plate');
    await tap(refresh);
    await tester.tap(find.text('계속 확인'));
    await tester.pumpAndSettle();
    expect(find.byKey(refresh), findsOneWidget);
    expect(repository.saveCount, 1);

    repository.failNextLoad = true;
    await tap(refresh);
    await tap(confirm);
    expect(repository.failNextLoad, isFalse);
    final scroll =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    scroll.jumpTo(scroll.minScrollExtent);
    await tester.pumpAndSettle();
    expect(find.byKey(refresh), findsOneWidget);
    expect(find.text('서버에서 Plate를 불러오지 못했습니다. 다시 시도해 주세요.'), findsOneWidget);

    repository.plate = plate.copyWith(wells: [
      plate.wells.first.copyWith(resultValue: 3, resultUnit: 'OD450'),
      ...plate.wells.skip(1),
    ]);
    await tap(refresh);
    await tap(confirm);
    expect(find.byKey(refresh), findsNothing);
    expect(repository.plate!.wells.first.resultValue, 3);
    expect(repository.saveCount, 1);

    repository.conflict = false;
    await record('4.56');
    await tap(const ValueKey('confirm-well-result-overwrite'));
    expect(repository.plate!.wells.first.resultValue, 4.56);
    expect(find.textContaining('서버 저장 완료'), findsOneWidget);
  });

  for (final readOnly in [false, true]) {
    testWidgets('shows and exports analysis with readOnly=$readOnly', (
      tester,
    ) async {
      final exchange = FakeDocumentExchangeService();
      const group = WellGroup(
        id: 'drug-a',
        name: 'Drug A',
        shortLabel: 'A',
        color: Colors.purple,
      );
      final repository = FakePlateRepository();
      final base = Plate(
        id: 'plate-1',
        experimentId: 'experiment-1',
        name: '96-well Plate',
        groups: const [group],
      );
      final replacements = <WellPosition, Well>{
        const WellPosition(rowIndex: 0, columnIndex: 0): const Well(
          position: WellPosition(rowIndex: 0, columnIndex: 0),
          role: WellRole.blank,
          resultValue: 0.1,
          resultUnit: 'OD450',
        ),
        const WellPosition(rowIndex: 0, columnIndex: 1): const Well(
          position: WellPosition(rowIndex: 0, columnIndex: 1),
          role: WellRole.vehicleControl,
          resultValue: 1.1,
          resultUnit: 'OD450',
        ),
        const WellPosition(rowIndex: 1, columnIndex: 0): const Well(
          position: WellPosition(rowIndex: 1, columnIndex: 0),
          groupId: 'drug-a',
          role: WellRole.treatment,
          concentrationValue: 100,
          concentrationUnit: 'µM',
          resultValue: 0.6,
          resultUnit: 'OD450',
        ),
        const WellPosition(rowIndex: 1, columnIndex: 1): const Well(
          position: WellPosition(rowIndex: 1, columnIndex: 1),
          groupId: 'drug-a',
          role: WellRole.treatment,
          concentrationValue: 100,
          concentrationUnit: 'µM',
          resultValue: 0.8,
          resultUnit: 'OD450',
        ),
        const WellPosition(rowIndex: 1, columnIndex: 2): const Well(
          position: WellPosition(rowIndex: 1, columnIndex: 2),
          groupId: 'drug-a',
          role: WellRole.treatment,
          concentrationValue: 100,
          concentrationUnit: 'µM',
          resultValue: 99,
          resultUnit: 'OD450',
          excluded: true,
        ),
      };
      repository.plate = base.copyWith(
        wells: [
          for (final well in base.wells) replacements[well.position] ?? well,
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PlateEditorScreen(
            experimentId: 'experiment-1',
            repository: repository,
            documentExchangeService: exchange,
            readOnly: readOnly,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (!readOnly) {
        await tester.tap(find.byKey(const ValueKey('well-A1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('edit-selected-well-action')),
            findsOneWidget);
      } else {
        expect(find.byKey(const ValueKey('edit-selected-well-action')),
            findsNothing);
        expect(
            find.byKey(const ValueKey('apply-dilution-action')), findsNothing);
      }
      await tester.tap(find.byKey(const ValueKey('show-analysis-action')));
      await tester.pumpAndSettle();

      expect(find.text('기본 결과 분석'), findsOneWidget);
      expect(find.text('사용 4 · 제외 1'), findsOneWidget);
      expect(find.text('Drug A · 100 µM'), findsOneWidget);
      expect(find.text('평균 · 0.7'), findsOneWidget);
      expect(find.text('Blank 보정 · 0.6'), findsOneWidget);
      expect(find.text('Control 대비 · 60%'), findsOneWidget);
      expect(find.text('분석 제외 1개 · B3'), findsOneWidget);
      expect(find.text('농도별 차트'), findsOneWidget);
      expect(find.text('Control 대비 (%) · Blank 보정'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('analysis-chart-drug-a-treatment-µM-OD450')),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('share-analysis-file-button')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('share-analysis-file-button')));
      await tester.pumpAndSettle();

      expect(exchange.shareCalls, 1);
      expect(exchange.sharedFileName, '96-well-Plate-analysis.tsv');
      expect(exchange.sharedMimeType, 'text/tab-separated-values');
      expect(exchange.sharedContent, contains('PlateNote analysis export'));
      expect(exchange.sharedContent, contains('Drug A\ttreatment\t100'));
      expect(repository.saveCount, 0);
    });
  }

  testWidgets('opens a plate export sheet and shares a TSV file', (
    tester,
  ) async {
    final repository = FakePlateRepository();
    final exchange = FakeDocumentExchangeService();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
          documentExchangeService: exchange,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plate 전체 내보내기'));
    await tester.pumpAndSettle();

    expect(find.text('Plate 내보내기'), findsOneWidget);
    expect(find.textContaining('PlateNote plate export'), findsOneWidget);
    expect(find.text('복사하기'), findsOneWidget);
    expect(find.text('파일 공유'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-plate-file-button')));
    await tester.pumpAndSettle();

    expect(exchange.shareCalls, 1);
    expect(exchange.sharedFileName, '96-well-Plate.tsv');
    expect(exchange.sharedMimeType, 'text/tab-separated-values');
    expect(exchange.sharedContent, contains('PlateNote plate export'));
  });

  testWidgets('saves the current plate as a reusable template', (tester) async {
    final repository = FakePlateRepository();
    final templateRepository = FakePlateTemplateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
          templateRepository: templateRepository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('현재 Plate를 템플릿으로 저장'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('plate-template-name-field')),
      '반복 실험 템플릿',
    );
    await tester.tap(find.byKey(const ValueKey('confirm-save-plate-template')));
    await tester.pumpAndSettle();

    expect(templateRepository.templates.single.name, '반복 실험 템플릿');
    expect(find.textContaining('템플릿을 저장했습니다'), findsOneWidget);
  });

  testWidgets('applies a template without copying measured results', (
    tester,
  ) async {
    final repository = FakePlateRepository();
    final templateRepository = FakePlateTemplateRepository()
      ..templates.add(
        PlateTemplate.fromPlate(
          id: 'template-1',
          name: '10 µM 처리군',
          createdAt: DateTime.utc(2026, 6, 12),
          plate: Plate(id: 'source', experimentId: 'source', name: 'Source')
              .copyWith(
            wells: Plate(
              id: 'source-wells',
              experimentId: 'source',
              name: 'Source',
            ).wells.map((well) {
              if (well.position ==
                  const WellPosition(rowIndex: 0, columnIndex: 0)) {
                return well.copyWith(
                  role: WellRole.treatment,
                  concentrationValue: 10,
                  resultValue: 9.9,
                  excluded: true,
                );
              }
              return well;
            }).toList(),
          ),
        ),
      );

    await tester.pumpWidget(
      MaterialApp(
        home: PlateEditorScreen(
          experimentId: 'experiment-1',
          repository: repository,
          templateRepository: templateRepository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장된 템플릿 적용'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 µM 처리군'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirm-apply-plate-template')),
    );
    await tester.pumpAndSettle();

    final applied = repository.plate!.wellAt(
      const WellPosition(rowIndex: 0, columnIndex: 0),
    );
    expect(applied.concentrationValue, 10);
    expect(applied.resultValue, isNull);
    expect(applied.excluded, isFalse);
    expect(find.textContaining('템플릿을 적용했습니다'), findsOneWidget);
  });

  testWidgets(
    'renames and deletes saved plate templates from management dialog',
    (tester) async {
      final repository = FakePlateRepository();
      final templateRepository = FakePlateTemplateRepository()
        ..templates.add(
          PlateTemplate.fromPlate(
            id: 'template-1',
            name: 'Old template',
            createdAt: DateTime.utc(2026, 6, 12),
            plate: Plate(id: 'source', experimentId: 'source', name: 'Source'),
          ),
        )
        ..templates.add(
          PlateTemplate.fromPlate(
            id: 'template-2',
            name: 'Delete me',
            createdAt: DateTime.utc(2026, 6, 11),
            plate: Plate(
              id: 'source-2',
              experimentId: 'source',
              name: 'Source',
            ),
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          home: PlateEditorScreen(
            experimentId: 'experiment-1',
            repository: repository,
            templateRepository: templateRepository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('템플릿 관리'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('rename-plate-template-template-1')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('rename-plate-template-name-field')),
        'Renamed template',
      );
      await tester.tap(
        find.byKey(const ValueKey('confirm-rename-plate-template')),
      );
      await tester.pumpAndSettle();

      expect(
        templateRepository.templates
            .firstWhere((item) => item.id == 'template-1')
            .name,
        'Renamed template',
      );
      expect(find.text('Renamed template'), findsOneWidget);
      expect(find.textContaining('이름을 변경했습니다'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('delete-plate-template-template-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-plate-template')),
      );
      await tester.pumpAndSettle();

      expect(
        templateRepository.templates.any((item) => item.id == 'template-2'),
        isFalse,
      );
      expect(find.text('Delete me'), findsNothing);
    },
  );

  testWidgets(
    'applies a built-in CCK-8 template when no saved template exists',
    (tester) async {
      final repository = FakePlateRepository();
      final templateRepository = FakePlateTemplateRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: PlateEditorScreen(
            experimentId: 'experiment-1',
            repository: repository,
            templateRepository: templateRepository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장된 템플릿 적용'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('기본 · CCK-8 2배 희석 3반복'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm-apply-plate-template')),
      );
      await tester.pumpAndSettle();

      expect(
        repository.plate!
            .wellAt(const WellPosition(rowIndex: 0, columnIndex: 6))
            .concentrationValue,
        100,
      );
      expect(
        repository.plate!
            .wellAt(const WellPosition(rowIndex: 0, columnIndex: 0))
            .role,
        WellRole.blank,
      );
      expect(find.textContaining('템플릿을 적용했습니다'), findsOneWidget);
    },
  );
}
