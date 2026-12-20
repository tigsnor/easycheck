import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/reminders/presentation/task_timer_settings.dart';
import 'package:easycheck/features/plates/presentation/widgets/seeding_conversion_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  const task = ExperimentTask(id: 's', title: '단계', plannedMinutes: 30);
  for (final reminder in [true, false]) {
    testWidgets('autofocus only when timer has no reminder switch ($reminder)',
        (t) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: TaskTimerSettings(
                  task: task, canScheduleReminder: reminder))));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, !reminder);
      expect(find.text('30'), findsOneWidget);
    }, variant: phones);
  }
  testWidgets('volume field gets focus without applying a conversion',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SeedingConversionDialog(quantity: 1, unit: 'cells/mL'))));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  }, variant: phones);
  testWidgets('desktop timer does not open the keyboard', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: TaskTimerSettings(task: task, canScheduleReminder: false))));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
  }, variant: TargetPlatformVariant.desktop());
}
