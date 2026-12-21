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
    final canImport = !_readOnly && !_locked;
    final notices = _notices();
    final stacked = WorkspaceLayout.stacked(context);
    final grid = PlateGrid(
      desktop: true,
      roundControls: _roundControls(plate),
      doseGridAction: _doseGridAction(),
      selectionLocked: _locked,
      onPaste: results && canImport
          ? () => _openBulkResultImport(desktop: true, pasteClipboard: true)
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
    );
    final panel = Card(
        child: Padding(
      padding: stacked
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 4)
          : const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: AbsorbPointer(
          absorbing: _blocked,
          child:
              ExcludeFocus(excluding: _blocked, child: _selectionPanel(plate))),
    ));
    return Scaffold(
        body: Padding(
      padding: stacked
          ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
          : const EdgeInsets.fromLTRB(16, 2, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _desktopToolbar(plate),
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
        Expanded(child: LayoutBuilder(
          builder: (context, space) {
            // Keep both subtrees in place, including the active text field.
            // Give wrapped controls room without shrinking the wells to dots.
            final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14)
                .clamp(1.0, 2.0);
            final minHeight = (stacked ? 530.0 : 310.0) * textScale;
            final height = space.maxHeight.clamp(minHeight, double.infinity);
            return SingleChildScrollView(
                primary: false,
                child: SizedBox(
                    height: height,
                    child: Flex(
                        direction: stacked ? Axis.vertical : Axis.horizontal,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: grid),
                          SizedBox(width: 14, height: stacked ? 8 : 0),
                          SizedBox(
                            width: stacked
                                ? null
                                : (space.maxWidth * .27).clamp(288.0, 320.0),
                            height: stacked
                                ? (height * .48).clamp(258.0, 420.0)
                                : null,
                            child: panel,
                          ),
                        ])));
          },
        )),
      ]),
    ));
  }

  Widget _desktopToolbar(Plate plate) {
    // Dragging and changing tabs do not change the immutable plate.
    final checks = identical(_lastChecks?.plate, plate)
        ? _lastChecks!
        : (_lastChecks = _PlateChecks(plate));
    final showConditionHint =
        _panelDirty && !_blocked && _editorController.view != PlateView.results;
    const dirtyHint = '입력을 적용하거나 취소한 뒤 선택을 변경하세요.';
    final compact = MediaQuery.sizeOf(context).width < 1360;
    final status = _PlateSaveStatus(
      status: _panelDirty && !_blocked ? SaveStatus.unsaved : _plateSaveStatus,
      lastSavedAt: _lastSavedAt,
      serverBacked: widget.cloudSync,
    );
    final actions = <Widget>[
      if (_editorController.view == PlateView.results && !_readOnly)
        _PlateTool(
          key: const ValueKey('desktop-result-import'),
          icon: Icons.content_paste_outlined,
          label: '결과 붙여넣기',
          tooltip: '결과 일괄 입력 (Ctrl+V)',
          onPressed:
              _locked ? null : () => _openBulkResultImport(desktop: true),
        ),
      _PlateTool(
        key: const ValueKey('desktop-plate-overview'),
        icon: Icons.fact_check_outlined,
        label: '요약·점검',
        tooltip: 'Plate 요약 및 준비 점검',
        onPressed: _blocked ? null : _showPlateOverview,
        warnings: checks.validation.warningCount,
        info: checks.validation.infoCount,
        details: checks.validation.issues
            .where((issue) =>
                checks.validation.isReady ||
                issue.severity == PlateValidationSeverity.warning)
            .map((issue) => issue.title),
      ),
      _PlateTool(
        key: const ValueKey('show-analysis-action'),
        icon: Icons.analytics_outlined,
        label: '분석 보기',
        tooltip: 'Plate 분석 보기',
        onPressed: _locked ? null : _showPlateAnalysis,
        warnings: checks.analysisWarnings.length,
        details: checks.analysisWarnings,
      ),
      _PlateTool(
        key: const ValueKey('desktop-plate-undo'),
        icon: Icons.undo,
        label: '실행 취소',
        tooltip: '마지막 Plate 변경 실행 취소',
        onPressed: _readOnly || _undoHistory.isEmpty || _locked
            ? null
            : _undoLastChange,
      ),
      _moreMenu(plate,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('더보기',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _locked ? Theme.of(context).disabledColor : null)),
              Icon(Icons.expand_more,
                  size: 18,
                  color: _locked ? Theme.of(context).disabledColor : null),
            ]),
          )),
    ];
    if (WorkspaceLayout.stacked(context)) {
      final warnings =
          checks.validation.warningCount + checks.analysisWarnings.length;
      return ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 6),
        minTileHeight: 44,
        childrenPadding: const EdgeInsets.only(bottom: 6),
        title: Row(children: [
          Expanded(child: status),
          if (warnings > 0)
            Tooltip(
                message: '점검 및 분석 경고 $warnings건',
                child: const Icon(Icons.warning_amber_rounded,
                    color: Color(0xff9a3412), size: 18)),
          const Text('Plate 도구',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
        children: [Wrap(spacing: 6, runSpacing: 4, children: actions)],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (_readOnly) const Text('읽기 전용  '),
            if (plate.hasMultipleRounds &&
                _editorController.view != PlateView.results)
              Text('${plate.roundNumber}회차  '),
            Flexible(
                child: showConditionHint && compact
                    ? Tooltip(message: dirtyHint, child: status)
                    : status),
            if (showConditionHint && !compact)
              const Flexible(
                  child: Text('  $dirtyHint', style: TextStyle(fontSize: 13))),
          ]),
          Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions),
        ],
      ),
    );
  }

  Widget _selectionPanel(Plate plate) {
    final view = _editorController.view;
    final positions = _selectedPositions;
    final wells =
        plate.wells.where((w) => positions.contains(w.position)).toList();
    final single = wells.length == 1;
    final selection = wells.map((w) => w.label).join(', ');
    final key = ValueKey((plate, selection, _formEpoch));
    final editable = !_readOnly && wells.isNotEmpty;
    final compactForm = WorkspaceLayout.compactForm(context);
    final match = _editorController.matchingConditionPositions(plate);
    final primary = Theme.of(context).colorScheme.primary;
    final panel = switch (view) {
      PlateView.cells when editable => CellConditionSheet(
          key: key,
          onDraftChanged: widget.recovery == null
              ? null
              : (draft, raw) => _trackCells(plate, positions, draft, raw),
          wells: wells,
          available:
              plate.wells.map((w) => w.cellCondition).nonNulls.toSet().toList(),
          onApply: (draft) => _applyCellDraft(plate, positions, draft),
          onDirtyChanged: _dirtyChanged,
        ),
      PlateView.medium when editable => AssayConditionSheet(
          key: key,
          onDraftChanged: widget.recovery == null
              ? null
              : (draft, raw) => _trackMedium(plate, positions, draft, raw),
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
          // A null padding would remove the Padding element and reset the draft.
          padding:
              EdgeInsets.only(top: compactForm && single && editable ? 4 : 0),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (view == PlateView.results && !_readOnly && !single)
              if (_missingResultAction(plate) case final action?) action,
            if (single) ...[
              if (!compactForm) _details(plate, wells.single),
              if (editable)
                KeyedSubtree(
                    key: const ValueKey('well-entry'),
                    child: _resultEntry(plate, wells.single)),
              if (compactForm) _details(plate, wells.single),
              if (view == PlateView.results && !_readOnly)
                if (_missingResultAction(plate) case final action?) action,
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
            if (view == PlateView.results && !_readOnly) ...[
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
            child: WorkspaceFeedback(
                change: (view, selection),
                enabled: wells.length <= 1,
                duration: WorkspaceMotion.selection,
                highlight: true,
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
                            fontWeight: FontWeight.w700))))),
        if (_wellObservationAction() case final action?) action,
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
      if (single && view == PlateView.results) _resultStatus(wells.single),
      Divider(height: compactForm ? 8 : 16),
      Expanded(child: WorkspaceFeedback(change: view, child: panel)),
      if (editable &&
          view != PlateView.results &&
          match.length > positions.length)
        TextButton(
            onPressed: _locked
                ? null
                : () => _editorController.selectMatchingCondition(plate),
            child: Text('같은 조건 ${match.length}칸 선택')),
      if (editable && !(compactForm && _panelDirty)) ...[
        const Divider(height: 12),
        Wrap(alignment: WrapAlignment.center, children: [
          if (single)
            _selectionAction(
                'well 상세 수정', '상세 수정', Icons.edit_note, _editSelectedWell),
          _selectionAction('실험군 지정', '실험군 지정', Icons.workspaces_outline,
              _assignGroupToSelection),
          _selectionAction(
              '희석 적용', '희석', Icons.science_outlined, _openDilutionBuilder),
          if (view == PlateView.medium)
            TextButton(
                onPressed: _locked ? null : _calculateMediumChange,
                child: const Text('배지 추가·교체')),
        ]),
      ],
    ]);
  }

  Widget _selectionAction(
          String tooltip, String label, IconData icon, VoidCallback action) =>
      Tooltip(
          message: tooltip,
          child: TextButton.icon(
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            icon: Icon(icon, size: 16),
            label: Text(label),
            onPressed: _locked ? null : action,
          ));

  // Keep a single header slot so toggling the compact footer and draft
  // message together never remounts the focused form below it.
  Widget _resultStatus(Well well) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_panelDirty || well.resultValue != null || well.excluded)
          _ResultReadout(well),
        if (_panelDirty && !_blocked)
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('수정 중 · 미저장',
                    style: TextStyle(
                        color: theme.colorScheme.tertiary,
                        fontWeight: FontWeight.w700)),
                Text(
                    WorkspaceLayout.stacked(context)
                        ? '저장 또는 되돌린 뒤 이동하세요.'
                        : '저장하거나 되돌린 후 다른 칸을 선택하세요.',
                    style: theme.textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }

  Widget _details(Plate plate, Well well) {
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
      field(_cellLabel(plate, well), well.cellCondition?.label ?? '미지정'),
      field(_mediumLabel(plate, well), well.assayCondition?.label ?? '미지정'),
      if (_editorController.view != PlateView.results ||
          (!_panelDirty && well.resultValue != null && !well.excluded))
        field(
            '입력 상태',
            !well.isUsed
                ? '미사용'
                : well.excluded
                    ? '분석 제외'
                    : well.resultValue == null
                        ? '미입력'
                        : '입력 완료'),
      if (_readOnly &&
          _editorController.view != PlateView.results &&
          well.resultValue != null)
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
    final missing = plate.missingResults().where((w) => w.position != position);
    final nextMissing = missing
            .where((w) =>
                w.position.rowIndex * plate.columnCount +
                    w.position.columnIndex >
                index)
            .firstOrNull ??
        missing.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DesktopResultForm(
        onDraftChanged: _trackResult,
        reviewUnitChangesOnSave: true,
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
      WorkspaceProgress(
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

class _PlateChecks {
  _PlateChecks(this.plate)
      : validation = const PlateValidationService().validate(plate),
        analysisWarnings =
            const PlateAnalysisService().analyze(plate).referenceWarnings;
  final Plate plate;
  final PlateValidationReport validation;
  final List<String> analysisWarnings;
}

class _PlateTool extends StatelessWidget {
  const _PlateTool(
      {super.key,
      required this.label,
      required this.icon,
      required this.tooltip,
      required this.onPressed,
      this.warnings = 0,
      this.info = 0,
      this.details = const []});
  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final int warnings;
  final int info;
  final Iterable<String> details;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final alert = warnings > 0;
    final badge = alert ? '경고 $warnings' : '안내 $info';
    final unique = details.toSet();
    return Tooltip(
      message: tooltip,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surface,
          foregroundColor: colors.onSurface,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17),
          const SizedBox(width: 6),
          Text(label),
          if (alert || info > 0) ...[
            const SizedBox(width: 7),
            Tooltip(
              message: [
                if (unique.isEmpty) badge,
                ...unique.take(4),
                if (unique.length > 4) '외 ${unique.length - 4}종'
              ].join('\n'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color:
                      alert ? const Color(0xFFFFEDC2) : colors.primaryContainer,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(
                      color: alert
                          ? const Color(0xFF854000)
                          : colors.onPrimaryContainer),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                        alert
                            ? Icons.warning_amber_rounded
                            : Icons.info_outline,
                        size: 14),
                    const SizedBox(width: 3),
                    Text(badge,
                        style: TextStyle(
                            color: alert
                                ? const Color(0xFF854000)
                                : colors.onPrimaryContainer,
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

Widget _cancelEdit(BuildContext context) => TextButton(
      onPressed: () => Navigator.of(context).maybePop(),
      child: const Text('취소'),
    );
