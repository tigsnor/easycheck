part of 'plate_editor_screen.dart';

extension _DesktopPlate on _PlateEditorScreenState {
  bool get _blocked => _isSaving || _failedPlate != null || _hasConflict;
  bool get _locked => _blocked || _panelDirty;

  Widget _desktopEditor(Plate? plate) {
    if (_isLoading || plate == null) {
      return Material(
          child: Center(
              child: _loadError == null
                  ? const CircularProgressIndicator()
                  : _PlateLoadError(onRetry: _loadPlate, error: _loadError)));
    }
    final results = _editorController.view == PlateView.results;
    final canImport = !widget.readOnly && !_locked;
    final notices = _notices();
    return Scaffold(
        body: Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (widget.readOnly) const Text('읽기 전용  '),
          Expanded(
              child: _PlateSaveStatus(
            status: _panelDirty && !_blocked
                ? SaveStatus.unsaved
                : _plateSaveStatus,
            lastSavedAt: _lastSavedAt,
            serverBacked: widget.cloudSync,
          )),
          if (_panelDirty && !_blocked)
            const Text('입력을 적용하거나 취소한 뒤 선택을 변경하세요.',
                style: TextStyle(fontSize: 12)),
          if (results && !widget.readOnly && !_panelDirty)
            TextButton.icon(
              key: const ValueKey('desktop-result-import'),
              onPressed:
                  canImport ? () => _openBulkResultImport(desktop: true) : null,
              icon: const Icon(Icons.content_paste_outlined, size: 17),
              label: const Text('결과 붙여넣기'),
            ),
          IconButton(
              tooltip: 'Plate 요약 및 준비 점검',
              onPressed: _blocked ? null : _showPlateOverview,
              icon: const Icon(Icons.fact_check_outlined)),
          ..._actions(plate),
        ]),
        if (notices.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 144),
            child: SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: notices,
                )),
          ),
        Expanded(
            child: LayoutBuilder(
          builder: (context, space) =>
              Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: PlateGrid(
                desktop: true,
                selectionLocked: _locked,
                onPaste: results && canImport
                    ? () => _openBulkResultImport(
                        desktop: true, pasteClipboard: true)
                    : null,
                onEnter: results && canImport && _selectedPositions.length == 1
                    ? _resultFocus.requestFocus
                    : null,
                view: _editorController.view,
                onViewChanged: _editorController.setView,
                plate: plate,
                selectedPositions: _selectedPositions,
                requestedCellSize: _plateCellSize,
                onZoomOut: _canZoomPlateOut ? _zoomPlateOut : null,
                onFit: _plateCellSize == null ? null : _fitPlateToScreen,
                onZoomIn: _canZoomPlateIn ? _zoomPlateIn : null,
                onSelected: _editorController.selectWell,
                onRangeSelected: _selectRangeTo,
                onRectangleSelected: _editorController.selectRectangle,
                onRowSelected: _selectRow,
                onColumnSelected: _selectColumn,
              ),
            ),
            const SizedBox(width: 14),
            SizedBox(
              width: (space.maxWidth * .27).clamp(288.0, 320.0),
              child: Card(
                  child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: AbsorbPointer(
                    absorbing: _blocked,
                    child: ExcludeFocus(
                        excluding: _blocked, child: _selectionPanel(plate))),
              )),
            ),
          ]),
        )),
      ]),
    ));
  }

  Widget _selectionPanel(Plate plate) {
    final view = _editorController.view;
    final positions = _selectedPositions;
    final wells =
        plate.wells.where((w) => positions.contains(w.position)).toList();
    final single = wells.length == 1;
    final selection = wells.map((w) => w.label).join(', ');
    final key = ValueKey((plate, selection, _formEpoch));
    final editable = !widget.readOnly && wells.isNotEmpty;
    final match = _editorController.matchingConditionPositions(plate);
    final primary = Theme.of(context).colorScheme.primary;
    final panel = switch (view) {
      PlateView.cells when editable => CellConditionSheet(
          key: key,
          wells: wells,
          available:
              plate.wells.map((w) => w.cellCondition).nonNulls.toSet().toList(),
          onApply: (draft) => _applyCellDraft(plate, positions, draft),
          onDirtyChanged: _dirtyChanged,
        ),
      PlateView.medium when editable => AssayConditionSheet(
          key: key,
          wells: wells,
          available: plate.wells
              .map((w) => w.assayCondition)
              .nonNulls
              .toSet()
              .toList(),
          onApply: (draft) => _applyAssayDraft(plate, positions, draft),
          onDirtyChanged: _dirtyChanged,
        ),
      _ => SingleChildScrollView(
          primary: false,
          key: key,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (single) ...[
              _details(wells.single),
              if (editable) _resultEntry(plate, wells.single),
            ] else if (wells.isEmpty) ...[
              const SizedBox(height: 14),
              Icon(Icons.grid_on_outlined, color: primary, size: 32),
              const SizedBox(height: 14),
              Text(
                  switch (view) {
                    PlateView.cells => '세포 조건을 확인할 칸을 선택하세요.',
                    PlateView.medium => '배지 조건을 확인할 칸을 선택하세요.',
                    PlateView.results => '결과를 확인할 칸을 선택하세요.',
                  },
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              const Text('마우스로 원하는 범위를 드래그하거나 행과 열의 제목을 눌러 한 번에 선택할 수 있습니다.'),
            ] else ...[
              Text(selection, maxLines: 4, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 10),
              Text(
                  '입력 완료 ${wells.where((w) => w.resultValue != null).length}칸 · 분석 제외 ${wells.where((w) => w.excluded).length}칸'),
            ],
            if (view == PlateView.results && !widget.readOnly) ...[
              const SizedBox(height: 12),
              if (!single)
                OutlinedButton.icon(
                  onPressed: () => _openBulkResultImport(desktop: true),
                  icon: const Icon(Icons.table_view, size: 17),
                  label: const Text('결과 일괄 입력'),
                ),
              TextButton(
                  key: const ValueKey('sequential-results-action'),
                  onPressed: _locked ? null : _openSequentialResults,
                  child: Text(wells.length > 1 ? '선택 범위 연속 입력' : '결과 연속 입력')),
            ],
            _progress(plate),
          ]),
        ),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: Tooltip(
                message: selection,
                child: Text(
                    single
                        ? wells.single.label
                        : wells.isEmpty
                            ? '96-well Plate'
                            : '${wells.length}칸 선택',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: primary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700)))),
        if (_editorController.canRestoreSelection)
          IconButton(
              onPressed: _locked ? null : _editorController.restoreSelection,
              tooltip: '이전 범위 복원',
              icon: const Icon(Icons.select_all)),
        if (single)
          IconButton(
              tooltip: 'well 상세 정보',
              onPressed: _showSelectedWellDetails,
              icon: const Icon(Icons.info_outline)),
        if (wells.isNotEmpty)
          IconButton(
              tooltip: '선택 해제',
              onPressed: _locked ? null : _clearSelection,
              icon: const Icon(Icons.close)),
      ]),
      const Divider(height: 16),
      Expanded(child: panel),
      if (editable &&
          view != PlateView.results &&
          match.length > positions.length)
        TextButton(
            onPressed: _locked
                ? null
                : () => _editorController.selectMatchingCondition(plate),
            child: Text('같은 조건 ${match.length}칸 선택')),
      if (editable) ...[
        const Divider(height: 12),
        Wrap(alignment: WrapAlignment.center, children: [
          if (single)
            IconButton(
                tooltip: 'well 상세 수정',
                icon: const Icon(Icons.edit_note),
                onPressed: _locked ? null : _editSelectedWell),
          IconButton(
              tooltip: '실험군 지정',
              icon: const Icon(Icons.workspaces_outline),
              onPressed: _locked ? null : _assignGroupToSelection),
          IconButton(
              tooltip: '희석 적용',
              icon: const Icon(Icons.science_outlined),
              onPressed: _locked ? null : _openDilutionBuilder),
          if (view == PlateView.medium)
            TextButton(
                onPressed: _locked ? null : _calculateMediumChange,
                child: const Text('배지 추가·교체')),
        ]),
      ],
    ]);
  }

  Widget _details(Well well) {
    Widget field(String name, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Text(name, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(width: 10),
            Expanded(
                child: Tooltip(
                    message: value,
                    child: Text(value,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)))),
          ]),
        );
    return Column(children: [
      field('세포 조건', well.cellCondition?.label ?? '미지정'),
      field('배지 조건', well.assayCondition?.label ?? '미지정'),
      field(
          '입력 상태',
          !well.isUsed
              ? '미사용'
              : well.excluded
                  ? '분석 제외'
                  : well.resultValue == null
                      ? '미입력'
                      : '입력 완료'),
      if (widget.readOnly && well.resultValue != null)
        field('측정값', '${well.resultValue} ${well.resultUnit ?? ''}'),
      const Divider(height: 22),
    ]);
  }

  Widget _resultEntry(Plate plate, Well well) {
    final position = well.position;
    final index = position.rowIndex * plate.columnCount + position.columnIndex;
    final next = index + 1 == plate.wells.length
        ? null
        : WellPosition(
            rowIndex: (index + 1) ~/ plate.columnCount,
            columnIndex: (index + 1) % plate.columnCount);
    final missing = plate.wells
        .where((w) =>
            w.isUsed && !w.excluded && w.resultValue == null && w != well)
        .toList()
      ..sort((a, b) =>
          (a.position.rowIndex * plate.columnCount + a.position.columnIndex)
              .compareTo(b.position.rowIndex * plate.columnCount +
                  b.position.columnIndex));
    final nextMissing = missing
            .where((w) =>
                w.position.rowIndex * plate.columnCount +
                    w.position.columnIndex >
                index)
            .firstOrNull ??
        missing.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DesktopResultForm(
        well: well,
        hasNext: next != null,
        defaultUnit: _nextUnit?.unit ?? '',
        valueFocus: _resultFocus,
        onDirtyChanged: _dirtyChanged,
        onSave: (updated) => _saveDesktopResult(updated, next),
      ),
      if (nextMissing != null)
        TextButton(
          onPressed: _locked
              ? null
              : () => _editorController.selectWell(nextMissing.position),
          child: Text('다음 미입력 칸으로 이동 · ${nextMissing.label}'),
        ),
    ]);
  }

  Widget _progress(Plate plate) {
    final progress = plate.resultProgress;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 28),
      Row(children: [
        const Expanded(
            child: Text('결과 입력 현황',
                style: TextStyle(fontWeight: FontWeight.w700))),
        Text('${progress.entered} / ${progress.target}칸'),
      ]),
      const SizedBox(height: 12),
      LinearProgressIndicator(
          value: progress.target == 0 ? 0 : progress.entered / progress.target,
          borderRadius: BorderRadius.circular(4),
          minHeight: 6),
      const SizedBox(height: 8),
      Text(
          '미입력 ${progress.target - progress.entered}칸  ·  제외 ${progress.excluded}칸  ·  미사용 ${progress.unused}칸',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
