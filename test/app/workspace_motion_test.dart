import 'package:easycheck/shared/presentation/workspace_motion.dart';
import 'package:easycheck/shared/presentation/save_status_indicator.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/widgets/experiment_status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'progress starts at the saved count, announces the destination and cancels when reduced',
      (tester) async {
    Widget build(double value, {bool reduce = false}) => MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: WorkspaceProgress(
                    value: value,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(4)))));
    LinearProgressIndicator bar() =>
        tester.widget(find.byType(LinearProgressIndicator));
    await tester.pumpWidget(build(.25));
    expect(bar().value, .25);
    await tester.pumpWidget(build(.75));
    await tester.pump(const Duration(milliseconds: 60));
    expect(bar().value, inExclusiveRange(.25, .75));
    expect(bar().semanticsValue, '75%');
    await tester.pumpWidget(build(.9));
    await tester.pump(const Duration(milliseconds: 220));
    expect(bar().value, .9);
    await tester.pumpWidget(build(1));
    await tester.pumpWidget(build(1, reduce: true));
    expect(bar().value, 1);
    await tester.pumpWidget(build(.4, reduce: true));
    expect(bar().value, .4);
  });

  testWidgets('status text is immediately correct while the badge changes',
      (tester) async {
    Widget build(ExperimentStatus status, {bool reduced = false}) =>
        MaterialApp(
            home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: ExperimentStatusBadge(status)));
    await tester.pumpWidget(build(ExperimentStatus.inProgress));
    await tester.pumpWidget(build(ExperimentStatus.completed));
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('진행 중'), findsNothing);
    final fill = find.descendant(
        of: find.byType(ExperimentStatusBadge),
        matching: find.byType(AnimatedContainer));
    expect(
        tester.widget<AnimatedContainer>(fill).duration, WorkspaceMotion.task);
    await tester.pumpWidget(build(ExperimentStatus.archived, reduced: true));
    expect(tester.widget<AnimatedContainer>(fill).duration, Duration.zero);
    expect(find.text('보관됨'), findsOneWidget);
  });

  testWidgets(
      'feedback keeps one live field, follows the last selection and respects reduced motion',
      (tester) async {
    Widget build(int index, {bool reduce = false}) => MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: WorkspaceFeedback(
                    change: index,
                    child: Column(
                        children: [Text('Tab $index'), const TextField()])))));
    await tester.pumpWidget(build(1));
    final field = find.byType(TextField);
    final focus =
        tester.widget<EditableText>(find.byType(EditableText)).focusNode;
    final effect = find
        .descendant(
            of: find.byType(WorkspaceFeedback),
            matching: find.byType(FadeTransition))
        .first;
    double opacity() => tester.widget<FadeTransition>(effect).opacity.value;
    expect(opacity(), 1);
    await tester.enterText(field, 'draft');
    await tester.pumpWidget(build(2));
    expect(opacity(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpWidget(build(3));
    expect(find.text('Tab 2'), findsNothing);
    expect(find.text('Tab 3'), findsOneWidget);
    expect(focus.hasFocus, isTrue);
    expect(find.text('draft'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 140));
    expect(opacity(), 1);
    await tester.pumpWidget(build(4));
    await tester.pumpWidget(build(4, reduce: true));
    expect(opacity(), 1);
    await tester.pumpWidget(build(5, reduce: true));
    expect(opacity(), 1);
  });

  testWidgets(
      'only confirmed saves animate, mistakes remain immediately actionable',
      (tester) async {
    var retries = 0;
    Widget build(SaveStatus status) => MaterialApp(
        home: Scaffold(
            body: SaveStatusIndicator(
                serverBacked: true, status: status, onRetry: () => retries++)));
    await tester.pumpWidget(build(SaveStatus.saving));
    await tester.pumpWidget(build(SaveStatus.saved));
    final effect = find.descendant(
        of: find.byType(WorkspaceFeedback),
        matching: find.byType(FadeTransition));
    expect(tester.widget<FadeTransition>(effect).opacity.value, lessThan(1));
    await tester.pumpWidget(build(SaveStatus.failed));
    expect(find.text('서버 저장 실패'), findsOneWidget);
    expect(find.text('서버 기록 확인됨'), findsNothing);
    expect(tester.widget<FadeTransition>(effect).opacity.value, 1);
    await tester.tap(find.text('다시 시도'));
    expect(retries, 1);
  });
}
