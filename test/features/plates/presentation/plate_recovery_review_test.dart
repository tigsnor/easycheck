import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/data/draft_journal.dart';
import 'package:easycheck/shared/data/recovery_store.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Memory implements RecoveryStore {
  final records = <String, Map<String, String>>{};

  @override
  Future<Map<String, String>> read(String bucket) async =>
      {...?records[bucket]};

  @override
  Future<void> write(String bucket, String id, String value) async =>
      (records[bucket] ??= {})[id] = value;

  @override
  Future<void> remove(String bucket, String id) async =>
      records[bucket]?.remove(id);
}

class _Server extends Fake
    implements PlateRepository, PlateAccess, PlateRecoveryScope {
  Plate plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  int attempts = 0;
  bool conflict = false;
  @override
  bool readOnly = false;
  @override
  String recoveryFence = 'active';

  @override
  Future<Plate> loadPlate(String experimentId) async => plate;

  @override
  Future<void> savePlate(Plate plate) async {
    attempts++;
    if (conflict) throw const PlateWriteConflict();
    this.plate = plate;
  }

  double? result(String label) =>
      plate.wellAt(WellPosition.fromLabel(label)).resultValue;

  void change(String label, double value) {
    plate = plate.copyWith(wells: [
      for (final well in plate.wells)
        well.label == label ? well.copyWith(resultValue: value) : well,
    ]);
  }
}

void main() {
  late _Server server;
  late _Memory storage;
  setUp(() {
    storage = _Memory();
    server = _Server();
  });

  DraftJournal journal() => DraftJournal(
      scope: 'a' * 64,
      experimentId: 'e',
      kind: 'plate',
      isActive: () => true,
      store: storage);

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester tester, String id) async {
    final target = key(id);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool desktop = true}) async {
    // Destroy the editor and its modal routes without confirming a discard.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding
        .setSurfaceSize(desktop ? const Size(1280, 820) : const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        theme: buildEasyCheckTheme(),
        home: PlateEditorScreen(
          experimentId: 'e',
          repository: server,
          cloudSync: true,
          recovery: journal(),
          initialResultsView: true,
          exitGuard: desktop ? WorkspaceExitGuard() : null,
        )));
    await tester.pumpAndSettle();
  }

  Future<void> editResult(WidgetTester tester, String text) async {
    await open(tester);
    await tap(tester, 'well-A1');
    await tester.enterText(key('desktop-result-value'), text);
    await tester.enterText(key('desktop-result-unit'), 'RFU');
    await tester.pumpAndSettle();
    expect(await journal().pending(), hasLength(1));
    expect(server.attempts, 0);
  }

  Future<void> editBatch(WidgetTester tester) async {
    await open(tester, desktop: false);
    await tap(tester, 'well-D5');
    await tap(tester, 'bulk-result-import-button');
    await tester.enterText(key('bulk-result-matrix-field'), '0\t0.2\t0.3');
    await tester.enterText(key('bulk-result-unit-field'), 'RFU');
    await tester.pumpAndSettle();
    expect(await journal().pending(), hasLength(1));
    expect(server.attempts, 0);
  }

  testWidgets(
      'mobile reload reviews only compatible wells and retains the rest',
      (tester) async {
    await editBatch(tester);
    await open(tester, desktop: false);
    server.change('D6', 9);
    await tap(tester, 'review-plate-recovery');
    expect(key('recover-well-D6'), findsNothing);
    expect(key('recover-well-D7'), findsOneWidget);
    await tap(tester, 'recover-well-D5');
    expect(server.attempts, 0);
    await tap(tester, 'apply-plate-recovery');
    expect(server.result('D5'), 0);
    expect(server.plate.wellAt(WellPosition.fromLabel('D5')).resultUnit, 'RFU');
    expect(server.result('D6'), 9);
    expect(server.result('D7'), isNull);
    expect(server.attempts, 1);
    expect(await journal().pending(), hasLength(1));

    await open(tester, desktop: false);
    await tap(tester, 'review-plate-recovery');
    expect(key('recover-well-D5'), findsNothing);
    expect(key('recover-well-D6'), findsNothing);
    expect(key('recover-well-D7'), findsOneWidget);
    await tap(tester, 'discard-plate-recovery');
    await tap(tester, 'confirm-discard-plate-recovery');
    expect(await journal().pending(), isEmpty);
    expect(server.attempts, 1);
  });

  testWidgets('conflicting batch can be recovered in place after a refresh',
      (tester) async {
    await editBatch(tester);
    server.conflict = true;
    await tap(tester, 'apply-bulk-results-button');
    expect(server.attempts, 1);
    server.conflict = false;
    server.change('H12', 99);
    await tap(tester, 'compare-plate-batch');
    await tap(tester, 'recover-all-wells');
    await tap(tester, 'apply-plate-recovery');
    expect(server.attempts, 2);
    expect(server.result('H12'), 99);
    expect(server.result('D5'), 0);
    expect(server.result('D6'), 0.2);
    expect(server.result('D7'), 0.3);
    expect(await journal().pending(), isEmpty);
    expect(key('compare-plate-batch'), findsNothing);
  });

  testWidgets('non-numeric input stays copy-only until an explicit discard',
      (tester) async {
    await editResult(tester, '1e-');
    await open(tester);
    await tap(tester, 'review-plate-recovery');
    expect(find.textContaining('1e-', findRichText: true), findsOneWidget);
    expect(key('apply-plate-recovery'), findsNothing);
    await tap(tester, 'discard-plate-recovery');
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(await journal().pending(), hasLength(1));
    await tap(tester, 'discard-plate-recovery');
    await tap(tester, 'confirm-discard-plate-recovery');
    expect(await journal().pending(), isEmpty);
    expect(key('review-plate-recovery'), findsNothing);
    expect(server.attempts, 0);
  });

  testWidgets('failed recovery keeps the draft for a reviewed retry',
      (tester) async {
    await editResult(tester, '2.5');
    await open(tester);
    await tap(tester, 'review-plate-recovery');
    if (kIsWeb) {
      expect(find.bySemanticsLabel(RegExp('서버.*측정값 없음')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('내 입력.*2[.]5 RFU')), findsOneWidget);
    }
    await tap(tester, 'recover-well-A1');
    server.conflict = true;
    await tap(tester, 'apply-plate-recovery');
    expect(server.result('A1'), isNull);
    expect(await journal().pending(), hasLength(1));
    server.conflict = false;
    await tap(tester, 'review-plate-recovery');
    await tap(tester, 'recover-well-A1');
    await tap(tester, 'apply-plate-recovery');
    expect(server.result('A1'), 2.5);
    expect(server.attempts, 2);
    expect(await journal().pending(), isEmpty);
    await open(tester);
    expect(key('review-plate-recovery'), findsNothing);
  });

  testWidgets('completed or subsequently reopened plate blocks old drafts',
      (tester) async {
    await editResult(tester, '1.25');
    server.readOnly = true;
    await open(tester);
    await tap(tester, 'review-plate-recovery');
    expect(key('apply-plate-recovery'), findsNothing);
    server.readOnly = false;
    server.recoveryFence = 'correction-2';
    await open(tester);
    await tap(tester, 'review-plate-recovery');
    expect(key('apply-plate-recovery'), findsNothing);
    expect(await journal().pending(), hasLength(1));
    expect(server.attempts, 0);
  });
}
