import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/application/plate_editor_controller.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/widgets/plate_grid.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder well(String name) => key('well-$name');

  Future<PlateEditorController> showGrid(
    WidgetTester tester, {
    Size size = const Size(700, 500),
    VoidCallback? onEnter,
    VoidCallback? onPaste,
    ValueNotifier<bool>? locked,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = PlateEditorController(initialView: PlateView.results);
    addTearDown(controller.dispose);
    final base = Plate(id: 'p', experimentId: 'e', name: 'Assay');
    final plate = base.copyWith(wells: [
      base.wells.first.copyWith(resultValue: 0.123456789, resultUnit: 'OD450'),
      ...base.wells.skip(1)
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      builder: (_, child) => GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child,
      ),
      home: Scaffold(
        body: AnimatedBuilder(
          animation: Listenable.merge([controller, locked]),
          builder: (_, __) => PlateGrid(
            desktop: true,
            plate: plate,
            selectionLocked: locked?.value ?? false,
            selectedPositions: controller.selectedPositions,
            view: controller.view,
            onViewChanged: controller.setView,
            onEnter: onEnter,
            onPaste: onPaste,
            requestedCellSize: controller.requestedCellSize,
            onZoomOut: controller.canZoomOut ? controller.zoomOut : null,
            onZoomIn: controller.canZoomIn ? controller.zoomIn : null,
            onFit: controller.requestedCellSize == null
                ? null
                : controller.fitToScreen,
            onSelected: controller.selectWell,
            onRangeSelected: controller.selectRangeTo,
            onRectangleSelected: controller.selectRectangle,
            onRowSelected: (r) => controller.selectRow(r, 12),
            onColumnSelected: (c) => controller.selectColumn(c, 8),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> drag(WidgetTester tester, String start, String end) async {
    final gesture = await tester.startGesture(tester.getCenter(well(start)),
        kind: PointerDeviceKind.mouse);
    await gesture.moveTo(tester.getCenter(well(end)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  void expectSquareGrid(WidgetTester tester) {
    final size = tester.getSize(well('A1'));
    expect(size.width, greaterThan(0));
    expect(size.width, closeTo(size.height, .001));
    expect(tester.getSize(well('H12')), size);
    final area = tester.getRect(key('plate-grid-area'));
    final table = tester
        .getRect(key('row-header-A'))
        .expandToInclude(tester.getRect(key('column-header-1')))
        .expandToInclude(tester.getRect(key('plate-horizontal-scroll')));
    expect(table.center.dx, closeTo(area.center.dx, .001));
    expect(table.center.dy, closeTo(area.center.dy, .001));
    expect(table.width, lessThanOrEqualTo(area.width + .001));
    expect(table.height, lessThanOrEqualTo(area.height + .001));
    expect([table.width - area.width, table.height - area.height],
        contains(closeTo(0, .001)));
  }

  testWidgets('wells stay square and centered at fit and zoom on desktop',
      (tester) async {
    final controller = await showGrid(tester);
    for (final size in [
      const Size(532, 360),
      const Size(1100, 450),
      const Size(1280, 250),
      const Size(532, 860),
      const Size(1000, 760)
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpAndSettle();
      expectSquareGrid(tester);
      expect(well('A1').hitTestable(), findsOneWidget);
      expect(well('H12').hitTestable(), findsOneWidget);
      final before = tester.getSize(well('A1'));
      expect(
          find.descendant(
              of: well('A1'),
              matching: find.text(before.width < 39 ? '●' : '0.1235')),
          findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp(r'A1 well.*0\.12345')), findsOneWidget);
      await tester.tap(key('plate-zoom-in-button'));
      await tester.pumpAndSettle();
      expectSquareGrid(tester);
      final zoomed = tester.getSize(well('A1'));
      expect(zoomed.width, greaterThan(before.width));
      expect(zoomed.height, greaterThan(before.height));
      await tester.tap(key('plate-zoom-out-button'));
      await tester.pumpAndSettle();
      expect(controller.requestedCellSize, isNull);
      expect(tester.getSize(well('A1')), before);
      expect(well('H12').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'resizing while zoomed keeps the selected well and headers aligned',
      (tester) async {
    final controller = await showGrid(tester, size: const Size(1200, 460));
    await drag(tester, 'F9', 'H12');
    expect(controller.selectedPositions, hasLength(12));
    controller.zoomIn();
    await tester.pumpAndSettle();
    expect(well('H12').hitTestable(), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(532, 810));
    await tester.pumpAndSettle();
    expect(well('H12').hitTestable(), findsOneWidget);
    expect(tester.getCenter(well('H12')).dx,
        closeTo(tester.getCenter(key('column-header-12')).dx, .01));
    expect(tester.getCenter(well('H12')).dy,
        closeTo(tester.getCenter(key('row-header-H')).dy, .01));
    await drag(tester, 'H12', 'E10');
    expect(controller.selectedPosition, WellPosition.fromLabel('E10'));
    expect(controller.selectedPositions, hasLength(12));
  });

  testWidgets(
      'immediate primary drag, Shift-click and Shift-arrows share an anchor',
      (tester) async {
    var pasted = false;
    var entered = false;
    final controller = await showGrid(tester,
        onEnter: () => entered = true, onPaste: () => pasted = true);
    await drag(tester, 'A1', 'B3');
    expect(controller.selectedPositions, hasLength(6));
    expect(controller.selectedPosition, WellPosition.fromLabel('B3'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(well('C2'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(controller.selectedPosition, WellPosition.fromLabel('C2'));
    expect(controller.selectedPositions, hasLength(6));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, hasLength(9));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, {WellPosition.fromLabel('B3')});
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.tap(key('plate-cells-view'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(key('plate-results-view'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(entered && pasted, isTrue);
    await drag(tester, 'H12', 'A1');
    expect(controller.selectedPositions, hasLength(96));
    await tester.tap(well('C4'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, {WellPosition.fromLabel('C4')});
    expect(controller.canRestoreSelection, isTrue);
  });

  testWidgets('locked drafts protect wells, headers, views and shortcuts',
      (tester) async {
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    final controller =
        await showGrid(tester, locked: locked, onEnter: () => fail('locked'));
    await tester.tap(well('B2'), kind: PointerDeviceKind.mouse);
    locked.value = true;
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.tap(key('column-header-2'));
    await tester.tap(key('row-header-A'));
    await tester.tap(key('plate-cells-view'));
    await drag(tester, 'A1', 'D6');
    expect(controller.selectedPositions, {WellPosition.fromLabel('B2')});
    expect(controller.view, PlateView.results);
    locked.value = false;
    await tester.pumpAndSettle();
    await tester.tap(key('plate-cells-view'));
    await tester.pumpAndSettle();
    expect(controller.view, PlateView.cells);
    await tester.tap(find.text('조건 범례'));
    await tester.pumpAndSettle();
    expect(find.text('지정된 세포 조건이 없습니다.'), findsOneWidget);
  });

  testWidgets(
      'touch still scrolls until long press and arrows reveal zoomed wells',
      (tester) async {
    final controller = await showGrid(tester);
    await tester.drag(well('A1'), const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, isEmpty);
    final touch = await tester.startGesture(tester.getCenter(well('C4')));
    await tester.pump(const Duration(milliseconds: 600));
    await touch.moveTo(tester.getCenter(well('A1')));
    await touch.up();
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, hasLength(12));
    controller.zoomIn();
    await tester.pumpAndSettle();
    await tester.tap(well('A1'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(controller.selectedPosition, WellPosition.fromLabel('H12'));
    expect(well('H12').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(well('H12')).dx,
        closeTo(tester.getTopLeft(key('column-header-12')).dx, .01));
    expect(tester.getTopLeft(well('H12')).dy,
        closeTo(tester.getTopLeft(key('row-header-H')).dy, .01));
  });
}
