import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_export_service.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';

class _Store extends Fake implements PlateRepository {
  final original = Plate(id: 'p', experimentId: 'e', name: 'Plate A');
  late Plate plate = original.copyWith(
    notes: 'current',
    revisions: [
      PlateRevision(
        id: 'old',
        changedAt: DateTime.utc(2026, 1, 1),
        summary: '이전 변경\n상세 기록 A',
        snapshot: PlateSnapshot.fromPlate(original),
      ),
      PlateRevision(
        id: 'new',
        changedAt: DateTime.utc(2026, 1, 2),
        summary: '최근 변경\n상세 기록 B',
      ),
    ],
  );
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
  Future<void> open(WidgetTester tester, _Store store, String action,
      {bool readOnly = false, FakeDocumentExchangeService? exchange}) async {
    await tester.binding.setSurfaceSize(const Size(864, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: PlateEditorScreen(
        experimentId: 'e',
        repository: store,
        exitGuard: WorkspaceExitGuard(),
        documentExchangeService: exchange,
        readOnly: readOnly,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plate-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  }

  testWidgets(
      'desktop history previews newest first and restores only after confirmation',
      (tester) async {
    final store = _Store();
    await open(tester, store, '전체 변경 이력');
    expect(find.textContaining('상세 기록 B'), findsOneWidget);
    expect(find.text('변경 직전으로 복원'), findsNothing);
    expect(tester.getTopLeft(find.text('최근 변경')).dy,
        lessThan(tester.getTopLeft(find.text('이전 변경')).dy));
    await tester.tap(find.text('이전 변경'));
    await tester.pumpAndSettle();
    expect(find.textContaining('상세 기록 A'), findsOneWidget);
    expect(find.textContaining('상세 기록 B'), findsNothing);
    await tester.tap(find.text('변경 직전으로 복원'));
    await tester.pumpAndSettle();
    expect(store.saves, 0);
    await tester
        .tap(find.byKey(const ValueKey('confirm-restore-plate-revision')));
    await tester.pumpAndSettle();
    expect(store.saves, 1);
    expect(store.plate.notes, store.original.notes);
    expect(store.plate.revisions.last.summary, contains('이전 변경'));
  });

  testWidgets('read-only history never exposes restore and closes on Escape',
      (tester) async {
    final store = _Store();
    await open(tester, store, '전체 변경 이력', readOnly: true);
    await tester.tap(find.text('이전 변경'));
    await tester.pumpAndSettle();
    expect(find.textContaining('상세 기록 A'), findsOneWidget);
    expect(find.text('변경 직전으로 복원'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(store.saves, 0);
  });

  testWidgets('desktop export previews, copies and shares original TSV',
      (tester) async {
    final store = _Store();
    final exchange = FakeDocumentExchangeService();
    final expected = const PlateExportService().buildTsv(store.plate);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester, store, 'Plate 전체 내보내기', exchange: exchange);
    expect(find.text(expected), findsOneWidget);
    final bar = find.byKey(const ValueKey('export-horizontal-scrollbar'));
    final controller = tester.widget<Scrollbar>(bar).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(0));
    expect(tester.getBottomLeft(bar).dy,
        lessThan(tester.getTopLeft(find.text('전체 복사')).dy));
    final mouse = await tester.startGesture(
        tester.getBottomLeft(bar) + const Offset(30, -3),
        kind: PointerDeviceKind.mouse);
    await tester.pump();
    await mouse.moveBy(const Offset(50, 0));
    await tester.pump();
    await mouse.moveBy(const Offset(50, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    await tester.tap(find.text('전체 복사'));
    await tester.pumpAndSettle();
    expect(clipboard, expected);
    expect(find.text('Plate 내보내기 텍스트를 복사했습니다.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('share-plate-file-button')));
    await tester.pumpAndSettle();
    expect(exchange.sharedContent, expected);
    expect(exchange.sharedFileName, 'Plate-A.tsv');
    expect(exchange.sharedMimeType, 'text/tab-separated-values');
    expect(store.saves, 0);
  });
}
