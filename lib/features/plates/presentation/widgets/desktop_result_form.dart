import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/well.dart';

/// The editor keys this draft by the selected well and confirmed Plate snapshot.
/// Only the editor may move the selection, after [onSave] succeeds.
class DesktopResultForm extends StatefulWidget {
  const DesktopResultForm({
    required this.well,
    required this.onSave,
    required this.onDirtyChanged,
    required this.valueFocus,
    required this.defaultUnit,
    required this.hasNext,
    super.key,
  });

  final Well well;
  final Future<bool> Function(Well updated) onSave;
  final ValueChanged<bool> onDirtyChanged;
  final FocusNode valueFocus;
  final String defaultUnit;
  final bool hasNext;

  @override
  State<DesktopResultForm> createState() => _DesktopResultFormState();
}

class _DesktopResultFormState extends State<DesktopResultForm> {
  late final TextEditingController _value, _unit;
  late String _initialValue, _initialUnit;
  bool _saving = false;
  bool _dirty = false;
  String? _valueError, _unitError;

  @override
  void initState() {
    super.initState();
    final well = widget.well;
    _initialValue = well.resultValue?.toString() ?? '';
    // A measurement without a unit must not inherit the last entered unit.
    _initialUnit =
        well.resultUnit ?? (well.resultValue == null ? widget.defaultUnit : '');
    _value = TextEditingController(text: _initialValue);
    _unit = TextEditingController(text: _initialUnit);
  }

  @override
  void dispose() {
    _value.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _changed() {
    final dirty = _value.text != _initialValue || _unit.text != _initialUnit;
    if (_dirty == dirty && _valueError == null && _unitError == null) return;
    final notify = _dirty != dirty;
    setState(() {
      _dirty = dirty;
      _valueError = _unitError = null;
    });
    if (notify) widget.onDirtyChanged(dirty);
  }

  void _reset() {
    _value.text = _initialValue;
    _unit.text = _initialUnit;
    _changed();
    widget.valueFocus.requestFocus();
  }

  Future<bool> _confirmOverwrite(Well before, Well after) async {
    String format(Well well) =>
        '${well.resultValue} ${well.resultUnit ?? '(단위 없음)'}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${before.label} 결과를 변경할까요?'),
        content: Text('기존 값  ${format(before)}\n새 값  ${format(after)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('계속 편집'),
          ),
          FilledButton(
            key: const ValueKey('confirm-desktop-overwrite'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('변경 후 저장'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _save() async {
    if (_saving) return;
    final value = double.tryParse(_value.text.trim());
    if (value == null || !value.isFinite) {
      setState(() => _valueError = '유한한 숫자를 입력해 주세요.');
      widget.valueFocus.requestFocus();
      return;
    }
    final unit = _unit.text.trim();
    if (unit.runes.length > 64) {
      setState(() => _unitError = '단위는 64자까지 입력할 수 있습니다.');
      return;
    }
    final before = widget.well;
    final after = before.copyWith(
        resultValue: value, resultUnit: unit.isEmpty ? null : unit);
    setState(() {
      _saving = true;
      _valueError = _unitError = null;
    });
    try {
      if (before.resultValue != null &&
          (before.resultValue != value || (before.resultUnit ?? '') != unit)) {
        if (!await _confirmOverwrite(before, after) || !mounted) return;
      }
      final saved = await widget.onSave(after);
      if (!mounted) return;
      if (!saved) {
        _valueError = '저장되지 않았습니다. 입력값을 유지했습니다.';
        return;
      }
      _initialValue = _value.text;
      _initialUnit = _unit.text;
      _changed();
    } on Object {
      if (mounted) _valueError = '저장하지 못했습니다. 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS,
              control: true, includeRepeats: false): _save,
          const SingleActivator(LogicalKeyboardKey.keyS,
              meta: true, includeRepeats: false): _save,
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('desktop-result-value'),
              controller: _value,
              focusNode: widget.valueFocus,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                  signed: true, decimal: true),
              onChanged: (_) => _changed(),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: '측정값',
                hintText: '예: 0.25',
                errorText: _valueError,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('desktop-result-unit'),
              controller: _unit,
              enabled: !_saving,
              onChanged: (_) => _changed(),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: '단위',
                hintText: '선택 입력',
                errorText: _unitError,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('desktop-result-save'),
              onPressed: _saving ? null : _save,
              icon: Icon(
                  widget.hasNext ? Icons.arrow_forward : Icons.save_outlined,
                  size: 18),
              label: Text(_saving
                  ? '저장 중…'
                  : widget.hasNext
                      ? '저장 후 다음 칸'
                      : '저장'),
            ),
            if (_dirty)
              TextButton(
                key: const ValueKey('desktop-result-reset'),
                onPressed: _saving ? null : _reset,
                child: const Text('입력 되돌리기'),
              ),
          ],
        ),
      );
}
