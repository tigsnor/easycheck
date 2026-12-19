import 'dart:async';

import 'package:easycheck/features/plates/domain/well.dart';
import 'package:easycheck/features/plates/presentation/widgets/desktop_result_form.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const blank = Well(position: WellPosition(rowIndex: 0, columnIndex: 0));
  final value = find.byKey(const ValueKey('desktop-result-value'));
  final unit = find.byKey(const ValueKey('desktop-result-unit'));
  final reset = find.byKey(const ValueKey('desktop-result-reset'));
  final save = find.byKey(const ValueKey('desktop-result-save'));
  final confirm = find.byKey(const ValueKey('confirm-desktop-overwrite'));
  late List<bool> dirty;
  late List<Well> attempts;

  Future<void> showForm(WidgetTester tester,
      {Well well = blank,
      bool hasNext = true,
      Future<bool> Function()? save}) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    dirty = [];
    attempts = [];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 260,
                child: SingleChildScrollView(
                    child: DesktopResultForm(
                  well: well,
                  onDirtyChanged: dirty.add,
                  valueFocus: focus,
                  defaultUnit: 'OD',
                  hasNext: hasNext,
                  onSave: (updated) async {
                    attempts.add(updated);
                    return save == null || await save();
                  },
                ))))));
  }

  Future<void> shortcut(
      WidgetTester tester, LogicalKeyboardKey modifier) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
  }

  testWidgets('Enter submits a zero and retains exclusions and metadata',
      (tester) async {
    await showForm(tester,
        well: blank.copyWith(excluded: true, note: 'verify', groupId: 'a'));
    expect(find.text('저장 후 다음 칸'), findsOneWidget);
    expect(find.text('OD'), findsOneWidget);
    await tester.enterText(value, '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final saved = attempts.single;
    expect(saved.resultValue, 0);
    expect(saved.resultUnit, 'OD');
    expect(saved.excluded, isTrue);
    expect(saved.note, 'verify');
    expect(saved.groupId, 'a');
    expect(dirty, [true, false]);
    expect(reset, findsNothing);
  });

  testWidgets('Invalid numbers and overlong units never reach onSave',
      (tester) async {
    await showForm(tester);
    for (final input in ['NaN', 'Infinity', '1e999', 'abc', '']) {
      await tester.enterText(value, input);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('유한한 숫자를 입력해 주세요.'), findsOneWidget);
    }
    await tester.enterText(value, '1');
    await tester.enterText(unit, 'x' * 65);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('단위는 64자까지 입력할 수 있습니다.'), findsOneWidget);
    expect(attempts, isEmpty);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(value).controller!.text, '');
    expect(tester.widget<TextField>(unit).controller!.text, 'OD');
    expect(dirty.last, false);
    expect(reset, findsNothing);
  });

  testWidgets(
      'Editing a unitless result confirms replacement and allows cancellation',
      (tester) async {
    await showForm(tester,
        well: blank.copyWith(resultValue: 5), hasNext: false);
    expect(find.text('저장'), findsOneWidget);
    expect(tester.widget<TextField>(unit).controller!.text, '');
    await tester.enterText(value, '-2.5e-3');
    await shortcut(tester, LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(confirm, findsOneWidget);
    await tester.tap(find.text('계속 편집'));
    await tester.pumpAndSettle();
    expect(attempts, isEmpty);
    expect(dirty, [true]);
    expect(tester.widget<TextField>(value).controller!.text, '-2.5e-3');
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(attempts.single.resultValue, -.0025);
    expect(attempts.single.resultUnit, isNull);
    expect(dirty, [true, false]);
  });

  testWidgets(
      'Cmd+S confirms edits to the unit even if the number is unchanged',
      (tester) async {
    await showForm(tester,
        well: blank.copyWith(resultValue: 0, resultUnit: 'OD'));
    await tester.enterText(unit, '  RFU ');
    await shortcut(tester, LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(attempts, isEmpty);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(attempts.single.resultUnit, 'RFU');
    expect(attempts.single.resultValue, 0);
  });

  for (final height in [600.0, 900.0]) {
    testWidgets(
        'Pending save locks the draft and failure keeps the edited value at height $height',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(1280, height));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      bool resetEnabled() => tester
          .getSemantics(reset)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap);
      final pending = Completer<bool>();
      await showForm(tester, save: () => pending.future);
      await tester.enterText(value, '0.123');
      await shortcut(tester, LogicalKeyboardKey.controlLeft);
      expect(attempts, hasLength(1));
      expect(tester.widget<TextField>(value).enabled, false);
      expect(tester.widget<TextField>(unit).enabled, false);
      expect(resetEnabled(), isFalse);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      pending.complete(false);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(value).controller!.text, '0.123');
      expect(dirty, [true]);
      expect(find.textContaining('입력값을 유지했습니다'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(resetEnabled(), isTrue);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(value).controller!.text, isEmpty);
    });
  }
}
