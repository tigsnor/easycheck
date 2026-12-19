import 'dart:async';
import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/experiments/data/experiment_repository.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('long mobile title leaves the primary task action visible',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    final note = Experiment(
        id: 'narrow',
        tasks: const [ExperimentTask(id: 'first', title: '실험 준비')],
        title: '공동 프로젝트 주간 측정 데이터 확인 및 장비 비교 기록 · 1차',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026));
    await tester.pumpWidget(MaterialApp(
        theme: buildEasyCheckTheme(),
        home: ExperimentDetailScreen(
            experiment: note,
            reloadFromServer: () async => note,
            onChanged: (_) async {})));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('experiment-section-execution')));
    await tester.pumpAndSettle();
    final start = find.text('시작하고 저장');
    expect(start.hitTestable(), findsOneWidget);
    expect(
        tester
            .getBottomLeft(find.ancestor(
                of: start,
                matching: find.byWidgetPredicate((w) => w is FilledButton)))
            .dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(NavigationBar)).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('retrying after reverting a failed account edit clears the error',
      (tester) async {
    final original = Experiment(
        id: 'account',
        title: 'Original',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026));
    final attempts = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: ExperimentDetailScreen(
        experiment: original,
        reloadFromServer: () async => original,
        onChanged: (note) async {
          attempts.add(note.title);
          if (attempts.length == 1) {
            throw const ExperimentRepositoryFailure('저장 오류');
          }
        },
      ),
    ));
    final title = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '실험 제목');
    final save = find.widgetWithText(TextButton, '저장');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(attempts, isEmpty);
    await tester.enterText(title, 'Changed');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('저장 오류'), findsOneWidget);
    await tester.enterText(title, original.title);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(attempts, ['Changed', 'Original']);
    expect(find.text('서버 저장 실패'), findsNothing);
  });

  testWidgets('account note conflict keeps edits through a failed refresh',
      (tester) async {
    final original = Experiment(
      id: 'account',
      title: 'Original',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final latest =
        original.copyWith(title: 'Saved elsewhere', notes: '세포수: 서버 메모');
    var rejectSave = true;
    var rejectReload = true;
    var writes = 0;
    Experiment? saved;
    await tester.pumpWidget(MaterialApp(
      home: ExperimentDetailScreen(
        experiment: original,
        reloadFromServer: () async {
          if (rejectReload) {
            throw const ExperimentRepositoryFailure('테스트 연결 오류');
          }
          return latest;
        },
        onChanged: (note) async {
          writes++;
          if (rejectSave) throw const ExperimentWriteConflict();
          saved = note;
        },
      ),
    ));
    await tester.pumpAndSettle();
    final title = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '실험 제목');
    final save = find.widgetWithText(TextButton, '저장');
    final refresh = find.byKey(const ValueKey('resolve-note-conflict'));
    final confirm = find.byKey(const ValueKey('confirm-reload-cloud-note'));
    await tester.enterText(title, 'Unsaved title');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(find.text('서버 저장 실패'), findsWidgets);
    expect(tester.widget<TextButton>(save).onPressed, isNull);

    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await tester.tap(find.text('계속 편집'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, 'Unsaved title');

    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('테스트 연결 오류'), findsOneWidget);
    expect(tester.widget<TextField>(title).controller!.text, 'Unsaved title');
    expect(refresh, findsOneWidget);

    rejectReload = false;
    rejectSave = false;
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, 'Saved elsewhere');
    expect(find.text('서버 기록 확인됨'), findsOneWidget);
    expect(writes, 1);
    await tester.enterText(title, 'New title');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved!.title, 'New title');
    expect(saved!.notes, '세포수: 서버 메모');
    expect(writes, 2);
  });

  testWidgets(
      'legacy completed tasks show missing timestamps without inventing them',
      (tester) async {
    Experiment? saved;
    final experiment = Experiment(
        id: 'legacy-task',
        title: 'Legacy',
        status: ExperimentStatus.inProgress,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        tasks: const [ExperimentTask(id: 't', title: '반응', isCompleted: true)]);
    await tester.pumpWidget(MaterialApp(
        home: ExperimentDetailScreen(
            experiment: experiment,
            onChanged: (value) async => saved = value)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    expect(find.text('완료 시각 미기록 · 시작 시각 미기록'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pumpAndSettle();
    expect(saved!.tasks.single.toJson(), experiment.tasks.single.toJson());
  });

  testWidgets(
      'edits made during a save stay dirty and cannot be silently discarded',
      (tester) async {
    final gate = Completer<void>();
    Experiment? saved;
    final experiment = Experiment(
        id: 'e',
        title: 'Original',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026));
    await tester.pumpWidget(MaterialApp(
        home: _DetailRouteHarness(
            experiment: experiment,
            onChanged: (value) async {
              saved = value;
              await gate.future;
            })));
    await tester.tap(find.text('상세 열기'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Original'), 'First edit');
    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pump();
    await tester.enterText(
        find.widgetWithText(TextField, 'First edit'), 'Second edit');
    gate.complete();
    await tester.pumpAndSettle();
    expect(saved!.title, 'First edit');
    expect(find.text('저장 중에 추가한 변경은 아직 저장되지 않았습니다.'), findsOneWidget);
    expect(find.text('실험 노트를 저장했습니다.'), findsNothing);
    expect(find.text('저장되지 않은 변경'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('저장하지 않은 변경이 있습니다'), findsOneWidget);
    await tester.tap(find.text('저장 후 나가기'));
    await tester.pumpAndSettle();
    expect(saved!.title, 'Second edit');
    expect(find.text('상세 열기'), findsOneWidget);
  });

  testWidgets('warns before leaving with unsaved experiment changes', (
    tester,
  ) async {
    final experiment = Experiment(
      id: 'experiment-unsaved',
      title: 'Original title',
      createdAt: DateTime.utc(2026, 9, 16),
      updatedAt: DateTime.utc(2026, 9, 16),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: _DetailRouteHarness(
          experiment: experiment,
          onChanged: (_) async {},
        ),
      ),
    );
    await tester.tap(find.text('상세 열기'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Original title'),
      'Changed title',
    );
    await tester.pump();
    expect(find.text('저장되지 않은 변경'), findsWidgets);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('저장하지 않은 변경이 있습니다'), findsWidgets);
    await tester.tap(find.text('계속 편집'));
    await tester.pumpAndSettle();
    expect(find.text('Changed title'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하지 않고 나가기'));
    await tester.pumpAndSettle();
    expect(find.text('상세 열기'), findsOneWidget);
  });

  testWidgets('saves experiment changes before leaving when requested', (
    tester,
  ) async {
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-save-exit',
      title: 'Before',
      createdAt: DateTime.utc(2026, 9, 16),
      updatedAt: DateTime.utc(2026, 9, 16),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: _DetailRouteHarness(
          experiment: experiment,
          onChanged: (value) async => saved = value,
        ),
      ),
    );
    await tester.tap(find.text('상세 열기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Before'), 'After');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장 후 나가기'));
    await tester.pumpAndSettle();

    expect(saved?.title, 'After');
    expect(find.text('상세 열기'), findsOneWidget);
  });

  testWidgets('shows a persistent experiment save failure and retries', (
    tester,
  ) async {
    var saveCalls = 0;
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-save-retry',
      title: 'Before',
      createdAt: DateTime.utc(2026, 9, 17),
      updatedAt: DateTime.utc(2026, 9, 17),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (value) async {
            saveCalls++;
            if (saveCalls == 1) throw StateError('simulated save failure');
            saved = value;
          },
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Before'), 'After');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pumpAndSettle();

    expect(find.text('저장 실패'), findsWidgets);
    expect(find.byKey(const ValueKey('retry-save-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('retry-save-button')));
    await tester.pumpAndSettle();

    expect(saveCalls, 2);
    expect(saved?.title, 'After');
    expect(find.text('저장 실패'), findsNothing);
    expect(find.textContaining('저장됨'), findsOneWidget);
  });

  testWidgets('shows a missing experiment title beside the field', (
    tester,
  ) async {
    final experiment = Experiment(
      id: 'experiment-title-validation',
      title: 'Before',
      createdAt: DateTime.utc(2026, 9, 17),
      updatedAt: DateTime.utc(2026, 9, 17),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (_) async {},
        ),
      ),
    );

    await tester.enterText(find.widgetWithText(TextField, 'Before'), '');
    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pump();

    expect(find.text('실험 제목을 입력해주세요.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Recovered title');
    await tester.pump();
    expect(find.text('실험 제목을 입력해주세요.'), findsNothing);
  });

  testWidgets('tracks and saves experiment execution tasks', (tester) async {
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-1',
      title: 'CCK-8 test',
      experimentType: 'CCK-8',
      createdAt: DateTime.utc(2026, 9, 15),
      updatedAt: DateTime.utc(2026, 9, 15),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (experiment) async => saved = experiment,
        ),
      ),
    );

    await tester
        .tap(find.byKey(const ValueKey('experiment-section-execution')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    expect(find.text('실행 체크리스트'), findsOneWidget);
    expect(find.text('0/7 완료'), findsOneWidget);

    final taskTitle = find.byKey(const ValueKey('task-title-default-0'));
    await tester.ensureVisible(taskTitle);
    await tester.pumpAndSettle();
    await tester.tap(taskTitle);
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('0/7 완료'), findsOneWidget);
    final complete =
        find.byKey(const ValueKey('task-complete-without-start-default-0'));
    await tester.ensureVisible(complete);
    await tester.pumpAndSettle();
    await tester.tap(complete);
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester
        .tap(find.byKey(const ValueKey('confirm-complete-without-start')));
    await tester.pumpAndSettle();
    expect(find.text('1/7 완료'), findsOneWidget);

    await tester.ensureVisible(find.text('단계 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('단계 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-experiment-task-field')),
      '현미경 사진 촬영',
    );
    await tester.tap(find.widgetWithText(FilledButton, '추가'));
    await tester.pumpAndSettle();
    expect(find.text('현미경 사진 촬영'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pumpAndSettle();
    expect(saved!.tasks, hasLength(7));
    await tester.enterText(
        find.byKey(const ValueKey('protocol-change-reason')), '관찰 사진 추가');
    await tester.tap(find.byKey(const ValueKey('confirm-protocol-change')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.tasks, hasLength(8));
    expect(saved!.tasks.first.isCompleted, isTrue);
    expect(saved!.tasks.first.startedAt, isNull);
    expect(saved!.tasks.first.completedAt, isNotNull);
    expect(saved!.tasks.last.title, '현미경 사진 촬영');
  });

  testWidgets('records task start, elapsed time, and completion', (
    tester,
  ) async {
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-2',
      title: 'Timed CCK-8 test',
      experimentType: 'CCK-8',
      createdAt: DateTime.utc(2026, 9, 15),
      updatedAt: DateTime.utc(2026, 9, 15),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (experiment) async => saved = experiment,
        ),
      ),
    );

    await tester
        .tap(find.byKey(const ValueKey('experiment-section-execution')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const PageStorageKey('all-experiment-tasks')));
    await tester.pumpAndSettle();
    final taskTitle = find.byKey(const ValueKey('task-title-default-0'));
    await tester.ensureVisible(taskTitle);
    await tester.pumpAndSettle();
    await tester.tap(taskTitle);
    await tester.pumpAndSettle();
    final timerButton = find.byKey(
      const ValueKey('experiment-task-timer-default-0'),
    );
    await tester.ensureVisible(timerButton);
    await tester.pumpAndSettle();
    await tester.tap(timerButton);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('경과'), findsWidgets);
    expect(find.descendant(of: timerButton, matching: find.text('완료하고 저장')),
        findsOneWidget);

    await tester.ensureVisible(timerButton);
    await tester.pumpAndSettle();
    await tester.tap(timerButton);
    await tester.pump();
    expect(find.textContaining('완료 ·'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pump();
    expect(saved!.tasks.first.startedAt, isNotNull);
    expect(saved!.tasks.first.completedAt, isNotNull);
    expect(
      saved!.tasks.first.completedAt!.isBefore(saved!.tasks.first.startedAt!),
      isFalse,
    );
  });

  testWidgets('records researcher and reagent lot information', (tester) async {
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-3',
      title: 'Resource tracking test',
      createdAt: DateTime.utc(2026, 9, 15),
      updatedAt: DateTime.utc(2026, 9, 15),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (experiment) async => saved = experiment,
        ),
      ),
    );

    await tester.enterText(find.widgetWithText(TextField, '담당자'), '홍길동');
    await tester.scrollUntilVisible(
      find.text('시약·장비 추가'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('시약·장비 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('시약·장비 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('resource-name-field')),
      'CCK-8',
    );
    await tester.enterText(
      find.byKey(const ValueKey('resource-lot-field')),
      'LOT-123',
    );
    await tester.tap(find.widgetWithText(FilledButton, '추가'));
    await tester.pumpAndSettle();

    expect(find.text('CCK-8'), findsWidgets);
    expect(find.textContaining('Lot LOT-123'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pump();
    expect(saved!.researcher, '홍길동');
    expect(saved!.resources.single.name, 'CCK-8');
    expect(saved!.resources.single.lotOrSerial, 'LOT-123');
  });

  testWidgets('locks completed notes and records the reason after editing', (
    tester,
  ) async {
    Experiment? saved;
    final experiment = Experiment(
      id: 'experiment-4',
      title: 'Completed test',
      status: ExperimentStatus.completed,
      completedAt: DateTime.utc(2026, 9, 15, 10),
      createdAt: DateTime.utc(2026, 9, 15),
      updatedAt: DateTime.utc(2026, 9, 15, 10),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentDetailScreen(
          experiment: experiment,
          onChanged: (experiment) async => saved = experiment,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('experiment-section-design')));
    await tester.pumpAndSettle();
    expect(find.text('완료된 실험 노트입니다'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '저장'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Completed test'))
          .enabled,
      isFalse,
    );
    await tester.scrollUntilVisible(
      find.text('96-well Plate 보기'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('96-well Plate 보기'), findsOneWidget);

    await tester.tap(find.text('수정 잠금 해제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '수정 시작'));
    await tester.pump();
    expect(find.text('수정 사유를 입력해주세요.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('completion-edit-reason-field')),
      'Lot 번호 정정',
    );
    await tester.tap(find.widgetWithText(FilledButton, '수정 시작'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Completed test'),
      -400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Completed test'),
      'Corrected test',
    );
    await tester.tap(find.widgetWithText(TextButton, '저장'));
    await tester.pump();

    expect(saved!.title, 'Corrected test');
    expect(saved!.revisions.first.summary, '완료 후 정정 시작');
    expect(saved!.revisions.first.reason, 'Lot 번호 정정');
    expect(saved!.revisions.last.before!.title, 'Completed test');
    expect(saved!.status, ExperimentStatus.correcting);
    expect(find.text('정정 중 · 재검토 필요'), findsWidgets);
  });
}

class _DetailRouteHarness extends StatelessWidget {
  const _DetailRouteHarness({
    required this.experiment,
    required this.onChanged,
  });

  final Experiment experiment;
  final Future<void> Function(Experiment) onChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ExperimentDetailScreen(
                experiment: experiment,
                onChanged: onChanged,
              ),
            ),
          ),
          child: const Text('상세 열기'),
        ),
      ),
    );
  }
}
