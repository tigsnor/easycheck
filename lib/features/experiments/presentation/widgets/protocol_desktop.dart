import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/experiment.dart';

/// Header and close button come from the workspace dialog. Keep the actions
/// reachable even when a long protocol needs scrolling.
class ProtocolDesktopLayout extends StatelessWidget {
  const ProtocolDesktopLayout({
    super.key,
    required this.child,
    required this.actionKey,
    required this.onApply,
    this.action = '노트에 적용',
    this.hint = '적용한 뒤 실험 노트를 저장하세요.',
  });

  final Widget child;
  final String actionKey, action, hint;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    void apply() => onApply?.call();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): apply,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): apply,
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: child),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(spacing: 12, children: [
              Expanded(
                  child:
                      Text(hint, style: Theme.of(context).textTheme.bodySmall)),
              TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('취소')),
              Tooltip(
                message: 'Ctrl / Cmd + Enter',
                child: FilledButton.icon(
                  key: ValueKey(actionKey),
                  icon: const Icon(Icons.check, size: 18),
                  onPressed: onApply,
                  label: Text(action),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Compare positions in the two drafts. Task identity, including changes
/// between duplicate titles, comes from the persisted IDs.
class ProtocolDesktopComparison extends StatelessWidget {
  const ProtocolDesktopComparison({
    super.key,
    required this.before,
    required this.after,
    required this.sidebar,
    this.controls = const [],
  });

  final List<ExperimentTask> before, after;
  final List<Widget> controls, sidebar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final original = {
      for (var i = 0; i < before.length; i++) before[i].id: i,
    };
    final kept = after.map((t) => t.id).toSet();
    Widget cell(ExperimentTask task, int index, bool previous) {
      final from = original[task.id];
      final removed = previous && !kept.contains(task.id);
      final changes = [
        if (removed) '삭제',
        if (!previous && from == null) '추가',
        if (!previous && from != null) ...[
          if (task.title != before[from].title) '이름 변경',
          if (from != index) '${from + 1}번에서 이동',
        ],
      ];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(task.title),
        if (changes.isNotEmpty)
          Text(changes.join(' · '),
              style: theme.textTheme.labelMedium?.copyWith(
                  color: removed ? colors.error : colors.primary,
                  fontWeight: FontWeight.w700)),
      ]);
    }

    Widget row(Widget index, Widget left, Widget right) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              SizedBox(width: 26, child: index),
              Expanded(child: left),
              Expanded(child: right),
            ]));
    Widget heading(String label) =>
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700));
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 63,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ...controls,
            row(heading('#'), heading('변경 전 ${before.length}개'),
                heading('변경 후 ${after.length}개')),
            for (var i = 0; i < before.length || i < after.length; i++) ...[
              const Divider(height: 1),
              row(
                  Text('${i + 1}'),
                  i < before.length
                      ? cell(before[i], i, true)
                      : const Text('—'),
                  i < after.length
                      ? cell(after[i], i, false)
                      : const Text('—')),
            ],
          ]),
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        flex: 37,
        child: ColoredBox(
          color: colors.surface,
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(20),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: sidebar),
          ),
        ),
      ),
    ]);
  }
}
