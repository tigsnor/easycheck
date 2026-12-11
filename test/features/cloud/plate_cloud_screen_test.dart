import 'dart:async';

import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/cloud/plate_cloud_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _AccountClient extends Fake implements PlateCloudClient {
  _AccountClient({Map<String, String>? experiments})
      : experimentsById = experiments ?? {};

  @override
  bool signedIn = false;
  @override
  int get sessionGeneration => 0;
  bool expireOnSave = false;
  CloudFailure loadPlateError = const CloudPlateUnavailable();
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
          (id: item.key, title: item.value),
      ];

  @override
  Future<void> create(String id, String title) async {
    experimentsById.putIfAbsent(id, () => title);
  }

  @override
  Future<CloudPlateSnapshot> loadPlate(String experimentId) async =>
      throw loadPlateError;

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
    await tester.enterText(field('새 실험 제목'), '실험 A');
    await tap(tester, '클라우드 실험 만들기');
  }

  Future<void> open(WidgetTester tester, _AccountClient client) async {
    await signIn(tester, client);
    await createExperiment(tester);
    await tap(tester, '실험 A');
    await tap(tester, 'A1');
  }

  testWidgets('opens the shared Plate editor in two independent sessions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _PlateStore();
    await signIn(tester, _SharedPlateClient(store));
    await createExperiment(tester);
    await tap(tester, '실험 A');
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
    await tap(tester, '실험 A');
    expect(find.text('서버 요청을 완료하지 못했습니다.'), findsOneWidget);
    expect(find.text('A1'), findsNothing);
    expect(find.byType(PlateEditorScreen), findsNothing);
  });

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
