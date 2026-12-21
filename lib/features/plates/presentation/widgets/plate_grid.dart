import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../shared/presentation/workspace_motion.dart';
import '../../../../shared/models/well_position.dart';
import '../../../../shared/presentation/observation_editor.dart'
    show observationMarkerColor;
import '../../../../shared/presentation/readable_foreground.dart';
import '../../../../shared/presentation/workspace_dialog.dart';
import '../../../../shared/presentation/workspace_layout.dart';
import '../../../../shared/presentation/workspace_form.dart';
import '../../domain/assay_condition.dart';
import '../../domain/cell_condition.dart';
import '../condition_colors.dart';
import '../../application/plate_editor_controller.dart';
import '../../domain/plate.dart';
import '../../domain/well.dart';
import '../../domain/well_group.dart';

/// View-only condition/result presentation; switching views never changes data.
class PlateGrid extends StatefulWidget {
  const PlateGrid({
    required this.plate,
    required this.selectedPositions,
    required this.requestedCellSize,
    required this.onZoomOut,
    required this.onFit,
    required this.onZoomIn,
    required this.onSelected,
    required this.onRangeSelected,
    required this.onRectangleSelected,
    this.initialResultsView = false,
    this.missingResultAction,
    this.analysisWarningAction,
    this.roundControls,
    this.doseGridAction,
    this.desktop = false,
    this.selectionLocked = false,
    this.onEnter,
    this.onPaste,
    this.view,
    this.onViewChanged,
    required this.onRowSelected,
    required this.onColumnSelected,
    super.key,
  });

  final Plate plate;
  final Set<WellPosition> selectedPositions;
  final double? requestedCellSize;
  final VoidCallback? onZoomOut;
  final VoidCallback? onFit;
  final VoidCallback? onZoomIn;
  final ValueChanged<WellPosition> onSelected;
  final ValueChanged<WellPosition> onRangeSelected;
  final void Function(WellPosition start, WellPosition end) onRectangleSelected;
  final bool initialResultsView;
  final Widget? missingResultAction;
  final Widget? analysisWarningAction;
  final Widget? roundControls;
  final Widget? doseGridAction;

  /// Uses a bounded workspace and keeps the grid and header controls visible.
  final bool desktop;
  final bool selectionLocked;
  final VoidCallback? onEnter;
  final VoidCallback? onPaste;
  final PlateView? view;
  final ValueChanged<PlateView>? onViewChanged;
  final ValueChanged<int> onRowSelected;
  final ValueChanged<int> onColumnSelected;

  @override
  State<PlateGrid> createState() => _PlateGridState();
}

class _PlateGridState extends State<PlateGrid> {
  static const _defaultSpacing = 6.0;
  late PlateView _view;
  PlateView get _currentView => widget.view ?? _view;
  bool get _showResults => _currentView == PlateView.results;
  bool get _showCells => _currentView == PlateView.cells;
  Iterable<CellCondition> get _cellConditions {
    final active =
        widget.plate.wells.map((w) => w.cellCondition).nonNulls.toSet();
    return widget.plate.cellOrder.where(active.contains);
  }

  Iterable<AssayCondition> get _assayConditions {
    final active =
        widget.plate.wells.map((w) => w.assayCondition).nonNulls.toSet();
    return widget.plate.mediumOrder.where(active.contains);
  }

  final _gridKey = GlobalKey();
  final _viewportKey = GlobalKey();
  final _tableKey = GlobalKey();
  final _horizontalScroll = ScrollController();
  final _verticalScroll = ScrollController();
  final _scrollMetrics = ValueNotifier(0);
  final _dragPreview = ValueNotifier<({Offset target, String label})?>(null);
  final _wellKeys = <WellPosition, GlobalKey>{};
  Timer? _autoScroll;
  WellPosition? _dragStart;
  WellPosition? _dragEnd;
  Offset? _pointer;
  int? _mousePointer;
  Size? _desktopArea;
  double _cellSize = 48;
  double _spacing = _defaultSpacing;
  final _gridFocus = FocusNode(debugLabel: 'Plate wells');
  WellPosition? _anchor;
  WellPosition? _cursor;

  @override
  void initState() {
    super.initState();
    _view = widget.initialResultsView ? PlateView.results : PlateView.cells;
  }

  @override
  void dispose() {
    _stopDrag();
    _gridFocus.dispose();
    _horizontalScroll.dispose();
    _verticalScroll.dispose();
    _scrollMetrics.dispose();
    _dragPreview.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PlateGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.desktop != widget.desktop ||
        oldWidget.plate.id != widget.plate.id ||
        oldWidget.requestedCellSize != widget.requestedCellSize ||
        oldWidget.view != widget.view ||
        widget.selectionLocked) {
      _stopDrag();
    }
    if (oldWidget.plate.id != widget.plate.id ||
        !widget.selectedPositions.contains(_cursor)) {
      _anchor = _cursor = widget.selectedPositions.firstOrNull;
    }
    if (widget.requestedCellSize != oldWidget.requestedCellSize ||
        widget.desktop &&
            _cursor != null &&
            !oldWidget.selectedPositions.contains(_cursor)) {
      _revealAfterLayout();
    }
  }

  void _revealAfterLayout() {
    if (_dragStart != null || widget.requestedCellSize == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _active != null) _reveal(_active!);
    });
  }

  WellPosition? get _active => _cursor ?? widget.selectedPositions.firstOrNull;

  void _select(WellPosition position, {bool extend = false}) {
    if (widget.selectionLocked) return;
    final start = _anchor ?? _active;
    if (widget.desktop) _gridFocus.requestFocus();
    _cursor = position;
    if (extend && start != null) {
      _anchor = start;
      widget.onRectangleSelected(start, position);
    } else {
      _anchor = position;
      widget.onSelected(position);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!_gridFocus.hasPrimaryFocus ||
        widget.selectionLocked ||
        event is KeyUpEvent ||
        _dragStart != null) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keys.isAltPressed) return KeyEventResult.ignored;
    if (keys.isControlPressed || keys.isMetaPressed) {
      if (key != LogicalKeyboardKey.keyV || widget.onPaste == null) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent) widget.onPaste!();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        widget.onEnter != null &&
        _active != null) {
      if (event is KeyDownEvent) widget.onEnter!();
      return KeyEventResult.handled;
    }
    final delta = switch (key) {
      LogicalKeyboardKey.arrowLeft => (0, -1),
      LogicalKeyboardKey.arrowRight => (0, 1),
      LogicalKeyboardKey.arrowUp => (-1, 0),
      LogicalKeyboardKey.arrowDown => (1, 0),
      _ => null,
    };
    if (delta == null) return KeyEventResult.ignored;
    final from = _active;
    final position = from == null
        ? const WellPosition(rowIndex: 0, columnIndex: 0)
        : WellPosition(
            rowIndex:
                (from.rowIndex + delta.$1).clamp(0, widget.plate.rowCount - 1),
            columnIndex: (from.columnIndex + delta.$2)
                .clamp(0, widget.plate.columnCount - 1));
    _select(position, extend: keys.isShiftPressed);
    _reveal(position);
    return KeyEventResult.handled;
  }

  // Move the viewport only if the new selection would otherwise be clipped.
  void _reveal(WellPosition position) {
    void scroll(ScrollController controller, int index) {
      if (!controller.hasClients || !controller.position.hasContentDimensions) {
        return;
      }
      final axis = controller.position;
      final start = index * (_cellSize + _spacing);
      final end = start + _cellSize;
      final offset = start < axis.pixels
          ? start
          : end > axis.pixels + axis.viewportDimension
              ? end - axis.viewportDimension
              : axis.pixels;
      final target = offset.clamp(axis.minScrollExtent, axis.maxScrollExtent);
      if (target != axis.pixels) controller.jumpTo(target);
    }

    scroll(_horizontalScroll, position.columnIndex);
    scroll(_verticalScroll, position.rowIndex);
  }

  void _beginDrag(WellPosition start, Offset pointer, {int? mousePointer}) {
    if (widget.selectionLocked) return;
    _stopDrag();
    if (widget.desktop) _gridFocus.requestFocus();
    _mousePointer = mousePointer;
    final mouse = mousePointer != null;
    if (!mouse) unawaited(HapticFeedback.selectionClick());
    _anchor = _dragStart = mouse && HardwareKeyboard.instance.isShiftPressed
        ? _anchor ?? _active ?? start
        : start;
    _cursor = _dragEnd = start;
    _pointer = pointer;
    if (mouse && _dragStart == start) {
      widget.onSelected(start);
    } else {
      widget.onRectangleSelected(_dragStart!, start);
    }
    if (!mouse) _moveDrag(pointer);
  }

  void _watchEdges() {
    _autoScroll ??= Timer.periodic(
        const Duration(milliseconds: 40), (_) => _scrollAtEdge());
  }

  void _moveDrag(Offset pointer) {
    final start = _dragStart;
    final box = _gridKey.currentContext?.findRenderObject();
    if (start == null ||
        box is! RenderBox ||
        !box.hasSize ||
        box.size.isEmpty) {
      return;
    }
    _pointer = pointer;
    _watchEdges();
    final local = box.globalToLocal(pointer);
    final end = WellPosition(
      rowIndex: (local.dy ~/ (_cellSize + _spacing))
          .clamp(0, widget.plate.rowCount - 1),
      columnIndex: (local.dx ~/ (_cellSize + _spacing))
          .clamp(0, widget.plate.columnCount - 1),
    );
    if (!widget.desktop) {
      final table = _tableKey.currentContext?.findRenderObject();
      if (table is RenderBox && table.hasSize) {
        final rows = (start.rowIndex - end.rowIndex).abs() + 1;
        final columns = (start.columnIndex - end.columnIndex).abs() + 1;
        _dragPreview.value = (
          target: table.globalToLocal(pointer),
          label: start == end
              ? start.label
              : '${start.label} → ${end.label} · ${rows * columns}개',
        );
      }
    }
    if (end == _dragEnd) return;
    _cursor = _dragEnd = end;
    widget.onRectangleSelected(start, end);
  }

  void _stopDrag() {
    _dragPreview.value = null;
    _autoScroll?.cancel();
    _autoScroll = null;
    _dragStart = null;
    _dragEnd = null;
    _pointer = null;
    _mousePointer = null;
  }

  Rect? _bounds(BuildContext? context) {
    final box = context?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  void _scrollAtEdge() {
    final pointer = _pointer;
    final viewport = _bounds(_viewportKey.currentContext);
    if (pointer == null || viewport == null) return;
    final vertical = Scrollable.maybeOf(context, axis: Axis.vertical);
    final outer = _bounds(vertical?.context);
    final visible = outer == null ? viewport : viewport.intersect(outer);
    if (visible.isEmpty) return;
    double delta(double value, double min, double max) => value < min + 28
        ? -12
        : value > max - 28
            ? 12
            : 0;
    void scroll(ScrollPosition position, double offset) {
      if (offset == 0 || !position.hasContentDimensions) return;
      final target = (position.pixels + offset)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (target != position.pixels) position.jumpTo(target);
    }

    if (_horizontalScroll.hasClients) {
      scroll(_horizontalScroll.position,
          delta(pointer.dx, visible.left, visible.right));
    }
    if (_verticalScroll.hasClients &&
        _verticalScroll.position.maxScrollExtent > 0) {
      scroll(_verticalScroll.position,
          delta(pointer.dy, visible.top, visible.bottom));
    } else if (vertical != null) {
      scroll(vertical.position, delta(pointer.dy, visible.top, visible.bottom));
    }
    _moveDrag(pointer);
  }

  String? get _selectedResultUnit {
    if (!_showResults || widget.selectedPositions.length != 1) return null;
    final well = widget.plate.wellAt(widget.selectedPositions.single);
    final unit = well.resultUnit?.trim();
    if (well.resultValue == null || unit == null || unit.isEmpty) return null;
    return _resultUnits.length > 1 ? unit : null;
  }

  Set<String> get _resultUnits => widget.plate.wells
      .where((w) => w.resultValue != null)
      .map((w) => w.resultUnit?.trim().isNotEmpty == true
          ? w.resultUnit!.trim()
          : '단위 없음')
      .toSet();

  @override
  Widget build(BuildContext context) {
    final plate = widget.plate;
    if (widget.desktop) return _desktopGrid(context);
    final progress = plate.resultProgress;
    final units = _resultUnits;
    final fit = widget.requestedCellSize == null;
    final compact = MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(370);
    Widget viewChip(PlateView view, String label, IconData icon) => ChoiceChip(
          key: ValueKey('plate-${view.name}-view'),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          labelPadding: const EdgeInsets.symmetric(horizontal: 2),
          label: Text(label),
          avatar: compact || view == _currentView ? null : Icon(icon, size: 18),
          selected: view == _currentView,
          onSelected: (_) => _changeView(view),
        );
    return Card(
      child: Padding(
        padding:
            EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 8 : 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [
            viewChip(PlateView.cells, '세포', Icons.biotech_outlined),
            viewChip(PlateView.medium, '배지', Icons.science_outlined),
            viewChip(PlateView.results, '결과 입력', Icons.fact_check_outlined),
          ]),
          if (_showResults) ...[
            if (widget.roundControls case final controls?) controls,
            const SizedBox(height: 6),
            Text(
                compact
                    ? '입력 ${progress.entered}/${progress.target} · 남은 칸 ${progress.target - progress.entered}'
                    : '입력 대상 ${progress.target}개 중 ${progress.entered}개 완료 · ${progress.target - progress.entered}개 남음',
                key: const ValueKey('plate-results-progress'),
                style: compact ? Theme.of(context).textTheme.bodySmall : null),
            if (widget.analysisWarningAction case final action?) action,
            if (widget.missingResultAction case final action?) action,
          ],
          Row(children: [
            Expanded(
                child: Text(
              fit ? 'Plate 전체 보기' : 'Plate 작업 보기',
              key: const ValueKey('plate-zoom-label'),
              style: Theme.of(context).textTheme.labelLarge,
            )),
            ..._zoomButtons(),
          ]),
          Padding(
              padding: EdgeInsets.only(bottom: compact ? 0 : 8),
              child: Row(children: [
                Expanded(
                    child: Text(
                        fit
                            ? (compact ? '길게 눌러 끌기' : '길게 누르고 끌어 범위 선택')
                            : '길게 누르고 끌어 범위 선택\n밀어서 이동',
                        key: const ValueKey('plate-interaction-hint'),
                        style: Theme.of(context).textTheme.bodySmall)),
                TextButton.icon(
                    key: const ValueKey('plate-coordinate-action'),
                    onPressed: _goToCoordinate,
                    label: const Text('좌표 이동'),
                    icon: const Icon(Icons.my_location_outlined, size: 18)),
              ])),
          LayoutBuilder(builder: _table),
          if (_currentView == PlateView.medium && widget.doseGridAction != null)
            Row(children: [
              widget.doseGridAction!,
              Expanded(
                  child: Text(
                      widget.selectedPositions.isEmpty
                          ? '전체 ${plate.wells.length}칸'
                          : '선택 ${widget.selectedPositions.length}칸',
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.labelMedium)),
            ]),
          if (_showResults) ...[
            const SizedBox(height: 8),
            Text('분석 제외 ${progress.excluded}개 · 미사용 ${progress.unused}개',
                style: Theme.of(context).textTheme.bodySmall),
            if (fit)
              DefaultTextStyle(
                style: Theme.of(context).textTheme.bodySmall!,
                child: const Wrap(spacing: 8, children: [
                  Text('● 입력됨'),
                  Text('— 미입력'),
                  Text('× 제외'),
                  Text('· 미사용'),
                ]),
              ),
            if (units.isNotEmpty)
              Text(
                  "${units.length > 1 ? '단위 혼합' : '결과 단위'}: ${units.join(' · ')}"),
            Text(
                _selectedResultUnit == null
                    ? '반올림 표시 · 탭하여 원값 확인'
                    : '반올림 표시 · 밑줄은 같은 단위',
                style: Theme.of(context).textTheme.bodySmall),
          ],
          if (widget.plate.wells.any((w) => w.hasMemo)) _memoLegend(),
          if (!_showResults) _conditionLegend(),
        ]),
      ),
    );
  }

  Widget _memoLegend() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.circle, color: observationMarkerColor, size: 9),
        const SizedBox(width: 5),
        Text('메모 ${widget.plate.wells.where((w) => w.hasMemo).length}칸',
            style: Theme.of(context).textTheme.bodySmall),
      ]));

  List<Widget> _zoomButtons() => [
        IconButton(
            key: const ValueKey('plate-zoom-out-button'),
            tooltip: 'Plate 축소',
            onPressed:
                widget.requestedCellSize == PlateEditorController.firstZoomSize
                    ? widget.onFit
                    : widget.onZoomOut,
            icon: const Icon(Icons.remove_circle_outline)),
        IconButton(
            key: const ValueKey('plate-fit-button'),
            tooltip: 'Plate 전체 보기',
            onPressed: widget.onFit,
            icon: const Icon(Icons.fit_screen_outlined)),
        IconButton(
            key: const ValueKey('plate-zoom-in-button'),
            tooltip: 'Plate 확대',
            onPressed: widget.onZoomIn,
            icon: const Icon(Icons.add_circle_outline)),
      ];

  List<Widget> _resultLegend(ThemeData theme) {
    final colors = theme.colorScheme;
    return [
      for (final (label, color) in [
        ('입력 완료', _WellCell.resultColor),
        ('미입력', Colors.white),
        ('미사용', colors.surfaceContainer),
        ('제외', _WellCell.excludedColor),
        ('선택', colors.primary),
      ])
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: 12,
            width: 12,
            decoration: BoxDecoration(
              color: color,
              border: Border.all(
                  color: color == Colors.white
                      ? colors.outline
                      : colors.outlineVariant),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 5),
          Text(label, style: theme.textTheme.bodySmall),
        ]),
    ];
  }

  Widget _desktopGrid(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fit = widget.requestedCellSize == null;
    final narrow = WorkspaceLayout.stacked(context);
    final units = _resultUnits;
    final unitLabel = units.length > 1 ? '단위 혼합' : units.firstOrNull;
    return Card(
      child: Padding(
        padding: narrow
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Row(children: [
                          for (final view in PlateView.values)
                            Semantics(
                              selected: view == _currentView,
                              child: TextButton(
                                key: ValueKey('plate-${view.name}-view'),
                                onPressed: widget.selectionLocked
                                    ? null
                                    : () => _changeView(view),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 32),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7)),
                                  backgroundColor: view == _currentView
                                      ? Colors.white
                                      : null,
                                  foregroundColor: view == _currentView
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                child: Text(switch (view) {
                                  PlateView.cells => '세포',
                                  PlateView.medium => '배지',
                                  PlateView.results => '결과 입력',
                                }),
                              ),
                            ),
                        ]),
                      ),
                    )),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!narrow)
                    Flexible(
                        child: Text(
                      fit
                          ? '전체 보기'
                          : '${(PlateEditorController.desktopZoomFactor(widget.requestedCellSize) * 100).round()}%',
                      key: const ValueKey('plate-zoom-label'),
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    )),
                  IconButton(
                      key: const ValueKey('plate-coordinate-action'),
                      tooltip: '좌표로 이동',
                      onPressed:
                          widget.selectionLocked ? null : _goToCoordinate,
                      icon: const Icon(Icons.my_location_outlined)),
                  ..._zoomButtons(),
                ]),
              ]),
          if (_showResults && widget.roundControls != null)
            widget.roundControls!,
          Divider(height: narrow ? 6 : 16),
          Expanded(
            child: Focus(
              focusNode: _gridFocus,
              onKeyEvent: _handleKey,
              child: LayoutBuilder(builder: _table),
            ),
          ),
          Divider(height: narrow ? 6 : 14),
          Row(children: [
            if (widget.plate.wells.any((w) => w.hasMemo))
              Flexible(
                  child:
                      FittedBox(fit: BoxFit.scaleDown, child: _memoLegend())),
            if (_showResults) ...[
              if (narrow)
                TextButton.icon(
                  icon: const Icon(Icons.palette_outlined, size: 16),
                  label: const Text('결과 범례'),
                  onPressed: () => showWorkspaceDialog<void>(
                    context: context,
                    title: '결과 범례',
                    expand: false,
                    maxWidth: 420,
                    builder: (_) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 12,
                          children: [
                            ..._resultLegend(theme),
                            if (units.isNotEmpty)
                              Text("결과 단위 · ${units.join(' · ')}"),
                            const Text(
                                '칸을 선택하면 원값과 단위를 확인할 수 있습니다. 단위가 섞여 있으면 같은 단위에 밑줄이 표시됩니다.'),
                          ]),
                    ),
                  ),
                )
              else
                Expanded(
                    flex: 3,
                    child: SizedBox(
                        height: 36,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                                spacing: 14, children: _resultLegend(theme))))),
              Expanded(
                flex: 2,
                child: Tooltip(
                  message:
                      "칸을 선택하면 원값과 단위를 볼 수 있습니다. 단위가 섞이면 같은 단위에 밑줄을 표시합니다.\n${units.join(' · ')}",
                  child: Text(
                    unitLabel == null
                        ? '${widget.plate.rowCount} × ${widget.plate.columnCount}'
                        : units.length > 1
                            ? '단위 혼합 · 반올림 표시'
                            : '반올림 표시 · $unitLabel',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: units.length > 1 ? FontWeight.w700 : null),
                  ),
                ),
              ),
            ] else ...[
              Expanded(
                child: Text(
                  '드래그로 범위 선택   ·   Shift + 클릭   ·   방향키 이동',
                  key: const ValueKey('plate-interaction-hint'),
                  style: theme.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_currentView == PlateView.medium &&
                  widget.doseGridAction != null)
                widget.doseGridAction!,
              TextButton.icon(
                icon: const Icon(Icons.palette_outlined, size: 16),
                label: const Text('조건 범례'),
                onPressed: () => showWorkspaceDialog<void>(
                  context: context,
                  title: '조건 범례',
                  maxWidth: 640,
                  expand: false,
                  builder: (_) => SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: _conditionLegend(),
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  Widget _table(BuildContext context, BoxConstraints constraints) {
    final plate = widget.plate;
    final columns = plate.columnCount + 1;
    final fit = widget.requestedCellSize == null;
    final double header;
    if (widget.desktop) {
      // Resizing can switch the scrollable axis when zoomed.
      if (_desktopArea != constraints.biggest) {
        _desktopArea = constraints.biggest;
        _revealAfterLayout();
      }
      // A single pitch keeps wells square. Reserve one gap before each well
      // and tighten the gaps on short screens before shrinking the content.
      header = math.min(26.0, constraints.biggest.shortestSide * .15);
      final pitch = math.min(
        (constraints.maxWidth - header) / plate.columnCount,
        (constraints.maxHeight - header) / plate.rowCount,
      );
      _spacing = math.min(_defaultSpacing, pitch / 10);
      _cellSize = (pitch - _spacing) *
          PlateEditorController.desktopZoomFactor(widget.requestedCellSize);
    } else {
      _spacing = fit
          ? math.min(_defaultSpacing, constraints.maxWidth / columns * .18)
          : _defaultSpacing;
      final fitSize =
          (constraints.maxWidth - _spacing * (columns - 1)) / columns;
      final scale =
          (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 2.0);
      header = fit
          ? fitSize.clamp(8.0, double.infinity)
          : widget.requestedCellSize! * scale;
      _cellSize = header;
    }
    final width =
        _cellSize * plate.columnCount + _spacing * (plate.columnCount - 1);
    final height = _cellSize * plate.rowCount + _spacing * (plate.rowCount - 1);
    final double viewportHeight;
    if (widget.desktop) {
      viewportHeight =
          math.min(height, constraints.maxHeight - header - _spacing);
    } else {
      final mediaHeight = MediaQuery.sizeOf(context).height;
      final screenHeight = mediaHeight > 0
          ? mediaHeight
          : View.of(context).physicalSize.height /
              View.of(context).devicePixelRatio;
      viewportHeight = fit ? height : height.clamp(0.0, screenHeight * .45);
    }
    final table =
        Column(key: _tableKey, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        SizedBox(width: header + _spacing, height: header),
        Expanded(
            child: _headerStrip(
                axis: Axis.horizontal,
                controller: _horizontalScroll,
                header: header,
                extent: width,
                count: plate.columnCount,
                item: (column) => _cell(column + 1, columns, header))),
      ]),
      SizedBox(height: _spacing),
      SizedBox(
          height: viewportHeight,
          child: Row(children: [
            _headerStrip(
                axis: Axis.vertical,
                controller: _verticalScroll,
                header: header,
                extent: height,
                count: plate.rowCount,
                item: (row) => _cell((row + 1) * columns, columns, header)),
            SizedBox(width: _spacing),
            Expanded(
                child: _scrollableWells(
                    width: width,
                    height: height,
                    viewportHeight: viewportHeight,
                    fit: fit)),
          ])),
    ]);
    if (!widget.desktop) {
      return Stack(children: [
        table,
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ValueListenableBuilder(
                valueListenable: _dragPreview,
                builder: (context, preview, _) {
                  if (preview == null) return const SizedBox.shrink();
                  final theme = Theme.of(context);
                  return CustomSingleChildLayout(
                    delegate: _DragLabelLayout(preview.target),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Material(
                        color: theme.colorScheme.inverseSurface,
                        elevation: 4,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Text(preview.label,
                              key: const ValueKey('plate-drag-preview'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.onInverseSurface,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ]);
    }
    // Center the header strips and wells together. At higher zoom levels each
    // axis scrolls only when it has outgrown the available viewport.
    return Center(
      key: const ValueKey('plate-grid-area'),
      child: SizedBox(width: header + _spacing + width, child: table),
    );
  }

  Widget _headerStrip({
    required Axis axis,
    required ScrollController controller,
    required double header,
    required double extent,
    required int count,
    required Widget Function(int) item,
  }) {
    final horizontal = axis == Axis.horizontal;
    return SizedBox(
        width: horizontal ? null : header,
        height: horizontal ? header : null,
        child: AnimatedBuilder(
            animation: Listenable.merge([controller, _scrollMetrics]),
            child: Flex(direction: axis, children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0)
                  SizedBox(
                      width: horizontal ? _spacing : 0,
                      height: horizontal ? 0 : _spacing),
                SizedBox(
                    width: horizontal ? _cellSize : header,
                    height: horizontal ? header : _cellSize,
                    child: item(i)),
              ]
            ]),
            builder: (context, child) {
              final offset = controller.hasClients ? controller.offset : 0.0;
              return ClipRect(
                  child: Stack(children: [
                Positioned(
                    left: horizontal ? -offset : 0,
                    top: horizontal ? 0 : -offset,
                    width: horizontal ? extent : header,
                    height: horizontal ? header : extent,
                    child: child!),
              ]));
            }));
  }

  Widget _scrollableWells(
      {required double width,
      required double height,
      required double viewportHeight,
      required bool fit}) {
    final columns = widget.plate.columnCount;
    final selectedUnit = _selectedResultUnit;
    final grid = SizedBox(
        key: _gridKey,
        width: width,
        height: height,
        child: GridView.builder(
            key: const ValueKey('plate-grid'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: widget.plate.rowCount * columns,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: _cellSize,
                mainAxisSpacing: _spacing,
                crossAxisSpacing: _spacing),
            itemBuilder: (context, index) => _cell(
                (index ~/ columns + 1) * (columns + 1) + index % columns + 1,
                columns + 1,
                _cellSize,
                selectedUnit: selectedUnit)));
    final vertical = SizedBox(
        width: width,
        height: viewportHeight,
        child: SingleChildScrollView(
            key: const ValueKey('plate-vertical-scroll'),
            controller: _verticalScroll,
            physics: fit ? const NeverScrollableScrollPhysics() : null,
            child: grid));
    return NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          // Layout clamps offsets when fitting, zooming or rotating. Those
          // corrections do not notify the scroll controller's listeners.
          _scrollMetrics.value++;
          return false;
        },
        child: Listener(
            onPointerMove: (event) {
              if (event.pointer == _mousePointer) _moveDrag(event.position);
            },
            onPointerCancel: (_) => _stopDrag(),
            onPointerUp: (_) => _stopDrag(),
            child: SizedBox(
                key: _viewportKey,
                child: Scrollbar(
                    controller: _horizontalScroll,
                    notificationPredicate: (notification) =>
                        notification.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                        key: const ValueKey('plate-horizontal-scroll'),
                        controller: _horizontalScroll,
                        scrollDirection: Axis.horizontal,
                        child: vertical)))));
  }

  Future<void> _goToCoordinate() async {
    _stopDrag();
    final position = await showWorkspaceForm<WellPosition>(context,
        desktop: widget.desktop,
        title: '좌표로 이동',
        builder: (_) => _CoordinateDialog(
            desktop: widget.desktop,
            rows: widget.plate.rowCount,
            columns: widget.plate.columnCount));
    if (position == null || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _select(position);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final target = _wellKeys[position]?.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target,
          duration: WorkspaceMotion.duration(
              context, const Duration(milliseconds: 200)),
          alignment: .5);
    }
    if (!mounted) return;
    // Reveal the entire table last so centering a distant well cannot scroll
    // its fixed column labels above the outer viewport.
    final table = _tableKey.currentContext;
    if (table != null && table.mounted) {
      await Scrollable.ensureVisible(table,
          duration: WorkspaceMotion.duration(
              context, const Duration(milliseconds: 200)),
          alignment: 0);
    }
  }

  void _changeView(PlateView view) {
    _stopDrag();
    // Keep the selected rectangle ready for keyboard entry after switching tabs.
    if (widget.desktop) _gridFocus.requestFocus();
    setState(() => _view = view);
    widget.onViewChanged?.call(view);
  }

  Widget _conditionLegend() {
    final entries = _showCells
        ? [
            for (final c in _cellConditions)
              (
                number: widget.plate.cellOrder.indexOf(c) + 1,
                label: c.label,
                color: ConditionColors.cell(c),
                count:
                    widget.plate.wells.where((w) => w.cellCondition == c).length
              )
          ]
        : [
            for (final c in _assayConditions)
              (
                number: widget.plate.mediumOrder.indexOf(c) + 1,
                label: c.label,
                color: ConditionColors.medium(c),
                count: widget.plate.wells
                    .where((w) => w.assayCondition == c)
                    .length
              )
          ];
    final prefix = _showCells ? 'C' : 'M';
    return ExpansionTile(
      initiallyExpanded: widget.desktop,
      key: ValueKey('plate-${_showCells ? 'cells' : 'medium'}-legend'),
      tilePadding: EdgeInsets.zero,
      title:
          Text('${_showCells ? '세포' : '배지·용매'} 조건 ${entries.length}개 · 색상 범례'),
      children: [
        const Text('같은 조건은 같은 색입니다. 색상과 조건 번호를 함께 확인하세요. —는 미지정입니다.'),
        if (entries.isEmpty)
          Text('지정된 ${_showCells ? '세포' : '배지·용매'} 조건이 없습니다.'),
        for (var i = 0; i < entries.length; i++)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    key: ValueKey('legend-$prefix${entries[i].number}-color'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                        color: entries[i].color,
                        borderRadius: BorderRadius.circular(6)),
                    child: Text(
                        '${_showCells ? '세포' : '배지'} ${entries[i].number}',
                        style: TextStyle(
                            color: readableForeground(entries[i].color),
                            fontWeight: FontWeight.w700))),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                        '$prefix${entries[i].number} · ${entries[i].label} · ${entries[i].count}개 well')),
              ])),
        const Text('실험군·처리 농도는 well 상세와 요약에서 확인하세요.'),
        Text(_showCells
            ? '세포 종류·농도·단위로 구분합니다. 배지 색상과 실험군 색상은 별도입니다.'
            : '배지/버퍼·용매·최종 비율로 구분합니다. 미지정과 용매 없음(0%)은 다릅니다.'),
      ],
    );
  }

  Widget _cell(int index, int columns, double size, {String? selectedUnit}) {
    final row = index ~/ columns;
    final column = index % columns;
    if (row == 0 && column == 0) return const SizedBox.shrink();
    if (row == 0 || column == 0) {
      final label = row == 0 ? '$column' : String.fromCharCode(64 + row);
      final selected = widget.selectedPositions.any(
          (p) => row == 0 ? p.columnNumber == column : p.rowIndex == row - 1);
      final colors = Theme.of(context).colorScheme;
      return Semantics(
        label: '$label${row == 0 ? '열' : '행'} 전체 선택',
        button: true,
        child: InkWell(
          key: ValueKey(
              row == 0 ? 'column-header-$column' : 'row-header-$label'),
          onTap: widget.selectionLocked
              ? null
              : () {
                  if (widget.desktop) {
                    _gridFocus.requestFocus();
                    _anchor = _cursor = null;
                  }
                  if (row == 0) {
                    widget.onColumnSelected(column - 1);
                  } else {
                    widget.onRowSelected(row - 1);
                  }
                },
          borderRadius: BorderRadius.circular(8),
          child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected
                    ? (widget.desktop
                        ? colors.primaryContainer
                        : colors.primary)
                    : (widget.desktop ? null : colors.surfaceContainerHighest),
                borderRadius: widget.desktop ? BorderRadius.circular(7) : null,
              ),
              child: Center(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          style: TextStyle(
                              color: selected
                                  ? (widget.desktop
                                      ? colors.primary
                                      : colors.onPrimary)
                                  : (widget.desktop
                                      ? colors.onSurfaceVariant
                                      : null),
                              fontSize: widget.desktop
                                  ? 13
                                  : size < 40
                                      ? 12
                                      : 14,
                              fontWeight: FontWeight.w800))))),
        ),
      );
    }
    final position = WellPosition(rowIndex: row - 1, columnIndex: column - 1);
    final well = widget.plate.wellAt(position);
    final group =
        widget.plate.groups.where((g) => g.id == well.groupId).firstOrNull;
    final cell = _WellCell(
      desktop: widget.desktop,
      key: ValueKey('well-${well.label}'),
      well: well,
      group: group,
      size: size,
      results: _showResults,
      cells: _showCells,
      conditionCode: _showCells
          ? well.cellCondition == null
              ? '—'
              : 'C${widget.plate.cellOrder.indexOf(well.cellCondition!) + 1}'
          : well.assayCondition == null
              ? '—'
              : 'M${widget.plate.mediumOrder.indexOf(well.assayCondition!) + 1}',
      conditionColor: _showCells
          ? well.cellCondition == null
              ? null
              : ConditionColors.cell(well.cellCondition!)
          : well.assayCondition == null
              ? null
              : ConditionColors.medium(well.assayCondition!),
      assigned: well.isUsed,
      selected: widget.selectedPositions.contains(position),
      onTap: widget.selectionLocked ? null : () => _select(position),
      onLongPress: widget.selectionLocked
          ? null
          : () => widget.onRangeSelected(position),
    );
    final sameUnit = selectedUnit != null &&
        well.resultValue != null &&
        !widget.selectedPositions.contains(position) &&
        well.resultUnit?.trim() == selectedUnit;
    final touch = GestureDetector(
        key: _wellKeys.putIfAbsent(position, GlobalKey.new),
        excludeFromSemantics: true,
        supportedDevices: widget.desktop
            ? const {
                PointerDeviceKind.touch,
                PointerDeviceKind.stylus,
                PointerDeviceKind.invertedStylus
              }
            : null,
        onTap: widget.desktop ? () => _select(position) : null,
        onLongPressStart: (details) =>
            _beginDrag(position, details.globalPosition),
        onLongPressMoveUpdate: (details) => _moveDrag(details.globalPosition),
        onLongPressEnd: (_) => _stopDrag(),
        onLongPressCancel: _stopDrag,
        child: !well.hasMemo && !sameUnit
            ? cell
            : Stack(fit: StackFit.passthrough, children: [
                cell,
                if (sameUnit)
                  Positioned(
                    bottom: 1,
                    left: size * .2,
                    right: size * .2,
                    child: IgnorePointer(
                      child: Container(
                        key: ValueKey('same-unit-${well.label}'),
                        height: size >= 32 ? 3 : 2,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                if (well.hasMemo)
                  Positioned(
                      right: 0,
                      top: 0,
                      child: IgnorePointer(
                        child: Container(
                            key: ValueKey('well-memo-marker-${well.label}'),
                            width: size >= 36 ? 9 : 6,
                            height: size >= 36 ? 9 : 6,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: observationMarkerColor,
                                border: Border.all(color: Colors.white))),
                      )),
              ]));
    if (!widget.desktop) return touch;
    // Select on primary button down, even for a drag shorter than the normal
    // gesture threshold. Touch can still pan before a long press.
    return MouseRegion(
      cursor: widget.selectionLocked
          ? SystemMouseCursors.forbidden
          : SystemMouseCursors.click,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              event.buttons == kPrimaryMouseButton) {
            _beginDrag(position, event.position, mousePointer: event.pointer);
          }
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          supportedDevices: const {PointerDeviceKind.mouse},
          onTap: widget.selectionLocked ? null : _gridFocus.requestFocus,
          child: touch,
        ),
      ),
    );
  }
}

class _DragLabelLayout extends SingleChildLayoutDelegate {
  const _DragLabelLayout(this.target);

  final Offset target;

  @override
  Offset getPositionForChild(Size size, Size childSize) => positionDependentBox(
        size: size,
        childSize: childSize,
        target: target,
        verticalOffset: 48,
        preferBelow: false,
      );

  @override
  bool shouldRelayout(_DragLabelLayout oldDelegate) =>
      oldDelegate.target != target;
}

class _CoordinateDialog extends StatefulWidget {
  const _CoordinateDialog(
      {required this.rows, required this.columns, required this.desktop});
  final bool desktop;
  final int rows, columns;

  @override
  State<_CoordinateDialog> createState() => _CoordinateDialogState();
}

class _CoordinateDialogState extends State<_CoordinateDialog> {
  final _input = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final text = _input.text.trim().toUpperCase();
      if (!RegExp(r'^[A-Z][1-9][0-9]*$').hasMatch(text)) {
        throw const FormatException();
      }
      final position = WellPosition.fromLabel(text);
      if (position.rowIndex >= widget.rows ||
          position.columnIndex >= widget.columns) {
        throw const FormatException();
      }
      Navigator.pop(context, position);
    } on FormatException {
      setState(() => _error =
          'A1~${String.fromCharCode(64 + widget.rows)}${widget.columns} 범위의 좌표를 입력해주세요.');
    }
  }

  @override
  Widget build(BuildContext context) => WorkspaceForm(
        desktop: widget.desktop,
        title: '좌표로 이동',
        content: SingleChildScrollView(
            child: TextField(
          key: const ValueKey('plate-coordinate-input'),
          controller: _input,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
              labelText: 'well 좌표',
              hintText: '예: B7',
              helperText: '해당 well 하나를 선택하고 화면에 표시합니다.',
              helperMaxLines: 3,
              errorText: _error,
              errorMaxLines: 3),
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(
              key: const ValueKey('plate-coordinate-go'),
              onPressed: _submit,
              child: const Text('이동')),
        ],
      );
}

class _WellCell extends StatelessWidget {
  const _WellCell(
      {required this.desktop,
      required this.well,
      required this.group,
      required this.size,
      required this.results,
      required this.cells,
      required this.conditionCode,
      required this.conditionColor,
      required this.assigned,
      required this.selected,
      required this.onTap,
      required this.onLongPress,
      super.key});

  static const resultColor = Color(0xFFDBEAFE);
  static const excludedColor = Color(0xFFE5E7EB);

  final bool desktop;
  final Well well;
  final WellGroup? group;
  final double size;
  final bool results;
  final bool cells;
  final String conditionCode;
  final Color? conditionColor;
  final bool assigned;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final large = size >= 40;
    final colors = Theme.of(context).colorScheme;
    final markEmpty = selected && !large && !assigned;
    final hasResult = well.resultValue != null;
    final status = well.excluded
        ? '분석 제외'
        : hasResult
            ? '결과 입력됨'
            : assigned
                ? '미입력'
                : '빈 well';
    final details = '${well.label} well'
        '${results ? '' : ', ${cells ? '세포' : '배지'} 조건 $conditionCode'}'
        '${well.cellCondition == null ? '' : ', 세포 조건 ${well.cellCondition!.label}'}'
        '${well.assayCondition == null ? '' : ', 배지·용매 ${well.assayCondition!.label}'}'
        '${group == null ? '' : ', 그룹 ${group!.name}'}'
        '${well.concentrationValue == null ? '' : ', 농도 ${well.concentrationValue} ${well.concentrationUnit ?? ''}'}'
        '${hasResult ? ', 결과 ${well.resultValue} ${well.resultUnit ?? ''}' : ''}, $status'
        '${well.hasMemo ? ', 메모 있음' : ''}';
    final rawBackground = !results
        ? conditionColor ?? colors.surfaceContainer
        : well.excluded
            ? excludedColor
            : hasResult
                ? resultColor
                : assigned
                    ? const Color(0xFFFFEDD5)
                    : Theme.of(context).colorScheme.surfaceContainer;
    final background =
        Color.alphaBlend(rawBackground, Theme.of(context).colorScheme.surface);
    final foreground = readableForeground(background);
    final value = results
        ? hasResult
            ? _gridNumber(well.resultValue!)
            : well.excluded
                ? '제외'
                : assigned
                    ? '미입력'
                    : '빈 well'
        : cells
            ? well.cellCondition?.density == null
                ? conditionCode
                : _shortNumber(well.cellCondition!.density!)
            : well.assayCondition == null
                ? '미지정'
                : '${_shortNumber(well.assayCondition!.vehiclePercent)}% v/v';
    // Leave room for two-digit coordinates. A missing condition or one
    // already shown on the second line doesn't need a repeated code.
    final showCode =
        !results && conditionColor != null && value != conditionCode;
    final coordinate =
        '${selected ? '✓ ' : ''}${well.label}${showCode ? ' · $conditionCode' : ''}${well.excluded ? ' ×' : ''}';
    final content = !results
        ? conditionCode
        : well.excluded
            ? '×'
            : hasResult
                ? '●'
                : assigned
                    ? '—'
                    : '·';
    return Semantics(
      label: details,
      hint: onTap == null
          ? null
          : desktop
              ? '클릭하여 선택, 드래그하여 범위 선택'
              : '탭하여 선택, 길게 눌러 범위 선택',
      button: true,
      enabled: onTap != null,
      selected: selected,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Tooltip(
          triggerMode: TooltipTriggerMode.manual,
          waitDuration: desktop ? const Duration(milliseconds: 450) : null,
          message: details,
          child: desktop
              ? _desktopCell(context, background, content, value)
              : InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    alignment: Alignment.center,
                    padding: EdgeInsets.all(large ? 3 : 0),
                    decoration: BoxDecoration(
                        color: markEmpty ? colors.primary : background,
                        borderRadius:
                            BorderRadius.circular(selected && !large ? 5 : 10),
                        border: Border.all(
                            color:
                                selected ? colors.primary : Colors.transparent,
                            width: selected ? (large ? 3 : 2) : 1)),
                    child: DefaultTextStyle(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: size >= 64 ? 14 : 12,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                            color: foreground),
                        child: large
                            ? Column(mainAxisSize: MainAxisSize.min, children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(coordinate),
                                  ),
                                ),
                                if (value.isNotEmpty)
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(value),
                                    ),
                                  ),
                              ])
                            : markEmpty
                                ? Icon(Icons.check_rounded,
                                    color: colors.onPrimary, size: size - 4)
                                : FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(content))),
                  ),
                )),
    );
  }

  Widget _desktopCell(
      BuildContext context, Color background, String content, String value) {
    final colors = Theme.of(context).colorScheme;
    final measured = results && well.resultValue != null && !well.excluded;
    final pending = results && !well.excluded && assigned && !measured;
    final color = selected
        ? colors.primary
        : pending
            ? Colors.white
            : !assigned
                ? colors.surfaceContainer
                : background;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(
            color: selected
                ? colors.primary
                : pending
                    ? colors.outline
                    : colors.outlineVariant.withValues(alpha: .4)),
        borderRadius: BorderRadius.circular(7),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          measured ? value : content,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: selected
                ? colors.onPrimary
                : measured
                    ? const Color(0xFF254B7C)
                    : !assigned
                        ? colors.outline
                        : readableForeground(color),
          ),
        ),
      ),
    );
  }

  // Allow roughly 6 logical pixels per digit at the smallest legible size.
  // Never ellipsize a sign, significant digit or exponent.
  String _gridNumber(double number) {
    final available = size -
        (desktop
            ? 6
            : selected
                ? 12
                : 8);
    bool fits(String text) =>
        text.length * 6 - (text.contains('.') ? 3 : 0) <= available;
    final rounded = _shortNumber(number);
    if (fits(rounded)) return rounded;
    final scientific = number.toStringAsExponential(2);
    if (fits(scientific)) return scientific;
    return well.excluded ? '×' : '●';
  }

  String _shortNumber(double value) {
    if (value == 0) return '0';
    if (value.abs() < 0.001 || value.abs() >= 10000) {
      return value.toStringAsExponential(2);
    }
    final text = value.toStringAsPrecision(4);
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }
}
