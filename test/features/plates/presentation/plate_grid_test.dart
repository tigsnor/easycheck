import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/presentation/widgets/plate_grid.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Plate sample() {
    final base = Plate(id: 'p', experimentId: 'e', name: 'Assay');
    return base.copyWith(wells: [
      base.wells[0].copyWith(
          role: WellRole.treatment,
          resultValue: 0,
          resultUnit: 'OD450',
          concentrationValue: 1000),
      base.wells[1].copyWith(role: WellRole.vehicleControl),
      base.wells[2].copyWith(
          role: WellRole.treatment,
          excluded: true,
          resultValue: 0.123456789,
          resultUnit: 'OD450'),
      base.wells[3].copyWith(role: WellRole.blank, excluded: true),
      ...base.wells.skip(4),
    ]);
  }

  Future<void> showGrid(WidgetTester tester,
      {Plate? plate,
      double textScale = 1,
      double? cellSize = 48,
      Set<WellPosition> selection = const {},
      ValueChanged<WellPosition>? onSelect,
      ValueChanged<WellPosition>? onRangeSelect}) async {
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
          body: SingleChildScrollView(
              child: PlateGrid(
        plate: plate ?? sample(),
        selectedPositions: selection,
        requestedCellSize: cellSize,
        onZoomOut: null,
        onFit: () {},
        onZoomIn: () {},
        onSelected: onSelect ?? (_) {},
        onRangeSelected: onRangeSelect ?? (_) {},
        onRectangleSelected: (_, __) {},
        onRowSelected: (_) {},
        onColumnSelected: (_) {},
      ))),
    )));
    await tester.pumpAndSettle();
  }

  testWidgets('narrow cells never truncate a negative result or exponent',
      (tester) async {
    final base = sample();
    final plate = base.copyWith(wells: [
      base.wells[0].copyWith(resultValue: -0.00284),
      ...base.wells.skip(1),
    ]);
    for (final (size, text) in [(48.0, '●'), (64.0, '-0.00284')]) {
      await showGrid(tester, plate: plate, cellSize: size);
      await tester.tap(find.byKey(const ValueKey('plate-results-view')));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('well-A1')),
              matching: find.text(text)),
          findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'A1 well.*-0\.00284 OD450')),
          findsOneWidget);
    }
  });

  testWidgets(
      'compact selection preserves measured, pending and excluded marks',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await showGrid(tester, cellSize: null, selection: {
      for (var i = 1; i <= 5; i++) WellPosition.fromLabel('A$i'),
    });
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();
    for (final (label, marker) in [
      ('A1', '●'),
      ('A2', '—'),
      ('A3', '×'),
      ('A4', '×'),
      ('A6', '·'),
    ]) {
      expect(
          find.descendant(
              of: find.byKey(ValueKey('well-$label')),
              matching: find.text(marker)),
          findsOneWidget);
    }
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('A5 well.*빈 well')), findsOneWidget);
  });

  testWidgets('short progress label retains zero and missing counts on phones',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    await showGrid(tester, cellSize: null);
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();
    expect(find.text('입력 1/2 · 남은 칸 1'), findsOneWidget);
    expect(find.text('분석 제외 2개 · 미사용 92개'), findsOneWidget);
  });

  testWidgets(
      'distinguishes zero results, missing planned wells and exclusions',
      (tester) async {
    await showGrid(tester);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('well-A1')),
            matching: find.text('—')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();
    expect(find.text('입력 대상 2개 중 1개 완료 · 1개 남음'), findsOneWidget);
    expect(find.text('결과 단위: OD450'), findsOneWidget);
    for (final entry in {
      'A1': '0',
      'A2': '미입력',
      'A3': '0.1235',
      'A4': '제외',
      'A5': '빈 well'
    }.entries) {
      expect(
          find.descendant(
              of: find.byKey(ValueKey('well-${entry.key}')),
              matching: find.text(entry.value)),
          findsOneWidget);
    }
    expect(find.text('A3 ×'), findsOneWidget);
    expect(find.text('A4 ×'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('A3 well.*0.123456789 OD450.*분석 제외')),
        findsOneWidget);
    semantics.dispose();
    await tester.tap(find.byKey(const ValueKey('plate-cells-view')));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('well-A1')),
            matching: find.text('—')),
        findsOneWidget);
  });

  testWidgets('only the start of each range drag triggers selection feedback',
      (tester) async {
    await showGrid(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    final haptics = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final start = tester.getCenter(find.byKey(const ValueKey('well-A1')));
    await tester.tapAt(start);
    await tester.dragFrom(start, const Offset(40, 0));
    expect(haptics, isEmpty);
    for (var i = 1; i <= 2; i++) {
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(55, 0));
      await gesture.moveBy(const Offset(0, 55));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      expect(haptics, List.filled(i, 'HapticFeedbackType.selectionClick'));
    }
  });

  testWidgets('allows screen readers to select a well and start a range',
      (tester) async {
    final semantics = tester.ensureSemantics();
    WellPosition? selected;
    WellPosition? rangeStart;
    await showGrid(tester,
        onSelect: (p) => selected = p, onRangeSelect: (p) => rangeStart = p);
    final node =
        tester.getSemantics(find.bySemanticsLabel(RegExp('A1 well.*')));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
        node.getSemanticsData().hasAction(SemanticsAction.longPress), isTrue);
    for (final action in [SemanticsAction.tap, SemanticsAction.longPress]) {
      tester.binding.performSemanticsAction(SemanticsActionEvent(
          type: action, nodeId: node.id, viewId: tester.view.viewId));
    }
    expect(selected, const WellPosition(rowIndex: 0, columnIndex: 0));
    expect(rangeStart, const WellPosition(rowIndex: 0, columnIndex: 0));
    semantics.dispose();
  });

  testWidgets(
      'keeps readable touch targets and coordinates on a small screen with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    WellPosition? selected;
    await showGrid(tester, textScale: 1.6, onSelect: (p) => selected = p);
    final a1 = find.byKey(const ValueKey('well-A1'));
    expect(tester.getSize(a1).width, greaterThanOrEqualTo(48));
    await tester.tap(a1);
    expect(selected, const WellPosition(rowIndex: 0, columnIndex: 0));
    await tester.tap(find.byKey(const ValueKey('plate-results-view')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(a1);
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(a1).dx;
    await tester.dragFrom(tester.getCenter(a1), const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(a1).dx, lessThan(before));
    expect(tester.takeException(), isNull);
  });
}
