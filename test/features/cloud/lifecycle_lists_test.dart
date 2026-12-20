import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/cloud/plate_cloud_screen.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ListClient extends Fake implements PlateCloudClient {
  final listTitles = <String, String>{};
  final opened = <String>[];
  int saves = 0;
  final date = DateTime.utc(2026, 10, 12);
  final notes = <String, ExperimentStatus>{
    'Alpha': ExperimentStatus.draft,
    'Beta': ExperimentStatus.completed,
    'Gamma': ExperimentStatus.correcting,
    'Old': ExperimentStatus.archived,
  };

  @override
  bool signedIn = false;
  @override
  int get sessionGeneration => 0;
  @override
  String? get templateScope => null;
  @override
  Future<void> signIn(String email, String password) async => signedIn = true;
  @override
  Future<void> signOut() async => signedIn = false;
  @override
  void dispose() {}

  @override
  Future<List<CloudExperiment>> experiments() async => [
        for (final entry in notes.entries)
          (
            id: entry.key,
            title: listTitles[entry.key] ?? entry.key,
            createdAt: date,
            updatedAt: null,
            status: entry.value
          ),
      ];

  @override
  Future<CloudNoteSnapshot> loadNote(String experimentId) async {
    opened.add(experimentId);
    final status = notes[experimentId]!;
    final note = Experiment(
      id: experimentId,
      title: experimentId,
      status: status,
      createdAt: date,
      updatedAt: date,
      completedAt: status == ExperimentStatus.draft ? null : date,
    );
    return (
      revision: 1,
      title: experimentId,
      createdAt: date,
      createdAtUtc: null,
      status: status,
      note: note.toJson()
    );
  }

  @override
  Future<CloudPlateSnapshot> loadPlate(String experimentId) async => (
        revision: 0,
        plate: null,
        status: null,
        results: <String, CloudResult>{}
      );

  @override
  Future<int> saveNote(String experimentId, int expectedRevision,
      Map<String, Object?> note) async {
    saves++;
    notes[experimentId] = Experiment.fromJson(note).status;
    return expectedRevision + 1;
  }
}

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> login(WidgetTester tester) async {
    await tester.enterText(
        find.widgetWithText(TextField, '이메일'), 'tester@example.org');
    await tester.enterText(find.widgetWithText(TextField, '비밀번호'), 'example');
    await tap(tester, find.text('로그인'));
  }

  Future<_ListClient> mount(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final client = _ListClient();
    await tester.pumpWidget(
        MaterialApp(home: PlateCloudScreen(createClient: () => client)));
    await login(tester);
    return client;
  }

  testWidgets(
      'missing list titles keep codes, original destinations and search data',
      (tester) async {
    final client = await mount(tester, const Size(390, 844));
    client.listTitles.addAll({'Alpha': ' ', 'Beta': '', 'Gamma': 'null'});
    await tap(tester, find.byTooltip('실험 목록 새로고침'));
    expect(find.text('제목 미입력'), findsNWidgets(2));
    expect(find.text('null'), findsOneWidget);
    for (final id in ['Alpha', 'Beta']) {
      final card = key('mobile-open-$id');
      expect(find.descendant(of: card, matching: find.textContaining('#$id')),
          findsOneWidget);
      await tap(tester, card);
      expect(client.opened.last, id);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(client.saves, 0);
    await tester.enterText(key('mobile-experiment-search'), '제목 미입력');
    await tester.pumpAndSettle();
    expect(key('mobile-open-Alpha'), findsNothing);
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));

  testWidgets('cancelling a phone filter does not reopen the search keyboard',
      (tester) async {
    await mount(tester, const Size(390, 844));
    final search = key('mobile-experiment-search');
    await tester.enterText(search, 'Alpha');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tap(tester, key('experiment-status-filter'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.widget<TextField>(search).controller!.text, 'Alpha');
    expect(key('mobile-open-Alpha'), findsOneWidget);
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));

  Future<void> filter(WidgetTester tester, String choice) async {
    await tap(tester, key('experiment-status-filter'));
    await tap(tester, key('filter-$choice'));
  }

  testWidgets(
      'phone combines status and search, finds archived matches and clears filters at logout',
      (tester) async {
    await mount(tester, const Size(390, 844));
    expect(find.text('보관 제외 3건 / 전체 4건'), findsOneWidget);
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('정정 중'), findsOneWidget);
    expect(key('mobile-open-Old'), findsNothing);
    await filter(tester, 'correcting');
    expect(key('mobile-open-Gamma'), findsOneWidget);
    expect(key('mobile-open-Beta'), findsNothing);
    final search = key('mobile-experiment-search');
    await tester.enterText(search, 'OLD');
    await tester.pumpAndSettle();
    await tap(tester, find.text('보관함에서 보기 (1)'));
    expect(key('mobile-open-Old'), findsOneWidget);
    expect(find.text('보관됨'), findsOneWidget);
    expect(tester.widget<TextField>(search).controller!.text, 'OLD');
    await tap(tester, find.text('로그아웃'));
    await login(tester);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(key('mobile-open-Old'), findsNothing);
    expect(key('mobile-open-Alpha'), findsOneWidget);
  });

  const desktop = TargetPlatformVariant(<TargetPlatform>{TargetPlatform.linux});
  testWidgets(
      'home navigation guards a draft and keeps the search in the workspace',
      (tester) async {
    await mount(tester, const Size(1280, 800));
    await tester.enterText(key('workspace-search'), 'Alpha');
    await tester.pumpAndSettle();
    await tap(tester, key('experiment-status-filter'));
    expect(
        find.descendant(
            of: key('filter-completed'), matching: find.text('완료  0')),
        findsOneWidget);
    await tap(tester, key('filter-current'));
    await tap(tester, key('workspace-open-Alpha'));
    final title = key('desktop-note-title');
    await tester.enterText(title, '작성 중');
    await tap(tester, key('workspace-home'));
    await tap(tester, find.text('계속 편집'));
    expect(tester.widget<TextField>(title).controller!.text, '작성 중');
    await tap(tester, key('workspace-home'));
    await tap(tester, find.text('저장하지 않고 나가기'));
    expect(title, findsNothing);
    expect(find.text('실험 노트 이어쓰기'), findsOneWidget);
    expect(tester.widget<TextField>(key('workspace-search')).controller!.text,
        'Alpha');
    expect(key('recent-open-Alpha'), findsOneWidget);
    expect(key('recent-open-Beta'), findsNothing);
  }, variant: desktop);

  testWidgets('desktop shows matching recent notes and keeps the title suffix',
      (tester) async {
    final client = await mount(tester, const Size(1080, 760));
    expect(find.text('보관 제외 3건 / 전체 4건'), findsOneWidget);
    expect(key('recent-open-Alpha'), findsOneWidget);
    expect(key('recent-open-Old'), findsNothing);
    expect(find.textContaining('#Alpha'), findsNWidgets(2));
    const title = '공동 프로젝트 주간 측정 데이터 확인 및 장비 비교 기록 · 2차';
    client.notes[title] = ExperimentStatus.draft;
    await tap(tester, find.byTooltip('실험 목록 새로고침'));
    expect(key('recent-open-$title'), findsNothing);
    await tester.enterText(key('workspace-search'), '프로젝트');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과 1건 / 전체 5건'), findsOneWidget);
    expect(key('recent-open-Alpha'), findsNothing);
    expect(
        find.descendant(
            of: key('recent-open-$title'), matching: find.text(title)),
        findsOneWidget);
    expect(
        find.descendant(
            of: key('workspace-open-$title'),
            matching: find.textContaining(RegExp('^공동.*….*2차\$'))),
        findsOneWidget);
    await tap(tester, key('recent-open-$title'));
    expect(tester.widget<TextField>(key('desktop-note-title')).controller!.text,
        title);
    expect(tester.takeException(), isNull);
  }, variant: desktop);

  testWidgets(
      'desktop archive filter leaves a dirty note mounted even when that row is hidden',
      (tester) async {
    await mount(tester, const Size(1080, 760));
    await tap(tester, key('workspace-open-Alpha'));
    final title = key('desktop-note-title');
    await tester.enterText(title, '작성 중');
    await filter(tester, 'archived');
    expect(key('workspace-open-Alpha'), findsNothing);
    expect(key('workspace-open-Old'), findsOneWidget);
    await tap(tester, key('workspace-open-Old'));
    await tap(tester, find.text('계속 편집'));
    expect(tester.widget<TextField>(title).controller!.text, '작성 중');
    await filter(tester, 'all');
    expect(key('workspace-open-Alpha'), findsOneWidget);
    expect(tester.widget<TextField>(title).controller!.text, '작성 중');
  }, variant: desktop);

  testWidgets(
      'desktop follows a saved archive transition and refreshes an externally restored note',
      (tester) async {
    final client = await mount(tester, const Size(1366, 900));
    await filter(tester, 'completed');
    final beta = key('workspace-open-Beta');
    await tap(tester, beta);
    await tap(tester, find.text('노트 보관'));
    await tap(tester, find.text('보관'));
    expect(client.notes['Beta'], ExperimentStatus.archived);
    expect(
        find.descendant(of: beta, matching: find.text('보관됨')), findsOneWidget);
    expect(find.text('보관함'), findsOneWidget);
    client.notes['Beta'] = ExperimentStatus.completed;
    await tap(tester, key('reload-cloud-note'));
    expect(
        find.descendant(of: beta, matching: find.text('완료')), findsOneWidget);
    expect(find.text('보관 제외'), findsOneWidget);
  }, variant: desktop);
}
