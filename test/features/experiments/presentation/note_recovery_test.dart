import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/shared/data/draft_journal.dart';
import 'package:easycheck/shared/data/recovery_store.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage implements RecoveryStore {
  final _rows = <String, Map<String, String>>{};
  bool rejectWrites = false;

  @override
  Future<Map<String, String>> read(String bucket) async => {...?_rows[bucket]};

  @override
  Future<void> write(String bucket, String id, String value) async {
    if (rejectWrites) throw StateError('quota');
    (_rows[bucket] ??= {})[id] = value;
  }

  @override
  Future<void> remove(String bucket, String id) async {
    _rows[bucket]?.remove(id);
  }
}

class _Plates extends Fake implements PlateRepository {
  @override
  Future<Plate?> loadPlate(String experimentId) async => null;
}

void main() {
  final now = DateTime.utc(2026, 12, 15);
  final original = Experiment(
      id: 'n',
      title: '서버 제목',
      notes: '서버 본문',
      createdAt: now,
      updatedAt: now,
      tasks: const [ExperimentTask(id: 'first', title: '처음 단계')]);
  late _Storage store;
  late bool active;
  late List<Experiment> saved;

  setUp(() {
    store = _Storage();
    active = true;
    saved = [];
  });
  DraftJournal journal() => DraftJournal(
      scope: 'a' * 64,
      experimentId: original.id,
      kind: 'note',
      isActive: () => active,
      store: store);

  Finder key(String id) => find.byKey(ValueKey(id));
  final title = key('desktop-note-title');
  final review = key('review-note-recovery');
  final apply = key('apply-note-recovery');
  final save = find.widgetWithText(TextButton, '저장');

  Future<void> open(WidgetTester tester,
      {bool desktop = true, Experiment? latest, DraftJournal? editor}) async {
    // No back button or exit guard runs when a browser reloads.
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1040, 740) : const Size(360, 740);
    addTearDown(tester.view.reset);
    final note = latest ?? original;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ExperimentDetailScreen(
                experiment: note,
                exitGuard: desktop ? WorkspaceExitGuard() : null,
                plateRepository: _Plates(),
                reloadFromServer: () async => note,
                recovery: editor ?? journal(),
                onChanged: (value) async => saved.add(value)))));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final desktop in [true, false]) {
    testWidgets('only an explicit save sends recovered text, desktop=$desktop',
        (tester) async {
      final field = desktop
          ? title
          : find.byWidgetPredicate((widget) =>
              widget is TextField && widget.decoration?.hintText == '실험 제목');
      await open(tester, desktop: desktop);
      await tester.enterText(field, '로컬 초안');
      await open(tester, desktop: desktop);
      expect(tester.widget<TextField>(field).controller!.text, original.title);
      await tap(tester, review);
      if (kIsWeb) {
        expect(find.bySemanticsLabel(RegExp('현재 값.*서버 제목')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('기기 초안.*로컬 초안')), findsOneWidget);
      }
      await tap(tester, key('recover-note-title'));
      await tap(tester, apply);
      expect(tester.widget<TextField>(field).controller!.text, '로컬 초안');
      expect(saved, isEmpty);
      expect(await journal().pending(), hasLength(1));
      await tap(tester, save);
      expect(saved.single.title, '로컬 초안');
      expect(await journal().pending(), isEmpty);
    });
  }

  testWidgets('Escape retains the draft and deleting it needs confirmation',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '삭제 전 검토');
    await open(tester);
    await tap(tester, review);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, review);
    await tap(tester, key('discard-note-recovery'));
    expect(await journal().pending(), hasLength(1));
    await tap(tester, key('confirm-discard-note-recovery'));
    expect(await journal().pending(), isEmpty);
    expect(review, findsNothing);
    expect(saved, isEmpty);
  });

  testWidgets('a damaged record can only be reviewed and removed',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '복구 불가');
    await tester.pumpAndSettle();
    store._rows.values.single.updateAll((_, value) => '$value!');
    await open(tester);
    await tap(tester, review);
    expect(apply, findsNothing);
    await tap(tester, key('discard-note-recovery'));
    await tap(tester, key('confirm-discard-note-recovery'));
    expect(await journal().pending(), isEmpty);
    expect(saved, isEmpty);
  });

  testWidgets('partial restore preserves unselected server changes',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '제목만 복구');
    await tap(tester, key('experiment-section-execution'));
    await tester.enterText(find.widgetWithText(TextField, '실행·관찰 메모'), '이전 메모');
    await open(tester,
        latest: original.copyWith(title: '수정한 제목', notes: '수정한 메모'));
    await tap(tester, review);
    expect(key('recover-note-notes'), findsOneWidget);
    await tap(tester, key('recover-note-title'));
    await tap(tester, apply);
    await tap(tester, save);
    expect(saved.single.title, '제목만 복구');
    expect(saved.single.notes, '수정한 메모');
    expect(await journal().pending(), hasLength(1));
  });

  testWidgets('locked records and a subsequent correction cannot accept drafts',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '이전 입력');
    final locked =
        original.copyWith(status: ExperimentStatus.completed, completedAt: now);
    for (final latest in [locked, locked.beginCorrection('다른 정정', now)]) {
      await open(tester, latest: latest);
      await tap(tester, review);
      expect(find.textContaining('이전 입력'), findsWidgets);
      expect(apply, findsNothing);
    }
    expect(saved, isEmpty);
    expect(await journal().pending(), hasLength(1));
  });

  testWidgets(
      'protocol edits need the original baseline and preserve task history',
      (tester) async {
    await open(tester);
    await tap(tester, key('experiment-section-execution'));
    await tap(tester, key('edit-protocol-steps'));
    await tester.enterText(key('protocol-title-first'), '단계명 수정');
    await tap(tester, key('apply-protocol-draft'));
    await open(tester,
        latest: original
            .copyWith(tasks: [original.tasks.single.copyWith(startedAt: now)]));
    await tap(tester, review);
    expect(apply, findsNothing);
    expect(saved, isEmpty);
    await open(tester);
    await tap(tester, review);
    await tap(tester, key('recover-note-structure'));
    await tap(tester, apply);
    expect(saved, isEmpty);
    await tap(tester, save);
    expect(saved.single.tasks.single.title, '단계명 수정');
    expect(saved.single.tasks.single.startedAt, isNull);
  });

  testWidgets(
      'saving an independent task keeps pending text without replaying the task',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '미저장 제목');
    await tap(tester, key('experiment-section-execution'));
    await tap(tester, key('focused-task-first'));
    final started = saved.single;
    expect(started.title, original.title);
    expect(started.tasks.single.startedAt, isNotNull);
    await open(tester, latest: started);
    await tap(tester, review);
    expect(key('recover-note-structure'), findsNothing);
    await tap(tester, key('recover-note-title'));
    await tap(tester, apply);
    await tap(tester, save);
    expect(saved.last.title, '미저장 제목');
    expect(saved.last.status, ExperimentStatus.inProgress);
    expect(saved.last.tasks.single.toJson(), started.tasks.single.toJson());
  });

  testWidgets('failed local handoff keeps the only recoverable copy',
      (tester) async {
    await open(tester);
    await tester.enterText(title, '보존해야 할 제목');
    final previous = (await journal().pending()).single;
    await open(tester);
    await tap(tester, review);
    await tap(tester, key('recover-note-title'));
    store.rejectWrites = true;
    await tap(tester, apply);
    expect((await journal().pending()).single.id, previous.id);
    expect(saved, isEmpty);
  });

  for (final expired in [false, true]) {
    testWidgets('a stale preview cannot be applied, expired=$expired',
        (tester) async {
      final source = journal();
      await open(tester, editor: source);
      await tester.enterText(title, '검토하던 내용');
      await open(tester);
      await tap(tester, review);
      await tap(tester, key('recover-note-title'));
      if (expired) {
        active = false;
      } else {
        await source.clear();
      }
      await tap(tester, apply);
      expect(tester.widget<TextField>(title).controller!.text, original.title);
      expect(saved, isEmpty);
      active = true;
      expect(await journal().pending(), hasLength(expired ? 1 : 0));
    });
  }
}
