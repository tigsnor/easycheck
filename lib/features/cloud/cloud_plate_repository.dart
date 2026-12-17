import '../experiments/domain/experiment.dart';
import '../plates/data/plate_repository.dart';
import '../plates/domain/plate.dart';
import 'plate_cloud_client.dart';

/// One editor session for one account experiment. Its revision belongs to the
/// last confirmed server snapshot, even after a failed save.
class CloudPlateRepository
    implements PlateRepository, PlateAccess, PlateRecoveryScope {
  CloudPlateRepository({
    required PlateCloudClient client,
    required String experimentId,
    required String experimentTitle,
  })  : _client = client,
        _experimentId = experimentId,
        _experimentTitle = experimentTitle,
        _sessionGeneration = client.sessionGeneration;

  final PlateCloudClient _client;
  final String _experimentId;
  final String _experimentTitle;
  final int _sessionGeneration;
  bool _saving = false;
  Future<Plate>? _loading;
  int? _revision;
  Plate? _prepared;
  final _reviewRevisions = Expando<int>();
  bool _readOnly = false;
  bool _correcting = false;

  // The Plate RPC carries status and revision together. A correction can be
  // closed and reopened by another device, so an old correcting editor must
  // not replay across a revision change, even if the wells still match.
  @override
  String get recoveryFence => _correcting ? 'correction-$_revision' : 'active';

  @override
  bool get readOnly => _readOnly;

  /// Reviews must refer to the exact instance shown, even if an independent
  /// results summary refreshes this repository while the review is open.
  int? revisionOf(Plate plate) => _reviewRevisions[plate];

  /// Older deployments keep using the pilot editor until the migration is
  /// applied. A successful probe is reused for the editor's first read.
  Future<bool> prepare() async {
    try {
      _check(_experimentId);
      _prepared = await _read();
      return true;
    } on CloudPlateUnavailable {
      return false;
    }
  }

  @override
  Future<Plate> loadPlate(String experimentId) async {
    try {
      _check(experimentId);
      final prepared = _prepared;
      if (prepared != null) {
        _prepared = null;
        return prepared;
      }
      return await _read();
    } on CloudFailure catch (error) {
      throw PlateRepositoryFailure(error.message);
    }
  }

  // The results summary can still be loading when the editor opens. Both
  // views must see the same Plate and revision while the request is in flight.
  Future<Plate> _read() => _loading ??= _fetch();

  Future<Plate> _fetch() async {
    try {
      final snapshot = await _client.loadPlate(_experimentId);
      _checkSession();
      final plate = _decodePlate(snapshot);
      _revision = snapshot.revision;
      _reviewRevisions[plate] = snapshot.revision;
      _correcting = snapshot.status == ExperimentStatus.correcting;
      if (snapshot.status case final status?) {
        _readOnly = status == ExperimentStatus.completed ||
            status == ExperimentStatus.archived;
      }
      return plate;
    } finally {
      _loading = null;
    }
  }

  Plate _decodePlate(CloudPlateSnapshot snapshot) {
    try {
      final payload = snapshot.plate;
      final plate = payload == null
          ? Plate(
              id: _experimentId,
              experimentId: _experimentId,
              name: '$_experimentTitle 96-well Plate')
          : Plate.fromJson(payload);
      if (plate.experimentId != _experimentId ||
          plate.rowCount != 8 ||
          plate.columnCount != 12) {
        throw const FormatException('Invalid Plate identity.');
      }

      // Old app versions may update the projected measurement rows. Preserve
      // the rest of the full Plate payload when applying those server values.
      return plate.copyWith(
          wells: plate.wells.map((well) {
        final result = snapshot.results[well.label];
        if (result == null) {
          return well.resultValue == null
              ? well
              : well.copyWith(resultValue: null, resultUnit: null);
        }
        return well.copyWith(
          resultValue: result.value,
          resultUnit: (well.resultUnit ?? '') == result.unit
              ? well.resultUnit
              : result.unit,
        );
      }).toList());
    } on FormatException {
      throw const CloudFailure('서버 Plate 기록을 읽을 수 없습니다.');
    } on TypeError {
      throw const CloudFailure('서버 Plate 기록을 읽을 수 없습니다.');
    }
  }

  @override
  Future<void> savePlate(Plate plate) async {
    try {
      _check(plate.experimentId);
      if (readOnly) throw const PlateWriteConflict();
      if (_loading != null) {
        throw const CloudFailure('Plate를 불러온 뒤 다시 시도해 주세요.');
      }
      final expected = _revision;
      if (expected == null) {
        throw const CloudFailure('저장하기 전에 서버 Plate를 불러와 주세요.');
      }
      final longUnit = plate.wells
          .where((well) => (well.resultUnit?.runes.length ?? 0) > 64)
          .firstOrNull;
      if (longUnit != null) {
        throw CloudFailure('${longUnit.label} 결과 단위를 64자 이내로 입력해 주세요.');
      }
      await _save(plate, expected);
    } on CloudFailure catch (error) {
      if (error.conflict) throw const PlateWriteConflict();
      throw PlateRepositoryFailure(error.message);
    }
  }

  Future<void> _save(Plate plate, int expected) async {
    _saving = true;
    try {
      final saved =
          await _client.savePlate(_experimentId, expected, plate.toJson());
      _checkSession();
      _prepared = null;
      _revision = saved;
    } finally {
      _saving = false;
    }
  }

  void _check(String experimentId) {
    if (experimentId != _experimentId) {
      throw ArgumentError('The repository belongs to a different experiment.');
    }
    _checkSession();
    if (_saving) throw const CloudFailure('Plate 작업이 끝난 뒤 다시 시도해 주세요.');
  }

  void _checkSession() {
    if (!_client.signedIn || _sessionGeneration != _client.sessionGeneration) {
      throw const CloudFailure('로그인 세션이 변경되었습니다. 실험을 다시 열어 주세요.');
    }
  }

  @override
  Future<void> deletePlate(String experimentId) async {
    throw UnsupportedError('Cloud Plate deletion is unavailable.');
  }
}
