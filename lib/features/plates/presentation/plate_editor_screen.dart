import 'dart:async';
import '../../../shared/presentation/display_text.dart';
import '../../../shared/presentation/mobile_input.dart';
import '../../../shared/presentation/workspace_motion.dart';
import '../domain/group_concentrations.dart';
import '../../../shared/data/draft_journal.dart';
import '../domain/plate_recovery.dart';
import '../domain/assay_condition.dart';
import '../domain/plate_exclusion_event.dart';
import 'widgets/exclusion_review_screen.dart';
import 'widgets/assay_condition_sheet.dart';
import 'dart:convert';

import '../domain/cell_condition.dart';
import 'widgets/cell_condition_sheet.dart';

import 'widgets/analysis_reference_sheet.dart';
import 'widgets/analysis_warnings.dart';
import 'widgets/plate_grid.dart';
import 'widgets/round_comparison.dart';
import 'widgets/desktop_result_form.dart';
import 'widgets/desktop_plate_editor_body.dart';
import '../../../shared/presentation/workspace_exit_guard.dart';
import '../../../shared/presentation/workspace_layout.dart';
import '../../../shared/presentation/workspace_dialog.dart';
import '../../../shared/presentation/observation_editor.dart';
import '../../../shared/presentation/workspace_form.dart';
import 'widgets/sequential_result_sheet.dart';
import 'widgets/result_import_preview_sheet.dart';
import 'widgets/result_overwrite_dialog.dart';
import 'widgets/measured_condition_review_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/models/well_position.dart';
import '../../../shared/presentation/inline_error_panel.dart';
import '../../../shared/presentation/review_value.dart';
import '../../../shared/presentation/save_status_indicator.dart';
import '../../../shared/services/document_exchange_service.dart';
import '../../dilution/domain/dilution_direction.dart';
import '../../dilution/domain/dilution_plan.dart';
import '../../dilution/domain/dilution_service.dart';
import '../../dilution/domain/pipetting_plan_service.dart';
import '../application/plate_editor_controller.dart';
import '../data/file_plate_repository.dart';
import '../data/plate_repository.dart';
import '../domain/plate.dart';
import '../domain/measured_condition_review.dart';
import '../domain/plate_medium_change_service.dart';
import 'widgets/medium_change_sheet.dart';
import 'widgets/dose_grid_sheet.dart';
import '../domain/dose_grid.dart';
import '../domain/plate_analysis_export_service.dart';
import '../domain/plate_analysis_service.dart';
import '../domain/plate_dilution_service.dart';
import '../domain/plate_export_service.dart';
import '../domain/plate_result_import_service.dart';
import '../domain/plate_validation_service.dart';
import '../domain/well.dart';
import '../domain/well_result_draft.dart';
import '../domain/well_group.dart';
import '../domain/well_role.dart';
import '../templates/data/platform_plate_template_repository.dart';
import '../templates/data/plate_template_repository.dart';
import '../templates/domain/default_plate_templates.dart';
import '../templates/domain/plate_template.dart';

part 'plate_conflict_review.dart';
part 'plate_recovery_review.dart';
part 'desktop_plate.dart';
part 'measurement_rounds.dart';
part 'desktop_plate_reports.dart';
part 'desktop_plate_records.dart';

enum _PlateMoreAction {
  sequentialResults,
  importResults,
  export,
  history,
  exclusions,
  saveTemplate,
  applyTemplate,
  manageTemplates,
  reloadCloud,
}

class PlateEditorScreen extends StatefulWidget {
  const PlateEditorScreen({
    required this.experimentId,
    this.experimentTitle = 'CCK-8 2배 희석 실험 초안',
    this.readOnly = false,
    this.cloudSync = false,
    this.recovery,
    this.exitGuard,
    this.initialPosition,
    this.initialResultsView = false,
    this.openMissingResultsOnLoad = false,
    this.openAnalysisOnLoad = false,
    PlateRepository? repository,
    DocumentExchangeService? documentExchangeService,
    PlateTemplateRepository? templateRepository,
    super.key,
  })  : repository = repository ?? const FilePlateRepository(),
        templateRepository = templateRepository ??
            (cloudSync
                ? const BuiltInTemplatesOnly()
                : defaultPlateTemplateRepository),
        documentExchangeService =
            documentExchangeService ?? const PlatformDocumentExchangeService();

  final String experimentId;
  final String experimentTitle;
  final bool readOnly;
  final bool cloudSync;
  final DraftJournal? recovery;
  final WorkspaceExitGuard? exitGuard;
  final WellPosition? initialPosition;
  final bool initialResultsView;
  final bool openMissingResultsOnLoad;
  final bool openAnalysisOnLoad;
  final PlateRepository repository;
  final DocumentExchangeService documentExchangeService;
  final PlateTemplateRepository templateRepository;

  @override
  State<PlateEditorScreen> createState() => _PlateEditorScreenState();
}

class _PlateEditorScreenState extends State<PlateEditorScreen> {
  static const _groupColors = [
    Color(0xFFE6D9FF),
    Color(0xFFFFD7D7),
    Color(0xFFD5F5E3),
    Color(0xFFD6EAF8),
    Color(0xFFFFF2CC),
  ];

  final _plateDilutionService = const PlateDilutionService();
  final _plateExportService = const PlateExportService();
  final _plateResultImportService = const PlateResultImportService();
  final _plateValidationService = const PlateValidationService();
  final _plateAnalysisService = const PlateAnalysisService();
  final _plateAnalysisExportService = const PlateAnalysisExportService();
  late final PlateEditorController _editorController;
  Plate? _plate;
  _PlateChecks? _lastChecks;
  final _recentResultUnits = <String>[];
  bool _isLoading = true;
  Object? _loadError;
  bool _isSaving = false;
  bool get _hasConflict => _saveError is PlateWriteConflict;

  String? get _saveFailureMessage => switch (_saveError) {
        PlateWriteConflict() => _failedResult == null
            ? _conflictMessage
            : '다른 기기에서 Plate가 변경됐습니다. ${_failedResult!.mine.label} 입력을 보관 중입니다.',
        PlateRepositoryFailure(:final message) => message,
        _ => null,
      };
  static const _conflictMessage =
      '다른 기기에서 이 Plate가 변경됐습니다. 최신 기록을 불러온 뒤 다시 수정해 주세요.';
  DateTime? _lastSavedAt;
  final _mobileScroll = ScrollController();
  Object? _saveError;
  Plate? _failedPlate;
  WellResultDraft? _failedResult;
  _PlateCheckpoint? _failedBatch;
  List<RecoveryDraft> _recoveries = const [];
  bool _reviewingDraft = false;
  String? _failedSuccessMessage;
  String? _failedChangeSummary;
  bool _failedRecordHistory = true;
  bool _allowPop = false;
  bool get _desktop => widget.exitGuard != null;
  bool get _readOnly =>
      widget.readOnly ||
      widget.repository is PlateAccess &&
          (widget.repository as PlateAccess).readOnly;
  bool _panelDirty = false;
  int _formEpoch = 0;
  final _resultFocus = FocusNode();
  // Only carry a unit into the immediate next field of continuous entry.
  ({WellPosition position, String unit})? _nextUnit;
  bool _confirmingExit = false;
  ({String fingerprint, String record})? _reviewedConditionDraft;
  final List<Plate> _undoHistory = [];

  @override
  void initState() {
    super.initState();
    widget.exitGuard?.onExit = _requestDesktopExit;
    _editorController = PlateEditorController(
        initialView:
            widget.initialResultsView || widget.openMissingResultsOnLoad
                ? PlateView.results
                : PlateView.cells)
      ..addListener(_onEditorChanged);
    _loadPlate();
    widget.recovery?.failed.addListener(_draftStorageChanged);
    unawaited(_readRecoveries());
  }

  void _updateRecovery(VoidCallback change) => setState(change);

  void _draftStorageChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.recovery?.failed.removeListener(_draftStorageChanged);
    _mobileScroll.dispose();
    widget.exitGuard?.onExit = null;
    _resultFocus.dispose();
    _editorController
      ..removeListener(_onEditorChanged)
      ..dispose();
    super.dispose();
  }

  void _onEditorChanged() {
    if (_editorController.view != PlateView.results ||
        _selectedPositions.length != 1 ||
        _selectedPosition != _nextUnit?.position) {
      _nextUnit = null;
    }
    if (mounted) setState(() {});
  }

  WellPosition? get _selectedPosition => _editorController.selectedPosition;
  Set<WellPosition> get _selectedPositions =>
      _editorController.selectedPositions;
  double? get _plateCellSize => _editorController.requestedCellSize;

  List<Widget> _actions(Plate? plate) => [
        IconButton(
          key: const ValueKey('show-analysis-action'),
          tooltip: 'Plate 분석 보기',
          onPressed: plate == null ||
                  _isLoading ||
                  _isSaving ||
                  _panelDirty ||
                  _failedPlate != null
              ? null
              : _showPlateAnalysis,
          icon: const Icon(Icons.analytics_outlined),
        ),
        IconButton(
          tooltip: '마지막 Plate 변경 실행 취소',
          onPressed: _readOnly ||
                  _undoHistory.isEmpty ||
                  _panelDirty ||
                  _isLoading ||
                  _hasConflict ||
                  _isSaving ||
                  _failedPlate != null
              ? null
              : _undoLastChange,
          icon: const Icon(Icons.undo),
        ),
        _moreMenu(plate),
      ];

  Widget _moreMenu(Plate? plate, {Widget? child}) =>
      PopupMenuButton<_PlateMoreAction>(
        child: child,
        key: const ValueKey('plate-more-menu'),
        tooltip: 'Plate 더보기',
        enabled: plate != null &&
            !_isLoading &&
            !_isSaving &&
            _failedPlate == null &&
            !_hasConflict &&
            !_panelDirty,
        onSelected: (action) {
          switch (action) {
            case _PlateMoreAction.sequentialResults:
              _openSequentialResults();
              return;
            case _PlateMoreAction.importResults:
              _openBulkResultImport(desktop: _desktop);
              return;
            case _PlateMoreAction.export:
              _showPlateExport();
              return;
            case _PlateMoreAction.exclusions:
              _showExclusionReview();
              return;
            case _PlateMoreAction.history:
              _showPlateHistory(plate!.revisions);
              return;
            case _PlateMoreAction.saveTemplate:
              _saveCurrentPlateAsTemplate();
              return;
            case _PlateMoreAction.applyTemplate:
              _chooseAndApplyTemplate();
              return;
            case _PlateMoreAction.manageTemplates:
              _managePlateTemplates();
              return;
            case _PlateMoreAction.reloadCloud:
              _reloadCloudPlate();
              return;
          }
        },
        itemBuilder: (context) => [
          if (widget.cloudSync)
            const PopupMenuItem(
              key: ValueKey('reload-cloud-plate-menu'),
              value: _PlateMoreAction.reloadCloud,
              child: ListTile(
                leading: Icon(Icons.refresh),
                title: Text('서버에서 다시 읽기'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (!_readOnly)
            const PopupMenuItem(
              key: ValueKey('sequential-results-menu'),
              value: _PlateMoreAction.sequentialResults,
              child: ListTile(
                leading: Icon(Icons.playlist_add_check),
                title: Text('결과 연속 입력'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (!_readOnly)
            const PopupMenuItem(
              key: ValueKey('bulk-result-import-menu'),
              value: _PlateMoreAction.importResults,
              child: ListTile(
                leading: Icon(Icons.table_view_outlined),
                title: Text('결과 일괄 입력'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          const PopupMenuItem(
            value: _PlateMoreAction.export,
            child: ListTile(
              leading: Icon(Icons.ios_share_outlined),
              title: Text('Plate 전체 내보내기'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const PopupMenuItem(
            key: ValueKey('exclusion-review-menu'),
            value: _PlateMoreAction.exclusions,
            child: ListTile(
                leading: Icon(Icons.rule_outlined),
                title: Text('제외 이력·분석 비교'),
                contentPadding: EdgeInsets.zero),
          ),
          PopupMenuItem(
            value: _PlateMoreAction.history,
            enabled: plate?.revisions.isNotEmpty == true,
            child: const ListTile(
              leading: Icon(Icons.history),
              title: Text('전체 변경 이력'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (!_readOnly) const PopupMenuDivider(),
          if (!_readOnly && widget.templateRepository is! BuiltInTemplatesOnly)
            const PopupMenuItem(
              value: _PlateMoreAction.saveTemplate,
              child: ListTile(
                leading: Icon(Icons.bookmark_add_outlined),
                title: Text('현재 Plate를 템플릿으로 저장'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (!_readOnly)
            PopupMenuItem(
              value: _PlateMoreAction.applyTemplate,
              child: ListTile(
                leading: const Icon(Icons.library_add_check_outlined),
                title: Text(widget.templateRepository is BuiltInTemplatesOnly
                    ? '기본 템플릿 적용'
                    : '저장된 템플릿 적용'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (!_readOnly && widget.templateRepository is! BuiltInTemplatesOnly)
            const PopupMenuItem(
              value: _PlateMoreAction.manageTemplates,
              child: ListTile(
                leading: Icon(Icons.tune_outlined),
                title: Text('템플릿 관리'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
      );

  Future<bool> _requestDesktopExit() async {
    if (_isSaving || _confirmingExit || _reviewingDraft) return false;
    if (_failedPlate != null) {
      await _confirmFailedSaveExit(exitAfter: false);
      return mounted && _failedPlate == null;
    }
    if (!_panelDirty) return true;
    _confirmingExit = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('작성 중인 Plate 입력을 버릴까요?'),
          content: const Text('오른쪽 패널의 입력은 아직 저장되지 않았습니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('계속 편집')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('입력 버리고 이동')),
          ],
        ),
      );
      if (mounted && discard == true) await widget.recovery?.clear();
      return mounted && discard == true;
    } finally {
      _confirmingExit = false;
    }
  }

  void _dirtyChanged(bool dirty) {
    if (mounted && _panelDirty != dirty) setState(() => _panelDirty = dirty);
  }

  Future<bool> _saveDesktopResult(Well updated, WellPosition? next) async {
    final current = _plate;
    if (current == null ||
        _selectedPosition != updated.position ||
        _selectedPositions.length != 1) {
      return false;
    }
    final saved = await _savePlate(
      current.copyWith(wells: [
        for (final w in current.wells)
          w.position == updated.position ? updated : w,
      ]),
      resultEdit: updated,
      changeSummary: '결과 입력: ${updated.label}',
      showSuccessMessage: false,
    );
    if (!mounted || !saved) return false;
    final unit = updated.resultUnit;
    if (unit != null) {
      _recentResultUnits.remove(unit);
      _recentResultUnits.insert(0, unit);
      if (_recentResultUnits.length > 8) _recentResultUnits.removeLast();
    }
    if (next != null) {
      _nextUnit = (position: next, unit: unit ?? '');
      _editorController.selectWell(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedPosition == next) _resultFocus.requestFocus();
      });
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(
        absorbing: _reviewingDraft,
        child: ExcludeFocus(excluding: _reviewingDraft, child: _editor()),
      );

  Widget _editor() {
    final plate = _plate;

    if (_desktop) return _desktopEditor(plate);
    final short = MediaQuery.sizeOf(context).height < 800;
    return PopScope(
      canPop:
          _allowPop || (!_reviewingDraft && !_isSaving && _failedPlate == null),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_isSaving && !_reviewingDraft) _confirmFailedSaveExit();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: MediaQuery.sizeOf(context).width < 370 ? 4 : null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                plate?.hasMultipleRounds == true
                    ? '${plate!.roundNumber}회차 · ${plate.name.orPlaceholder('이름 미입력')}'
                    : plate?.name.orPlaceholder('이름 미입력') ?? 'Plate',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (plate != null && !_isLoading)
                _PlateSaveStatus(
                  status: _plateSaveStatus,
                  lastSavedAt: _lastSavedAt,
                  serverBacked: widget.cloudSync,
                ),
            ],
          ),
          actions: _actions(plate),
        ),
        bottomNavigationBar: plate == null || _readOnly || _isLoading
            ? null
            : _PlateContextActionBar(
                view: _editorController.view,
                resultWell: _editorController.view == PlateView.results &&
                        _selectedPositions.length == 1
                    ? _selectedWell
                    : null,
                onSelectMatching: _editorController
                        .matchingConditionPositions(plate)
                        .isEmpty
                    ? null
                    : () => _editorController.selectMatchingCondition(plate),
                selectedPositions: _selectedPositions,
                hasSingleSelection: _selectedPositions.length == 1,
                observationAction: _wellObservationAction(),
                isSaving: _isSaving || _failedPlate != null || _hasConflict,
                onEdit: _editSelectedWell,
                onAssignGroup: _assignGroupToSelection,
                onAssignCells: _assignCellConditions,
                onAssignAssay: _assignAssayConditions,
                onMediumChange: _calculateMediumChange,
                onApplyDilution: _openDilutionBuilder,
                onRestoreSelection: _editorController.canRestoreSelection
                    ? _editorController.restoreSelection
                    : null,
                onClearSelection: _clearSelection,
                onBulkResultImport: _openBulkResultImport,
                onSequentialResults: _openSequentialResults,
                onShowDetails: _showSelectedWellDetails,
              ),
        body: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : plate == null && _loadError != null
                  ? _PlateLoadError(onRetry: _loadPlate, error: _loadError)
                  : plate == null
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          controller: _mobileScroll,
                          padding:
                              EdgeInsets.fromLTRB(20, short ? 4 : 20, 20, 96),
                          children: [
                            ..._notices(),
                            _PlateWorkspaceIntro(
                              title: widget.experimentTitle,
                              report: _plateValidationService.validate(plate),
                              onOpenOverview: _showPlateOverview,
                            ),
                            SizedBox(height: short ? 4 : 18),
                            PlateGrid(
                              roundControls: _roundControls(plate),
                              doseGridAction: _doseGridAction(),
                              analysisWarningAction: AnalysisWarningAction(
                                plate: plate,
                                onPressed: _locked ? null : _showPlateAnalysis,
                              ),
                              missingResultAction:
                                  _editorController.view == PlateView.results
                                      ? _missingResultAction(plate)
                                      : null,
                              view: _editorController.view,
                              onViewChanged: _editorController.setView,
                              plate: plate,
                              selectedPositions: _selectedPositions,
                              requestedCellSize: _plateCellSize,
                              onZoomOut:
                                  _canZoomPlateOut ? _zoomPlateOut : null,
                              onFit: _plateCellSize == null
                                  ? null
                                  : _fitPlateToScreen,
                              onZoomIn: _canZoomPlateIn ? _zoomPlateIn : null,
                              onSelected: _selectSingleWell,
                              onRangeSelected: _selectRangeTo,
                              onRectangleSelected:
                                  _editorController.selectRectangle,
                              onRowSelected: _selectRow,
                              onColumnSelected: _selectColumn,
                            ),
                            const SizedBox(height: 18),
                            const _PlateWorkspaceHint(),
                          ],
                        ),
        ),
      ),
    );
  }

  List<Widget> _notices() => [
        ..._recoveryNotices(),
        if (_loadError != null && widget.cloudSync)
          InlineErrorPanel(
              message: _loadError is PlateRepositoryFailure
                  ? (_loadError as PlateRepositoryFailure).message
                  : '서버에서 Plate를 불러오지 못했습니다. 다시 시도해 주세요.'),
        if (_saveError != null) ...[
          SaveStatusIndicator(
            status: SaveStatus.failed,
            savedAt: _lastSavedAt,
            onRetry: _hasConflict ? null : _retryPlateSave,
            serverBacked: widget.cloudSync,
          ),
          if (_failedPlate case final draft?
              when _plate != null && draft.roundNumber > _plate!.roundNumber)
            Text(widget.cloudSync
                ? '${draft.roundTitle} 시작을 확인하지 못했습니다. 이 화면에는 이전 회차가 표시됩니다.'
                : '${draft.roundTitle} 시작을 저장하지 못했습니다. 기존 회차가 유지됩니다.'),
          if (_failedPlate case final draft?)
            for (final well in draft.wells)
              if (well.observations.isNotEmpty &&
                  _plate != null &&
                  well.observations.length >
                      (_plate!.wells
                              .where((w) => w.position == well.position)
                              .firstOrNull
                              ?.observations
                              .length ??
                          0))
                SelectableText(
                    '${well.label} 미저장 관찰 메모 · ${well.observations.last.text}'),
          if (_saveFailureMessage case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(message),
            ),
          if (_hasConflict)
            Wrap(spacing: 8, children: [
              if (_failedResult != null)
                FilledButton.tonal(
                  key: const ValueKey('compare-plate-result'),
                  onPressed: _isSaving ? null : _compareCloudResult,
                  child: const Text('내 입력과 비교'),
                ),
              if (_failedResult == null && _failedBatch != null)
                FilledButton.tonal(
                  key: const ValueKey('compare-plate-batch'),
                  onPressed: _reviewingDraft ? null : () => _reviewCheckpoint(),
                  child: const Text('미저장 칸 비교'),
                ),
              TextButton(
                key: const ValueKey('resolve-plate-conflict'),
                onPressed: _isSaving ? null : _reloadCloudPlate,
                child: const Text('최신 Plate 불러오기'),
              ),
            ])
          else
            TextButton(
              onPressed: _isSaving
                  ? null
                  : () => _confirmFailedSaveExit(exitAfter: false),
              child: const Text('실패한 변경 처리'),
            ),
          const SizedBox(height: 12),
        ],
        if (_readOnly) ...[
          const _ReadOnlyPlateBanner(),
          const SizedBox(height: 18),
        ],
      ];

  Future<void> _compareCloudResult() async {
    final draft = _failedResult;
    if (draft == null ||
        !_hasConflict ||
        _isLoading ||
        _isSaving ||
        _confirmingExit) {
      return;
    }
    _confirmingExit = true;
    try {
      // A successful read advances the repository's revision. Keep its matching
      // snapshot as the editor base, even if Esc dismisses the comparison.
      await _loadPlate(refresh: true, keepConflict: true);
      if (!mounted || _loadError != null) return;
      final latest = _plate!;
      final server = latest.wells
          .where((well) => well.position == draft.mine.position)
          .firstOrNull;
      final sameSession =
          _failedBatch == null || _failedBatch!.fence == _recoveryFence;
      final merged = _readOnly || !sameSession ? null : draft.applyTo(latest);
      final choice = await _reviewResult(context,
          desktop: _desktop,
          draft: draft,
          server: server,
          readOnly: _readOnly || !sameSession,
          changedRound: !draft.sameRound(latest),
          canApply: merged != null);
      if (!mounted || choice == null) return;
      final failed = _failedPlate;
      final batch = _failedBatch;
      setState(_clearFailedDraft);
      if (choice == _ResultChoice.server || merged == null || server == null) {
        await widget.recovery?.clear();
        return;
      }
      final saved = await _savePlate(
        merged,
        resultEdit: merged.wellAt(draft.mine.position),
        changeSummary: '서버 기록 비교 후 결과 수정: ${server.label}',
      );
      if (!mounted || saved || _saveError != null) return;
      // Cancelling the required unit correction review isn't a discard.
      setState(() {
        _failedPlate = failed;
        _failedBatch = batch;
        _failedResult = draft;
        _saveError = const PlateWriteConflict();
      });
    } finally {
      _confirmingExit = false;
    }
  }

  Future<void> _reloadCloudPlate() async {
    if (_isLoading || _isSaving || _confirmingExit) return;
    if (_failedPlate != null) {
      _confirmingExit = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('최신 Plate를 불러올까요?'),
          content: const Text('서버 기록을 불러오면 이번 미저장 변경을 폐기합니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('계속 확인'),
            ),
            FilledButton(
              key: const ValueKey('confirm-reload-cloud-plate'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('폐기하고 불러오기'),
            ),
          ],
        ),
      );
      _confirmingExit = false;
      if (!mounted || discard != true) return;
    }
    await _loadPlate(refresh: true);
    if (mounted && _loadError == null) await widget.recovery?.clear();
  }

  Future<void> _confirmFailedSaveExit({bool exitAfter = true}) async {
    if (_confirmingExit || _failedPlate == null) return;
    _confirmingExit = true;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('저장되지 않은 Plate 변경이 있습니다'),
        content: Text(_hasConflict
            ? '다른 기기에서 이 Plate가 변경됐습니다. 이 화면을 닫으려면 이번 미저장 변경을 폐기해 주세요.'
            : '변경을 다시 저장하거나 명시적으로 폐기해야 합니다.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('계속 확인')),
          TextButton(
              onPressed: () => Navigator.pop(context, 'discard'),
              child: const Text('변경 폐기')),
          if (!_hasConflict)
            FilledButton(
                onPressed: () => Navigator.pop(context, 'retry'),
                child: const Text('다시 저장')),
        ],
      ),
    );
    _confirmingExit = false;
    if (!mounted || action == null) return;
    if (action == 'retry') {
      await _retryPlateSave();
      if (!mounted || _failedPlate != null) return;
    } else {
      setState(_clearFailedDraft);
      await widget.recovery?.clear();
    }
    if (exitAfter && mounted) {
      setState(() => _allowPop = true);
      Navigator.pop(context);
    }
  }

  Well? get _selectedWell {
    final plate = _plate;
    final position = _selectedPosition;
    if (plate == null || position == null) {
      return null;
    }
    return plate.wellAt(position);
  }

  SaveStatus get _plateSaveStatus {
    if (_isSaving) return SaveStatus.saving;
    if (_saveError != null) return SaveStatus.failed;
    return SaveStatus.saved;
  }

  WellGroup? get _selectedGroup {
    final plate = _plate;
    final groupId = _selectedWell?.groupId;
    if (plate == null || groupId == null) {
      return null;
    }
    return plate.groups.cast<WellGroup?>().firstWhere(
          (group) => group?.id == groupId,
          orElse: () => null,
        );
  }

  void _clearFailedDraft() {
    _failedPlate = null;
    _failedBatch = null;
    _failedResult = null;
    _panelDirty = false;
    _formEpoch++;
    _saveError = null;
    _failedSuccessMessage = null;
    _failedChangeSummary = null;
    _reviewedConditionDraft = null;
  }

  Future<void> _loadPlate(
      {bool refresh = false, bool keepConflict = false}) async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final stored = await widget.repository.loadPlate(widget.experimentId);
      final plate = stored ?? _buildDefaultPlate();
      if (stored == null && !_readOnly && !widget.cloudSync) {
        await widget.repository.savePlate(plate);
      }

      if (!mounted) {
        return;
      }
      setState(() {
        _plate = plate;
        _isLoading = false;
        _loadError = null;
        _lastSavedAt = widget.cloudSync ? null : DateTime.now();
        if (refresh) {
          _undoHistory.clear();
          _nextUnit = null;
          if (!keepConflict) _clearFailedDraft();
        }
      });
      if (refresh) return;
      if (widget.openMissingResultsOnLoad && !_readOnly) {
        // The note's snapshot can be older than the Plate just loaded.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openSequentialResults(missingOnly: true);
        });
        return;
      }
      if (widget.openAnalysisOnLoad) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showPlateAnalysis();
        });
      }
      final initialPosition = widget.initialPosition;
      if (initialPosition != null &&
          plate.wells.any((well) => well.position == initialPosition)) {
        _editorController.selectWell(initialPosition);
        if (!_readOnly && !_desktop) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _editSelectedWell();
          });
        }
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _loadError = error;
      });
    }
  }

  Plate _buildDefaultPlate() {
    return Plate(
      id: 'plate-${widget.experimentId}',
      experimentId: widget.experimentId,
      name: '96-well Plate',
    );
  }

  bool get _canZoomPlateOut => _editorController.canZoomOut;

  bool get _canZoomPlateIn => _editorController.canZoomIn;

  void _zoomPlateOut() => _editorController.zoomOut();

  void _zoomPlateIn() => _editorController.zoomIn();

  void _fitPlateToScreen() => _editorController.fitToScreen();

  void _selectSingleWell(WellPosition position) {
    _editorController.selectWell(position);
    if (_readOnly) _showSelectedWellDetails();
  }

  void _selectRangeTo(WellPosition position) =>
      _editorController.selectRangeTo(position);

  void _selectRow(int rowIndex) {
    final plate = _plate;
    if (plate == null) {
      return;
    }
    _editorController.selectRow(rowIndex, plate.columnCount);
  }

  void _selectColumn(int columnIndex) {
    final plate = _plate;
    if (plate == null) {
      return;
    }
    _editorController.selectColumn(columnIndex, plate.rowCount);
  }

  void _clearSelection() => _editorController.clearSelection();

  Future<void> _saveCurrentPlateAsTemplate() async {
    final plate = _plate;
    if (plate == null) {
      return;
    }
    final draft = await _editTemplateName(context,
        desktop: _desktop,
        cloudSync: widget.cloudSync,
        initialName: '${plate.name} 템플릿',
        offerNotes: _plateHasNotes(plate));
    if (!mounted || draft == null) {
      return;
    }

    final now = DateTime.now().toUtc();
    final template = PlateTemplate.fromPlate(
      id: 'template-${now.microsecondsSinceEpoch}',
      name: draft.name,
      plate: plate,
      includeNotes: draft.includeNotes,
      createdAt: now,
    );
    try {
      await widget.templateRepository.saveTemplate(template);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('템플릿을 저장하지 못했습니다: $error')));
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('“${draft.name}” 템플릿을 저장했습니다.')));
    }
  }

  Future<void> _chooseAndApplyTemplate() async {
    final plate = _plate;
    if (plate == null || _readOnly || _isSaving || _failedPlate != null) {
      return;
    }
    if (plate.hasMultipleRounds || plate.hasMeasurements) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('측정값이 있는 Plate입니다'),
          content: const Text(
              '템플릿 적용은 기존 배치와 결과를 교체하므로 이 Plate에는 적용할 수 없습니다. 새 실험을 만들 때 템플릿을 선택하세요. 기록 정정은 well 편집·그룹 지정·희석 적용에서 변경 내용을 확인한 뒤 진행할 수 있습니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('확인'))
          ],
        ),
      );
      return;
    }
    final templates = await _loadPlateTemplatesForAction();
    if (templates == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (templates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('저장된 Plate 템플릿이 없습니다.')));
      return;
    }

    List<Widget> options(BuildContext context) => [
          for (final template in templates)
            ListTile(
              key: ValueKey('plate-template-${template.id}'),
              onTap: () => Navigator.of(context).pop(template),
              leading: const Icon(Icons.view_module_outlined),
              title: Text(
                  template.name.orPlaceholder('이름 미입력', desktop: _desktop)),
              subtitle:
                  Text(_templateSummary(template, cloudSync: widget.cloudSync)),
              trailing: _desktop ? const Text('선택') : null,
            ),
        ];
    final selected = _desktop
        ? await showWorkspaceDialog<PlateTemplate>(
            context: context,
            title: '적용할 Plate 템플릿',
            maxWidth: 740,
            expand: false,
            builder: (context) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(12),
                children: options(context)))
        : await showDialog<PlateTemplate>(
            context: context,
            builder: (context) => SimpleDialog(
                title: const Text('적용할 Plate 템플릿'),
                children: options(context)));
    if (selected == null || !mounted) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('“${selected.name}”을 적용할까요?'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                '현재 Plate의 배치와 조건이 교체됩니다. 측정 결과와 분석 제외 상태는 템플릿에 포함되지 않습니다.'),
            if (plate.wells.any((w) => w.observations.isNotEmpty))
              const Text('기존 관찰 메모는 같은 좌표에 유지됩니다.'),
            if (selected.hasNotes || _plateHasNotes(plate)) ...[
              const SizedBox(height: 12),
              Text(
                  selected.hasNotes
                      ? '템플릿의 Plate·그룹·well 메모도 복사됩니다. 기존 메모는 교체됩니다.'
                      : '이 템플릿에는 메모가 없어 기존 Plate·그룹·well 메모가 지워집니다.',
                  style: Theme.of(context).textTheme.titleSmall),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('confirm-apply-plate-template'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('적용'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final updated = selected.instantiate(
      plateId: plate.id,
      experimentId: plate.experimentId,
      plateName: plate.name,
    );
    final observations = {
      for (final w in plate.wells)
        if (w.observations.isNotEmpty) w.position: w.observations,
    };
    if (!updated.wells
        .map((w) => w.position)
        .toSet()
        .containsAll(observations.keys)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('관찰 메모가 있는 좌표를 포함하는 템플릿을 선택해 주세요.')));
      return;
    }
    final saved = await _savePlate(
      updated.copyWith(wells: [
        for (final well in updated.wells)
          well.copyWith(observations: observations[well.position] ?? const []),
      ]),
      successMessage: '“${selected.name}” 템플릿을 적용했습니다.',
      changeSummary: '템플릿 적용: ${selected.name}',
      exclusionSource: ExclusionChangeSource.template,
    );
    if (saved && mounted) {
      _clearSelection();
    }
  }

  Future<void> _managePlateTemplates() async {
    final templates = await _loadPlateTemplatesForAction();
    if (templates == null || !mounted) {
      return;
    }
    if (templates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('관리할 Plate 템플릿이 없습니다.')));
      return;
    }

    final management = _PlateTemplateManagementDialog(
        desktop: _desktop,
        cloudSync: widget.cloudSync,
        initialTemplates: templates,
        repository: widget.templateRepository,
        onMessage: (message) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        });
    if (_desktop) {
      await showWorkspaceDialog<void>(
          context: context,
          title: 'Plate 템플릿 관리',
          expand: false,
          maxWidth: 800,
          builder: (_) => management);
    } else {
      await showDialog<void>(context: context, builder: (_) => management);
    }
  }

  Future<List<PlateTemplate>?> _loadPlateTemplatesForAction() async {
    try {
      return DefaultPlateTemplates.mergeWithSaved(
        await widget.templateRepository.loadTemplates(),
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('템플릿을 불러오지 못했습니다: $error')));
      }
      return null;
    }
  }

  Future<T?> _showTool<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    String? title,
    double maxWidth = 920,
    double maxHeight = 740,
    bool expand = true,
    bool editing = false,
  }) {
    if (_desktop) {
      return showWorkspaceDialog<T>(
        context: context,
        title: title,
        builder: builder,
        expand: expand,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
    }
    dismissMobileInput();
    return showModalBottomSheet<T>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: !editing,
      isDismissible: !editing,
      enableDrag: !editing,
      builder: builder,
    );
  }

  Future<void> _showPlateExport() async {
    final plate = _plate;
    if (plate == null) {
      return;
    }

    final exportText = _plateExportService.buildTsv(plate);
    if (_desktop) {
      await showWorkspaceDialog<void>(
        context: context,
        title: 'Plate 전체 내보내기',
        maxWidth: 940,
        maxHeight: 660,
        builder: (_) => _DesktopPlateExport(
          exportText: exportText,
          fileName: _plateExportFileName(plate.name),
          documentExchangeService: widget.documentExchangeService,
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PlateExportSheet(
        exportText: exportText,
        fileName: _plateExportFileName(plate.name),
        documentExchangeService: widget.documentExchangeService,
      ),
    );
  }

  Future<void> _showPlateOverview() async {
    final plate = _plate;
    if (plate == null) return;
    if (_desktop) {
      await showWorkspaceDialog<void>(
        context: context,
        title: 'Plate 요약 및 준비 점검',
        maxWidth: 1020,
        builder: (dialogContext) => _DesktopPlateOverview(
          plate: plate,
          report: _plateValidationService.validate(plate),
          onSelect: _locked
              ? null
              : (position) {
                  Navigator.pop(dialogContext);
                  if (!_locked) _editorController.selectWell(position);
                },
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              'Plate 요약 및 준비 점검',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _PlateSummaryCard(plate: plate),
            const SizedBox(height: 12),
            _PlateValidationCard(
              report: _plateValidationService.validate(plate),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPlateAnalysis() async {
    if (_plate == null) return;
    var number = _plate!.roundNumber;
    String? feedback;
    await _showTool<void>(
      context: context,
      title: 'Plate 분석',
      maxWidth: 1100,
      builder: (sheetContext) => StatefulBuilder(builder: (context, refresh) {
        final current = _plate!;
        final plate = current.roundAt(number);
        final picker = current.hasMultipleRounds
            ? _analysisRoundPicker(
                current,
                number,
                (value) => refresh(() {
                      number = value;
                      feedback = null;
                    }))
            : null;
        final report = _plateAnalysisService.analyze(plate);
        final targets = <(String?, String, CellCondition?, AssayCondition?),
            PlateAnalysisSeries>{};
        for (final series in report.series.where((s) => s.replicateCount > 0)) {
          targets[(
            series.groupId,
            series.resultUnit,
            series.cellCondition,
            series.assayCondition
          )] = series;
        }
        final referenceActions = <Widget>[
          if (!plate.isHistorical &&
              !_readOnly &&
              _failedPlate == null &&
              !_hasConflict)
            for (final target in targets.values)
              OutlinedButton.icon(
                key: ValueKey(
                    'edit-reference-${target.groupId}-${target.resultUnit}${target.cellCondition == null ? '' : '-${target.cellCondition!.key}'}${target.assayCondition == null ? '' : '-assay-${target.assayCondition!.key}'}'),
                icon: const Icon(Icons.tune),
                label: Text(
                    '${target.groupId == null ? '그룹 없음' : target.label} · ${target.resultUnit}${target.cellCondition == null ? '' : ' · ${target.cellCondition!.label}'}${target.assayCondition == null ? '' : ' · ${target.assayCondition!.label}'} 기준 설정'),
                onPressed: () async {
                  await _showTool<void>(
                    context: context,
                    editing: true,
                    expand: false,
                    maxWidth: 840,
                    builder: (_) => AnalysisReferenceSheet(
                      desktop: _desktop,
                      plate: plate,
                      groupId: target.groupId,
                      cellCondition: target.cellCondition,
                      assayCondition: target.assayCondition,
                      groupLabel:
                          target.groupId == null ? '그룹 없음' : target.label,
                      resultUnit: target.resultUnit,
                      onSave: (selection) => _savePlate(
                          _plate!.copyWith(
                            analysisReferences: [
                              for (final item in _plate!.analysisReferences)
                                if (item.groupId != target.groupId ||
                                    item.resultUnit != target.resultUnit ||
                                    item.cellCondition !=
                                        target.cellCondition ||
                                    item.assayCondition !=
                                        target.assayCondition)
                                  item,
                              if (selection != null) selection,
                            ],
                          ),
                          changeSummary:
                              '분석 기준 변경: ${target.label} · ${target.resultUnit} · ${target.cellCondition?.label ?? '세포 조건 미지정'} · ${target.assayCondition?.label ?? '배지·용매 미지정'}',
                          retainFailedDraft: false,
                          showSuccessMessage: false),
                    ),
                  );
                  _clearSheetSaveError();
                  if (sheetContext.mounted) refresh(() {});
                },
              ),
        ];
        if (_desktop) {
          void notify(String message) {
            if (context.mounted && number == plate.roundNumber) {
              refresh(() => feedback = message);
            }
          }

          final analysis = _DesktopPlateAnalysis(
            report: report,
            referenceActions: referenceActions,
            feedback: feedback,
            onCopy: () => _copyAnalysisExport(plate, notify: notify),
            onShare: (shareContext) =>
                _shareAnalysisExport(plate, shareContext, notify: notify),
          );
          if (picker == null) return analysis;
          return Column(children: [
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: picker),
            Expanded(child: analysis),
          ]);
        }
        return SafeArea(
            child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('분석', style: Theme.of(context).textTheme.titleLarge),
            if (picker != null) picker,
            const Text(
                '세포·배지·용매 조건과 결과 단위가 같은 well끼리 분석합니다. 배지·용매 미지정은 조건 일치를 보장하지 않습니다.'),
            AnalysisWarningSummary(report: report),
            ...referenceActions,
            const SizedBox(height: 12),
            _PlateAnalysisCard(
              report: report,
              onCopy: () => _copyAnalysisExport(plate),
              onShare: (shareContext) =>
                  _shareAnalysisExport(plate, shareContext),
            ),
          ],
        ));
      }),
    );
  }

  Widget? _wellObservationAction() {
    if (_selectedPositions.length != 1) return null;
    final well = _selectedWell;
    if (well == null || (_readOnly && !well.hasMemo)) return null;
    final count = well.observations.length;
    return TextButton.icon(
      key: const ValueKey('well-observation'),
      style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6)),
      onPressed: _locked ? null : () => _observeWell(well),
      icon:
          Icon(well.hasMemo ? Icons.comment : Icons.comment_outlined, size: 17),
      label: Text(count == 0 ? '메모' : '메모 $count'),
    );
  }

  Future<void> _observeWell(Well well) async {
    final plate = _plate;
    if (plate == null || _locked) return;
    final entry = await showObservationEditor(context,
        target: '${well.label} well',
        entries: well.observations,
        legacyNote: well.note,
        desktop: _desktop,
        readOnly: _readOnly);
    if (!mounted ||
        entry == null ||
        _readOnly ||
        _locked ||
        !identical(plate, _plate)) {
      return;
    }
    final updated = well.copyWith(
        observations: List.unmodifiable([...well.observations, entry]));
    await _savePlate(
        plate.copyWith(wells: [
          for (final item in plate.wells)
            item.position == well.position ? updated : item,
        ]),
        changeSummary: '관찰 메모 추가 · ${well.label}',
        successMessage: '${well.label} 관찰 메모 저장됨');
  }

  Future<void> _showSelectedWellDetails() async {
    if (_selectedWell == null) return;
    await _showTool<void>(
      context: context,
      maxWidth: 580,
      expand: false,
      title: 'Well 상세 정보',
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: _WellDetailCard(
            plate: _plate!,
            well: _selectedWell,
            group: _selectedGroup,
            onExclusionReview: () {
              Navigator.pop(sheetContext);
              _showExclusionReview();
            },
            onEdit: _readOnly || _panelDirty
                ? null
                : () {
                    Navigator.pop(sheetContext);
                    _editSelectedWell();
                  },
          ),
        ),
      ),
    );
  }

  void _showExportMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyAnalysisExport(Plate plate,
      {ValueChanged<String>? notify}) async {
    final report = _plateAnalysisService.analyze(plate);
    final exportText = _plateAnalysisExportService.buildTsv(plate, report);
    final feedback = notify ?? _showExportMessage;
    try {
      await Clipboard.setData(ClipboardData(text: exportText));
      feedback('분석 TSV를 클립보드에 복사했습니다.');
    } on Object {
      feedback('복사하지 못했습니다. 클립보드 권한을 확인하세요.');
    }
  }

  Future<void> _shareAnalysisExport(Plate plate, BuildContext shareContext,
      {ValueChanged<String>? notify}) async {
    final report = _plateAnalysisService.analyze(plate);
    final exportText = _plateAnalysisExportService.buildTsv(plate, report);
    final feedback = notify ?? _showExportMessage;
    try {
      final status = await widget.documentExchangeService.shareTextDocument(
        content: exportText,
        fileName: _plateAnalysisFileName(plate.hasMultipleRounds
            ? '${plate.name}-${plate.roundNumber}회차'
            : plate.name),
        mimeType: 'text/tab-separated-values',
        subject: '${plate.name} 기본 분석',
        sharePositionOrigin: _sharePositionOrigin(shareContext),
      );
      if (status == DocumentShareStatus.dismissed) return;
      feedback(status == DocumentShareStatus.success
          ? '분석 TSV 공유를 완료했습니다.'
          : '이 기기에서는 파일 공유를 사용할 수 없습니다.');
    } on Object {
      feedback('분석 파일을 공유하지 못했습니다. 다시 시도해 주세요.');
    }
  }

  Future<void> _openBulkResultImport({
    bool desktop = false,
    bool pasteClipboard = false,
  }) async {
    final plate = _plate;
    if (plate == null ||
        _readOnly ||
        _panelDirty ||
        _isSaving ||
        _failedPlate != null ||
        _hasConflict ||
        _isLoading) {
      return;
    }

    final sheet = _BulkResultImportSheet(
      plate: plate,
      onDraft: widget.recovery == null
          ? null
          : (after, raw) => _trackPlateInput(plate, after, '결과 일괄 입력', raw),
      service: _plateResultImportService,
      documentExchangeService: widget.documentExchangeService,
      desktop: desktop,
      selection: Set.unmodifiable(_selectedPositions),
      pasteClipboard: pasteClipboard,
    );
    final draft = await _showTool<_BulkResultImportDraft>(
      context: context,
      maxWidth: 940,
      expand: false,
      editing: true,
      builder: (_) => sheet,
    );
    if (!mounted || !identical(_plate, plate)) return;
    if (draft == null) {
      await widget.recovery?.clear();
      return;
    }

    final importedAt = DateTime.now().toUtc();
    final updated = _plateResultImportService
        .apply(
      plate: plate,
      preview: draft.preview,
      resultUnit: draft.resultUnit,
    )
        .copyWith(
      importHistory: [
        PlateResultImportRecord(
          id: 'import-${importedAt.microsecondsSinceEpoch}',
          sourceName: draft.sourceName,
          importedAt: importedAt,
          valueCount: draft.preview.valueCount,
          resultUnit: draft.resultUnit,
        ),
        ...plate.importHistory,
      ],
    );
    await _savePlate(
      updated,
      successMessage: '${draft.preview.valueCount}개 well 결과를 입력했습니다.',
      changeSummary: '결과 일괄 입력: ${draft.preview.valueCount}개 well',
    );
  }

  Future<void> _openDilutionBuilder() async {
    final plate = _plate;
    if (plate == null) {
      return;
    }

    final draft = await _showTool<_DilutionDraft>(
      context: context,
      maxWidth: 1020,
      expand: false,
      builder: (_) => _DilutionBuilderSheet(
        desktop: _desktop,
        selectedCount: _selectedPositions.length,
        suggestedColor: _groupColors[plate.groups.length % _groupColors.length],
      ),
    );

    if (draft == null || !mounted) {
      return;
    }

    final group = WellGroup(
      id: 'dilution-${DateTime.now().microsecondsSinceEpoch}',
      name: draft.groupName,
      shortLabel: draft.shortLabel,
      color: draft.color,
      role: WellRole.treatment,
      concentrationUnit: draft.unit,
    );
    final updated = _plateDilutionService.applySeries(
      plate: plate,
      plan: draft.plan,
      group: group,
      replicateCount: draft.replicateCount,
      zeroControlRole: draft.zeroControlRole,
      volumePerWell: draft.volumePerWell,
      volumeUnit: draft.volumeUnit,
      selectedPositions: _selectedPositions,
    );
    final previousGroups = {for (final g in plate.groups) g.id: g};
    final before = {for (final w in plate.wells) w.position: w};
    final conflicts = <String>[];
    String placement(Well well, WellGroup? group) => [
          if (group != null)
            group.name.orPlaceholder('그룹명 미입력', desktop: _desktop),
          well.role.label,
          if (well.concentrationValue != null)
            _formatConcentrationLabel(well.concentrationValue!,
                well.concentrationUnit ?? group?.concentrationUnit),
          if (well.volumeValue != null)
            '${_formatDose(well.volumeValue!)} ${well.volumeUnit}',
          if (well.replicateIndex != null) '반복 ${well.replicateIndex}',
        ].join(' · ');
    for (final next in updated.wells.where((w) => w.groupId == group.id)) {
      final old = before[next.position]!;
      if (old.isUsed) {
        conflicts.add(
            '${old.label}  ${placement(old, previousGroups[old.groupId])} → ${placement(next, group)}');
      }
    }
    if (conflicts.isNotEmpty) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('사용 중인 ${conflicts.length}개 well의 배치를 바꿀까요?'),
                content:
                    SingleChildScrollView(child: Text(conflicts.join('\n'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('범위 다시 선택')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('배치 변경')),
                ],
              ));
      if (confirmed != true || !mounted) return;
    }
    await _savePlate(updated, changeSummary: '희석 계산 적용: ${group.name}');
  }

  Future<void> _assignGroupToSelection() async {
    final plate = _plate;
    if (plate == null || _selectedPositions.isEmpty) {
      return;
    }

    final group = await _showTool<WellGroup>(
      context: context,
      maxWidth: 800,
      expand: false,
      builder: (_) => _GroupEditorSheet(
        desktop: _desktop,
        groups: plate.groups,
        wells: plate.wells,
        selectedCount: _selectedPositions.length,
        suggestedColor: _groupColors[plate.groups.length % _groupColors.length],
      ),
    );

    if (group == null) return;
    final byId = {for (final g in plate.groups) g.id: g};
    final updatedWells = plate.wells.map((well) {
      if (!_selectedPositions.contains(well.position)) {
        return well;
      }
      return well.copyWith(
        groupId: group.id,
        role: group.role,
        concentrationUnit: well.concentrationUnit ??
            (well.concentrationValue == null
                ? group.concentrationUnit
                : byId[well.groupId]?.concentrationUnit ?? ''),
      );
    }).toList();

    await _savePlate(
      plate.copyWith(
          groups: [...plate.groups, if (!byId.containsKey(group.id)) group],
          wells: updatedWells),
      changeSummary:
          '그룹 지정: ${group.name} (${_selectedPositions.length}개 well)',
    );
  }

  List<Well> _missingTargets(Plate plate) => plate.missingResults(
      within: _selectedPositions.isEmpty ? null : _selectedPositions);

  Widget? _missingResultAction(Plate plate) {
    if (_readOnly) return null;
    final targets = _missingTargets(plate);
    if (targets.isEmpty) {
      if (_selectedPositions.isEmpty || plate.missingResults().isEmpty) {
        return null;
      }
      return const Text('선택 범위에 미입력 칸이 없습니다. 전체를 보려면 선택을 해제하세요.');
    }
    final scope = _selectedPositions.isEmpty ? 'Plate' : '선택 범위';
    return FilledButton.tonalIcon(
      key: const ValueKey('plate-fill-missing'),
      onPressed:
          _locked ? null : () => _openSequentialResults(missingOnly: true),
      icon: const Icon(Icons.playlist_add_check, size: 18),
      label: Text('$scope 미입력 ${targets.length}칸 채우기'),
    );
  }

  Future<void> _openSequentialResults({bool missingOnly = false}) async {
    final plate = _plate;
    if (_readOnly || plate == null || _isLoading || _locked) return;
    final selectedForEntry = Set<WellPosition>.unmodifiable(missingOnly
        ? _missingTargets(plate).map((w) => w.position)
        : _selectedPositions);
    if (missingOnly && selectedForEntry.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('현재 미입력 칸이 없습니다.')));
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _showTool<void>(
      context: context,
      editing: true,
      expand: false,
      maxWidth: 860,
      builder: (_) => SequentialResultSheet(
        onDraftChanged: _trackResult,
        reviewUnitChangesOnSave: true,
        desktop: _desktop,
        plate: plate,
        selectedPositions: selectedForEntry,
        missingOnly: missingOnly,
        recentUnits: [..._recentResultUnits],
        onFinished: (saved, skipped) {
          if (!mounted || (saved == 0 && skipped == 0)) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(missingOnly
                  ? '저장 $saved칸 · 미입력 ${selectedForEntry.length - saved}칸 남음'
                  : '이번 입력 · 저장 $saved개 · 건너뜀 $skipped개'),
              showCloseIcon: true,
            ));
        },
        failureMessage: () => _saveFailureMessage,
        // On conflict the editor retains a changed result. A no-op save
        // has no draft, but must still leave this stale sheet to refresh.
        exitForConflict: () => _hasConflict,
        onUnitSaved: (unit) {
          _recentResultUnits.remove(unit);
          _recentResultUnits.insert(0, unit);
          if (_recentResultUnits.length > 8) _recentResultUnits.removeLast();
        },
        start: _selectedPosition ??
            const WellPosition(rowIndex: 0, columnIndex: 0),
        onPositionChanged: (position) {
          // Keep the original range available for revisiting skipped results.
          if (missingOnly) return;
          _editorController.clearSelection();
          _editorController.selectWell(position);
        },
        onSave: (updated) async {
          final current = _plate!;
          if (missingOnly &&
              (!selectedForEntry.contains(updated.position) ||
                  !current.wellAt(updated.position).needsResult)) {
            return false;
          }
          return _savePlate(
            current.copyWith(wells: [
              for (final well in current.wells)
                well.position == updated.position ? updated : well,
            ]),
            resultEdit: updated,
            changeSummary: '결과 연속 입력: ${updated.label}',
            retainFailedDraft: false,
            showSuccessMessage: false,
          );
        },
      ),
    );
    if (mounted && _hasConflict && _failedResult != null) {
      await _compareCloudResult();
    }
    // Leaving continuous entry discards any failed, unsaved correction approval.
    // A later edit must be reviewed again, even if its values happen to match.
    _reviewedConditionDraft = null;
    _clearSheetSaveError();
  }

  void _clearSheetSaveError() {
    if (mounted &&
        _failedPlate == null &&
        !_hasConflict &&
        _saveError != null) {
      setState(() => _saveError = null);
    }
  }

  Future<void> _assignCellConditions() async {
    final plate = _plate;
    if (plate == null ||
        _readOnly ||
        _isSaving ||
        _failedPlate != null ||
        _selectedPositions.isEmpty) {
      return;
    }
    final positions = {..._selectedPositions};
    dismissMobileInput();
    final draft = await showModalBottomSheet<CellConditionDraft>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => CellConditionSheet(
        onDraftChanged: widget.recovery == null
            ? null
            : (draft, raw) => _trackCells(plate, positions, draft, raw),
        wells:
            plate.wells.where((w) => positions.contains(w.position)).toList(),
        available:
            plate.wells.map((w) => w.cellCondition).nonNulls.toSet().toList(),
      ),
    );
    if (draft == null || !mounted) return;
    await _applyCellDraft(plate, positions, draft);
  }

  Future<bool> _applyCellDraft(Plate plate, Set<WellPosition> positions,
      CellConditionDraft draft) async {
    if (plate != _plate) return false;
    return _saveConditionEdit(
        plate, _cellEdit(plate, positions, draft), positions, PlateView.cells,
        changeSummary:
            '세포 조건 지정: ${positions.map((p) => p.label).join(', ')} · ${draft.description}');
  }

  Future<void> _assignAssayConditions() async {
    final plate = _plate;
    if (plate == null ||
        _readOnly ||
        _isSaving ||
        _failedPlate != null ||
        _selectedPositions.isEmpty) {
      return;
    }
    final positions = {..._selectedPositions};
    dismissMobileInput();
    final draft = await showModalBottomSheet<AssayConditionDraft>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => AssayConditionSheet(
        onDraftChanged: widget.recovery == null
            ? null
            : (draft, raw) => _trackMedium(plate, positions, draft, raw),
        wells:
            plate.wells.where((w) => positions.contains(w.position)).toList(),
        available:
            plate.wells.map((w) => w.assayCondition).nonNulls.toSet().toList(),
      ),
    );
    if (draft == null || !mounted) return;
    await _applyAssayDraft(plate, positions, draft);
  }

  Future<bool> _applyAssayDraft(Plate plate, Set<WellPosition> positions,
      AssayConditionDraft draft) async {
    if (plate != _plate) return false;
    return _saveConditionEdit(plate, _mediumEdit(plate, positions, draft),
        positions, PlateView.medium,
        changeSummary:
            '배지·용매 조건 지정: ${positions.map((p) => p.label).join(', ')} · ${draft.description}');
  }

  Widget _doseGridAction() => TextButton.icon(
        key: const ValueKey('dose-grid-open'),
        onPressed: _locked ? null : _openDoseGrid,
        icon: const Icon(Icons.gradient, size: 18),
        label: const Text('약물 농도표'),
      );

  Future<void> _openDoseGrid() async {
    final plate = _plate;
    if (plate == null || _locked) return;
    final edit = await _showTool<DoseGrid>(
      context: context,
      title: '약물 농도표',
      editing: true,
      expand: false,
      maxWidth: 840,
      builder: (_) => DoseGridSheet(
        plate: plate,
        selected: {..._selectedPositions},
        readOnly: _readOnly,
        desktop: _desktop,
      ),
    );
    if (edit == null || !mounted || _readOnly || _locked || plate != _plate) {
      return;
    }
    await _savePlate(edit.preview,
        successMessage: '약물 농도 ${edit.changed}칸을 저장했습니다.',
        changeSummary: edit.summary);
  }

  Future<void> _calculateMediumChange() async {
    final plate = _plate;
    if (plate == null ||
        _readOnly ||
        _isSaving ||
        _failedPlate != null ||
        _selectedPositions.isEmpty) {
      return;
    }
    final positions = {..._selectedPositions};
    final draft = await _showTool<MediumChangeDraft>(
      context: context,
      editing: true,
      expand: false,
      maxWidth: 920,
      builder: (_) => MediumChangeSheet(
          desktop: _desktop,
          wells: plate.wells
              .where((w) => positions.contains(w.position))
              .toList()),
    );
    if (draft == null || !mounted) return;
    final updated = const PlateMediumChangeService().apply(
      plate: plate,
      positions: positions,
      plan: draft.plan,
      finalMedium: draft.finalMedium,
    );
    await _saveConditionEdit(plate, updated, positions, PlateView.medium,
        changeSummary:
            '추가·교체 계산 조건 기록: ${positions.map((p) => p.label).join(', ')}\n${draft.plan.description}\n최종 배지 ${draft.finalMedium}');
  }

  Future<bool> _saveConditionEdit(
      Plate before, Plate after, Set<WellPosition> positions, PlateView view,
      {required String changeSummary}) async {
    final isCell = view == PlateView.cells;
    final label = isCell ? '세포' : '배지';
    final codes = <String>{};
    var count = 0;
    for (final next
        in after.wells.where((w) => positions.contains(w.position))) {
      final old = before.wellAt(next.position);
      if (isCell) {
        if (next.cellCondition == old.cellCondition) continue;
        codes.add(next.cellCondition == null
            ? '조건 해제'
            : 'C${after.cellOrder.indexOf(next.cellCondition!) + 1}');
      } else {
        // Medium replacement can change volumes or concentrations even with the same medium.
        if (old.assayCondition == next.assayCondition &&
            old.volumeValue == next.volumeValue &&
            old.volumeUnit == next.volumeUnit &&
            old.concentrationValue == next.concentrationValue &&
            old.concentrationUnit == next.concentrationUnit) {
          continue;
        }
        codes.add(next.assayCondition == null
            ? '조건 해제'
            : 'M${after.mediumOrder.indexOf(next.assayCondition!) + 1}');
      }
      count++;
    }
    if (count == 0) {
      unawaited(widget.recovery?.clear());
      _editorController.setView(view);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$label · 변경된 well 없음')));
      if (_desktop) {
        setState(() {
          _formEpoch++;
          _panelDirty = false;
        });
      }
      return true;
    }

    final description =
        codes.length == 1 ? codes.single : '조건 ${codes.length}종';
    final saved = await _savePlate(after,
        changeSummary: changeSummary,
        successMessage: '$label $description · $count개 well 변경');
    if (saved && mounted) _editorController.setView(view);
    return saved;
  }

  Future<void> _editSelectedWell() async {
    if (_readOnly || _isSaving || _panelDirty || _failedPlate != null) {
      return;
    }
    final well = _selectedWell;
    final plate = _plate;
    if (well == null || plate == null) {
      return;
    }

    final draft = await _showTool<_WellRecordDraft>(
      context: context,
      editing: true,
      maxWidth: 800,
      expand: false,
      builder: (context) => _WellRecordSheet(
          well: well,
          desktop: _desktop,
          onDraft: widget.recovery == null
              ? null
              : (updated, raw) =>
                  _trackWell(plate, updated, '${well.label} 상세 수정', raw)),
    );

    if (draft == null) {
      if (mounted) await widget.recovery?.clear();
      return;
    }

    final updated = draft.well;
    final updatedWells = plate.wells
        .map(
          (candidate) =>
              candidate.position == updated.position ? updated : candidate,
        )
        .toList();
    await _savePlate(
      plate.copyWith(wells: updatedWells),
      resultEdit: updated,
      exclusionSource: ExclusionChangeSource.wellEdit,
      exclusionReason: draft.exclusionReason,
      changeSummary:
          'well 수정: ${updated.position.label}${draft.exclusionReason == null ? '' : '\n분석 제외: ${well.excluded ? '제외' : '포함'} → ${updated.excluded ? '제외' : '포함'}\n사유: ${draft.exclusionReason}'}',
    );
  }

  Future<bool> _savePlate(
    Plate plate, {
    String successMessage = 'plate layout을 저장했습니다.',
    bool recordHistory = true,
    String changeSummary = 'Plate 수정',
    ExclusionChangeSource exclusionSource = ExclusionChangeSource.other,
    String? exclusionReason,
    bool retainFailedDraft = true,
    Well? resultEdit,
    bool showSuccessMessage = true,
    bool recovering = false,
  }) async {
    if (_readOnly ||
        _isLoading ||
        (!recovering && _hasConflict) ||
        _isSaving ||
        (!recovering &&
            _failedPlate != null &&
            !identical(plate, _failedPlate))) {
      return false;
    }
    final previous = _plate;
    final startsRound =
        previous != null && plate.roundNumber == previous.roundNumber + 1;
    if (plate.isHistorical ||
        (previous != null &&
            !startsRound &&
            plate.roundNumber != previous.roundNumber)) {
      return false;
    }
    final isRetry = identical(plate, _failedPlate);
    setState(() => _isSaving = true);
    // A failed draft is immutable while retry is pending; retain its reviewed
    // record instead of asking again or appending a duplicate correction.
    // Immediate undo is an explicit reversal with the original review retained.
    if (previous != null && recordHistory && !isRetry) {
      final review = MeasuredConditionReview.compare(previous, plate);
      if (review.changes.isNotEmpty) {
        final fingerprint = jsonEncode([previous.toJson(), plate.toJson()]);
        final record = _reviewedConditionDraft?.fingerprint == fingerprint
            ? _reviewedConditionDraft!.record
            : await _showReview<String>((_) => MeasuredConditionReviewScreen(
                review: review, desktop: _desktop));
        if (!mounted) return false;
        if (record == null) {
          setState(() {
            _isSaving = false;
            _reviewedConditionDraft = null;
          });
          return false;
        }
        _reviewedConditionDraft = (fingerprint: fingerprint, record: record);
        changeSummary = '$changeSummary\n$record';
      } else {
        _reviewedConditionDraft = null;
      }
    }
    final savedAt = DateTime.now().toUtc();
    final events = isRetry
        ? plate.exclusionEvents
        : [
            ...(previous?.exclusionEvents ?? plate.exclusionEvents),
            if (previous != null)
              ...PlateExclusionEvent.changes(
                before: previous.wells,
                after: plate.wells,
                at: savedAt,
                actionId:
                    'exclusion-${savedAt.microsecondsSinceEpoch}-${previous.exclusionEvents.length}',
                source: exclusionSource,
                reason: exclusionReason ?? changeSummary,
              ),
          ];
    final withEvents = plate.copyWith(
        cellOrder: previous?.cellOrder,
        mediumOrder: previous?.mediumOrder,
        exclusionEvents: events);
    final revisions = previous?.revisions ?? plate.revisions;
    final retainedRevisions = revisions.length >= 20
        ? revisions.skip(revisions.length - 19)
        : revisions;
    final plateToSave = recordHistory
        ? withEvents.copyWith(
            revisions: [
              ...retainedRevisions,
              PlateRevision(
                id: 'plate-revision-${savedAt.microsecondsSinceEpoch}',
                changedAt: savedAt,
                summary: changeSummary,
                roundNumber: plate.roundNumber,
                snapshot: previous == null || startsRound
                    ? null
                    : PlateSnapshot.fromPlate(previous),
              ),
            ],
          )
        : withEvents;
    // Checkpoint before the network request. A lost response is resolved by
    // comparing with the next confirmed server snapshot, never by auto-retry.
    final checkpoint = recovering || previous == null || !widget.cloudSync
        ? null
        : _checkpoint(previous, plate, changeSummary.split('\n').first);
    if (checkpoint != null) {
      await widget.recovery?.put(checkpoint.toJson());
      if (!mounted) return false;
    }
    final previousError = _saveError;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      await widget.repository.savePlate(plateToSave);
      if (!recovering) await widget.recovery?.clear();
    } on Object catch (error) {
      if (!mounted) {
        return false;
      }
      setState(() {
        _isSaving = false;
        if (recovering) {
          _saveError = previousError;
          _reviewedConditionDraft = null;
          return;
        }
        final result = isRetry
            ? _failedResult
            : previous != null && resultEdit != null
                ? WellResultDraft.capture(previous, resultEdit)
                : null;
        // The sheet owns ordinary failures. Only transfer a conflict when
        // the parent has a complete, replayable single-result draft.
        if (!retainFailedDraft &&
            !(error is PlateWriteConflict && result != null)) {
          if (widget.cloudSync) _saveError = error;
          return;
        }
        _saveError = error;
        _failedPlate = withEvents;
        _failedBatch = checkpoint;
        _failedResult = result;
        _failedSuccessMessage = successMessage;
        _failedChangeSummary = changeSummary;
        _failedRecordHistory = recordHistory;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _failedPlate != null && _mobileScroll.hasClients) {
          WorkspaceMotion.revealStart(context, _mobileScroll);
        }
      });
      return false;
    }
    if (!mounted) {
      return false;
    }
    setState(() {
      if (startsRound) {
        _undoHistory.clear();
        _recentResultUnits.clear();
      } else if (recordHistory && previous != null) {
        _undoHistory.add(previous);
        if (_undoHistory.length > 20) {
          _undoHistory.removeAt(0);
        }
      }
      _plate = plateToSave;
      _nextUnit = null;
      _isSaving = false;
      _lastSavedAt = DateTime.now();
      _clearFailedDraft();
    });
    if (startsRound) {
      _editorController.clearSelection();
    }
    if (showSuccessMessage && !_desktop) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(successMessage),
            duration: const Duration(seconds: 4),
            persist: !startsRound &&
                recordHistory &&
                MediaQuery.accessibleNavigationOf(context),
            showCloseIcon: true,
            action: recordHistory && !startsRound
                ? SnackBarAction(label: '실행 취소', onPressed: _undoLastChange)
                : null,
          ),
        );
    }
    return true;
  }

  Future<void> _retryPlateSave() async {
    final plate = _failedPlate;
    if (plate == null || _isSaving || _hasConflict) return;
    await _savePlate(
      plate,
      successMessage: _failedSuccessMessage ?? 'plate layout을 저장했습니다.',
      changeSummary: _failedChangeSummary ?? 'Plate 수정',
      recordHistory: _failedRecordHistory,
    );
  }

  Future<void> _undoLastChange() async {
    if (_undoHistory.isEmpty || _isSaving) {
      return;
    }
    final previous = _undoHistory.removeLast();
    final currentRevisions = _plate?.revisions ?? const <PlateRevision>[];
    final restored = await _savePlate(
      previous.copyWith(
        revisions: [
          ...currentRevisions.skip(
              currentRevisions.length > 19 ? currentRevisions.length - 19 : 0),
          PlateRevision(
            roundNumber: previous.roundNumber,
            id: 'plate-revision-${DateTime.now().microsecondsSinceEpoch}',
            changedAt: DateTime.now().toUtc(),
            summary: '마지막 Plate 변경 실행 취소',
          ),
        ],
      ),
      successMessage: '마지막 Plate 변경을 취소했습니다.',
      exclusionSource: ExclusionChangeSource.undo,
      exclusionReason: '마지막 Plate 변경 실행 취소',
      recordHistory: false,
    );
    if (!restored && mounted) {
      setState(() => _undoHistory.add(previous));
    }
  }

  Future<T?> _showReview<T>(WidgetBuilder builder) => _desktop
      ? showWorkspaceDialog<T>(context: context, builder: builder)
      : Navigator.of(context).push<T>(MaterialPageRoute(builder: builder));

  Future<void> _showExclusionReview() async {
    final plate = _plate;
    if (plate == null) return;
    await _showReview<void>((_) => ExclusionReviewScreen(
        plate: plate,
        desktop: _desktop,
        initialWellLabel:
            _selectedPositions.length == 1 ? _selectedPosition?.label : null));
  }

  Future<void> _showPlateHistory(List<PlateRevision> revisions) async {
    if (_desktop) {
      final revision = await showWorkspaceDialog<PlateRevision>(
        context: context,
        title: '전체 Plate 변경 이력',
        maxWidth: 940,
        maxHeight: 660,
        builder: (_) => _DesktopPlateHistory(
            revisions: revisions,
            currentRound: _plate!.roundNumber,
            readOnly: _readOnly),
      );
      if (mounted && revision != null) await _restoreRevision(revision);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              '전체 Plate 변경 이력',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (final revision in revisions.reversed)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(revision.summary.split('\n').first),
                subtitle: Text(_revisionDate(revision, _plate!.roundNumber)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Plate 변경 상세')),
                    body: SafeArea(
                        child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: SelectableText(
                          '${_plateRevisionDate(revision.changedAt)}\n\n${revision.summary}'),
                    )),
                  ),
                )),
                trailing: _readOnly ||
                        revision.roundNumber != _plate!.roundNumber ||
                        revision.snapshot == null
                    ? null
                    : TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _restoreRevision(revision);
                        },
                        child: const Text('이 시점으로 복원'),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreRevision(PlateRevision revision) async {
    final plate = _plate;
    final snapshot = revision.snapshot;
    if (plate == null ||
        revision.roundNumber != plate.roundNumber ||
        snapshot == null ||
        _readOnly) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('이 Plate 상태로 복원할까요?'),
        content: Text(
          '${_plateRevisionDate(revision.changedAt)} 이전 상태로 복원합니다. 현재 상태도 변경 이력에 남습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('confirm-restore-plate-revision'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('복원'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final saved = await _savePlate(
      plate.restoreRevision(revision),
      successMessage: '선택한 시점의 Plate 상태를 복원했습니다.',
      changeSummary: '이력 복원: ${revision.summary.split('\n').first}',
      exclusionSource: ExclusionChangeSource.restore,
    );
    if (saved && mounted) _clearSelection();
  }
}

String _revisionDate(PlateRevision revision, int currentRound) =>
    '${currentRound > 1 ? '${revision.roundNumber}회차 · ' : ''}${_plateRevisionDate(revision.changedAt)}';

String _plateRevisionDate(DateTime value) {
  final local = value.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${local.year}.${twoDigits(local.month)}.${twoDigits(local.day)} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
}

class _PlateLoadError extends StatelessWidget {
  const _PlateLoadError({required this.onRetry, this.error});

  final VoidCallback onRetry;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InlineErrorPanel(
              message: error is PlateRepositoryFailure
                  ? (error as PlateRepositoryFailure).message
                  : 'Plate를 불러오지 못했습니다. 저장된 데이터는 변경되지 않았습니다.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('retry-plate-load'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('다시 시도'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyPlateBanner extends StatelessWidget {
  const _ReadOnlyPlateBanner();

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('read-only-plate-banner'),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: const ListTile(
        leading: Icon(Icons.visibility_outlined),
        title: Text('읽기 전용 Plate'),
        subtitle: Text('완료된 실험의 배치와 결과를 확인할 수 있지만 변경할 수는 없습니다.'),
      ),
    );
  }
}

class _PlateSaveStatus extends StatelessWidget {
  const _PlateSaveStatus({
    required this.status,
    required this.lastSavedAt,
    required this.serverBacked,
  });

  final SaveStatus status;
  final DateTime? lastSavedAt;
  final bool serverBacked;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('plate-save-status'),
      child: SaveStatusIndicator(
        status: status,
        savedAt: lastSavedAt,
        compact: true,
        serverBacked: serverBacked,
      ),
    );
  }
}

class _PlateWorkspaceIntro extends StatelessWidget {
  const _PlateWorkspaceIntro({
    required this.title,
    required this.report,
    required this.onOpenOverview,
  });

  final String title;
  final PlateValidationReport report;
  final VoidCallback onOpenOverview;

  @override
  Widget build(BuildContext context) {
    final hasWarnings = report.warningCount > 0;
    final isEmpty = report.issues.any((issue) => issue.code == 'layout_empty');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        isEmpty
            ? '빈 Plate · 배치를 시작하세요'
            : hasWarnings
                ? '준비 점검 경고 ${report.warningCount}개'
                : '준비 점검 완료',
      ),
      leading: Icon(
        isEmpty
            ? Icons.grid_on_outlined
            : hasWarnings
                ? Icons.warning_amber_rounded
                : Icons.task_alt_rounded,
        color: isEmpty
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : hasWarnings
                ? Theme.of(context).colorScheme.error
                : const Color(0xFF17643B),
      ),
      trailing: TextButton(
        key: const ValueKey('open-plate-overview'),
        onPressed: onOpenOverview,
        child: const Text('요약 보기'),
      ),
    );
  }
}

class _PlateWorkspaceHint extends StatelessWidget {
  const _PlateWorkspaceHint();

  @override
  Widget build(BuildContext context) {
    return Text(
      'well을 선택하면 하단에서 상세 확인, 편집, 그룹 및 범위 작업을 할 수 있습니다.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }
}

class _MobilePlateForm extends StatelessWidget {
  const _MobilePlateForm({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children),
        ),
      );
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader(
      {required this.title, this.closeKey, this.closeTooltip = '닫기'});
  final Key? closeKey;
  final String closeTooltip;

  final String title;

  @override
  Widget build(BuildContext context) {
    final isKeyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        if (isKeyboardVisible)
          IconButton(
            tooltip: '키보드 내리기',
            onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
            icon: const Icon(Icons.keyboard_hide_outlined),
          ),
        IconButton(
          key: closeKey,
          tooltip: closeTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}

class _BulkResultImportSheet extends StatefulWidget {
  const _BulkResultImportSheet({
    this.onDraft,
    required this.plate,
    required this.service,
    required this.documentExchangeService,
    required this.desktop,
    required this.selection,
    required this.pasteClipboard,
  });

  final Plate plate;
  final PlateResultImportService service;
  final DocumentExchangeService documentExchangeService;
  final bool desktop;
  final Set<WellPosition> selection;
  final bool pasteClipboard;
  final void Function(Plate? plate, String raw)? onDraft;

  @override
  State<_BulkResultImportSheet> createState() => _BulkResultImportSheetState();
}

class _BulkResultImportSheetState extends State<_BulkResultImportSheet> {
  final _matrixController = TextEditingController();
  final _unitController = TextEditingController();
  final _wavelengthController = TextEditingController();
  String _sourceName = '클립보드';
  MatrixHeaderMode _headerMode = MatrixHeaderMode.automatic;
  late PlateResultImportPreview _preview;
  bool _useSelection = true;
  String? _sourceError;
  late final _anchor = _topLeft();

  WellPosition _topLeft() {
    final positions = widget.selection;
    if (positions.isEmpty) {
      return const WellPosition(rowIndex: 0, columnIndex: 0);
    }
    var row = positions.first.rowIndex;
    var column = positions.first.columnIndex;
    for (final p in positions) {
      if (p.rowIndex < row) row = p.rowIndex;
      if (p.columnIndex < column) column = p.columnIndex;
    }
    return WellPosition(rowIndex: row, columnIndex: column);
  }

  int get _outsideSelection {
    final selection = widget.selection;
    if (selection.length <= 1 || !_preview.canApply) {
      return 0;
    }
    return _preview.values.keys.where((p) => !selection.contains(p)).length;
  }

  @override
  void initState() {
    super.initState();
    _preview = widget.service.parseMatrix(text: '');
    _unitController.addListener(_updateResultUnitPreview);
    _wavelengthController.addListener(_updateResultUnitPreview);
    if (widget.pasteClipboard) _pasteClipboard();
  }

  @override
  void dispose() {
    _matrixController.dispose();
    _unitController
      ..removeListener(_updateResultUnitPreview)
      ..dispose();
    _wavelengthController
      ..removeListener(_updateResultUnitPreview)
      ..dispose();
    super.dispose();
  }

  void _updatePreview() {
    setState(() {
      _preview = widget.service.parseMatrix(
        text: _matrixController.text,
        rowCount: widget.plate.rowCount,
        columnCount: widget.plate.columnCount,
        headerMode: _headerMode,
        startPosition: _useSelection ? _anchor : null,
      );
    });
    _reportDraft();
  }

  void _updateResultUnitPreview() {
    setState(() {});
    _reportDraft();
  }

  void _reportDraft() {
    final notify = widget.onDraft;
    if (notify == null) return;
    final text = _matrixController.text;
    final unit = _resolvedResultUnit;
    if (text.isEmpty && unit.isEmpty) {
      notify(null, '');
      return;
    }
    final after = _preview.canApply && !_unitTooLong
        ? widget.service
            .apply(plate: widget.plate, preview: _preview, resultUnit: unit)
        : null;
    notify(
        after, '${_useSelection ? _anchor.label : 'A1'} · $_unitLabel\n$text');
  }

  Future<void> _pasteClipboard() async {
    final before = _matrixController.text;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on Object {
      // Browser clipboard permissions vary. Leave manual paste available.
    }
    if (!mounted || _matrixController.text != before) return;
    if (text == null || text.trim().isEmpty) {
      setState(
          () => _sourceError = '클립보드를 읽지 못했습니다. 결과 행렬 칸을 클릭하고 직접 붙여넣어 주세요.');
      return;
    }
    _sourceName = '클립보드';
    _sourceError = null;
    _useSelection = true;
    _matrixController.text = text;
    _updatePreview();
  }

  Future<void> _pickResultFile() async {
    dismissMobileInput();
    final before = _matrixController.text;
    final ImportedTextDocument? document;
    try {
      document = await widget.documentExchangeService.pickTextDocument(
        allowedExtensions: const ['csv', 'tsv', 'txt'],
      );
    } on Object {
      if (mounted) {
        setState(
            () => _sourceError = '파일을 읽지 못했습니다. CSV, TSV 또는 TXT 파일을 확인해 주세요.');
      }
      return;
    }
    if (!mounted || document == null || _matrixController.text != before) {
      return;
    }
    _sourceName = document.name;
    _sourceError = null;
    _useSelection = false;
    _matrixController.text = document.content;
    _updatePreview();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('“${document.name}” 결과 파일을 불러왔습니다.')),
    );
  }

  PlateResultImportComparison? get _comparison => _preview.canApply
      ? widget.service.compare(
          plate: widget.plate,
          preview: _preview,
          resultUnit: _resolvedResultUnit)
      : null;

  int get _overwriteCount =>
      _comparison?.count(ResultImportChange.overwritten) ?? 0;

  Future<void> _showFullPreview() async {
    final comparison = _comparison;
    if (comparison == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final preview = ResultImportPreviewSheet(
        plate: widget.plate, comparison: comparison, sourceName: _sourceName);
    if (widget.desktop) {
      await showWorkspaceDialog<void>(
        context: context,
        maxWidth: 1150,
        builder: (_) => preview,
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.95,
        child: preview,
      ),
    );
  }

  bool get _hasDuplicateSource =>
      _sourceName != '클립보드' &&
      widget.plate.importHistory.any(
        (record) => record.sourceName == _sourceName,
      );

  Future<void> _confirmAndApply() async {
    if (!_preview.canApply || _unitTooLong) {
      return;
    }
    final draft = _BulkResultImportDraft(
      preview: _preview,
      resultUnit: _resolvedResultUnit,
      sourceName: _sourceName,
    );
    final shouldWarn = _overwriteCount > 0 ||
        _hasDuplicateSource ||
        _outsideSelection > 0 ||
        _droppedUnitCount > 0;
    if (shouldWarn) {
      dismissMobileInput();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('결과 가져오기 확인'),
          content: Text(_confirmationMessage()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(_overwriteCount > 0 ? '덮어쓰기' : '결과 적용'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    Navigator.of(context).pop(draft);
  }

  int get _droppedUnitCount {
    if (!widget.plate.hasMultipleRounds || _resolvedResultUnit.isNotEmpty) {
      return 0;
    }
    return widget.plate.wells
        .where((w) =>
            _preview.values.containsKey(w.position) &&
            w.resultValue == null &&
            w.resultTarget &&
            (w.resultUnit?.trim().isNotEmpty ?? false))
        .length;
  }

  String _confirmationMessage() {
    final messages = <String>[
      if (widget.plate.hasMultipleRounds) widget.plate.roundTitle,
      if (_droppedUnitCount > 0)
        '이전 회차의 단위가 있는 $_droppedUnitCount칸을 이번에는 단위 없이 저장합니다. 회차 간 차이를 계산할 수 없습니다.',
      '적용 범위 ${_preview.rangeLabel} · ${_preview.valueCount}개',
      _unitLabel,
      if (_outsideSelection > 0) '선택 영역 밖의 well $_outsideSelection개에도 입력됩니다.',
    ];
    if (_hasDuplicateSource) {
      messages.add('“$_sourceName” 파일은 이미 가져온 이력이 있습니다.');
    }
    if (_overwriteCount > 0) {
      messages.add('기존 결과 $_overwriteCount개의 값 또는 단위가 바뀝니다.');
    }
    messages.add('계속 진행할까요?');
    return messages.join('\n');
  }

  bool get _usesWavelength => _unitController.text.trim().toUpperCase() == 'OD';

  String get _resolvedResultUnit {
    final unit = _unitController.text.trim();
    // A separate absorbance wavelength only qualifies plain OD. Preserve
    // complete/custom units (e.g. OD570, RFU, RLU) and explicitly unitless data.
    return _usesWavelength ? 'OD${_wavelengthController.text.trim()}' : unit;
  }

  bool get _unitTooLong => _resolvedResultUnit.runes.length > 64;

  String get _unitLabel =>
      _resolvedResultUnit.isEmpty ? '단위 없음' : '적용 단위: $_resolvedResultUnit';

  // Suggest a unit only when all measurements being replaced agree.
  // The user must choose it explicitly before it affects any incoming values.
  String? get _suggestedUnit {
    if (!_preview.canApply || _resolvedResultUnit.isNotEmpty) return null;
    final units = <String>{
      for (final w in widget.plate.wells)
        if (_preview.values.containsKey(w.position) &&
            (w.resultValue != null || w.resultTarget))
          w.resultUnit?.trim() ?? '',
    };
    if (units.length != 1 || units.single.isEmpty) return null;
    return units.single;
  }

  @override
  Widget build(BuildContext context) {
    final inputs = <Widget>[
      TextField(
        key: const ValueKey('bulk-result-matrix-field'),
        controller: _matrixController,
        autofocus: widget.desktop,
        minLines: 4,
        maxLines: widget.desktop ? 6 : 12,
        onChanged: (_) {
          _sourceError = null;
          _updatePreview();
        },
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(
          labelText: '결과 행렬',
          alignLabelWithHint: true,
          hintText: 'well\t1\t2\t3\nA\t0.82\t0.79\t0.85\nB\t0.80\t0.81\t0.83',
        ),
      ),
      const SizedBox(height: 8),
      if (_sourceError case final message?)
        Semantics(
            liveRegion: true,
            child: Text(message,
                style: TextStyle(color: Theme.of(context).colorScheme.error))),
      DropdownButtonFormField<MatrixHeaderMode>(
        onTap: isNativeMobile ? dismissMobileInput : null,
        key: const ValueKey('bulk-result-header-mode'),
        initialValue: _headerMode,
        decoration: const InputDecoration(labelText: '첫 행 해석'),
        items: const [
          DropdownMenuItem(
              value: MatrixHeaderMode.automatic, child: Text('자동 확인')),
          DropdownMenuItem(
              value: MatrixHeaderMode.present, child: Text('열 제목 있음')),
          DropdownMenuItem(
              value: MatrixHeaderMode.absent, child: Text('첫 행부터 측정값')),
        ],
        onChanged: (value) {
          _headerMode = value ?? MatrixHeaderMode.automatic;
          _updatePreview();
        },
      ),
      const SizedBox(height: 8),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 4,
        children: [
          TextButton.icon(
            key: const ValueKey('pick-bulk-result-file-button'),
            onPressed: _pickResultFile,
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('파일 선택'),
          ),
          TextButton.icon(
            onPressed: _pasteClipboard,
            icon: const Icon(Icons.content_paste),
            label: const Text('클립보드 붙여넣기'),
          ),
        ],
      ),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('bulk-result-unit-field'),
              controller: _unitController,
              textInputAction: _usesWavelength ? mobileNext : mobileDone,
              decoration: InputDecoration(
                labelText: '결과 단위',
                hintText: '단위 없음',
                errorText: _unitTooLong ? '단위는 64자까지 입력할 수 있습니다.' : null,
                errorMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileDone,
              key: const ValueKey('bulk-result-wavelength-field'),
              controller: _wavelengthController,
              enabled: _usesWavelength,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '흡광 파장 (nm)',
                hintText: '예: 450',
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (_suggestedUnit case final unit?)
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            key: const ValueKey('bulk-result-suggested-unit'),
            label: Text('기존 단위 $unit 사용', overflow: TextOverflow.ellipsis),
            onPressed: () {
              _wavelengthController.clear();
              _unitController.text = unit;
            },
          ),
        ),
      const Text('단위는 선택 입력입니다. 별도 파장은 OD에만 적용합니다.'),
      const SizedBox(height: 14),
    ];
    final preview = <Widget>[
      if (_preview.hasCoordinates)
        const Text('행 또는 열 제목이 있어 원본 좌표에 적용합니다.')
      else if (_anchor.label != 'A1')
        SegmentedButton<bool>(
          key: const ValueKey('import-start-position'),
          segments: [
            ButtonSegment(value: true, label: Text('${_anchor.label}부터')),
            const ButtonSegment(value: false, label: Text('A1부터')),
          ],
          selected: {_useSelection},
          onSelectionChanged: (selection) {
            _useSelection = selection.single;
            _updatePreview();
          },
        )
      else
        const Text('A1부터 배치합니다.'),
      const SizedBox(height: 12),
      if (_preview.canApply)
        Text('적용 범위 ${_preview.rangeLabel}',
            key: const ValueKey('bulk-result-destination'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                )),
      if (_outsideSelection > 0)
        Text('선택 영역 밖의 well $_outsideSelection개에도 입력됩니다.',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      Text(_unitLabel),
      const SizedBox(height: 8),
      _BulkResultImportPreviewCard(
        preview: _preview,
        comparison: _comparison,
        wellCount: widget.plate.wells.length,
        onOpenPreview: _showFullPreview,
        overwriteCount: _overwriteCount,
        hasDuplicateSource: _hasDuplicateSource,
        sourceName: _sourceName,
      ),
    ];
    final save = FilledButton.icon(
      key: const ValueKey('apply-bulk-results-button'),
      onPressed: _preview.canApply && !_unitTooLong ? _confirmAndApply : null,
      icon: const Icon(Icons.check),
      label: Text('${_preview.valueCount}개 결과 적용'),
    );
    final header = _SheetHeader(
        title: widget.plate.hasMultipleRounds
            ? '${widget.plate.roundNumber}회차 · 결과 일괄 입력'
            : 'Plate 결과 일괄 입력');
    const intro =
        Text('표를 붙여넣거나 CSV/TSV/TXT 파일을 선택하세요. 행·열 좌표가 있으면 해당 위치에 적용합니다.');
    return WorkspaceDraftGuard.track(
      snapshot: () => (
        _matrixController.text,
        _unitController.text,
        _wavelengthController.text,
        _useSelection,
        _headerMode,
      ),
      child: widget.desktop
          ? DesktopPlateEditorBody(
              header: header,
              actions: [_cancelEdit(context), save],
              children: [
                intro,
                const SizedBox(height: 16),
                DesktopPlateColumns(left: inputs, right: preview),
              ],
            )
          : _MobilePlateForm(children: [
              header,
              const SizedBox(height: 8),
              intro,
              const SizedBox(height: 16),
              ...inputs,
              ...preview,
              const SizedBox(height: 14),
              SizedBox(width: double.infinity, child: save),
            ]),
    );
  }
}

class _BulkResultImportPreviewCard extends StatelessWidget {
  const _BulkResultImportPreviewCard({
    required this.preview,
    required this.comparison,
    required this.wellCount,
    required this.onOpenPreview,
    required this.overwriteCount,
    required this.hasDuplicateSource,
    required this.sourceName,
  });

  final PlateResultImportPreview preview;
  final PlateResultImportComparison? comparison;
  final int wellCount;
  final VoidCallback onOpenPreview;
  final int overwriteCount;
  final bool hasDuplicateSource;
  final String sourceName;

  @override
  Widget build(BuildContext context) {
    final hasIssues = preview.issues.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: hasIssues
            ? Theme.of(context).colorScheme.errorContainer
            : Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            preview.valueCount == 0
                ? '붙여넣을 데이터를 기다리고 있습니다.'
                : '${preview.detectedRowCount}행 × ${preview.detectedColumnCount}열 · 숫자 ${preview.valueCount}개 인식',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (comparison != null) ...[
            const SizedBox(height: 6),
            Text(comparison!.summary),
            const Text('빈 셀은 기존 값을 유지합니다. 동일은 값과 단위가 모두 같은 항목입니다.'),
          ],
          if (hasDuplicateSource) ...[
            const SizedBox(height: 6),
            Text('“$sourceName” 파일은 이미 가져온 이력이 있습니다.'),
          ],
          if (overwriteCount > 0) ...[
            const SizedBox(height: 6),
            Text('기존 결과 $overwriteCount개를 덮어씁니다.'),
          ],
          if (hasIssues) ...[
            const SizedBox(height: 8),
            for (final issue in preview.issues.take(4))
              Text(
                '${issue.rowNumber}행 ${issue.columnNumber}열 “${issue.value}”: ${issue.message}',
              ),
            if (preview.issues.length > 4)
              Text('그 외 ${preview.issues.length - 4}개 오류'),
            const Text('오류와 첫 행 해석을 확인한 뒤 전체 미리보기를 열 수 있습니다.'),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('open-full-import-preview'),
            onPressed: comparison == null ? null : onOpenPreview,
            icon: const Icon(Icons.preview_outlined),
            label: Text('전체 $wellCount개 well 비교'),
          ),
        ],
      ),
    );
  }
}

class _BulkResultImportDraft {
  const _BulkResultImportDraft({
    required this.preview,
    required this.resultUnit,
    required this.sourceName,
  });

  final PlateResultImportPreview preview;
  final String resultUnit;
  final String sourceName;
}

class _PlateExportSheet extends StatelessWidget {
  const _PlateExportSheet({
    required this.exportText,
    required this.fileName,
    required this.documentExchangeService,
  });

  final String exportText;
  final String fileName;
  final DocumentExchangeService documentExchangeService;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Plate 내보내기',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text('TSV를 복사하거나 파일로 공유해 메모, 엑셀, 구글시트에서 열 수 있습니다.'),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(maxHeight: 280),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                exportText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _PlateExportActions(
            exportText: exportText,
            fileName: fileName,
            documentExchangeService: documentExchangeService,
          ),
        ],
      ),
    );
  }
}

class _PlateSummaryCard extends StatelessWidget {
  const _PlateSummaryCard({required this.plate});

  final Plate plate;

  @override
  Widget build(BuildContext context) {
    final summaries = _buildSummaries();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '실험군 · 농도 요약',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text('실험군 색상은 세포·배지 탭의 조건 색상과 별도입니다.'),
            if (summaries.isEmpty)
              const Text('아직 지정된 실험군이 없습니다. 그룹 지정 또는 희석 계산을 먼저 적용하세요.')
            else
              for (final summary in summaries) ...[
                _GroupSummaryRow(summary: summary),
                if (summary != summaries.last) const Divider(height: 20),
              ],
            if (plate.importHistory.isNotEmpty) ...[
              const Divider(height: 28),
              Text(
                '최근 결과 가져오기',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (final record in plate.importHistory.take(3))
                Text(
                  '${record.sourceName} · ${record.valueCount}개 · ${record.resultUnit}',
                ),
            ],
          ],
        ),
      ),
    );
  }

  List<_GroupSummary> _buildSummaries() {
    return [
      for (final group in plate.groups)
        _GroupSummary.from(
          group: group,
          wells: plate.wells.where((well) => well.groupId == group.id).toList(),
        ),
    ].where((summary) => summary.wellCount > 0).toList();
  }
}

class _GroupSummaryRow extends StatelessWidget {
  const _GroupSummaryRow({required this.summary});

  final _GroupSummary summary;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 14,
          height: 14,
          margin: const EdgeInsets.only(top: 3),
          decoration: BoxDecoration(
            color: summary.color,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isNativeMobile && summary.shortLabel.trim().isEmpty
                    ? summary.name.orPlaceholder('그룹명 미입력')
                    : '${summary.name.orPlaceholder('그룹명 미입력')} (${summary.shortLabel})',
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text('${summary.wellCount} wells · ${summary.role.label}'),
              if (summary.concentrationLabels.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  summary.concentrationLabels.join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupSummary {
  const _GroupSummary({
    required this.name,
    required this.shortLabel,
    required this.color,
    required this.role,
    required this.wellCount,
    required this.concentrationLabels,
  });

  factory _GroupSummary.from({
    required WellGroup group,
    required List<Well> wells,
  }) {
    final concentrations = groupConcentrations(wells, group.concentrationUnit);
    return _GroupSummary(
      name: group.name,
      shortLabel: group.shortLabel,
      color: group.color,
      role: group.role,
      wellCount: wells.length,
      concentrationLabels: [
        for (final concentration in concentrations)
          '${_formatDose(concentration.value)} ${concentration.unit.isEmpty ? '단위 미지정' : concentration.unit} (${concentration.count}개)',
      ],
    );
  }

  final String name;
  final String shortLabel;
  final Color color;
  final WellRole role;
  final int wellCount;
  final List<String> concentrationLabels;
}

class _PlateAnalysisCard extends StatelessWidget {
  const _PlateAnalysisCard({
    required this.report,
    required this.onCopy,
    required this.onShare,
  });

  final PlateAnalysisReport report;
  final Future<void> Function() onCopy;
  final Future<void> Function(BuildContext context) onShare;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('plate-analysis-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.analytics_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '기본 결과 분석',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            if (report.hasResults)
              Text(
                '사용 ${report.includedWellCount} · 제외 ${report.excludedWellCount}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            const SizedBox(height: 8),
            if (!report.hasResults)
              const Text('측정 결과를 입력하면 실험군·농도별 평균과 반복 오차를 계산합니다.')
            else ...[
              Text(
                '분석 제외 well은 계산에서 빼고, 같은 실험군·역할·처리 농도·세포 종류/농도/단위·배지·용매/비율·결과 단위를 반복 측정으로 묶습니다. 기준은 그룹·결과 단위·세포·배지·용매 조건별로 지정할 수 있으며, 자동 모드에서는 Vehicle → Untreated → Negative control 순으로 선택합니다.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              _AnalysisConcentrationCharts(report: report),
              const SizedBox(height: 12),
              for (final series in report.series) ...[
                _AnalysisSeriesRow(series: series),
                if (series != report.series.last) const Divider(height: 20),
              ],
              const SizedBox(height: 14),
              _AnalysisExportActions(onCopy: onCopy, onShare: onShare),
            ],
          ],
        ),
      ),
    );
  }
}

class _AnalysisExportActions extends StatelessWidget {
  const _AnalysisExportActions({required this.onCopy, required this.onShare});

  final Future<void> Function() onCopy;
  final Future<void> Function(BuildContext context) onShare;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('copy-analysis-tsv-button'),
          onPressed: onCopy,
          icon: const Icon(Icons.copy_all_outlined),
          label: const Text('분석 TSV 복사'),
        ),
        Builder(
          builder: (shareContext) => FilledButton.icon(
            key: const ValueKey('share-analysis-file-button'),
            onPressed: () => onShare(shareContext),
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('분석 파일 공유'),
          ),
        ),
      ],
    );
  }
}

class _AnalysisConcentrationCharts extends StatelessWidget {
  const _AnalysisConcentrationCharts({required this.report});

  final PlateAnalysisReport report;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<PlateAnalysisSeries>>{};
    for (final series in report.series.where(_isChartSeries)) {
      final key = [
        series.groupId ?? '',
        series.label,
        series.role.name,
        series.concentrationUnit ?? '',
        series.resultUnit,
        series.cellCondition?.key ?? '',
        series.assayCondition?.key ?? '',
      ].join('\u0000');
      groups.putIfAbsent(key, () => []).add(series);
    }
    if (groups.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '농도별 차트',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          '기초 확인용 기술 통계입니다. 곡선 적합이나 IC50 계산은 포함하지 않습니다.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        for (final entry in groups.entries) ...[
          _AnalysisConcentrationChart(series: entry.value),
          if (entry.key != groups.keys.last) const SizedBox(height: 12),
        ],
      ],
    );
  }

  static bool _isChartSeries(PlateAnalysisSeries series) {
    return series.rawMean != null &&
        series.concentrationValue != null &&
        switch (series.role) {
          WellRole.treatment || WellRole.sample || WellRole.standard => true,
          _ => false,
        };
  }
}

class _AnalysisConcentrationChart extends StatelessWidget {
  const _AnalysisConcentrationChart({required this.series});

  final List<PlateAnalysisSeries> series;

  @override
  Widget build(BuildContext context) {
    final points = [...series]
      ..sort((a, b) => a.concentrationValue!.compareTo(b.concentrationValue!));
    final useNormalized = points.every(
      (point) => point.normalizedPercent != null,
    );
    final useCorrected = points.every((point) =>
        point.blankCorrectedMean != null && point.reference?.blankMean != null);
    final values = [
      for (final point in points)
        useNormalized
            ? point.normalizedPercent!
            : useCorrected
                ? point.blankCorrectedMean!
                : point.rawMean!,
    ];
    final minimum = values.fold<double>(
      0,
      (current, value) => value < current ? value : current,
    );
    final maximum = values.fold<double>(
      0,
      (current, value) => value > current ? value : current,
    );
    final range = maximum - minimum;
    final zeroFraction = range == 0 ? 0.0 : (0 - minimum) / range;
    final first = points.first;
    final unit = first.concentrationUnit ?? '';

    return Container(
      key: ValueKey(
          'analysis-chart-${first.groupId}-${first.role.name}-${first.concentrationUnit}-${first.resultUnit}${first.cellCondition == null ? '' : '-${first.cellCondition!.key}'}${first.assayCondition == null ? '' : '-assay-${first.assayCondition!.key}'}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${first.label.orPlaceholder('그룹명 미입력')} · ${first.resultUnit}${first.cellCondition == null ? '' : '\n${first.cellCondition!.label}'}${first.assayCondition == null ? '' : '\n${first.assayCondition!.label}'}',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            useNormalized
                ? (useCorrected
                    ? 'Control 대비 (%) · Blank 보정'
                    : 'Control 대비 (%) · Blank 미적용 포함')
                : useCorrected
                    ? 'Blank 보정 결과'
                    : '원값 (보정·정규화 미적용)',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < points.length; index++) ...[
            _AnalysisBarRow(
              label: '${_formatDose(points[index].concentrationValue!)} $unit',
              value: values[index],
              minimum: minimum,
              maximum: maximum,
              zeroFraction: zeroFraction,
            ),
            if (index != points.length - 1) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _AnalysisBarRow extends StatelessWidget {
  const _AnalysisBarRow({
    required this.label,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.zeroFraction,
  });

  final String label;
  final double value;
  final double minimum;
  final double maximum;
  final double zeroFraction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: SizedBox(
            height: 22,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final range = maximum - minimum;
                final valueFraction =
                    range == 0 ? 0.0 : (value - minimum) / range;
                final zeroX = width * zeroFraction;
                final valueX = width * valueFraction;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    Positioned(
                      left: zeroX.clamp(0, width),
                      top: 0,
                      bottom: 0,
                      child: Container(
                          width: 1,
                          color: Theme.of(context).colorScheme.outline),
                    ),
                    Positioned(
                      left: valueX < zeroX ? valueX : zeroX,
                      width: (valueX - zeroX).abs().clamp(2, width),
                      top: 3,
                      bottom: 3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: value < 0
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 54,
          child: Text(
            _formatAnalysisNumber(value),
            textAlign: TextAlign.end,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _AnalysisSeriesRow extends StatelessWidget {
  const _AnalysisSeriesRow({required this.series});

  final PlateAnalysisSeries series;

  @override
  Widget build(BuildContext context) {
    final concentration = series.concentrationValue == null
        ? '농도 미지정'
        : '${_formatDose(series.concentrationValue!)} ${series.concentrationUnit ?? ''}';
    return Column(
      key: ValueKey(
        'analysis-${series.groupId}-${series.label}-${series.role.name}-${series.concentrationValue}-${series.concentrationUnit}-${series.resultUnit}',
      ),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${series.label.orPlaceholder('그룹명 미입력')} · $concentration${series.cellCondition == null ? '' : '\n${series.cellCondition!.label}'}${series.assayCondition == null ? '' : '\n${series.assayCondition!.label}'}',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text(
          '${series.role.label} · ${series.resultUnit} · n=${series.replicateCount} · ${series.includedWellLabels.join(', ')}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (series.replicateCount == 0)
          const Text('모두 분석 제외 · 통계 없음')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _AnalysisMetric(
                label: '평균',
                value: _formatAnalysisNumber(series.rawMean!),
              ),
              _AnalysisMetric(
                label: series.blankCorrectedMean == null
                    ? 'Blank 기준 확인 필요'
                    : series.reference?.blankMean == null
                        ? '보정 안 됨 · 원값'
                        : 'Blank 보정',
                value: series.blankCorrectedMean == null
                    ? '기준 확인 필요'
                    : _formatAnalysisNumber(series.blankCorrectedMean!),
              ),
              _AnalysisMetric(
                label: 'SD',
                value: series.standardDeviation == null
                    ? 'n 부족'
                    : _formatAnalysisNumber(series.standardDeviation!),
              ),
              _AnalysisMetric(
                label: 'CV',
                value: series.coefficientOfVariation == null
                    ? '계산 불가'
                    : '${_formatAnalysisNumber(series.coefficientOfVariation!)}%',
              ),
              _AnalysisMetric(
                label: series.reference?.blankMean == null &&
                        series.normalizedPercent != null
                    ? 'Control 대비 · 원값 기준'
                    : 'Control 대비',
                value: series.normalizedPercent == null
                    ? '계산 불가'
                    : '${_formatAnalysisNumber(series.normalizedPercent!)}%',
              ),
            ],
          ),
        if (series.reference case final reference?) ...[
          const SizedBox(height: 8),
          Text('${reference.manual ? '수동' : '자동'} 기준 · ${series.resultUnit}'),
          Text(
              'Blank: ${reference.blankWellLabels.isEmpty ? '없음' : reference.blankWellLabels.join(', ')}${reference.blankMean == null ? '' : ' · 평균 ${reference.blankMean}'}'),
          Text(
              'Control: ${reference.controlWellLabels.isEmpty ? '없음' : reference.controlWellLabels.join(', ')}${reference.controlRawMean == null ? '' : ' · 평균 ${reference.controlRawMean}'}'),
          for (final warning in reference.warnings)
            Text(warning,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (series.excludedCount > 0) ...[
          const SizedBox(height: 6),
          Text(
            '분석 제외 ${series.excludedCount}개 · ${series.excludedWellLabels.join(', ')}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ],
    );
  }
}

class _AnalysisMetric extends StatelessWidget {
  const _AnalysisMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text('$label · $value'),
    );
  }
}

String _formatAnalysisNumber(double value) {
  if (!value.isFinite) {
    return '-';
  }
  final absolute = value.abs();
  if (absolute != 0 && (absolute >= 10000 || absolute < 0.001)) {
    return value.toStringAsExponential(3);
  }
  final fixed = value.toStringAsFixed(3);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _PlateValidationCard extends StatelessWidget {
  const _PlateValidationCard({required this.report, this.onSelect});

  final PlateValidationReport report;
  final ValueChanged<WellPosition>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasWarnings = report.warningCount > 0;
    return Card(
      key: const ValueKey('plate-validation-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  hasWarnings
                      ? Icons.warning_amber_rounded
                      : Icons.task_alt_rounded,
                  color:
                      hasWarnings ? colorScheme.error : const Color(0xFF17643B),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '실험 준비 점검',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                Text(
                  hasWarnings ? '경고 ${report.warningCount}' : '필수 경고 없음',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: hasWarnings
                            ? colorScheme.error
                            : const Color(0xFF17643B),
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
                '제외되지 않은 Blank ${report.blankCount}개 · Control ${report.controlCount}개'),
            if (report.issues.isEmpty)
              const Text('현재 layout에서 발견된 준비 오류가 없습니다.')
            else
              for (final issue in report.issues) ...[
                _PlateValidationIssueRow(issue: issue, onSelect: onSelect),
                if (issue != report.issues.last) const Divider(height: 20),
              ],
          ],
        ),
      ),
    );
  }
}

class _PlateValidationIssueRow extends StatelessWidget {
  const _PlateValidationIssueRow({required this.issue, this.onSelect});

  final PlateValidationIssue issue;
  final ValueChanged<WellPosition>? onSelect;

  @override
  Widget build(BuildContext context) {
    final isWarning = issue.severity == PlateValidationSeverity.warning;
    final color = isWarning
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    final labels = issue.wellLabels.take(8).join(', ');
    final remaining = issue.wellLabels.length - 8;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarning ? Icons.error_outline : Icons.info_outline,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  issue.title,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(issue.message),
                if (labels.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  if (onSelect case final select?)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final label in issue.wellLabels)
                          ActionChip(
                            key: ValueKey('inspect-${issue.code}-$label'),
                            tooltip: '$label 선택',
                            label: Text(label),
                            onPressed: () =>
                                select(WellPosition.fromLabel(label)),
                          ),
                      ],
                    )
                  else
                    Text(
                      remaining > 0 ? '$labels 외 $remaining개' : labels,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultReadout extends StatelessWidget {
  const _ResultReadout(this.well);

  final Well well;

  @override
  Widget build(BuildContext context) {
    final value = well.resultValue;
    final unit = well.resultUnit?.trim() ?? '';
    final result = value == null
        ? (well.isUsed ? '미입력' : '미사용')
        : '${value == 0 ? '0' : value.toString()} ${unit.isEmpty ? '(단위 없음)' : unit}';
    final label =
        "${well.excluded ? '분석 제외 · ' : ''}${value == null ? '' : '기록값 '}$result";
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(label,
          key: const ValueKey('selected-result-readout'),
          style: Theme.of(context)
              .textTheme
              .bodyLarge
              ?.copyWith(fontWeight: FontWeight.w700)),
    );
  }
}

class _PlateContextActionBar extends StatelessWidget {
  const _PlateContextActionBar({
    required this.view,
    required this.resultWell,
    required this.onSelectMatching,
    required this.selectedPositions,
    required this.hasSingleSelection,
    required this.observationAction,
    required this.isSaving,
    required this.onEdit,
    required this.onAssignGroup,
    required this.onAssignCells,
    required this.onAssignAssay,
    required this.onMediumChange,
    required this.onApplyDilution,
    required this.onRestoreSelection,
    required this.onClearSelection,
    required this.onBulkResultImport,
    required this.onSequentialResults,
    required this.onShowDetails,
  });

  final Set<WellPosition> selectedPositions;
  final PlateView view;
  final Well? resultWell;
  final VoidCallback? onSelectMatching;

  int get selectedCount => selectedPositions.length;
  final bool hasSingleSelection;
  final Widget? observationAction;
  final bool isSaving;
  final VoidCallback onEdit;
  final VoidCallback onAssignGroup;
  final VoidCallback onAssignCells;
  final VoidCallback onAssignAssay;
  final VoidCallback onMediumChange;
  final VoidCallback onApplyDilution;
  final VoidCallback? onRestoreSelection;
  final VoidCallback onClearSelection;
  final VoidCallback onBulkResultImport;
  final VoidCallback onSequentialResults;
  final VoidCallback onShowDetails;

  @override
  Widget build(BuildContext context) {
    final hasSelection = selectedCount > 0;
    final sorted = selectedPositions.toList()
      ..sort((a, b) => a.rowIndex != b.rowIndex
          ? a.rowIndex.compareTo(b.rowIndex)
          : a.columnIndex.compareTo(b.columnIndex));
    final labels = sorted.map((p) => p.label).toList();
    final columns = sorted.map((p) => p.columnIndex).toList()..sort();
    final rectangle = hasSelection &&
        (sorted.last.rowIndex - sorted.first.rowIndex + 1) *
                (columns.last - columns.first + 1) ==
            selectedCount;
    final selectionLabel = labels.isEmpty
        ? ''
        : labels.length == 1
            ? labels.first
            : rectangle
                ? '${labels.first}–${labels.last}'
                : '${labels.take(3).join(', ')}${labels.length > 3 ? ' 외 ${labels.length - 3}개' : ''}';
    final actions = <_ContextActionButton>[
      _ContextActionButton(
          key: const ValueKey('assign-cell-condition-action'),
          icon: Icons.biotech_outlined,
          label: '세포 조건',
          primary: view == PlateView.cells,
          onPressed: isSaving || !hasSelection ? null : onAssignCells),
      _ContextActionButton(
          key: const ValueKey('assign-assay-condition-action'),
          icon: Icons.science_outlined,
          label: '배지·용매',
          primary: view == PlateView.medium,
          onPressed: isSaving || !hasSelection ? null : onAssignAssay),
      if (view != PlateView.results)
        _ContextActionButton(
            key: const ValueKey('select-matching-condition-action'),
            icon: Icons.select_all,
            label: view == PlateView.cells ? '같은 세포 조건' : '같은 배지 조건',
            tooltip:
                '하나의 지정된 조건을 선택하면 같은 ${view == PlateView.cells ? '세포 종류·수치·단위' : '배지·용매·비율'}의 well을 모두 선택합니다.',
            onPressed: isSaving ? null : onSelectMatching),
      _ContextActionButton(
          key: const ValueKey('medium-change-action'),
          icon: Icons.calculate_outlined,
          label: '추가·교체 계산',
          compactLabel: '추가·교체',
          onPressed: isSaving || !hasSelection ? null : onMediumChange),
      _ContextActionButton(
          key: const ValueKey('sequential-results-action'),
          icon: Icons.playlist_add_check,
          label: '결과 연속 입력',
          compactLabel: '연속 입력',
          primary: view == PlateView.results,
          onPressed: isSaving ? null : onSequentialResults),
      _ContextActionButton(
          key: const ValueKey('bulk-result-import-button'),
          icon: Icons.table_view_outlined,
          label: '결과 일괄 입력',
          compactLabel: '일괄 입력',
          onPressed: isSaving ? null : onBulkResultImport),
      if (hasSingleSelection) ...[
        _ContextActionButton(
            key: const ValueKey('show-selected-well-action'),
            icon: Icons.info_outline,
            label: '상세',
            onPressed: onShowDetails),
        _ContextActionButton(
            key: const ValueKey('edit-selected-well-action'),
            icon: Icons.edit_outlined,
            label: '편집',
            compactLabel: '상세 편집',
            onPressed: isSaving ? null : onEdit),
      ],
      if (hasSelection)
        _ContextActionButton(
            key: const ValueKey('assign-selected-group-action'),
            icon: Icons.palette_outlined,
            label: '그룹 지정',
            onPressed: isSaving ? null : onAssignGroup),
      _ContextActionButton(
          key: const ValueKey('apply-dilution-action'),
          icon: Icons.water_drop_outlined,
          label: '희석 적용',
          onPressed: isSaving ? null : onApplyDilution),
    ];
    final primary = actions.singleWhere((a) => a.primary);
    final secondKey = view == PlateView.results || !hasSelection
        ? 'bulk-result-import-button'
        : hasSingleSelection
            ? 'edit-selected-well-action'
            : view == PlateView.medium
                ? 'medium-change-action'
                : 'assign-selected-group-action';
    final secondary = actions.singleWhere((a) => a.key == ValueKey(secondKey));
    final more = actions.where((a) => a != primary && a != secondary).toList();
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Material(
      key: const ValueKey('plate-context-action-bar'),
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: WorkspaceFeedback(
              change: (view, selectionLabel),
              enabled: selectedCount <= 1,
              duration: WorkspaceMotion.selection,
              highlight: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(children: [
                        Expanded(
                            child: Text(
                          hasSelection
                              ? '$selectedCount개 well 선택됨 · $selectionLabel'
                              : '${switch (view) {
                                  PlateView.cells => '세포',
                                  PlateView.medium => '배지',
                                  PlateView.results => '결과 입력'
                                }} 작업 · well을 선택하세요',
                          style: Theme.of(
                            context,
                          )
                              .textTheme
                              .labelLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        )),
                        if (observationAction case final action?) action,
                        if (onRestoreSelection != null)
                          IconButton(
                              tooltip: '직전 선택 복구',
                              onPressed: isSaving ? null : onRestoreSelection,
                              icon: const Icon(Icons.restore)),
                        if (hasSelection)
                          IconButton(
                              key: const ValueKey('clear-selection-action'),
                              tooltip: '선택 해제',
                              onPressed: isSaving ? null : onClearSelection,
                              icon: const Icon(Icons.deselect)),
                      ])),
                  if (resultWell case final well?) _ResultReadout(well),
                  const SizedBox(height: 6),
                  Row(
                    key: ValueKey('plate-actions-${view.name}'),
                    children: [
                      if (compact) ...[
                        Expanded(child: primary),
                        Expanded(child: secondary),
                      ] else
                        Expanded(
                            child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [primary, secondary, ...more]),
                        )),
                      PopupMenuButton<_ContextActionButton>(
                        key: const ValueKey('plate-selection-more'),
                        tooltip: '선택 작업 더보기',
                        onSelected: (action) => action.onPressed?.call(),
                        itemBuilder: (context) => [
                          for (final action in more)
                            PopupMenuItem(
                              value: action,
                              enabled: action.onPressed != null,
                              child: Row(children: [
                                Icon(action.icon, size: 20),
                                const SizedBox(width: 12),
                                Flexible(child: Text(action.label)),
                              ]),
                            ),
                        ],
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                  minHeight: 48, minWidth: 48),
                              child: const Center(
                                  widthFactor: 1, child: Text('더보기')),
                            )),
                      ),
                    ],
                  ),
                ],
              )),
        ),
      ),
    );
  }
}

class _ContextActionButton extends StatelessWidget {
  const _ContextActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.compactLabel,
    this.tooltip,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final String? compactLabel;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final shortLabel = compactLabel ?? label;
    final style = FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8));
    final button = compact
        ? (primary
            ? FilledButton(
                style: style,
                onPressed: onPressed,
                child: Text(shortLabel, textAlign: TextAlign.center))
            : FilledButton.tonal(
                style: style,
                onPressed: onPressed,
                child: Text(shortLabel, textAlign: TextAlign.center)))
        : primary
            ? FilledButton.icon(
                onPressed: onPressed, icon: Icon(icon), label: Text(label))
            : FilledButton.tonalIcon(
                onPressed: onPressed, icon: Icon(icon), label: Text(label));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child:
          tooltip == null ? button : Tooltip(message: tooltip!, child: button),
    );
  }
}

class _WellRecordDraft {
  const _WellRecordDraft(this.well, this.exclusionReason);
  final Well well;
  final String? exclusionReason;
}

class _WellRecordSheet extends StatefulWidget {
  const _WellRecordSheet(
      {required this.well, required this.desktop, this.onDraft});
  final bool desktop;
  final void Function(Well? well, String raw)? onDraft;

  final Well well;

  @override
  State<_WellRecordSheet> createState() => _WellRecordSheetState();
}

class _WellRecordSheetState extends State<_WellRecordSheet> {
  late final TextEditingController _concentrationController;
  late final TextEditingController _concentrationUnitController;
  late final TextEditingController _resultController;
  late final TextEditingController _resultUnitController;
  late final TextEditingController _noteController;
  late bool _excluded;
  final _exclusionReason = TextEditingController();
  final _exclusionFocus = FocusNode();
  final _exclusionField = GlobalKey();
  String? _exclusionError;
  String? _concentrationError;
  String? _resultError;
  bool _allowPop = false;
  bool _closing = false;
  bool _confirming = false;

  List<TextEditingController> get _controllers => [
        _concentrationController,
        _concentrationUnitController,
        _resultController,
        _resultUnitController,
        _noteController,
        _exclusionReason,
      ];

  bool get _dirty =>
      _concentrationController.text !=
          (widget.well.concentrationValue?.toString() ?? '') ||
      _concentrationUnitController.text !=
          (widget.well.concentrationUnit ?? '') ||
      _resultController.text != (widget.well.resultValue?.toString() ?? '') ||
      _resultUnitController.text != (widget.well.resultUnit ?? '') ||
      _noteController.text != widget.well.note ||
      _excluded != widget.well.excluded;

  void _changed() {
    setState(() {});
    final notify = widget.onDraft;
    if (notify == null) return;
    if (!_dirty) {
      notify(null, '');
      return;
    }
    final value = double.tryParse(_resultController.text.trim());
    final concentration = double.tryParse(_concentrationController.text.trim());
    final valid =
        (_resultController.text.trim().isEmpty || value?.isFinite == true) &&
            _resultUnitController.text.trim().runes.length <= 64 &&
            (_concentrationController.text.trim().isEmpty ||
                (concentration != null &&
                    concentration.isFinite &&
                    concentration >= 0));
    notify(
        valid ? _updatedWell(concentration, value) : null,
        [
          '결과  ${_resultController.text} ${_resultUnitController.text}',
          '처리 농도  ${_concentrationController.text} ${_concentrationUnitController.text}',
          '메모  ${_noteController.text}',
          if (_excluded != widget.well.excluded)
            '${_excluded ? '제외' : '제외 해제'}  ${_exclusionReason.text}',
        ].join('\n'));
  }

  @override
  void initState() {
    super.initState();
    final well = widget.well;
    _concentrationController = TextEditingController(
      text: well.concentrationValue == null
          ? ''
          : well.concentrationValue!.toString(),
    );
    _concentrationUnitController = TextEditingController(
      text: well.concentrationUnit ?? '',
    );
    _resultController = TextEditingController(
      text: well.resultValue?.toString() ?? '',
    );
    _resultUnitController = TextEditingController(
      text: well.resultUnit ?? '',
    );
    _noteController = TextEditingController(text: well.note);
    _excluded = well.excluded;
    for (final controller in _controllers) {
      controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.removeListener(_changed);
      controller.dispose();
    }
    _exclusionFocus.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing || _confirming) return;
    if (_dirty) {
      _confirming = true;
      dismissMobileInput();
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('현재 well의 입력을 버릴까요?'),
          content: const Text('변경한 내용은 저장되지 않았습니다. 기존 well 기록은 유지됩니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('계속 편집')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('입력 버리고 닫기')),
          ],
        ),
      );
      _confirming = false;
      if (discard != true || !mounted) return;
    }
    await _pop();
  }

  Future<void> _pop([_WellRecordDraft? updated]) async {
    if (_closing) return;
    setState(() {
      _closing = true;
      _allowPop = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(updated);
  }

  Future<void> _save() async {
    if (_closing || _confirming) return;
    if (!_dirty) {
      await _pop();
      return;
    }
    final well = widget.well;
    final concentration = double.tryParse(_concentrationController.text.trim());
    final result = double.tryParse(_resultController.text.trim());
    setState(() {
      _concentrationError = _concentrationController.text.trim().isNotEmpty &&
              (concentration == null ||
                  !concentration.isFinite ||
                  concentration < 0)
          ? '0 이상의 유한한 농도를 입력해주세요.'
          : null;
      _resultError = _resultController.text.trim().isNotEmpty &&
              (result == null || !result.isFinite)
          ? '유한한 숫자를 입력해주세요.'
          : null;
    });
    setState(() => _exclusionError =
        _excluded != well.excluded && _exclusionReason.text.trim().isEmpty
            ? '분석 제외 또는 해제 사유를 입력해주세요.'
            : null);
    if (_exclusionError != null) {
      _exclusionFocus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final field = _exclusionField.currentContext;
        if (field != null) {
          Scrollable.ensureVisible(field,
              alignment: .1,
              duration: WorkspaceMotion.duration(
                  context, const Duration(milliseconds: 200)));
        }
      });
      return;
    }
    if (_concentrationError != null || _resultError != null) return;
    final updated = _updatedWell(concentration, result);
    final needsConditionReview =
        well.concentrationValue != updated.concentrationValue ||
            well.concentrationUnit != updated.concentrationUnit ||
            well.role != updated.role;
    if (!needsConditionReview &&
        needsResultConfirmation(well, updated, reviewUnitChangesOnSave: true)) {
      _confirming = true;
      final confirmed = await confirmResultOverwrite(context,
          before: well,
          after: updated,
          confirmKey: const ValueKey('confirm-well-result-overwrite'));
      _confirming = false;
      if (!mounted || !confirmed) return;
    }
    await _pop(_WellRecordDraft(
      updated,
      _excluded != well.excluded ? _exclusionReason.text.trim() : null,
    ));
  }

  Well _updatedWell(double? concentration, double? result) {
    final well = widget.well;
    final concentrationUnit = _concentrationUnitController.text.trim();
    final resultUnit = _resultUnitController.text.trim();
    final nextRole = well.role == WellRole.empty &&
            well.concentrationValue == null &&
            concentration != null
        ? WellRole.treatment
        : well.role;

    return well.copyWith(
      concentrationValue: concentration,
      concentrationUnit:
          _concentrationUnitController.text == (well.concentrationUnit ?? '')
              ? well.concentrationUnit
              : concentrationUnit.isEmpty
                  ? null
                  : concentrationUnit,
      role: nextRole,
      resultValue: result,
      resultUnit: result == null && well.resultValue != null
          ? null
          : _resultUnitController.text == (well.resultUnit ?? '')
              ? well.resultUnit
              : resultUnit.isEmpty
                  ? null
                  : resultUnit,
      note: _noteController.text == well.note
          ? well.note
          : _noteController.text.trim(),
      excluded: _excluded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final header = _SheetHeader(
        title: widget.desktop
            ? '${widget.well.label} well 상세 수정'
            : '${widget.well.label} well 기록',
        closeKey: const ValueKey('close-well-record'),
        closeTooltip: 'Well 편집 닫기');
    final intro = <Widget>[
      const SizedBox(height: 6),
      Text(
        '처리 농도와 측정 결과를 함께 기록합니다. 단위가 없으면 미지정으로 보관합니다.',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 18),
    ];
    final conditions = <Widget>[
      Text(
        '처리 조건',
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            flex: 2,
            child: TextField(
              textInputAction: mobileNext,
              key: const ValueKey('well-concentration-value-field'),
              controller: _concentrationController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                  labelText: '농도', errorText: _concentrationError),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              key: const ValueKey('well-concentration-unit-field'),
              controller: _concentrationUnitController,
              decoration:
                  const InputDecoration(labelText: '단위', hintText: '예: µM'),
            ),
          ),
        ],
      ),
    ];
    final results = <Widget>[
      Text(
        '측정 결과',
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            flex: 2,
            child: TextField(
              textInputAction: mobileNext,
              key: const ValueKey('well-result-value-field'),
              controller: _resultController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '결과값',
                hintText: '예: 0.82',
                errorText: _resultError,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileDone,
              key: const ValueKey('well-result-unit-field'),
              controller: _resultUnitController,
              decoration: const InputDecoration(
                labelText: '결과 단위',
                hintText: '예: OD450',
              ),
            ),
          ),
        ],
      ),
    ];
    final note = <Widget>[
      TextField(
        key: const ValueKey('well-note-field'),
        controller: _noteController,
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Well 메모',
          hintText: '침전, 기포, 오염 의심 등',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 8),
      SwitchListTile.adaptive(
        key: const ValueKey('well-excluded-switch'),
        contentPadding: EdgeInsets.zero,
        title: const Text('분석에서 제외'),
        subtitle: const Text('원본 측정값은 유지하고 분석 계산에서만 제외합니다.'),
        value: _excluded,
        onChanged: (value) {
          _excluded = value;
          _exclusionError = null;
          _changed();
        },
      ),
      if (_excluded != widget.well.excluded) ...[
        Container(
            key: _exclusionField,
            child: TextField(
              key: const ValueKey('well-exclusion-reason-field'),
              controller: _exclusionReason,
              focusNode: _exclusionFocus,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: _excluded ? '분석 제외 사유' : '분석 제외 해제 사유',
                errorText: _exclusionError,
                errorMaxLines: 3,
                helperText:
                    '좌표·사유·변경 시각은 제외 이력에 저장됩니다. 제외·해제 이력은 전체 변경 이력의 20건 제한과 별도로 보관합니다.',
                helperMaxLines: 4,
              ),
            )),
      ],
    ];
    final save = FilledButton.icon(
      key: const ValueKey('save-well-record-button'),
      onPressed: _closing ? null : _save,
      icon: const Icon(Icons.check),
      label: const Text('Well 기록 저장'),
    );
    return PopScope<_WellRecordDraft>(
      canPop: _allowPop || (!widget.desktop && !_dirty),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _close();
      },
      child: widget.desktop
          ? DesktopPlateEditorBody(header: header, actions: [
              _cancelEdit(context),
              save
            ], children: [
              ...intro,
              DesktopPlateColumns(left: conditions, right: results),
              const SizedBox(height: 18),
              ...note,
            ])
          : _MobilePlateForm(children: [
              header,
              ...intro,
              ...conditions,
              const SizedBox(height: 18),
              ...results,
              const SizedBox(height: 12),
              ...note,
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, child: save),
            ]),
    );
  }
}

String _cellLabel(Plate plate, Well well) => well.cellCondition == null
    ? '세포 조건'
    : '세포 ${plate.cellOrder.indexOf(well.cellCondition!) + 1}';

String _mediumLabel(Plate plate, Well well) => well.assayCondition == null
    ? '배지 조건'
    : '배지 ${plate.mediumOrder.indexOf(well.assayCondition!) + 1}';

class _WellDetailCard extends StatelessWidget {
  const _WellDetailCard({
    required this.plate,
    required this.well,
    required this.group,
    required this.onEdit,
    required this.onExclusionReview,
  });

  final Plate plate;
  final Well? well;
  final WellGroup? group;
  final VoidCallback? onEdit;
  final VoidCallback onExclusionReview;

  @override
  Widget build(BuildContext context) {
    final selected = well;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              selected == null ? 'Well 상세' : '${selected.label} 상세',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              selected == null
                  ? 'plate에서 well을 선택하면 처리 조건과 측정 결과를 확인합니다.'
                  : selected.concentrationValue == null
                      ? '${group?.name.orPlaceholder('그룹명 미입력') ?? '그룹 없음'} · 농도 미지정'
                      : '${group?.name.orPlaceholder('그룹명 미입력') ?? selected.role.label} · ${_formatConcentrationLabel(selected.concentrationValue!, selected.concentrationUnit)}',
            ),
            if (selected != null) ...[
              TextButton.icon(
                  key: const ValueKey('well-exclusion-review'),
                  onPressed: onExclusionReview,
                  icon: const Icon(Icons.rule_outlined),
                  label: const Text('이 well 제외 이력·분석 비교')),
              Text(
                  '${_cellLabel(plate, selected)} · ${selected.cellCondition?.label ?? '미지정'}'),
              Text(
                  '${_mediumLabel(plate, selected)} · ${selected.assayCondition?.label ?? '미지정'}'),
              const SizedBox(height: 10),
              Text(
                selected.resultValue == null
                    ? '측정 결과 미입력'
                    : '결과 · ${_formatDose(selected.resultValue!)} ${selected.resultUnit ?? ''}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: selected.resultValue == null
                          ? FontWeight.w400
                          : FontWeight.w700,
                    ),
              ),
              if (selected.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '메모 · ${selected.note}',
                ),
              ],
              if (selected.observations.isNotEmpty)
                ObservationHistory(entries: selected.observations),
              if (selected.excluded) ...[
                const SizedBox(height: 8),
                const Chip(
                  avatar: Icon(Icons.remove_circle_outline, size: 18),
                  label: Text('분석 제외'),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_note_outlined),
                  label: const Text('농도 · 결과 편집'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DilutionBuilderSheet extends StatefulWidget {
  final bool desktop;
  const _DilutionBuilderSheet({
    required this.desktop,
    required this.selectedCount,
    required this.suggestedColor,
  });

  final int selectedCount;
  final Color suggestedColor;

  @override
  State<_DilutionBuilderSheet> createState() => _DilutionBuilderSheetState();
}

class _DilutionBuilderSheetState extends State<_DilutionBuilderSheet> {
  final _groupController = TextEditingController(text: 'Drug A');
  final _labelController = TextEditingController(text: 'A');
  final _startController = TextEditingController(text: '1000');
  final _factorController = TextEditingController(text: '2');
  final _stepsController = TextEditingController(text: '6');
  final _replicateController = TextEditingController(text: '2');
  final _unitController = TextEditingController(text: 'µM');
  final _stockController = TextEditingController(text: '10000');
  final _stockFocus = FocusNode();
  final _volumeController = TextEditingController(text: '100');
  final _overageController = TextEditingController(text: '10');
  final _dilutionService = const DilutionService();
  final _pipettingPlanService = const PipettingPlanService();
  late Color _color = widget.suggestedColor;
  bool _includeZeroControl = true;
  WellRole? _zeroControlRole;
  bool _useSerialTransfer = false;
  DilutionDirection _direction = DilutionDirection.topToBottom;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _startController,
      _factorController,
      _stepsController,
      _replicateController,
      _unitController,
      _stockController,
      _volumeController,
      _overageController,
    ]) {
      controller.addListener(_refreshPreview);
    }
  }

  void _refreshPreview() {
    if (mounted) {
      setState(() => _errorMessage = null);
    }
  }

  @override
  void dispose() {
    _groupController.dispose();
    _labelController.dispose();
    _startController.dispose();
    _factorController.dispose();
    _stepsController.dispose();
    _replicateController.dispose();
    _unitController.dispose();
    _stockFocus.dispose();
    _stockController.dispose();
    _volumeController.dispose();
    _overageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const header = _SheetHeader(title: '희석 계산 적용');
    final intro = <Widget>[
      const SizedBox(height: 6),
      Text(
        widget.selectedCount == 0
            ? '선택 영역이 없어서 plate 앞쪽 well부터 자동으로 채웁니다.'
            : '${widget.selectedCount}개 선택 well에 순서대로 농도를 적용합니다.',
      ),
      const SizedBox(height: 14),
    ];
    final inputs = <Widget>[
      TextField(
        textInputAction: mobileNext,
        controller: _groupController,
        decoration: const InputDecoration(labelText: '실험군/약물명'),
      ),
      const SizedBox(height: 12),
      TextField(
        textInputAction: mobileNext,
        controller: _labelController,
        maxLength: 3,
        decoration: const InputDecoration(labelText: '짧은 라벨'),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              controller: _startController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '시작 농도'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              controller: _unitController,
              decoration: const InputDecoration(labelText: '단위'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              controller: _factorController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '희석 배수'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              controller: _stepsController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '단계 수'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        textInputAction: mobileNext,
        controller: _replicateController,
        onEditingComplete: isNativeMobile ? _stockFocus.requestFocus : null,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: '반복 well 수'),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<DilutionDirection>(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        initialValue: _direction,
        decoration: const InputDecoration(labelText: '적용 방향'),
        items: DilutionDirection.values
            .map(
              (direction) => DropdownMenuItem(
                value: direction,
                child: Text(direction.label),
              ),
            )
            .toList(),
        onChanged: (value) => setState(
          () => _direction = value ?? DilutionDirection.topToBottom,
        ),
      ),
      const SizedBox(height: 12),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('0 농도 control 포함'),
        value: _includeZeroControl,
        onChanged: (value) => setState(() => _includeZeroControl = value),
      ),
      if (_includeZeroControl) ...[
        DropdownButtonFormField<WellRole>(
          onTap: isNativeMobile ? dismissMobileInput : null,
          key: const ValueKey('zero-control-role-field'),
          initialValue: _zeroControlRole,
          decoration: const InputDecoration(
            labelText: '0 농도 대조군 역할',
            helperText: '실험 조건에 맞는 역할을 선택하세요.',
          ),
          items: PlateDilutionService.zeroControlRoles
              .map((role) => DropdownMenuItem(
                    value: role,
                    child: Text(role.label),
                  ))
              .toList(),
          onChanged: (value) => setState(() => _zeroControlRole = value),
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 8),
    ];
    final plan = <Widget>[
      Text(
        '피펫팅 계획',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        _useSerialTransfer
            ? '높은 농도에서 다음 농도로 순서대로 옮기며, 각 단계의 분주 후 잔여량을 확보합니다.'
            : '각 농도를 stock에서 직접 희석하는 master mix 기준입니다.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('직접 희석')),
            ButtonSegment(value: true, label: Text('연속 희석')),
          ],
          selected: {_useSerialTransfer},
          onSelectionChanged: (values) {
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() => _useSerialTransfer = values.single);
          },
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              key: const ValueKey('pipetting-stock-field'),
              controller: _stockController,
              focusNode: _stockFocus,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Stock 농도'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              textInputAction: mobileNext,
              key: const ValueKey('pipetting-volume-field'),
              controller: _volumeController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Well당 최종 부피',
                suffixText: 'µL',
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              textInputAction: mobileDone,
              key: const ValueKey('pipetting-overage-field'),
              controller: _overageController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '여유분 (%)'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_useSerialTransfer)
        _SerialTransferPlanPreview(plan: _serialTransferPlan)
      else
        _PipettingPlanPreview(
          plan: _pipettingPlan,
          requiredWellCount: _requiredWellCount,
          selectedCount: widget.selectedCount,
        ),
    ];
    final feedback = <Widget>[
      if (_errorMessage != null) ...[
        const SizedBox(height: 12),
        InlineErrorPanel(message: _errorMessage!),
      ],
    ];
    final colors = <Widget>[
      const SizedBox(height: 12),
      const Text('실험군 요약 색상'),
      const Text('세포·배지 탭의 색상은 입력한 조건별로 자동 지정됩니다.'),
      Wrap(
        spacing: 8,
        children: [
          for (final color in _PlateEditorScreenState._groupColors)
            ChoiceChip(
              label: const Text(''),
              selected: color == _color,
              onSelected: (_) => setState(() => _color = color),
              avatar: CircleAvatar(backgroundColor: color),
            ),
        ],
      ),
    ];
    final save = FilledButton.icon(
      key: const ValueKey('confirm-dilution-apply'),
      onPressed: _save,
      icon: const Icon(Icons.check),
      label: const Text('희석 적용'),
    );
    if (widget.desktop) {
      return WorkspaceDraftGuard.track(
        snapshot: () => (
          _groupController.text,
          _labelController.text,
          _startController.text,
          _factorController.text,
          _stepsController.text,
          _replicateController.text,
          _unitController.text,
          _stockController.text,
          _volumeController.text,
          _overageController.text,
          _color,
          _includeZeroControl,
          _zeroControlRole,
          _useSerialTransfer,
          _direction
        ),
        child: DesktopPlateEditorBody(
          header: header,
          actions: [_cancelEdit(context), save],
          children: [
            ...intro,
            ...feedback,
            DesktopPlateColumns(left: [...inputs, ...colors], right: plan),
          ],
        ),
      );
    }
    return _MobilePlateForm(children: [
      header,
      ...intro,
      ...inputs,
      ...plan,
      ...feedback,
      ...colors,
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: save),
    ]);
  }

  int? get _requiredWellCount {
    final steps = int.tryParse(_stepsController.text.trim());
    final replicates = int.tryParse(_replicateController.text.trim());
    if (steps == null || steps <= 0 || replicates == null || replicates <= 0) {
      return null;
    }
    return (steps + (_includeZeroControl ? 1 : 0)) * replicates;
  }

  PipettingPlan? get _pipettingPlan {
    final start = double.tryParse(_startController.text.trim());
    final factor = double.tryParse(_factorController.text.trim());
    final steps = int.tryParse(_stepsController.text.trim());
    final replicates = int.tryParse(_replicateController.text.trim());
    final stock = double.tryParse(_stockController.text.trim());
    final volume = double.tryParse(_volumeController.text.trim());
    final overage = double.tryParse(_overageController.text.trim());
    if (start == null ||
        factor == null ||
        steps == null ||
        replicates == null ||
        stock == null ||
        volume == null ||
        overage == null ||
        start < 0 ||
        factor <= 0 ||
        steps <= 0 ||
        replicates <= 0) {
      return null;
    }
    try {
      final concentrations = _dilutionService.buildSeries(
        DilutionPlan(
          startConcentration: start,
          dilutionFactor: factor,
          steps: steps,
          includeZeroControl: _includeZeroControl,
          direction: _direction,
        ),
      );
      return _pipettingPlanService.buildDirectDilutionPlan(
        stockConcentration: stock,
        concentrationUnit: _unitController.text.trim().isEmpty
            ? 'µM'
            : _unitController.text.trim(),
        concentrations: concentrations,
        volumePerWell: volume,
        volumeUnit: 'µL',
        replicateCount: replicates,
        overagePercent: overage,
      );
    } on ArgumentError {
      return null;
    }
  }

  SerialTransferPlan? get _serialTransferPlan {
    final start = double.tryParse(_startController.text.trim());
    final factor = double.tryParse(_factorController.text.trim());
    final steps = int.tryParse(_stepsController.text.trim());
    final replicates = int.tryParse(_replicateController.text.trim());
    final stock = double.tryParse(_stockController.text.trim());
    final volume = double.tryParse(_volumeController.text.trim());
    final overage = double.tryParse(_overageController.text.trim());
    if (start == null ||
        factor == null ||
        steps == null ||
        replicates == null ||
        stock == null ||
        volume == null ||
        overage == null) {
      return null;
    }
    try {
      final concentrations = _dilutionService.buildSeries(
        DilutionPlan(
          startConcentration: start,
          dilutionFactor: factor,
          steps: steps,
          includeZeroControl: _includeZeroControl,
          direction: _direction,
        ),
      );
      return _pipettingPlanService.buildSerialTransferPlan(
        stockConcentration: stock,
        concentrationUnit: _unitController.text.trim().isEmpty
            ? 'µM'
            : _unitController.text.trim(),
        concentrations: concentrations,
        volumePerWell: volume,
        volumeUnit: 'µL',
        replicateCount: replicates,
        overagePercent: overage,
      );
    } on ArgumentError {
      return null;
    }
  }

  void _save() {
    final groupName = _groupController.text.trim();
    final startConcentration = double.tryParse(_startController.text.trim());
    final dilutionFactor = double.tryParse(_factorController.text.trim());
    final steps = int.tryParse(_stepsController.text.trim());
    final replicateCount = int.tryParse(_replicateController.text.trim());
    final volumePerWell = double.tryParse(_volumeController.text.trim());
    final pipettingPlan = _pipettingPlan;
    final serialTransferPlan = _serialTransferPlan;
    final unit = _unitController.text.trim().isEmpty
        ? 'µM'
        : _unitController.text.trim();

    if (groupName.isEmpty ||
        startConcentration == null ||
        dilutionFactor == null ||
        steps == null ||
        replicateCount == null ||
        volumePerWell == null ||
        (_useSerialTransfer
            ? serialTransferPlan == null
            : pipettingPlan == null) ||
        startConcentration < 0 ||
        dilutionFactor <= 0 ||
        steps <= 0 ||
        replicateCount <= 0 ||
        volumePerWell <= 0) {
      setState(() => _errorMessage = '희석 계산 값을 확인해주세요.');
      return;
    }

    final requiredWellCount = _requiredWellCount!;
    final availableWellCount =
        widget.selectedCount == 0 ? 96 : widget.selectedCount;
    if (availableWellCount < requiredWellCount) {
      setState(
        () => _errorMessage =
            '사용 가능한 well이 부족합니다. $requiredWellCount개가 필요하지만 $availableWellCount개만 사용할 수 있습니다.',
      );
      return;
    }

    if (_includeZeroControl && _zeroControlRole == null) {
      setState(() => _errorMessage = '0 농도 대조군 역할을 선택해주세요.');
      return;
    }

    Navigator.of(context).pop(
      _DilutionDraft(
        groupName: groupName,
        shortLabel: _labelController.text.trim().isEmpty
            ? groupName.characters.first
            : _labelController.text.trim(),
        color: _color,
        unit: unit,
        replicateCount: replicateCount,
        zeroControlRole: _includeZeroControl ? _zeroControlRole : null,
        volumePerWell: volumePerWell,
        volumeUnit: 'µL',
        plan: DilutionPlan(
          startConcentration: startConcentration,
          dilutionFactor: dilutionFactor,
          steps: steps,
          includeZeroControl: _includeZeroControl,
          direction: _direction,
        ),
      ),
    );
  }
}

class _PipettingPlanPreview extends StatelessWidget {
  const _PipettingPlanPreview({
    required this.plan,
    required this.requiredWellCount,
    required this.selectedCount,
  });

  final PipettingPlan? plan;
  final int? requiredWellCount;
  final int selectedCount;

  @override
  Widget build(BuildContext context) {
    final currentPlan = plan;
    final required = requiredWellCount;
    final availableWellCount = selectedCount == 0 ? 96 : selectedCount;
    final insufficientSelection =
        required != null && availableWellCount < required;
    if (currentPlan == null) {
      return Card(
        key: const ValueKey('pipetting-plan-preview'),
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text('Stock 농도는 시작 농도 이상이어야 하며 부피와 여유분을 확인해주세요.'),
        ),
      );
    }

    final hasLowVolume = currentPlan.steps.any(
      (step) => step.hasLowStockVolume,
    );
    return Card(
      key: const ValueKey('pipetting-plan-preview'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Master mix 미리보기',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${currentPlan.replicateCount}반복 · well당 ${_formatPipettingNumber(currentPlan.volumePerWell)} ${currentPlan.volumeUnit} · 여유분 ${_formatPipettingNumber(currentPlan.overagePercent)}%',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (required != null) ...[
              const SizedBox(height: 4),
              Text(
                '필요 well $required개${selectedCount == 0 ? ' · plate 앞쪽부터 자동 배치' : ' · 선택 $selectedCount개'}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: insufficientSelection
                          ? Theme.of(context).colorScheme.error
                          : null,
                      fontWeight:
                          insufficientSelection ? FontWeight.w700 : null,
                    ),
              ),
            ],
            const Divider(height: 20),
            for (final step in currentPlan.steps) ...[
              Row(
                key: ValueKey('pipetting-step-${step.concentration}'),
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(
                      '${_formatPipettingNumber(step.concentration)} ${currentPlan.concentrationUnit}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Stock ${_formatPipettingNumber(step.stockVolume)} + 희석액 ${_formatPipettingNumber(step.diluentVolume)} ${currentPlan.volumeUnit}',
                    ),
                  ),
                  if (step.hasLowStockVolume)
                    Tooltip(
                      message:
                          '1 ${currentPlan.volumeUnit} 미만입니다. 중간 희석액 사용을 검토하세요.',
                      child: Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
              if (step != currentPlan.steps.last) const SizedBox(height: 8),
            ],
            if (hasLowVolume) ...[
              const SizedBox(height: 10),
              Text(
                '경고: 1 ${currentPlan.volumeUnit} 미만 stock 분주가 있습니다. 실제 피펫 범위를 확인하고 필요하면 중간 희석액을 준비하세요.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SerialTransferPlanPreview extends StatelessWidget {
  const _SerialTransferPlanPreview({required this.plan});

  final SerialTransferPlan? plan;

  @override
  Widget build(BuildContext context) {
    final currentPlan = plan;
    if (currentPlan == null) {
      return Card(
        key: const ValueKey('serial-transfer-plan-preview'),
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text('Stock 농도와 부피를 확인해주세요. 연속 희석은 높은 농도에서 낮은 농도 순서여야 합니다.'),
        ),
      );
    }

    final hasLowVolume = currentPlan.steps.any(
      (step) => step.hasLowSourceVolume,
    );
    return Card(
      key: const ValueKey('serial-transfer-plan-preview'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '연속 희석 미리보기',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '각 농도에서 ${_formatPipettingNumber(currentPlan.volumePerWell * currentPlan.replicateCount * (1 + currentPlan.overagePercent / 100))} ${currentPlan.volumeUnit}를 Plate 분주용으로 남깁니다.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Divider(height: 20),
            for (var index = 0; index < currentPlan.steps.length; index++) ...[
              Builder(
                builder: (context) {
                  final step = currentPlan.steps[index];
                  final concentration =
                      '${_formatPipettingNumber(step.concentration)} ${currentPlan.concentrationUnit}';
                  if (step.concentration == 0) {
                    return Text(
                      '$concentration control: 희석액 ${_formatPipettingNumber(step.diluentVolume)} ${currentPlan.volumeUnit}',
                      key: const ValueKey('serial-transfer-zero-control'),
                    );
                  }
                  final sourceName = index == 0
                      ? 'Stock'
                      : '${_formatPipettingNumber(step.sourceConcentration!)} ${currentPlan.concentrationUnit}';
                  final nextText = step.transferToNextVolume > 0
                      ? ' · 다음 단계로 ${_formatPipettingNumber(step.transferToNextVolume)} ${currentPlan.volumeUnit}'
                      : '';
                  return Text(
                    '$concentration: $sourceName ${_formatPipettingNumber(step.sourceVolume)} + 희석액 ${_formatPipettingNumber(step.diluentVolume)} ${currentPlan.volumeUnit}$nextText',
                    key: ValueKey('serial-transfer-step-${step.concentration}'),
                  );
                },
              ),
              if (index != currentPlan.steps.length - 1)
                const SizedBox(height: 8),
            ],
            if (hasLowVolume) ...[
              const SizedBox(height: 10),
              Text(
                '경고: 1 ${currentPlan.volumeUnit} 미만 분주가 있습니다. 중간 희석액과 실제 피펫 범위를 확인하세요.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatPipettingNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

class _DilutionDraft {
  const _DilutionDraft({
    required this.groupName,
    required this.shortLabel,
    required this.color,
    required this.unit,
    required this.replicateCount,
    required this.zeroControlRole,
    required this.volumePerWell,
    required this.volumeUnit,
    required this.plan,
  });

  final String groupName;
  final String shortLabel;
  final Color color;
  final String unit;
  final int replicateCount;
  final WellRole? zeroControlRole;
  final double volumePerWell;
  final String volumeUnit;
  final DilutionPlan plan;
}

class _GroupEditorSheet extends StatefulWidget {
  final bool desktop;
  const _GroupEditorSheet({
    required this.desktop,
    required this.groups,
    required this.wells,
    required this.selectedCount,
    required this.suggestedColor,
  });

  final List<WellGroup> groups;
  final List<Well> wells;
  final int selectedCount;
  final Color suggestedColor;

  @override
  State<_GroupEditorSheet> createState() => _GroupEditorSheetState();
}

class _GroupEditorSheetState extends State<_GroupEditorSheet> {
  final _nameController = TextEditingController(text: 'Drug A');
  final _labelController = TextEditingController(text: 'A');
  final _unitController = TextEditingController(text: 'µM');
  final _unitFocus = FocusNode();
  late Color _color = widget.suggestedColor;
  WellRole _role = WellRole.treatment;
  WellGroup? _existing;
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    _labelController.dispose();
    _unitController.dispose();
    _unitFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = _SheetHeader(
        title: widget.desktop
            ? '실험군 지정 · ${widget.selectedCount}개 well'
            : '${widget.selectedCount}개 well 그룹 지정',
        closeKey: const ValueKey('close-group-editor'));
    final choices = <Widget>[
      if (widget.groups.isNotEmpty) ...[
        const Text('기존 그룹에 추가'),
        Wrap(spacing: 8, children: [
          for (final group in widget.groups)
            ChoiceChip(
                selected: _existing?.id == group.id,
                label: Text(
                    '${group.name.orPlaceholder('그룹명 미입력', desktop: widget.desktop)} · ${group.role.label} · ${widget.wells.where((w) => w.groupId == group.id).firstOrNull?.label ?? '빈 그룹'}'),
                onSelected: (_) => setState(() => _existing = group)),
        ]),
        const Divider(),
        ChoiceChip(
            label: const Text('새 그룹 만들기'),
            selected: _existing == null,
            onSelected: (_) => setState(() => _existing = null)),
      ],
      const SizedBox(height: 14),
    ];
    final identity = <Widget>[
      TextField(
        textInputAction: mobileNext,
        key: const ValueKey('group-name-field'),
        controller: _nameController,
        onChanged: (value) {
          if (_nameError != null && value.trim().isNotEmpty) {
            setState(() => _nameError = null);
          }
        },
        decoration: InputDecoration(
          labelText: '그룹명',
          errorText: _nameError,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        textInputAction: mobileNext,
        controller: _labelController,
        onEditingComplete: isNativeMobile ? _unitFocus.requestFocus : null,
        maxLength: 3,
        decoration: const InputDecoration(labelText: '짧은 라벨'),
      ),
      const SizedBox(height: 12),
    ];
    final role = <Widget>[
      DropdownButtonFormField<WellRole>(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        initialValue: _role,
        decoration: const InputDecoration(labelText: '역할'),
        items: const [
          DropdownMenuItem(
            value: WellRole.treatment,
            child: Text('Treatment'),
          ),
          DropdownMenuItem(value: WellRole.blank, child: Text('Blank')),
          DropdownMenuItem(
            value: WellRole.vehicleControl,
            child: Text('Vehicle control'),
          ),
          DropdownMenuItem(value: WellRole.sample, child: Text('Sample')),
        ],
        onChanged: (value) =>
            setState(() => _role = value ?? WellRole.treatment),
      ),
      const SizedBox(height: 12),
      TextField(
        textInputAction: mobileDone,
        controller: _unitController,
        focusNode: _unitFocus,
        decoration: const InputDecoration(labelText: '농도 단위'),
      ),
      const SizedBox(height: 12),
    ];
    final colors = <Widget>[
      const Text('실험군 요약 색상'),
      const Text('세포·배지 탭의 색상은 입력한 조건별로 자동 지정됩니다.'),
      Wrap(
        spacing: 8,
        children: [
          for (final color in _PlateEditorScreenState._groupColors)
            ChoiceChip(
              label: const Text(''),
              selected: color == _color,
              onSelected: (_) => setState(() => _color = color),
              avatar: CircleAvatar(backgroundColor: color),
            ),
        ],
      ),
    ];
    final save = FilledButton.icon(
        key: const ValueKey('confirm-selected-group'),
        onPressed: _save,
        icon: const Icon(Icons.check),
        label: Text(widget.desktop
            ? (_existing == null ? '새 실험군 만들기' : '실험군에 추가')
            : (_existing == null
                ? '선택한 ${widget.selectedCount}개 well로 새 그룹 만들기'
                : '선택한 ${widget.selectedCount}개 well을 ${_existing!.name.orPlaceholder('그룹명 미입력', desktop: widget.desktop)}에 추가')));
    if (widget.desktop) {
      return WorkspaceDraftGuard.track(
        snapshot: () => (
          _nameController.text,
          _labelController.text,
          _unitController.text,
          _color,
          _role,
          _existing?.id
        ),
        child: DesktopPlateEditorBody(
          header: header,
          actions: [_cancelEdit(context), save],
          children: [
            ...choices,
            if (_existing == null) ...[
              DesktopPlateColumns(left: identity, right: role),
              const SizedBox(height: 16),
              ...colors,
            ],
          ],
        ),
      );
    }
    return _MobilePlateForm(children: [
      header,
      ...choices,
      if (_existing == null) ...[...identity, ...role, ...colors],
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: save),
    ]);
  }

  void _save() {
    if (_existing != null) {
      Navigator.pop(context, _existing);
      return;
    }
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '그룹명을 입력해주세요.');
      return;
    }

    if (widget.groups.any((group) => group.name == name)) {
      setState(
          () => _nameError = '같은 이름의 그룹이 있습니다. 기존 그룹을 선택하거나 다른 이름을 입력해주세요.');
      return;
    }

    Navigator.of(context).pop(
      WellGroup(
        id: 'group-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        shortLabel: _labelController.text.trim().isEmpty
            ? name.characters.first
            : _labelController.text.trim(),
        color: _color,
        role: _role,
        concentrationUnit: _unitController.text.trim().isEmpty
            ? 'µM'
            : _unitController.text.trim(),
      ),
    );
  }
}

bool _plateHasNotes(Plate plate) =>
    plate.notes.trim().isNotEmpty ||
    plate.groups.any((group) => group.notes.trim().isNotEmpty) ||
    plate.wells.any((well) => well.note.trim().isNotEmpty);

// An older personal copy may share a built-in id. The merged list keeps
// the original built-in objects and gives precedence to saved copies.
bool _builtInTemplate(PlateTemplate template) =>
    DefaultPlateTemplates.all.contains(template);

String _templateSummary(PlateTemplate template, {required bool cloudSync}) {
  final scope = _builtInTemplate(template)
      ? '기본 제공 · 읽기 전용'
      : cloudSync
          ? '내 템플릿'
          : kIsWeb
              ? '브라우저 저장'
              : '기기 저장';
  return '$scope · ${template.rowCount} × ${template.columnCount}'
      '${template.hasNotes ? ' · 메모 포함' : ''}';
}

typedef _TemplateDraft = ({String name, bool includeNotes});

Future<_TemplateDraft?> _editTemplateName(BuildContext context,
    {required bool desktop,
    required bool cloudSync,
    required String initialName,
    bool offerNotes = false,
    bool renaming = false}) {
  final title = renaming ? '템플릿 이름 변경' : 'Plate 템플릿 저장';
  var name = initialName;
  var includeNotes = false;
  return showWorkspaceForm<_TemplateDraft>(
    context,
    desktop: desktop,
    title: title,
    builder: (context) => StatefulBuilder(builder: (context, setState) {
      void submit() {
        if (name.trim().isEmpty) return;
        Navigator.pop(context, (name: name.trim(), includeNotes: includeNotes));
      }

      return WorkspaceForm(
        desktop: desktop,
        title: title,
        isDirty: () => name != initialName || includeNotes,
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                  key: ValueKey(renaming
                      ? 'rename-plate-template-name-field'
                      : 'plate-template-name-field'),
                  initialValue: initialName,
                  autofocus: true,
                  onChanged: (value) => setState(() => name = value),
                  onFieldSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                      labelText: '템플릿 이름',
                      hintText: renaming ? null : '예: 반복 기록용 배치')),
              const SizedBox(height: 12),
              Text('${cloudSync ? '이 계정에서만 보이고, ' : ''}'
                  '${kIsWeb ? '현재 브라우저' : '이 기기'}에 저장됩니다.'),
              if (offerNotes)
                CheckboxListTile(
                  key: const ValueKey('template-include-notes'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Plate·그룹·well 메모 포함'),
                  value: includeNotes,
                  onChanged: (value) =>
                      setState(() => includeNotes = value == true),
                ),
            ]),
        actions: [
          _cancelEdit(context),
          FilledButton(
              key: ValueKey(renaming
                  ? 'confirm-rename-plate-template'
                  : 'confirm-save-plate-template'),
              onPressed: name.trim().isEmpty ? null : submit,
              child: Text(renaming ? '변경' : '저장')),
        ],
      );
    }),
  );
}

class _PlateTemplateManagementDialog extends StatefulWidget {
  final bool desktop;
  const _PlateTemplateManagementDialog({
    required this.desktop,
    required this.cloudSync,
    required this.initialTemplates,
    required this.repository,
    required this.onMessage,
  });

  final bool cloudSync;
  final List<PlateTemplate> initialTemplates;
  final PlateTemplateRepository repository;
  final ValueChanged<String> onMessage;

  @override
  State<_PlateTemplateManagementDialog> createState() =>
      _PlateTemplateManagementDialogState();
}

class _PlateTemplateManagementDialogState
    extends State<_PlateTemplateManagementDialog> {
  late List<PlateTemplate> _templates = [...widget.initialTemplates];
  bool _isBusy = false;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final list = SizedBox(
      width: double.maxFinite,
      child: _templates.isEmpty
          ? const Text('저장된 Plate 템플릿이 없습니다.')
          : ListView.separated(
              shrinkWrap: true,
              itemCount: _templates.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final template = _templates[index];
                return ListTile(
                  key: ValueKey('manage-plate-template-${template.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: widget.desktop
                      ? const Icon(Icons.view_module_outlined)
                      : null,
                  title: Text(template.name
                      .orPlaceholder('이름 미입력', desktop: widget.desktop)),
                  subtitle: Text(
                    '${_templateSummary(template, cloudSync: widget.cloudSync)}'
                    '${widget.desktop ? ' · ' : '\n'}${_formatTemplateDate(template.updatedAt)}',
                  ),
                  trailing: _builtInTemplate(template)
                      ? null
                      : Wrap(
                          spacing: 4,
                          children: [
                            _action(
                                'rename-plate-template-${template.id}',
                                '템플릿 이름 변경',
                                '이름 변경',
                                Icons.edit_outlined,
                                () => _rename(template)),
                            _action(
                                'delete-plate-template-${template.id}',
                                '템플릿 삭제',
                                '삭제',
                                Icons.delete_outline,
                                () => _delete(template)),
                          ],
                        ),
                );
              },
            ),
    );
    if (widget.desktop) {
      return PopScope<void>(
          canPop: !_isBusy,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_message case final message?)
                    Semantics(liveRegion: true, child: Text(message)),
                  Flexible(child: list),
                ]),
          ));
    }
    return AlertDialog(
      title: const Text('Plate 템플릿 관리'),
      content: list,
      actions: [
        TextButton(
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
      ],
    );
  }

  Widget _action(String key, String tooltip, String label, IconData icon,
      VoidCallback action) {
    if (widget.desktop) {
      return TextButton.icon(
          key: ValueKey(key),
          onPressed: _isBusy ? null : action,
          icon: Icon(icon, size: 16),
          label: Text(label));
    }
    return IconButton(
        key: ValueKey(key),
        tooltip: tooltip,
        onPressed: _isBusy ? null : action,
        icon: Icon(icon));
  }

  void _notify(String message) {
    if (widget.desktop) {
      if (mounted) setState(() => _message = message);
    } else {
      widget.onMessage(message);
    }
  }

  Future<void> _rename(PlateTemplate template) async {
    final draft = await _editTemplateName(context,
        desktop: widget.desktop,
        cloudSync: widget.cloudSync,
        initialName: template.name,
        renaming: true);
    final nextName = draft?.name;
    if (!mounted ||
        nextName == null ||
        nextName.isEmpty ||
        nextName == template.name) {
      return;
    }

    await _runTemplateMutation(
      successMessage: '“$nextName” 템플릿 이름을 변경했습니다.',
      mutation: () async {
        final updated = template.copyWith(
          name: nextName,
          updatedAt: DateTime.now().toUtc(),
        );
        await widget.repository.saveTemplate(updated);
        _replaceLocal(updated);
      },
    );
  }

  Future<void> _delete(PlateTemplate template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('“${template.name}” 템플릿을 삭제할까요?'),
        content: const Text('삭제한 템플릿은 새 실험 생성과 Plate 적용 목록에서 사라집니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-plate-template'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    await _runTemplateMutation(
      successMessage: '“${template.name}” 템플릿을 삭제했습니다.',
      mutation: () async {
        await widget.repository.deleteTemplate(template.id);
        if (!mounted) return;
        setState(() {
          _templates = _templates
              .where((candidate) => candidate.id != template.id)
              .toList();
        });
      },
    );
  }

  Future<void> _runTemplateMutation({
    required String successMessage,
    required Future<void> Function() mutation,
  }) async {
    setState(() => _isBusy = true);
    try {
      await mutation();
    } on Object catch (error) {
      _notify('템플릿을 변경하지 못했습니다: $error');
      if (mounted) {
        setState(() => _isBusy = false);
      }
      return;
    }
    _notify(successMessage);
    if (mounted) {
      setState(() => _isBusy = false);
    }
  }

  void _replaceLocal(PlateTemplate updated) {
    if (!mounted) return;
    setState(() {
      _templates = _templates
          .map((template) => template.id == updated.id ? updated : template)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    });
  }
}

String _formatTemplateDate(DateTime date) {
  final local = date.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

String _formatDose(double value) {
  if (value.abs() < 1e15 && value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}

String _formatConcentrationLabel(double value, String? unit) {
  final normalizedUnit = unit == null || unit.isEmpty ? '' : ' $unit';
  final formatted = '${_formatDose(value)}$normalizedUnit';
  return value == 0 ? '$formatted (0 농도)' : formatted;
}

extension _WellRoleLabel on WellRole {
  String get label {
    switch (this) {
      case WellRole.empty:
        return 'Empty';
      case WellRole.treatment:
        return 'Treatment';
      case WellRole.sample:
        return 'Sample';
      case WellRole.blank:
        return 'Blank';
      case WellRole.negativeControl:
        return 'Negative control';
      case WellRole.positiveControl:
        return 'Positive control';
      case WellRole.vehicleControl:
        return 'Vehicle control';
      case WellRole.untreatedControl:
        return 'Untreated control';
      case WellRole.standard:
        return 'Standard';
    }
  }
}

extension _DilutionDirectionLabel on DilutionDirection {
  String get label {
    switch (this) {
      case DilutionDirection.topToBottom:
        return '위 → 아래';
      case DilutionDirection.bottomToTop:
        return '아래 → 위';
      case DilutionDirection.leftToRight:
        return '왼쪽 → 오른쪽';
      case DilutionDirection.rightToLeft:
        return '오른쪽 → 왼쪽';
    }
  }
}

Rect _sharePositionOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    return box.localToGlobal(Offset.zero) & box.size;
  }
  return const Rect.fromLTWH(0, 0, 1, 1);
}

String _plateAnalysisFileName(String plateName) {
  final plateFileName = _plateExportFileName(plateName);
  return '${plateFileName.substring(0, plateFileName.length - 4)}-analysis.tsv';
}

String _plateExportFileName(String plateName) {
  final safeName = plateName
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9가-힣_-]+'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  return '${safeName.isEmpty ? 'platenote-plate' : safeName}.tsv';
}
