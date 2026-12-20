import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/assay_condition_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/medium_change_sheet.dart';
import 'package:easycheck/features/reminders/presentation/task_timer_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  final wells =
      Plate(id: 'p', experimentId: 'e', name: 'plate').wells.take(1).toList();
  Finder field(String id) => find.byKey(ValueKey(id));
  Future<void> mount(WidgetTester t, Widget child, {double width = 390}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, width == 320 ? 640 : 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String id) async {
    await t.ensureVisible(field(id));
    await t.pumpAndSettle();
    await t.tap(field(id));
    await t.pumpAndSettle();
  }

  Future<void> check(WidgetTester t, String id, String raw,
      {required bool invalid}) async {
    final finder = field(id);
    await t.enterText(finder, raw);
    await t.pumpAndSettle();
    final input = t.widget<TextField>(finder);
    expect(input.controller!.text, raw);
    expect(
        input.decoration!.errorText != null || input.decoration!.error != null,
        invalid,
        reason: '$id "$raw"');
  }

  const timer = TaskTimerSettings(task: ExperimentTask(id: 't', title: '단계'));
  testWidgets(
      'timer reports invalid minutes without clamping or requiring a submit',
      (t) async {
    await mount(t, timer, width: 320);
    const id = 'task-planned-minutes';
    for (final value in ['0', '43201', '1.5', '-1']) {
      await check(t, id, value, invalid: true);
    }
    await tap(t, 'apply-task-timer');
    expect(find.byType(TaskTimerSettings), findsOneWidget);
    for (final value in ['1', '43200', ' ', '']) {
      await check(t, id, value, invalid: false);
    }
    await tap(t, 'task-reminder-enabled');
    await tap(t, 'apply-task-timer');
    expect(find.textContaining('알림에는 예정 시간이 필요'), findsOneWidget);
    await tap(t, 'task-reminder-enabled');
    expect(find.textContaining('알림에는 예정 시간이 필요'), findsNothing);
  }, variant: phones);

  testWidgets(
      'percentage preserves pasted text and defers partial exponent and composing errors',
      (t) async {
    await mount(t, AssayConditionSheet(wells: wells, available: const []),
        width: 320);
    const id = 'assay-percent-input';
    await t.enterText(field('assay-medium-input'), 'test');
    for (final value in ['-1', '101', 'Infinity', 'NaN']) {
      await check(t, id, value, invalid: true);
    }
    await tap(t, 'apply-assay-condition');
    expect(find.byType(AssayConditionSheet), findsOneWidget);
    for (final value in ['0', '0.1', '100', '1e-3', '-', '.', '1e', '1e-']) {
      await check(t, id, value, invalid: false);
    }
    await tap(t, 'assay-vehicle-input');
    expect(find.textContaining('0~100'), findsOneWidget);
    await tap(t, id);
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: '101', composing: TextRange(start: 0, end: 3)));
    await t.pumpAndSettle();
    expect(find.textContaining('0~100'), findsNothing);
    t.testTextInput.updateEditingValue(const TextEditingValue(text: '101'));
    await t.pumpAndSettle();
    expect(find.textContaining('0~100'), findsOneWidget);
    await tap(t, 'assay-no-vehicle');
    expect(find.textContaining('0~100'), findsNothing);
    await tap(t, 'assay-no-vehicle');
    expect(t.widget<TextField>(field(id)).controller!.text, '101');
    expect(find.textContaining('0~100'), findsOneWidget);
  }, variant: phones);

  testWidgets(
      'each percentage shows its own error and hidden fields do not block the form',
      (t) async {
    await mount(t, MediumChangeSheet(wells: wells));
    await check(t, 'medium-change-initial-percent', '-1', invalid: true);
    await check(t, 'medium-change-incoming-percent', '101', invalid: true);
    expect(find.textContaining('0~100'), findsNWidgets(2));
    await tap(t, 'medium-change-mode-replaceAll');
    expect(find.textContaining('0~100'), findsOneWidget);
    await tap(t, 'medium-only-replacement');
    expect(find.textContaining('0~100'), findsNothing);
    await t.enterText(field('medium-change-incoming-volume'), '1');
    await t.enterText(field('medium-change-medium'), 'test');
    await tap(t, 'calculate-medium-change');
    expect(field('medium-change-final-percent'), findsOneWidget);
    await tap(t, 'medium-only-replacement');
    expect(field('medium-change-final-percent'), findsNothing);
    await check(t, 'medium-change-incoming-percent', '100', invalid: false);
  }, variant: phones);
  testWidgets(
      'a rejected timer keeps the typed digits until corrected and applied',
      (t) async {
    ExperimentTask? result;
    await mount(
        t,
        Builder(
            builder: (context) => TextButton(
                key: const ValueKey('open-timer'),
                onPressed: () async {
                  result = await showDialog<ExperimentTask>(
                      context: context, builder: (_) => timer);
                },
                child: const Text('open'))),
        width: 320);
    await tap(t, 'open-timer');
    t.view.viewInsets = const FakeViewPadding(bottom: 230);
    await t.pumpAndSettle();
    const id = 'task-planned-minutes';
    await check(t, id, '43201', invalid: true);
    final error = find.textContaining('1~43200분');
    expect(error.hitTestable(), findsOneWidget);
    expect(t.getBottomRight(error).dy, lessThanOrEqualTo(410));
    await tap(t, 'apply-task-timer');
    expect(result, isNull);
    expect(t.widget<TextField>(field(id)).controller!.text, '43201');
    await check(t, id, '43200', invalid: false);
    await tap(t, 'apply-task-timer');
    expect(result!.plannedMinutes, 43200);
    expect(result!.reminderEnabled, isFalse);
  }, variant: phones);

  testWidgets('desktop validation stays on submit', (t) async {
    await mount(t, timer);
    await check(t, 'task-planned-minutes', '43201', invalid: false);
    await tap(t, 'apply-task-timer');
    expect(find.textContaining('1~43200분'), findsOneWidget);
  }, variant: TargetPlatformVariant.desktop());
}
