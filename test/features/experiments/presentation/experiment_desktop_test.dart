import 'dart:async';

import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Plates extends Fake implements PlateRepository {
  var reads = 0;
  var plate = Plate(id: 'plate', experimentId: 'n', name: 'Test');

  @override
  Future<Plate> loadPlate(String experimentId) async {
    reads++;
    return plate;
  }
}

void main() {
  final original = Experiment(
    id: 'n',
    title: 'PC 노트',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    tasks: const [ExperimentTask(id: 'first', title: '첫 번째 단계')],
  );
  late _Plates plates;
  late WorkspaceExitGuard guard;
  late List<Experiment> saved;
  final memo = find.widgetWithText(TextField, '실행·관찰 메모');
  Finder key(String key) => find.byKey(ValueKey(key));
  setUp(() {
    plates = _Plates();
    guard = WorkspaceExitGuard();
    saved = [];
  });

  Future<void> open(WidgetTester tester,
      {Experiment? experiment,
      Future<void> Function(Experiment)? onSave}) async {
    await tester.binding.setSurfaceSize(const Size(864, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ExperimentDetailScreen(
      experiment: experiment ?? original,
      plateRepository: plates,
      exitGuard: guard,
      reloadFromServer: () async => experiment ?? original,
      onChanged: onSave ?? (note) async => saved.add(note),
    ))));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(key('experiment-section-$name'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final desktop in [true, false]) {
    testWidgets(
        'complete input still links to analysis warnings, desktop=$desktop',
        (tester) async {
      plates.plate = plates.plate.copyWith(wells: [
        plates.plate.wells.first.copyWith(resultValue: 0, resultUnit: 'RFU'),
        ...plates.plate.wells.skip(1)
      ]);
      if (desktop) {
        await open(tester);
      } else {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(
            home: ExperimentDetailScreen(
          experiment: original,
          reloadFromServer: () async => original,
          plateRepository: plates,
          onChanged: (note) async => saved.add(note),
        )));
        await tester.pumpAndSettle();
      }
      expect(find.text('결과 요약'), findsOneWidget);
      await tab(tester, 'results');
      expect(find.text(desktop ? '100%' : '입력 대상 1개 중 1개 완료 · 0개 남음'),
          findsOneWidget);
      expect(find.text('분석 경고 2건 보기'), findsOneWidget);
      await tap(tester, key('analysis-warning-action'));
      expect(key('analysis-warning-summary'), findsOneWidget);
      expect(saved, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: key('plate-results-view'), matching: find.text('결과 입력')),
          findsOneWidget);
      if (!desktop) {
        await tap(tester, key('analysis-warning-action'));
        expect(key('analysis-warning-summary'), findsOneWidget);
      }
    });
  }

  testWidgets(
      'mobile shares Plate reads and refreshes both tabs without losing the memo',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ExperimentDetailScreen(
            experiment: original,
            plateRepository: plates,
            onChanged: (note) async => saved.add(note))));
    await tester.pumpAndSettle();
    final field = key('note-cell-reference');
    await tester.enterText(field, 'reference');
    await tab(tester, 'results');
    expect(plates.reads, 1);
    expect(key('analysis-warning-action'), findsNothing);
    final plate = plates.plate;
    plates.plate = plate.copyWith(wells: [
      plate.wells.first.copyWith(
          cellCondition: const CellCondition(name: 'A'), resultValue: 0),
      ...plate.wells.skip(1),
    ]);
    await tap(tester, find.byTooltip('현황 다시 불러오기'));
    expect(find.text('입력 대상 1개 중 1개 완료 · 0개 남음'), findsOneWidget);
    expect(find.text('분석 경고 2건 보기'), findsOneWidget);
    await tab(tester, 'design');
    expect(plates.reads, 2);
    expect(tester.widget<TextField>(field).decoration!.helperText,
        contains('세포 1개 · 배지 0개'));
    expect(tester.widget<TextField>(field).controller!.text, 'reference');
    expect(saved, isEmpty);
  });

  for (final desktop in [true, false]) {
    testWidgets(
        'reference memo counts distinct active conditions without reloading on typing, desktop=$desktop',
        (tester) async {
      const cell = CellCondition(name: 'A');
      const medium = AssayCondition(medium: 'X', vehiclePercent: 0);
      final plate = plates.plate;
      plates.plate = plate.copyWith(cellOrder: const [
        CellCondition(name: 'unused')
      ], wells: [
        plate.wells[0].copyWith(cellCondition: cell, assayCondition: medium),
        plate.wells[1].copyWith(cellCondition: cell, assayCondition: medium),
        plate.wells[2].copyWith(cellCondition: const CellCondition(name: 'B')),
        ...plate.wells.skip(3),
      ]);
      if (desktop) {
        await open(tester);
      } else {
        await tester.pumpWidget(MaterialApp(
            home: ExperimentDetailScreen(
                experiment: original,
                plateRepository: plates,
                onChanged: (note) async => saved.add(note))));
        await tester.pumpAndSettle();
      }
      final field = key('note-cell-reference');
      expect(tester.widget<TextField>(field).decoration!.helperText,
          contains('세포 2개 · 배지 1개'));
      await tester.enterText(field, 'reference');
      await tester.pumpAndSettle();
      expect(plates.reads, 1);
      expect(saved, isEmpty);
      expect(plates.plate.wells[0].cellCondition, cell);
    });
  }

  testWidgets(
      'desktop step editor reorders, validates and applies only a draft',
      (tester) async {
    await open(tester,
        experiment: original.copyWith(tasks: const [
          ExperimentTask(id: 'a', title: '첫 단계', plannedMinutes: 10),
          ExperimentTask(id: 'b', title: '두 번째'),
          ExperimentTask(id: 'c', title: '세 번째'),
        ]));
    await tab(tester, 'execution');
    await tap(tester, key('edit-protocol-steps'));
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(tester.getTopRight(key('protocol-row-a')).dx,
        lessThan(tester.getTopLeft(key('protocol-title-a')).dx));
    await tester.enterText(key('protocol-title-a'), '첫 단계 편집');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, find.text('계속 편집'));
    final start = tester.getCenter(key('protocol-drag-a'));
    final height = tester.getSize(key('protocol-row-a')).height;
    final pointer =
        await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await pointer.moveBy(const Offset(0, 4));
    await tester.pump();
    await pointer.moveTo(start + Offset(0, height * .8));
    await tester.pumpAndSettle();
    await pointer.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(key('protocol-row-b')).dy,
        lessThan(tester.getTopLeft(key('protocol-row-a')).dy));
    await tap(tester, key('protocol-row-b'));
    await tester.enterText(key('protocol-title-b'), ' ');
    await tap(tester, key('protocol-row-c'));
    await tap(tester, key('apply-protocol-draft'));
    expect(find.text('단계 이름을 입력해주세요.'), findsOneWidget);
    await tester.enterText(key('protocol-title-b'), '내용 변경');
    await tap(tester, key('protocol-add-task'));
    final editor = find.descendant(
        of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(editor, '새 단계');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(saved, isEmpty);
    await tap(tester, key('save-experiment-note'));
    expect(saved.single.tasks.map((t) => t.title),
        ['내용 변경', '첫 단계 편집', '세 번째', '새 단계']);
    expect(saved.single.tasks[1].plannedMinutes, 10);
  });

  testWidgets(
      'desktop preset comparison and change reasons keep execution history',
      (tester) async {
    final task = original.tasks.first.copyWith(startedAt: DateTime.utc(2026));
    await open(tester,
        experiment: original
            .copyWith(status: ExperimentStatus.inProgress, tasks: [task]));
    await tap(tester, key('edit-protocol-steps'));
    expect(tester.widget<TextButton>(key('protocol-delete-first')).onPressed,
        isNull);
    await tap(tester, find.byTooltip('닫기'));
    await tab(tester, 'design');
    await tap(tester, key('compare-protocol-preset'));
    expect(tester.widget<ChoiceChip>(key('protocol-preset-replace')).onSelected,
        isNull);
    await tap(tester, key('protocol-preset-append'));
    expect(find.text('추가 4개 · 삭제 0개'), findsOneWidget);
    expect(tester.getTopLeft(find.text('변경 전 1개')).dx,
        lessThan(tester.getTopLeft(find.text('변경 후 5개')).dx));
    await tap(tester, key('apply-protocol-preset'));
    expect(saved, isEmpty);
    await tap(tester, key('save-experiment-note'));
    await tap(tester, key('confirm-protocol-change'));
    expect(find.text('변경 사유를 입력해주세요.'), findsOneWidget);
    await tester.enterText(key('protocol-change-reason'), '사유 입력');
    await tap(tester, key('confirm-protocol-change'));
    expect(saved.single.revisions.single.reason, '사유 입력');
    expect(saved.single.tasks.first.startedAt, task.startedAt);
    await tab(tester, 'results');
    await tap(tester, find.text('상세 보기'));
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('노트 변경 상세'), findsOneWidget);
    expect(find.textContaining('사유 입력'), findsWidgets);
  });

  testWidgets('desktop requires confirmation to finish without a start',
      (tester) async {
    await open(tester);
    await tab(tester, 'execution');
    await tap(tester, find.text('첫 번째 단계'));
    await tap(tester, find.text('완료로 기록'));
    expect(saved, isEmpty);
    expect(find.text('시작 시각 없이 완료할까요?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    await tap(tester, find.text('완료로 기록'));
    await tap(tester, key('confirm-complete-without-start'));
    final task = saved.single.tasks.single;
    expect(task.isCompleted, isTrue);
    expect(task.startedAt, isNull);
    expect(task.completedAt, isNotNull);
  });

  testWidgets(
      'step dialogs share one close button, Escape and input protection',
      (tester) async {
    await open(tester);
    await tab(tester, 'execution');
    await tap(tester, find.text('첫 번째 단계'));
    await tap(tester, key('task-actual-times-first'));
    final close = find.descendant(
        of: find.byType(Dialog), matching: find.byIcon(Icons.close));
    expect(close, findsOneWidget);
    expect(tester.getTopLeft(key('task-actual-start')).dx,
        lessThan(tester.getTopLeft(key('task-actual-completion')).dx));
    await tester.enterText(key('task-actual-reason'), '입력 유지');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, find.text('계속 입력'));
    expect(find.text('입력 유지'), findsOneWidget);
    await tap(tester, close);
    await tap(tester, find.text('버리기'));
    await tap(tester, key('task-skip-first'));
    expect(close, findsOneWidget);
    final reason = find.descendant(
        of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(reason, '사유 작성 중');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, find.text('계속 입력'));
    await tap(tester, key('confirm-task-reset'));
    expect(saved.single.tasks.single.executionMetadata.skipReason, '사유 작성 중');
    await tap(tester, key('task-history-first'));
    expect(close, findsOneWidget);
    expect(find.text('단계 실행 이력'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('note forms close safely and keep quick-add drafts until save',
      (tester) async {
    await open(tester);
    await tap(tester, find.text('시약·장비 추가'));
    await tester.enterText(key('resource-name-field'), '테스트 기록');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, find.text('계속 편집'));
    await tap(tester, find.widgetWithText(FilledButton, '추가'));
    await tab(tester, 'execution');
    await tap(tester, find.text('단계 추가'));
    await tester.enterText(key('new-experiment-task-field'), '검토');
    await tap(tester, find.byTooltip('닫기'));
    await tap(tester, find.text('계속 편집'));
    await tap(tester, find.widgetWithText(FilledButton, '추가'));
    expect(saved, isEmpty);
    await tap(tester, key('save-experiment-note'));
    expect(saved.single.tasks.last.title, '검토');
    expect(saved.single.resources.single.name, '테스트 기록');
  });

  testWidgets('step saves leave the memo draft intact until Ctrl + S',
      (tester) async {
    await open(tester);
    await tab(tester, 'execution');
    expect(tester.getTopLeft(memo).dx,
        greaterThan(tester.getTopRight(find.text('실행 단계')).dx));
    expect(find.text('노트 저장'), findsOneWidget);
    expect(find.text('즉시 저장'), findsOneWidget);
    expect(find.text('본문 수동 저장'), findsOneWidget);
    expect(find.text('본문 미저장'), findsNothing);
    await tester.enterText(memo, '작성 중');
    await tester.tap(key('focused-task-first'));
    await tester.pumpAndSettle();
    expect(saved.single.notes, isEmpty);
    expect(find.text('본문 미저장'), findsOneWidget);
    expect(find.text('노트 저장 후 Plate 열기'), findsWidgets);
    expect(saved.single.tasks.single.startedAt, isNotNull);
    await tab(tester, 'design');
    await tab(tester, 'execution');
    expect(tester.widget<TextField>(memo).controller!.text, '작성 중');
    await tester.tap(memo);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(saved.last.notes, '작성 중');
    expect(find.text('본문 미저장'), findsNothing);
    expect(find.text('노트 저장 후 Plate 열기'), findsNothing);
    expect(
        saved.last.tasks.single.startedAt, saved.first.tasks.single.startedAt);
    expect(plates.reads, 1);
    expect(await guard.requestExit(), isTrue);
  });

  testWidgets('only a changed note announces the write before Plate navigation',
      (tester) async {
    var fail = true;
    await open(tester, onSave: (note) async {
      if (fail) throw StateError('offline');
      saved.add(note);
    });
    final title = key('desktop-note-title');
    expect(find.text('노트 저장 후 Plate 열기'), findsNothing);
    await tester.enterText(title, '변경');
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: key('experiment-section-plate'),
            matching: find.text('노트 저장 후 Plate 열기')),
        findsOneWidget);
    await tab(tester, 'results');
    expect(find.text('노트를 먼저 저장한 뒤 Plate로 이동합니다.'), findsOneWidget);
    await tab(tester, 'plate');
    expect(find.byType(PlateEditorScreen), findsNothing);
    expect(find.text('서버 저장 실패'), findsWidgets);
    await tab(tester, 'design');
    expect(tester.widget<TextField>(title).controller!.text, '변경');
    fail = false;
    await tab(tester, 'plate');
    expect(saved.single.title, '변경');
    expect(find.byType(PlateEditorScreen), findsOneWidget);
  });

  testWidgets('typing during the Plate save keeps the newer draft in the note',
      (tester) async {
    final gate = Completer<void>();
    await open(tester, onSave: (note) async {
      saved.add(note);
      await gate.future;
    });
    await tab(tester, 'execution');
    await tester.enterText(memo, '첫 입력');
    await tester.pump();
    await tester.tap(key('experiment-section-plate'));
    await tester.pump();
    await tester.enterText(memo, '추가 입력');
    gate.complete();
    await tester.pumpAndSettle();
    expect(saved.single.notes, '첫 입력');
    expect(find.byType(PlateEditorScreen), findsNothing);
    expect(tester.widget<TextField>(memo).controller!.text, '추가 입력');
    expect(find.text('본문 미저장'), findsOneWidget);
    expect(find.text('저장 중에 추가한 변경은 아직 저장되지 않았습니다.'), findsOneWidget);
    await tab(tester, 'plate');
    expect(saved.last.notes, '추가 입력');
    expect(find.byType(PlateEditorScreen), findsOneWidget);
  });

  testWidgets('mobile shows the save scope and clears it on reverting a memo',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: ExperimentDetailScreen(
            experiment: original,
            plateRepository: plates,
            onChanged: (note) async => saved.add(note))));
    await tester.pumpAndSettle();
    await tab(tester, 'execution');
    expect(find.text('즉시 저장'), findsOneWidget);
    await tester.scrollUntilVisible(memo, 220,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(memo, '작성 중');
    await tester.pumpAndSettle();
    expect(find.text('본문 미저장'), findsOneWidget);
    await tab(tester, 'results');
    expect(find.text('저장되지 않은 변경'), findsOneWidget);
    expect(find.text('노트를 먼저 저장한 뒤 Plate로 이동합니다.'), findsOneWidget);
    await tab(tester, 'execution');
    await tester.scrollUntilVisible(memo, 220,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(memo, '');
    await tester.pumpAndSettle();
    expect(find.text('본문 미저장'), findsNothing);
    await tab(tester, 'results');
    expect(find.text('노트를 먼저 저장한 뒤 Plate로 이동합니다.'), findsNothing);
    expect(saved, isEmpty);
  });

  testWidgets('the workspace cannot replace a dirty or saving note',
      (tester) async {
    final save = Completer<void>();
    await open(tester, onSave: (_) => save.future);
    await tester.enterText(key('desktop-note-title'), '편집한 제목');
    final pending = guard.requestExit();
    await tester.pumpAndSettle();
    expect(find.text('저장 후 나가기'), findsOneWidget);
    await tester.tap(find.text('계속 편집'));
    await tester.pumpAndSettle();
    expect(await pending, isFalse);
    await tester.tap(key('save-experiment-note'));
    await tester.pump();
    expect(await guard.requestExit(), isFalse);
    save.complete();
    await tester.pumpAndSettle();
    expect(await guard.requestExit(), isTrue);
  });

  testWidgets('results jump to missing used wells and refresh on Plate exit',
      (tester) async {
    plates.plate = plates.plate.copyWith(wells: [
      for (final well in plates.plate.wells)
        switch (well.label) {
          'A1' => well.copyWith(resultValue: 0),
          'B2' => well.copyWith(volumeValue: 1),
          'C3' => well.copyWith(excluded: true),
          _ => well,
        }
    ]);
    await open(tester);
    await tab(tester, 'results');
    expect(find.text('1 / 2칸 입력 완료'), findsOneWidget);
    expect(key('missing-result-A1'), findsNothing);
    expect(key('missing-result-C3'), findsNothing);
    await tester.ensureVisible(key('missing-result-B2'));
    await tester.pumpAndSettle();
    await tester.tap(key('missing-result-B2'));
    await tester.pumpAndSettle();
    final editor =
        tester.widget<PlateEditorScreen>(find.byType(PlateEditorScreen));
    expect(editor.initialPosition?.label, 'B2');
    expect(editor.initialResultsView, isTrue);
    expect(saved, isEmpty);
    plates.plate = plates.plate.copyWith(wells: [
      for (final well in plates.plate.wells)
        well.label == 'B2' ? well.copyWith(resultValue: 0.1) : well
    ]);
    await tab(tester, 'results');
    expect(key('missing-result-B2'), findsNothing);
    expect(find.text('2 / 2칸 입력 완료'), findsOneWidget);
  });
}
