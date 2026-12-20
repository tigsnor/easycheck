import 'dart:async';
import '../../../shared/presentation/display_text.dart';
import '../../../shared/presentation/mobile_input.dart';
import '../../../shared/presentation/workspace_motion.dart';
import '../data/deleted_experiment_repository.dart';
import 'dart:convert';
import '../../../shared/models/cell_number.dart';
import '../../../shared/presentation/scientific_cell_input.dart';
import '../../reminders/application/task_reminder_coordinator.dart';
import '../../reminders/data/task_reminder_service.dart';
import '../../reminders/domain/task_reminder_target.dart';
import 'package:flutter/foundation.dart';
import '../../attachments/domain/experiment_attachment.dart';
import '../../attachments/data/attachment_file_store.dart';
import '../../attachments/data/attachment_exchange_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/document_exchange_service.dart';
import '../../backup/application/backup_restore_service.dart';
import '../../backup/data/file_backup_recovery_service.dart';
import '../../backup/domain/easycheck_backup_service.dart';
import '../../plates/data/file_plate_repository.dart';
import '../../plates/data/plate_repository.dart';
import '../../plates/domain/plate.dart';
import '../../plates/presentation/plate_editor_screen.dart';
import '../../plates/templates/data/file_plate_template_repository.dart';
import '../../plates/templates/data/plate_template_repository.dart';
import '../../plates/templates/domain/default_plate_templates.dart';
import '../../plates/templates/domain/plate_template.dart';
import '../application/experiment_duplication_service.dart';
import '../data/file_experiment_repository.dart';
import '../data/experiment_repository.dart';
import '../domain/experiment.dart';
import '../domain/experiment_home_overview.dart';
import 'experiment_detail_screen.dart';

class ExperimentsHomeScreen extends StatefulWidget {
  const ExperimentsHomeScreen({
    ExperimentRepository? repository,
    PlateRepository? plateRepository,
    DocumentExchangeService? documentExchangeService,
    PlateTemplateRepository? plateTemplateRepository,
    this.deletedRepository = const FileDeletedExperimentRepository(),
    this.recoveryService,
    this.reminderService,
    this.attachmentFileStore,
    this.attachmentExchange = const PlatformAttachmentExchangeService(),
    this.now,
    this.legacyOnly = false,
    super.key,
  })  : repository = repository ?? const FileExperimentRepository(),
        plateRepository = plateRepository ?? const FilePlateRepository(),
        documentExchangeService =
            documentExchangeService ?? const PlatformDocumentExchangeService(),
        plateTemplateRepository =
            plateTemplateRepository ?? const FilePlateTemplateRepository();

  final DeletedExperimentRepository deletedRepository;
  final BackupRecoveryService? recoveryService;
  final TaskReminderService? reminderService;
  final AttachmentFileStore? attachmentFileStore;
  final AttachmentExchangeService attachmentExchange;
  final ExperimentRepository repository;
  final PlateRepository plateRepository;
  final DocumentExchangeService documentExchangeService;
  final PlateTemplateRepository plateTemplateRepository;
  final DateTime Function()? now;

  /// Existing on-device records remain accessible after switching to account storage.
  final bool legacyOnly;

  @override
  State<ExperimentsHomeScreen> createState() => _ExperimentsHomeScreenState();
}

class _ExperimentsHomeScreenState extends State<ExperimentsHomeScreen>
    with WidgetsBindingObserver {
  late final TaskReminderCoordinator _reminders;
  TaskReminderOpenSource? _reminderOpenSource;
  final List<TaskReminderTarget> _pendingReminderTargets = [];
  String? _activeReminderIdentity;
  bool _openingReminder = false;
  bool _homeDependenciesReady = false;
  bool _reminderFrameScheduled = false;
  bool _reminderTargetFailed = false;
  bool _reminderListenerFailed = false;
  bool _attachingReminderListener = false;
  String? _reminderNotice;

  static const _backupService = EasyCheckBackupService();

  final _searchController = TextEditingController();
  List<Experiment> _experiments = const [];
  String _query = '';
  ExperimentStatus? _statusFilter;
  String? _projectFilter;
  Timer? _deadlineTicker;
  bool _isForeground = true;
  bool _showAllDeadlines = false;
  bool _isLoading = true;
  Object? _loadError;
  bool _isBackupOpen = false;
  bool _isPreparingBackup = false;
  bool _isRestoring = false;
  bool _isDuplicating = false;
  bool _isDuplicateOpen = false;

  bool _isDeletingOrRecovering = false;
  String? _homeActionMessage;

  bool get _isDataBusy =>
      _isRestoring ||
      _isDuplicating ||
      _isPreparingBackup ||
      _isDeletingOrRecovering ||
      _homeActionMessage != null;
  DateTime get _now => widget.now?.call() ?? DateTime.now();
  bool get _hasFilters =>
      _query.isNotEmpty || _statusFilter != null || _projectFilter != null;

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _statusFilter = null;
      _projectFilter = null;
    });
  }

  void _syncHomeState() {
    if (_projectFilter != null &&
        !_experiments.any(
            (e) => ExperimentHomeOverview.projectOf(e) == _projectFilter)) {
      _projectFilter = null;
    }
    final timed = ExperimentHomeOverview.timedTasks(_experiments).isNotEmpty;
    if (timed && _isForeground && _deadlineTicker == null) {
      _deadlineTicker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } else if (!timed || !_isForeground) {
      _deadlineTicker?.cancel();
      _deadlineTicker = null;
    }
  }

  AttachmentFileStore get _attachmentStore =>
      widget.attachmentFileStore ??
      FileAttachmentFileStore(
          rootDirectory: widget.repository is FileExperimentRepository
              ? (widget.repository as FileExperimentRepository).rootDirectory
              : null);

  BackupRecoveryService? get _recoveryService {
    if (widget.recoveryService != null) return widget.recoveryService;
    final experiments = widget.repository;
    final plates = widget.plateRepository;
    final templates = widget.plateTemplateRepository;
    final attachments = _attachmentStore;
    if (experiments is FileExperimentRepository &&
        plates is FilePlateRepository &&
        templates is FilePlateTemplateRepository &&
        attachments is FileAttachmentFileStore &&
        experiments.rootDirectory == attachments.rootDirectory &&
        experiments.rootDirectory == plates.rootDirectory &&
        experiments.rootDirectory == templates.rootDirectory &&
        experiments.fileName == "experiments.json") {
      return FileBackupRecoveryService(
          rootDirectory: experiments.rootDirectory);
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _reminders = TaskReminderCoordinator(
        loadExperiments: widget.repository.loadExperiments,
        service: widget.reminderService ?? PlatformTaskReminderService());
    WidgetsBinding.instance.addObserver(this);
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim().toLowerCase());
    });
    final service = _reminders.service;
    if (service is TaskReminderOpenSource) {
      _reminderOpenSource = service as TaskReminderOpenSource;
      unawaited(_listenForReminderOpens());
    }
    _loadExperiments();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _homeDependenciesReady = true;
    // Subscribe to route visibility, including closing sheets/child editors.
    ModalRoute.of(context);
    _scheduleReminderOpen();
  }

  @override
  void dispose() {
    _deadlineTicker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _reminderOpenSource?.stopListeningForOpens();
    _reminders.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    _syncHomeState();
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      unawaited(_reminders.refresh());
      _scheduleReminderOpen();
    }
  }

  Future<void> _listenForReminderOpens() async {
    if (_attachingReminderListener) {
      return;
    }
    _attachingReminderListener = true;
    try {
      await _reminderOpenSource?.listenForOpens(_receiveReminderOpen);
      if (mounted) setState(() => _reminderListenerFailed = false);
    } on Object {
      if (mounted) setState(() => _reminderListenerFailed = true);
    } finally {
      _attachingReminderListener = false;
    }
  }

  void _receiveReminderOpen(String? payload) {
    if (!mounted) return;
    final target = TaskReminderTarget.parse(payload);
    if (target == null) {
      setState(
          () => _reminderNotice = '알림의 실험·단계 정보를 확인할 수 없습니다. 홈에서 노트를 선택하세요.');
      return;
    }
    if (target.identity == _activeReminderIdentity ||
        _pendingReminderTargets
            .any((item) => item.identity == target.identity)) {
      return;
    }
    setState(() {
      _pendingReminderTargets.add(target);
    });
    if (_homeDependenciesReady && ModalRoute.of(context)?.isCurrent != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('알림 이동이 대기 중입니다. 현재 화면을 마치고 홈으로 돌아오면 해당 단계를 엽니다.')));
    }
    _scheduleReminderOpen();
  }

  void _scheduleReminderOpen() {
    if (_reminderFrameScheduled ||
        !mounted ||
        _pendingReminderTargets.isEmpty) {
      return;
    }
    _reminderFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reminderFrameScheduled = false;
      if (mounted) unawaited(_openPendingReminder());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _canOpenReminder =>
      !_isLoading &&
      !_isDataBusy &&
      !_isBackupOpen &&
      !_isDuplicateOpen &&
      ModalRoute.of(context)?.isCurrent == true &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  Future<void> _openPendingReminder() async {
    if (_openingReminder ||
        _reminderTargetFailed ||
        _pendingReminderTargets.isEmpty ||
        !_canOpenReminder) {
      return;
    }
    _openingReminder = true;
    final target = _pendingReminderTargets.first;
    try {
      final records = await widget.repository.loadExperiments();
      if (!mounted ||
          !_canOpenReminder ||
          !_pendingReminderTargets.contains(target)) {
        return;
      }
      final experiment =
          records.where((item) => item.id == target.experimentId).firstOrNull;
      setState(() {
        _experiments = records;
        _syncHomeState();
        _loadError = null;
        _pendingReminderTargets.remove(target);
        _reminderNotice =
            experiment == null ? '알림의 실험이 삭제되었거나 현재 저장소에 없습니다.' : null;
      });
      if (experiment == null) {
        return;
      }
      _activeReminderIdentity = target.identity;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      await _openExperiment(experiment, reminderTarget: target);
    } on Object {
      if (mounted) setState(() => _reminderTargetFailed = true);
    } finally {
      _openingReminder = false;
      _activeReminderIdentity = null;
      if (mounted && !_reminderTargetFailed) _scheduleReminderOpen();
    }
  }

  List<Experiment> get _filteredExperiments =>
      ExperimentHomeOverview.filter(_experiments,
          query: _query, status: _statusFilter, project: _projectFilter);

  Widget _homeFilters() {
    final projects = _experiments
        .map(ExperimentHomeOverview.projectOf)
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final status = DropdownButtonFormField<String>(
        onTap: isNativeMobile ? dismissMobileInput : null,
        key: ValueKey('home-status-${_statusFilter?.name ?? 'all'}'),
        initialValue: _statusFilter?.name ?? 'all',
        isExpanded: true,
        decoration: const InputDecoration(labelText: '실험 상태'),
        items: [
          const DropdownMenuItem(value: 'all', child: Text('전체 상태')),
          for (final value in ExperimentStatus.values)
            DropdownMenuItem(
                value: value.name,
                child: Text(value.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (value) => setState(() {
              _statusFilter = value == null || value == 'all'
                  ? null
                  : ExperimentStatus.values.firstWhere((s) => s.name == value);
            }));
    final project = DropdownButtonFormField<String>(
        onTap: isNativeMobile ? dismissMobileInput : null,
        key: ValueKey('home-project-${_projectFilter ?? 'all'}'),
        initialValue:
            _projectFilter == null ? 'all' : 'project:$_projectFilter',
        isExpanded: true,
        decoration: const InputDecoration(labelText: '프로젝트'),
        items: [
          const DropdownMenuItem(value: 'all', child: Text('전체 프로젝트')),
          const DropdownMenuItem(value: 'project:', child: Text('프로젝트 미지정')),
          for (final value in projects)
            DropdownMenuItem(
                value: 'project:$value',
                child:
                    Text(value, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (value) => setState(() {
              _projectFilter = value == null || value == 'all'
                  ? null
                  : value.substring('project:'.length);
            }));
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 380 ||
          MediaQuery.textScalerOf(context).scale(14) > 18) {
        return Column(children: [status, const SizedBox(height: 12), project]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: status),
        const SizedBox(width: 12),
        Expanded(child: project)
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleReminderOpen();
    final experiments = _filteredExperiments;
    final create = widget.legacyOnly ? null : _showCreateExperimentSheet;
    final now = _now;
    final urgent = ExperimentHomeOverview.urgentTasks(experiments, now);

    final progressMessage = _homeActionMessage ??
        (_isRestoring
            ? '백업 복원 중…'
            : _isDuplicating
                ? '실험 설계 복제 중…'
                : _isPreparingBackup
                    ? '백업 준비 중…'
                    : null);
    return PopScope(
      canPop: !_isDataBusy,
      child: Stack(children: [
        AbsorbPointer(
            absorbing: _isDataBusy,
            child: Scaffold(
              appBar: AppBar(
                title: Text(widget.legacyOnly ? '이전 기기 기록' : 'PlateNote'),
                actions: [
                  IconButton(
                    tooltip: '최근 삭제한 작업',
                    onPressed: _showDeletedExperiments,
                    icon: const Icon(Icons.restore_from_trash_outlined),
                  ),
                  IconButton(
                    tooltip: '전체 데이터 백업 및 복원',
                    onPressed: _showBackupSheet,
                    icon: const Icon(Icons.settings_backup_restore),
                  ),
                  if (create != null)
                    IconButton(
                      tooltip: '새 실험',
                      onPressed: create,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                ],
              ),
              body: SafeArea(
                child: RefreshIndicator(
                  onRefresh: () => _loadExperiments(showLoading: false),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
                    children: [
                      if (widget.legacyOnly)
                        const Text('이전 기록과 변경 사항은 이 기기에만 저장되며 계정과 동기화되지 않습니다.')
                      else
                        Text(
                          '실험 노트',
                          style: Theme.of(
                            context,
                          )
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      const SizedBox(height: 12),
                      if (kIsWeb && !widget.legacyOnly)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                              '이 브라우저에 저장됩니다. 다른 기기로 옮기려면 전체 데이터 백업을 사용하세요.'),
                        ),
                      SearchBar(
                        key: const ValueKey('home-search'),
                        controller: _searchController,
                        hintText: '제목, 태그, 실험 유형 검색',
                        leading: const Icon(Icons.search),
                        trailing: [
                          if (_query.isNotEmpty)
                            IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: _searchController.clear,
                              icon: const Icon(Icons.close),
                            ),
                        ],
                      ),
                      if (_experiments.isNotEmpty || _hasFilters) ...[
                        const SizedBox(height: 12),
                        _homeFilters(),
                      ],
                      if (_hasFilters)
                        Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                                key: const ValueKey('reset-home-filters'),
                                onPressed: _resetFilters,
                                child: const Text('검색·필터 초기화'))),
                      const SizedBox(height: 12),
                      if (_reminderListenerFailed ||
                          _reminderTargetFailed ||
                          _reminderNotice != null)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(_reminderListenerFailed
                                          ? '알림 이동을 준비하지 못했습니다.'
                                          : _reminderTargetFailed
                                              ? '알림 대상 기록을 읽지 못했습니다. 기록을 복구하거나 다시 시도하세요.'
                                              : _reminderNotice!),
                                      Wrap(spacing: 8, children: [
                                        if (_reminderListenerFailed)
                                          TextButton(
                                              key: const ValueKey(
                                                  'retry-reminder-listener'),
                                              onPressed:
                                                  _attachingReminderListener
                                                      ? null
                                                      : _listenForReminderOpens,
                                              child: const Text('알림 이동 다시 준비')),
                                        if (_reminderTargetFailed)
                                          TextButton(
                                              key: const ValueKey(
                                                  'retry-reminder-target'),
                                              onPressed: () {
                                                setState(() =>
                                                    _reminderTargetFailed =
                                                        false);
                                                _scheduleReminderOpen();
                                              },
                                              child: const Text('알림 대상 다시 열기')),
                                        TextButton(
                                            key: const ValueKey(
                                                'dismiss-reminder-navigation'),
                                            onPressed: () => setState(() {
                                                  _pendingReminderTargets
                                                      .clear();
                                                  _reminderTargetFailed = false;
                                                  _reminderNotice = null;
                                                  _reminderListenerFailed =
                                                      false;
                                                }),
                                            child: const Text('닫기')),
                                      ]),
                                    ]))),
                      ListenableBuilder(
                          listenable: _reminders,
                          builder: (context, _) => _reminders.error == null
                              ? const SizedBox.shrink()
                              : Card(
                                  child: ListTile(
                                  title: const Text('종료 알림 동기화 필요'),
                                  subtitle: const Text(
                                      '저장된 실험 기록은 유지됩니다. 예약을 다시 확인하세요.'),
                                  trailing: IconButton(
                                      tooltip: '알림 다시 확인',
                                      onPressed: _reminders.busy
                                          ? null
                                          : () => _reminders.refresh(),
                                      icon: const Icon(Icons.refresh)),
                                ))),
                      if (urgent.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('확인할 단계 · ${urgent.length}개',
                            key: const ValueKey('home-urgent-heading'),
                            style: Theme.of(context).textTheme.titleMedium),
                        const Text('현재 검색·필터 기준 · 예정 종료까지 30분 이내 또는 시간 초과'),
                        for (final item
                            in _showAllDeadlines ? urgent : urgent.take(3))
                          _HomeDeadlineCard(
                              experiment: item.experiment,
                              task: item.task,
                              now: now,
                              onOpen: () => _openExperiment(item.experiment,
                                  initialTaskId: item.task.id)),
                        if (urgent.length > 3)
                          TextButton(
                              key: const ValueKey('toggle-home-deadlines'),
                              onPressed: () => setState(
                                  () => _showAllDeadlines = !_showAllDeadlines),
                              child: Text(_showAllDeadlines
                                  ? '3개만 보기'
                                  : '나머지 ${urgent.length - 3}개 단계 보기')),
                        const SizedBox(height: 12),
                      ],
                      if (create != null) _QuickActionsCard(onCreate: create),
                      const SizedBox(height: 18),
                      Text(
                        '최근 실험',
                        style: Theme.of(
                          context,
                        )
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      if (_isLoading)
                        const _LoadingExperimentCard()
                      else if (_loadError != null && _experiments.isEmpty)
                        _ExperimentLoadErrorCard(onRetry: _loadExperiments)
                      else if (_experiments.isEmpty)
                        _EmptyExperimentCard(
                          message: widget.legacyOnly
                              ? '이 기기에 저장된 이전 기록이 없습니다.'
                              : '아직 실험 노트가 없습니다.',
                          actionLabel: create == null ? null : '첫 실험 만들기',
                          onAction: create,
                        )
                      else if (experiments.isEmpty)
                        _EmptyExperimentCard(
                          message: '검색·필터에 맞는 실험이 없습니다.',
                          actionLabel: '검색·필터 초기화',
                          onAction: _resetFilters,
                        )
                      else
                        for (final experiment in experiments)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _ExperimentCard(
                              experiment: experiment,
                              onOpen: () => _openExperiment(experiment),
                              onOpenPlate: () => _openPlate(experiment),
                              onDuplicate: widget.legacyOnly
                                  ? null
                                  : () => _duplicateExperiment(experiment),
                              onDelete: () => _deleteExperiment(experiment),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              floatingActionButton: create == null
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: create,
                      icon: const Icon(Icons.note_add_outlined),
                      label: const Text('새 실험'),
                    ),
            )),
        if (progressMessage != null) ...[
          const Positioned.fill(
              child: ModalBarrier(dismissible: false, color: Colors.black54)),
          Center(
              child: SafeArea(
                  child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Semantics(
                    liveRegion: true,
                    child: Text(progressMessage,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis)),
              ]),
            ),
          ))),
        ],
      ]),
    );
  }

  Future<void> _loadExperiments({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final experiments = await widget.repository.loadExperiments();
      if (!mounted) return;
      setState(() {
        _experiments = experiments;
        _syncHomeState();
        _isLoading = false;
        _loadError = null;
      });
      await _reminders.refresh();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error;
      });
      if (_experiments.isNotEmpty) {
        _showError('새로고침하지 못했습니다. 잠시 후 다시 시도해주세요.');
      }
    }
  }

  Future<void> _openExperiment(Experiment experiment,
      {TaskReminderTarget? reminderTarget, String? initialTaskId}) async {
    dismissMobileInput();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExperimentDetailScreen(
          experiment: experiment,
          reminderTarget: reminderTarget,
          initialTaskId: initialTaskId,
          onChanged: _saveExperiment,
          reminders: _reminders,
          attachmentFileStore: _attachmentStore,
          attachmentExchange: widget.attachmentExchange,
          plateRepository: widget.plateRepository,
          plateTemplateRepository: widget.plateTemplateRepository,
          documentExchangeService: widget.documentExchangeService,
        ),
      ),
    );
  }

  void _openPlate(Experiment experiment) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlateEditorScreen(
          experimentId: experiment.id,
          experimentTitle: experiment.title,
          readOnly: experiment.isReadOnly,
          repository: widget.plateRepository,
          templateRepository: widget.plateTemplateRepository,
          documentExchangeService: widget.documentExchangeService,
        ),
      ),
    );
  }

  Future<void> _saveExperiment(Experiment experiment) async {
    final saved = experiment.copyWith(updatedAt: DateTime.now());
    if (saved.attachments.isNotEmpty) {
      final all = await widget.repository.loadExperiments();
      validateAttachmentBudget([
        for (final e in all)
          if (e.id != saved.id) ...e.attachments,
        ...saved.attachments,
      ]);
    }
    await widget.repository.saveExperiment(saved);
    if (!mounted) return;
    setState(() => _upsertLocalExperiment(saved));
    await _reminders.refresh();
  }

  Future<void> _duplicateExperiment(Experiment experiment) async {
    if (_isDataBusy || _isDuplicateOpen) return;
    _isDuplicateOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('실험 설계를 복제할까요?'),
          content: const Text('기본정보, 단계 제목, 자원 정보와 Plate 배치를 새 초안으로 복사합니다. '
              '측정 결과, 분석 제외, 첨부파일, 실험·Plate·well 메모, 타이머, 완료 기록과 변경 이력은 초기화합니다. '
              '원본 실험은 유지됩니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소')),
            FilledButton(
              key: const ValueKey('confirm-duplicate-experiment'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('설계 복제'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _isDuplicating = true);
      final copy = await ExperimentDuplicationService(
        experimentRepository: widget.repository,
        plateRepository: widget.plateRepository,
      ).duplicateDesign(experiment.id);
      if (!mounted) return;
      setState(() => _upsertLocalExperiment(copy));
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('실험 설계를 새 초안으로 복제했습니다.')));
    } on Object catch (error) {
      if (mounted) _showError('실험 설계를 복제하지 못했습니다: $error');
    } finally {
      _isDuplicateOpen = false;
      if (mounted) setState(() => _isDuplicating = false);
    }
  }

  void _finishDeletionOrRecovery() {
    if (!mounted) return;
    setState(() {
      _isDeletingOrRecovering = false;
      _homeActionMessage = null;
    });
  }

  Future<void> _deleteExperiment(Experiment experiment) async {
    if (_isDataBusy) return;
    setState(() => _isDeletingOrRecovering = true);
    try {
      await _deleteExperimentRecord(experiment);
    } finally {
      _finishDeletionOrRecovery();
    }
  }

  Future<void> _deleteExperimentRecord(Experiment experiment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('실험을 삭제할까요?'),
        content: Text(
          '“${_displayTitle(experiment)}” 실험 노트와 연결된 Plate·첨부 목록을 삭제합니다. 삭제 후 실행 취소하거나 홈의 ‘최근 삭제한 작업’에서 복구할 수 있습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-experiment-button'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    if (!mounted) return;
    setState(() => _homeActionMessage = '삭제 중 · ${_displayTitle(experiment)}');
    Plate? deletedPlate;
    try {
      deletedPlate = await widget.plateRepository.loadPlate(experiment.id);
      await widget.deletedRepository.save(DeletedExperiment(
          experiment: experiment,
          plate: deletedPlate,
          deletedAt: DateTime.now().toUtc()));
      await widget.repository.deleteExperiment(experiment.id);
      await widget.plateRepository.deletePlate(experiment.id);
    } on Object catch (error) {
      try {
        await widget.repository.saveExperiment(experiment);
        if (deletedPlate != null) {
          await widget.plateRepository.savePlate(deletedPlate);
        }
      } on Object {
        // The original failure is shown below. Backup/export will provide a
        // stronger recovery path in the next milestone.
      }
      if (mounted) {
        _showError('실험을 삭제하지 못했습니다: $error');
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _experiments =
          _experiments.where((item) => item.id != experiment.id).toList();
      _syncHomeState();
    });
    await _reminders.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
              '“${_displayTitle(experiment)}”을 삭제했습니다. 최근 삭제한 작업에서 복구할 수 있습니다.'),
          duration: const Duration(seconds: 8),
          persist: MediaQuery.accessibleNavigationOf(context),
          showCloseIcon: true,
          action: SnackBarAction(
            label: '실행 취소',
            onPressed: () => _restoreDeletedExperiment(
              experiment: experiment,
              plate: deletedPlate,
            ),
          ),
        ),
      );
  }

  Future<void> _showDeletedExperiments() async {
    if (_isDataBusy) return;
    setState(() {
      _isDeletingOrRecovering = true;
      _homeActionMessage = '최근 삭제한 작업 불러오는 중…';
    });
    try {
      final entries = await widget.deletedRepository.load();
      final existing =
          (await widget.repository.loadExperiments()).map((e) => e.id).toSet();
      final deleted = entries
          .where((e) => !existing.contains(e.experiment.id))
          .toList()
        ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
      if (!mounted) return;
      setState(() => _homeActionMessage = null);
      final selected =
          await Navigator.of(context).push<DeletedExperiment>(MaterialPageRoute(
              builder: (context) => Scaffold(
                    appBar: AppBar(title: const Text('최근 삭제한 작업')),
                    body: SafeArea(
                        child: deleted.isEmpty
                            ? const Center(child: Text('삭제한 작업이 없습니다.'))
                            : ListView(children: [
                                const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Text(
                                        '이 기기에 보관된 작업입니다. 앱을 다시 열어도 복구할 수 있습니다.')),
                                for (final entry in deleted)
                                  ListTile(
                                    title:
                                        Text(_displayTitle(entry.experiment)),
                                    subtitle: Text(
                                        '삭제: ${entry.deletedAt.toLocal().toString().split('.').first}'),
                                    trailing: TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, entry),
                                        child: const Text('복구')),
                                  ),
                              ])),
                  )));
      if (selected != null && mounted) {
        await _restoreDeletedRecord(
            experiment: selected.experiment, plate: selected.plate);
      }
    } on Object catch (error) {
      if (mounted) _showError('삭제한 작업을 불러오지 못했습니다: $error');
    } finally {
      _finishDeletionOrRecovery();
    }
  }

  Future<void> _restoreDeletedExperiment(
      {required Experiment experiment, required Plate? plate}) async {
    if (_isDataBusy) return;
    setState(() => _isDeletingOrRecovering = true);
    try {
      await _restoreDeletedRecord(experiment: experiment, plate: plate);
    } finally {
      _finishDeletionOrRecovery();
    }
  }

  Future<void> _restoreDeletedRecord(
      {required Experiment experiment, required Plate? plate}) async {
    setState(() => _homeActionMessage = '복구 중 · ${_displayTitle(experiment)}');
    try {
      final existing = await widget.repository.loadExperiments();
      if (existing.any((e) => e.id == experiment.id)) {
        if (mounted) _showError('이미 같은 작업이 있습니다. 기존 기록을 유지했습니다.');
        return;
      }
      validateAttachmentBudget([
        for (final record in existing) ...record.attachments,
        ...experiment.attachments,
      ]);
      // Publish the experiment only after its Plate is restored. Failed restores
      // retain the deletion snapshot so the user can retry from the menu.
      if (plate != null) await widget.plateRepository.savePlate(plate);
      await widget.repository.saveExperiment(experiment);
    } on Object catch (error) {
      if (mounted) _showError('복구하지 못했습니다. 최근 삭제한 작업에서 다시 시도해주세요: $error');
      return;
    }
    if (!mounted) return;
    setState(() => _upsertLocalExperiment(experiment));
    await _reminders.refresh();
    try {
      await widget.deletedRepository.remove(experiment.id);
    } on Object {
      // Already restored records are filtered out; never roll back live data
      // merely because cleanup failed.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('실험과 Plate 데이터를 복원했습니다.')));
  }

  Future<void> _showBackupSheet() async {
    if (_isBackupOpen || _isDataBusy) return;
    dismissMobileInput();
    _isBackupOpen = true;
    setState(() => _isPreparingBackup = true);
    try {
      String? exportText;
      String? exportError;
      try {
        final experiments = await widget.repository.loadExperiments();
        validateAttachmentBudget(
            experiments.expand((experiment) => experiment.attachments));
        final plates = <Plate>[];
        for (final experiment in experiments) {
          final plate = await widget.plateRepository.loadPlate(experiment.id);
          if (plate != null) plates.add(plate);
        }
        final templates = await widget.plateTemplateRepository.loadTemplates();
        final files = <String, AttachmentBlob>{};
        for (final e in experiments) {
          for (final attachment in e.attachments) {
            if (!files.containsKey(attachment.digest)) {
              files[attachment.digest] =
                  AttachmentBlob(await _attachmentStore.read(attachment));
            }
          }
        }
        final snapshot = EasyCheckBackup(
          schemaVersion: EasyCheckBackupService.currentSchemaVersion,
          exportedAt: DateTime.now(),
          experiments: experiments,
          plates: plates,
          templates: templates,
          attachmentFiles: files,
        );
        exportText =
            files.values.fold<int>(0, (n, file) => n + file.bytes.length) >
                    1024 * 1024
                ? await compute(_encodeBackup, snapshot)
                : _encodeBackup(snapshot);
      } on FormatException catch (error) {
        exportError = error.message;
      } on Object {
        // Export must not be a prerequisite for opening the restore controls.
      }
      if (!mounted) return;
      setState(() => _isPreparingBackup = false);
      final request = await showModalBottomSheet<_BackupRestoreRequest>(
        context: context,
        sheetAnimationStyle: WorkspaceMotion.sheet(context),
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _BackupRestoreSheet(
          exportText: exportText,
          exportError: exportError,
          service: _backupService,
          documentExchangeService: widget.documentExchangeService,
          allowRecovery: _recoveryService != null,
        ),
      );
      if (request != null && mounted) await _confirmAndRestoreBackup(request);
    } finally {
      _isBackupOpen = false;
      if (mounted) setState(() => _isPreparingBackup = false);
    }
  }

  Future<void> _confirmAndRestoreBackup(_BackupRestoreRequest request) async {
    final backup = request.backup;
    final templateMessage = backup.includesTemplates
        ? '템플릿 ${backup.templates.length}개'
        : '템플릿 미포함: 기존 템플릿 유지';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(request.replace ? '백업으로 전체 복구할까요?' : '백업을 복원할까요?'),
        content: Text(
          '복원된 미래 시각의 종료 알림은 현재 기기 권한에 따라 다시 예약됩니다. 지난 시각은 새로 알리지 않습니다.\n\n'
          '실험 ${backup.experiments.length}개 · Plate ${backup.plates.length}개 · 첨부 ${backup.attachmentCount}개 · $templateMessage\n\n'
          '${request.replace ? '현재 실험과 Plate 대신 백업 내용을 사용합니다. 백업에 없는 실험은 목록에서 사라집니다. 기존 파일은 별도로 보존하며 새 데이터 검증이 끝난 뒤 전환합니다.' : '같은 ID는 백업 내용으로 덮어쓰고 다른 데이터는 유지합니다. 저장 실패 시 복원 시작 전 상태로 되돌립니다.'}',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
            key: const ValueKey('confirm-restore-backup-button'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(request.replace ? '전체 복구' : '복원'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isRestoring = true);
    try {
      if (request.replace) {
        final recovery = _recoveryService;
        if (recovery == null) throw StateError('전체 복구를 지원하지 않는 저장소입니다.');
        await recovery.recover(backup);
      } else {
        await BackupRestoreService(
          experimentRepository: widget.repository,
          plateRepository: widget.plateRepository,
          templateRepository: widget.plateTemplateRepository,
          attachmentFileStore: _attachmentStore,
        ).restore(backup);
      }
      await _loadExperiments();
      if (_loadError != null) {
        if (mounted) _showError('복원은 완료했지만 목록을 다시 읽지 못했습니다. 다시 시도해주세요.');
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
          '실험 ${backup.experiments.length}개와 Plate ${backup.plates.length}개를 복원했습니다. $templateMessage',
        )));
      }
    } on Object catch (error) {
      await _reminders.refresh();
      if (mounted) _showError('백업을 복원하지 못했습니다: $error');
    } finally {
      if (mounted) setState(() => _isRestoring = false);
    }
  }

  Future<void> _showCreateExperimentSheet() async {
    if (_isDataBusy) return;
    setState(() => _homeActionMessage = '템플릿 불러오는 중…');
    final List<PlateTemplate> templates;
    try {
      templates = DefaultPlateTemplates.mergeWithSaved(
        await widget.plateTemplateRepository.loadTemplates(),
      );
    } on Object catch (error) {
      if (mounted) {
        _showError('Plate 템플릿을 불러오지 못했습니다: $error');
      }
      return;
    } finally {
      if (mounted) setState(() => _homeActionMessage = null);
    }
    if (!mounted) return;

    dismissMobileInput();
    var retryCleanup = false;
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _CreateExperimentSheet(
        templates: templates,
        onDiscard: (id) async =>
            !retryCleanup || await _cleanupCreatedExperiment(id)
                ? null
                : '저장된 일부 내용을 정리하지 못해 닫지 않았습니다. 다시 생성하거나 닫기를 재시도해주세요.',
        onSave: (draft) async {
          final error =
              await _createExperiment(draft, cleanupFirst: retryCleanup);
          retryCleanup = error != null;
          return error;
        },
      ),
    );
  }

  Future<String?> _createExperiment(_CreateExperimentDraft draft,
      {required bool cleanupFirst}) async {
    final experiment = draft.experiment.copyWith(updatedAt: DateTime.now());
    try {
      // Reconcile any partial prior attempt before reusing this draft's ID,
      // including a template that the user removed after the failed attempt.
      if (cleanupFirst && !await _cleanupCreatedExperiment(experiment.id)) {
        return '실험을 생성하지 못했습니다. 이전 저장 내용을 정리하지 못했습니다. 다시 시도해주세요.';
      }
      await widget.repository.saveExperiment(experiment);
      final template = draft.template;
      if (template != null) {
        await widget.plateRepository.savePlate(
          template.instantiate(
            plateId: 'plate-${experiment.id}',
            experimentId: experiment.id,
          ),
        );
      }
    } on Object {
      final cleanupFailed = !await _cleanupCreatedExperiment(experiment.id);
      return cleanupFailed
          ? '실험을 생성하지 못했습니다. 일부 저장 내용의 정리도 실패했습니다. 입력을 유지했으니 다시 생성해 정리와 저장을 재시도해주세요.'
          : '실험을 생성하지 못했습니다. 입력을 유지했습니다. 다시 시도해주세요.';
    }

    if (!mounted) return null;
    setState(() => _upsertLocalExperiment(experiment));
    final message = draft.template == null
        ? '새 실험을 생성했습니다.'
        : '새 실험에 “${draft.template!.name}” 템플릿을 적용했습니다.';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    return null;
  }

  Future<bool> _cleanupCreatedExperiment(String id) async {
    var success = true;
    // Attempt both rollbacks even if the first one fails.
    try {
      await widget.plateRepository.deletePlate(id);
    } on Object {
      success = false;
    }
    try {
      await widget.repository.deleteExperiment(id);
    } on Object {
      success = false;
    }
    return success;
  }

  void _upsertLocalExperiment(Experiment experiment) {
    final experiments = [..._experiments];
    final index = experiments.indexWhere((item) => item.id == experiment.id);

    if (index == -1) {
      experiments.insert(0, experiment);
    } else {
      experiments[index] = experiment;
    }

    experiments.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _experiments = experiments;
    _syncHomeState();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _BackupRestoreRequest {
  const _BackupRestoreRequest(this.backup, {required this.replace});
  final EasyCheckBackup backup;
  final bool replace;
}

class _BackupRestoreSheet extends StatefulWidget {
  const _BackupRestoreSheet({
    required this.exportText,
    required this.exportError,
    required this.allowRecovery,
    required this.service,
    required this.documentExchangeService,
  });

  final String? exportText;
  final String? exportError;
  final bool allowRecovery;
  final EasyCheckBackupService service;
  final DocumentExchangeService documentExchangeService;

  @override
  State<_BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends State<_BackupRestoreSheet> {
  final _restoreController = TextEditingController();
  EasyCheckBackup? _preview;
  bool _replace = false;
  String? _error;
  bool _reading = false;
  String? _pickedName;

  @override
  void initState() {
    super.initState();
    _restoreController.addListener(_validateRestoreText);
  }

  @override
  void dispose() {
    _restoreController
      ..removeListener(_validateRestoreText)
      ..dispose();
    super.dispose();
  }

  void _validateRestoreText() {
    final text = _restoreController.text;
    _pickedName = null;
    if (text.trim().isEmpty) {
      setState(() {
        _preview = null;
        _error = null;
      });
      return;
    }
    try {
      if (text.length > 1024 * 1024) {
        throw const FormatException('큰 백업은 붙여넣기 대신 백업 파일 선택을 사용해주세요.');
      }
      final backup = widget.service.decode(text);
      setState(() {
        _preview = backup;
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() {
        _preview = null;
        _error = error.message;
      });
    }
  }

  Future<void> _copyBackup() async {
    await Clipboard.setData(ClipboardData(text: widget.exportText!));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('전체 백업 JSON을 복사했습니다.')));
  }

  Future<void> _pasteBackup() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data?.text == null) {
      return;
    }
    _restoreController.text = data!.text!;
  }

  Future<void> _shareBackupFile(BuildContext shareContext) async {
    try {
      final status = await widget.documentExchangeService.shareTextDocument(
        content: widget.exportText!,
        fileName: _backupFileName(DateTime.now()),
        mimeType: 'application/json',
        subject: 'PlateNote 전체 데이터 백업',
        sharePositionOrigin: _sharePositionOrigin(shareContext),
      );
      if (!mounted || status == DocumentShareStatus.dismissed) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == DocumentShareStatus.success
                ? '백업 파일을 공유했습니다.'
                : '이 기기에서는 파일 공유를 사용할 수 없습니다.',
          ),
        ),
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('백업 파일을 공유하지 못했습니다: $error')));
      }
    }
  }

  Future<void> _pickBackupFile() async {
    if (_reading) return;
    setState(() => _reading = true);
    try {
      final document = await widget.documentExchangeService.pickTextDocument(
        allowedExtensions: const ['json'],
        maxBytes: 80 * 1024 * 1024,
      );
      if (!mounted || document == null) {
        return;
      }
      final backup = document.content.length > 1024 * 1024
          ? await compute(_decodeBackup, document.content)
          : _decodeBackup(document.content);
      if (!mounted) return;
      _restoreController.clear();
      setState(() {
        _preview = backup;
        _error = null;
        _pickedName = document.name;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${document.name} 파일을 불러왔습니다.')));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('백업 파일을 읽지 못했습니다: $error')));
      }
      if (mounted) {
        setState(() {
          _preview = null;
          _error = '$error';
        });
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final preview = _preview;
    final form = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '전체 데이터 백업 · 복원',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text('실험 노트, 연결 Plate, 사용자 템플릿과 첨부 원본을 하나의 백업으로 보관합니다.'),
          const SizedBox(height: 18),
          Text(
            '백업 내보내기',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (widget.exportText == null)
            Text(
                widget.exportError ??
                    '데이터 또는 첨부 원본을 읽지 못해 백업을 만들 수 없습니다. 첨부 화면에서 누락·손상을 확인하거나 기존 백업으로 복원해주세요.',
                key: const ValueKey('backup-export-unavailable'))
          else ...[
            Container(
              constraints: const BoxConstraints(maxHeight: 130),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  '전체 백업을 파일로 저장할 수 있습니다.',
                  key: const ValueKey('backup-export-text'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.exportText!.length > 1024 * 1024
                        ? null
                        : _copyBackup,
                    icon: const Icon(Icons.copy_all_outlined),
                    label: const Text('JSON 복사'),
                  ),
                  Builder(
                    builder: (shareContext) => FilledButton.tonalIcon(
                      key: const ValueKey('share-backup-file-button'),
                      onPressed: () => _shareBackupFile(shareContext),
                      icon: const Icon(Icons.ios_share_outlined),
                      label: const Text('파일 공유'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (widget.exportText != null &&
              widget.exportText!.length > 1024 * 1024)
            const Text('큰 백업은 JSON 복사 대신 파일 공유를 사용해주세요.'),
          const Divider(height: 32),
          Text(
            '백업 복원',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(_replace
              ? '백업 내용을 사용하여 실험과 Plate를 전체 복구합니다. 기존 파일은 별도로 보존합니다.'
              : '기존 데이터는 유지하며 같은 ID만 백업 내용으로 덮어씁니다.'),
          if (widget.allowRecovery)
            SwitchListTile(
              key: const ValueKey('backup-replace-mode'),
              contentPadding: EdgeInsets.zero,
              title: const Text('손상된 데이터 전체 복구'),
              subtitle:
                  const Text('병합할 수 없을 때 선택하세요. 백업에 없는 실험은 현재 목록에서 제외됩니다.'),
              value: _replace,
              onChanged: (value) => setState(() => _replace = value),
            ),
          if (_reading) const LinearProgressIndicator(),
          if (_pickedName != null) Text('선택한 백업: $_pickedName'),
          if (preview != null)
            Text(preview.schemaVersion >= 4
                ? '첨부 ${preview.attachmentCount}개 · 원본 무결성 검사 완료'
                : '이전 버전 백업: 첨부 원본 미포함'),
          if (preview != null)
            Text(preview.includesTemplates
                ? '사용자 템플릿 ${preview.templates.length}개 포함'
                : '이전 버전 백업: 템플릿은 포함되지 않았으며 기존 템플릿을 유지합니다.'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('pick-backup-file-button'),
            onPressed: _reading ? null : _pickBackupFile,
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('백업 파일 선택'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('backup-restore-field'),
            enabled: !_reading,
            controller: _restoreController,
            minLines: 5,
            maxLines: 9,
            decoration: InputDecoration(
              labelText: '백업 JSON',
              alignLabelWithHint: true,
              errorText: _error,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: _reading ? null : _pasteBackup,
                icon: const Icon(Icons.content_paste),
                label: const Text('클립보드 붙여넣기'),
              ),
              const Spacer(),
              if (preview != null)
                Text(
                  '실험 ${preview.experiments.length} · Plate ${preview.plates.length}',
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('restore-backup-button'),
              onPressed: preview == null || _reading
                  ? null
                  : () => Navigator.of(context)
                      .pop(_BackupRestoreRequest(preview, replace: _replace)),
              icon: const Icon(Icons.restore),
              label: Text(_replace ? '백업으로 전체 복구' : '백업 병합 복원'),
            ),
          ),
        ],
      ),
    );
    return mobileFormScroll(form);
  }
}

class _QuickActionsCard extends StatelessWidget {
  const _QuickActionsCard({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '오늘 할 일',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.science_outlined, size: 18),
                  label: const Text('CCK-8 노트'),
                  onPressed: onCreate,
                ),
                ActionChip(
                  avatar: const Icon(Icons.grid_view_rounded, size: 18),
                  label: const Text('96-well plate'),
                  onPressed: onCreate,
                ),
                ActionChip(
                  avatar: const Icon(Icons.water_drop_outlined, size: 18),
                  label: const Text('2배 희석'),
                  onPressed: onCreate,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExperimentCard extends StatelessWidget {
  const _ExperimentCard({
    required this.experiment,
    required this.onOpen,
    required this.onOpenPlate,
    required this.onDuplicate,
    required this.onDelete,
  });

  final Experiment experiment;
  final VoidCallback onOpen;
  final VoidCallback onOpenPlate;
  final VoidCallback? onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _displayTitle(experiment),
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${experiment.experimentType} · ${experiment.status.label}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_ExperimentAction>(
                    onOpened: isNativeMobile ? dismissMobileInput : null,
                    onSelected: (action) {
                      switch (action) {
                        case _ExperimentAction.duplicate:
                          onDuplicate?.call();
                          break;
                        case _ExperimentAction.delete:
                          onDelete();
                          break;
                      }
                    },
                    itemBuilder: (context) => [
                      if (onDuplicate != null)
                        const PopupMenuItem(
                          value: _ExperimentAction.duplicate,
                          child: Text('설계 복제'),
                        ),
                      const PopupMenuItem(
                        value: _ExperimentAction.delete,
                        child: Text('삭제'),
                      ),
                    ],
                  ),
                ],
              ),
              if (experiment.notesWithoutCellCountLine.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  experiment.notesWithoutCellCountLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (experiment.cellCountLabel?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text(
                  '세포수 · ${experiment.cellCountLabel}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in experiment.tags)
                    Chip(
                      label: Text('#$tag'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onOpenPlate,
                  icon: const Icon(Icons.grid_on_rounded),
                  label: const Text('Plate 열기'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeDeadlineCard extends StatelessWidget {
  const _HomeDeadlineCard(
      {required this.experiment,
      required this.task,
      required this.now,
      required this.onOpen});
  final Experiment experiment;
  final ExperimentTask task;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final due = task.dueAt!;
    final remaining = due.difference(now);
    final overdue = remaining.isNegative;
    final minutes = (remaining.inMilliseconds.abs() / 60000).ceil();
    final timing = overdue
        ? '$minutes분 초과'
        : remaining == Duration.zero
            ? '예정 종료 시각'
            : '$minutes분 후 예정 종료';
    final local = due.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return Card(
      child: ListTile(
          key: ValueKey('home-deadline-${experiment.id}-${task.id}'),
          isThreeLine: true,
          leading: Icon(
              overdue ? Icons.timer_off_outlined : Icons.timer_outlined,
              color: overdue ? Theme.of(context).colorScheme.error : null),
          title: Text('${task.title.orPlaceholder('단계명 미입력')} · $timing'),
          subtitle: Text(
              '${_displayTitle(experiment)}\n예정 종료 ${local.month}/${local.day} ${two(local.hour)}:${two(local.minute)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpen),
    );
  }
}

class _LoadingExperimentCard extends StatelessWidget {
  const _LoadingExperimentCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _ExperimentLoadErrorCard extends StatelessWidget {
  const _ExperimentLoadErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('experiment-load-error'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 42,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              '실험 노트를 불러오지 못했습니다.',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              '저장된 데이터는 그대로 유지됩니다. 잠시 후 다시 시도해주세요.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('retry-experiment-load'),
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

class _EmptyExperimentCard extends StatelessWidget {
  const _EmptyExperimentCard({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 42,
              color: Colors.grey.shade500,
            ),
            const SizedBox(height: 12),
            Text(message),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.note_add_outlined),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CreateExperimentDraft {
  const _CreateExperimentDraft({required this.experiment, this.template});

  final Experiment experiment;
  final PlateTemplate? template;
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, this.onClose});

  final String title;
  final VoidCallback? onClose;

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
          tooltip: '닫기',
          onPressed: onClose ?? () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}

class _CreateExperimentSheet extends StatefulWidget {
  const _CreateExperimentSheet(
      {required this.templates, required this.onSave, required this.onDiscard});

  final List<PlateTemplate> templates;
  final Future<String?> Function(_CreateExperimentDraft) onSave;
  final Future<String?> Function(String) onDiscard;

  @override
  State<_CreateExperimentSheet> createState() => _CreateExperimentSheetState();
}

class _CreateExperimentSheetState extends State<_CreateExperimentSheet> {
  static const _uuid = Uuid();

  final _titleController = TextEditingController();
  final _titleFocusNode = FocusNode();
  final _projectFocus = FocusNode();
  final _titleField = GlobalKey();
  final _scrollController = ScrollController();
  bool _showTitleError = false;
  final _projectController = TextEditingController(text: 'Cell viability');
  final _notesController = TextEditingController();
  final _cellNameController = TextEditingController();
  final _cellCountController = TextEditingController();
  final _cellExponentController = TextEditingController();
  String _experimentType = 'CCK-8';
  String _cellCountUnit = 'ml';
  String? _templateId;

  final String _draftId = _uuid.v4();
  final DateTime _createdAt = DateTime.now();
  bool _saving = false;
  bool _confirming = false;
  bool _allowPop = false;
  String? _saveError;
  String? _cellError;
  final _cellField = GlobalKey();
  final _cellSection = ExpansibleController();
  final _cellFocus = FocusNode();
  late final String _initialFingerprint;
  String get _fingerprint => jsonEncode([
        _titleController.text,
        _projectController.text,
        _notesController.text,
        _cellNameController.text,
        _cellCountController.text,
        _cellExponentController.text,
        _experimentType,
        _cellCountUnit,
        _templateId,
      ]);

  @override
  void initState() {
    super.initState();
    // Capture before the user edits any controller.
    _initialFingerprint = _fingerprint;
  }

  Future<void> _pop() async {
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _close() async {
    if (_saving || _confirming) return;
    if (_saveError != null || _fingerprint != _initialFingerprint) {
      _confirming = true;
      dismissMobileInput();
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('작성 중인 새 실험을 버릴까요?'),
                content: Text(_saveError ?? '작성한 입력을 버리고 닫습니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('계속 작성')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('입력 버리고 닫기')),
                ],
              ));
      _confirming = false;
      if (!mounted || discard != true) return;
    }
    setState(() => _saving = true);
    final error = await widget.onDiscard(_draftId);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _saveError = error;
      });
      return;
    }
    await _pop();
  }

  @override
  void dispose() {
    _titleFocusNode.dispose();
    _projectFocus.dispose();
    _scrollController.dispose();
    _titleController.dispose();
    _projectController.dispose();
    _notesController.dispose();
    _cellFocus.dispose();
    _cellSection.dispose();
    _cellNameController.dispose();
    _cellCountController.dispose();
    _cellExponentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
        canPop: _allowPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: AbsorbPointer(
            absorbing: _saving,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: SingleChildScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SheetHeader(title: '새 실험 노트', onClose: _close),
                      const SizedBox(height: 14),
                      TextField(
                        key: _titleField,
                        scrollPadding: EdgeInsets.only(
                            top: MediaQuery.textScalerOf(context).scale(40),
                            bottom: 20,
                            left: 20,
                            right: 20),
                        controller: _titleController,
                        focusNode: _titleFocusNode,
                        autofocus: true,
                        onChanged: (_) {
                          if (_showTitleError) setState(() {});
                        },
                        textInputAction: TextInputAction.next,
                        onEditingComplete:
                            isNativeMobile ? _projectFocus.requestFocus : null,
                        decoration: InputDecoration(
                          labelText: '실험 제목',
                          helperText: '필수 입력',
                          errorText: _showTitleError &&
                                  _titleController.text.trim().isEmpty
                              ? '실험 제목을 입력해주세요.'
                              : null,
                          errorMaxLines: 2,
                          hintText: '예: Drug A CCK-8 2배 희석',
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        onTap: () =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        initialValue: _experimentType,
                        decoration: const InputDecoration(labelText: '실험 유형'),
                        items: const [
                          DropdownMenuItem(
                              value: 'CCK-8', child: Text('CCK-8')),
                          DropdownMenuItem(value: 'MTT', child: Text('MTT')),
                          DropdownMenuItem(
                              value: 'ELISA', child: Text('ELISA')),
                          DropdownMenuItem(
                            value: 'Dose-response',
                            child: Text('Dose-response'),
                          ),
                          DropdownMenuItem(
                              value: 'Custom', child: Text('Custom')),
                        ],
                        onChanged: (value) =>
                            setState(() => _experimentType = value ?? 'Custom'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _projectController,
                        focusNode: _projectFocus,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: '프로젝트'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _notesController,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: '메모',
                          hintText: '세포주, 처리 시간, 주의사항 등을 적어두세요.',
                        ),
                      ),
                      const SizedBox(height: 16),
                      ExpansionTile(
                        key: const ValueKey('create-cell-reference-section'),
                        controller: _cellSection,
                        maintainState: true,
                        tilePadding: EdgeInsets.zero,
                        title: const Text('노트 참고용 세포 정보 (선택)'),
                        subtitle:
                            const Text('실제 well별 세포 조건은 생성 후 Plate에서 입력합니다.'),
                        children: [
                          Container(
                              key: _cellField,
                              child: TextField(
                                focusNode: _cellFocus,
                                controller: _cellNameController,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  labelText: '세포 이름',
                                  hintText: '예: hek293',
                                  errorText: _cellError,
                                  errorMaxLines: 4,
                                ),
                              )),
                          const SizedBox(height: 12),
                          ScientificCellInput(
                            coefficientController: _cellCountController,
                            exponentController: _cellExponentController,
                            unit: switch (_cellCountUnit) {
                              'ml' => 'cells/mL',
                              'well' => 'cells/well',
                              'plate' => 'cells/plate',
                              _ => '기타 단위',
                            },
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            onTap: () =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            initialValue: _cellCountUnit,
                            decoration: const InputDecoration(labelText: '단위'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'ml', child: Text('cells/mL')),
                              DropdownMenuItem(
                                  value: 'well', child: Text('cells/well')),
                              DropdownMenuItem(
                                  value: 'plate', child: Text('cells/plate')),
                              DropdownMenuItem(value: 'etc', child: Text('기타')),
                            ],
                            onChanged: (value) =>
                                setState(() => _cellCountUnit = value ?? 'ml'),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '예: hek293: 1×10^6/ml\n노트 전체 참고용입니다. 여러 세포 종류·농도는 생성 후 Plate의 세포 조건에서 지정하세요.',
                            style: Theme.of(
                              context,
                            ).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        isExpanded: true,
                        key: const ValueKey('new-experiment-template-field'),
                        onTap: () =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        initialValue: _templateId,
                        decoration: const InputDecoration(
                          labelText: 'Plate 템플릿',
                          helperText: '기본은 빈 Plate입니다. 예시나 저장한 템플릿을 직접 선택하세요.',
                          helperMaxLines: 3,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('빈 Plate로 시작'),
                          ),
                          for (final template in widget.templates)
                            DropdownMenuItem<String?>(
                              value: template.id,
                              child:
                                  Text(template.name.orPlaceholder('이름 미입력')),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _templateId = value),
                      ),
                      const SizedBox(height: 18),
                      if (_saveError != null)
                        Text(_saveError!,
                            key:
                                const ValueKey('create-experiment-save-error')),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _createExperiment,
                          icon: const Icon(Icons.check),
                          label: Text(_saving ? '저장 중…' : '생성'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )));
  }

  Future<void> _createExperiment() async {
    if (_saving || _confirming) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _showTitleError = true);
      _titleFocusNode.requestFocus();
      // Scroll after the inline error has been laid out. The viewport excludes
      // the keyboard so both the field and its explanation remain visible.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _titleField.currentContext == null) return;
        Scrollable.ensureVisible(
          _titleField.currentContext!,
          alignment: .1,
          duration: WorkspaceMotion.duration(
              context, const Duration(milliseconds: 200)),
          curve: Curves.easeOut,
        );
      });
      return;
    }

    final cellCountLabel = _cellCountLabel();
    if (_cellError != null) {
      _cellSection.expand();
      _cellFocus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _cellField.currentContext != null) {
          Scrollable.ensureVisible(_cellField.currentContext!,
              alignment: .1,
              duration: WorkspaceMotion.duration(
                  context, const Duration(milliseconds: 200)));
        }
      });
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    PlateTemplate? selectedTemplate;
    for (final template in widget.templates) {
      if (template.id == _templateId) {
        selectedTemplate = template;
        break;
      }
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final draft = _CreateExperimentDraft(
      experiment: Experiment(
        id: _draftId,
        title: title,
        projectName: _projectController.text.trim().isEmpty
            ? null
            : _projectController.text.trim(),
        experimentType: _experimentType,
        status: ExperimentStatus.draft,
        createdAt: _createdAt,
        updatedAt: _createdAt,
        notes: _notesController.text.trim(),
        cellCountLabel: cellCountLabel,
        tags: [_experimentType.replaceAll('-', '')],
      ),
      template: selectedTemplate,
    );
    final error = await widget.onSave(draft);
    if (!mounted) return;
    if (error == null) {
      await _pop();
    } else {
      setState(() {
        _saving = false;
        _saveError = error;
      });
    }
  }

  String? _cellCountLabel() {
    final cellName = _cellNameController.text.trim();
    final cellCount = _cellCountController.text.trim();
    final exponent = _cellExponentController.text.trim();
    setState(() => _cellError = null);
    if (cellName.isEmpty && cellCount.isEmpty && exponent.isEmpty) {
      return null;
    }

    double? value;
    try {
      value = CellNumber.parse(cellCount, exponent);
    } on FormatException {
      setState(
          () => _cellError = '0 이상의 숫자와 정수 지수를 확인해주세요. 일반 숫자는 지수를 비워둘 수 있습니다.');
      return null;
    }
    if (cellName.isEmpty || value == null) {
      setState(() => _cellError = '세포 정보를 기록하려면 이름과 세포수를 입력해주세요.');
      return null;
    }
    final amount = exponent.isEmpty ? cellCount : '$cellCount×10^$exponent';
    return '$cellName: $amount/$_cellCountUnit';
  }
}

String _displayTitle(Experiment experiment) => experiment.title
    .orPlaceholder('제목 미입력 · #${experiment.id.split('-').first}');

enum _ExperimentAction { duplicate, delete }

extension _ExperimentStatusLabel on ExperimentStatus {
  String get label {
    switch (this) {
      case ExperimentStatus.draft:
        return '초안';
      case ExperimentStatus.planned:
        return '계획됨';
      case ExperimentStatus.inProgress:
        return '진행 중';
      case ExperimentStatus.completed:
        return '완료';
      case ExperimentStatus.archived:
        return '보관됨';
      case ExperimentStatus.correcting:
        return '정정 중 · 재검토 필요';
    }
  }
}

String _backupFileName(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return 'platenote-backup-${value.year}${twoDigits(value.month)}${twoDigits(value.day)}-${twoDigits(value.hour)}${twoDigits(value.minute)}.json';
}

Rect _sharePositionOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    return box.localToGlobal(Offset.zero) & box.size;
  }
  return const Rect.fromLTWH(0, 0, 1, 1);
}

String _encodeBackup(EasyCheckBackup backup) =>
    const EasyCheckBackupService().encode(
        experiments: backup.experiments,
        plates: backup.plates,
        templates: backup.templates,
        attachmentFiles: backup.attachmentFiles,
        exportedAt: backup.exportedAt);
EasyCheckBackup _decodeBackup(String source) =>
    const EasyCheckBackupService().decode(source);
