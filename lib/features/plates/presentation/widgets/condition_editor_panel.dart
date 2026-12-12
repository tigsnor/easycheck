import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the actions in reach even when a short window requires scrolling.
class ConditionEditorPanel extends StatelessWidget {
  const ConditionEditorPanel({
    required this.kind,
    required this.onApply,
    required this.onReset,
    required this.saving,
    required this.child,
    super.key,
  });

  final String kind;
  final VoidCallback onApply;
  final VoidCallback? onReset;
  final bool saving;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS,
              control: true, includeRepeats: false): onApply,
          const SingleActivator(LogicalKeyboardKey.keyS,
              meta: true, includeRepeats: false): onApply,
        },
        child: AbsorbPointer(
          absorbing: saving,
          child: ExcludeFocus(
            excluding: saving,
            child: Column(children: [
              Expanded(child: child),
              const Divider(height: 12),
              Row(children: [
                if (onReset != null)
                  IconButton(
                      key: ValueKey('reset-$kind-condition'),
                      tooltip: '입력 취소 · 저장된 값으로 되돌리기',
                      onPressed: onReset,
                      icon: const Icon(Icons.undo, size: 18)),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('apply-$kind-condition'),
                    onPressed: saving ? null : onApply,
                    child: Text(saving ? '저장 중…' : '선택 well에 적용'),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
}

/// Avoids rendering a long list of chips for every intermediate drag selection.
class ConditionPicker<T extends Object> extends StatelessWidget {
  const ConditionPicker({
    required this.available,
    required this.label,
    required this.onSelected,
    super.key,
  });

  final List<T> available;
  final String Function(T value) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PopupMenuButton<T>(
          tooltip: '이 Plate의 조건 불러오기',
          position: PopupMenuPosition.under,
          itemBuilder: (_) => [
            for (final value in available)
              PopupMenuItem(value: value, child: Text(label(value))),
          ],
          onSelected: onSelected,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              const Icon(Icons.content_paste_outlined, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text('기존 조건 불러오기 (${available.length})',
                    style: Theme.of(context).textTheme.labelLarge),
              ),
              const Icon(Icons.expand_more, size: 18),
            ]),
          ),
        ),
      );
}
