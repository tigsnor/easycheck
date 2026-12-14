import 'dart:async';

import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/cloud/plate_cloud_screen.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _AccountClient extends Fake implements PlateCloudClient {
  _AccountClient({Map<String, String>? experiments})
      : experimentsById = experiments ?? {};

  @override
  bool signedIn = false;
  @override
  int get sessionGeneration => 0;
  @override
  String? get templateScope => 'a' * 64;
  bool expireOnSave = false;
  CloudFailure loadPlateError = const CloudPlateUnavailable();
  CloudFailure loadNoteError = const CloudNoteUnavailable();
  final Map<String, String> experimentsById;
  final wells = <String, CloudResult>{};
  final attemptedRevisions = <int>[];
  Completer<void>? pendingRead;

  @override
  Future<void> signIn(String email, String password) async {
    if (email != 'member@example.org' || password != 'password') {
      throw const CloudFailure('계정 정보를 확인해 주세요.');
    }
    signedIn = true;
  }

  @override
  Future<void> signOut() async => signedIn = false;

  @override
  Future<List<CloudExperiment>> experiments() async => [
        for (final item in experimentsById.entries)
          (id: item.key, title: item.value, createdAt: null, updatedAt: null),
      ];

  @override
  Future<void> create(String id, String title) async {
    experimentsById.putIfAbsent(id, () => title);
  }

  @override
  Future<CloudPlateSnapshot> loadPlate(String experimentId) async =>
      throw loadPlateError;

  @override
  Future<CloudNoteSnapshot> loadNote(String experimentId) async =>
      throw loadNoteError;

  @override
  Future<Map<String, CloudResult>> results(String experimentId) async {
    await pendingRead?.future;
    return {...wells};
  }

  @override
  Future<CloudResult> save(String experimentId, String well, double value,
      String unit, int expectedRevision) async {
    attemptedRevisions.add(expectedRevision);
    if (expireOnSave) {
      signedIn = false;
      throw const CloudFailure('세션이 만료되었습니다. 다시 로그인해 주세요.');
    }
    if (expectedRevision != (wells[well]?.revision ?? 0)) {
      throw const CloudFailure('다른 기기에서 이 well을 수정했습니다.', conflict: true);
    }
    return wells[well] =
        (value: value, unit: unit, revision: expectedRevision + 1);
  }

  @override
  void dispose() {}
}

class _PlateStore {
  final experiments = <String, String>{};
  Map<String, Object?>? plate;
  int revision = 0;
  final results = <String, CloudResult>{};
}

class _SharedPlateClient extends _AccountClient {
  _SharedPlateClient(this.store) : super(experiments: store.experiments);

  final _PlateStore store;

  @override
  Future<CloudPlateSnapshot> loadPlate(String experimentId) async => (
        revision: store.revision,
        plate: store.plate,
        results: Map.of(store.results),
      );

  @override
  Future<int> savePlate(String experimentId, int expectedRevision,
      Map<String, Object?> plate) async {
    if (store.revision != expectedRevision) {
      throw const CloudFailure('Plate 버전 충돌', conflict: true);
    }
    final saved = Plate.fromJson(plate);
    expect(saved.experimentId, experimentId);
    store.plate = saved.toJson();
    store.revision++;
    store.results
      ..clear()
      ..addAll({
        for (final well in saved.wells)
          if (well.resultValue != null)
            well.label: (
              value: well.resultValue!,
              unit: well.resultUnit ?? '',
              revision: store.revision
            ),
      });
    return store.revision;
  }
}

class _NotebookStore extends _PlateStore {
  final createdAt = DateTime.utc(2025, 1);
  Experiment? note;
  int noteRevision = 0;
}

class _SharedNotebookClient extends _SharedPlateClient {
  _SharedNotebookClient(this.notebook) : super(notebook);

  final _NotebookStore notebook;

  @override
  Future<CloudNoteSnapshot> loadNote(String experimentId) async => (
        revision: notebook.noteRevision,
        title: notebook.experiments[experimentId]!,
        createdAt: notebook.createdAt,
        note: notebook.note?.toJson(),
      );

  @override
  Future<int> saveNote(String experimentId, int expectedRevision,
      Map<String, Object?> note) async {
    if (notebook.noteRevision != expectedRevision) {
      throw const CloudFailure('실험 노트 버전 충돌', conflict: true);
    }
    final saved = Experiment.fromJson(note);
    expect(saved.id, experimentId);
    notebook.note = saved;
    notebook.experiments[experimentId] = saved.title;
    return ++notebook.noteRevision;
  }
}

class _MobileClient extends _SharedNotebookClient {
  _MobileClient(super.notebook);

  final createIds = <String>[];
  bool loseCreateResponse = false;
  int listReads = 0;
  int noteReads = 0;

  @override
  Future<void> create(String id, String title) async {
    createIds.add(id);
    await super.create(id, title);
    if (loseCreateResponse) throw const CloudFailure('서버 응답 지연');
  }

  @override
  Future<List<CloudExperiment>> experiments() {
    listReads++;
    return super.experiments();
  }

  @override
  Future<CloudNoteSnapshot> loadNote(String experimentId) {
    noteReads++;
    return super.loadNote(experimentId);
  }
}

void main() {
  Finder field(String label) => find.widgetWithText(TextField, label);
  Finder key(String value) => find.byKey(ValueKey(value));
  Future<void> tapTarget(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) =>
      tapTarget(tester, find.text(label));

  Future<void> signIn(WidgetTester tester, PlateCloudClient client) async {
    await tester.pumpWidget(
        MaterialApp(home: PlateCloudScreen(createClient: () => client)));
    await tester.enterText(field('이메일'), 'member@example.org');
    await tester.enterText(field('비밀번호'), 'password');
    await tap(tester, '로그인');
  }

  Future<void> createExperiment(WidgetTester tester) async {
    await tapTarget(tester, key('mobile-create'));
    await tester.enterText(field('새 실험 제목'), '실험 A');
    await tap(tester, '실험 만들기');
  }

  Future<void> open(WidgetTester tester, _AccountClient client) async {
    await signIn(tester, client);
    await createExperiment(tester);
    await tap(tester, 'A1');
  }

  testWidgets(
      'mobile opens a new account note by id even with a duplicate title',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notebook = _NotebookStore()
      ..experiments.addAll({'a': '실험 A', 'b': 'Beta'});
    final client = _MobileClient(notebook);
    await signIn(tester, client);
    expect(find.text('내 실험'), findsOneWidget);
    expect(find.text('member@example.org'), findsOneWidget);
    expect(find.text('계정 실험 열기'), findsNothing);
    expect(field('새 실험 제목'), findsNothing);

    final search = key('mobile-experiment-search');
    await tester.enterText(search, 'BET');
    await tester.pumpAndSettle();
    expect(key('mobile-open-a'), findsNothing);
    expect(key('mobile-open-b'), findsOneWidget);
    await createExperiment(tester);
    final created = client.createIds.single;
    expect(notebook.experiments, {'a': '실험 A', 'b': 'Beta', created: '실험 A'});
    final editor = find.byType(ExperimentDetailScreen);
    expect(
        tester.widget<ExperimentDetailScreen>(editor).experiment.id, created);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(key('mobile-open-$created'), findsOneWidget);
    await tapTarget(tester, key('mobile-open-a'));
    expect(tester.widget<ExperimentDetailScreen>(editor).experiment.id, 'a');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.enterText(search, 'Beta');
    await tap(tester, '로그아웃');
    expect(search, findsNothing);
    expect(find.text('Beta'), findsNothing);
    await signIn(tester, client);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(key('mobile-open-a'), findsOneWidget);
  });

  testWidgets(
      'empty titles are blocked and retrying a lost response reuses the id',
      (tester) async {
    final notebook = _NotebookStore();
    final client = _MobileClient(notebook)..loseCreateResponse = true;
    await signIn(tester, client);
    await tapTarget(tester, key('mobile-create'));
    final title = field('새 실험 제목');
    final submit = find.widgetWithText(FilledButton, '실험 만들기');
    await tester.enterText(title, '   ');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(client.createIds, isEmpty);
    expect(title, findsOneWidget);

    await tester.enterText(title, '실험 A');
    await tapTarget(tester, submit);
    expect(find.text('서버 응답 지연'), findsOneWidget);
    expect(find.byType(ExperimentDetailScreen), findsNothing);
    final id = client.createIds.single;
    client.loseCreateResponse = false;
    await tapTarget(tester, key('mobile-create'));
    expect(tester.widget<TextField>(title).controller!.text, '실험 A');
    await tapTarget(tester, submit);
    expect(client.createIds, [id, id]);
    expect(notebook.experiments, {id: '실험 A'});
    expect(find.byType(ExperimentDetailScreen), findsOneWidget);
  });

  testWidgets(
      'a refresh confirms a lost response before another same-title creation',
      (tester) async {
    final notebook = _NotebookStore();
    final client = _MobileClient(notebook)..loseCreateResponse = true;
    await signIn(tester, client);
    await createExperiment(tester);
    final firstId = client.createIds.single;
    expect(find.text('서버 응답 지연'), findsOneWidget);
    client.loseCreateResponse = false;
    await tapTarget(tester, find.byTooltip('실험 목록 새로고침'));
    expect(key('mobile-open-$firstId'), findsOneWidget);
    await tapTarget(tester, key('mobile-create'));
    final title = field('새 실험 제목');
    expect(tester.widget<TextField>(title).controller!.text, isEmpty);
    await tester.enterText(title, '실험 A');
    await tap(tester, '실험 만들기');
    expect(notebook.experiments.length, 2);
    expect(client.createIds.last, isNot(firstId));
    final editor = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen));
    expect(editor.experiment.id, client.createIds.last);
  });

  testWidgets(
      'resuming refreshes the mobile list but preserves an active draft',
      (tester) async {
    Future<void> resume() async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    final notebook = _NotebookStore();
    final client = _MobileClient(notebook);
    await signIn(tester, client);
    notebook.experiments['b'] = 'PC에서 추가';
    expect(key('mobile-open-b'), findsNothing);
    await resume();
    expect(key('mobile-open-b'), findsOneWidget);
    await tapTarget(tester, key('mobile-open-b'));
    final title = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '실험 제목');
    await tester.enterText(title, '작성 중인 제목');
    final reads = (client.listReads, client.noteReads);
    await resume();
    expect((client.listReads, client.noteReads), reads);
    expect(tester.widget<TextField>(title).controller!.text, '작성 중인 제목');
    expect(notebook.noteRevision, 0);
  });

  const desktop = TargetPlatformVariant(<TargetPlatform>{TargetPlatform.linux});
  Future<void> openWorkspace(
      WidgetTester tester, _NotebookStore notebook) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    notebook.experiments.addAll({'a': 'Alpha', 'b': 'Beta'});
    await signIn(tester, _SharedNotebookClient(notebook));
    await tapTarget(tester, key('workspace-open-a'));
  }

  testWidgets(
      'desktop search, resize and experiment switch preserve dirty notes',
      (tester) async {
    await openWorkspace(tester, _NotebookStore());
    await tester.enterText(key('desktop-note-title'), '작성 중인 제목');
    await tester.enterText(key('workspace-search'), 'BET');
    await tester.pumpAndSettle();
    expect(key('workspace-open-a'), findsNothing);
    await tapTarget(tester, key('workspace-open-b'));
    await tap(tester, '계속 편집');
    tester.view.physicalSize = const Size(800, 510);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1024, 650);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(key('desktop-note-title')).controller!.text,
        '작성 중인 제목');
    await tap(tester, '로그아웃');
    await tap(tester, '계속 편집');
    await tapTarget(tester, key('workspace-open-b'));
    await tap(tester, '저장하지 않고 나가기');
    expect(tester.widget<TextField>(key('desktop-note-title')).controller!.text,
        'Beta');
    await tap(tester, '로그아웃');
    expect(field('비밀번호'), findsOneWidget);
    expect(key('workspace-search'), findsNothing);
  }, variant: desktop);

  testWidgets(
      'desktop shortcuts and new experiment use a dismissible workspace',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tap(tester, '단축키 안내');
    expect(find.text('Esc'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tapTarget(tester, key('workspace-create'));
    await tester.enterText(field('새 실험 제목'), '임시 제목');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, '계속 편집');
    expect(find.text('임시 제목'), findsOneWidget);
    await tapTarget(
        tester,
        find.descendant(
            of: find.byType(Dialog), matching: find.byIcon(Icons.close)));
    await tap(tester, '입력 버리고 닫기');
    await tapTarget(tester, key('workspace-create'));
    expect(
        tester.widget<TextField>(field('새 실험 제목')).controller!.text, isEmpty);
    expect(notebook.experiments.length, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  }, variant: desktop);

  testWidgets('desktop create opens note and uses one list for all tabs',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tapTarget(tester, key('workspace-create'));
    await tester.enterText(field('새 실험 제목'), '새 노트');
    await tap(tester, '실험 만들기');
    expect(tester.widget<TextField>(key('desktop-note-title')).controller!.text,
        '새 노트');
    expect(notebook.experiments.length, 3);
    for (final section in ['execution', 'results', 'plate', 'design']) {
      await tapTarget(tester, key('experiment-section-$section'));
      expect(key('workspace-open-a'), findsOneWidget);
    }
    expect(notebook.revision, 0);
    expect(notebook.noteRevision, 0);
  }, variant: desktop);

  testWidgets(
      'desktop condition edits and results share the cloud Plate, draft guards and revision history',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tapTarget(tester, key('experiment-section-plate'));
    for (final size in [
      const Size(1024, 560),
      const Size(1024, 600),
      const Size(1280, 720),
      const Size(1920, 1080)
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final bounds = tester.getRect(key('well-H12'));
      expect(bounds.height, closeTo(bounds.width, .001));
      expect(find.text('조건 범례').hitTestable(), findsOneWidget);
      expect(bounds.bottom, lessThan(size.height));
      expect(bounds.right, lessThan(size.width));
      expect(key('well-H12').hitTestable(), findsOneWidget);
    }
    await tapTarget(tester, key('well-A1'));
    await tester.enterText(key('cell-name-input'), 'C');
    await tester.pumpAndSettle();
    await tapTarget(tester, find.byTooltip('well 상세 정보'));
    final edit = find.widgetWithText(TextButton, '농도 · 결과 편집');
    expect(tester.widget<TextButton>(edit).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(key('cell-name-input')).controller!.text, 'C');
    await tapTarget(tester, key('workspace-open-b'));
    await tap(tester, '계속 편집');
    await tapTarget(tester, key('apply-cell-condition'));
    expect(notebook.revision, 1);
    await tapTarget(tester, key('plate-medium-view'));
    await tester.enterText(key('assay-medium-input'), 'M');
    await tester.enterText(key('assay-percent-input'), '0');
    await tapTarget(tester, key('apply-assay-condition'));
    expect(notebook.revision, 2);
    await tapTarget(tester, key('plate-results-view'));
    await tester.enterText(key('desktop-result-value'), '0');
    await tapTarget(tester, key('experiment-section-execution'));
    await tap(tester, '계속 편집');
    expect(notebook.revision, 2);
    await tapTarget(tester, key('desktop-result-save'));
    expect(notebook.revision, 3);
    final stored = Plate.fromJson(notebook.plate!);
    final a1 = stored.wellAt(WellPosition.fromLabel('A1'));
    expect((a1.cellCondition?.name, a1.assayCondition?.medium, a1.resultValue),
        ('C', 'M', 0));
    expect(a1.resultUnit, isNull);
    expect(stored.revisions, hasLength(3));
    expect(find.text('A2'), findsOneWidget);
    expect(find.text('미사용'), findsNWidgets(2)); // legend and selection
    await tester.enterText(key('desktop-result-value'), '2');
    await tapTarget(tester, key('workspace-open-b'));
    await tap(tester, '입력 버리고 이동');
    expect(notebook.revision, 3);
    expect(tester.widget<TextField>(key('desktop-note-title')).controller!.text,
        'Beta');
  }, variant: desktop);

  testWidgets('desktop carries a unit only to the next result in sequence',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tapTarget(tester, key('experiment-section-plate'));
    await tapTarget(tester, key('plate-results-view'));
    await tapTarget(tester, key('well-A1'));
    final unit = key('desktop-result-unit');
    String unitText() => tester.widget<TextField>(unit).controller!.text;
    expect(unitText(), isEmpty);
    await tester.enterText(key('desktop-result-value'), '1');
    await tester.enterText(unit, 'RFU');
    await tapTarget(tester, key('desktop-result-save'));
    expect(unitText(), 'RFU');
    await tapTarget(tester, key('well-B1'));
    expect(unitText(), isEmpty);
    expect(notebook.revision, 1);
  }, variant: desktop);

  testWidgets(
      'desktop compares one conflicting result before saving onto the latest Plate',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tapTarget(tester, key('experiment-section-plate'));
    await tapTarget(tester, key('plate-results-view'));
    await tapTarget(tester, key('well-H12'));
    await tester.enterText(key('desktop-result-value'), '0');
    notebook.revision++;
    notebook.results['A1'] = (value: 3, unit: 'RFU', revision: 1);
    notebook.results['H12'] = (value: 4, unit: '', revision: 1);
    await tapTarget(tester, key('desktop-result-save'));
    // Dart web renders whole doubles without a trailing decimal.
    final compare = key('compare-plate-result');
    await tapTarget(tester, compare);
    expect(
        find.textContaining(RegExp(r'^최신 서버 값  ·  4(?:\.0)? \(단위 없음\)$'),
            findRichText: true),
        findsOneWidget);
    expect(
        find.textContaining(RegExp(r'^내 입력  ·  0(?:\.0)? \(단위 없음\)$'),
            findRichText: true),
        findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(compare, findsOneWidget);
    expect(notebook.revision, 1);
    await tapTarget(tester, compare);
    // Another device saved while the comparison was open.
    notebook.results['H12'] = (value: 5, unit: '', revision: 2);
    notebook.revision++;
    await tapTarget(tester, key('apply-draft-result'));
    expect(notebook.revision, 2);
    expect(notebook.results['H12']!.value, 5);
    await tapTarget(tester, compare);
    expect(
        find.textContaining(RegExp(r'^최신 서버 값  ·  5(?:\.0)? \(단위 없음\)$'),
            findRichText: true),
        findsOneWidget);
    await tapTarget(tester, key('apply-draft-result'));
    expect(compare, findsNothing);
    expect(notebook.revision, 3);
    expect(notebook.results['H12']!.value, 0);
    expect(notebook.results['A1']!.value, 3);
    final plate = Plate.fromJson(notebook.plate!);
    expect(plate.revisions.single.snapshot!.wells.last.resultValue, 5);
  }, variant: desktop);

  testWidgets(
      'public device access is limited to built-in templates in the notebook',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final notebook = _NotebookStore()..experiments['a'] = 'Alpha';
    await tester.pumpWidget(MaterialApp(
        home: PlateCloudScreen(
            createClient: () => _SharedNotebookClient(notebook))));
    await tapTarget(tester, key('public-device'));
    await tester.enterText(field('이메일'), 'member@example.org');
    await tester.enterText(field('비밀번호'), 'password');
    await tap(tester, '로그인');
    await tapTarget(tester, key('workspace-open-a'));
    await tapTarget(tester, key('experiment-section-plate'));
    await tapTarget(tester, key('plate-more-menu'));
    expect(find.text('기본 템플릿 적용'), findsOneWidget);
    expect(find.text('템플릿 관리'), findsNothing);
    expect(find.text('현재 Plate를 템플릿으로 저장'), findsNothing);
  }, variant: desktop);

  testWidgets(
      'desktop discards a failed edit only after confirmation, never saves over a conflict',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    await tapTarget(tester, key('experiment-section-plate'));
    await tapTarget(tester, key('plate-results-view'));
    await tapTarget(tester, key('well-H12'));
    await tester.enterText(key('desktop-result-value'), '2');
    notebook.revision++;
    await tapTarget(tester, key('desktop-result-save'));
    expect(key('resolve-plate-conflict'), findsOneWidget);
    await tapTarget(tester, key('workspace-open-b'));
    await tap(tester, '계속 확인');
    expect(
        tester.widget<TextField>(key('desktop-result-value')).controller!.text,
        '2');
    await tapTarget(tester, key('resolve-plate-conflict'));
    await tapTarget(tester, key('confirm-reload-cloud-plate'));
    expect(notebook.revision, 1);
    expect(
        tester.widget<TextField>(key('desktop-result-value')).controller!.text,
        isEmpty);
    await tapTarget(tester, key('workspace-open-b'));
    expect(find.byType(PlateEditorScreen), findsNothing);
  }, variant: desktop);

  testWidgets('opens the shared Plate editor in two independent sessions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _PlateStore();
    await signIn(tester, _SharedPlateClient(store));
    await createExperiment(tester);
    final editor = find.byType(PlateEditorScreen);
    expect(editor, findsOneWidget);
    expect(tester.widget<PlateEditorScreen>(editor).cloudSync, isTrue);

    await tapTarget(tester, key('well-A1'));
    await tapTarget(tester, key('assign-cell-condition-action'));
    await tester.enterText(key('cell-name-input'), 'HeLa');
    await tester.enterText(key('cell-density-input'), '1000');
    await tapTarget(tester, key('apply-cell-condition'));

    await tapTarget(tester, key('assign-assay-condition-action'));
    await tester.enterText(key('assay-medium-input'), 'DMEM');
    await tester.enterText(key('assay-vehicle-input'), 'DMSO');
    await tester.enterText(key('assay-percent-input'), '0.1');
    await tapTarget(tester, key('apply-assay-condition'));

    await tapTarget(tester, key('plate-results-view'));
    await tapTarget(tester, key('sequential-results-action'));
    await tester.enterText(key('sequential-value'), '0');
    await tester.enterText(key('sequential-unit'), 'OD');
    await tapTarget(tester, key('sequential-save-close'));
    final a1 = WellPosition.fromLabel('A1');
    final a2 = WellPosition.fromLabel('A2');
    final originalWell = Plate.fromJson(store.plate!).wellAt(a1);
    expect(originalWell.cellCondition?.name, 'HeLa');
    expect(originalWell.assayCondition?.medium, 'DMEM');
    expect(originalWell.resultValue, 0);
    expect(originalWell.resultUnit, 'OD');

    await tester.pumpWidget(const SizedBox.shrink());
    await signIn(tester, _SharedPlateClient(store));
    await tap(tester, '실험 A');
    expect(editor, findsOneWidget);
    expect(
        find.descendant(
            of: key('well-A1'), matching: find.textContaining('C1')),
        findsOneWidget);
    await tapTarget(tester, key('plate-medium-view'));
    expect(
        find.descendant(
            of: key('well-A1'), matching: find.textContaining('M1')),
        findsOneWidget);
    await tapTarget(tester, key('plate-results-view'));
    expect(find.descendant(of: key('well-A1'), matching: find.text('0')),
        findsOneWidget);
    await tapTarget(tester, key('well-A2'));
    await tapTarget(tester, key('sequential-results-action'));
    await tester.enterText(key('sequential-value'), '2');
    await tester.enterText(key('sequential-unit'), 'OD');
    await tapTarget(tester, key('sequential-save-close'));
    final updated = Plate.fromJson(store.plate!);
    expect(updated.wellAt(a1).toJson(), originalWell.toJson());
    expect(updated.wellAt(a2).resultValue, 2);
  });

  testWidgets('failed loading does not silently use the legacy Plate',
      (tester) async {
    final client = _AccountClient()
      ..loadPlateError = const CloudFailure('서버 요청을 완료하지 못했습니다.');
    await signIn(tester, client);
    await createExperiment(tester);
    expect(find.text('실험 A'), findsOneWidget);
    expect(find.text('서버 요청을 완료하지 못했습니다.'), findsOneWidget);
    expect(find.text('A1'), findsNothing);
    expect(find.byType(PlateEditorScreen), findsNothing);
  });

  testWidgets(
      'a cloud note keeps execution times, history and notes across phone and desktop sessions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(395, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notebook = _NotebookStore();
    final phone = _SharedNotebookClient(notebook);
    final desktop = _SharedNotebookClient(notebook);

    Future<void> reveal(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 240,
            scrollable: find.byType(Scrollable).first);
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
    }

    Future<void> writeNotes(String text) async {
      final input = field('실행·관찰 메모');
      await reveal(input);
      await tester.enterText(input, text);
      await tapTarget(tester, find.widgetWithText(TextButton, '저장'));
    }

    await signIn(tester, phone);
    await createExperiment(tester);
    expect(find.byType(ExperimentDetailScreen), findsOneWidget);
    expect(notebook.noteRevision, 0);
    await tapTarget(tester, key('experiment-section-execution'));
    expect(find.textContaining('종료 알림은 아직 지원하지 않습니다.'), findsOneWidget);
    await tapTarget(tester, key('focused-task-time-default-0'));
    expect(key('task-reminder-enabled'), findsNothing);
    await tap(tester, '취소');
    await tapTarget(tester, key('focused-skip-default-0'));
    expect(find.textContaining('알림 예약'), findsNothing);
    await tap(tester, '취소');
    await tapTarget(tester, key('focused-actual-times-default-0'));
    expect(find.textContaining('저장 후 알림'), findsNothing);
    await tester.enterText(key('task-actual-start'), '2025-01-02 10:01');
    await tester.enterText(key('task-actual-completion'), '2025-01-02 10:05');
    await tester.enterText(key('task-actual-reason'), '실험 기록에서 시간 확인');
    await tapTarget(tester, key('save-task-actual-times'));
    await writeNotes('휴대폰에서 기록한 관찰');
    final firstTask = notebook.note!.tasks.first;
    expect(firstTask.isCompleted, isTrue);
    expect(firstTask.startedAt, DateTime(2025, 1, 2, 10, 1).toUtc());
    expect(firstTask.completedAt, DateTime(2025, 1, 2, 10, 5).toUtc());
    expect(firstTask.executionHistory.single.reason, '실험 기록에서 시간 확인');
    expect(notebook.note!.notes, '휴대폰에서 기록한 관찰');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    await signIn(tester, desktop);
    await tap(tester, '실험 A');
    final loaded = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen))
        .experiment;
    expect(loaded.tasks.first.toJson(), firstTask.toJson());
    await tapTarget(tester, key('experiment-section-execution'));
    final input = field('실행·관찰 메모');
    await reveal(input);
    expect(tester.widget<TextField>(input).controller!.text, '휴대폰에서 기록한 관찰');
    await writeNotes('휴대폰에서 기록한 관찰\nPC에서 추가한 기록');
    expect(notebook.note!.tasks.first.toJson(), firstTask.toJson());

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(const Size(395, 850));
    await signIn(tester, _SharedNotebookClient(notebook));
    await tap(tester, '실험 A');
    await tapTarget(tester, key('experiment-section-execution'));
    await reveal(input);
    expect(tester.widget<TextField>(input).controller!.text,
        '휴대폰에서 기록한 관찰\nPC에서 추가한 기록');
  });

  testWidgets('renaming a note keeps its existing Plate and refreshes the list',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notebook = _NotebookStore()
      ..results['A1'] = (value: 0, unit: 'OD', revision: 1);
    await signIn(tester, _SharedNotebookClient(notebook));
    await createExperiment(tester);
    final title = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '실험 제목');
    await tester.enterText(title, '새 제목');
    await tapTarget(tester, key('experiment-section-results'));
    expect(key('complete-experiment'), findsNothing);
    expect(key('open-experiment-attachments'), findsNothing);
    await tapTarget(tester, key('open-result-plate'));
    final editor =
        tester.widget<PlateEditorScreen>(find.byType(PlateEditorScreen));
    expect(editor.cloudSync, isTrue);
    expect(editor.experimentTitle, '새 제목');
    expect(find.descendant(of: key('well-A1'), matching: find.text('0')),
        findsOneWidget);
    expect(notebook.noteRevision, 1);
    expect(notebook.revision, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('새 제목'), findsOneWidget);
    expect(find.text('실험 A'), findsNothing);
  });

  testWidgets('a note load error leaves the experiment on the account list',
      (tester) async {
    final client = _SharedPlateClient(_PlateStore())
      ..loadNoteError = const CloudFailure('실험 노트를 불러오지 못했습니다.');
    await signIn(tester, client);
    await createExperiment(tester);
    expect(find.text('실험 A'), findsOneWidget);
    expect(find.text('실험 노트를 불러오지 못했습니다.'), findsOneWidget);
    expect(find.byType(ExperimentDetailScreen), findsNothing);
    expect(find.byType(PlateEditorScreen), findsNothing);
  });

  testWidgets('a stale editor keeps its input until the user reloads the note',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notebook = _NotebookStore();
    await signIn(tester, _SharedNotebookClient(notebook));
    await createExperiment(tester);
    final displayed = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen))
        .experiment;

    final other = _SharedNotebookClient(notebook);
    await other.signIn('member@example.org', 'password');
    final latest = await other.loadNote(displayed.id);
    await other.saveNote(displayed.id, latest.revision,
        displayed.copyWith(notes: '다른 기기에서 기록').toJson());

    await tapTarget(tester, key('experiment-section-execution'));
    final input = field('실행·관찰 메모');
    await tester.scrollUntilVisible(input, 240,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(input, '이 기기의 미저장 기록');
    final save = find.widgetWithText(TextButton, '저장');
    await tapTarget(tester, save);
    expect(notebook.note!.notes, '다른 기기에서 기록');
    expect(notebook.noteRevision, 1);
    expect(tester.widget<TextField>(input).controller!.text, '이 기기의 미저장 기록');
    expect(tester.widget<TextButton>(save).onPressed, isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('저장하지 않고 나가기'), findsOneWidget);
    expect(find.text('저장 후 나가기'), findsNothing);
    await tap(tester, '계속 편집');
    await tapTarget(tester, key('reload-cloud-note'));
    await tapTarget(tester, key('confirm-reload-cloud-note'));
    if (input.evaluate().isEmpty) {
      await tester.scrollUntilVisible(input, 240,
          scrollable: find.byType(Scrollable).first);
    }
    expect(tester.widget<TextField>(input).controller!.text, '다른 기기에서 기록');
    expect(tester.widget<TextButton>(save).onPressed, isNotNull);
    expect(notebook.noteRevision, 1);
  });

  testWidgets(
      'note comparison keeps only selected text, and checks the new revision on save',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    final displayed = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen))
        .experiment;
    final other = _SharedNotebookClient(notebook);
    final title = key('desktop-note-title');
    final save = find.widgetWithText(TextButton, '저장');
    final project = field('프로젝트');
    await tester.enterText(title, '이 기기의 제목');
    await tester.enterText(project, '이 기기의 프로젝트');
    await other.saveNote(
        displayed.id,
        0,
        displayed
            .copyWith(
              title: '새 서버 제목',
              notes: '서버 메모',
              researcher: '새 담당자',
              status: ExperimentStatus.inProgress,
            )
            .toJson());

    await tapTarget(tester, save);
    await tapTarget(tester, key('resolve-note-conflict'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    expect(find.text('다른 기기에서도 변경됨'), findsOneWidget);
    expect(find.text('최신 서버 값  ·  새 서버 제목'), findsOneWidget);
    expect(find.text('내 입력  ·  이 기기의 제목'), findsOneWidget);
    expect(tester.widget<FilledButton>(key('restore-note-selected')).onPressed,
        isNull);

    await tapTarget(tester, key('restore-note-project'));
    await tapTarget(tester, key('restore-note-selected'));
    expect(tester.widget<TextField>(title).controller!.text, '새 서버 제목');
    expect(tester.widget<TextField>(project).controller!.text, '이 기기의 프로젝트');
    expect(notebook.noteRevision, 1);
    expect(notebook.note!.projectName, isNull);

    // A second external change while the recovered draft is open must win
    // until the user compares again.
    await other.saveNote(
        displayed.id, 1, notebook.note!.copyWith(notes: '최신 서버 메모').toJson());
    await tapTarget(tester, save);
    expect(notebook.noteRevision, 2);
    await tapTarget(tester, key('resolve-note-conflict'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    await tapTarget(tester, key('restore-note-project'));
    await tapTarget(tester, key('restore-note-selected'));
    expect(notebook.noteRevision, 2);
    await tapTarget(tester, save);
    expect(notebook.noteRevision, 3);
    expect(notebook.note!.projectName, '이 기기의 프로젝트');
    expect(notebook.note!.title, '새 서버 제목');
    expect(notebook.note!.researcher, '새 담당자');
    expect(notebook.note!.notes, '최신 서버 메모');
    expect(notebook.note!.status, ExperimentStatus.inProgress);
  }, variant: desktop);

  testWidgets(
      'note comparison Esc keeps a manual refresh draft and blocks stale saves',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    final displayed = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen))
        .experiment;
    final title = key('desktop-note-title');
    final save = find.widgetWithText(TextButton, '저장');
    await tester.enterText(title, '수정 중');
    await _SharedNotebookClient(notebook).saveNote(displayed.id, 0,
        displayed.copyWith(title: '변경된 제목', notes: '서버 메모').toJson());
    await tapTarget(tester, key('reload-cloud-note'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    await tapTarget(tester, key('restore-note-title'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, '수정 중');
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(title, '계속 수정 중');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(notebook.noteRevision, 1);
    expect(notebook.note!.title, '변경된 제목');
    await tapTarget(tester, key('resolve-note-conflict'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    expect(find.text('내 입력  ·  계속 수정 중'), findsOneWidget);
    await tapTarget(tester, key('restore-note-server-only'));
    expect(tester.widget<TextField>(title).controller!.text, '변경된 제목');
    expect(tester.widget<TextButton>(save).onPressed, isNotNull);
    expect(notebook.noteRevision, 1);
  }, variant: desktop);

  testWidgets(
      'mobile note comparison survives a failed refresh and restores a memo',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notebook = _NotebookStore();
    await signIn(tester, _SharedNotebookClient(notebook));
    await createExperiment(tester);
    final displayed = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen))
        .experiment;
    await tapTarget(tester, key('experiment-section-execution'));
    final input = field('실행·관찰 메모');
    Future<void> findInput() async {
      if (input.evaluate().isEmpty) {
        await tester.scrollUntilVisible(input, 240,
            scrollable: find.byType(Scrollable).first);
      }
      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
    }

    await findInput();
    await tester.enterText(input, '복구할 메모');
    final save = find.widgetWithText(TextButton, '저장');
    notebook.note = displayed.copyWith(title: '잘못된 기록');
    notebook.noteRevision++;
    await tapTarget(tester, save);
    await tapTarget(tester, key('reload-cloud-note'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    expect(find.text('서버 실험 노트 기록을 읽을 수 없습니다.'), findsOneWidget);
    await findInput();
    expect(tester.widget<TextField>(input).controller!.text, '복구할 메모');
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    notebook.note = displayed.copyWith(notes: '다른 기기의 메모');
    await tapTarget(tester, key('reload-cloud-note'));
    await tapTarget(tester, key('compare-reload-cloud-note'));
    await tapTarget(tester, key('restore-note-notes'));
    await tapTarget(tester, key('restore-note-selected'));
    expect(notebook.note!.notes, '다른 기기의 메모');
    await findInput();
    expect(tester.widget<TextField>(input).controller!.text, '복구할 메모');
    await tapTarget(tester, save);
    expect(notebook.noteRevision, 2);
    expect(notebook.note!.notes, '복구할 메모');
  });

  testWidgets('note comparison never silently discards a pending status change',
      (tester) async {
    final notebook = _NotebookStore();
    await openWorkspace(tester, notebook);
    final title = key('desktop-note-title');
    await tester.enterText(title, '변경 중인 제목');
    await tapTarget(tester, key('experiment-status-draft'));
    await tester.tap(find.text('계획됨').last);
    await tester.pumpAndSettle();
    await tapTarget(tester, key('reload-cloud-note'));
    expect(key('compare-reload-cloud-note'), findsNothing);
    expect(key('confirm-reload-cloud-note'), findsOneWidget);
    await tap(tester, '계속 편집');
    expect(tester.widget<TextField>(title).controller!.text, '변경 중인 제목');
    expect(key('experiment-status-planned'), findsOneWidget);
    expect(notebook.noteRevision, 0);
  }, variant: desktop);

  testWidgets(
      'conflicting writes preserve the draft and require review before retry',
      (tester) async {
    final client = _AccountClient();
    await open(tester, client);
    await tester.enterText(field('측정값'), '0');
    await tester.enterText(field('단위 (선택)'), 'OD');
    client.wells['A1'] = (value: 2.0, unit: 'RFU', revision: 1);
    await tap(tester, '서버에 저장');
    expect(client.attemptedRevisions, [0]);
    expect(tester.widget<TextField>(field('측정값')).controller!.text, '0');
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '서버에 저장'))
            .onPressed,
        isNull);
    await tap(tester, '서버 값과 비교');
    // Integral doubles can omit the decimal part in the browser.
    expect(find.textContaining(RegExp(r'서버 값  2(?:\.0)? RFU')), findsOneWidget);
    await tap(tester, '내 입력으로 계속');
    expect(client.attemptedRevisions, [0]);
    await tap(tester, '서버에 저장');
    expect(client.attemptedRevisions, [0, 1]);
    expect(client.wells['A1'], (value: 0.0, unit: 'OD', revision: 2));
    expect(find.text('A1 서버 저장 완료'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, '로그아웃');
    expect(find.text('실험 A'), findsNothing);
    expect(tester.widget<TextField>(field('이메일')).controller!.text, isEmpty);
    expect(tester.widget<TextField>(field('비밀번호')).controller!.text, isEmpty);
  });

  testWidgets(
      'a well cannot open with stale data while a plate refresh is pending',
      (tester) async {
    final client = _AccountClient();
    await open(tester, client);
    await tester.pageBack();
    await tester.pumpAndSettle();
    client.pendingRead = Completer<void>();
    await tester.tap(find.byTooltip('서버에서 다시 읽기'));
    await tester.pump();
    expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'A1'))
            .onPressed,
        isNull);
    client.wells['A1'] = (value: 3.0, unit: 'OD', revision: 1);
    client.pendingRead!.complete();
    await tester.pumpAndSettle();
    await tap(tester, '✓ A1');
    expect(
        double.parse(tester.widget<TextField>(field('측정값')).controller!.text),
        3);
  });

  testWidgets('accepting the server result refreshes the grid without writing',
      (tester) async {
    final client = _AccountClient();
    await open(tester, client);
    await tester.enterText(field('측정값'), '10');
    client.wells['A1'] = (value: 1.5, unit: 'OD', revision: 1);
    await tap(tester, '서버에 저장');
    await tap(tester, '서버 값과 비교');
    await tap(tester, '서버 값 사용');
    expect(client.attemptedRevisions, [0]);
    expect(find.text('A1 서버 저장 완료'), findsNothing);
    await tap(tester, '✓ A1');
    expect(tester.widget<TextField>(field('측정값')).controller!.text, '1.5');
  });

  testWidgets(
      'expired session protects the draft until the user returns to sign-in',
      (tester) async {
    final client = _AccountClient();
    await open(tester, client);
    await tester.enterText(field('측정값'), '4.5');
    client.expireOnSave = true;
    await tap(tester, '서버에 저장');
    expect(client.wells, isEmpty);
    await tap(tester, '로그인 화면으로');
    await tap(tester, '계속 입력');
    expect(tester.widget<TextField>(field('측정값')).controller!.text, '4.5');
    await tap(tester, '로그인 화면으로');
    await tap(tester, '버리고 닫기');
    expect(find.text('이메일로 로그인'), findsOneWidget);
    expect(find.text('실험 A'), findsNothing);
  });
}
