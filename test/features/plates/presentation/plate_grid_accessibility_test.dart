import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/application/plate_editor_controller.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:easycheck/features/plates/presentation/widgets/plate_grid.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

class _PlateStore extends Fake implements PlateRepository {
  @override
  Future<Plate> loadPlate(String experimentId) async {
    final base = Plate(id: 'p', experimentId: experimentId, name: 'Plate');
    return base.copyWith(wells: [
      base.wells.first.copyWith(resultValue: 0.5, note: 'memo'),
      ...base.wells.skip(1),
    ]);
  }
}

void main() {
  testWidgets(
      'short desktop retains wells below the round toolbar at 200% text',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(812, 500);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view).copyWith(
          textScaler: const TextScaler.linear(2),
        ),
        child: PlateEditorScreen(
          repository: _PlateStore(),
          experimentId: 'e',
          initialResultsView: true,
          exitGuard: WorkspaceExitGuard(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-round')), findsOneWidget);
    final target = find.byKey(const ValueKey('well-H12'));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.getSize(target).width, greaterThanOrEqualTo(24));
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<PlateEditorController> open(
    WidgetTester tester, {
    bool desktop = false,
    bool locked = false,
    Size size = const Size(375, 812),
    double scale = 1,
    double? gridWidth,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final controller = PlateEditorController();
    addTearDown(controller.dispose);
    final base = Plate(id: 'p', experimentId: 'e', name: 'Plate');
    final plate = base.copyWith(wells: [
      base.wells.first.copyWith(note: 'memo'),
      ...base.wells.skip(1),
    ]);
    final grid = ListenableBuilder(
      listenable: controller,
      builder: (context, _) => PlateGrid(
        desktop: desktop,
        selectionLocked: locked,
        plate: plate,
        selectedPositions: controller.selectedPositions,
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
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: Scaffold(
          body: desktop
              ? SizedBox(width: gridWidth, child: grid)
              : SingleChildScrollView(child: grid),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('phone zoom keeps the selected corner and its headers in view',
      (tester) async {
    final controller = await open(tester, scale: 1.6);
    await tester.tap(key('well-H12'));
    await tester.pumpAndSettle();
    await tester.tap(key('plate-zoom-in-button'));
    await tester.pumpAndSettle();
    expect(controller.selectedPositions, {WellPosition.fromLabel('H12')});
    expect(key('well-H12').hitTestable(), findsOneWidget);
    expect(key('column-header-12').hitTestable(), findsOneWidget);
    expect(key('row-header-H').hitTestable(), findsOneWidget);
    final coordinate = find.descendant(
        of: key('well-H12'), matching: find.textContaining('H12'));
    final text =
        find.descendant(of: coordinate, matching: find.byType(RichText));
    expect(
        tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
    expect(find.descendant(of: key('well-H12'), matching: find.text('✓ H12')),
        findsOneWidget);
  });

  testWidgets('phone zoom out returns from the first step to the full plate',
      (tester) async {
    final controller = await open(tester);
    await tester.tap(key('plate-zoom-in-button'));
    await tester.pumpAndSettle();
    expect(controller.requestedCellSize, isNotNull);
    await tester.tap(key('plate-zoom-out-button'));
    await tester.pumpAndSettle();
    expect(controller.requestedCellSize, isNull);
    expect(key('well-H12').hitTestable(), findsOneWidget);
  });

  testWidgets('locked wells expose their data without selection actions',
      (tester) async {
    await open(tester, desktop: true, locked: true);
    final node =
        tester.getSemantics(find.bySemanticsLabel(RegExp('A1 well.*')));
    final data = node.getSemanticsData();
    expect(data.label, contains('메모 있음'));
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    expect(data.hasAction(SemanticsAction.longPress), isFalse);
    expect(data.hint, isEmpty);
  });

  for (final (size, gridWidth) in [
    (const Size(812, 375), 478.0),
    (const Size(320, 720), 304.0),
  ]) {
    testWidgets('desktop grid controls fit a ${gridWidth}px panel at 200% text',
        (tester) async {
      await open(tester,
          desktop: true, size: size, gridWidth: gridWidth, scale: 2);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(key('plate-results-view')).height,
          greaterThanOrEqualTo(32));
      await tester.tap(key('plate-results-view'));
      await tester.pumpAndSettle();
      expect(key('plate-zoom-in-button').hitTestable(), findsOneWidget);
      expect(key('well-H12').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
