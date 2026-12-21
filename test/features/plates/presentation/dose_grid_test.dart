import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../support/condition_review_fixture.dart';
import 'plate_editor_screen_test.dart'
    show FakePlateRepository, FakePlateTemplateRepository;

void main() {
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> tap(WidgetTester tester, Finder target) async {
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<FakePlateRepository> open(WidgetTester tester,
      {bool desktop = false,
      bool readOnly = false,
      Plate? initial,
      Size? size}) async {
    await tester.binding.setSurfaceSize(
        size ?? (desktop ? const Size(864, 540) : const Size(320, 640)));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = FakePlateRepository()
      ..plate = initial ?? Plate(id: 'p', experimentId: 'e', name: 'test');
    await tester.pumpWidget(MaterialApp(
        theme: buildEasyCheckTheme(),
        home: PlateEditorScreen(
            experimentId: 'e',
            repository: repo,
            readOnly: readOnly,
            templateRepository: FakePlateTemplateRepository(),
            exitGuard: desktop ? WorkspaceExitGuard() : null)));
    await tester.pumpAndSettle();
    await tap(tester, key('plate-medium-view'));
    return repo;
  }

  Future<void> preview(WidgetTester tester) async {
    await tap(tester, key('dose-grid-open'));
    await tester.enterText(key('dose-start'), '100');
    await tester.enterText(key('dose-unit'), 'nM');
    await tap(tester, key('dose-preview'));
  }

  testWidgets(
      'compact phone preview, exact small value, single commit and undo',
      (tester) async {
    final repo = await open(tester);
    await preview(tester);
    expect(repo.saveCount, 0);
    expect(find.textContaining('96칸'), findsWidgets);
    await tap(tester, key('dose-H12'));
    expect(find.textContaining('0.0003814697265625 nM'), findsOneWidget);
    await tap(tester, key('dose-save'));
    expect(repo.saveCount, 1);
    expect(repo.plate!.wells.last.concentrationValue, 0.0003814697265625);
    expect(repo.plate!.revisions.single.summary, contains('약물 농도표'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('마지막 Plate 변경 실행 취소'));
    expect(repo.plate!.wells.last.concentrationValue, isNull);
  });
  testWidgets(
      'desktop honors selection, resets preview on edits and confirms overwrite',
      (tester) async {
    final p = Plate(id: 'p', experimentId: 'e', name: 'test');
    final repo = await open(tester,
        desktop: true,
        initial: p.copyWith(wells: [
          p.wells.first
              .copyWith(concentrationValue: 0, concentrationUnit: 'µM'),
          ...p.wells.skip(1)
        ]));
    await tester.tap(key('well-A1'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(key('well-B2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await preview(tester);
    expect(tester.widget<FilledButton>(key('dose-save')).onPressed, isNull);
    await tap(tester, key('dose-confirm'));
    await tester.enterText(key('dose-factor'), '3');
    await tester.pumpAndSettle();
    expect(key('dose-save'), findsNothing);
    await tap(tester, key('dose-preview'));
    await tap(tester, key('dose-confirm'));
    await tap(tester, key('dose-save'));
    expect(
        repo.plate!.wells.where((w) => w.concentrationValue != null).length, 4);
    expect(repo.plate!.wells[13].concentrationValue, closeTo(100 / 9, 1e-10));
    expect(repo.saveCount, 1);
  });
  testWidgets('read-only desktop has a view with no edit, escape dismisses',
      (tester) async {
    final repo = await open(tester, desktop: true, readOnly: true);
    await tap(tester, key('dose-grid-open'));
    expect(key('dose-A1'), findsOneWidget);
    expect(key('dose-start'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('dose-A1'), findsNothing);
    expect(repo.saveCount, 0);
  });

  testWidgets('mobile zoom and recorded measurements require correction review',
      (tester) async {
    final repo = await open(tester, initial: measuredPlate());
    await preview(tester);
    await tap(tester, key('dose-zoom'));
    expect(tester.getSize(key('dose-A1')).width, greaterThanOrEqualTo(48));
    await tap(tester, key('dose-zoom'));
    await tap(tester, key('dose-confirm'));
    await tap(tester, key('dose-save'));
    expect(repo.saveCount, 0);
    expect(find.text('측정된 1개 well의 조건이 바뀝니다.'), findsOneWidget);
    await tap(tester, find.byTooltip('변경 취소'));
    expect(repo.plate!.wells.first.resultValue, 0);
    expect(repo.plate!.wells.first.concentrationValue, 2);
    expect(repo.saveCount, 0);
  });
  testWidgets(
      'mixed units skip color comparison and invalid input cannot be saved',
      (tester) async {
    final plate = replaceWell(measuredPlate(), 'B2',
        (w) => w.copyWith(concentrationValue: 0, concentrationUnit: 'nM'));
    final repo = await open(tester, initial: plate);
    await tap(tester, key('dose-grid-open'));
    expect(find.textContaining('색 비교 생략'), findsOneWidget);
    expect(find.descendant(of: key('dose-B2'), matching: find.text('0')),
        findsOneWidget);
    await tester.enterText(key('dose-start'), 'NaN');
    await tap(tester, key('dose-preview'));
    expect(find.textContaining('시작 농도는'), findsOneWidget);
    expect(key('dose-save'), findsNothing);
    expect(repo.saveCount, 0);
  });

  testWidgets('summary preserves large numeric labels across platforms',
      (tester) async {
    final plate = replaceWell(
        measuredPlate(), 'A1', (w) => w.copyWith(concentrationValue: 1e20));
    await open(tester, initial: plate, size: const Size(800, 900));
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    await tap(tester, find.text('요약 보기'));
    expect(find.textContaining('${(1e20).toString()} µM (1개)'), findsOneWidget);
  });
}
