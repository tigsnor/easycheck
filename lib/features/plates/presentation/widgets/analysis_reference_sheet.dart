import 'package:flutter/material.dart';

import '../../domain/assay_condition.dart';
import '../../domain/cell_condition.dart';
import '../../domain/plate.dart';
import '../../domain/plate_analysis_reference.dart';
import '../../domain/well.dart';
import '../../domain/well_role.dart';
import 'desktop_plate_editor_body.dart';

class AnalysisReferenceSheet extends StatefulWidget {
  const AnalysisReferenceSheet({
    required this.plate,
    required this.groupId,
    this.cellCondition,
    this.assayCondition,
    required this.groupLabel,
    required this.resultUnit,
    required this.onSave,
    this.desktop = false,
    super.key,
  });
  final bool desktop;
  final Plate plate;
  final String? groupId;
  final CellCondition? cellCondition;
  final AssayCondition? assayCondition;
  final String groupLabel;
  final String resultUnit;
  final Future<bool> Function(PlateAnalysisReferenceSelection?) onSave;

  @override
  State<AnalysisReferenceSheet> createState() => _AnalysisReferenceSheetState();
}

class _AnalysisReferenceSheetState extends State<AnalysisReferenceSheet> {
  late bool _automatic;
  late final bool _initialAutomatic;
  late final Set<String> _initialBlanks;
  late final Set<String> _initialControls;
  late final Set<String> _blanks;
  late final Set<String> _controls;
  bool _saving = false;
  bool _failed = false;
  bool _allowPop = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    final selected = widget.plate.analysisReferences
        .where((s) =>
            s.groupId == widget.groupId &&
            s.resultUnit == widget.resultUnit &&
            s.cellCondition == widget.cellCondition &&
            s.assayCondition == widget.assayCondition)
        .firstOrNull;
    _automatic = _initialAutomatic = selected == null;
    _blanks = {...?selected?.blankWellLabels};
    _controls = {...?selected?.controlWellLabels};
    _initialBlanks = {..._blanks};
    _initialControls = {..._controls};
  }

  bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
  bool get _dirty =>
      _failed ||
      _automatic != _initialAutomatic ||
      (!_automatic &&
          (!_same(_blanks, _initialBlanks) ||
              !_same(_controls, _initialControls)));

  Future<void> _pop() async {
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _close() async {
    if (_allowPop || _saving || _confirming) return;
    if (_dirty) {
      _confirming = true;
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('기준 변경을 버릴까요?'),
                content: const Text('저장하지 않은 선택은 적용되지 않습니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('계속 편집')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('변경 버리고 닫기')),
                ],
              ));
      _confirming = false;
      if (discard != true || !mounted) return;
    }
    await _pop();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    bool saved;
    try {
      saved = await widget.onSave(_automatic
          ? null
          : PlateAnalysisReferenceSelection(
              groupId: widget.groupId,
              cellCondition: widget.cellCondition,
              assayCondition: widget.assayCondition,
              resultUnit: widget.resultUnit,
              blankWellLabels: _ordered(_blanks),
              controlWellLabels: _ordered(_controls),
            ));
    } on Object {
      saved = false;
    }
    if (!mounted) return;
    if (!saved) {
      setState(() {
        _saving = false;
        _failed = true;
      });
      return;
    }
    _saving = false;
    await _pop();
  }

  List<String> _ordered(Set<String> labels) => [
        for (final w in widget.plate.wells)
          if (labels.contains(w.label)) w.label,
        ...labels
            .where((label) => !widget.plate.wells.any((w) => w.label == label)),
      ];

  bool _eligible(Well w, bool blank) =>
      !w.excluded &&
      w.resultValue != null &&
      analysisResultUnit(w) == widget.resultUnit &&
      w.assayCondition == widget.assayCondition &&
      (w.cellCondition == widget.cellCondition ||
          (blank && w.cellCondition == null)) &&
      (blank
          ? w.role == WellRole.blank
          : analysisControlRoles.contains(w.role));

  Widget _choices(bool blank) {
    final selected = blank ? _blanks : _controls;
    final title = blank ? 'Blank' : 'Control';
    final wells = widget.plate.wells.where((w) => _eligible(w, blank)).toList();
    final unavailable =
        selected.where((label) => !wells.any((w) => w.label == label));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('$title 기준 · ${selected.length}개 선택',
          style: Theme.of(context).textTheme.titleSmall),
      if (wells.isEmpty) Text('이 세포·배지·용매 조건·결과 단위의 사용 가능한 $title well이 없습니다.'),
      for (final w in wells)
        CheckboxListTile(
          key: ValueKey('reference-${blank ? 'blank' : 'control'}-${w.label}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: selected.contains(w.label),
          onChanged: _saving
              ? null
              : (value) => setState(() {
                    value! ? selected.add(w.label) : selected.remove(w.label);
                  }),
          title: Text('${w.label} · ${w.resultValue} ${widget.resultUnit}'),
          subtitle: Text('${switch (w.role) {
            WellRole.blank => 'Blank',
            WellRole.vehicleControl => 'Vehicle control',
            WellRole.untreatedControl => 'Untreated control',
            _ => 'Negative control'
          }} · ${widget.plate.groups.where((g) => g.id == w.groupId).firstOrNull?.name ?? '그룹 없음'} · ${w.cellCondition?.label ?? '세포 조건 미지정'} · ${w.assayCondition?.label ?? '배지·용매 미지정'}'),
        ),
      for (final label in unavailable)
        CheckboxListTile(
          key: ValueKey(
              'reference-unavailable-${blank ? 'blank' : 'control'}-$label'),
          contentPadding: EdgeInsets.zero,
          value: true,
          onChanged:
              _saving ? null : (_) => setState(() => selected.remove(label)),
          title: Text('$label · 사용 불가'),
          subtitle: const Text(
              '미입력·제외·단위/역할/세포/배지·용매 조건 변경 또는 없는 좌표. 선택을 해제하고 기준을 다시 지정해주세요.'),
        ),
      const SizedBox(height: 12),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Esc can arrive before the first edit has rebuilt the dialog.
        canPop: _allowPop || (!widget.desktop && !_saving && !_dirty),
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _close();
        },
        child: _editor(context),
      );

  Widget _editor(BuildContext context) {
    final header = Row(children: [
      Expanded(
          child:
              Text('분석 기준 설정', style: Theme.of(context).textTheme.titleLarge)),
      IconButton(
          key: const ValueKey('close-reference-editor'),
          tooltip: '닫기',
          onPressed: _saving ? null : _close,
          icon: const Icon(Icons.close)),
    ]);
    final summary = Text(
        '${widget.groupLabel} · ${widget.resultUnit}\n${widget.cellCondition?.label ?? '세포 조건 미지정'}\n${widget.assayCondition?.label ?? '배지·용매 미지정'}\n이 그룹·결과 단위·세포·배지·용매 조건의 모든 처리 농도와 역할에 적용합니다.');
    final automatic = SwitchListTile(
      key: const ValueKey('automatic-references'),
      contentPadding: EdgeInsets.zero,
      title: const Text('자동 기준 사용'),
      value: _automatic,
      subtitle: const Text(
          '같은 세포·배지·용매 조건·단위의 Blank 전체와 Vehicle → Untreated → Negative 순의 첫 control 역할 전체를 사용합니다.'),
      onChanged: _saving ? null : (v) => setState(() => _automatic = v),
    );
    final content = <Widget>[
      if (widget.desktop)
        DesktopPlateColumns(left: [summary], right: [automatic])
      else ...[
        summary,
        const SizedBox(height: 12),
        automatic,
      ],
      if (!_automatic) ...[
        if (widget.desktop) const SizedBox(height: 16),
        const Text(
            '수동 기준: 같은 세포·배지·용매 조건의 Control을 선택합니다. 세포 조건 미지정 Blank도 배지·용매 조건이 같은 경우에만 공통 기준으로 직접 선택할 수 있습니다. 배지·용매 미지정끼리의 분석은 조건 일치를 보장하지 않으므로 실제 실험 기록을 확인하세요. 선택한 well의 평균을 사용합니다. Blank를 선택하지 않으면 원값을 사용하고, Control을 선택하지 않으면 정규화하지 않습니다.'),
        const SizedBox(height: 16),
        if (widget.desktop) ...[
          DesktopPlateColumns(left: [_choices(true)], right: [_choices(false)]),
          const SizedBox(height: 16),
        ] else ...[
          _choices(true),
          _choices(false),
        ],
        const Text(
            '정규화 = (처리군 평균 − Blank 평균) / (Control 평균 − 동일한 Blank 평균) × 100. Control 평균이 Blank 평균과 같으면 계산하지 않습니다.'),
      ],
    ];
    final actions = <Widget>[
      if (_failed)
        Semantics(
          liveRegion: true,
          child: Text('저장하지 못했습니다. 선택은 유지됩니다. 다시 시도해주세요.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              semanticsLabel: '분석 기준 저장 실패'),
        ),
      FilledButton.icon(
          key: const ValueKey('save-analysis-references'),
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? '저장 중…' : '기준 저장')),
    ];
    if (widget.desktop) {
      return DesktopPlateEditorBody(
          header: header, children: content, actions: actions);
    }
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          ...content,
          const SizedBox(height: 16),
          ...actions,
        ]),
      ),
    );
  }
}
