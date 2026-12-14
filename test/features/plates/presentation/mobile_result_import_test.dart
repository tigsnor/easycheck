import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/services/document_exchange_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';
import 'plate_editor_screen_test.dart' show FakePlateRepository;

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  final matrix = key('bulk-result-matrix-field');
  final unit = key('bulk-result-unit-field');
  final apply = key('apply-bulk-results-button');

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<FakePlateRepository> open(WidgetTester tester,
      {bool range = false, Plate? initial}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = FakePlateRepository()
      ..plate = initial ?? Plate(id: 'p', experimentId: 'e', name: 'Plate');
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: PlateEditorScreen(
        experimentId: 'e',
        initialResultsView: true,
        repository: store,
        documentExchangeService: FakeDocumentExchangeService()
          ..documentToPick = const ImportedTextDocument(
              name: 'record.tsv', content: '0.1\t0.2'),
      ),
    ));
    await tester.pumpAndSettle();
    if (range) {
      final gesture =
          await tester.startGesture(tester.getCenter(key('well-D6')));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(tester.getCenter(key('well-D5')));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('2개 well 선택됨 · D5–D6'), findsOneWidget);
    } else {
      await tap(tester, key('well-D5'));
    }
    await tap(tester, key('bulk-result-import-button'));
    expect(tester.widget<TextField>(unit).controller!.text, isEmpty);
    expect(
        tester
            .widget<TextField>(key('bulk-result-wavelength-field'))
            .controller!
            .text,
        isEmpty);
    return store;
  }

  testWidgets(
      'D5 starts a headerless paste, offers A1 and preserves unitless zero',
      (tester) async {
    final store = await open(tester);
    await tester.enterText(matrix, '0\t0.2\n0.3\t0.4');
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 D5:E6'), findsOneWidget);
    expect(find.text('신규 4개 · 덮어쓰기 0개 · 동일 0개 · 유지 92개'), findsOneWidget);
    await tap(tester, find.text('A1부터'));
    expect(find.text('적용 범위 A1:B2'), findsOneWidget);
    await tap(tester, find.text('D5부터'));
    await tap(tester, apply);
    expect(store.saveCount, 1);
    final plate = store.plate!;
    for (final entry in {
      'D5': 0.0,
      'D6': 0.2,
      'E5': 0.3,
      'E6': 0.4,
      'A1': null,
      'B2': null
    }.entries) {
      final well = plate.wellAt(WellPosition.fromLabel(entry.key));
      expect(well.resultValue, entry.value);
      expect(well.resultUnit, isNull);
    }
    expect(plate.importHistory.single.resultUnit, isEmpty);
  });

  testWidgets(
      'mobile files default to A1 and labeled input uses its own positions',
      (tester) async {
    final store = await open(tester);
    await tap(tester, key('pick-bulk-result-file-button'));
    expect(find.text('적용 범위 A1:A2'), findsOneWidget);
    await tap(tester, find.text('D5부터'));
    expect(find.text('적용 범위 D5:D6'), findsOneWidget);
    await tester.enterText(matrix, 'C\t0.1\t0.2');
    await tester.pumpAndSettle();
    expect(key('import-start-position'), findsNothing);
    expect(find.text('적용 범위 C1:C2'), findsOneWidget);
    expect(store.saveCount, 0);
  });

  testWidgets(
      'an oversized paste requires confirmation outside a selected range',
      (tester) async {
    final store = await open(tester, range: true);
    await tester.enterText(matrix, '0.1\t0.2\n0.3\t0.4');
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 D5:E6'), findsOneWidget);
    expect(find.text('선택 영역 밖의 well 2개에도 입력됩니다.'), findsOneWidget);
    await tap(tester, apply);
    expect(find.textContaining('적용 범위 D5:E6 · 4개'), findsOneWidget);
    await tap(tester, find.text('취소'));
    expect(store.saveCount, 0);
    expect(find.text('적용 범위 D5:E6'), findsOneWidget);
  });

  testWidgets(
      'dirty mobile paste protects back, close and swipe without saving',
      (tester) async {
    final store = await open(tester);
    expect(tester.widget<BottomSheet>(find.byType(BottomSheet)).enableDrag,
        isFalse);
    await tester.enterText(matrix, '0.1\t0.2');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('계속 편집'));
    expect(tester.widget<TextField>(matrix).controller!.text, '0.1\t0.2');
    await tap(
        tester,
        find.descendant(
            of: find.byType(BottomSheet), matching: find.byTooltip('닫기')));
    await tap(tester, find.text('입력 버리고 닫기'));
    expect(matrix, findsNothing);
    expect(store.saveCount, 0);
  });

  testWidgets('only a single matching destination unit is suggested on demand',
      (tester) async {
    final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    final plate = base.copyWith(wells: [
      for (final w in base.wells)
        if (w.label == 'D5')
          w.copyWith(resultValue: 1, resultUnit: 'RFU')
        else if (w.label == 'D6')
          w.copyWith(resultValue: 2, resultUnit: 'RLU')
        else
          w,
    ]);
    final store = await open(tester, initial: plate);
    await tester.enterText(matrix, '0.1\t0.2');
    await tester.pumpAndSettle();
    final suggestion = key('bulk-result-suggested-unit');
    expect(suggestion, findsNothing);
    expect(tester.widget<TextField>(unit).controller!.text, isEmpty);
    await tester.enterText(matrix, '0.1');
    await tester.pumpAndSettle();
    await tap(tester, suggestion);
    expect(tester.widget<TextField>(unit).controller!.text, 'RFU');
    await tester.enterText(unit, 'x' * 65);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(store.saveCount, 0);
  });
}
