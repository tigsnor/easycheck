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

  static const _supportedStatuses = {
    ExperimentStatus.draft,
    ExperimentStatus.planned,
    ExperimentStatus.inProgress,
  };

  final PlateCloudClient _client;
  final String _experimentId;
  final int _sessionGeneration;
  bool _busy = false;
  int? _revision;
  DateTime? _createdAt;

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
      _createdAt = snapshot.createdAt;
      return experiment;
    } finally {
      _busy = false;
    }
  }

  Experiment _decodeExperiment(CloudNoteSnapshot snapshot) {
    final payload = snapshot.note;
    if (payload == null) {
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
    const failure = CloudFailure('서버 실험 노트 기록을 읽을 수 없습니다.');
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
          !_supportedStatuses
              .any((status) => status.name == payload['status'])) {
        throw failure;
      }
      final experiment = Experiment.fromJson(payload);
      if (experiment.id != _experimentId ||
          experiment.title != snapshot.title ||
          !experiment.createdAt.isAtSameMomentAs(snapshot.createdAt) ||
          experiment.completedAt != null) {
        throw failure;
      }
      return experiment;
    } on FormatException {
      throw failure;
    } on TypeError {
      throw failure;
    }
  }

  Future<void> saveExperiment(Experiment experiment) async {
    try {
      _checkReady();
      final expected = _revision;
      final createdAt = _createdAt;
      if (expected == null || createdAt == null) {
        throw const CloudFailure('저장하기 전에 서버 실험 노트를 불러와 주세요.');
      }
      if (experiment.id != _experimentId ||
          !experiment.createdAt.isAtSameMomentAs(createdAt)) {
        throw const CloudFailure('계정 실험의 식별 정보를 확인해 주세요.');
      }
      if (experiment.title.trim().isEmpty ||
          experiment.title.runes.length > 200) {
        throw const CloudFailure('실험 제목을 1~200자로 입력해 주세요.');
      }
      if (!_supportedStatuses.contains(experiment.status) ||
          experiment.completedAt != null) {
        throw const CloudFailure('계정 실험 노트의 완료·보관은 아직 지원하지 않습니다.');
      }
      if (experiment.attachments.isNotEmpty ||
          experiment.revisions.any(
              (revision) => revision.before?.attachments.isNotEmpty == true)) {
        throw const CloudFailure('계정 실험 노트의 파일 첨부는 아직 지원하지 않습니다.');
      }
      _busy = true;
      try {
        final revision = await _client.saveNote(
            _experimentId, expected, _notePayload(experiment));
        _checkSession();
        _revision = revision;
      } finally {
        _busy = false;
      }
    } on CloudFailure catch (error) {
      if (error.conflict) throw const ExperimentWriteConflict();
      throw ExperimentRepositoryFailure(error.message);
    }
  }

  // Task timestamps already use UTC in their domain codec. Explicitly include
  // the timezone for the note and audit snapshots sent between devices.
  Map<String, Object?> _notePayload(Experiment experiment) {
    final payload = experiment.toJson();
    payload['createdAt'] = experiment.createdAt.toUtc().toIso8601String();
    payload['updatedAt'] = experiment.updatedAt.toUtc().toIso8601String();
    payload['completedAt'] = experiment.completedAt?.toUtc().toIso8601String();
    payload['revisions'] = [
      for (final revision in experiment.revisions)
        {
          ...revision.toJson(),
          'changedAt': revision.changedAt.toUtc().toIso8601String(),
          if (revision.before case final before?)
            'before': _notePayload(before.copyWith(revisions: [])),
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
      throw const CloudFailure('로그인 세션이 변경되었습니다. 계정 실험을 다시 열어 주세요.');
    }
  }
}
