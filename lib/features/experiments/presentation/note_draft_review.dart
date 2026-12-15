part of 'experiment_detail_screen.dart';

enum _NoteReload { discard, compare }

// Use the same write guard as a rejected save when the user closes a
// comparison. The previous draft is still on screen and can be edited.
class _UnresolvedNoteReview implements ExperimentWriteConflict {
  const _UnresolvedNoteReview();
}

extension _NoteDraftReview on _ExperimentDetailScreenState {
  // Only scalar text can be replayed independently. Structural changes
  // carry their own history, validations and timestamps.
  bool get _canCompareText {
    if (_pendingTask != null || _pendingProtocolRevision != null) return false;
    final original = jsonDecode(_savedFingerprint) as Map;
    final current = jsonDecode(_fingerprint()) as Map;
    for (final field in [
      'title',
      'project',
      'researcher',
      'cellCount',
      'notes'
    ]) {
      original.remove(field);
      current.remove(field);
    }
    return jsonEncode(original) == jsonEncode(current);
  }

  Future<_NoteReload?> _confirmNoteReload() {
    final compare = _canCompareText;
    final desktop = widget.exitGuard != null;
    const title = '최신 실험 노트를 불러올까요?';
    return showWorkspaceForm<_NoteReload>(
      context,
      desktop: desktop,
      title: title,
      builder: (context) => WorkspaceForm(
        desktop: desktop,
        title: title,
        content: Text(compare
            ? '현재 화면에서 내 입력을 보관한 채 최신 기록과 비교하고, 복구할 항목을 고를 수 있습니다.'
            : '단계·상태·유형·자원 변경이 포함된 경우 개별 복구를 지원하지 않습니다. 불러오면 이번 미저장 변경을 폐기합니다.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('계속 편집')),
          TextButton(
              key: const ValueKey('confirm-reload-cloud-note'),
              onPressed: () => Navigator.pop(context, _NoteReload.discard),
              child: const Text('폐기하고 불러오기')),
          if (compare)
            FilledButton(
                key: const ValueKey('compare-reload-cloud-note'),
                onPressed: () => Navigator.pop(context, _NoteReload.compare),
                child: const Text('내 입력 보관하고 비교')),
        ],
      ),
    );
  }

  Future<Map<TextEditingController, String>?> _reviewNoteDraft(
      Experiment latest) async {
    final original = _persistedExperiment;
    final fields = [
      ('title', '실험 제목', _titleController, original.title, latest.title),
      (
        'project',
        '프로젝트',
        _projectController,
        original.projectName ?? '',
        latest.projectName ?? ''
      ),
      (
        'researcher',
        '담당자',
        _researcherController,
        original.researcher ?? '',
        latest.researcher ?? ''
      ),
      (
        'cellCount',
        '세포 정보 · 노트 참고용',
        _cellCountController,
        original.cellCountLabel ?? '',
        latest.cellCountLabel ?? ''
      ),
      ('notes', '실행·관찰 메모', _notesController, original.notes, latest.notes),
    ]..removeWhere((field) =>
        field.$3.text.trim() == field.$4.trim() ||
        field.$3.text.trim() == field.$5.trim());
    // A previous save might have succeeded despite a lost response.
    if (fields.isEmpty) return {};
    // The other device may have completed the note while we were editing.
    // Never merge a stale draft into a lock or a newer correction session.
    final canRestore = !latest.isReadOnly &&
        latest.revisions
                .where((r) => r.summary == '완료 후 정정 시작')
                .lastOrNull
                ?.id ==
            original.revisions
                .where((r) => r.summary == '완료 후 정정 시작')
                .lastOrNull
                ?.id;
    final selected = <TextEditingController, String>{};
    final desktop = widget.exitGuard != null;
    const title = '내 입력과 최신 기록 비교';
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SelectableText(
              '$label  ·  ${value.trim().isEmpty ? '빈칸' : value}'),
        );

    return showWorkspaceForm<Map<TextEditingController, String>>(
      context,
      desktop: desktop,
      title: title,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => WorkspaceForm(
          desktop: desktop,
          title: title,
          content: SizedBox(
            width: 520,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(canRestore
                    ? '내 입력 중 복구할 항목을 고르세요. 선택하지 않은 항목은 서버 값으로 바뀝니다. 복구 후 저장을 눌러야 서버에 반영됩니다.'
                    : '노트가 완료·보관되었거나 새 정정이 시작되어 이전 입력을 적용할 수 없습니다. 필요한 내용은 먼저 복사해 주세요.'),
                for (final (id, label, field, before, server) in fields) ...[
                  const Divider(height: 24),
                  if (!canRestore)
                    Text(label, style: Theme.of(context).textTheme.titleMedium)
                  else
                    CheckboxListTile(
                      key: ValueKey('restore-note-$id'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('$label 복구'),
                      subtitle: before == server
                          ? null
                          : Text('다른 기기에서도 변경됨',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                      value: selected.containsKey(field),
                      onChanged: (checked) => update(() {
                        if (checked == true) {
                          selected[field] = field.text;
                        } else {
                          selected.remove(field);
                        }
                      }),
                    ),
                  if (before != server) line('이전 값', before),
                  line('최신 서버 값', server),
                  line('내 입력', field.text),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('계속 편집')),
            TextButton(
                key: const ValueKey('restore-note-server-only'),
                onPressed: () =>
                    Navigator.pop(context, <TextEditingController, String>{}),
                child: const Text('서버 값만 사용')),
            if (canRestore)
              FilledButton(
                  key: const ValueKey('restore-note-selected'),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(context, selected),
                  child: Text('선택한 입력 복구 (${selected.length})')),
          ],
        ),
      ),
    );
  }
}
