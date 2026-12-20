import '../../../shared/presentation/display_text.dart';
import '../../../shared/presentation/mobile_input.dart';
import '../../../shared/presentation/workspace_motion.dart';
import '../domain/protocol_presets.dart';
import 'widgets/protocol_preset_review_screen.dart';
import 'widgets/protocol_change_review_screen.dart';
import '../domain/protocol_editing.dart';
import 'widgets/protocol_editor_screen.dart';
import 'widgets/task_actual_times_dialog.dart';
import '../../../shared/presentation/observation_editor.dart';
import '../../../shared/presentation/workspace_form.dart';
import 'widgets/task_execution_dialog.dart';
import '../../reminders/application/task_reminder_coordinator.dart';
import '../../reminders/presentation/reminder_status_card.dart';
import '../../reminders/presentation/task_timer_settings.dart';
import '../../reminders/presentation/task_record_status.dart';
import '../../reminders/domain/task_reminder_target.dart';
import 'widgets/experiment_status_badge.dart';
import 'widgets/experiment_result_summary.dart';
import 'widgets/experiment_revision_screen.dart';
import '../../../shared/models/well_position.dart';
import 'experiment_completion_screen.dart';
import '../../attachments/data/attachment_file_store.dart';
import '../../attachments/data/attachment_exchange_service.dart';
import '../../attachments/presentation/experiment_attachments_screen.dart';
import '../../plates/data/file_plate_repository.dart';
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/data/draft_journal.dart';
import '../../../shared/presentation/review_value.dart';
import '../../../shared/presentation/workspace_exit_guard.dart';
import '../../../shared/presentation/workspace_layout.dart';
import '../../../shared/presentation/workspace_dialog.dart';
import '../../../shared/presentation/save_status_indicator.dart';
import '../../../shared/services/document_exchange_service.dart';
import '../../plates/data/plate_repository.dart';
import '../../plates/domain/plate.dart';
import '../../plates/templates/data/plate_template_repository.dart';
import '../../plates/presentation/plate_editor_screen.dart';
import '../../plates/presentation/widgets/analysis_warnings.dart';
import '../data/experiment_repository.dart';
import '../domain/experiment.dart';

part 'experiment_desktop.dart';
part 'note_draft_review.dart';
part 'note_recovery.dart';

Future<T?> _openNoteScreen<T>(BuildContext context,
    {required bool desktop,
    required String title,
    required WidgetBuilder builder}) {
  if (!desktop) dismissMobileInput();
  return desktop
      ? showWorkspaceDialog<T>(context: context, title: title, builder: builder)
      : Navigator.of(context).push<T>(MaterialPageRoute(builder: builder));
}

class ExperimentDetailScreen extends StatefulWidget {
  const ExperimentDetailScreen({
    required this.experiment,
    required this.onChanged,
    this.plateRepository,
    this.reloadFromServer,
    this.recovery,
    this.onReviewedCompletion,
    this.exitGuard,
    this.reminders,
    this.reminderTarget,
    this.initialTaskId,
    this.plateTemplateRepository,
    this.documentExchangeService,
    this.accountAttachments,
    this.attachmentFileStore = const FileAttachmentFileStore(),
    this.attachmentExchange = const PlatformAttachmentExchangeService(),
    super.key,
  });

  final Experiment experiment;
  final Future<void> Function(Experiment experiment) onChanged;
  final PlateRepository? plateRepository;
  final Future<Experiment> Function()? reloadFromServer;
  final DraftJournal? recovery;

  /// Only servers with a lifecycle migration can atomically check the note
  /// and the exact Plate shown in the completion review.
  final Future<void> Function(Experiment, Plate)? onReviewedCompletion;

  /// Set by the desktop workspace, where navigation can replace this editor
  /// without popping a route.
  final WorkspaceExitGuard? exitGuard;
  final TaskReminderCoordinator? reminders;
  final TaskReminderTarget? reminderTarget;
  final String? initialTaskId;
  final PlateTemplateRepository? plateTemplateRepository;
  final DocumentExchangeService? documentExchangeService;
  final AccountAttachmentStore? accountAttachments;
  final AttachmentFileStore attachmentFileStore;
  final AttachmentExchangeService attachmentExchange;

  @override
  State<ExperimentDetailScreen> createState() => _ExperimentDetailScreenState();
}

class _ExperimentDetailScreenState extends State<ExperimentDetailScreen> {
  // Keep form fields mounted when two scrolling columns join into one.
  final _primaryColumn = GlobalKey();
  final _secondaryColumn = GlobalKey();
  final _titleController = TextEditingController();
  final _titleFocus = FocusNode();
  final _projectController = TextEditingController();
  final _projectFocus = FocusNode();
  final _cellReferenceFocus = FocusNode();
  final _cellCountController = TextEditingController();
  final _researcherController = TextEditingController();
  final _notesController = TextEditingController();
  late ExperimentStatus _status;
  late String _experimentType;
  int _typeFieldEpoch = 0;
  String? _pendingProtocolType;
  late List<ExperimentTask> _tasks;
  late List<ExperimentResource> _resources;
  late Experiment _persistedExperiment;
  late bool _isLocked;
  String _pendingCorrectionReason = '';
  bool get _isCorrecting =>
      _persistedExperiment.status == ExperimentStatus.correcting;
  bool _savingProtocol = false;
  ExperimentRevision? _pendingProtocolRevision;
  bool get _editingEnabled =>
      !_isLocked &&
      !_isReloading &&
      !(_isSaving && _savingProtocol) &&
      !(_isSaving &&
          (_isCorrecting ||
              _status == ExperimentStatus.completed ||
              _status == ExperimentStatus.archived));
  late String _savedFingerprint;
  // Only loading or saving the whole note can advance the memo baseline.
  late String _savedMemo;
  (String, String)? _lastRecovery;
  List<RecoveryDraft> _noteRecoveries = const [];
  bool _restoringNote = false;
  bool _reviewingRecovery = false;
  bool _isSaving = false;
  bool _isReloading = false;
  bool _confirmingReload = false;
  bool get _cloudSync => widget.reloadFromServer != null;
  bool _failedCompletion = false;
  bool get _supportsLifecycle =>
      !_cloudSync || widget.onReviewedCompletion != null;
  bool get _canTransition =>
      _supportsLifecycle &&
      !_isSaving &&
      !_isReloading &&
      !_hasServerConflict &&
      _pendingTask == null;
  bool get _hasServerConflict => _saveError is ExperimentWriteConflict;

  String get _conflictMessage => _saveError is _UnresolvedNoteReview
      ? '내 입력을 유지했습니다. 저장하려면 최신 기록과 다시 비교해 주세요.'
      : _failedCompletion
          ? '점검 중 노트 또는 Plate가 변경됐습니다. 최신 기록을 불러온 뒤 다시 점검해 주세요.'
          : '다른 기기에서 이 실험 노트가 변경됐습니다. 최신 기록을 불러와 변경 내용을 확인해 주세요.';
  ({
    Experiment experiment,
    ExperimentTask before,
    ExperimentTask task
  })? _pendingTask;
  String? _lastFinishedTaskMessage;

  final _plateGuard = WorkspaceExitGuard();
  PlateEditorScreen? _desktopPlate;
  Future<Plate?>? _plateSummary;
  Future<Plate?> get _readSummary =>
      _plateSummary ??= (widget.plateRepository ?? const FilePlateRepository())
          .loadPlate(widget.experiment.id);
  bool _confirmingExit = false;
  bool _allowPop = false;
  DateTime? _lastSavedAt;
  final _mobileScroll = ScrollController();
  Object? _saveError;
  String? _titleError;
  String _completionReviewNote = '';
  late int _section;

  @override
  void initState() {
    super.initState();
    widget.exitGuard?.onExit = _requestExit;
    _section = widget.reminderTarget != null || widget.initialTaskId != null
        ? 1
        : switch (widget.experiment.status) {
            ExperimentStatus.inProgress => 1,
            ExperimentStatus.completed ||
            ExperimentStatus.archived ||
            ExperimentStatus.correcting =>
              2,
            _ => 0,
          };
    _applyExperiment(widget.experiment);
    for (final controller in [
      _titleController,
      _projectController,
      _cellCountController,
      _researcherController,
      _notesController,
    ]) {
      controller.addListener(_onFormChanged);
    }
    _watchRecovery();
  }

  void _watchRecovery() {
    widget.recovery?.failed.addListener(_refreshRecoveryNotice);
    unawaited(_readNoteRecoveries());
  }

  void _refreshRecoveryNotice() {
    if (mounted) setState(() {});
  }

  void _applyExperiment(Experiment experiment) {
    _persistedExperiment = experiment;
    _lastSavedAt = _cloudSync ? null : experiment.updatedAt;
    _isLocked = experiment.isReadOnly;
    _titleController.text = experiment.title;
    _projectController.text = experiment.projectName ?? '';
    _cellCountController.text = experiment.cellCountLabel ?? '';
    _researcherController.text = experiment.researcher ?? '';
    _notesController.text =
        _cloudSync ? experiment.notes : experiment.notesWithoutCellCountLine;
    _savedMemo = _notesController.text.trim();
    _status = experiment.status;
    _experimentType = experiment.experimentType;
    _tasks = !_cloudSync &&
            widget.reminderTarget == null &&
            widget.initialTaskId == null &&
            experiment.tasks.isEmpty &&
            !experiment.isReadOnly &&
            experiment.status != ExperimentStatus.correcting
        ? ProtocolPresets.initialTasks(experiment.experimentType)
        : [...experiment.tasks];
    _resources = [...experiment.resources];
    _savedFingerprint = _fingerprint();
    _failedCompletion = false;
    if (_isLocked) _completionReviewNote = '';
    _pendingCorrectionReason = '';
    _saveError = null;
    _titleError = null;
    _pendingTask = null;
    _pendingProtocolRevision = null;
    _pendingProtocolType = null;
    _savingProtocol = false;
    _lastFinishedTaskMessage = null;
    _plateSummary = null;
  }

  @override
  void didUpdateWidget(covariant ExperimentDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recovery != oldWidget.recovery) {
      oldWidget.recovery?.failed.removeListener(_refreshRecoveryNotice);
      // A new authenticated editor may reuse the same experiment key.
      // Never show or write the previous editor's controls in this session.
      _restoringNote = true;
      _desktopPlate = null;
      _completionReviewNote = '';
      _applyExperiment(widget.experiment);
      _restoringNote = false;
      _noteRecoveries = const [];
      _lastRecovery = null;
      _watchRecovery();
    }
    if (oldWidget.exitGuard != widget.exitGuard) {
      oldWidget.exitGuard?.onExit = null;
      widget.exitGuard?.onExit = _requestExit;
    }
  }

  @override
  void dispose() {
    widget.recovery?.failed.removeListener(_refreshRecoveryNotice);
    _mobileScroll.dispose();
    widget.exitGuard?.onExit = null;
    for (final controller in [
      _titleController,
      _projectController,
      _cellCountController,
      _researcherController,
      _notesController,
    ]) {
      controller.removeListener(_onFormChanged);
    }
    _titleFocus.dispose();
    _titleController.dispose();
    _projectController.dispose();
    _projectFocus.dispose();
    _cellReferenceFocus.dispose();
    _cellCountController.dispose();
    _researcherController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.exitGuard != null) return _desktopEditor();
    final scale = MediaQuery.textScalerOf(context);
    final separateStatus =
        MediaQuery.sizeOf(context).width < 200 + scale.scale(150);
    final status = _isReloading
        ? const Text('서버에서 불러오는 중…')
        : SaveStatusIndicator(
            status: _saveStatus,
            savedAt: _lastSavedAt,
            compact: true,
            serverBacked: _cloudSync,
          );
    return PopScope(
      canPop: _allowPop || (!_hasUnsavedChanges && !_isSaving && !_isReloading),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_isSaving && !_isReloading) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('실험 노트', maxLines: 1, overflow: TextOverflow.ellipsis),
              if (!separateStatus) status,
            ],
          ),
          bottom: separateStatus
              ? PreferredSize(
                  preferredSize: Size.fromHeight(scale.scale(24) + 4),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                    child:
                        Align(alignment: Alignment.centerLeft, child: status),
                  ),
                )
              : null,
          actions: [
            if (_cloudSync)
              IconButton(
                key: const ValueKey('reload-cloud-note'),
                tooltip: '서버에서 실험 노트 다시 읽기',
                onPressed: _isSaving || _isReloading ? null : _reloadCloudNote,
                icon: const Icon(Icons.refresh),
              )
            else
              IconButton(
                  key: const ValueKey('open-experiment-attachments'),
                  tooltip:
                      '사진·원본 파일 (${_persistedExperiment.attachments.length})',
                  onPressed: _isSaving ? null : _openAttachments,
                  icon: const Icon(Icons.attach_file)),
            if (_isLocked)
              _lockedNoteAction()
            else
              TextButton(
                key: const ValueKey('save-experiment-note'),
                onPressed: _canSaveNote ? _save : null,
                child: Text(_isSaving ? '저장 중…' : '저장'),
              ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _section,
          onDestinationSelected:
              _isSaving || _isReloading ? null : _selectSection,
          destinations: const [
            NavigationDestination(
                key: ValueKey('experiment-section-design'),
                icon: Icon(Icons.edit_note),
                label: '설계'),
            NavigationDestination(
                key: ValueKey('experiment-section-execution'),
                icon: Icon(Icons.play_circle_outline),
                label: '실행'),
            NavigationDestination(
                key: ValueKey('experiment-section-results'),
                icon: Icon(Icons.analytics_outlined),
                label: '결과 요약'),
          ],
        ),
        body: SafeArea(
          child: _isReloading
              ? const Center(child: CircularProgressIndicator())
              : WorkspaceFeedback(
                  change: _section,
                  child: ListView(
                    key: PageStorageKey('experiment-section-$_section'),
                    controller: _mobileScroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    children: [
                      ..._notices(),
                      if (_section != 0) ...[
                        Text(_titleController.text,
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                      ],
                      ...switch (_section) {
                        0 => _designContent(),
                        1 => _executionContent(),
                        _ => _resultsContent(),
                      },
                    ],
                  )),
        ),
      ),
    );
  }

  List<Widget> _notices() => [
        if (_hasNoteRecovery) _recoveryNotice(),
        if (_pendingTask != null && _saveError != null) ...[
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_pendingTask!.task.title}: 단계 기록을 저장하지 못했습니다.'),
                        if (_pendingTask!.task.observations.length >
                            _pendingTask!.before.observations.length)
                          SelectableText(
                              '미저장 관찰 메모 · ${_pendingTask!.task.observations.last.text}')
                        else if (_pendingTask!.task.isCompleted)
                          Text(
                              '미저장 기록 · ${_completedLabel(_pendingTask!.task)}'),
                        if (!_hasServerConflict)
                          Text(_cloudSync
                              ? '처음 누른 시각으로 다시 저장합니다.'
                              : '처음 누른 시각으로 다시 저장합니다. 알림은 저장된 기록을 따릅니다.'),
                        Wrap(spacing: 8, children: [
                          if (!_hasServerConflict)
                            TextButton(
                                key: const ValueKey('retry-task-record'),
                                onPressed: _isSaving ? null : _commitTask,
                                child: const Text('단계 저장 재시도')),
                          if (!_hasServerConflict)
                            TextButton(
                                key: const ValueKey('discard-task-record'),
                                onPressed: _isSaving ? null : _discardTask,
                                child: const Text('실패한 단계 변경 취소')),
                        ]),
                      ]))),
          const SizedBox(height: 12),
        ],
        if (_saveError != null) ...[
          SaveStatusIndicator(
            status: _saveStatus,
            savedAt: _lastSavedAt,
            onRetry: _hasServerConflict || _isLocked
                ? null
                : _failedCompletion
                    ? _completeNote
                    : () => _save(),
            serverBacked: _cloudSync,
          ),
          const SizedBox(height: 12),
        ],
        if (_hasServerConflict) ...[
          Text(_conflictMessage),
          TextButton(
              key: const ValueKey('resolve-note-conflict'),
              onPressed: _reloadCloudNote,
              child: const Text('최신 실험 노트 불러오기')),
          const SizedBox(height: 12),
        ] else if (_saveError case ExperimentRepositoryFailure(:final message))
          Text(message),
        if (_failedCompletion && !_hasServerConflict)
          const Text('완료 저장을 확인하지 못했습니다. 서버 기록을 다시 읽거나 검토 메모를 확인하고 다시 점검하세요.'),
        if (_isLocked) ...[
          _CompletionLockBanner(
              cloud: _cloudSync,
              archived:
                  _persistedExperiment.status == ExperimentStatus.archived),
          const SizedBox(height: 12),
        ],
        if (_isCorrecting) ...[
          Card(
              child: ListTile(
                  leading: const Icon(Icons.edit_note),
                  title: const Text('정정 중 · 재검토 필요'),
                  subtitle: Text(_cloudSync
                      ? '정정한 내용은 계정에 저장됩니다. 결과 탭에서 다시 점검하면 완료 상태로 돌아갑니다.'
                      : '저장 후에도 정정을 이어갈 수 있습니다. 결과 탭에서 재검토 후 완료하세요. 정정 중에는 단계 종료 알림을 예약하지 않습니다. 새 실험은 복사본에서 시작하세요.'))),
          const SizedBox(height: 12),
        ],
      ];

  Future<void> _selectSection(int index) async {
    if (_isSaving || _isReloading) return;
    if (_desktopPlate != null &&
        (!await _plateGuard.requestExit() || !mounted)) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (_desktopPlate != null) _plateSummary = null;
      _desktopPlate = null;
      _section = index;
      _lastFinishedTaskMessage = null;
    });
  }

  void _refreshSummary() => setState(() => _plateSummary = null);

  Widget _typeField() => DropdownButtonFormField<String>(
        onTap: isNativeMobile ? dismissMobileInput : null,
        key: ValueKey('experiment-type-$_typeFieldEpoch-$_experimentType'),
        isExpanded: true,
        initialValue: _experimentType,
        decoration: const InputDecoration(labelText: '실험 유형'),
        items: const [
          DropdownMenuItem(
            value: 'CCK-8',
            child: Text('CCK-8'),
          ),
          DropdownMenuItem(value: 'MTT', child: Text('MTT')),
          DropdownMenuItem(
            value: 'ELISA',
            child: Text('ELISA'),
          ),
          DropdownMenuItem(
            value: 'Dose-response',
            child: Text('Dose-response'),
          ),
          DropdownMenuItem(
            value: 'Custom',
            child: Text('Custom'),
          ),
        ],
        onChanged: _canManageProtocol ? _compareProtocolPreset : null,
      );

  Widget _comparePresetsButton() => TextButton.icon(
      key: const ValueKey('compare-protocol-preset'),
      onPressed: _canManageProtocol
          ? () => _compareProtocolPreset(_experimentType)
          : null,
      icon: const Icon(Icons.compare_arrows),
      label: const Text('추천 단계 비교'));

  Widget _statusField() => DropdownButtonFormField<ExperimentStatus>(
        onTap: isNativeMobile ? dismissMobileInput : null,
        key: ValueKey('experiment-status-${_status.name}'),
        isExpanded: true,
        initialValue: _status,
        decoration: const InputDecoration(labelText: '상태'),
        items: [
          if (_isCorrecting)
            const DropdownMenuItem(
                value: ExperimentStatus.correcting,
                child: Text('정정 중 · 재검토 필요')),
          const DropdownMenuItem(
            value: ExperimentStatus.draft,
            child: Text('초안'),
          ),
          const DropdownMenuItem(
            value: ExperimentStatus.planned,
            child: Text('계획됨'),
          ),
          const DropdownMenuItem(
            value: ExperimentStatus.inProgress,
            child: Text('진행 중'),
          ),
          if (!_cloudSync || _status == ExperimentStatus.completed)
            const DropdownMenuItem(
              value: ExperimentStatus.completed,
              child: Text('완료'),
            ),
          if (!_cloudSync || _status == ExperimentStatus.archived)
            const DropdownMenuItem(
              value: ExperimentStatus.archived,
              child: Text('보관됨'),
            ),
        ],
        onChanged:
            (_isLocked || _isSaving || _isCorrecting || _hasServerConflict)
                ? null
                : (value) => _editNote(
                      () => _status = value ?? ExperimentStatus.draft,
                    ),
      );

  Widget _projectField() => TextField(
        textInputAction: mobileNext,
        controller: _projectController,
        focusNode: _projectFocus,
        enabled: _editingEnabled,
        decoration: const InputDecoration(labelText: '프로젝트'),
      );

  Widget _researcherField() => TextField(
        controller: _researcherController,
        onEditingComplete:
            isNativeMobile ? _cellReferenceFocus.requestFocus : null,
        enabled: _editingEnabled,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: '담당자',
          hintText: '예: 홍길동',
        ),
      );

  Widget _cellCountField(AsyncSnapshot<Plate?> snapshot) {
    final plate = snapshot.data;
    final cells =
        plate?.wells.map((w) => w.cellCondition).nonNulls.toSet().length ?? 0;
    final media =
        plate?.wells.map((w) => w.assayCondition).nonNulls.toSet().length ?? 0;
    final status = snapshot.connectionState != ConnectionState.done
        ? 'Plate 조건 확인 중…'
        : snapshot.hasError
            ? 'Plate 조건을 불러오지 못했습니다.'
            : 'Plate에 지정된 조건 · 세포 $cells개 · 배지 $media개';
    return TextField(
      textInputAction: mobileDone,
      key: const ValueKey('note-cell-reference'),
      focusNode: _cellReferenceFocus,
      controller: _cellCountController,
      enabled: _editingEnabled,
      decoration: InputDecoration(
        labelText: '세포 정보 · 노트 참고용',
        hintText: '실험 전체에 관한 참고 메모',
        helperText: '이 메모는 well에 적용되지 않습니다.\n$status',
        helperMaxLines: 5,
      ),
    );
  }

  Widget _resourceCard() => _ExperimentResourcesCard(
        desktop: widget.exitGuard != null,
        resources: _resources,
        enabled: _editingEnabled && !_hasServerConflict,
        onChanged: (resources) => _editNote(() => _resources = resources),
      );

  Widget _checklist() => _ExperimentChecklistCard(
        desktop: widget.exitGuard != null,
        readOnly: _isLocked,
        lastFinishedTaskMessage: _lastFinishedTaskMessage,
        onManage: _canManageProtocol ? _manageProtocol : null,
        canRecord: !_hasEditedSavedProtocol,
        protocolDraftPending: _hasEditedSavedProtocol,
        focusTaskId: widget.reminderTarget?.taskId ?? widget.initialTaskId,
        focusLabel: widget.reminderTarget != null ? '알림에서 연 단계' : '홈에서 선택한 단계',
        historyEnabled: !_isSaving,
        canScheduleReminders: !_cloudSync,
        tasks: _tasks,
        enabled: _editingEnabled &&
            !_isSaving &&
            _saveError == null &&
            _pendingTask == null,
        onChanged: (tasks) => _editNote(() => _tasks = tasks),
        onRecord: _recordTask,
        recordStatus: (task) => TaskRecordStatus(
            task: task,
            experiment: _persistedExperiment,
            coordinator: widget.reminders,
            serverBacked: _cloudSync,
            saving: _pendingTask?.task.id == task.id && _isSaving,
            failed: _pendingTask?.task.id == task.id && _saveError != null),
      );

  Widget _titleField({required bool desktop}) => TextField(
        key: desktop ? const ValueKey('desktop-note-title') : null,
        controller: _titleController,
        focusNode: _titleFocus,
        minLines: 1,
        maxLines: 3,
        keyboardType: TextInputType.text,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        textInputAction: TextInputAction.next,
        onEditingComplete: isNativeMobile ? _projectFocus.requestFocus : null,
        enabled: _editingEnabled,
        style: desktop ? null : Theme.of(context).textTheme.titleLarge,
        decoration: InputDecoration(
          labelText:
              desktop || _titleController.text.isNotEmpty ? '실험 제목' : null,
          hintText: desktop ? null : '실험 제목',
          errorMaxLines: 3,
          errorText: _titleError,
        ),
      );

  List<Widget> _designContent() => [
        _titleField(desktop: false),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                _typeField(),
                _comparePresetsButton(),
                const SizedBox(height: 12),
                _statusField(),
                const SizedBox(height: 12),
                _projectField(),
                const SizedBox(height: 12),
                _researcherField(),
                const SizedBox(height: 12),
                FutureBuilder<Plate?>(
                    future: _readSummary,
                    builder: (context, snapshot) => Column(children: [
                          _cellCountField(snapshot),
                          if (snapshot.hasError)
                            TextButton(
                                onPressed: _refreshSummary,
                                child: const Text('Plate 조건 다시 불러오기')),
                        ])),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _resourceCard(),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed:
              _isLocked ? () => _openPlate(readOnly: true) : _saveAndOpenPlate,
          icon: const Icon(Icons.grid_on_rounded),
          label: Text(
            _isLocked
                ? '96-well Plate 보기'
                : _plateActionLabel('96-well Plate 열기'),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () => _selectSection(1),
            icon: const Icon(Icons.play_arrow),
            label: const Text('실행 단계로 이동')),
      ];

  List<Widget> _executionContent() => [
        if (widget.reminderTarget != null)
          Card(
              key: const ValueKey('reminder-open-context'),
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                      widget.reminderTarget!.message(_persistedExperiment)))),
        _checklist(),
        const SizedBox(height: 16),
        if (widget.reminders != null) ...[
          ReminderStatusCard(coordinator: widget.reminders!),
          const SizedBox(height: 16),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isLocked) ...[
                  _memoSaveHint(),
                  const SizedBox(height: 12)
                ],
                TextField(
                  controller: _notesController,
                  enabled: _editingEnabled,
                  minLines: 8,
                  maxLines: 16,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    labelText: '실행·관찰 메모',
                    hintText: '실험 조건, 세포주, 처리 시간, 관찰 내용을 메모하세요.',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
            onPressed: () => _selectSection(2),
            icon: const Icon(Icons.analytics_outlined),
            label: const Text('결과 확인으로 이동')),
      ];

  VoidCallback? get _openNoteAnalysis =>
      _isSaving || _isReloading || _hasServerConflict
          ? null
          : () => _saveAndOpenPlate(analysis: true, results: true);

  List<Widget> _resultsContent() => [
        if (_hasUnsavedChanges) ...[
          _plateSaveHint,
          const SizedBox(height: 8),
        ],
        ExperimentResultSummary(
          plate: _readSummary,
          onRefresh: _refreshSummary,
          onOpenAnalysis: _openNoteAnalysis,
          onFillMissing: _isLocked || _isSaving ? null : _fillMissingResults,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('open-result-plate'),
          onPressed: _isSaving ? null : () => _saveAndOpenPlate(results: true),
          icon: const Icon(Icons.grid_on),
          label: Text(_isLocked ? '결과 Plate 보기' : '결과 입력·가져오기'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('open-result-analysis'),
          onPressed: _openNoteAnalysis,
          icon: const Icon(Icons.analytics_outlined),
          label: const Text('분석·내보내기'),
        ),
        if (widget.accountAttachments != null) ...[
          const SizedBox(height: 8),
          _accountAttachmentAction(),
        ] else if (!_cloudSync) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: _isSaving ? null : _openAttachments,
              icon: const Icon(Icons.attach_file),
              label: Text(
                  '사진·원본 파일 (${_persistedExperiment.attachments.length})')),
          const SizedBox(height: 12),
        ],
        if (_supportsLifecycle &&
            _persistedExperiment.status != ExperimentStatus.archived) ...[
          const SizedBox(height: 8),
          _resultStatusAction(),
        ],
        const SizedBox(height: 16),
        if (_persistedExperiment.completedAt != null ||
            _persistedExperiment.revisions.isNotEmpty) ...[
          _ExperimentHistoryCard(experiment: _persistedExperiment),
          const SizedBox(height: 16),
        ],
      ];

  Widget _lockedNoteAction() {
    final archived = _persistedExperiment.status == ExperimentStatus.archived;
    return TextButton(
      key: ValueKey(archived ? 'restore-experiment' : 'correct-experiment'),
      onPressed: !_canTransition
          ? null
          : archived
              ? _restoreArchive
              : _requestUnlock,
      child: Text(_isSaving
          ? '저장 중…'
          : archived
              ? '보관 해제'
              : _cloudSync
                  ? '정정 시작'
                  : '수정 잠금 해제'),
    );
  }

  Widget _resultStatusAction() {
    if (_isLocked) {
      return OutlinedButton.icon(
        key: const ValueKey('archive-experiment'),
        onPressed: _canTransition ? _archive : null,
        icon: const Icon(Icons.archive_outlined),
        label: const Text('노트 보관'),
      );
    }
    return FilledButton.icon(
      key: const ValueKey('complete-experiment'),
      onPressed: _canTransition ? _completeNote : null,
      icon: const Icon(Icons.task_alt),
      label: Text(_isCorrecting ? '정정 내용 재검토 후 완료' : '완료 전 점검'),
    );
  }

  Future<void> _completeNote() async {
    if (!_canTransition || _isLocked) return;
    final previous = _isCorrecting ? ExperimentStatus.correcting : _status;
    setState(() => _status = ExperimentStatus.completed);
    final saved = await _save();
    // A failed cloud request may already have committed on the server.
    // Ordinary saves must never accidentally retry a completion.
    if (!saved && mounted && (_cloudSync || _saveError == null)) {
      setState(() => _status = previous);
    }
  }

  bool get _canSaveNote =>
      !_isSaving && !_isReloading && !_isLocked && !_hasServerConflict;

  Widget _memoSaveHint() {
    final dirty = _notesController.text.trim() != _savedMemo;
    return _SaveScope(
      dirty ? '본문 미저장' : '본문 수동 저장',
      widget.exitGuard == null ? '상단 저장 버튼 사용' : '상단 노트 저장 또는 Ctrl / Cmd + S',
      highlight: dirty,
    );
  }

  String _plateActionLabel(String label) =>
      _hasUnsavedChanges ? '노트 저장 후 Plate 열기' : label;

  static const _plateSaveHint = Text('노트를 먼저 저장한 뒤 Plate로 이동합니다.');

  bool get _hasUnsavedChanges =>
      !_isLocked &&
      (_pendingTask != null || _fingerprint() != _savedFingerprint);

  SaveStatus get _saveStatus {
    if (_isSaving) return SaveStatus.saving;
    if (_saveError is _UnresolvedNoteReview) return SaveStatus.unsaved;
    if (_saveError != null) return SaveStatus.failed;
    if (_hasUnsavedChanges) return SaveStatus.unsaved;
    return SaveStatus.saved;
  }

  String _fingerprint() => jsonEncode({
        'title': _titleController.text.trim(),
        'project': _projectController.text.trim(),
        'cellCount': _cellCountController.text.trim(),
        'researcher': _researcherController.text.trim(),
        'notes': _notesController.text.trim(),
        'status': _status.name,
        'experimentType': _experimentType,
        'tasks': _tasks.map((task) => task.toJson()).toList(),
        'resources': _resources.map((resource) => resource.toJson()).toList(),
      });

  void _editNote(VoidCallback edit) {
    setState(edit);
    unawaited(_writeNoteRecovery());
  }

  void _onFormChanged() {
    if (mounted && !_isReloading && !_restoringNote) {
      _editNote(() {
        if (_titleController.text.trim().isNotEmpty) _titleError = null;
      });
    }
  }

  Future<void> _reloadCloudNote() async {
    final reload = widget.reloadFromServer;
    if (reload == null || _isSaving || _isReloading || _confirmingReload) {
      return;
    }
    var compare = false;
    if (_hasUnsavedChanges) {
      _confirmingReload = true;
      try {
        final action = await _confirmNoteReload();
        if (!mounted || action == null) return;
        compare = action == _NoteReload.compare;
      } finally {
        _confirmingReload = false;
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isReloading = true);
    try {
      final experiment = await reload();
      if (!mounted) return;
      Map<TextEditingController, String>? restored;
      if (compare) {
        // The repository has advanced its expected revision. Esc or back
        // keeps the old draft visible but must not allow it to overwrite
        // the rest of that newer snapshot.
        setState(() {
          _isReloading = false;
          _confirmingReload = true;
          _saveError = const _UnresolvedNoteReview();
        });
        restored = await _reviewNoteDraft(experiment);
        if (!mounted || restored == null) return;
      }
      setState(() {
        _isReloading = true;
        _applyExperiment(experiment);
        // Keep the server fingerprint as the saved baseline. Restored input
        // is an ordinary unsaved edit until the user chooses Save.
        restored?.forEach((field, value) => field.text = value);
      });
      await _writeNoteRecovery();
    } on Object catch (error) {
      if (!mounted) return;
      final message = error is ExperimentRepositoryFailure
          ? error.message
          : '최신 실험 노트를 읽지 못했습니다. 입력은 유지됩니다.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      _confirmingReload = false;
      if (mounted) setState(() => _isReloading = false);
    }
  }

  Future<void> _confirmExit() async {
    if (await _requestExit() && mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    }
  }

  Future<bool> _requestExit() async {
    if (_isSaving || _isReloading || _confirmingReload || _confirmingExit) {
      return false;
    }
    if (_desktopPlate != null) return _plateGuard.requestExit();
    if (!_hasUnsavedChanges) return true;
    _confirmingExit = true;
    FocusManager.instance.primaryFocus?.unfocus();
    final action = await showDialog<_ExperimentExitAction>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('저장하지 않은 변경이 있습니다'),
        content: Text(_hasServerConflict
            ? '편집 화면에서 최신 기록과 비교하거나 이번 변경을 버리고 나갈 수 있습니다.'
            : '저장한 뒤 나가거나, 변경 내용을 버리고 나갈 수 있습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('계속 편집'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _ExperimentExitAction.discard),
            child: const Text('저장하지 않고 나가기'),
          ),
          if (!_hasServerConflict)
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, _ExperimentExitAction.save),
              child: const Text('저장 후 나가기'),
            ),
        ],
      ),
    );
    _confirmingExit = false;
    if (!mounted || action == null) return false;
    if (action == _ExperimentExitAction.discard) {
      await widget.recovery?.clear();
      return true;
    }
    return await _save(showMessage: false) && mounted && !_hasUnsavedChanges;
  }

  Future<void> _fillMissingResults() =>
      _saveAndOpenPlate(results: true, missingOnly: true);

  Future<void> _saveAndOpenPlate(
      {bool results = false,
      bool missingOnly = false,
      bool analysis = false,
      WellPosition? initialPosition}) async {
    if (_isSaving || _isReloading || _desktopPlate != null) return;
    if (!_isLocked && !await _save(showMessage: false)) {
      return;
    }
    if (_hasUnsavedChanges) return;

    if (!mounted) {
      return;
    }

    await _openPlate(
        initialPosition: initialPosition,
        readOnly: _persistedExperiment.isReadOnly,
        results: results,
        missingOnly: missingOnly,
        analysis: analysis);
  }

  Widget _accountAttachmentAction() => OutlinedButton.icon(
      key: const ValueKey('account-attachments'),
      onPressed: _isSaving || _isReloading ? null : _openAttachments,
      icon: const Icon(Icons.attach_file),
      label: const Text('사진·원본 파일'));

  Future<void> _openAttachments() async {
    if (_isSaving || _isReloading) return;
    if (_cloudSync && widget.accountAttachments == null) return;
    if (!_cloudSync && !_isLocked && !await _save(showMessage: false)) return;
    if (!mounted) return;
    try {
      final desktop = widget.exitGuard != null;
      final plate =
          await (widget.plateRepository ?? const FilePlateRepository())
              .loadPlate(widget.experiment.id);
      if (!mounted) return;
      Widget screen(BuildContext context) => ExperimentAttachmentsScreen(
            desktop: desktop,
            account: widget.accountAttachments,
            experiment: _persistedExperiment,
            plate: plate,
            readOnly: _persistedExperiment.isReadOnly,
            fileStore: widget.attachmentFileStore,
            exchange: widget.attachmentExchange,
            onChanged: (updated) async {
              await widget.onChanged(updated);
              if (mounted) {
                setState(() {
                  _persistedExperiment = updated;
                  _lastSavedAt = updated.updatedAt;
                });
              }
            },
          );
      if (desktop) {
        await showWorkspaceDialog<void>(context: context, builder: screen);
      } else {
        dismissMobileInput();
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: screen));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('첨부 화면을 열지 못했습니다: $error')));
      }
    }
  }

  Future<void> _openPlate(
      {required bool readOnly,
      WellPosition? initialPosition,
      bool results = false,
      bool missingOnly = false,
      bool analysis = false,
      bool fromReview = false}) async {
    final desktop = widget.exitGuard != null;
    final plateEditor = PlateEditorScreen(
      exitGuard: desktop ? _plateGuard : null,
      experimentId: widget.experiment.id,
      experimentTitle: _titleController.text.trim(),
      readOnly: readOnly,
      cloudSync: _cloudSync,
      recovery: widget.recovery?.sibling('plate'),
      initialPosition: initialPosition,
      initialResultsView: results,
      openMissingResultsOnLoad: missingOnly,
      openAnalysisOnLoad: analysis,
      repository: widget.plateRepository,
      templateRepository: widget.plateTemplateRepository,
      documentExchangeService: widget.documentExchangeService,
    );
    if (desktop && fromReview) {
      // The review is a modal. An embedded Plate behind it would be
      // inaccessible and would refresh the review before the edit finished.
      await showWorkspaceDialog<void>(
        context: context,
        title: '결과 확인 · ${initialPosition!.label}',
        maxWidth: 1440,
        maxHeight: 960,
        builder: (dialog) => PopScope<void>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (!didPop && await _plateGuard.requestExit() && dialog.mounted) {
              Navigator.pop(dialog);
            }
          },
          child: plateEditor,
        ),
      );
      if (mounted) _refreshSummary();
      return;
    }
    if (desktop) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _desktopPlate = plateEditor);
      return;
    }
    dismissMobileInput();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => plateEditor),
    );
    if (mounted) _refreshSummary();
  }

  bool get _hasEditedSavedProtocol {
    final baseline = jsonDecode(_savedFingerprint) as Map<String, dynamic>;
    final saved = (baseline['tasks'] as List)
        .map(
            (t) => ExperimentTask.fromJson(Map<String, Object?>.from(t as Map)))
        .toList();
    return _experimentType != baseline['experimentType'] ||
        ProtocolEditing.changesSavedDefinition(saved, _tasks,
            includeAdditions:
                ProtocolEditing.requiresReason(_persistedExperiment));
  }

  bool get _canManageProtocol =>
      _editingEnabled &&
      !_isSaving &&
      _pendingTask == null &&
      _saveError == null &&
      ProtocolEditing.canEdit(_persistedExperiment) &&
      ProtocolEditing.canEdit(
          _persistedExperiment.copyWith(status: _status, tasks: _tasks));

  Future<void> _compareProtocolPreset(String? type) async {
    if (type == null || !_canManageProtocol) return;
    final desktop = widget.exitGuard != null;
    final draft = await _openNoteScreen<ProtocolPresetDraft>(context,
        desktop: desktop,
        title: '유형·단계 비교',
        builder: (_) => ProtocolPresetReviewScreen(
            desktop: desktop,
            experiment: _persistedExperiment.copyWith(
                status: ProtocolEditing.requiresReason(_persistedExperiment)
                    ? _persistedExperiment.status
                    : _status,
                experimentType: _experimentType,
                tasks: [..._tasks]),
            targetType: type));
    if (!mounted) return;
    _editNote(() {
      _typeFieldEpoch++;
      if (draft != null && _canManageProtocol) {
        _experimentType = draft.type;
        _tasks = draft.tasks;
      }
    });
  }

  Future<void> _manageProtocol() async {
    if (!_canManageProtocol) return;
    final desktop = widget.exitGuard != null;
    final tasks = await _openNoteScreen<List<ExperimentTask>>(context,
        desktop: desktop,
        title: '단계 구성 편집',
        builder: (_) => ProtocolEditorScreen(
            desktop: desktop,
            experiment:
                _persistedExperiment.copyWith(status: _status, tasks: _tasks)));
    if (tasks == null || !mounted || !_canManageProtocol) return;
    _editNote(() => _tasks = tasks);
  }

  Future<void> _recordTask(ExperimentTask task) async {
    if (_isSaving || _isLocked || _pendingTask != null || _saveError != null) {
      return;
    }
    if (_hasEditedSavedProtocol) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('단계 구성 변경을 먼저 저장한 뒤 실행해주세요.')));
      return;
    }
    final before = _tasks.firstWhere((item) => item.id == task.id);
    final baseline = jsonDecode(_savedFingerprint) as Map<String, dynamic>;
    final savedTasks = (baseline['tasks'] as List)
        .map((item) =>
            ExperimentTask.fromJson(Map<String, Object?>.from(item as Map)))
        .toList();
    final index = savedTasks.indexWhere((item) => item.id == task.id);
    final observing = task.observations.length > before.observations.length;
    if (index >= 0 &&
        task.executionHistory.length ==
            savedTasks[index].executionHistory.length + 1) {
      // Archive the persisted execution, not unsaved timer settings that will
      // take effect only with this action. Retries reuse this exact snapshot.
      final change = task.executionHistory.last;
      task = task.copyWith(
          executionHistory: List.unmodifiable([
        ...savedTasks[index].executionHistory,
        savedTasks[index]
            .archiveExecution(change.action, change.reason, change.recordedAt),
      ]));
    }
    if (index < 0) {
      final savedIds = savedTasks.map((item) => item.id).toSet();
      final insertAt = _tasks
          .takeWhile((item) => item.id != task.id)
          .where((item) => savedIds.contains(item.id))
          .length;
      savedTasks.insert(insertAt, task);
    } else {
      // A quick observation does not commit pending timer settings.
      savedTasks[index] = observing
          ? savedTasks[index].copyWith(observations: task.observations)
          : task;
    }
    final now = DateTime.now();
    final shouldProgress = !observing &&
        task.startedAt != null &&
        !task.isFinished &&
        (_persistedExperiment.status == ExperimentStatus.draft ||
            _persistedExperiment.status == ExperimentStatus.planned);
    final updated = _persistedExperiment.copyWith(
        tasks: savedTasks,
        updatedAt: now,
        status: shouldProgress
            ? ExperimentStatus.inProgress
            : _persistedExperiment.status,
        revisions: [
          ..._persistedExperiment.revisions,
          if (_isCorrecting)
            ExperimentRevision(
                id: 'revision-${now.microsecondsSinceEpoch}-task',
                changedAt: now,
                summary: observing
                    ? '정정 단계 관찰 메모 · ${task.title}'
                    : '정정 단계 기록 저장: ${task.title}',
                before: _persistedExperiment.copyWith(revisions: [])),
        ]);
    setState(() {
      _lastFinishedTaskMessage = null;
      _pendingTask = (experiment: updated, before: before, task: task);
    });
    await _commitTask();
  }

  Future<bool> _commitTask() async {
    final pending = _pendingTask;
    if (pending == null || _isSaving || _isReloading || _hasServerConflict) {
      return false;
    }
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      await widget.onChanged(pending.experiment);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _saveError = error;
        });
        // Inserting the error card can shift the list during layout.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _saveError != null && _mobileScroll.hasClients) {
            WorkspaceMotion.revealStart(context, _mobileScroll);
          }
        });
      }
      return false;
    }
    if (!mounted) return true;
    setState(() {
      final baseline = jsonDecode(_savedFingerprint) as Map<String, dynamic>;
      if (_status.name == baseline['status']) {
        _status = pending.experiment.status;
      }
      baseline['status'] = pending.experiment.status.name;
      baseline['tasks'] =
          pending.experiment.tasks.map((task) => task.toJson()).toList();
      _savedFingerprint = jsonEncode(baseline);
      _persistedExperiment = pending.experiment;
      final task = pending.task;
      _tasks = [for (final item in _tasks) item.id == task.id ? task : item];
      if (task.observations.length > pending.before.observations.length) {
        _lastFinishedTaskMessage = '${task.title} · 관찰 메모 저장됨';
      } else if (!pending.before.isFinished && task.isFinished) {
        _lastFinishedTaskMessage =
            '${task.title} · ${task.isSkipped ? '생략' : '완료'} 기록 저장됨';
      }
      _lastSavedAt = pending.experiment.updatedAt;
      _pendingTask = null;
      _isSaving = false;
      _saveError = null;
    });
    await _writeNoteRecovery();
    return true;
  }

  Future<void> _discardTask() async {
    final pending = _pendingTask;
    if (pending == null || _isSaving) return;
    dismissMobileInput();
    final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('실패한 단계 변경을 취소할까요?'),
                content: const Text('이번 단계 조작 직전으로 돌아갑니다. 다른 미저장 입력은 유지합니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('계속 편집')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('단계 변경 취소'))
                ]));
    if (discard != true || !mounted) return;
    setState(() {
      _pendingTask = null;
      _saveError = null;
    });
  }

  Future<bool> _save({bool showMessage = true}) async {
    if (_isSaving || _isReloading || _isLocked || _hasServerConflict) {
      return false;
    }
    if (_cloudSync && !_hasUnsavedChanges && _saveError == null) return true;
    if (_pendingTask != null) {
      if (!await _commitTask() || !mounted) return false;
      if (!_hasUnsavedChanges) return true;
    }
    if (_isCorrecting && !_hasUnsavedChanges) return true;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _titleError = '실험 제목을 입력해주세요.';
        _section = 0;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _titleError == null || _section != 0) return;
        if (_mobileScroll.hasClients) _mobileScroll.jumpTo(0);
        _titleFocus.requestFocus();
        final field = _titleFocus.context;
        if (field != null) Scrollable.ensureVisible(field);
      });
      return false;
    }

    final auditProtocol =
        ProtocolEditing.requiresReason(_persistedExperiment) &&
            (_experimentType != _persistedExperiment.experimentType ||
                ProtocolEditing.changesSavedDefinition(
                    _persistedExperiment.tasks, _tasks,
                    includeAdditions: true));
    setState(() {
      _failedCompletion = false;
      _savingProtocol = auditProtocol;
      _isSaving = true;
      _saveError = null;
    });
    if (auditProtocol) {
      try {
        ProtocolEditing.validate(_persistedExperiment, _tasks,
            preserveSettings: false);
      } on FormatException catch (error) {
        setState(() {
          _isSaving = false;
          _savingProtocol = false;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
        return false;
      }
      final pending = _pendingProtocolRevision;
      if (pending == null ||
          _pendingProtocolType != _experimentType ||
          jsonEncode(pending.protocolAfterTasks!
                  .map((t) => t.toJson())
                  .toList()) !=
              jsonEncode(_tasks.map((t) => t.toJson()).toList())) {
        final desktop = widget.exitGuard != null;
        final reason = await _openNoteScreen<String>(context,
            desktop: desktop,
            title: '단계 변경 확인',
            builder: (_) => ProtocolChangeReviewScreen(
                desktop: desktop,
                before: _persistedExperiment.tasks,
                after: [..._tasks],
                beforeType: _persistedExperiment.experimentType,
                afterType: _experimentType));

        if (!mounted) return false;
        if (reason == null) {
          setState(() {
            _isSaving = false;
            _savingProtocol = false;
          });
          return false;
        }
        _pendingProtocolRevision = ProtocolEditing.revision(
            _persistedExperiment, [..._tasks], reason, DateTime.now(),
            afterType: _experimentType);
        _pendingProtocolType = _experimentType;
      }
    } else {
      _pendingProtocolRevision = null;
      _pendingProtocolType = null;
    }
    String? completionRecord;
    Plate? reviewedPlate;
    if (_persistedExperiment.status != ExperimentStatus.completed &&
        _status == ExperimentStatus.completed) {
      final desktop = widget.exitGuard != null;
      completionRecord = await _openNoteScreen<String>(
        context,
        desktop: desktop,
        title: '완료 전 점검',
        builder: (_) => ExperimentCompletionScreen(
          desktop: desktop,
          experiment: _persistedExperiment.copyWith(tasks: [..._tasks]),
          repository: widget.plateRepository ?? const FilePlateRepository(),
          initialNote: _completionReviewNote,
          onNoteChanged: (value) => _completionReviewNote = value,
          onReviewedPlate: (plate) => reviewedPlate = plate,
          onOpenWell: (label) => _openPlate(
            readOnly: false,
            results: desktop,
            fromReview: true,
            initialPosition: WellPosition.fromLabel(label),
          ),
        ),
      );
      if (!mounted) return false;
      if (completionRecord == null) {
        setState(() {
          _isSaving = false;
          if (_isCorrecting) _status = ExperimentStatus.correcting;
        });
        return false;
      }
    }
    final now = DateTime.now();
    final revisions = [
      ..._persistedExperiment.revisions,
      if (auditProtocol) _pendingProtocolRevision!,
    ];
    DateTime? completedAt = _persistedExperiment.completedAt;
    if (_persistedExperiment.status != ExperimentStatus.completed &&
        _status == ExperimentStatus.completed) {
      if (!_isCorrecting) completedAt ??= now;
      revisions.add(
        ExperimentRevision(
          id: 'revision-${now.microsecondsSinceEpoch}',
          changedAt: now,
          summary: _isCorrecting ? '정정 후 재검토 완료' : '실험 완료',
          reason: completionRecord ?? '',
          before: _isCorrecting
              ? _persistedExperiment.copyWith(revisions: [])
              : null,
        ),
      );
    }
    if (_isCorrecting &&
        _status == ExperimentStatus.correcting &&
        _fingerprint() != _savedFingerprint) {
      revisions.add(ExperimentRevision(
          id: 'revision-${now.microsecondsSinceEpoch}-edit',
          changedAt: now,
          summary: '정정 내용 저장',
          before: _persistedExperiment.copyWith(revisions: [])));
    }
    if (_status == ExperimentStatus.archived &&
        _persistedExperiment.status != ExperimentStatus.archived) {
      revisions.add(ExperimentRevision(
          id: 'revision-${now.microsecondsSinceEpoch}-archive',
          changedAt: now,
          summary: '노트 보관',
          before: _persistedExperiment.copyWith(revisions: [])));
    }
    final updated = _persistedExperiment.copyWith(
      title: title,
      projectName: _projectController.text.trim().isEmpty
          ? null
          : _projectController.text.trim(),
      experimentType: _experimentType,
      status: _status,
      updatedAt: now,
      researcher: _researcherController.text.trim().isEmpty
          ? null
          : _researcherController.text.trim(),
      cellCountLabel: _cellCountController.text.trim().isEmpty
          ? null
          : _cellCountController.text.trim(),
      notes: _notesController.text.trim(),
      tasks: _tasks,
      resources: _resources,
      completedAt: completedAt,
      revisions: revisions,
    );
    final savingFingerprint = _fingerprint();
    final completingAccount = _cloudSync && completionRecord != null;
    try {
      if (completingAccount) {
        final save = widget.onReviewedCompletion;
        final plate = reviewedPlate;
        if (save == null || plate == null) {
          throw const ExperimentRepositoryFailure('점검한 Plate를 다시 불러와 주세요.');
        }
        await save(updated, plate);
      } else {
        await widget.onChanged(updated);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _failedCompletion = completingAccount;
          _saveError = error;
        });
        if (completingAccount) _showSaveFailure();
      }
      return false;
    }
    _persistedExperiment = updated;
    _savedFingerprint = savingFingerprint;
    _savedMemo = updated.notes;
    _pendingProtocolRevision = null;
    _pendingProtocolType = null;
    _savingProtocol = false;
    if (mounted) {
      setState(() {
        _isSaving = false;
        _lastSavedAt = now;
        _saveError = null;
        _isLocked = updated.isReadOnly && _fingerprint() == savingFingerprint;
        if (completingAccount) {
          _completionReviewNote = '';
          _plateSummary = Future.value(reviewedPlate);
        }
      });
      await _writeNoteRecovery();
    }

    if (!mounted) {
      return true;
    }

    final hasNewEdits = _hasUnsavedChanges;
    if (showMessage || hasNewEdits) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(hasNewEdits
            ? '저장 중에 추가한 변경은 아직 저장되지 않았습니다.'
            : _cloudSync
                ? '실험 노트를 서버에 저장했습니다.'
                : '실험 노트를 저장했습니다.'),
      ));
    }

    return true;
  }

  void _showSaveFailure() {
    if (_mobileScroll.hasClients) {
      WorkspaceMotion.revealStart(context, _mobileScroll);
    }
  }

  Future<void> _requestUnlock() async {
    if (!_canTransition ||
        _persistedExperiment.status != ExperimentStatus.completed) {
      return;
    }
    final controller = TextEditingController(text: _pendingCorrectionReason);
    String? errorText;
    const title = '완료 노트 정정 시작';
    final desktop = widget.exitGuard != null;
    final reason = await showWorkspaceForm<String>(
      context,
      title: title,
      desktop: desktop,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => WorkspaceForm(
          desktop: desktop,
          title: title,
          content: TextField(
            key: const ValueKey('completion-edit-reason-field'),
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: '수정 사유',
              hintText: '예: 시약 Lot 번호 정정',
              helperText: '사유와 정정 전 노트를 저장한 뒤 편집합니다. 완료 상태로 돌아가려면 재검토가 필요합니다.',
              helperMaxLines: 4,
              errorText: errorText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  setDialogState(() => errorText = '수정 사유를 입력해주세요.');
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: const Text('수정 시작'),
            ),
          ],
        ),
      ),
    );
    // Wait for the dialog route to finish before disposing its controller.
    await WidgetsBinding.instance.endOfFrame;
    controller.dispose();
    if (reason == null || !mounted) return;
    _pendingCorrectionReason = reason;
    if (await _persistTransition(
        _persistedExperiment.beginCorrection(reason, DateTime.now()))) {
      _pendingCorrectionReason = '';
      _completionReviewNote = '';
    }
  }

  Future<bool> _persistTransition(Experiment updated) async {
    if (!_canTransition) return false;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      await widget.onChanged(updated);
      if (!mounted) return true;
      setState(() {
        _persistedExperiment = updated;
        _status = updated.status;
        _isLocked = updated.isReadOnly;
        _lastSavedAt = updated.updatedAt;
        _savedFingerprint = _fingerprint();
        _isSaving = false;
      });
      return true;
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          if (_cloudSync) _saveError = error;
        });
        if (_cloudSync) {
          _showSaveFailure();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('상태를 저장하지 못했습니다. 다시 시도해주세요.')));
        }
      }
      return false;
    }
  }

  Future<void> _archive() async {
    if (!_canTransition ||
        _persistedExperiment.status != ExperimentStatus.completed) {
      return;
    }
    dismissMobileInput();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('완료 노트를 보관할까요?'),
                content: Text(_cloudSync
                    ? '보관함으로 이동합니다. 노트와 Plate는 읽기 전용으로 열 수 있습니다.'
                    : '보관 중에는 노트·Plate·첨부를 읽기 전용으로 열 수 있습니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('취소')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('보관'))
                ]));
    if (confirmed != true || !mounted) return;
    await _changeArchiveStatus(ExperimentStatus.archived, '노트 보관');
  }

  Future<void> _restoreArchive() async {
    if (!_canTransition ||
        _persistedExperiment.status != ExperimentStatus.archived) {
      return;
    }
    final wasCompleted = _persistedExperiment.completedAt != null ||
        _persistedExperiment.revisions.any((r) =>
            r.summary == '노트 보관' &&
            r.before?.status == ExperimentStatus.completed);
    final target =
        wasCompleted ? ExperimentStatus.completed : ExperimentStatus.draft;
    dismissMobileInput();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('보관을 해제할까요?'),
                content: Text(target == ExperimentStatus.completed
                    ? '완료 상태로 돌아갑니다. 내용을 정정하려면 수정 사유를 남기고 시작하세요.'
                    : '최초 완료 기록이 없어 초안 상태로 돌아갑니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('취소')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('보관 해제'))
                ]));
    if (confirmed != true || !mounted) return;
    await _changeArchiveStatus(target, '보관 해제');
  }

  Future<void> _changeArchiveStatus(
      ExperimentStatus status, String summary) async {
    final now = DateTime.now();
    await _persistTransition(_persistedExperiment
        .copyWith(status: status, updatedAt: now, revisions: [
      ..._persistedExperiment.revisions,
      ExperimentRevision(
          id: 'revision-${now.microsecondsSinceEpoch}',
          changedAt: now,
          summary: summary,
          before: _persistedExperiment.copyWith(revisions: []))
    ]));
  }
}

enum _ExperimentExitAction { save, discard }

class _CompletionLockBanner extends StatelessWidget {
  const _CompletionLockBanner({required this.archived, required this.cloud});
  final bool cloud;
  final bool archived;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        leading: const Icon(Icons.lock_outline),
        title: Text(archived ? '보관된 실험 노트입니다' : '완료된 실험 노트입니다'),
        subtitle: Text(cloud
            ? archived
                ? '노트와 Plate는 읽기 전용입니다. 보관을 해제하면 완료 상태로 돌아갑니다.'
                : '노트와 Plate는 읽기 전용입니다. 정정 시작을 눌러 사유를 남기면 편집할 수 있습니다.'
            : archived
                ? '노트·Plate·첨부는 읽기 전용입니다. 편집하려면 먼저 보관을 해제하세요.'
                : '내용 변경과 Plate 편집을 시작하려면 수정 사유를 남기고 잠금을 해제하세요.'),
      ),
    );
  }
}

class _ExperimentHistoryCard extends StatelessWidget {
  const _ExperimentHistoryCard(
      {required this.experiment, this.desktop = false});

  final Experiment experiment;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final revisions = experiment.revisions.reversed.toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '변경 이력',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (experiment.completedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('최초 완료: ${_historyDate(experiment.completedAt!)}'),
              ),
            for (final revision in revisions)
              ListTile(
                onTap: () => _openNoteScreen<void>(context,
                    desktop: desktop,
                    title: '노트 변경 상세',
                    builder: (_) => ExperimentRevisionScreen(
                        revision: revision, desktop: desktop)),
                trailing: desktop ? const Text('상세 보기') : null,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: Text(revision.summary
                    .orPlaceholder('변경 요약 미입력', desktop: desktop)),
                subtitle: Text(
                  revision.reason.isEmpty
                      ? _historyDate(revision.changedAt)
                      : '${_historyDate(revision.changedAt)} · ${revision.reason}',
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _historyDate(DateTime value) {
    value = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)} '
        '${twoDigits(value.hour)}:${twoDigits(value.minute)}';
  }
}

class _SaveScope extends StatelessWidget {
  const _SaveScope(this.label, this.detail, {this.highlight = false});

  final String label;
  final String detail;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DefaultTextStyle(
      style:
          theme.textTheme.bodySmall!.copyWith(color: colors.onSurfaceVariant),
      child: Wrap(spacing: 8, runSpacing: 2, children: [
        Text(label,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: highlight ? colors.tertiary : colors.primary)),
        Text(detail),
      ]),
    );
  }
}

class _ExperimentChecklistCard extends StatefulWidget {
  const _ExperimentChecklistCard({
    required this.tasks,
    required this.onManage,
    required this.canRecord,
    required this.readOnly,
    required this.protocolDraftPending,
    required this.onChanged,
    required this.enabled,
    required this.onRecord,
    required this.recordStatus,
    required this.historyEnabled,
    required this.canScheduleReminders,
    required this.desktop,
    this.lastFinishedTaskMessage,
    this.focusTaskId,
    this.focusLabel = '선택한 단계',
  });

  final VoidCallback? onManage;
  final bool canRecord, protocolDraftPending;
  final bool readOnly;
  final bool historyEnabled;
  final bool canScheduleReminders;
  final bool desktop;
  final String? lastFinishedTaskMessage;
  final String? focusTaskId;
  final String focusLabel;
  final Future<void> Function(ExperimentTask task) onRecord;
  final Widget Function(ExperimentTask task) recordStatus;
  final List<ExperimentTask> tasks;
  final ValueChanged<List<ExperimentTask>> onChanged;
  final bool enabled;

  @override
  State<_ExperimentChecklistCard> createState() =>
      _ExperimentChecklistCardState();
}

class _ExperimentResourcesCard extends StatelessWidget {
  final bool desktop;
  const _ExperimentResourcesCard({
    required this.desktop,
    required this.resources,
    required this.onChanged,
    required this.enabled,
  });

  final List<ExperimentResource> resources;
  final ValueChanged<List<ExperimentResource>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '시약 및 장비',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            if (resources.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Lot 번호와 사용 장비를 기록하면 결과 차이를 추적하기 쉬워집니다.'),
              ),
            for (var index = 0; index < resources.length; index++)
              ListTile(
                key: ValueKey('experiment-resource-${resources[index].id}'),
                leading: Icon(
                  resources[index].type == ExperimentResourceType.reagent
                      ? Icons.science_outlined
                      : Icons.precision_manufacturing_outlined,
                ),
                title: Text(resources[index]
                    .name
                    .orPlaceholder('이름 미입력', desktop: desktop)),
                subtitle: Text(_resourceDetails(resources[index])),
                trailing: IconButton(
                  tooltip: '기록 삭제',
                  onPressed: enabled
                      ? () {
                          final updated = [...resources]..removeAt(index);
                          onChanged(updated);
                        }
                      : null,
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: enabled ? () => _addResource(context) : null,
                icon: const Icon(Icons.add),
                label: const Text('시약·장비 추가'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _resourceDetails(ExperimentResource resource) {
    final details = <String>[
      resource.type == ExperimentResourceType.reagent ? '시약' : '장비',
      if (resource.manufacturer.isNotEmpty) resource.manufacturer,
      if (resource.catalogOrModel.isNotEmpty)
        '${resource.type == ExperimentResourceType.reagent ? 'Cat.' : 'Model'} ${resource.catalogOrModel}',
      if (resource.lotOrSerial.isNotEmpty)
        '${resource.type == ExperimentResourceType.reagent ? 'Lot' : 'S/N'} ${resource.lotOrSerial}',
      if (resource.note.isNotEmpty) resource.note,
    ];
    return details.join(' · ');
  }

  Future<void> _addResource(BuildContext context) async {
    final resource = await showWorkspaceForm<ExperimentResource>(
      context,
      desktop: desktop,
      title: '시약·장비 기록',
      builder: (_) => _ResourceEditorDialog(desktop: desktop),
    );
    if (resource == null || !context.mounted) return;
    onChanged([...resources, resource]);
  }
}

class _ResourceEditorDialog extends StatefulWidget {
  final bool desktop;
  const _ResourceEditorDialog({required this.desktop});

  @override
  State<_ResourceEditorDialog> createState() => _ResourceEditorDialogState();
}

class _ResourceEditorDialogState extends State<_ResourceEditorDialog> {
  final _nameController = TextEditingController();
  final _nameFocus = FocusNode();
  final _manufacturerController = TextEditingController();
  final _catalogController = TextEditingController();
  final _lotController = TextEditingController();
  final _noteController = TextEditingController();
  ExperimentResourceType _type = ExperimentResourceType.reagent;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    _manufacturerController.dispose();
    _catalogController.dispose();
    _lotController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isReagent = _type == ExperimentResourceType.reagent;
    return WorkspaceForm(
      desktop: widget.desktop,
      title: '시약·장비 기록',
      isDirty: () =>
          !isReagent ||
          [
            _nameController,
            _manufacturerController,
            _catalogController,
            _lotController,
            _noteController,
          ].any((field) => field.text.isNotEmpty),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<ExperimentResourceType>(
            segments: const [
              ButtonSegment(
                value: ExperimentResourceType.reagent,
                label: Text('시약'),
                icon: Icon(Icons.science_outlined),
              ),
              ButtonSegment(
                value: ExperimentResourceType.equipment,
                label: Text('장비'),
                icon: Icon(Icons.precision_manufacturing_outlined),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (values) =>
                setState(() => _type = values.single),
          ),
          const SizedBox(height: 12),
          TextField(
            textInputAction: mobileNext,
            key: const ValueKey('resource-name-field'),
            controller: _nameController,
            focusNode: _nameFocus,
            autofocus: true,
            decoration: InputDecoration(
              labelText: isReagent ? '시약명' : '장비명',
              errorText: _errorText,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            textInputAction: mobileNext,
            controller: _manufacturerController,
            decoration: const InputDecoration(labelText: '제조사'),
          ),
          const SizedBox(height: 10),
          TextField(
            textInputAction: mobileNext,
            controller: _catalogController,
            decoration: InputDecoration(
              labelText: isReagent ? 'Catalog number' : 'Model',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            textInputAction: mobileNext,
            key: const ValueKey('resource-lot-field'),
            controller: _lotController,
            decoration: InputDecoration(
              labelText: isReagent ? 'Lot number' : 'Serial number',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            textInputAction: mobileDone,
            controller: _noteController,
            onSubmitted: isNativeMobile ? (_) => _save() : null,
            decoration: const InputDecoration(labelText: '메모'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('취소'),
        ),
        FilledButton(onPressed: _save, child: const Text('추가')),
      ],
    );
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = '이름을 입력해주세요.');
      if (isNativeMobile) _nameFocus.requestFocus();
      return;
    }
    Navigator.of(context).pop(
      ExperimentResource(
        id: 'resource-${DateTime.now().microsecondsSinceEpoch}',
        type: _type,
        name: name,
        manufacturer: _manufacturerController.text.trim(),
        catalogOrModel: _catalogController.text.trim(),
        lotOrSerial: _lotController.text.trim(),
        note: _noteController.text.trim(),
      ),
    );
  }
}

class _ExperimentChecklistCardState extends State<_ExperimentChecklistCard> {
  Widget _taskSaveHints() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          const _SaveScope('즉시 저장', '시작·완료 시각, 단계별 관찰 메모'),
          const _SaveScope('노트 저장 필요', '단계 구성·예정 시간 변경'),
          Text(
              widget.canScheduleReminders
                  ? '시간·알림 설정은 해당 단계 시작·완료 시에도 저장됩니다.'
                  : '계정 실험은 종료 알림을 지원하지 않습니다.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(fontSize: 13)),
        ],
      );

  Timer? _ticker;
  bool get _executionEnabled => widget.enabled && widget.canRecord;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _ExperimentChecklistCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _syncTicker() {
    final hasRunningTask = widget.tasks.any(
      (task) => task.startedAt != null && !task.isFinished,
    );
    if (hasRunningTask && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!hasRunningTask && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = widget.tasks;
    final completedCount = tasks.where((task) => task.isCompleted).length;
    final skippedCount = tasks.where((task) => task.isSkipped).length;
    if (widget.desktop) return _desktopTasks(completedCount, skippedCount);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('실행 체크리스트',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  WorkspaceFeedback(
                      change: (completedCount, skippedCount),
                      highlight: true,
                      duration: WorkspaceMotion.task,
                      child: Text(
                          '$completedCount/${tasks.length} 완료${skippedCount == 0 ? '' : ' · $skippedCount 생략'}',
                          style: Theme.of(context).textTheme.bodySmall)),
                ],
              ),
            ),
            if (!widget.readOnly)
              Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                  child: _taskSaveHints()),
            TextButton.icon(
                key: const ValueKey('edit-protocol-steps'),
                onPressed: widget.onManage,
                icon: const Icon(Icons.edit_note),
                label: const Text('단계 구성 편집')),
            if (widget.onManage == null)
              const Text('구성 편집은 저장 처리 후 또는 완료·보관 잠금을 해제한 뒤 가능합니다.'),
            if (widget.protocolDraftPending)
              const Text('단계 구성 변경이 아직 저장되지 않았습니다. 상단에서 저장한 뒤 실행해주세요.'),
            if (widget.lastFinishedTaskMessage case final message?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Semantics(liveRegion: true, child: Text(message)),
              ),
            ..._focusedTasks(),
            ExpansionTile(
              key: const PageStorageKey('all-experiment-tasks'),
              title: const Text('전체 단계 확인'),
              children: [
                for (var index = 0; index < tasks.length; index++)
                  _mobileTask(index),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.enabled ? () => _addTask(context) : null,
                icon: const Icon(Icons.add),
                label: const Text('단계 추가'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileTask(int index) {
    final task = widget.tasks[index];
    final running = task.startedAt != null && !task.isFinished;
    return ExpansionTile(
      key: PageStorageKey('experiment-task-${task.id}'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(task.title.orPlaceholder('단계명 미입력'),
          key: ValueKey('task-title-${task.id}'),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (task.isCompleted)
          Text(_completedLabel(task))
        else if (running)
          _runningLabel(task)!
        else
          Text(task.isSkipped ? '생략' : '대기'),
        if (task.observations.isNotEmpty)
          Text('관찰 메모 ${task.observations.length}건'),
      ]),
      children: [
        _deadlineLabel(task),
        _executionMetadataLabel(task),
        widget.recordStatus(task),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (!task.isFinished)
            FilledButton.tonalIcon(
              key: ValueKey('experiment-task-timer-${task.id}'),
              onPressed: _executionEnabled ? () => _toggleTimer(index) : null,
              icon: Icon(running ? Icons.check : Icons.play_arrow),
              label: Text(running ? '완료하고 저장' : '시작하고 저장'),
            ),
          if (!task.isSkipped && !running)
            TextButton(
              key: ValueKey(task.isCompleted
                  ? 'task-reopen-${task.id}'
                  : 'task-complete-without-start-${task.id}'),
              onPressed: _executionEnabled
                  ? () => _setCompleted(index, !task.isCompleted)
                  : null,
              child: Text(task.isCompleted ? '완료 해제' : '시작 시각 없이 완료'),
            ),
        ]),
        _executionActions(index, 'task'),
        TextButton(
            key: ValueKey('task-time-${task.id}'),
            onPressed: widget.enabled ? () => _configureTimer(index) : null,
            child: const Text('예정 시간 설정')),
      ],
    );
  }

  List<Widget> _focusedTasks() {
    final running = [
      for (var i = 0; i < widget.tasks.length; i++)
        if (widget.tasks[i].startedAt != null && !widget.tasks[i].isFinished) i
    ];
    final next = widget.tasks.indexWhere((task) => !task.isFinished);
    final target =
        widget.tasks.indexWhere((task) => task.id == widget.focusTaskId);
    final regular = running.isEmpty ? (next < 0 ? <int>[] : [next]) : running;
    final focused = [
      if (target >= 0) target,
      ...regular.where((index) => index != target)
    ];
    if (focused.isEmpty) {
      return [
        Padding(
            padding: const EdgeInsets.all(8),
            child: Text(widget.tasks.isEmpty
                ? '등록된 단계가 없습니다.'
                : widget.tasks.any((task) => task.isSkipped)
                    ? '모든 단계의 실행 또는 생략 기록이 있습니다. 결과를 확인하세요.'
                    : '모든 단계가 완료되었습니다. 결과를 확인하세요.'))
      ];
    }
    return [
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
              target >= 0
                  ? widget.focusLabel
                  : running.isEmpty
                      ? '다음 단계'
                      : '진행 중 ${running.length}개 단계',
              style: Theme.of(context).textTheme.titleMedium)),
      for (final index in focused)
        Container(
            key: index == target
                ? ValueKey('reminder-target-task-${widget.tasks[index].id}')
                : null,
            margin: const EdgeInsets.all(8),
            padding:
                index == target ? const EdgeInsets.all(12) : EdgeInsets.zero,
            decoration: index == target
                ? BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12))
                : null,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.tasks[index].title.orPlaceholder('단계명 미입력'),
                      style: Theme.of(context).textTheme.titleLarge),
                  if (widget.tasks[index].isCompleted)
                    Text(_completedLabel(widget.tasks[index])),
                  _deadlineLabel(widget.tasks[index]),
                  _executionMetadataLabel(widget.tasks[index]),
                  widget.recordStatus(widget.tasks[index]),
                  if (!widget.tasks[index].isFinished &&
                      widget.tasks[index].startedAt != null)
                    _runningLabel(widget.tasks[index])!,
                  if (!widget.tasks[index].isFinished) ...[
                    const SizedBox(height: 8),
                    FilledButton.icon(
                        key: ValueKey('focused-task-${widget.tasks[index].id}'),
                        onPressed: _executionEnabled
                            ? () => _toggleTimer(index)
                            : null,
                        icon: Icon(widget.tasks[index].startedAt == null
                            ? Icons.play_arrow
                            : Icons.check),
                        label: Text(widget.tasks[index].startedAt == null
                            ? '시작하고 저장'
                            : '완료하고 저장')),
                  ],
                  _executionActions(index, 'focused'),
                  TextButton(
                      key: ValueKey(
                          'focused-task-time-${widget.tasks[index].id}'),
                      onPressed:
                          widget.enabled ? () => _configureTimer(index) : null,
                      child: const Text('예정 시간 설정')),
                ])),
    ];
  }

  Widget _observationAction(int index, String prefix) {
    final task = widget.tasks[index];
    final count = task.observations.length;
    final label = count == 0 ? '관찰 메모' : '관찰 메모 $count건';
    final key = ValueKey('$prefix-observation-${task.id}');
    final canOpen = _executionEnabled || (count > 0 && widget.historyEnabled);
    Future<void> open() async {
      final entry = await showObservationEditor(context,
          target: task.title.orPlaceholder('단계명 미입력', desktop: widget.desktop),
          entries: task.observations,
          desktop: widget.desktop,
          readOnly: !_executionEnabled);
      if (!mounted || !_executionEnabled || entry == null) return;
      await widget.onRecord(task.copyWith(
          observations: List.unmodifiable([...task.observations, entry])));
    }

    if (widget.desktop) {
      return IconButton(
          key: key,
          tooltip: label,
          onPressed: canOpen ? open : null,
          icon: Badge.count(
              backgroundColor: observationMarkerColor,
              textColor: Colors.white,
              count: count,
              isLabelVisible: count > 0,
              child: const Icon(Icons.comment_outlined, size: 18)));
    }
    return TextButton.icon(
        key: key,
        onPressed: canOpen ? open : null,
        icon: const Icon(Icons.comment_outlined, size: 18),
        label: Text(label));
  }

  Widget _executionActions(int index, String prefix) {
    final task = widget.tasks[index];
    return Wrap(spacing: 8, children: [
      if (!widget.desktop) _observationAction(index, prefix),
      if (!task.isSkipped)
        TextButton(
            key: ValueKey('$prefix-actual-times-${task.id}'),
            onPressed:
                _executionEnabled ? () => _recordActualTimes(index) : null,
            child: const Text('실제 시각 입력')),
      if (!task.isFinished)
        TextButton(
            key: ValueKey('$prefix-skip-${task.id}'),
            onPressed: _executionEnabled
                ? () => _resetExecution(index, TaskExecutionAction.skip)
                : null,
            child: const Text('단계 생략')),
      if (task.isSkipped)
        TextButton(
            key: ValueKey('$prefix-unskip-${task.id}'),
            onPressed: _executionEnabled
                ? () => _resetExecution(index, TaskExecutionAction.unskip)
                : null,
            child: const Text('생략 해제')),
      if (task.startedAt != null && !task.isFinished)
        TextButton(
            key: ValueKey('$prefix-cancel-start-${task.id}'),
            onPressed: _executionEnabled
                ? () => _resetExecution(index, TaskExecutionAction.cancelStart)
                : null,
            child: const Text('시작 취소')),
      if (task.startedAt != null || task.isCompleted)
        TextButton(
            key: ValueKey('$prefix-restart-${task.id}'),
            onPressed: _executionEnabled
                ? () => _resetExecution(index, TaskExecutionAction.restart)
                : null,
            child: const Text('다시 시작')),
      if (task.executionHistory.isNotEmpty)
        TextButton(
            key: ValueKey('$prefix-history-${task.id}'),
            onPressed: !widget.historyEnabled
                ? null
                : () => _openNoteScreen<void>(context,
                    desktop: widget.desktop,
                    title: '단계 실행 이력',
                    builder: (_) => TaskExecutionHistoryScreen(
                        desktop: widget.desktop,
                        task: task,
                        recordStatus: widget.recordStatus(task))),
            child: Text('실행 이력 ${task.executionHistory.length}건')),
    ]);
  }

  Widget _executionMetadataLabel(ExperimentTask task) {
    final m = task.executionMetadata;
    final lines = [
      if (task.isSkipped)
        '생략 · ${m.skipReason}\n${_dateTimeLabel(m.skippedAt!)} 기록',
      if (m.startRecordedAt != null)
        '시작 시각 사후 입력 · ${_dateTimeLabel(m.startRecordedAt!)} 기록',
      if (m.completionRecordedAt != null)
        '완료 시각 사후 입력 · ${_dateTimeLabel(m.completionRecordedAt!)} 기록',
    ];
    return lines.isEmpty ? const SizedBox.shrink() : Text(lines.join('\n'));
  }

  Future<void> _recordActualTimes(int index) async {
    if (!_executionEnabled) return;
    final updated = await showWorkspaceForm<ExperimentTask>(context,
        desktop: widget.desktop,
        title: '실제 시각 사후 입력',
        barrierDismissible: false,
        builder: (_) => TaskActualTimesDialog(
            desktop: widget.desktop,
            task: widget.tasks[index],
            canScheduleReminder: widget.canScheduleReminders));
    if (!mounted || !_executionEnabled || updated == null) return;
    await widget.onRecord(updated);
  }

  Future<void> _resetExecution(int index, TaskExecutionAction action) async {
    if (!_executionEnabled) return;
    final task = widget.tasks[index];
    final reason = await showWorkspaceForm<String>(context,
        desktop: widget.desktop,
        title: '${action.label}하고 저장',
        barrierDismissible: false,
        builder: (_) => TaskExecutionDialog(
            desktop: widget.desktop,
            task: task,
            action: action,
            canScheduleReminder: widget.canScheduleReminders));
    if (!mounted || !_executionEnabled || reason == null) return;
    await widget.onRecord(task.resetExecution(action, reason, DateTime.now()));
  }

  Future<void> _configureTimer(int index) async {
    dismissMobileInput();
    final updated = await showDialog<ExperimentTask>(
        context: context,
        builder: (_) => TaskTimerSettings(
              task: widget.tasks[index],
              canScheduleReminder: widget.canScheduleReminders,
            ));
    if (updated == null || !mounted) return;
    final tasks = [...widget.tasks];
    tasks[index] = updated;
    widget.onChanged(tasks);
  }

  Widget _deadlineLabel(ExperimentTask task) {
    final minutes = task.plannedMinutes;
    if (minutes == null) return const Text('예정 시간 없음');
    final due = task.dueAt;
    final remaining = due?.difference(DateTime.now());
    final text = due == null || task.isCompleted
        ? '예정 $minutes분'
        : '${_dateTimeLabel(due.toLocal())} 예정 · ${remaining!.isNegative ? '${_durationLabel(-remaining)} 초과' : '${_durationLabel(remaining)} 남음'}';
    return Text(
        widget.canScheduleReminders
            ? '$text · ${task.reminderEnabled ? '알림 설정' : '알림 꺼짐'}'
            : text,
        style: TextStyle(
            color: !task.isFinished && (remaining?.isNegative ?? false)
                ? Theme.of(context).colorScheme.error
                : null));
  }

  Future<void> _addTask(BuildContext context) async {
    var draftTitle = '';
    final form = GlobalKey<FormState>();
    final title = await showWorkspaceForm<String>(
      context,
      desktop: widget.desktop,
      title: '실험 단계 추가',
      builder: (context) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.of(context).pop(draftTitle.trim());
          }
        }

        return WorkspaceForm(
          desktop: widget.desktop,
          title: '실험 단계 추가',
          isDirty: () => draftTitle.isNotEmpty,
          content: Form(
            key: form,
            child: TextFormField(
              key: const ValueKey('new-experiment-task-field'),
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '단계 이름',
                hintText: '예: 450 nm 흡광도 측정',
                errorMaxLines: 3,
              ),
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              validator: (value) => value == null || value.trim().isEmpty
                  ? '단계 이름을 입력해주세요.'
                  : null,
              onChanged: (value) => draftTitle = value,
              onEditingComplete: submit,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('취소'),
            ),
            FilledButton(onPressed: submit, child: const Text('추가')),
          ],
        );
      },
    );
    if (title == null || !context.mounted) return;
    widget.onChanged([
      ...widget.tasks,
      ExperimentTask(
        id: 'custom-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
      ),
    ]);
  }

  Future<void> _toggleTimer(int index) async {
    if (!_executionEnabled) return;
    final task = widget.tasks[index];
    if (task.isFinished) return;
    if (task.startedAt == null) {
      await widget.onRecord(task.copyWith(startedAt: DateTime.now()));
    } else {
      await _setCompleted(index, true);
    }
  }

  Future<void> _setCompleted(int index, bool completed) async {
    if (!_executionEnabled) return;
    final task = widget.tasks[index];
    if (task.isSkipped || task.isCompleted == completed) return;
    if (!completed || task.startedAt == null) {
      final title = completed ? '시작 시각 없이 완료할까요?' : '완료를 해제하고 저장할까요?';
      final confirmed = await showWorkspaceForm<bool>(
        context,
        desktop: widget.desktop,
        title: title,
        builder: (context) => WorkspaceForm(
          desktop: widget.desktop,
          title: title,
          content: Text(completed
              ? '“${task.title}” 단계의 완료 시각만 현재 시각으로 저장합니다. 시작 시각과 소요 시간은 기록하지 않습니다.'
              : '기존 완료 기록은 이력에 남기고 시작 시각은 유지합니다. 새로 실험하려면 다시 시작을 사용하세요.'
                  '${widget.canScheduleReminders ? ' 미래 예정 시각과 알림 설정이 있으면 다시 예약될 수 있습니다.' : ''}'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소')),
            FilledButton(
                key: ValueKey(completed
                    ? 'confirm-complete-without-start'
                    : 'confirm-reopen-task'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(completed ? '완료 시각만 저장' : '완료 해제하고 저장')),
          ],
        ),
      );
      if (confirmed != true || !mounted || !_executionEnabled) return;
    }
    await widget.onRecord(completed
        ? task.copyWith(
            isCompleted: true,
            completedAt: DateTime.now(),
            executionMetadata: TaskExecutionMetadata(
                startRecordedAt: task.executionMetadata.startRecordedAt))
        : task.resetExecution(
            TaskExecutionAction.reopen, '완료 해제', DateTime.now()));
  }

  Widget? _runningLabel(ExperimentTask task) {
    final startedAt = task.startedAt;
    if (startedAt == null) return null;
    return Text(
      '${_dateTimeLabel(startedAt)} 시작 · ${_durationLabel(DateTime.now().difference(startedAt))} 경과',
    );
  }
}

String _completedLabel(ExperimentTask task) {
  final completedAt = task.completedAt;
  final startedAt = task.startedAt;
  final completed =
      completedAt == null ? '완료 시각 미기록' : '${_dateTimeLabel(completedAt)} 완료';
  if (startedAt == null) return '$completed · 시작 시각 미기록';
  if (completedAt == null) {
    return '$completed · ${_dateTimeLabel(startedAt)} 시작';
  }
  return '${_dateTimeLabel(completedAt)} 완료 · ${_durationLabel(completedAt.difference(startedAt))}';
}

String _dateTimeLabel(DateTime timestamp) {
  final value = timestamp.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)} ${twoDigits(value.hour)}:${twoDigits(value.minute)}';
}

String _durationLabel(Duration duration) {
  final safeSeconds = duration.isNegative ? 0 : duration.inSeconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}'
      : '${twoDigits(minutes)}:${twoDigits(seconds)}';
}
