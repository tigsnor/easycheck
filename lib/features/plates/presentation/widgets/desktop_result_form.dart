import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../shared/presentation/workspace_layout.dart';

import '../../domain/well.dart';
import 'result_overwrite_dialog.dart';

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
    this.onDraftChanged,
    this.reviewUnitChangesOnSave = false,
    super.key,
  });

  final Well well;
  final Future<bool> Function(Well updated) onSave;
  final ValueChanged<bool> onDirtyChanged;
  final void Function(Well well, String value, String unit, bool dirty)?
      onDraftChanged;
  final FocusNode valueFocus;
  final String defaultUnit;
  final bool hasNext;
  final bool reviewUnitChangesOnSave;

  @override
  State<DesktopResultForm> createState() => _DesktopResultFormState();
}

class _DesktopResultFormState extends State<DesktopResultForm> {
  late final TextEditingController _value, _unit;
  final _unitFocus = FocusNode();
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
    _unitFocus.dispose();
    super.dispose();
  }

  void _changed() {
    final dirty = _value.text != _initialValue || _unit.text != _initialUnit;
    widget.onDraftChanged?.call(widget.well, _value.text, _unit.text, dirty);
    if (_dirty == dirty && _valueError == null && _unitError == null) return;
    final notify = _dirty != dirty;
    setState(() {
      _dirty = dirty;
      _valueError = null;
      if (_unit.text.trim().runes.length <= 64) _unitError = null;
    });
    if (notify) widget.onDirtyChanged(dirty);
  }

  void _reset() {
    _value.text = _initialValue;
    _unit.text = _initialUnit;
    _changed();
    widget.valueFocus.requestFocus();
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
      _unitFocus.requestFocus();
      return;
    }
    final before = widget.well;
    final after = before.copyWith(
        resultValue: value,
        resultUnit: unit == (before.resultUnit ?? '')
            ? before.resultUnit
            : unit.isEmpty
                ? null
                : unit);
    setState(() {
      _saving = true;
      _valueError = _unitError = null;
    });
    try {
      if (needsResultConfirmation(before, after,
          reviewUnitChangesOnSave: widget.reviewUnitChangesOnSave)) {
        final confirmed = await confirmResultOverwrite(context,
            before: before,
            after: after,
            confirmKey: const ValueKey('confirm-desktop-overwrite'));
        if (!confirmed || !mounted) return;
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
        child: LayoutBuilder(builder: (context, space) {
          final compact = WorkspaceLayout.compactForm(context);
          final value = TextField(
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
          );
          final unit = TextField(
            key: const ValueKey('desktop-result-unit'),
            controller: _unit,
            focusNode: _unitFocus,
            enabled: !_saving,
            onChanged: (_) => _changed(),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: '단위',
              hintText: '단위 없음',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              errorText: _unitError,
              errorMaxLines: 2,
            ),
          );
          final save = FilledButton.icon(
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
          );
          final reset = TextButton(
            key: const ValueKey('desktop-result-reset'),
            onPressed: _saving ? null : _reset,
            child: const Text('입력 되돌리기'),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flex(
                direction: compact ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: compact
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.stretch,
                mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                spacing: 12,
                children: [
                  Flexible(flex: compact ? 3 : 0, child: value),
                  Flexible(flex: compact ? 2 : 0, child: unit),
                ],
              ),
              const SizedBox(height: 12),
              if (compact && _dirty)
                Row(children: [
                  Expanded(child: save),
                  const SizedBox(width: 8),
                  if (space.maxWidth <
                      MediaQuery.textScalerOf(context).scale(340))
                    IconButton(
                      key: const ValueKey('desktop-result-reset'),
                      tooltip: '입력 되돌리기',
                      onPressed: _saving ? null : _reset,
                      icon: const Icon(Icons.undo),
                    )
                  else
                    reset,
                ])
              else ...[
                save,
                if (_dirty) reset,
              ],
            ],
          );
        }),
      );
}
