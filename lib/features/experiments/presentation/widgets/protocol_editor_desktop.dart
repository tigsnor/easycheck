part of 'protocol_editor_screen.dart';

extension _DesktopProtocolEditor on _ProtocolEditorScreenState {
  double get _rowExtent => MediaQuery.textScalerOf(context).scale(16) + 42;

  Widget _desktopEditor(bool editable) {
    if (!editable) {
      return const Center(child: Text('완료·보관 실험은 잠금을 해제한 뒤 편집해주세요.'));
    }
    final colors = Theme.of(context).colorScheme;
    return ProtocolDesktopLayout(
      actionKey: 'apply-protocol-draft',
      onApply: _tasks.isEmpty ? null : _apply,
      hint: ProtocolEditing.requiresReason(widget.experiment)
          ? '적용 후 노트를 저장할 때 변경 사유를 입력하세요.'
          : '적용 후 노트를 저장하세요. 예정 시간과 알림 설정은 유지됩니다.',
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 45,
          child: ColoredBox(
            color: colors.surface,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                    child: Row(children: [
                      Expanded(
                          child: Text('단계 순서 ${_tasks.length}개',
                              style: Theme.of(context).textTheme.titleMedium)),
                      OutlinedButton.icon(
                        key: const ValueKey('protocol-add-task'),
                        onPressed: _add,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('단계 추가'),
                      ),
                    ]),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      scrollController: _scroll,
                      buildDefaultDragHandles: false,
                      itemExtent: _rowExtent,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _tasks.length,
                      itemBuilder: (_, index) => _stepRow(index),
                      onReorderItem: (from, to) => _move(from, to - from),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('왼쪽 손잡이를 끌어 순서를 바꾸세요.',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ]),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 55,
          child: _tasks.isEmpty
              ? const Center(child: Text('단계 추가를 눌러 첫 단계를 만드세요.'))
              : _selectedDetails(_tasks[_selected]),
        ),
      ]),
    );
  }

  Widget _stepRow(int index) {
    final task = _tasks[index];
    final selected = index == _selected;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('protocol-row-${task.id}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color:
            selected ? colors.primaryContainer : colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
                color: selected ? colors.primary : colors.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              ReorderableDragStartListener(
                key: ValueKey('protocol-drag-${task.id}'),
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Tooltip(
                    message: '끌어서 순서 변경',
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(Icons.drag_indicator,
                          size: 20, color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  selected: selected,
                  child: InkWell(
                    onTap: () => _selectTask(index),
                    child: Row(spacing: 10, children: [
                      Text('${index + 1}',
                          style: TextStyle(
                              color: colors.primary,
                              fontWeight: FontWeight.w700)),
                      Expanded(
                        child: ValueListenableBuilder(
                          valueListenable: _titles[task.id]!,
                          builder: (context, value, child) => Text(
                            value.text.trim().isEmpty ? '이름 미입력' : value.text,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              color: value.text.trim().isEmpty
                                  ? colors.error
                                  : null,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      if (ProtocolEditing.hasExecution(task))
                        const Tooltip(
                            message: '수행 기록이 있어 삭제할 수 없습니다.',
                            child: Icon(Icons.history, size: 18)),
                      const SizedBox(width: 2),
                    ]),
                  ),
                ),
              ),
            ]),
      ),
    );
  }

  Widget _selectedDetails(ExperimentTask task) {
    final theme = Theme.of(context);
    final recorded = ProtocolEditing.hasExecution(task);
    final last = _tasks.length == 1;
    return SingleChildScrollView(
      key: ValueKey('protocol-details-${task.id}'),
      primary: false,
      padding: const EdgeInsets.all(24),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            Text('${_selected + 1}번 단계', style: theme.textTheme.titleLarge),
            Container(
              key: _keys[task.id],
              child: TextField(
                key: ValueKey('protocol-title-${task.id}'),
                controller: _titles[task.id],
                focusNode: _focus[task.id],
                maxLines: 3,
                minLines: 1,
                onChanged: (value) => _clearInvalidTitle(task.id, value),
                decoration: InputDecoration(
                  labelText: '단계 이름',
                  errorText: _invalidId == task.id ? '단계 이름을 입력해주세요.' : null,
                ),
              ),
            ),
            Wrap(spacing: 16, runSpacing: 8, children: [
              Text(
                  '예정 시간 ${task.plannedMinutes == null ? '미지정' : '${task.plannedMinutes}분'}'),
              Text('알림 ${task.reminderEnabled ? '켜짐' : '꺼짐'}'),
            ]),
            Wrap(spacing: 8, runSpacing: 6, children: [
              OutlinedButton.icon(
                  key: ValueKey('protocol-up-${task.id}'),
                  onPressed: _selected == 0 ? null : () => _move(_selected, -1),
                  icon: const Icon(Icons.arrow_upward, size: 16),
                  label: const Text('위로 이동')),
              OutlinedButton.icon(
                  key: ValueKey('protocol-down-${task.id}'),
                  onPressed: _selected == _tasks.length - 1
                      ? null
                      : () => _move(_selected, 1),
                  icon: const Icon(Icons.arrow_downward, size: 16),
                  label: const Text('아래로 이동')),
            ]),
            const Divider(height: 1),
            Row(spacing: 12, children: [
              Expanded(
                  child: Text(
                recorded
                    ? '수행 기록이 있어 삭제할 수 없습니다. 실행 탭에서 단계 생략을 사용하세요.'
                    : last
                        ? '단계는 최소 1개 유지해야 합니다.'
                        : '수행 전 단계만 삭제할 수 있습니다.',
                style: theme.textTheme.bodySmall,
              )),
              TextButton.icon(
                key: ValueKey('protocol-delete-${task.id}'),
                style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error),
                onPressed: recorded || last ? null : () => _delete(task),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('삭제'),
              ),
            ]),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ]),
    );
  }
}
