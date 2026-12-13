import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:easycheck/shared/services/document_exchange_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';

class _Store extends Fake implements PlateRepository {
  Plate plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  int saves = 0;

  @override
  Future<Plate> loadPlate(String experimentId) async => plate;

  @override
  Future<void> savePlate(Plate plate) async {
    this.plate = plate;
    saves++;
  }
}

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> open(WidgetTester tester, _Store store) async {
    await tester.binding.setSurfaceSize(const Size(1100, 670));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: PlateEditorScreen(
        experimentId: 'e',
        repository: store,
        initialResultsView: true,
        exitGuard: WorkspaceExitGuard(),
        documentExchangeService: FakeDocumentExchangeService()
          ..documentToPick = const ImportedTextDocument(
              name: 'reader.tsv', content: '0.1\t0.2'),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> paste(WidgetTester tester, String? clipboard) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        if (clipboard == null) throw PlatformException(code: 'denied');
        return {'text': clipboard};
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('reverse drag and Ctrl+V preview target and confirm overwrites',
      (tester) async {
    final store = _Store();
    store.plate = store.plate.copyWith(wells: [
      for (final w in store.plate.wells)
        w.label == 'C4' ? w.copyWith(resultValue: 9, resultUnit: 'RFU') : w,
    ]);
    await open(tester, store);
    final gesture = await tester.startGesture(tester.getCenter(key('well-C6')),
        kind: PointerDeviceKind.mouse);
    await gesture.moveTo(tester.getCenter(key('well-D4')));
    await gesture.up();
    await tester.pumpAndSettle();
    await paste(tester, '0.11\t\t0.13\n0.14\t0.15\t0.16');
    expect(find.text('적용 범위 C4:D6'), findsOneWidget);
    expect(find.text('기존 결과 1개를 덮어씁니다.'), findsOneWidget);
    await tester.tap(key('apply-bulk-results-button'));
    await tester.pumpAndSettle();
    expect(find.text('결과 가져오기 확인'), findsOneWidget);
    expect(store.saves, 0);
    await tester.tap(find.text('덮어쓰기'));
    await tester.pumpAndSettle();
    // Existing measurements with changed units require a recorded correction
    // even after the user explicitly confirms a matrix overwrite.
    expect(store.saves, 0);
    await tester.enterText(key('condition-correction-reason'), '단위 기록 정정');
    await tester.tap(key('confirm-condition-correction'));
    await tester.pumpAndSettle();
    expect(store.saves, 1);
    expect(store.plate.revisions.single.summary, contains('단위 기록 정정'));
    expect(store.plate.importHistory.single.valueCount, 5);
    for (final entry
        in {'C4': 0.11, 'C5': null, 'D6': 0.16, 'A1': null}.entries) {
      expect(store.plate.wellAt(WellPosition.fromLabel(entry.key)).resultValue,
          entry.value);
    }
  });

  testWidgets(
      'a denied clipboard still allows manual paste and rejects overflow',
      (tester) async {
    final store = _Store();
    await open(tester, store);
    await tester.tap(key('well-H12'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await paste(tester, null);
    expect(find.textContaining('클립보드를 읽지 못했습니다'), findsOneWidget);
    await tester.enterText(key('bulk-result-matrix-field'), '0.5\t0.6');
    await tester.pumpAndSettle();
    expect(find.textContaining('Plate 범위를 벗어난 열'), findsOneWidget);
    expect(
        tester.widget<FilledButton>(key('apply-bulk-results-button')).onPressed,
        isNull);
    await tester.tap(find.text('A1부터'));
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 A1:A2'), findsOneWidget);
    expect(store.saves, 0);
  });

  testWidgets('a larger paste warns before writing outside a range',
      (tester) async {
    final store = _Store();
    await open(tester, store);
    final gesture = await tester.startGesture(tester.getCenter(key('well-A2')),
        kind: PointerDeviceKind.mouse);
    await gesture.moveTo(tester.getCenter(key('well-A3')));
    await gesture.up();
    await tester.pumpAndSettle();
    await paste(tester, '0.2\t0.3\t0.4');
    expect(find.text('적용 범위 A2:A4'), findsOneWidget);
    expect(find.text('선택 영역 밖의 well 1개에도 입력됩니다.'), findsOneWidget);
    await tester.tap(key('apply-bulk-results-button'));
    await tester.pumpAndSettle();
    expect(find.text('결과 가져오기 확인'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('취소')));
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 A2:A4'), findsOneWidget);
    expect(store.saves, 0);
  });

  testWidgets('desktop files default to A1 and reader headings remain absolute',
      (tester) async {
    final store = _Store();
    await open(tester, store);
    await tester.tap(key('well-B2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(key('desktop-result-import'));
    await tester.pumpAndSettle();
    await tester.tap(key('pick-bulk-result-file-button'));
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 A1:A2'), findsOneWidget);
    await tester.tap(find.text('B2부터'));
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 B2:B3'), findsOneWidget);
    await tester.enterText(key('bulk-result-matrix-field'), 'C\t0.1\t0.2');
    await tester.pumpAndSettle();
    expect(find.text('적용 범위 C1:C2'), findsOneWidget);
    expect(key('import-start-position'), findsNothing);
    expect(store.saves, 0);
  });
}
