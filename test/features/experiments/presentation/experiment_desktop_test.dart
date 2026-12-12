import 'dart:async';

import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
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
      {Future<void> Function(Experiment)? onSave}) async {
    await tester.binding.setSurfaceSize(const Size(864, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ExperimentDetailScreen(
      experiment: original,
      plateRepository: plates,
      exitGuard: guard,
      reloadFromServer: () async => original,
      onChanged: onSave ?? (note) async => saved.add(note),
    ))));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(key('experiment-section-$name'));
    await tester.pumpAndSettle();
  }

  testWidgets('step saves leave the memo draft intact until Ctrl + S',
      (tester) async {
    await open(tester);
    await tab(tester, 'execution');
    expect(tester.getTopLeft(memo).dx,
        greaterThan(tester.getTopRight(find.text('실행 단계')).dx));
    await tester.enterText(memo, '작성 중');
    await tester.tap(key('focused-task-first'));
    await tester.pumpAndSettle();
    expect(saved.single.notes, isEmpty);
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
    expect(
        saved.last.tasks.single.startedAt, saved.first.tasks.single.startedAt);
    expect(plates.reads, 1);
    expect(await guard.requestExit(), isTrue);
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
    await tester.tap(find.widgetWithText(TextButton, '저장'));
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
