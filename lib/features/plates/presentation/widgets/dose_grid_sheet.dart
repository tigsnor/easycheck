import 'package:flutter/material.dart';

import '../../../../shared/models/well_position.dart';
import '../../../../shared/presentation/mobile_input.dart';
import '../../../../shared/presentation/readable_foreground.dart';
import '../../../../shared/presentation/workspace_dialog.dart';
import '../../domain/dose_grid.dart';
import '../../domain/plate.dart';
import '../../domain/well.dart';

class DoseGridSheet extends StatefulWidget {
  const DoseGridSheet(
      {super.key,
      required this.plate,
      required this.selected,
      required this.readOnly,
      required this.desktop});
  final Plate plate;
  final Set<WellPosition> selected;
  final bool readOnly;
  final bool desktop;

  @override
  State<DoseGridSheet> createState() => _DoseGridSheetState();
}

class _DoseGridSheetState extends State<DoseGridSheet> {
  late final _area = widget.selected.isEmpty
      ? widget.plate.wells.map((w) => w.position).toSet()
      : widget.selected;
  final _start = TextEditingController();
  final _factor = TextEditingController(text: '2');
  final _unit = TextEditingController();
  DoseGrid? _edit;
  bool _confirmed = false;
  String? _error;
  String? _rangeError;
  late final String _range;

  @override
  void initState() {
    super.initState();
    try {
      final bounds = DoseGrid.bounds(widget.plate, _area);
      _range =
          '${widget.selected.isEmpty ? '전체' : '선택'} ${bounds.first.label}–${bounds.last.label} · ${_area.length}칸';
    } on FormatException catch (e) {
      _range = '선택 ${_area.length}칸';
      _rangeError = e.message;
    }
    final units = widget.plate.wells
        .where((w) => _area.contains(w.position))
        .map((w) => w.concentrationUnit)
        .toSet();
    if (units.length == 1) _unit.text = units.single ?? '';
  }

  @override
  void dispose() {
    _start.dispose();
    _factor.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _invalidate(String _) {
    if (_edit == null && _error == null) return;
    setState(() {
      _edit = null;
      _confirmed = false;
      _error = null;
    });
  }

  void _preview() {
    FocusScope.of(context).unfocus();
    setState(() {
      try {
        _edit = DoseGrid.create(widget.plate, _area,
            start: double.tryParse(_start.text.trim()) ?? double.nan,
            factor: double.tryParse(_factor.text.trim()) ?? double.nan,
            unit: _unit.text);
      } on FormatException catch (e) {
        _error = e.message;
      }
    });
  }

  Widget _field(String key, String label, TextEditingController controller,
          {bool unit = false}) =>
      TextField(
        key: ValueKey(key),
        controller: controller,
        onChanged: _invalidate,
        textInputAction: unit ? TextInputAction.done : TextInputAction.next,
        keyboardType: unit
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        decoration:
            InputDecoration(labelText: label, hintText: unit ? '예: nM' : null),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final edit = _edit;
    final error = _rangeError ?? _error;
    final editable = !widget.readOnly && _rangeError == null;
    final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(_range, style: theme.textTheme.titleMedium),
          if (editable) ...[
            const Text(
                '왼쪽 위에서 아래 또는 오른쪽으로 한 칸마다 입력한 배수로 나눕니다. 배지와 실험군은 유지됩니다.'),
            LayoutBuilder(builder: (context, box) {
              final start = _field('dose-start', '시작 농도', _start);
              final factor = _field('dose-factor', '배수', _factor);
              final unit = _field('dose-unit', '농도 단위', _unit, unit: true);
              final narrow =
                  box.maxWidth < MediaQuery.textScalerOf(context).scale(440);
              final fields = Row(spacing: 10, children: [
                if (!narrow) Expanded(flex: 3, child: start),
                Expanded(flex: 2, child: factor),
                Expanded(flex: 3, child: unit)
              ]);
              return narrow
                  ? Column(spacing: 12, children: [start, fields])
                  : fields;
            }),
            if (edit == null)
              FilledButton.tonalIcon(
                  key: const ValueKey('dose-preview'),
                  onPressed: _preview,
                  icon: const Icon(Icons.grid_on_outlined),
                  label: const Text('농도표 미리보기')),
          ],
          if (error != null && !widget.readOnly)
            Semantics(
                liveRegion: true,
                child: Text(error,
                    style: TextStyle(color: theme.colorScheme.error))),
          Text(edit == null ? '저장된 농도' : '미리보기 · ${edit.changed}칸 변경',
              style: theme.textTheme.titleSmall),
          _DoseMap(plate: edit?.preview ?? widget.plate, area: _area),
          if (edit != null) ...[
            if (edit.overwritten > 0)
              CheckboxListTile(
                  key: const ValueKey('dose-confirm'),
                  value: _confirmed,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('기존 농도 ${edit.overwritten}칸의 값과 단위를 변경합니다.'),
                  onChanged: (v) => setState(() => _confirmed = v ?? false)),
            FilledButton(
                key: const ValueKey('dose-save'),
                onPressed:
                    edit.changed == 0 || edit.overwritten > 0 && !_confirmed
                        ? null
                        : () => Navigator.pop(context, edit),
                child: Text(
                    edit.changed == 0 ? '변경된 값 없음' : '${edit.changed}칸 농도 저장')),
          ],
        ]);
    final body = Column(mainAxisSize: MainAxisSize.min, children: [
      if (!widget.desktop)
        Padding(
            padding: const EdgeInsets.only(left: 18, right: 8),
            child: Row(children: [
              Expanded(
                  child: Text('약물 농도표', style: theme.textTheme.titleLarge)),
              IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.close)),
            ])),
      Flexible(
          child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  widget.desktop ? 24 : 16, 12, widget.desktop ? 24 : 16, 22),
              child: content)),
    ]);
    return WorkspaceDraftGuard.track(
        snapshot: () => (_start.text, _factor.text, _unit.text),
        child: widget.desktop
            ? body
            : mobileFormScroll(SafeArea(
                top: false,
                child: Padding(
                    padding: EdgeInsets.only(
                        bottom: MediaQuery.viewInsetsOf(context).bottom),
                    child: body))));
  }
}

class _DoseMap extends StatefulWidget {
  const _DoseMap({required this.plate, required this.area});
  final Plate plate;
  final Set<WellPosition> area;
  @override
  State<_DoseMap> createState() => _DoseMapState();
}

class _DoseMapState extends State<_DoseMap> {
  WellPosition? _detail;
  bool _zoom = false;

  String _short(double value) {
    if (value == 0) return '0';
    if (value.abs() < 0.01 || value.abs() >= 10000) {
      return value.toStringAsExponential(1);
    }
    return double.parse(value.toStringAsPrecision(3))
        .toString()
        .replaceFirst(RegExp(r'\.0$'), '');
  }

  @override
  Widget build(BuildContext context) {
    final plate = widget.plate;
    final theme = Theme.of(context);
    final units = {for (final g in plate.groups) g.id: g.concentrationUnit};
    String unit(Well w) => w.concentrationUnit ?? units[w.groupId] ?? '';
    final filled = plate.wells.where((w) =>
        widget.area.contains(w.position) && w.concentrationValue != null);
    final distinct = filled.map(unit).toSet();
    final values = filled
        .map((w) => w.concentrationValue!)
        .where((v) => v > 0)
        .toSet()
        .toList()
      ..sort();
    final shade = distinct.length == 1 && distinct.single.isNotEmpty;
    final selected = _detail == null ? null : plate.wellAt(_detail!);
    String detail(Well w) =>
        '${w.label} · ${w.concentrationValue == null ? '미입력' : '${w.concentrationValue} ${unit(w).isEmpty ? '단위 미지정' : unit(w)}'}';
    Widget cell(Well well) {
      final value = well.concentrationValue;
      final inArea = widget.area.contains(well.position);
      final color = !inArea
          ? theme.colorScheme.surfaceContainerHighest
          : value == null || value == 0 || !shade
              ? theme.colorScheme.surface
              : Color.lerp(
                  const Color(0xFFE1F6EF),
                  const Color(0xFF006457),
                  values.length == 1
                      ? 0.6
                      : values.indexOf(value) / (values.length - 1))!;
      final ink = readableForeground(color);
      return Semantics(
          label: detail(well),
          button: true,
          selected: selected == well,
          child: InkWell(
              key: ValueKey('dose-${well.label}'),
              onTap: () => setState(() => _detail = well.position),
              child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: color,
                      border: Border.all(
                          color: selected == well
                              ? ink
                              : theme.colorScheme.outlineVariant,
                          width: selected == well ? 2 : 0.5)),
                  child: ExcludeSemantics(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(value == null ? '–' : _short(value),
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: ink)))))));
    }

    Widget axis(String text) => Center(
        child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, style: theme.textTheme.labelSmall)));
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          LayoutBuilder(builder: (context, box) {
            final zoomWidth = (plate.columnCount + 1) * 56.0;
            final canZoom = box.maxWidth < zoomWidth;
            final zoomed = canZoom && _zoom;
            final height = zoomed
                ? 48.0
                : (box.maxWidth / (plate.columnCount + 1)).clamp(22.0, 36.0);
            final table = Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(children: [
                    const SizedBox.shrink(),
                    for (var c = 1; c <= plate.columnCount; c++) axis('$c')
                  ]),
                  for (var r = 0; r < plate.rowCount; r++)
                    TableRow(children: [
                      axis(String.fromCharCode(65 + r)),
                      for (var c = 0; c < plate.columnCount; c++)
                        SizedBox(
                            height: height,
                            child: cell(plate.wellAt(
                                WellPosition(rowIndex: r, columnIndex: c))))
                    ]),
                ]);
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(
                            distinct.isEmpty
                                ? '기록된 농도 없음'
                                : shade
                                    ? '${distinct.single} · 진할수록 높은 농도'
                                    : '단위 혼합 또는 미지정 · 색 비교 생략',
                            style: theme.textTheme.labelMedium)),
                    if (canZoom)
                      TextButton.icon(
                          key: const ValueKey('dose-zoom'),
                          onPressed: () => setState(() => _zoom = !_zoom),
                          icon: Icon(zoomed ? Icons.zoom_out : Icons.zoom_in),
                          label: Text(zoomed ? '전체 보기' : '확대')),
                  ]),
                  if (zoomed)
                    SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: zoomWidth, child: table))
                  else
                    table,
                ]);
          }),
          if (selected != null)
            Text(detail(selected), style: theme.textTheme.titleSmall),
          Text(
              '반올림 표시 · 칸을 누르면 원값과 단위를 확인합니다.\n– 미입력   0 실제 0${widget.area.length == plate.wells.length ? '' : '   회색 범위 밖'}',
              style: theme.textTheme.bodySmall),
        ]);
  }
}
