import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../plates/presentation/plate_editor_screen_test.dart'
    show FakePlateRepository;

void main() {
  final at = DateTime.utc(2026, 12, 14);
  final original = Experiment(
      id: 'e',
      title: 'Test',
      createdAt: at,
      updatedAt: at,
      tasks: const [ExperimentTask(id: 'one', title: '첫 단계')]);
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, Widget child, bool desktop) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1024, 720) : const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester
        .pumpWidget(MaterialApp(home: desktop ? Scaffold(body: child) : child));
    await tester.pumpAndSettle();
  }

  for (final desktop in [false, true]) {
    testWidgets(
        'task observations append independently of unsaved note and execution state, desktop=$desktop',
        (tester) async {
      final writes = <Experiment>[];
      await mount(
          tester,
          ExperimentDetailScreen(
              experiment: original,
              exitGuard: desktop ? WorkspaceExitGuard() : null,
              plateRepository: FakePlateRepository(),
              onChanged: (value) async => writes.add(value)),
          desktop);
      await tap(tester, 'experiment-section-execution');
      final action =
          desktop ? 'task-observation-one' : 'focused-observation-one';
      final notes = find.widgetWithText(TextField, '실행·관찰 메모');
      if (!desktop) {
        await tester.scrollUntilVisible(notes, 220,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      }
      await tester.enterText(notes, 'draft');
      await tap(tester, action);
      await tester.enterText(key('observation-input'), '  ');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(key('save-observation')).onPressed,
          isNull);
      await tester.enterText(key('observation-input'), 'first');
      if (desktop) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('계속 편집'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tap(tester, 'save-observation');
      final first = writes.single;
      expect(first.notes, isEmpty);
      expect(first.status, ExperimentStatus.draft);
      expect(first.tasks.single.startedAt, isNull);
      expect(first.tasks.single.observations.single.text, 'first');
      if (!desktop) {
        await tester.scrollUntilVisible(notes, 220,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(notes).controller!.text, 'draft');
      await tap(tester, action);
      expect(find.text('first'), findsOneWidget);
      await tester.enterText(key('observation-input'), 'second');
      await tap(tester, 'save-observation');
      expect(writes.last.tasks.single.observations.map((e) => e.text),
          ['first', 'second']);
      await tap(tester, 'focused-task-one');
      expect(writes.last.tasks.single.startedAt, isNotNull);
      expect(writes.last.tasks.single.observations, hasLength(2));
    });

    testWidgets(
        'well observations preserve old notes and zero, with marker on every tab, desktop=$desktop',
        (tester) async {
      final plate = Plate(id: 'p', experimentId: 'e', name: 'test');
      final repo = FakePlateRepository()
        ..plate = plate.copyWith(wells: [
          plate.wells.first
              .copyWith(note: 'legacy', resultValue: 0, excluded: true),
          ...plate.wells.skip(1),
        ]);
      await mount(
          tester,
          PlateEditorScreen(
              experimentId: 'e',
              repository: repo,
              exitGuard: desktop ? WorkspaceExitGuard() : null),
          desktop);
      await tap(tester, 'well-A1');
      await tap(tester, 'well-observation');
      expect(find.text('legacy'), findsOneWidget);
      await tester.enterText(key('observation-input'), 'record');
      if (!desktop) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        expect(key('save-observation').hitTestable(), findsOneWidget);
      }
      await tap(tester, 'save-observation');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final w = repo.plate!.wells.first;
      expect(repo.saveCount, 1);
      expect(w.observations.single.text, 'record');
      expect(w.note, 'legacy');
      expect(w.excluded, isTrue);
      expect(w.resultValue, 0);
      expect(repo.plate!.wells[1].observations, isEmpty);
      for (final view in ['medium', 'results', 'cells']) {
        await tap(tester, 'plate-$view-view');
        expect(key('well-memo-marker-A1'), findsOneWidget);
        expect(key('well-memo-marker-A2'), findsNothing);
      }
      await tap(tester, 'well-observation');
      expect(find.text('record'), findsOneWidget);
    });
  }

  testWidgets(
      'failed observation retry keeps the original time and does not duplicate',
      (tester) async {
    final writes = <Experiment>[];
    await mount(
        tester,
        ExperimentDetailScreen(
            experiment: original,
            plateRepository: FakePlateRepository(),
            onChanged: (value) async {
              writes.add(value);
              if (writes.length == 1) throw StateError('offline');
            }),
        false);
    await tap(tester, 'experiment-section-execution');
    await tap(tester, 'focused-observation-one');
    await tester.enterText(key('observation-input'), 'keep');
    await tap(tester, 'save-observation');
    expect(writes, hasLength(1));
    expect(
        find.byWidgetPredicate((item) =>
            item is SelectableText && item.data == '미저장 관찰 메모 · keep'),
        findsOneWidget);
    expect(key('retry-task-record').hitTestable(), findsOneWidget);
    await tap(tester, 'retry-task-record');
    expect(writes, hasLength(2));
    expect(writes.last.tasks.single.observations.single.toJson(),
        writes.first.tasks.single.observations.single.toJson());
  });

  testWidgets('failed well observation remains visible until retry',
      (tester) async {
    final repo = FakePlateRepository()
      ..plate = Plate(id: 'p', experimentId: 'e', name: 'test')
      ..failNextSave = true;
    await mount(
        tester, PlateEditorScreen(experimentId: 'e', repository: repo), false);
    await tap(tester, 'well-A1');
    await tap(tester, 'well-observation');
    await tester.enterText(key('observation-input'), 'draft');
    await tap(tester, 'save-observation');
    expect(repo.plate!.wells.first.observations, isEmpty);
    expect(
        find.byWidgetPredicate((item) =>
            item is SelectableText && item.data == 'A1 미저장 관찰 메모 · draft'),
        findsOneWidget);
    expect(key('retry-save-button').hitTestable(), findsOneWidget);
    await tap(tester, 'retry-save-button');
    expect(repo.saveCount, 2);
    expect(repo.plate!.wells.first.observations.single.text, 'draft');
    expect(key('well-memo-marker-A1'), findsOneWidget);
  });

  testWidgets('locked task permits reading only', (tester) async {
    final task = original.tasks.first
        .copyWith(observations: [Observation(recordedAt: at, text: 'saved')]);
    await mount(
        tester,
        ExperimentDetailScreen(
            experiment: original
                .copyWith(status: ExperimentStatus.completed, tasks: [task]),
            plateRepository: FakePlateRepository(),
            onChanged: (_) async => fail('locked')),
        false);
    await tap(tester, 'experiment-section-execution');
    await tap(tester, 'focused-observation-one');
    expect(find.text('saved'), findsOneWidget);
    expect(key('observation-input'), findsNothing);
    expect(key('save-observation'), findsNothing);
  });
}
