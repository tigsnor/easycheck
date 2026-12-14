import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plate_editor_screen_test.dart' show FakePlateRepository;

void main() {
  final empty = Plate(id: 'p', experimentId: 'e', name: 'Test');
  final first = empty.copyWith(wells: [
    empty.wells.first.copyWith(resultValue: 0, resultUnit: 'U'),
    empty.wells[1].copyWith(replicateIndex: 1),
    ...empty.wells.skip(2),
  ]);
  final next =
      first.startNextRound(label: 'test', startedAt: DateTime.utc(2026));
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<FakePlateRepository> mount(WidgetTester tester,
      {required bool desktop, bool locked = false, Plate? plate}) async {
    final repo = FakePlateRepository()..plate = plate ?? first;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1080, 750) : const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(
      experimentId: 'e',
      repository: repo,
      initialResultsView: true,
      readOnly: locked,
      exitGuard: desktop ? WorkspaceExitGuard() : null,
    )));
    await tester.pumpAndSettle();
    return repo;
  }

  for (final desktop in [false, true]) {
    testWidgets(
        'confirm pending wells, save a new round, inspect and enter only current data desktop=$desktop',
        (tester) async {
      final repo = await mount(tester, desktop: desktop);
      await tap(tester, 'new-round');
      expect(tester.widget<FilledButton>(key('confirm-new-round')).onPressed,
          isNull);
      await tap(tester, 'accept-missing-results');
      await tester.enterText(key('round-name'), ' Follow-up ');
      if (!desktop) tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await tester.pumpAndSettle();
      expect(key('confirm-new-round').hitTestable(), findsOneWidget);
      await tap(tester, 'confirm-new-round');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(repo.saveCount, 1);
      expect(repo.plate!.roundTitle, '2회차 · Follow-up');
      expect(repo.plate!.revisions.last.roundNumber, 2);
      expect(repo.plate!.revisions.last.snapshot, isNull);
      expect(key('new-round'), findsNothing);
      expect(key('compare-rounds'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, 'compare-rounds');
      expect(key('compare-A1'), findsOneWidget);
      expect(find.text('회차별 결과 비교'), findsOneWidget);
      if (desktop) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      await tap(tester, 'plate-fill-missing');
      expect(find.text('2회차 · A1 · 결과 연속 입력'), findsOneWidget);
      expect(tester.widget<TextField>(key('sequential-unit')).controller!.text,
          'U');
      await tester.enterText(key('sequential-value'), '-0.25');
      await tap(tester, 'sequential-save-next');
      expect(repo.plate!.wells.first.resultValue, -0.25);
      expect(repo.plate!.roundAt(1).wells.first.resultValue, 0);
      expect(repo.plate!.revisions.last.roundNumber, 2);
    });
    testWidgets(
        'read-only historical analysis available with blank current round desktop=$desktop',
        (tester) async {
      final repo =
          await mount(tester, desktop: desktop, locked: true, plate: next);
      expect(key('new-round'), findsNothing);
      expect(key('compare-rounds'), findsOneWidget);
      await tap(tester, 'show-analysis-action');
      await tap(tester, 'analysis-round');
      await tester.tap(find.text('1회차 · 읽기 전용').last);
      await tester.pumpAndSettle();
      expect(
          tester.widget<DropdownButton<int>>(key('analysis-round')).value, 1);
      expect(key('plate-analysis-card'), findsOneWidget);
      expect(find.textContaining('기준 설정'), findsNothing);
      expect(repo.saveCount, 0);
    });
  }
  testWidgets('retry creates exactly one round and retains first timestamp',
      (tester) async {
    final repo = await mount(tester, desktop: false);
    repo.failNextSave = true;
    await tap(tester, 'new-round');
    await tap(tester, 'accept-missing-results');
    await tap(tester, 'confirm-new-round');
    expect(repo.plate!.roundNumber, 1);
    expect(repo.plate!.wells.first.resultValue, 0);
    expect(find.textContaining('2회차 시작을 저장하지 못했습니다'), findsOneWidget);
    await tap(tester, 'retry-save-button');
    expect(repo.saveCount, 2);
    expect(repo.plate!.roundNumber, 2);
    expect(repo.plate!.previousRounds, hasLength(1));
    expect(repo.plate!.revisions, hasLength(1));
  });

  testWidgets('bulk input offers prior round unit and warns before dropping it',
      (tester) async {
    final repo = await mount(tester, desktop: true, plate: next);
    await tap(tester, 'desktop-result-import');
    expect(find.text('2회차 · 결과 일괄 입력'), findsOneWidget);
    await tester.enterText(key('bulk-result-matrix-field'), 'A\t0.75');
    await tester.pumpAndSettle();
    expect(find.text('기존 단위 U 사용'), findsOneWidget);
    await tap(tester, 'apply-bulk-results-button');
    expect(find.textContaining('단위 없이 저장합니다'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('취소')));
    await tester.pumpAndSettle();
    expect(repo.saveCount, 0);
    await tap(tester, 'bulk-result-suggested-unit');
    await tap(tester, 'apply-bulk-results-button');
    expect(repo.plate!.wells.first.resultValue, .75);
    expect(repo.plate!.wells.first.resultUnit, 'U');
    expect(repo.plate!.roundAt(1).wells.first.resultValue, 0);
  });
}
