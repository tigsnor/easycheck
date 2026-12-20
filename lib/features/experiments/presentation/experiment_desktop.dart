part of 'experiment_detail_screen.dart';

const _noteHeading = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
const _noteDivider = Divider(height: 1, color: Color(0xffdce5ef));

extension _DesktopNote on _ExperimentDetailScreenState {
  Widget _desktopEditor() {
    // Never bind the note's save shortcut over the active Plate editor.
    final plate = _desktopPlate;
    final layout = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (_, space) => _noteHeader(space.maxWidth)),
        if (plate != null)
          Expanded(child: plate)
        else if (_isReloading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else ...[
          if (_saveError != null ||
              _isCorrecting ||
              _isLocked ||
              _hasNoteRecovery)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _notices()),
              ),
            ),
          Expanded(
            child: FutureBuilder<Plate?>(
              // Reuse the read while typing and changing note tabs. Leaving
              // the Plate, a manual refresh or a note reload invalidates it.
              future: _readSummary,
              builder: (context, snapshot) => WorkspaceFeedback(
                  change: _section, child: _noteBody(snapshot)),
            ),
          ),
        ],
      ],
    );
    if (plate != null) return layout;
    void save() {
      if (_canSaveNote) _save();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): save,
      },
      child: Focus(autofocus: true, skipTraversal: true, child: layout),
    );
  }

  Widget _noteHeader(double width) {
    final colors = Theme.of(context).colorScheme;
    final title = _titleController.text.trim();
    final plateOpen = _desktopPlate != null;
    final current = plateOpen ? 3 : _section;
    final narrow = width < 260 + MediaQuery.textScalerOf(context).scale(440);
    final status =
        _cloudSync && _isSaving ? _persistedExperiment.status : _status;
    Widget tab(String key, String label, IconData icon, int index) {
      final selected = current == index;
      final color = selected ? colors.primary : colors.onSurfaceVariant;
      final button = Semantics(
        selected: selected,
        child: AnimatedContainer(
          duration:
              WorkspaceMotion.duration(context, WorkspaceMotion.confirmation),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(
              width: 3,
              color: selected ? colors.primary : Colors.transparent,
            )),
          ),
          child: TextButton.icon(
            key: ValueKey('experiment-section-$key'),
            style: TextButton.styleFrom(
                foregroundColor: color,
                minimumSize: const Size(0, 42),
                padding: EdgeInsets.symmetric(horizontal: narrow ? 2 : 12)),
            onPressed: _isSaving || _isReloading
                ? null
                : () {
                    if (selected) return;
                    if (index == 3) {
                      _saveAndOpenPlate();
                    } else {
                      _selectSection(index);
                    }
                  },
            icon: narrow ? null : Icon(icon, size: 18),
            label: Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      );
      return narrow ? Expanded(child: button) : button;
    }

    final compact = !narrow &&
        plateOpen &&
        MediaQuery.sizeOf(context).height < 760 &&
        MediaQuery.textScalerOf(context).scale(14) < 21;
    final tabs = Padding(
      padding: EdgeInsets.only(left: narrow ? 0 : 10),
      child: Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            tab('design', '설계', Icons.edit_note, 0),
            tab('execution', '실행', Icons.checklist_outlined, 1),
            tab(
                'plate',
                narrow
                    ? (_hasUnsavedChanges ? '저장 후 Plate' : 'Plate')
                    : _plateActionLabel('96-well Plate'),
                Icons.grid_on_outlined,
                3),
            tab('results', '결과 요약', Icons.bar_chart, 2),
          ]),
    );
    final heading = Row(children: [
      Flexible(
          child: Tooltip(
              message: title,
              excludeFromSemantics: true,
              child: Text(title.isEmpty ? '제목 없음' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: narrow ? 17 : 22,
                      fontWeight: FontWeight.w700)))),
      const SizedBox(width: 8),
      ExperimentStatusBadge(status),
    ]);
    final actions = <Widget>[
      if (!plateOpen) ...[
        if (_isReloading)
          const Text('서버에서 불러오는 중…')
        else
          SaveStatusIndicator(
            status: _saveStatus,
            savedAt: _lastSavedAt,
            compact: true,
            serverBacked: _cloudSync,
          ),
        const SizedBox(width: 8),
        if (_cloudSync)
          Tooltip(
            message: '서버에서 실험 노트 다시 읽기',
            child: OutlinedButton.icon(
              key: const ValueKey('reload-cloud-note'),
              onPressed: _isSaving || _isReloading ? null : _reloadCloudNote,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('다시 불러오기'),
            ),
          ),
        const SizedBox(width: 8),
        if (_isLocked)
          _lockedNoteAction()
        else
          TextButton(
            key: const ValueKey('save-experiment-note'),
            onPressed: _canSaveNote ? _save : null,
            style: TextButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              disabledBackgroundColor: colors.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            child: const Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(Icons.save_outlined, size: 18),
                  Text('노트 저장'),
                ]),
          ),
      ],
    ];
    return Material(
      color: Colors.white,
      child: Column(
        children: [
          Padding(
            padding: narrow
                ? const EdgeInsets.fromLTRB(12, 6, 12, 0)
                : compact
                    ? const EdgeInsets.fromLTRB(22, 4, 16, 0)
                    : const EdgeInsets.fromLTRB(22, 12, 20, 4),
            child: narrow
                ? Column(children: [
                    heading,
                    if (!plateOpen)
                      Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: actions),
                  ])
                : Row(children: [
                    Expanded(child: heading),
                    const SizedBox(width: 12),
                    if (compact) tabs,
                    ...actions,
                  ]),
          ),
          if (!compact) tabs,
          _noteDivider,
        ],
      ),
    );
  }

  Widget _noteBody(AsyncSnapshot<Plate?> snapshot) {
    final loaded = snapshot.connectionState == ConnectionState.done;
    final plate = loaded ? snapshot.data : null;
    final progress = _progressCard(plate, loaded, snapshot.hasError);
    final (left, right) = switch (_section) {
      0 => ([_basicInfo(snapshot)], [_resourceCard(), progress]),
      1 => ([_checklist(), progress], [_memoCard()]),
      _ => (
          [
            _resultActions(),
            if (plate != null) _rowResults(plate),
            if (_persistedExperiment.revisions.isNotEmpty)
              _ExperimentHistoryCard(
                  experiment: _persistedExperiment, desktop: true),
          ],
          [progress, if (plate != null) _missingResults(plate)]
        ),
    };
    // Independently scroll long lists so the observation memo stays in reach
    // while recording later steps, including on a short laptop display.
    Widget group(GlobalKey key, List<Widget> children) => Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: children);
    final main = group(_primaryColumn, left);
    final aside = group(_secondaryColumn, right);
    Widget column(int flex, Widget content) => Expanded(
          flex: flex,
          child: SingleChildScrollView(
            key: PageStorageKey('${widget.experiment.id}-$_section-$flex'),
            primary: false,
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: content,
          ),
        );

    return LayoutBuilder(builder: (context, space) {
      if (space.maxWidth <
          MediaQuery.textScalerOf(context).scale(WorkspaceLayout.editorWidth)) {
        return SingleChildScrollView(
          primary: false,
          key: PageStorageKey('${widget.experiment.id}-$_section-stacked'),
          padding: const EdgeInsets.all(10),
          child: Column(spacing: 12, children: [main, aside]),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          column(58, main),
          const SizedBox(width: 16),
          column(42, aside),
        ]),
      );
    });
  }

  Widget _basicInfo(AsyncSnapshot<Plate?> snapshot) => _NoteCard(children: [
        const Text('기본 정보', style: _noteHeading),
        _noteDivider,
        _titleField(desktop: true),
        Row(spacing: 14, children: [
          Expanded(child: _projectField()),
          Expanded(child: _researcherField()),
        ]),
        Row(spacing: 14, children: [
          Expanded(child: _typeField()),
          Expanded(child: _statusField()),
        ]),
        _cellCountField(snapshot),
        _noteDivider,
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('단계 구성', style: _noteHeading),
              _comparePresetsButton(),
            ]),
        Text(_tasks.isEmpty
            ? '등록된 단계가 없습니다.'
            : _tasks.map((task) => task.title).join(' → ')),
        Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 8, children: [
          OutlinedButton.icon(
              onPressed: _canManageProtocol ? _manageProtocol : null,
              icon: const Icon(Icons.edit_note),
              label: const Text('단계 구성 편집')),
          FilledButton.icon(
              onPressed: _isSaving ? null : () => _selectSection(1),
              icon: const Icon(Icons.arrow_forward, size: 18),
              iconAlignment: IconAlignment.end,
              label: const Text('실행 열기')),
        ]),
      ]);

  Widget _memoCard() => _NoteCard(children: [
        const Text('실험 노트 본문', style: _noteHeading),
        if (!_isLocked) _memoSaveHint(),
        TextField(
          controller: _notesController,
          enabled: _editingEnabled,
          minLines: 10,
          maxLines: 18,
          decoration: const InputDecoration(
            labelText: '실행·관찰 메모',
            hintText: '관찰 내용과 확인할 사항을 기록하세요.',
            alignLabelWithHint: true,
            filled: true,
            fillColor: Color(0xfff8fafc),
          ),
        ),
      ]);

  Widget _resultActions() => _NoteCard(children: [
        if (_hasUnsavedChanges) _ExperimentDetailScreenState._plateSaveHint,
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton.icon(
            key: const ValueKey('open-result-plate'),
            onPressed:
                _isSaving ? null : () => _saveAndOpenPlate(results: true),
            icon: const Icon(Icons.grid_on),
            label: Text(_isLocked ? '결과 Plate 보기' : '결과 입력·가져오기'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('open-result-analysis'),
            onPressed: _openNoteAnalysis,
            icon: const Icon(Icons.analytics_outlined),
            label: const Text('분석·내보내기'),
          ),
          if (widget.accountAttachments != null) _accountAttachmentAction(),
          if (_supportsLifecycle &&
              _persistedExperiment.status != ExperimentStatus.archived)
            _resultStatusAction(),
        ]),
      ]);

  Widget _progressCard(Plate? plate, bool loaded, bool failed) {
    final p = plate?.resultProgress;
    final ratio = p == null || p.target == 0 ? 0.0 : p.entered / p.target;
    return _NoteCard(children: [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            const Text('결과 입력 현황', style: _noteHeading),
            if (p != null && p.target > 0)
              _NoteBadge('${(ratio * 100).floor()}%'),
            TextButton.icon(
              onPressed: loaded ? _refreshSummary : null,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('새로고침'),
            ),
          ]),
      if (plate != null && plate.hasMultipleRounds)
        Text('현재 ${plate.roundTitle}'),
      if (!loaded)
        const LinearProgressIndicator()
      else if (failed)
        const Text('결과 현황을 읽지 못했습니다. 새로고침해 주세요.')
      else if (p == null || p.target == 0)
        Text(_isLocked
            ? '기록된 입력 대상이 없습니다.'
            : '입력 대상이 없습니다. Plate에서 사용할 위치를 선택하세요.')
      else ...[
        Text('${p.entered} / ${p.target}칸 입력 완료',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        WorkspaceProgress(
            value: ratio, minHeight: 7, borderRadius: BorderRadius.circular(6)),
      ],
      if (p != null)
        Text(
            '미입력 ${p.target - p.entered}칸   ·   분석 제외 ${p.excluded}칸   ·   미사용 ${p.unused}칸'),
      if (plate != null && p != null && p.entered > 0)
        AnalysisWarningAction(plate: plate, onPressed: _openNoteAnalysis),
      if (_section != 2)
        Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed:
                  _isSaving ? null : () => _saveAndOpenPlate(results: true),
              icon: const Icon(Icons.arrow_forward, size: 16),
              iconAlignment: IconAlignment.end,
              label: Text(_plateActionLabel('Plate 열기')),
            )),
    ]);
  }

  Widget _rowResults(Plate plate) {
    Widget row(List<String> cells, {bool heading = false}) => ColoredBox(
          color: heading ? const Color(0xfff1f5f9) : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
            child: Row(children: [
              for (final label in cells)
                Expanded(
                    child: Text(label,
                        style: TextStyle(
                            fontWeight:
                                heading ? FontWeight.w700 : FontWeight.w500))),
            ]),
          ),
        );
    Widget dataRow(int index) {
      final wells = plate.wells.where((w) => w.position.rowIndex == index);
      final targets = wells.where((w) => w.isUsed && !w.excluded);
      return row([
        String.fromCharCode(65 + index),
        '${targets.where((w) => w.resultValue != null).length}',
        '${targets.where((w) => w.resultValue == null).length}',
        '${wells.where((w) => w.excluded).length}',
        '${wells.where((w) => !w.isUsed).length}',
      ]);
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(
            padding: EdgeInsets.all(18),
            child: Text('행별 입력 현황', style: _noteHeading)),
        row(['행', '입력 완료', '미입력', '분석 제외', '미사용'], heading: true),
        for (var index = 0; index < plate.rowCount; index++) ...[
          _noteDivider,
          dataRow(index),
        ],
      ]),
    );
  }

  Widget _missingResults(Plate plate) {
    final missing = plate.missingResults();
    return _NoteCard(children: [
      const Text('미입력 위치', style: _noteHeading),
      if (missing.isEmpty)
        const Text('미입력 위치가 없습니다.')
      else ...[
        if (!_isLocked)
          FilledButton.tonalIcon(
            key: const ValueKey('note-fill-missing'),
            onPressed: _isSaving ? null : _fillMissingResults,
            icon: const Icon(Icons.playlist_add_check),
            label: Text('미입력 ${missing.length}칸 채우기'),
          ),
        Text(_hasUnsavedChanges
            ? '좌표를 누르면 노트를 저장한 뒤 해당 칸으로 이동합니다.'
            : '좌표를 누르면 해당 칸으로 이동합니다.'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final w in missing)
            OutlinedButton(
              key: ValueKey('missing-result-${w.label}'),
              onPressed: _isSaving
                  ? null
                  : () => _saveAndOpenPlate(
                      results: true, initialPosition: w.position),
              child: Text(w.label),
            ),
        ]),
      ],
    ]);
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: children),
        ),
      );
}

class _NoteBadge extends StatelessWidget {
  const _NoteBadge(this.label,
      {this.color = const Color(0xff0f766e),
      this.background = const Color(0xffe1f5f1)});
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
            color: background, borderRadius: BorderRadius.circular(6)),
        child: Text(label,
            style: TextStyle(
                color: color, fontSize: 13, fontWeight: FontWeight.w700)),
      );
}

extension _DesktopChecklist on _ExperimentChecklistCardState {
  Widget _desktopTasks(int completed, int skipped) {
    final tasks = widget.tasks;
    return LayoutBuilder(builder: (context, space) {
      final compact =
          space.maxWidth < MediaQuery.textScalerOf(context).scale(420);
      return Card(
        clipBehavior: Clip.antiAlias,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('실행 단계', style: _noteHeading),
                      WorkspaceFeedback(
                          change: (completed, skipped),
                          highlight: true,
                          duration: WorkspaceMotion.task,
                          child: _NoteBadge(
                              '$completed / ${tasks.length} 완료${skipped == 0 ? '' : ' · $skipped 생략'}')),
                    ]),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                      key: const ValueKey('edit-protocol-steps'),
                      onPressed: widget.onManage,
                      icon: const Icon(Icons.edit_note_outlined, size: 18),
                      label: const Text('단계 구성 편집')),
                  FilledButton.icon(
                      onPressed:
                          widget.enabled ? () => _addTask(context) : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('단계 추가')),
                ]),
              ],
            ),
          ),
          if (!widget.readOnly)
            Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: _taskSaveHints()),
          if (widget.protocolDraftPending)
            const Padding(
                padding: EdgeInsets.all(14),
                child: Text('단계 구성을 먼저 저장한 뒤 실행하세요.')),
          if (!compact)
            const ColoredBox(
              color: Color(0xfff1f5f9),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                child: DefaultTextStyle(
                  style: TextStyle(
                      fontSize: 13,
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w700),
                  child: Row(children: [
                    Expanded(child: Text('단계')),
                    SizedBox(width: 76, child: Text('상태')),
                    SizedBox(width: 58, child: Text('시작')),
                    SizedBox(width: 58, child: Text('완료')),
                    SizedBox(
                        width: 48,
                        child: Text('메모', textAlign: TextAlign.center)),
                    SizedBox(width: 100),
                  ]),
                ),
              ),
            ),
          if (tasks.isEmpty)
            const Padding(
                padding: EdgeInsets.all(16), child: Text('등록된 단계가 없습니다.')),
          for (var index = 0; index < tasks.length; index++) ...[
            _noteDivider,
            _taskRow(index, compact: compact),
          ],
          _noteDivider,
          if (widget.lastFinishedTaskMessage case final message?)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Semantics(liveRegion: true, child: Text(message)),
            ),
        ]),
      );
    });
  }

  Widget _taskRow(int index, {required bool compact}) {
    final task = widget.tasks[index];
    final running = task.startedAt != null && !task.isFinished;
    Widget time(DateTime? date) => SizedBox(
        width: 58,
        child: date == null
            ? const Text('—')
            : Tooltip(
                message: _dateTimeLabel(date),
                child: Text(_dateTimeLabel(date).split(' ').last)));
    final badge = task.isCompleted
        ? const ExperimentStatusBadge(ExperimentStatus.completed)
        : running
            ? const ExperimentStatusBadge(ExperimentStatus.inProgress)
            : _NoteBadge(task.isSkipped ? '생략' : '대기',
                color: const Color(0xff475569),
                background: const Color(0xfff1f5f9));
    final status = WorkspaceFeedback(
        change: (task.isCompleted, running, task.isSkipped),
        duration: WorkspaceMotion.task,
        child: badge);
    final toggle = _executionEnabled ? () => _toggleTimer(index) : null;
    final key = ValueKey('focused-task-${task.id}');
    final title =
        Text(task.title, style: const TextStyle(fontWeight: FontWeight.w700));
    final controls = [
      SizedBox(width: 48, child: _observationAction(index, 'task')),
      SizedBox(
          width: 60,
          child: task.isFinished
              ? Icon(task.isSkipped ? Icons.skip_next : Icons.check,
                  size: 18, color: Theme.of(context).colorScheme.primary)
              : running
                  ? FilledButton(
                      key: key,
                      onPressed: toggle,
                      style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                      child: const Text('완료'))
                  : OutlinedButton(
                      key: key,
                      onPressed: toggle,
                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                      child: const Text('시작'))),
    ];
    return ExpansionTile(
      key: PageStorageKey('experiment-task-${task.id}'),
      shape: const Border(),
      collapsedShape: const Border(),
      collapsedBackgroundColor:
          running ? const Color(0xfff1faf8) : Colors.white,
      tilePadding: const EdgeInsets.only(left: 14, right: 8),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 14),
        child: compact
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                title,
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [status, ...controls]),
                if (task.startedAt != null || task.completedAt != null)
                  Wrap(spacing: 8, children: [
                    if (task.startedAt != null)
                      Text(
                          '시작 ${_dateTimeLabel(task.startedAt!).split(' ').last}'),
                    if (task.completedAt != null)
                      Text(
                          '완료 ${_dateTimeLabel(task.completedAt!).split(' ').last}'),
                  ]),
              ])
            : Row(children: [
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: title)),
                SizedBox(
                    width: 76,
                    child:
                        Align(alignment: Alignment.centerLeft, child: status)),
                time(task.startedAt),
                time(task.completedAt),
                ...controls,
              ]),
      ),
      children: [
        if (task.isCompleted) Text(_completedLabel(task)),
        if (running) _runningLabel(task)!,
        _deadlineLabel(task),
        _executionMetadataLabel(task),
        widget.recordStatus(task),
        _executionActions(index, 'task'),
        Wrap(spacing: 8, children: [
          TextButton(
              key: ValueKey('task-time-${task.id}'),
              onPressed: widget.enabled ? () => _configureTimer(index) : null,
              child: const Text('예정 시간 설정')),
          if (!task.isSkipped)
            TextButton(
                onPressed: _executionEnabled
                    ? () => _setCompleted(index, !task.isCompleted)
                    : null,
                child: Text(task.isCompleted ? '완료 해제' : '완료로 기록')),
        ]),
      ],
    );
  }
}
