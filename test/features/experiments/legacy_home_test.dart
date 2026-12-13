import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/experiments/presentation/experiments_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/reminder_fixture.dart';
import 'presentation/experiments_home_screen_test.dart'
    show
        FakeExperimentRepository,
        FakePlateRepository,
        FakePlateTemplateRepository;

void main() {
  Future<void> openLegacy(WidgetTester tester, List<Experiment> notes) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: ExperimentsHomeScreen(
        legacyOnly: true,
        repository: FakeExperimentRepository(notes),
        plateRepository: FakePlateRepository(),
        plateTemplateRepository: FakePlateTemplateRepository(),
        reminderService: FakeReminderService(),
        now: () => reminderNow,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('이전 기기 기록'), findsOneWidget);
    expect(find.textContaining('이 기기에만 저장'), findsOneWidget);
    expect(find.text('계정 실험 열기'), findsNothing);
    expect(find.byTooltip('새 실험'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('오늘 할 일'), findsNothing);
    expect(find.text('첫 실험 만들기'), findsNothing);
  }

  testWidgets('empty legacy home keeps backup and recovery without creation',
      (tester) async {
    await openLegacy(tester, []);
    expect(find.text('이 기기에 저장된 이전 기록이 없습니다.'), findsOneWidget);
    expect(find.byTooltip('최근 삭제한 작업'), findsOneWidget);
    await tester.tap(find.byTooltip('전체 데이터 백업 및 복원'));
    await tester.pumpAndSettle();
    expect(find.text('전체 데이터 백업 · 복원'), findsOneWidget);
  });

  testWidgets(
      'local notes remain searchable and open without design duplication',
      (tester) async {
    final note = timedExperiment();
    final records = [note];
    await openLegacy(tester, records);
    await tester.enterText(find.byType(SearchBar), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('검색·필터에 맞는 실험이 없습니다.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reset-home-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Plate 열기'), findsOneWidget);
    await tester.ensureVisible(find.byIcon(Icons.more_vert));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('설계 복제'), findsNothing);
    expect(find.text('삭제'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-deadline-e-t')));
    await tester.pumpAndSettle();
    final editor = tester
        .widget<ExperimentDetailScreen>(find.byType(ExperimentDetailScreen));
    expect(editor.experiment.id, note.id);
    expect(editor.initialTaskId, 't');
    expect(records, [note]);
    await tester.pumpWidget(const SizedBox());
  });
}
