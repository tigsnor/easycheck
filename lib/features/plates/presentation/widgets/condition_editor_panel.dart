import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../shared/presentation/mobile_input.dart';
import '../../domain/well.dart';

/// Keeps the actions in reach even when a short window requires scrolling.
class ConditionEditorPanel extends StatelessWidget {
  const ConditionEditorPanel({
    required this.kind,
    required this.onApply,
    required this.onReset,
    required this.saving,
    required this.preview,
    required this.child,
    super.key,
  });

  final String kind;
  final VoidCallback onApply;
  final VoidCallback? onReset;
  final bool saving;
  final Widget preview;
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
              preview,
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
    this.quickAccess = false,
    required this.available,
    required this.label,
    required this.onSelected,
    super.key,
  });

  final bool quickAccess;
  final List<T> available;
  final String Function(T value) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: quickAccess && available.length <= 3
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 8, children: [
                  for (final value in available)
                    ActionChip(
                      avatar:
                          const Icon(Icons.content_paste_outlined, size: 16),
                      tooltip: '기존 조건 불러오기',
                      label: Text(label(value)),
                      onPressed: () => onSelected(value),
                    )
                ]))
            : PopupMenuButton<T>(
                onOpened: isNativeMobile ? dismissMobileInput : null,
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

typedef ConditionEdit<T> = T? Function(T?);

/// The same patch used by the save path determines what will actually change.
class ConditionPreview<T extends Object> extends StatelessWidget {
  const ConditionPreview({
    required this.wells,
    required this.inputs,
    required this.read,
    required this.edit,
    super.key,
  });

  final List<Well> wells;
  final List<TextEditingController> inputs;
  final T? Function(Well) read;
  final ConditionEdit<T>? Function() edit;

  String _summary() {
    final apply = edit();
    if (apply == null) return '선택 ${wells.length}칸 · 입력 확인 필요';
    var changed = 0;
    try {
      for (final well in wells) {
        final before = read(well);
        if (apply(before) != before) changed++;
      }
    } on FormatException {
      return '기존 값이 없는 칸을 확인하세요';
    }
    return '변경 $changed칸 · 유지 ${wells.length - changed}칸';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(inputs),
        builder: (context, _) => Text(_summary(),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelLarge),
      );
}

/// Keep the selection and apply button in view while the keyboard is open.
/// On very short landscape screens, let the whole sheet scroll instead.
class ConditionEntrySheet extends StatelessWidget {
  const ConditionEntrySheet({
    required this.kind,
    required this.title,
    required this.wells,
    required this.preview,
    required this.onApply,
    required this.onClose,
    required this.child,
    super.key,
  });
  final String kind, title;
  final List<Well> wells;
  final VoidCallback onApply, onClose;
  final Widget child, preview;

  String get _selection {
    if (wells.length == 1) return wells.single.label;
    final rows = wells.map((w) => w.position.rowIndex).toSet().toList()..sort();
    final cols = wells.map((w) => w.position.columnIndex).toSet().toList()
      ..sort();
    final rectangle =
        (rows.last - rows.first + 1) * (cols.last - cols.first + 1) ==
            wells.length;
    if (rectangle) {
      String label(int row, int col) =>
          '${String.fromCharCode(65 + row)}${col + 1}';
      return '${label(rows.first, cols.first)}–${label(rows.last, cols.last)}';
    }
    return wells.map((w) => w.label).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 4),
      child: Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          Tooltip(
              message: _selection,
              child: Text('${wells.length}칸 · $_selection',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary))),
        ])),
        IconButton(
            key: ValueKey('close-$kind-condition'),
            tooltip: '닫기',
            onPressed: onClose,
            icon: const Icon(Icons.close)),
      ]),
    );
    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        preview,
        const SizedBox(height: 4),
        FilledButton(
            key: ValueKey('apply-$kind-condition'),
            onPressed: onApply,
            child: const Text('선택 well에 적용')),
      ]),
    );
    final form = SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: LayoutBuilder(builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxHeight < 170 + 90 * scale) {
              return SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [header, child, footer]));
            }
            return Column(mainAxisSize: MainAxisSize.min, children: [
              header,
              const Divider(height: 1),
              Flexible(child: SingleChildScrollView(child: child)),
              const Divider(height: 1),
              footer,
            ]);
          }),
        ));
    return mobileFormScroll(form);
  }
}
