import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plate_editor_screen_test.dart' show FakePlateRepository;

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  late FakePlateRepository repo;
  final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  setUp(() {
    repo = FakePlateRepository()
      ..plate = base.copyWith(wells: [
        for (final w in base.wells)
          switch (w.label) {
            'A1' => w.copyWith(resultValue: 0, resultUnit: 'OD'),
            'A2' || 'A10' || 'B1' => w.copyWith(replicateIndex: 1),
            'A3' => w.copyWith(excluded: true, replicateIndex: 1),
            'A4' => w.copyWith(resultValue: -2, excluded: true),
            _ => w,
          }
      ]);
  });

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> openNote(WidgetTester tester,
      {bool desktop = false, bool locked = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1200, 850) : const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ExperimentDetailScreen(
                experiment: Experiment(
                    id: 'e',
                    title: 'Test',
                    createdAt: DateTime.utc(2026),
                    updatedAt: DateTime.utc(2026),
                    status: locked
                        ? ExperimentStatus.completed
                        : ExperimentStatus.draft),
                plateRepository: repo,
                exitGuard: desktop ? WorkspaceExitGuard() : null,
                onChanged: (_) async {}))));
    await tester.pumpAndSettle();
    if (!locked) await tap(tester, 'experiment-section-results');
  }

  test(
      'missing results match progress, sort numerically and respect empty scope',
      () {
    final p = repo.plate!.copyWith(wells: repo.plate!.wells.reversed.toList());
    final missing = p.missingResults();
    expect(missing.map((w) => w.label), ['A2', 'A10', 'B1']);
    expect(missing.length, p.resultProgress.target - p.resultProgress.entered);
    expect(p.missingResults(within: {}), isEmpty);
    expect(
        p
            .missingResults(
                within: {'A1', 'A2', 'A3', 'A4', 'A5'}
                    .map(WellPosition.fromLabel)
                    .toSet())
            .single
            .label,
        'A2');
  });

  testWidgets('returning to a skipped well never reopens a saved value',
      (tester) async {
    await openNote(tester);
    await tap(tester, 'note-fill-missing');
    expect(find.text('A2 저장 → A10'), findsOneWidget);
    await tap(tester, 'sequential-skip');
    await tester.enterText(key('sequential-unit'), 'OD');
    await tester.enterText(key('sequential-value'), '0');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(find.text('남은 위치 · A2, B1'), findsOneWidget);
    expect(find.text('B1 · 결과 연속 입력'), findsOneWidget);
    await tap(tester, 'sequential-previous');
    expect(find.text('A2 저장 → B1'), findsOneWidget);
    expect(tester.widget<TextField>(key('sequential-unit')).controller!.text,
        'OD');
    await tester.enterText(key('sequential-value'), '-1');
    await tap(tester, 'sequential-save-next');
    expect(find.text('남은 위치 · B1'), findsOneWidget);
    expect(tester.widget<IconButton>(key('sequential-previous')).onPressed,
        isNull);
    await tap(tester, 'close-sequential-results');
    expect(repo.saveCount, 2);
    expect(repo.plate!.wells[1].resultValue, -1);
    expect(repo.plate!.wells[9].resultValue, 0);
    expect(repo.plate!.missingResults().single.label, 'B1');
  });

  for (final desktop in [false, true]) {
    testWidgets(
        'note reloads targets before starting, saves last zero without wrapping, desktop=$desktop',
        (tester) async {
      await openNote(tester, desktop: desktop);
      expect(find.text('미입력 3칸 채우기'), findsOneWidget);
      if (!desktop) expect(find.text('미입력 위치 · A2, A10, B1'), findsOneWidget);
      repo.plate = repo.plate!.copyWith(wells: [
        for (final w in repo.plate!.wells)
          w.label == 'A2' || w.label == 'A10' ? w.copyWith(resultValue: 7) : w,
      ]);
      await tap(tester, 'note-fill-missing');
      expect(find.text('B1 · 결과 연속 입력'), findsOneWidget);
      expect(key('sequential-scope-all'), findsNothing);
      expect(find.text('B1 저장 후 마치기'), findsOneWidget);
      await tester.enterText(key('sequential-value'), '0');
      await tap(tester, 'sequential-save-next');
      expect(key('sequential-value'), findsNothing);
      expect(repo.saveCount, 1);
      expect(repo.plate!.missingResults(), isEmpty);
      expect(repo.plate!.wells[1].resultValue, 7);
      expect(repo.plate!.wells[12].resultValue, 0);
      if (desktop) {
        await tap(tester, 'experiment-section-results');
      } else {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(key('note-fill-missing'), findsNothing);
    });

    testWidgets(
        'read-only notes cannot start missing result entry, desktop=$desktop',
        (tester) async {
      await openNote(tester, desktop: desktop, locked: true);
      expect(key('note-fill-missing'), findsNothing);
      expect(repo.saveCount, 0);
    });
  }

  testWidgets(
      'when the last target has already been filled no regular entry opens',
      (tester) async {
    await openNote(tester);
    repo.plate = repo.plate!.copyWith(wells: [
      for (final w in repo.plate!.wells)
        w.needsResult ? w.copyWith(resultValue: 0) : w,
    ]);
    await tap(tester, 'note-fill-missing');
    expect(find.text('현재 미입력 칸이 없습니다.'), findsOneWidget);
    expect(key('sequential-value'), findsNothing);
    expect(repo.saveCount, 0);
  });

  testWidgets(
      'selection stays frozen after skipping, retrying, and filling a single remaining target',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(
            experimentId: 'e', repository: repo, initialResultsView: true)));
    await tester.pumpAndSettle();
    await tap(tester, 'row-header-A');
    expect(find.text('선택 범위 미입력 2칸 채우기'), findsOneWidget);
    await tap(tester, 'plate-fill-missing');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.text('남은 위치 · A2, A10'), findsOneWidget);
    expect(key('sequential-skip').hitTestable(), findsOneWidget);
    expect(key('sequential-save-next').hitTestable(), findsOneWidget);
    await tap(tester, 'sequential-skip');
    expect(find.text('A10 · 결과 연속 입력'), findsOneWidget);
    repo.failNextSave = true;
    await tester.enterText(key('sequential-value'), '4');
    await tap(tester, 'sequential-save-next');
    expect(key('sequential-save-error'), findsOneWidget);
    expect(find.text('미입력 2칸 중 0칸 저장 · 2칸 남음'), findsOneWidget);
    expect(repo.plate!.missingResults().length, 3);
    await tap(tester, 'sequential-save-next');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('선택 범위 미입력 1칸 채우기'), findsOneWidget);
    await tap(tester, 'plate-fill-missing');
    expect(find.text('A2 저장 후 마치기'), findsOneWidget);
    await tester.enterText(key('sequential-value'), '1');
    await tap(tester, 'sequential-save-next');
    expect(repo.plate!.missingResults().single.label, 'B1');
    expect(repo.plate!.wells.first.resultValue, 0);
    expect(repo.plate!.wells[2].excluded, isTrue);
    expect(repo.plate!.wells[3].resultValue, -2);
    expect(repo.plate!.wells[9].resultValue, 4);
    expect(key('plate-fill-missing'), findsNothing);
  });
}
