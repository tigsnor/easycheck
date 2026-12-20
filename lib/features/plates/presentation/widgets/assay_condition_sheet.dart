import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../shared/presentation/input_range.dart';
import '../../../../shared/presentation/mobile_input.dart';
import '../../../../shared/presentation/workspace_motion.dart';
import '../../domain/assay_condition.dart';
import '../../domain/well.dart';
import 'condition_edit_action.dart';
import 'condition_editor_panel.dart';

class AssayConditionDraft {
  const AssayConditionDraft(this.condition)
      : mediumAction = null,
        vehicleAction = null;
  const AssayConditionDraft.patch(this.condition,
      {required this.mediumAction, required this.vehicleAction});
  final AssayCondition? condition;
  final ConditionEditAction? mediumAction, vehicleAction;
  AssayCondition? applyTo(AssayCondition? existing) {
    if (mediumAction == null) return condition;
    if (mediumAction == ConditionEditAction.keep &&
        vehicleAction == ConditionEditAction.keep) {
      return existing;
    }
    final medium = mediumAction == ConditionEditAction.keep
        ? existing?.medium
        : condition?.medium;
    if (medium == null || medium.isEmpty) {
      throw const FormatException('배지가 없는 well이 있습니다. 배지도 변경해주세요.');
    }
    if (vehicleAction == ConditionEditAction.keep && existing == null) {
      throw const FormatException(
          '용매 조건이 미지정인 well이 있습니다. 용매 조건을 변경하거나 용매 없음을 선택해주세요.');
    }
    final percent = vehicleAction == ConditionEditAction.keep
        ? existing!.vehiclePercent
        : vehicleAction == ConditionEditAction.clear
            ? 0.0
            : condition!.vehiclePercent;
    final vehicle = vehicleAction == ConditionEditAction.keep
        ? existing!.vehicle
        : vehicleAction == ConditionEditAction.clear
            ? null
            : condition!.vehicle;
    return AssayCondition(
        medium: medium, vehicle: vehicle, vehiclePercent: percent);
  }

  String get description => mediumAction == null
      ? condition?.label ?? '해제'
      : '배지 ${mediumAction == ConditionEditAction.keep ? '유지' : '변경'} · 용매 ${vehicleAction == ConditionEditAction.keep ? '유지' : vehicleAction == ConditionEditAction.clear ? '없음(0%)' : '변경'}';
}

class AssayConditionSheet extends StatefulWidget {
  const AssayConditionSheet(
      {required this.wells,
      required this.available,
      this.onApply,
      this.onDirtyChanged,
      this.onDraftChanged,
      super.key});
  final List<Well> wells;
  final List<AssayCondition> available;

  /// When embedded the caller owns persistence and replaces the form on save.
  final Future<bool> Function(AssayConditionDraft draft)? onApply;
  final ValueChanged<bool>? onDirtyChanged;

  /// Null with nonempty text is copy-only. Empty text clears this draft.
  final void Function(AssayConditionDraft? draft, String raw)? onDraftChanged;

  @override
  State<AssayConditionSheet> createState() => _AssayConditionSheetState();
}

class _AssayConditionSheetState extends State<AssayConditionSheet> {
  final _medium = TextEditingController();
  final _percent = TextEditingController();
  final _mediumFocus = FocusNode();
  final _percentFocus = FocusNode();
  final _scroll = ScrollController();
  final _mediumField = GlobalKey();
  final _percentField = GlobalKey();
  final _vehicle = TextEditingController();
  late String _initial;
  bool get _embedded => widget.onApply != null;
  bool _dirty = false;
  String? _lastDraft;
  bool _editing = false;
  bool _saving = false;
  String? _mediumError;
  String? _percentError;
  ConditionEditAction _mediumAction = ConditionEditAction.change;
  ConditionEditAction _vehicleAction = ConditionEditAction.change;
  String? _mergeError;
  final _mergeErrorField = GlobalKey();
  bool _allowPop = false;
  bool _closing = false;

  String get _fingerprint => jsonEncode([
        _medium.text,
        _percent.text,
        _vehicle.text,
        _mediumAction.name,
        _vehicleAction.name
      ]);
  bool get _mixed =>
      widget.wells.map((w) => w.assayCondition).toSet().length > 1;

  @override
  void initState() {
    super.initState();
    _restore();
    _initial = _fingerprint;
    for (final controller in [_medium, _percent, _vehicle]) {
      controller.addListener(_onInput);
    }
  }

  void _onInput() {
    if (_editing) return;
    if (_mediumError != null || _percentError != null || _mergeError != null) {
      final validation = _validate();
      setState(() {
        if (_mediumError != null) _mediumError = validation.primary;
        if (_percentError != null) _percentError = validation.secondary;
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
      _fill(widget.wells.first.assayCondition);
    } else {
      _fill(null);
      _mediumAction = _vehicleAction = ConditionEditAction.keep;
    }
  }

  void _fill(AssayCondition? condition) {
    _mediumAction = ConditionEditAction.change;
    _vehicleAction = condition != null &&
            condition.vehicle == null &&
            condition.vehiclePercent == 0
        ? ConditionEditAction.clear
        : ConditionEditAction.change;
    _mergeError = null;
    _medium.text = condition?.medium ?? '';
    _percent.text = condition?.vehiclePercent.toString() ?? '';
    _vehicle.text = condition?.vehicle ?? '';
    _mediumError = _percentError = null;
  }

  @override
  void dispose() {
    _medium.dispose();
    _percent.dispose();
    _vehicle.dispose();
    _mediumFocus.dispose();
    _percentFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pop([AssayConditionDraft? draft]) async {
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
                title: const Text('배지·용매 조건 입력을 버릴까요?'),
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
              title: const Text('선택한 well의 배지·용매 조건을 해제할까요?'),
              content: Text(
                  '${widget.wells.length}개 well의 배지·용매만 지웁니다. 처리 농도와 결과는 유지됩니다.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('취소')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('배지·용매 조건 해제')),
              ],
            ));
    if (!mounted) return;
    if (clear == true) {
      await _pop(const AssayConditionDraft(null));
    } else {
      _closing = false;
    }
  }

  ({String? primary, String? secondary, AssayConditionDraft? draft})
      _validate() {
    final medium = _medium.text.trim();
    final text = _percent.text.trim();
    final percent = double.tryParse(text);
    final mediumError =
        _mediumAction == ConditionEditAction.change && medium.isEmpty
            ? '배지/버퍼를 입력해주세요.'
            : null;
    final percentError = _vehicleAction != ConditionEditAction.change
        ? null
        : !validPercent(percent)
            ? percentMessage
            : _vehicle.text.trim().isEmpty && percent != 0
                ? '용매 이름이 없으면 비율은 0이어야 합니다. 용매 이름도 확인해주세요.'
                : null;
    if (mediumError != null || percentError != null) {
      return (primary: mediumError, secondary: percentError, draft: null);
    }
    return (
      primary: null,
      secondary: null,
      draft: AssayConditionDraft.patch(
          AssayCondition(
              medium: medium,
              vehiclePercent: _vehicleAction == ConditionEditAction.clear
                  ? 0
                  : percent ?? 0,
              vehicle: _vehicleAction == ConditionEditAction.clear ||
                      _vehicle.text.trim().isEmpty
                  ? null
                  : _vehicle.text.trim()),
          mediumAction: _mediumAction,
          vehicleAction: _vehicleAction)
    );
  }

  String get _rawInput => [
        _mediumAction == ConditionEditAction.keep
            ? '배지 유지'
            : '배지 변경 · ${_medium.text}',
        switch (_vehicleAction) {
          ConditionEditAction.keep => '용매·비율 유지',
          ConditionEditAction.clear => '용매 없음 (0%)',
          ConditionEditAction.change =>
            '용매 변경 · ${_vehicle.text} · ${_percent.text}% v/v',
        },
      ].join('\n');

  String? _mergeProblem(AssayConditionDraft draft) {
    try {
      for (final well in widget.wells) {
        draft.applyTo(well.assayCondition);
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
      _mediumError = validation.primary;
      _percentError = validation.secondary;
      _mergeError = null;
    });
    if (draft == null) {
      (_mediumError != null ? _mediumFocus : _percentFocus).requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final field = (_mediumError != null ? _mediumField : _percentField)
            .currentContext;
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

  @override
  Widget build(BuildContext context) {
    final preview = ConditionPreview<AssayCondition>(
      key: const ValueKey('assay-change-preview'),
      wells: widget.wells,
      inputs: [_medium, _percent, _vehicle],
      read: (well) => well.assayCondition,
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
                child: Text('서로 다른 배지·용매 조건이 선택되었습니다. 바꿀 항목만 선택하세요.')),
          if (widget.available.isNotEmpty)
            ConditionPicker<AssayCondition>(
              key: const ValueKey('reuse-assay-condition'),
              quickAccess: !_embedded,
              available: widget.available,
              label: (condition) => condition.label,
              onSelected: (condition) => _edit(() => _fill(condition)),
            ),
          if (_mixed) ...[
            conditionEditAction(
                field: '배지 적용',
                keyName: 'assay-medium-action',
                value: _mediumAction,
                onChanged: (v) => _edit(() => _mediumAction = v)),
            const SizedBox(height: 8),
          ],
          Container(
              key: _mediumField,
              child: TextField(
                  key: const ValueKey('assay-medium-input'),
                  enabled: _mediumAction == ConditionEditAction.change,
                  controller: _medium,
                  focusNode: _mediumFocus,
                  textInputAction: isNativeMobile &&
                          _vehicleAction != ConditionEditAction.change
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onEditingComplete: isNativeMobile &&
                          _vehicleAction == ConditionEditAction.change
                      ? _percentFocus.requestFocus
                      : null,
                  decoration: InputDecoration(
                      labelText: '배지/버퍼',
                      hintText: '예: DMEM + 10% FBS, PBS',
                      helperText: _embedded ? null : '필수 입력',
                      errorText: _mediumError,
                      errorMaxLines: 2))),
          const SizedBox(height: 12),
          if (_mixed)
            conditionEditAction(
                field: '용매·비율 적용',
                keyName: 'assay-vehicle-action',
                value: _vehicleAction,
                clearLabel: '용매 없음 (0%)',
                onChanged: (v) => _edit(() => _vehicleAction = v))
          else
            Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  key: const ValueKey('assay-no-vehicle'),
                  label: const Text('용매 없음 (0%)'),
                  selected: _vehicleAction == ConditionEditAction.clear,
                  onSelected: (selected) => _edit(() {
                    _percentError = null;
                    _vehicleAction = selected
                        ? ConditionEditAction.clear
                        : ConditionEditAction.change;
                  }),
                )),
          const SizedBox(height: 8),
          if (_vehicleAction == ConditionEditAction.change) ...[
            Container(
                key: _percentField,
                child: mobileRangeField(
                    controller: _percent,
                    focus: _percentFocus,
                    desktop: _embedded,
                    validate: percentRange,
                    builder: (rangeError) => TextField(
                        textInputAction: mobileNext,
                        key: const ValueKey('assay-percent-input'),
                        onChanged: isNativeMobile && !_embedded
                            ? (_) {
                                if (_percentError != null) {
                                  setState(() => _percentError = null);
                                }
                              }
                            : null,
                        controller: _percent,
                        focusNode: _percentFocus,
                        keyboardType: TextInputType.text,
                        decoration: InputDecoration(
                            labelText: '최종 용매 비율 (% v/v)',
                            hintText: '예: 0, 0.1',
                            errorText: _percentError ?? rangeError,
                            errorMaxLines: 3)))),
            const SizedBox(height: 12),
            TextField(
                textInputAction: mobileDone,
                key: const ValueKey('assay-vehicle-input'),
                controller: _vehicle,
                decoration: const InputDecoration(
                    labelText: '용매 이름 (없으면 빈칸)', hintText: '예: DMSO, ethanol')),
          ] else
            Text(_vehicleAction == ConditionEditAction.keep
                ? '각 well의 기존 용매 이름·비율을 유지합니다.'
                : '용매 없음 (0%)으로 기록합니다.'),
          const SizedBox(height: 12),
          const Text('용매 미지정과 용매 없음(0%)은 구분하여 기록합니다.'),
          const SizedBox(height: 8),
          if (_mergeError != null)
            Container(
                key: _mergeErrorField,
                child: Text(_mergeError!,
                    key: const ValueKey('assay-partial-error'))),
          if (widget.wells.any((w) => w.assayCondition != null))
            TextButton(
                key: const ValueKey('clear-assay-condition'),
                onPressed: _clear,
                child: const Text('배지·용매 조건 해제')),
        ],
      ),
    );
    if (_embedded) {
      return ConditionEditorPanel(
        kind: 'assay',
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
        kind: 'assay',
        title: '배지·용매 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
      ),
    );
  }
}
