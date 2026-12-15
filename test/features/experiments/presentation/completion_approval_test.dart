import 'dart:async';

import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_completion_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/shared/presentation/workspace_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ReviewRepository implements PlateRepository, PlateAccess {
  @override
  bool readOnly = false;
  _ReviewRepository(this.current);
  Future<Plate?> current;
  @override
  Future<Plate?> loadPlate(String experimentId) => current;
  @override
  Future<void> savePlate(Plate plate) => throw UnimplementedError();
  @override
  Future<void> deletePlate(String experimentId) => throw UnimplementedError();
}

void main() {
  final now = DateTime.utc(2026, 12, 14);
  final experiment =
      Experiment(id: 'e', title: 'Review', createdAt: now, updatedAt: now);
  final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  final second = base.copyWith(wells: [
    for (final well in base.wells)
      well.copyWith(resultValue: 0, resultUnit: 'U'),
  ]).startNextRound(label: '오후 측정', startedAt: now);
  final field = find.byKey(const ValueKey('completion-review-note'));
  final confirm = find.byKey(const ValueKey('confirm-completion-review'));
  late _ReviewRepository repository;
  late List<Plate?> approved;
  String? record;
  Future<void> mount(WidgetTester tester,
      {bool desktop = true, Future<void> Function(String label)? open}) async {
    approved = [];
    record = null;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1180, 730) : const Size(340, 740);
    addTearDown(tester.view.reset);
    Widget builder(BuildContext context) => ExperimentCompletionScreen(
        experiment: experiment,
        desktop: desktop,
        repository: repository,
        onReviewedPlate: approved.add,
        onNoteChanged: (_) {},
        onOpenWell: open ?? (_) async {});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      record = desktop
                          ? await showWorkspaceDialog<String>(
                              context: context,
                              title: '완료 전 점검',
                              builder: builder)
                          : await Navigator.push<String>(
                              context, MaterialPageRoute(builder: builder));
                    },
                    child: const Text('검토'))))));
    await tester.tap(find.text('검토'));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop confirms only the last refreshed snapshot and its round',
      (tester) async {
    repository = _ReviewRepository(Future.value(second));
    final refreshed = second.copyWith(wells: [
      second.wells.first.copyWith(resultValue: 0),
      ...second.wells.skip(1),
    ]);
    final reload = Completer<Plate?>();
    await mount(tester, open: (label) async {
      expect(label, 'A1');
      repository.current = reload.future;
    });
    expect(find.text('완료 전 점검'), findsOneWidget);
    expect(find.byTooltip('닫기'), findsOneWidget);
    expect(find.text('결과 입력 0/96칸'), findsOneWidget);
    expect(find.textContaining('현재 회차만 (2회차 · 오후 측정)'), findsOneWidget);
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.enterText(field, '기록 보류 사유');
    await tester.tap(find.widgetWithText(ActionChip, 'A1').first);
    await tester.pump();
    expect(confirm, findsNothing);
    expect(approved, isEmpty);
    reload.complete(refreshed);
    await tester.pumpAndSettle();
    expect(find.text('결과 입력 1/96칸'), findsOneWidget);
    expect(find.text('기록 보류 사유'), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(approved.single, same(refreshed));
    expect(record, contains('점검 범위 · 현재 회차만 (2회차 · 오후 측정)'));
    expect(record, contains('결과 미입력 95개'));
  });

  testWidgets('a lock detected during review blocks another approval',
      (tester) async {
    repository = _ReviewRepository(Future.value(second));
    await mount(tester, open: (label) async {
      repository.readOnly = true;
    });
    await tester.tap(find.widgetWithText(ActionChip, 'A1').first);
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(find.textContaining('다른 기기에서 실험을 완료'), findsOneWidget);
    expect(approved, isEmpty);
  });

  testWidgets('a failed refresh blocks approval of the previous review',
      (tester) async {
    repository = _ReviewRepository(Future.value(second));
    final reload = Completer<Plate?>();
    await mount(tester, open: (_) async {
      repository.current = reload.future;
    });
    await tester.enterText(field, '검토 중');
    await tester.tap(find.widgetWithText(ActionChip, 'A1').first);
    await tester.pump();
    reload.completeError(const PlateRepositoryFailure('연결 오류'));
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(find.text('연결 오류'), findsOneWidget);
    expect(approved, isEmpty);
    repository.current = Future.value(base);
    await tester.tap(find.text('다시 점검'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(approved.single, same(base));
    expect(record, contains('검토 중'));
    expect(record, isNot(contains('2회차')));
  });

  testWidgets('workspace Escape closes review without approving',
      (tester) async {
    repository = _ReviewRepository(Future.value(base));
    await mount(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(approved, isEmpty);
    expect(record, isNull);
  });

  testWidgets('mobile reveals required reason above the keyboard',
      (tester) async {
    repository = _ReviewRepository(Future.value(null));
    await mount(tester, desktop: false);
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pumpAndSettle();
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    final error = find.text('미측정·제외 등 확인 항목의 사유를 적어 주세요.');
    expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(430));
    expect(tester.getTopLeft(error).dy, greaterThan(0));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(approved, isEmpty);
  });
}
