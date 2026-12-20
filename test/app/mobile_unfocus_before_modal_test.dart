import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/widgets/task_actual_times_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'cancelling date selection preserves the draft without reopening the keyboard',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: TaskActualTimesDialog(
                task: ExperimentTask(id: 's', title: '단계')))));
    final reason = find.byKey(const ValueKey('task-actual-reason'));
    await t.enterText(reason, '사유 입력');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-task-start')));
    await t.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    Navigator.pop(t.element(find.byType(DatePickerDialog)));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(t.widget<TextField>(reason).controller!.text, '사유 입력');
    expect(find.byType(TimePickerDialog), findsNothing);
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));
}
