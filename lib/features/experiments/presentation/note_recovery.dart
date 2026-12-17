part of 'experiment_detail_screen.dart';

typedef _RecoveryField = ({
  String label,
  String server,
  String mine,
  bool allowed,
  VoidCallback restore,
});

/// Persist only editable settings. Execution records, observations, revision
/// history and timestamps are always taken from the loaded server note.
Map<String, Object?> _editableSettings(ExperimentStatus status, String type,
        List<ExperimentTask> tasks, List<ExperimentResource> resources) =>
    {
      'status': status.name,
      'type': type,
      'tasks': [
        for (final task in tasks)
          {
            'id': task.id,
            'title': task.title,
            'plannedMinutes': task.plannedMinutes,
            'reminderEnabled': task.reminderEnabled,
          }
      ],
      'resources': [for (final resource in resources) resource.toJson()],
    };

String _describeSettings(Map<String, Object?> settings) {
  final status = switch (settings['status']) {
    null => null,
    'draft' => '초안',
    'planned' => '계획됨',
    'inProgress' => '진행 중',
    'correcting' => '정정 중',
    'completed' => '완료',
    'archived' => '보관됨',
    _ => throw const FormatException(),
  };
  final tasks = settings['tasks'] as List? ?? const [];
  final resources = settings['resources'] as List? ?? const [];
  return [
    if (settings.containsKey('type')) '유형 · ${settings['type']}',
    if (status != null) '상태 · $status',
    for (final (index, task) in tasks.indexed)
      '${index + 1}. ${task['title']}${task['plannedMinutes'] == null ? '' : ' · ${task['plannedMinutes']}분'}${task['reminderEnabled'] == true ? ' · 알림' : ''}',
    if (settings.containsKey('tasks') && tasks.isEmpty) '단계 없음',
    if (settings.containsKey('resources') && resources.isEmpty) '등록한 시약·장비 없음',
    for (final resource in resources)
      [
        resource['type'] == 'reagent' ? '시약' : '장비',
        resource['name'],
        resource['manufacturer'],
        resource['catalogOrModel'],
        resource['lotOrSerial'],
        resource['note'],
      ].where((value) => value != '').join(' · '),
  ].join('\n');
}

extension _NoteRecovery on _ExperimentDetailScreenState {
  bool get _hasNoteRecovery =>
      widget.recovery?.active == true &&
      (_noteRecoveries.isNotEmpty || widget.recovery!.failed.value);

  Map<String, (String, TextEditingController, String)>
      get _recoveryControllers => {
            'title': ('실험 제목', _titleController, _persistedExperiment.title),
            'project': (
              '프로젝트',
              _projectController,
              _persistedExperiment.projectName ?? ''
            ),
            'researcher': (
              '담당자',
              _researcherController,
              _persistedExperiment.researcher ?? ''
            ),
            'cellCount': (
              '세포 정보',
              _cellCountController,
              _persistedExperiment.cellCountLabel ?? ''
            ),
            'notes': ('실행·관찰 메모', _notesController, _persistedExperiment.notes),
          };

  String? get _correctionKey => _persistedExperiment.revisions
      .where((r) => r.summary == '완료 후 정정 시작')
      .lastOrNull
      ?.id;

  String get _recoveryBaseline =>
      sha256.convert(utf8.encode(_savedFingerprint)).toString();

  Future<void> _writeNoteRecovery() async {
    final journal = widget.recovery;
    if (journal == null || !journal.active || !_cloudSync) return;
    // A review temporarily sets completed. Never persist the temporary status.
    if (!_isLocked &&
        (_status == ExperimentStatus.completed ||
            _status == ExperimentStatus.archived)) {
      return;
    }
    final original = _persistedExperiment;
    final text = {
      for (final MapEntry(key: id, value: (_, field, before))
          in _recoveryControllers.entries)
        if (field.text.trim() != before.trim()) id: field.text.trim(),
    };
    final before = _editableSettings(original.status, original.experimentType,
        original.tasks, original.resources);
    final changes =
        _editableSettings(_status, _experimentType, _tasks, _resources)
          ..removeWhere(
              (key, value) => jsonEncode(value) == jsonEncode(before[key]));
    // Caret changes also trigger the controller's listener. Compare the small
    // patch rather than repeatedly encoding the full execution history.
    final fingerprint = (_savedFingerprint, jsonEncode([text, changes]));
    if (_lastRecovery == fingerprint && !journal.failed.value) return;
    _lastRecovery = fingerprint;
    if (_isLocked || (text.isEmpty && changes.isEmpty)) {
      await journal.clear();
      return;
    }
    await journal.put({
      'noteVersion': 1,
      'created': original.createdAt.toUtc().toIso8601String(),
      'correction': _correctionKey,
      'text': text,
      if (changes.isNotEmpty) ...{
        'baseline': _recoveryBaseline,
        'structure': changes,
      },
    });
  }

  Future<void> _readNoteRecoveries() async {
    final journal = widget.recovery;
    if (journal == null || !_cloudSync) return;
    final drafts = await journal.pending();
    if (!mounted || journal != widget.recovery || !journal.active) return;
    _noteRecoveries = drafts;
    _refreshRecoveryNotice();
  }

  Widget _recoveryNotice() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.recovery!.failed.value)
          Text('이 기기의 임시 저장을 확인할 수 없습니다. 화면을 닫기 전에 서버에 저장해 주세요.',
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_noteRecoveries.isNotEmpty)
          Card(
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(children: [
                    const Icon(Icons.restore, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                        child:
                            Text('이 기기에 남은 노트 초안 ${_noteRecoveries.length}건')),
                    TextButton(
                      key: const ValueKey('review-note-recovery'),
                      onPressed: _isSaving || _isReloading || _reviewingRecovery
                          ? null
                          : _reviewRecovery,
                      child: const Text('확인하기'),
                    ),
                  ]))),
      ],
    );
  }

  Future<RecoveryDraft?> _chooseRecovery() async {
    if (_noteRecoveries.length == 1) return _noteRecoveries.first;
    const title = '남은 노트 초안';
    final desktop = widget.exitGuard != null;
    return showWorkspaceForm<RecoveryDraft>(context,
        desktop: desktop,
        title: title,
        builder: (context) => WorkspaceForm(
              desktop: desktop,
              title: title,
              content: SizedBox(
                  width: 460,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final (index, draft) in _noteRecoveries.indexed)
                      ListTile(
                        title: Text(draft.corrupt
                            ? '읽을 수 없는 초안'
                            : _dateTimeLabel(draft.updatedAt)),
                        subtitle: Text('초안 ${index + 1}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(context, draft),
                      ),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('닫기'))
              ],
            ));
  }

  // Restoring definitions must go through the same validation and subsequent
  // review as normal editing. No execution fields are accepted from storage.
  VoidCallback _settingsChange(Map<String, Object?> data) {
    final type = data['type'] as String;
    final status = ExperimentStatus.values.byName(data['status'] as String);
    if (!const {'CCK-8', 'MTT', 'ELISA', 'Dose-response', 'Custom'}
            .contains(type) ||
        status == ExperimentStatus.completed ||
        status == ExperimentStatus.archived ||
        (status == ExperimentStatus.correcting) != _isCorrecting) {
      throw const FormatException();
    }
    final existing = {for (final task in _tasks) task.id: task};
    final tasks = [
      for (final raw in data['tasks'] as List)
        (existing[raw['id']] ??
                ExperimentTask(
                    id: raw['id'] as String, title: raw['title'] as String))
            .copyWith(
                title: raw['title'] as String,
                plannedMinutes: raw['plannedMinutes'] as int?,
                reminderEnabled: raw['reminderEnabled'] as bool),
    ];
    if (tasks.isNotEmpty || _tasks.isNotEmpty) {
      ProtocolEditing.validate(_persistedExperiment, tasks,
          preserveSettings: false);
    }
    final resources = [
      for (final raw in data['resources'] as List)
        ExperimentResource.fromJson(raw as Map<String, Object?>),
    ];
    final ids = <String>{};
    if (resources.any((r) =>
            r.id.trim().isEmpty || !ids.add(r.id) || r.name.trim().isEmpty) ||
        jsonEncode(_editableSettings(status, type, tasks, resources)) !=
            jsonEncode(data)) {
      throw const FormatException();
    }
    return () {
      _typeFieldEpoch++;
      _experimentType = type;
      _status = status;
      _tasks = tasks;
      _resources = resources;
    };
  }

  Map<String, _RecoveryField> _recoveryFields(RecoveryDraft draft) {
    final data = draft.data;
    if (draft.corrupt ||
        data['noteVersion'] != 1 ||
        data['created'] !=
            _persistedExperiment.createdAt.toUtc().toIso8601String()) {
      throw const FormatException();
    }
    final fields = <String, _RecoveryField>{};
    final controllers = _recoveryControllers;
    final text = data['text'] as Map<String, Object?>;
    for (final entry in text.entries) {
      final (label, field, _) = controllers[entry.key]!;
      final mine = entry.value as String;
      fields[entry.key] = (
        label: label,
        server: field.text.trim(),
        mine: mine,
        allowed: true,
        restore: () => field.text = mine
      );
    }
    final settings = data['structure'] as Map<String, Object?>?;
    if (settings != null) {
      final server =
          _editableSettings(_status, _experimentType, _tasks, _resources);
      final previous = Map.of(server)
        ..removeWhere((key, _) => !settings.containsKey(key));
      final allow = data['baseline'] == _recoveryBaseline &&
          !_isLocked &&
          !_hasUnsavedChanges;
      fields['structure'] = (
        label: [
          if (settings.containsKey('type')) '유형',
          if (settings.containsKey('status')) '상태',
          if (settings.containsKey('tasks')) '단계 구성',
          if (settings.containsKey('resources')) '시약 및 장비',
        ].join(' · '),
        server: _describeSettings(previous),
        mine: _describeSettings(settings),
        allowed: allow,
        restore: allow ? _settingsChange({...server, ...settings}) : () {},
      );
    }
    if (fields.isEmpty) throw const FormatException();
    return fields;
  }

  bool get _canRecoverNote =>
      !_isLocked &&
      !_isReloading &&
      !_isSaving &&
      !_hasUnsavedChanges &&
      _saveError == null;

  Future<void> _reviewRecovery() async {
    if (_reviewingRecovery || _isSaving || _isReloading) return;
    final journal = widget.recovery!;
    _reviewingRecovery = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final draft = await _chooseRecovery();
      bool valid() => mounted && journal == widget.recovery && journal.active;
      if (draft == null || !valid()) return;
      if ((!draft.corrupt && !await journal.isCurrent(draft)) || !valid()) {
        if (valid()) await _readNoteRecoveries();
        return;
      }
      if (!mounted) return;
      final baseline = _savedFingerprint;
      final sameSession = _correctionKey == draft.data['correction'] &&
          (!_isCorrecting || _correctionKey != null);
      Map<String, _RecoveryField> fields;
      try {
        fields = _recoveryFields(draft);
      } on Object {
        fields = {};
      }
      final available = {
        if (_canRecoverNote && sameSession)
          for (final entry in fields.entries)
            if (entry.value.allowed && entry.value.mine != entry.value.server)
              entry.key,
      };
      final chosen = <String>{};
      const title = '노트 초안 확인';
      final desktop = widget.exitGuard != null;
      final apply = await showWorkspaceForm<bool>(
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!draft.corrupt)
                      Text('${_dateTimeLabel(draft.updatedAt)} · 이 기기에서 임시 저장'),
                    const SizedBox(height: 8),
                    Text(fields.isEmpty
                        ? '초안 내용을 읽을 수 없습니다. 서버 기록은 변경되지 않습니다.'
                        : _isLocked || !sameSession
                            ? '완료·보관되었거나 새 정정이 시작된 노트입니다. 필요한 내용만 복사해 주세요.'
                            : !_canRecoverNote
                                ? '작성 중인 입력을 먼저 저장한 뒤 다시 확인해 주세요.'
                                : '선택한 항목만 편집 화면으로 가져옵니다. 서버에 반영하려면 복구 후 저장을 눌러 주세요.'),
                    for (final MapEntry(key: id, value: field)
                        in fields.entries) ...[
                      const Divider(height: 24),
                      if (available.contains(id))
                        CheckboxListTile(
                          key: ValueKey('recover-note-$id'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(field.label),
                          value: chosen.contains(id),
                          onChanged: (value) => update(() {
                            if (value == true) {
                              chosen.add(id);
                            } else {
                              chosen.remove(id);
                            }
                          }),
                        )
                      else
                        Text(field.label,
                            style: Theme.of(context).textTheme.titleMedium),
                      if (field.server == field.mine)
                        const Text('현재 값과 같습니다.')
                      else if (!field.allowed && _canRecoverNote)
                        const Text('원래 기록이 변경되어 구성은 복사만 할 수 있습니다.'),
                      if (field.server != field.mine)
                        reviewValue(
                            '현재 값  ·  ${field.server.isEmpty ? '빈칸' : field.server}'),
                      reviewValue(
                          '기기 초안  ·  ${field.mine.isEmpty ? '빈칸' : field.mine}'),
                    ],
                  ],
                )),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('나중에')),
              TextButton(
                key: const ValueKey('discard-note-recovery'),
                onPressed: () => Navigator.pop(context, false),
                child: const Text('초안 삭제'),
              ),
              if (available.isNotEmpty)
                FilledButton(
                  key: const ValueKey('apply-note-recovery'),
                  onPressed: chosen.isEmpty
                      ? null
                      : () => Navigator.pop(context, true),
                  child: Text('선택한 입력 복구 (${chosen.length})'),
                ),
            ],
          ),
        ),
      );
      if (!mounted || apply == null || !valid()) return;
      if (!apply) {
        final discard = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                  title: const Text('이 초안을 삭제할까요?'),
                  content: const Text('이 기기에 남은 초안만 삭제합니다. 서버 기록은 유지됩니다.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('취소')),
                    FilledButton(
                        key: const ValueKey('confirm-discard-note-recovery'),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('삭제')),
                  ],
                ));
        if (!valid() || discard != true) return;
      } else {
        if (!await journal.isCurrent(draft) ||
            !valid() ||
            !_canRecoverNote ||
            _savedFingerprint != baseline) {
          if (valid()) await _readNoteRecoveries();
          return;
        }
        _restoringNote = true;
        try {
          for (final id in chosen) {
            fields[id]!.restore();
          }
          _titleError = null;
          _section = chosen.length == 1 && chosen.contains('notes') ? 1 : 0;
        } finally {
          _restoringNote = false;
        }
        _refreshRecoveryNotice();
        final restored = _fingerprint();
        await _writeNoteRecovery();
        // Never remove the source before this editor's copy is durable.
        // A partially selected draft stays available for its other fields.
        if (!valid() ||
            journal.failed.value ||
            _fingerprint() != restored ||
            fields.entries.any((f) =>
                !chosen.contains(f.key) && f.value.server != f.value.mine)) {
          return;
        }
      }
      await journal.dismiss(draft);
      if (valid()) await _readNoteRecoveries();
    } finally {
      _reviewingRecovery = false;
      if (mounted) _refreshRecoveryNotice();
    }
  }
}
