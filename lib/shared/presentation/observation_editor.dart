import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/observation.dart';
import 'workspace_dialog.dart';
import 'workspace_form.dart';

const observationMarkerColor = Color(0xff7c3aed);

/// The caller commits the returned record with its own revision and retry path.
Future<Observation?> showObservationEditor(
  BuildContext context, {
  required String target,
  required List<Observation> entries,
  required bool desktop,
  bool readOnly = false,
  String legacyNote = '',
}) {
  const title = '관찰 메모';
  var draft = '';
  return showWorkspaceForm<Observation>(
    context,
    title: title,
    desktop: desktop,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(builder: (context, update) {
      void save() {
        if (readOnly || draft.trim().isEmpty) return;
        Navigator.pop(
            context, Observation(recordedAt: DateTime.now(), text: draft));
      }

      return WorkspaceDraftGuard(
        isDirty: () => draft.trim().isNotEmpty,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS,
                control: true, includeRepeats: false): save,
            const SingleActivator(LogicalKeyboardKey.keyS,
                meta: true, includeRepeats: false): save,
          },
          child: WorkspaceForm(
            desktop: desktop,
            title: title,
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(target, style: Theme.of(context).textTheme.titleMedium),
                  if (!readOnly) ...[
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('observation-input'),
                      autofocus: true,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        hintText: '관찰한 내용을 남겨 주세요',
                        helperText: '저장 시각이 자동으로 기록됩니다.',
                        helperMaxLines: 2,
                      ),
                      onChanged: (value) => update(() => draft = value),
                    ),
                  ],
                  if (entries.isNotEmpty) ObservationHistory(entries: entries),
                  if (legacyNote.trim().isNotEmpty) ...[
                    const Divider(height: 24),
                    const Text('기존 Well 메모'),
                    SelectableText(legacyNote),
                  ],
                ],
              ),
            ),
            actions: [
              if (!desktop || !readOnly)
                TextButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: Text(readOnly ? '닫기' : '취소')),
              if (!readOnly)
                FilledButton.icon(
                  key: const ValueKey('save-observation'),
                  onPressed: draft.trim().isEmpty ? null : save,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('메모 저장'),
                ),
            ],
          ),
        ),
      );
    }),
  );
}

class ObservationHistory extends StatelessWidget {
  const ObservationHistory({required this.entries, super.key});
  final List<Observation> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 24),
      Text('관찰 메모 ${entries.length}건', style: theme.textTheme.titleSmall),
      for (final entry in entries.reversed) ...[
        const SizedBox(height: 10),
        Text(entry.recordedAt.toLocal().toString().split('.').first,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.primary)),
        SelectableText(entry.text),
      ],
    ]);
  }
}
