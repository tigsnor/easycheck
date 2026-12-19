import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/features/plates/presentation/widgets/plate_grid.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';

class _Store extends Fake implements PlateRepository {
  _Store(this.plate);
  final Plate plate;

  @override
  Future<Plate> loadPlate(String experimentId) async => plate;
}

Plate _fixture() {
  final plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  return plate.copyWith(
    groups: const [
      WellGroup(id: 'g', name: 'Group', shortLabel: 'G', color: Colors.teal),
    ],
    wells: [
      for (final well in plate.wells)
        if (well.position.rowIndex == 0)
          well.copyWith(
            groupId: 'g',
            role: WellRole.treatment,
            concentrationValue: 1,
            concentrationUnit: 'µM',
            resultValue: switch (well.label) {
              'A1' => 1,
              'A2' => 3,
              _ => null,
            },
            resultUnit: 'OD',
          )
        else
          well,
    ],
  );
}

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder within(String name, String text) =>
      find.descendant(of: key(name), matching: find.text(text));
  Future<FakeDocumentExchangeService> open(WidgetTester tester,
      {bool readOnly = false, Plate? plate}) async {
    await tester.binding.setSurfaceSize(const Size(1100, 670));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final exchange = FakeDocumentExchangeService();
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: PlateEditorScreen(
        experimentId: 'e',
        repository: _Store(plate ?? _fixture()),
        initialResultsView: true,
        readOnly: readOnly,
        exitGuard: WorkspaceExitGuard(),
        documentExchangeService: exchange,
      ),
    ));
    await tester.pumpAndSettle();
    return exchange;
  }

  testWidgets(
      'overview pairs summary with issues and jumps to wells beyond the first eight',
      (tester) async {
    await open(tester);
    expect(within('desktop-plate-overview', '경고 2'), findsOneWidget);
    expect(within('show-analysis-action', '경고 2'), findsOneWidget);
    await tester.tap(key('desktop-plate-overview'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    final summary = tester.getCenter(find.text('실험군 · 농도 요약'));
    final validation = tester.getCenter(find.text('실험 준비 점검'));
    expect(validation.dx, greaterThan(summary.dx));
    expect(validation.dy, closeTo(summary.dy, 10));
    expect(find.text('결과 입력 2 / 12'), findsOneWidget);
    expect(within('plate-validation-card', '경고 2'), findsOneWidget);
    final last = key('inspect-result_incomplete-A12');
    await tester.ensureVisible(last);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.widget<PlateGrid>(find.byType(PlateGrid)).selectedPositions,
        {WellPosition.fromLabel('A12')});
  });

  testWidgets(
      'desktop analysis shows warnings, expandable detail, charts, reference editor and exports',
      (tester) async {
    final exchange = await open(tester);
    await tester.tap(key('show-analysis-action'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('기준 경고 2건'), findsOneWidget);
    final summary = key('analysis-warning-summary');
    expect(within('analysis-warning-summary', '분석 경고 2건'), findsOneWidget);
    expect(
        find.descendant(of: summary, matching: find.textContaining('보정 없이 원값')),
        findsOneWidget);
    expect(
        find.descendant(
            of: summary, matching: find.textContaining('정규화하지 않습니다')),
        findsOneWidget);
    expect(tester.getBottomLeft(summary).dy,
        lessThan(tester.getTopLeft(find.text('실험군 · 조건')).dy));
    expect(tester.getCenter(find.text('농도별 차트')).dx,
        greaterThan(tester.getCenter(find.text('실험군 · 조건')).dx));
    expect(find.text('CV (%)'), findsOneWidget);
    await tester.tap(key('analysis-series-0'));
    await tester.pumpAndSettle();
    expect(find.text('평균 · 2'), findsOneWidget);
    expect(
        find.descendant(
            of: key('analysis-series-0'),
            matching: find.textContaining('Control 기준 없음')),
        findsOneWidget);
    await tester.tap(key('edit-reference-g-OD'));
    await tester.pumpAndSettle();
    expect(find.text('분석 기준 설정'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(key('close-reference-editor'));
    await tester.pumpAndSettle();
    expect(key('copy-analysis-tsv-button'), findsOneWidget);
    await tester.tap(key('share-analysis-file-button'));
    await tester.pumpAndSettle();
    expect(exchange.shareCalls, 1);
    expect(exchange.sharedFileName, endsWith('-analysis.tsv'));
  });

  testWidgets(
      'read-only analysis keeps detail available without reference editing',
      (tester) async {
    await open(tester, readOnly: true);
    await tester.tap(key('show-analysis-action'));
    await tester.pumpAndSettle();
    expect(key('analysis-series-0'), findsOneWidget);
    expect(key('edit-reference-g-OD'), findsNothing);
    expect(key('copy-analysis-tsv-button'), findsOneWidget);
  });

  testWidgets('empty reports do not expose export controls', (tester) async {
    await open(tester, plate: Plate(id: 'p', experimentId: 'e', name: 'Plate'));
    expect(within('desktop-plate-overview', '안내 1'), findsOneWidget);
    expect(find.textContaining('경고'), findsNothing);
    await tester.tap(key('show-analysis-action'));
    await tester.pumpAndSettle();
    expect(find.textContaining('측정 결과를 입력하면'), findsOneWidget);
    expect(key('share-analysis-file-button'), findsNothing);
    expect(key('copy-analysis-tsv-button'), findsNothing);
  });
}
