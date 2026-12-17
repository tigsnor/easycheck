import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well.dart';
import 'package:easycheck/features/plates/presentation/widgets/desktop_result_form.dart';
import 'package:easycheck/features/plates/presentation/widgets/sequential_result_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  final events = <(String, String, String, bool)>[];
  void record(Well well, String value, String unit, bool dirty) =>
      events.add((well.label, value, unit, dirty));
  Finder key(String name) => find.byKey(ValueKey(name));

  setUp(events.clear);

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> openSequential(WidgetTester tester,
      {bool conflict = false}) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => SequentialResultSheet(
                            plate: plate,
                            start: plate.wells.first.position,
                            recentUnits: const ['RFU'],
                            onPositionChanged: (_) {},
                            onSave: (_) async => !conflict,
                            exitForConflict: () => conflict,
                            onDraftChanged: record)),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
  }

  testWidgets(
      'desktop reports raw edits, explicit reset, failed save and retry',
      (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var success = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DesktopResultForm(
                well: plate.wells.first,
                valueFocus: focus,
                defaultUnit: 'OD',
                hasNext: true,
                onDirtyChanged: (_) {},
                onDraftChanged: record,
                onSave: (_) async => success))));
    expect(events, isEmpty);
    final value = key('desktop-result-value');
    await tester.enterText(value, '1');
    await tester.enterText(value, '1e-');
    await tester.enterText(key('desktop-result-unit'), ' new ');
    await tap(tester, 'desktop-result-reset');
    expect(events, [
      ('A1', '1', 'OD', true),
      ('A1', '1e-', 'OD', true),
      ('A1', '1e-', ' new ', true),
      ('A1', '', 'OD', false),
    ]);
    events.clear();
    await tester.enterText(value, '0');
    await tap(tester, 'desktop-result-save');
    expect(events.single, ('A1', '0', 'OD', true));
    success = true;
    await tap(tester, 'desktop-result-save');
    expect(events.last, ('A1', '0', 'OD', false));
    await tester.enterText(value, '7');
    await tester.pumpWidget(const SizedBox());
    expect(events.last, ('A1', '7', 'OD', true));
  });

  testWidgets(
      'sequential input ignores caret and carry-over and clears only after save',
      (tester) async {
    await openSequential(tester);
    final value = key('sequential-value');
    await tester.enterText(value, '12');
    tester.widget<TextField>(value).controller!.selection =
        const TextSelection.collapsed(offset: 1);
    await tap(tester, 'sequential-insert-exponent');
    await tap(tester, 'sequential-unit-RFU');
    await tap(tester, 'sequential-save-next');
    expect(events, [
      ('A1', '12', '', true),
      ('A1', '1e2', '', true),
      ('A1', '1e2', 'RFU', true),
      ('A1', '1e2', 'RFU', false),
    ]);
    await tester.enterText(value, '0');
    expect(events.last, ('A2', '0', 'RFU', true));
    await tap(tester, 'sequential-clear-unit');
    expect(events.last, ('A2', '0', '', true));
    await tester.pumpWidget(const SizedBox());
    expect(events.last, ('A2', '0', '', true));
  });

  testWidgets('only confirmed skip and close discard the active well',
      (tester) async {
    await openSequential(tester);
    await tester.enterText(key('sequential-value'), '1');
    await tap(tester, 'sequential-skip');
    await tester.tap(find.text('계속 입력'));
    await tester.pumpAndSettle();
    expect(events.single, ('A1', '1', '', true));
    await tap(tester, 'sequential-skip');
    await tap(tester, 'confirm-sequential-discard-move');
    expect(events.last, ('A1', '1', '', false));
    await tester.enterText(key('sequential-value'), '2');
    await tap(tester, 'close-sequential-results');
    expect(events.last, ('A2', '2', '', true));
    await tester.tap(find.text('입력 버리고 닫기'));
    await tester.pumpAndSettle();
    expect(events.last, ('A2', '2', '', false));
  });

  testWidgets('conflict closes the sheet without discarding the result',
      (tester) async {
    await openSequential(tester, conflict: true);
    await tester.enterText(key('sequential-value'), '0.1');
    await tap(tester, 'sequential-save-next');
    expect(find.byType(SequentialResultSheet), findsNothing);
    expect(events.single, ('A1', '0.1', '', true));
  });
}
