import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/cloud/plate_cloud_screen.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Client extends Fake implements PlateCloudClient {
  bool failList = false;
  @override
  bool signedIn = false;
  @override
  Future<void> signIn(String email, String password) async => signedIn = true;
  @override
  Future<void> signOut() async => signedIn = false;
  @override
  void dispose() {}

  @override
  Future<List<CloudExperiment>> experiments() async {
    if (failList) throw const CloudFailure('연결할 수 없습니다.');
    return [
      for (var i = 1; i <= 6; i++)
        (
          id: 'ab0$i-sample',
          title: '일지',
          createdAt: DateTime.utc(2026, 1, i),
          updatedAt: null,
          status: i == 1 ? ExperimentStatus.inProgress : ExperimentStatus.draft
        ),
    ];
  }
}

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  const desktop = TargetPlatformVariant({TargetPlatform.linux});
  Finder field(String name) => find.widgetWithText(TextField, name);
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.pumpAndSettle();
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<_Client> mount(WidgetTester t, Size size, {double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    final client = _Client();
    await t.pumpWidget(MaterialApp(
        theme: buildEasyCheckTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: PlateCloudScreen(createClient: () => client)));
    return client;
  }

  Future<void> login(WidgetTester t) async {
    await t.enterText(field('이메일'), 'user@example.org');
    await t.enterText(field('비밀번호'), 'pass');
    await tap(t, find.text('로그인'));
  }

  testWidgets(
      'empty login focuses the missing field and visible passwords reset',
      (t) async {
    await mount(t, const Size(320, 640), scale: 1.3);
    await tap(t, find.text('로그인'));
    expect(find.text('이메일을 입력해 주세요.'), findsOneWidget);
    expect(t.widget<TextField>(field('이메일')).focusNode!.hasFocus, isTrue);
    await t.enterText(field('이메일'), 'user@example.org');
    t.view.viewInsets = const FakeViewPadding(bottom: 265);
    await tap(t, find.text('로그인'));
    expect(find.text('비밀번호를 입력해 주세요.').hitTestable(), findsOneWidget);
    expect(t.widget<TextField>(field('비밀번호')).focusNode!.hasFocus, isTrue);
    await t.enterText(field('비밀번호'), 'pass');
    await tap(t, find.byTooltip('비밀번호 보기'));
    expect(t.widget<TextField>(field('비밀번호')).obscureText, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field('비밀번호')).obscureText, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.resetViewInsets();
    await tap(t, find.byTooltip('비밀번호 보기'));
    await tap(t, find.text('로그인'));
    await tap(t, find.text('로그아웃'));
    expect(t.widget<TextField>(field('비밀번호')).obscureText, isTrue);
  }, variant: phones);

  testWidgets(
      'same-name experiments are searchable by displayed code on phones',
      (t) async {
    await mount(t, const Size(390, 844));
    await login(t);
    final search = key('mobile-experiment-search');
    expect(t.getCenter(search).dy,
        closeTo(t.getCenter(key('experiment-status-filter')).dy, 1));
    await t.enterText(search, ' #AB04 ');
    await t.pumpAndSettle();
    expect(key('mobile-open-ab04-sample'), findsOneWidget);
    expect(key('mobile-open-ab01-sample'), findsNothing);
    await t.enterText(search, '미등록');
    await t.pumpAndSettle();
    await tap(t, find.text('검색 조건 초기화'));
    expect(key('mobile-open-ab01-sample'), findsOneWidget);
    expect(t.widget<TextField>(search).controller!.text, isEmpty);
  }, variant: phones);

  testWidgets('desktop shows more than three matches and can jump to a status',
      (t) async {
    await mount(t, const Size(1440, 900));
    await login(t);
    await tap(t, key('quick-inProgress'));
    expect(key('recent-open-ab01-sample'), findsOneWidget);
    expect(key('workspace-open-ab02-sample'), findsNothing);
    await tap(t, key('quick-inProgress'));
    await t.enterText(key('workspace-search'), '일지');
    await t.pumpAndSettle();
    expect(key('recent-open-ab05-sample'), findsOneWidget);
    await t.enterText(key('workspace-search'), 'ab05');
    await t.pumpAndSettle();
    expect(key('recent-open-ab05-sample'), findsOneWidget);
    expect(key('workspace-open-ab01-sample'), findsNothing);
  }, variant: desktop);

  for (final pc in [false, true]) {
    testWidgets('large system text keeps home actions usable pc=$pc',
        (t) async {
      await mount(t, pc ? const Size(1024, 600) : const Size(320, 720),
          scale: 2);
      await login(t);
      expect(t.takeException(), isNull);
      final search = key(pc ? 'workspace-search' : 'mobile-experiment-search');
      await t.enterText(search, '일지');
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await tap(t, key('experiment-status-filter'));
      await tap(t, key('filter-inProgress'));
      expect(t.takeException(), isNull);
      expect(key(pc ? 'recent-open-ab01-sample' : 'mobile-open-ab01-sample'),
          findsOneWidget);
    }, variant: pc ? desktop : phones);

    testWidgets(
        'list failure does not claim an empty notebook and retry works pc=$pc',
        (t) async {
      final client =
          await mount(t, pc ? const Size(1024, 620) : const Size(320, 640));
      client.failList = true;
      await login(t);
      expect(find.textContaining('전체 0건'), findsNothing);
      expect(find.text('첫 실험을 시작하세요'), findsNothing);
      expect(find.text('등록한 실험이 없습니다.'), findsNothing);
      expect(find.text('연결할 수 없습니다.'), findsOneWidget);
      client.failList = false;
      await tap(t, find.text('목록 다시 불러오기'));
      expect(find.text('연결할 수 없습니다.'), findsNothing);
      expect(key(pc ? 'workspace-open-ab01-sample' : 'mobile-open-ab01-sample'),
          findsOneWidget);
      client.failList = true;
      await tap(t, find.byTooltip('실험 목록 새로고침'));
      expect(find.textContaining('마지막 목록'), findsOneWidget);
      expect(key(pc ? 'workspace-open-ab01-sample' : 'mobile-open-ab01-sample'),
          findsOneWidget);
    }, variant: pc ? desktop : phones);
  }
}
