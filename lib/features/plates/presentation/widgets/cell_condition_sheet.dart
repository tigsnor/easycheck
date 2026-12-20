import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../shared/presentation/mobile_input.dart';
import '../../../../shared/presentation/workspace_motion.dart';
import '../../../../shared/models/cell_number.dart';
import '../../../../shared/presentation/scientific_cell_input.dart';
import '../../domain/cell_condition.dart';
import '../../domain/well.dart';
import 'condition_edit_action.dart';
import 'condition_editor_panel.dart';
import 'seeding_conversion_dialog.dart';

class CellConditionDraft {
  const CellConditionDraft(this.condition)
      : nameAction = null,
        quantityAction = null;
  const CellConditionDraft.patch(this.condition,
      {required this.nameAction, required this.quantityAction});
  final CellCondition? condition;
  final ConditionEditAction? nameAction, quantityAction;
  CellCondition? applyTo(CellCondition? existing) {
    if (nameAction == null) return condition;
    if (nameAction == ConditionEditAction.keep &&
        quantityAction == ConditionEditAction.keep) {
      return existing;
    }
    if (existing == null &&
        nameAction == ConditionEditAction.keep &&
        quantityAction == ConditionEditAction.clear) {
      return null;
    }
    final name = nameAction == ConditionEditAction.keep
        ? existing?.name
        : condition?.name;
    if (name == null || name.isEmpty) {
      throw const FormatException('세포 종류가 없는 well이 있습니다. 세포 종류도 변경해주세요.');
    }
    final density = switch (quantityAction!) {
      ConditionEditAction.keep => existing?.density,
      ConditionEditAction.change => condition?.density,
      ConditionEditAction.clear => null,
    };
    final unit = quantityAction == ConditionEditAction.keep
        ? existing?.unit
        : condition?.unit;
    return CellCondition(
        name: name, density: density, unit: density == null ? null : unit);
  }

  String get description => nameAction == null
      ? condition?.label ?? '해제'
      : '세포 종류 ${nameAction == ConditionEditAction.keep ? '유지' : '변경'} · 수치 ${quantityAction == ConditionEditAction.keep ? '유지' : quantityAction == ConditionEditAction.clear ? '해제' : '변경'}';
}

class CellConditionSheet extends StatefulWidget {
  const CellConditionSheet(
      {required this.wells,
      required this.available,
      this.onApply,
      this.onDirtyChanged,
      this.onDraftChanged,
      super.key});
  final List<Well> wells;
  final List<CellCondition> available;

  /// When embedded the caller owns persistence and replaces the form on save.
  final Future<bool> Function(CellConditionDraft draft)? onApply;
  final ValueChanged<bool>? onDirtyChanged;

  /// Null with nonempty text is copy-only. Empty text clears this draft.
  final void Function(CellConditionDraft? draft, String raw)? onDraftChanged;

  @override
  State<CellConditionSheet> createState() => _CellConditionSheetState();
}

class _CellConditionSheetState extends State<CellConditionSheet> {
  final _name = TextEditingController();
  final _density = TextEditingController();
  final _exponent = TextEditingController();
  final _nameFocus = FocusNode();
  final _densityFocus = FocusNode();
  final _unitFocus = FocusNode();
  final _scroll = ScrollController();
  final _nameField = GlobalKey();
  final _densityField = GlobalKey();
  String? _unit = CellCondition.units.first;
  late String _initial;
  bool get _embedded => widget.onApply != null;
  bool _dirty = false;
  String? _lastDraft;
  bool _editing = false;
  bool _saving = false;
  String? _nameError;
  String? _densityError;
  String? _unitError;
  ConditionEditAction _nameAction = ConditionEditAction.change;
  ConditionEditAction _quantityAction = ConditionEditAction.change;
  String? _mergeError;
  final _mergeErrorField = GlobalKey();
  bool _allowPop = false;
  bool _closing = false;

  String get _fingerprint => jsonEncode([
        _name.text,
        _density.text,
        _exponent.text,
        _unit,
        _nameAction.name,
        _quantityAction.name
      ]);
  bool get _mixed =>
      widget.wells.map((w) => w.cellCondition).toSet().length > 1;

  @override
  void initState() {
    super.initState();
    _restore();
    _initial = _fingerprint;
    for (final controller in [_name, _density, _exponent]) {
      controller.addListener(_onInput);
    }
  }

  void _onInput() {
    if (_editing) return;
    if (_nameError != null ||
        _densityError != null ||
        _unitError != null ||
        _mergeError != null) {
      final validation = _validate();
      setState(() {
        if (_nameError != null) _nameError = validation.primary;
        if (_densityError != null || _unitError != null) {
          _densityError = validation.secondary;
          _unitError = validation.unit;
        }
        _mergeError = null;
      });
    }
    _checkDirty();
  }

  void _checkDirty() {
    final notify = widget.onDraftChanged;
    if (!_embedded && notify == null) return;
    final current = _fingerprint;
    final next = current != _initial;
    final key = next ? current : null;
    if (notify != null && key != _lastDraft) {
      _lastDraft = key;
      if (next) {
        final draft = _validate().draft;
        notify(draft != null && _mergeProblem(draft) == null ? draft : null,
            _rawInput);
      } else {
        notify(null, '');
      }
    }
    if (!_embedded || _dirty == next) return;
    setState(() => _dirty = next);
    widget.onDirtyChanged?.call(next);
  }

  void _edit(VoidCallback change) {
    // Presets and resets can change several controllers in one action.
    _editing = true;
    try {
      setState(change);
    } finally {
      _editing = false;
    }
    _onInput();
  }

  void _restore() {
    if (!_mixed) {
      _fill(widget.wells.first.cellCondition);
    } else {
      _fill(null);
      _nameAction = _quantityAction = ConditionEditAction.keep;
      final units =
          widget.wells.map((well) => well.cellCondition?.unit).nonNulls.toSet();
      _unit = units.length > 1
          ? null
          : units.firstOrNull ?? CellCondition.units.first;
    }
  }

  void _fill(CellCondition? condition) {
    _nameAction = ConditionEditAction.change;
    _quantityAction = _mixed && condition != null && condition.density == null
        ? ConditionEditAction.clear
        : ConditionEditAction.change;
    _mergeError = null;
    _name.text = condition?.name ?? '';
    _density.text = condition?.density?.toString() ?? '';
    _exponent.clear();
    _unit = condition?.unit ?? CellCondition.units.first;
    _nameError = _densityError = _unitError = null;
  }

  @override
  void dispose() {
    _name.dispose();
    _density.dispose();
    _exponent.dispose();
    _nameFocus.dispose();
    _densityFocus.dispose();
    _unitFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pop([CellConditionDraft? draft]) async {
    if (_embedded) {
      if (draft == null || _saving) return;
      setState(() => _saving = true);
      try {
        final applied = await widget.onApply!(draft);
        if (mounted && applied) {
          _initial = _fingerprint;
          _checkDirty();
        }
      } finally {
        if (mounted) {
          setState(() {
            _saving = false;
            _closing = false;
          });
        }
      }
      return;
    }
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, draft);
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    if (_fingerprint != _initial) {
      dismissMobileInput();
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('세포 조건 입력을 버릴까요?'),
                content: const Text('선택한 well에는 아직 적용되지 않았습니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('계속 편집')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('입력 버리고 닫기')),
                ],
              ));
      if (!mounted) return;
      if (discard != true) {
        _closing = false;
        return;
      }
      widget.onDraftChanged?.call(null, '');
    }
    await _pop();
  }

  Future<void> _clear() async {
    if (_closing) return;
    _closing = true;
    dismissMobileInput();
    final clear = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('선택한 well의 세포 조건을 해제할까요?'),
              content: Text(
                  '${widget.wells.length}개 well의 세포 종류·세포 농도만 지웁니다. 처리 농도와 결과는 유지됩니다.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('취소')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('세포 조건 해제')),
              ],
            ));
    if (!mounted) return;
    if (clear == true) {
      await _pop(const CellConditionDraft(null));
    } else {
      _closing = false;
    }
  }

  ({
    String? primary,
    String? secondary,
    String? unit,
    CellConditionDraft? draft
  }) _validate() {
    final name = _name.text.trim();
    double? density;
    String? densityError, unitError;
    try {
      if (_quantityAction == ConditionEditAction.change) {
        density = CellNumber.parse(_density.text, _exponent.text);
        if (_mixed &&
            density == null &&
            widget.wells.any((well) => well.cellCondition?.density != null)) {
          densityError = '수치를 입력하거나 수치·단위 해제를 선택해주세요.';
        } else if (density != null && _unit == null) {
          unitError = '서로 다른 단위가 있습니다. 적용할 세포 단위를 선택해주세요.';
        }
      }
    } on FormatException {
      densityError = '0 이상의 숫자와 정수 지수를 확인해주세요. 일반 숫자는 지수를 비워둡니다.';
    }
    final nameError = _nameAction == ConditionEditAction.change && name.isEmpty
        ? '세포 종류를 입력해주세요.'
        : null;
    if (nameError != null || densityError != null || unitError != null) {
      return (
        primary: nameError,
        secondary: densityError,
        unit: unitError,
        draft: null
      );
    }
    return (
      primary: null,
      secondary: null,
      unit: null,
      draft: CellConditionDraft.patch(
          CellCondition(
              name: name,
              density: density,
              unit: density == null ? null : _unit),
          nameAction: _nameAction,
          quantityAction: _quantityAction)
    );
  }

  String get _rawInput => [
        _nameAction == ConditionEditAction.keep
            ? '세포 종류 유지'
            : '세포 종류 변경 · ${_name.text}',
        switch (_quantityAction) {
          ConditionEditAction.keep => '수치·단위 유지',
          ConditionEditAction.clear => '수치·단위 해제',
          ConditionEditAction.change =>
            '수치 변경 · ${_density.text}${_exponent.text.isEmpty ? '' : ' × 10^${_exponent.text}'} ${_unit ?? '단위 미선택'}',
        },
      ].join('\n');

  String? _mergeProblem(CellConditionDraft draft) {
    try {
      for (final well in widget.wells) {
        draft.applyTo(well.cellCondition);
      }
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  Future<void> _apply() async {
    if (_closing) return;
    final validation = _validate();
    final draft = validation.draft;
    setState(() {
      _nameError = validation.primary;
      _densityError = validation.secondary;
      _unitError = validation.unit;
      _mergeError = null;
    });
    if (draft == null) {
      final focus = _nameError != null
          ? _nameFocus
          : _unitError != null
              ? _unitFocus
              : _densityFocus;
      focus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final field = focus == _unitFocus
            ? _unitFocus.context
            : (focus == _nameFocus ? _nameField : _densityField).currentContext;
        if (field != null) {
          Scrollable.ensureVisible(field,
              alignment: 0.1,
              duration: WorkspaceMotion.duration(
                  context, const Duration(milliseconds: 200)),
              curve: Curves.easeOut);
        }
      });
      return;
    }
    final mergeError = _mergeProblem(draft);
    if (mergeError != null) {
      setState(() => _mergeError = mergeError);
      FocusManager.instance.primaryFocus?.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mergeErrorField.currentContext != null) {
          Scrollable.ensureVisible(_mergeErrorField.currentContext!,
              alignment: .1,
              duration: WorkspaceMotion.duration(
                  context, const Duration(milliseconds: 200)));
        }
      });
      return;
    }
    _closing = true;
    await _pop(draft);
  }

  Future<void> _convertQuantity() async {
    double? quantity;
    try {
      quantity = CellNumber.parse(_density.text, _exponent.text);
      if (quantity == null) throw const FormatException('먼저 세포 수치를 입력해주세요.');
    } on FormatException catch (e) {
      setState(() => _densityError = e.message);
      _densityFocus.requestFocus();
      final field = _densityField.currentContext;
      if (field != null) {
        await Scrollable.ensureVisible(field, alignment: .1);
      }
      return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showDialog<double>(
        context: context,
        builder: (_) =>
            SeedingConversionDialog(quantity: quantity!, unit: _unit!));
    if (!mounted || result == null) return;
    _edit(() {
      _density.text = result.toString();
      _exponent.clear();
      _unit = _unit == 'cells/mL' ? 'cells/well' : 'cells/mL';
      _densityError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = ConditionPreview<CellCondition>(
      key: const ValueKey('cell-change-preview'),
      wells: widget.wells,
      inputs: [_name, _density, _exponent],
      read: (well) => well.cellCondition,
      edit: () => _validate().draft?.applyTo,
    );
    final fields = Padding(
      padding: _embedded
          ? const EdgeInsets.fromLTRB(2, 10, 8, 4)
          : const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_mixed)
            const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('서로 다른 세포 조건이 선택되었습니다. 바꿀 항목만 선택하세요.')),
          if (widget.available.isNotEmpty)
            ConditionPicker<CellCondition>(
              key: const ValueKey('reuse-cell-condition'),
              quickAccess: !_embedded,
              available: widget.available,
              label: (condition) => condition.label,
              onSelected: (condition) => _edit(() => _fill(condition)),
            ),
          if (_mixed) ...[
            conditionEditAction(
                field: '세포 종류 적용',
                keyName: 'cell-name-action',
                value: _nameAction,
                onChanged: (v) => _edit(() => _nameAction = v)),
            const SizedBox(height: 8),
          ],
          Container(
              key: _nameField,
              child: TextField(
                  key: const ValueKey('cell-name-input'),
                  enabled: _nameAction == ConditionEditAction.change,
                  controller: _name,
                  focusNode: _nameFocus,
                  textInputAction: isNativeMobile &&
                          _quantityAction != ConditionEditAction.change
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onEditingComplete: isNativeMobile &&
                          _quantityAction == ConditionEditAction.change
                      ? _densityFocus.requestFocus
                      : null,
                  decoration: InputDecoration(
                      labelText: '세포 종류',
                      hintText: '예: HEK293, HeLa',
                      helperText: _embedded ? null : '필수 입력',
                      errorText: _nameError,
                      errorMaxLines: 2))),
          const SizedBox(height: 12),
          if (_mixed) ...[
            conditionEditAction(
                field: '세포 수치·단위 적용',
                keyName: 'cell-quantity-action',
                value: _quantityAction,
                clearLabel: '수치·단위 해제',
                onChanged: (v) => _edit(() => _quantityAction = v)),
            const SizedBox(height: 8),
          ],
          if (_quantityAction == ConditionEditAction.change) ...[
            Container(
                key: _densityField,
                child: ScientificCellInput(
                    coefficientController: _density,
                    exponentController: _exponent,
                    unit: _unit ?? '',
                    coefficientKey: const ValueKey('cell-density-input'),
                    exponentKey: const ValueKey('cell-exponent-input'),
                    coefficientFocusNode: _densityFocus,
                    errorText: _densityError)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
                onTap: isNativeMobile ? dismissMobileInput : null,
                key: ValueKey('cell-unit-$_unit'),
                initialValue: _unit,
                hint: const Text('단위 선택'),
                isExpanded: true,
                focusNode: _unitFocus,
                decoration: InputDecoration(
                    labelText: '세포 단위',
                    errorText: _unitError,
                    errorMaxLines: 5),
                items: [
                  for (final unit in CellCondition.units)
                    DropdownMenuItem(value: unit, child: Text(unit))
                ],
                onChanged: (value) {
                  if (value != null) {
                    _edit(() => _unit = value);
                  }
                }),
            TextButton.icon(
                key: const ValueKey('convert-seeding-quantity'),
                onPressed: _unit == null ? null : _convertQuantity,
                icon: const Icon(Icons.calculate_outlined),
                label: const Text('파종 부피로 단위 환산')),
          ] else
            Text(_quantityAction == ConditionEditAction.keep
                ? '각 well의 기존 세포 수치·단위를 유지합니다.'
                : '세포 수치·단위를 해제합니다. 세포 종류는 위에서 선택한 방식대로 적용합니다.'),
          const SizedBox(height: 12),
          const Text('단위 선택만으로는 수치가 자동 환산되지 않습니다.'),
          const SizedBox(height: 8),
          if (_mergeError != null)
            Container(
                key: _mergeErrorField,
                child: Text(_mergeError!,
                    key: const ValueKey('cell-partial-error'))),
          if (widget.wells.any((w) => w.cellCondition != null))
            TextButton(
                key: const ValueKey('clear-cell-condition'),
                onPressed: _clear,
                child: const Text('세포 조건 해제')),
        ],
      ),
    );
    if (_embedded) {
      return ConditionEditorPanel(
        kind: 'cell',
        onApply: _apply,
        onReset: _dirty ? () => _edit(_restore) : null,
        saving: _saving,
        preview: preview,
        child: SingleChildScrollView(controller: _scroll, child: fields),
      );
    }
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: ConditionEntrySheet(
        kind: 'cell',
        title: '세포 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
      ),
    );
  }
}
