import 'dart:convert';

import '../experiments/data/experiment_repository.dart';
import '../experiments/domain/experiment.dart';
import '../experiments/domain/protocol_presets.dart';
import 'plate_cloud_client.dart';

/// An editor keeps the version it read until a confirmed reload or save.
class CloudNoteRepository {
  CloudNoteRepository(
      {required PlateCloudClient client, required String experimentId})
      : _client = client,
        _experimentId = experimentId,
        _sessionGeneration = client.sessionGeneration;

  static const _editableStatuses = {
    ExperimentStatus.draft,
    ExperimentStatus.planned,
    ExperimentStatus.inProgress,
  };

  final PlateCloudClient _client;
  final String _experimentId;
  final int _sessionGeneration;
  bool _busy = false;
  int? _revision;
  Experiment? _saved;
  Map<String, Object?>? _raw;
  String? _createdAtUtc;
  bool _supportsLifecycle = false;
  bool get supportsLifecycle => _supportsLifecycle;

  /// A null here means the deployment still needs the note migration.
  Future<Experiment?> loadExperiment() async {
    try {
      return await _load();
    } on CloudNoteUnavailable {
      return null;
    }
  }

  Future<Experiment> reloadExperiment() async {
    try {
      return await _load();
    } on CloudFailure catch (error) {
      throw ExperimentRepositoryFailure(error.message);
    }
  }

  Future<Experiment> _load() async {
    _checkReady();
    _busy = true;
    try {
      final snapshot = await _client.loadNote(_experimentId);
      _checkSession();
      final experiment = _decodeExperiment(snapshot);
      _revision = snapshot.revision;
      _saved = experiment;
      _raw = snapshot.note;
      _createdAtUtc =
          snapshot.createdAtUtc ?? snapshot.createdAt.toUtc().toIso8601String();
      _supportsLifecycle = snapshot.status != null;
      return experiment;
    } finally {
      _busy = false;
    }
  }

  Experiment _decodeExperiment(CloudNoteSnapshot snapshot) {
    const failure = CloudFailure('서버 실험 노트 기록을 읽을 수 없습니다.');
    final payload = snapshot.note;
    if (payload == null) {
      if (snapshot.status != null &&
          snapshot.status != ExperimentStatus.draft) {
        throw failure;
      }
      const experimentType = 'Custom';
      return Experiment(
        id: _experimentId,
        title: snapshot.title,
        createdAt: snapshot.createdAt,
        updatedAt: snapshot.createdAt,
        experimentType: experimentType,
        tasks: ProtocolPresets.initialTasks(experimentType),
      );
    }
    try {
      // The local decoder tolerates missing legacy fields. The server receives
      // full snapshots and must not silently drop malformed entries.
      for (final name in ['tasks', 'resources', 'revisions']) {
        final items = payload[name];
        if (items is! List || items.any((item) => item is! Map)) throw failure;
      }
      final tags = payload['tags'];
      final attachments = payload['attachments'];
      if (tags is! List ||
          tags.any((tag) => tag is! String) ||
          attachments is! List ||
          attachments.isNotEmpty ||
          payload['notes'] is! String ||
          !ExperimentStatus.values
              .any((status) => status.name == payload['status'])) {
        throw failure;
      }
      final experiment = Experiment.fromJson(payload);
      if (experiment.id != _experimentId ||
          experiment.title != snapshot.title ||
          !experiment.createdAt.isAtSameMomentAs(snapshot.createdAt) ||
          (snapshot.status == null
              ? !_editableStatuses.contains(experiment.status)
              : snapshot.status != experiment.status) ||
          _editableStatuses.contains(experiment.status) !=
              (experiment.completedAt == null) ||
          experiment.revisions.any(
              (revision) => revision.before?.attachments.isNotEmpty == true)) {
        throw failure;
      }
      return experiment;
    } on FormatException {
      throw failure;
    } on TypeError {
      throw failure;
    }
  }

  Future<void> saveExperiment(Experiment experiment,
      {int? reviewedPlateRevision}) async {
    try {
      _checkReady();
      final expected = _revision;
      final previous = _saved;
      if (expected == null || previous == null) {
        throw const CloudFailure('저장하기 전에 서버 실험 노트를 불러와 주세요.');
      }
      if (experiment.id != _experimentId ||
          !experiment.createdAt.isAtSameMomentAs(previous.createdAt)) {
        throw const CloudFailure('실험의 식별 정보를 확인해 주세요.');
      }
      if (experiment.title.trim().isEmpty ||
          experiment.title.runes.length > 200) {
        throw const CloudFailure('실험 제목을 1~200자로 입력해 주세요.');
      }
      if (experiment.attachments.isNotEmpty ||
          experiment.revisions.any(
              (revision) => revision.before?.attachments.isNotEmpty == true)) {
        throw const CloudFailure('실험 노트의 파일 첨부는 아직 지원하지 않습니다.');
      }
      _validateTransition(previous, experiment, reviewedPlateRevision);
      final payload = _notePayload(previous, experiment);
      _busy = true;
      try {
        final revision = reviewedPlateRevision == null
            ? await _client.saveNote(_experimentId, expected, payload)
            : await _client.saveReviewedNote(
                _experimentId, expected, payload, reviewedPlateRevision);
        _checkSession();
        _revision = revision;
        _saved = experiment;
        _raw = payload;
      } finally {
        _busy = false;
      }
    } on CloudFailure catch (error) {
      if (error.conflict) throw const ExperimentWriteConflict();
      throw ExperimentRepositoryFailure(error.message);
    }
  }

  void _validateTransition(
      Experiment old, Experiment next, int? reviewedPlateRevision) {
    final from = old.status;
    final to = next.status;
    final completing = !old.isReadOnly && to == ExperimentStatus.completed;
    if (!supportsLifecycle && !_editableStatuses.contains(to)) {
      throw const CloudFailure('서버의 실험 완료·보관 설정이 필요합니다.');
    }
    if (completing != (reviewedPlateRevision != null) ||
        (reviewedPlateRevision != null && reviewedPlateRevision < 0)) {
      throw const CloudFailure('완료 전 Plate를 다시 점검해 주세요.');
    }
    if (_editableStatuses.contains(to) != (next.completedAt == null) ||
        old.completedAt != null &&
            next.completedAt?.isAtSameMomentAs(old.completedAt!) != true) {
      throw const CloudFailure('최초 실험 완료 시각을 확인해 주세요.');
    }
    const invalid = CloudFailure('실험 상태와 변경 이력을 확인해 주세요.');
    if (next.revisions.length < old.revisions.length) throw invalid;
    for (var i = 0; i < old.revisions.length; i++) {
      if (!identical(old.revisions[i], next.revisions[i]) &&
          jsonEncode(old.revisions[i].toJson()) !=
              jsonEncode(next.revisions[i].toJson())) {
        throw invalid;
      }
    }
    final additions = next.revisions.skip(old.revisions.length);
    for (final change in additions) {
      if (change.before != null && !_sameNote(old, change.before!)) {
        throw invalid;
      }
    }
    if (_editableStatuses.contains(from) && _editableStatuses.contains(to)) {
      return;
    }
    if (additions.isEmpty) throw invalid;
    final change = additions.last;
    if (change.id.trim().isEmpty ||
        change.protocolAfterTasks != null ||
        (old.completedAt == null) != (change.before == null)) {
      throw invalid;
    }
    if (old.isReadOnly) {
      // A locked note may only change state. Actual edits follow a separately
      // acknowledged transition into correction mode.
      final summary = switch ((from, to)) {
        (ExperimentStatus.completed, ExperimentStatus.correcting) =>
          '완료 후 정정 시작',
        (ExperimentStatus.completed, ExperimentStatus.archived) => '노트 보관',
        (ExperimentStatus.archived, ExperimentStatus.completed) => '보관 해제',
        _ => throw invalid,
      };
      if (additions.length != 1 ||
          change.summary != summary ||
          (to == ExperimentStatus.correcting && change.reason.trim().isEmpty) ||
          !_sameNote(
              old, next.copyWith(status: from, updatedAt: old.updatedAt))) {
        throw invalid;
      }
    } else if (completing) {
      final summary =
          from == ExperimentStatus.correcting ? '정정 후 재검토 완료' : '실험 완료';
      if (change.summary != summary || change.reason.trim().isEmpty) {
        throw invalid;
      }
    } else if (from != ExperimentStatus.correcting ||
        to != ExperimentStatus.correcting ||
        !(change.summary == '정정 내용 저장' ||
            change.summary.startsWith('정정 단계 기록 저장: ') ||
            change.summary.startsWith('정정 단계 관찰 메모 · '))) {
      throw invalid;
    }
  }

  bool _sameNote(Experiment a, Experiment b) =>
      jsonEncode(a.copyWith(revisions: []).toJson()) ==
      jsonEncode(b.copyWith(revisions: []).toJson());

  // Reuse acknowledged JSON for immutable records. In particular, round trips
  // through DateTime on the web would lose PostgreSQL microsecond precision.
  Map<String, Object?> _notePayload(Experiment old, Experiment next) {
    final raw = _raw;
    final before = raw == null
        ? {
            ...old.copyWith(revisions: []).toJson(),
            'createdAt': _createdAtUtc,
            'updatedAt': old.updatedAt.toUtc().toIso8601String()
          }
        : {...raw, 'revisions': <Object?>[]};
    final payload =
        old.isReadOnly ? {...before} : next.copyWith(revisions: []).toJson();
    payload['status'] = next.status.name;
    payload['createdAt'] = raw?['createdAt'] ?? _createdAtUtc;
    payload['updatedAt'] = next.updatedAt.toUtc().toIso8601String();
    payload['completedAt'] =
        raw?['completedAt'] ?? next.completedAt?.toUtc().toIso8601String();
    payload['revisions'] = [
      if (raw != null) ...raw['revisions'] as List,
      for (final revision in next.revisions.skip(old.revisions.length))
        {
          ...revision.toJson(),
          'changedAt': revision.changedAt.toUtc().toIso8601String(),
          if (revision.before != null) 'before': before,
        },
    ];
    return payload;
  }

  void _checkReady() {
    _checkSession();
    if (_busy) throw const CloudFailure('실험 노트 작업이 끝난 뒤 다시 시도해 주세요.');
  }

  void _checkSession() {
    if (!_client.signedIn || _sessionGeneration != _client.sessionGeneration) {
      throw const CloudFailure('로그인 세션이 변경되었습니다. 실험을 다시 열어 주세요.');
    }
  }
}
