import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/plate_analysis_reference.dart';
import 'package:easycheck/features/plates/presentation/widgets/analysis_reference_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/medium_change_sheet.dart';
import 'package:easycheck/features/plates/presentation/widgets/sequential_result_sheet.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/presentation/workspace_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/analysis_reference_fixture.dart';

void main() {
  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> open(WidgetTester tester, Widget editor,
      {required double width, ValueChanged<Object?>? onClosed}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 540);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
              onPressed: () async {
                final result = await showWorkspaceDialog<Object?>(
                    context: context,
                    expand: false,
                    maxWidth: width,
                    builder: (_) => editor);
                onClosed?.call(result);
              },
              child: const Text('Open')),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsOneWidget);
  }

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('sequential entry retains edits on Esc and advances after save',
      (tester) async {
    final saved = <String>[];
    await open(
        tester,
        SequentialResultSheet(
            desktop: true,
            plate: Plate(id: 'p', experimentId: 'e', name: 'Plate'),
            start: WellPosition.fromLabel('A1'),
            onSave: (well) async {
              saved.add(well.label);
              return true;
            },
            onPositionChanged: (_) {}),
        width: 860);
    final value = key('sequential-value');
    expect(tester.getTopRight(key('sequential-direction')).dx,
        lessThan(tester.getTopLeft(value).dx));
    await tester.enterText(value, '0');
    await escape(tester);
    expect(find.text('현재 well의 입력을 버릴까요?'), findsOneWidget);
    await tester.tap(find.text('계속 입력'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(value).controller!.text, '0');
    await tester.tap(key('sequential-save-next'));
    await tester.pumpAndSettle();
    expect(saved, ['A1']);
    expect(find.text('A2 · 결과 연속 입력'), findsOneWidget);
    await escape(tester);
    expect(find.byType(SequentialResultSheet), findsNothing);
  });

  testWidgets('medium editor keeps actions visible and protects its preview',
      (tester) async {
    MediumChangeDraft? draft;
    await open(tester,
        MediumChangeSheet(desktop: true, wells: [referencePlate().wells.first]),
        width: 920, onClosed: (result) => draft = result as MediumChangeDraft?);
    final close = key('close-medium-change');
    final calculate = key('calculate-medium-change');
    final incoming = key('medium-change-incoming-volume');
    expect(tester.getTopRight(key('medium-change-initial-volume')).dx,
        lessThan(tester.getTopLeft(incoming).dx));
    final top = tester.getTopLeft(close);
    await tester.tap(calculate);
    await tester.pumpAndSettle();
    expect(key('medium-change-error').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(close), top);
    await tap(tester, 'medium-only-replacement');
    await tester.enterText(incoming, '10');
    await tester.enterText(key('medium-change-medium'), 'Test');
    await escape(tester);
    expect(find.text('추가·교체 계산 입력을 버릴까요?'), findsOneWidget);
    await tester.tap(find.text('계속 계산'));
    await tester.pumpAndSettle();
    await tester.tap(calculate);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(key('apply-medium-change')).onPressed,
        isNull);
    await tap(tester, 'confirm-medium-change');
    await tester.tap(key('apply-medium-change'));
    await tester.pumpAndSettle();
    expect(draft?.finalMedium, 'Test');
    expect(find.byType(MediumChangeSheet), findsNothing);
  });

  testWidgets('reference columns save selections and protect them on Esc',
      (tester) async {
    PlateAnalysisReferenceSelection? saved;
    await open(
        tester,
        AnalysisReferenceSheet(
          desktop: true,
          plate: referencePlate(),
          groupId: 'a',
          groupLabel: 'A',
          resultUnit: 'OD450',
          onSave: (selection) async {
            saved = selection;
            return true;
          },
        ),
        width: 840);
    await tap(tester, 'automatic-references');
    expect(tester.getTopRight(key('reference-blank-A1')).dx,
        lessThan(tester.getTopLeft(key('reference-control-B1')).dx));
    await tap(tester, 'reference-blank-A1');
    await tap(tester, 'reference-control-B1');
    await escape(tester);
    expect(find.text('기준 변경을 버릴까요?'), findsOneWidget);
    await tester.tap(find.text('계속 편집'));
    await tester.pumpAndSettle();
    await tester.tap(key('save-analysis-references'));
    await tester.pumpAndSettle();
    expect(saved?.blankWellLabels, ['A1']);
    expect(saved?.controlWellLabels, ['B1']);
    expect(find.byType(AnalysisReferenceSheet), findsNothing);
  });

  testWidgets('shrinking the window retains the draft and reachable controls',
      (tester) async {
    await open(tester,
        MediumChangeSheet(desktop: true, wells: [referencePlate().wells.first]),
        width: 920);
    final incoming = key('medium-change-incoming-volume');
    await tester.enterText(incoming, '10');
    tester.view.physicalSize = const Size(480, 360);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(incoming).controller!.text, '10');
    await tap(tester, 'calculate-medium-change');
    expect(key('medium-change-error').hitTestable(), findsOneWidget);
    await tap(tester, 'close-medium-change');
    await tester.tap(find.text('입력 버리고 닫기'));
    await tester.pumpAndSettle();
    expect(find.byType(MediumChangeSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
