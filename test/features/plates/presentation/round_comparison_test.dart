import 'dart:convert';

import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/presentation/widgets/round_comparison.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final empty = Plate(id: 'p', experimentId: 'e', name: 'Test');
  final first = empty.copyWith(wells: [
    for (final well in empty.wells)
      if (const ['A1', 'A2', 'A3', 'A4', 'A5', 'H12'].contains(well.label))
        well.copyWith(
          role: WellRole.sample,
          resultValue: 0,
          resultUnit: well.label == 'A5' ? null : 'U',
        )
      else
        well,
  ]);
  final second =
      first.startNextRound(label: 'Two', startedAt: DateTime.utc(2026, 12, 14));
  final edited = second.copyWith(wells: [
    for (final well in second.wells.reversed)
      if (well.role == WellRole.sample)
        well.copyWith(
          resultValue: well.label == 'A1' ? null : 1.25,
          resultUnit: well.label == 'A5'
              ? null
              : well.label == 'A2'
                  ? 'V'
                  : 'U',
          excluded: well.label == 'A3',
          cellCondition:
              well.label == 'A4' ? const CellCondition(name: 'other') : null,
        )
      else
        well,
  ]);

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> open(WidgetTester tester, Plate plate,
      {required bool desktop, String? initial, double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        desktop ? const Size(1152, 780) : const Size(320, 540);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () => showRoundComparison(context,
                        plate: plate,
                        desktop: desktop,
                        initialPosition: initial == null
                            ? null
                            : WellPosition.fromLabel(initial)),
                    child: const Text('Open'),
                  ))),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop matches by coordinate and withholds invalid deltas',
      (tester) async {
    final original = jsonEncode(edited.toJson());
    await open(tester, edited, desktop: true, initial: 'H12');
    expect(find.text('6 / 96칸'), findsOneWidget);
    expect(tester.getTopLeft(key('compare-H12')).dy,
        lessThan(tester.getTopLeft(key('compare-A1')).dy));
    expect(find.text('+1.25 U'), findsOneWidget);
    expect(
        find.descendant(
            of: key('compare-H12'),
            matching: find.textContaining(RegExp(r'^0(?:\.0)? U$'))),
        findsOneWidget);
    expect(find.text('측정값 없음'), findsOneWidget);
    expect(find.text('결과 단위 변경'), findsOneWidget);
    expect(find.text('비교 제외'), findsOneWidget);
    expect(find.text('세포 조건 변경'), findsOneWidget);
    expect(find.text('단위 미지정'), findsOneWidget);
    await tester.tap(key('compare-measured'));
    await tester.pumpAndSettle();
    expect(find.text('96 / 96칸'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('회차별 결과 비교'), findsNothing);
    expect(jsonEncode(edited.toJson()), original);
  });

  testWidgets(
      'earlier rounds are selectable, delta direction stays chronological',
      (tester) async {
    final third = edited.startNextRound(
        label: 'Three', startedAt: DateTime.utc(2026, 12, 15));
    final latest = third.copyWith(wells: [
      for (final w in third.wells)
        if (w.label == 'H12')
          w.copyWith(resultValue: -2.5, resultUnit: 'U')
        else
          w,
    ]);
    await open(tester, latest, desktop: true, initial: 'H12');
    expect(find.text('-3.75 U'), findsOneWidget);
    await tester.tap(key('compare-before'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1회차').last);
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: key('compare-H12'), matching: find.text('-2.5 U')),
        findsNWidgets(2));
    await tester.tap(key('compare-after'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(second.roundTitle).last);
    await tester.pumpAndSettle();
    expect(find.text('+1.25 U'), findsOneWidget);
  });

  testWidgets(
      'narrow screen with large text can scroll to an unmeasured selected well and close',
      (tester) async {
    await open(tester, edited, desktop: false, initial: 'G12', scale: 1.8);
    expect(find.text('96 / 96칸'), findsOneWidget);
    await tester.scrollUntilVisible(key('compare-G12'), 140);
    await tester.pumpAndSettle();
    expect(key('compare-G12').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(find.text('회차별 결과 비교'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
