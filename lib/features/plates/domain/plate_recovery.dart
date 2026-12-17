import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../shared/data/json_validation.dart';
import '../../../shared/models/observation.dart';
import '../../../shared/models/well_position.dart';
import 'plate.dart';
import 'plate_layout_validation.dart';
import 'well.dart';

/// The snapshots contain only changed annotations. A blank note on both
/// sides means the server's current note must be retained. Observations on
/// [mine] are additions, never a replacement for the server's list.
class PlateRecoveryItem {
  const PlateRecoveryItem._(this.before, this.mine, this.server, this.reason,
      {this.alreadySaved = false});

  final Well before;
  final Well mine;
  final Well? server;
  final String reason;
  final bool alreadySaved;
  bool get canApply => reason.isEmpty && !alreadySaved && server != null;
}

typedef _Edit = ({Well before, Well mine});

/// A local journal of well edits, not a restorable Plate snapshot. Import
/// metadata, correction history, closed rounds, group definitions and other
/// wells always come from the latest successful read. The caller must still
/// enforce read-only access, review measured changes and save by revision.
class PlateRecovery {
  PlateRecovery._(this.experimentId, this.plateId, this._rows, this._columns,
      this.roundNumber, this._startedAt, this._groups, this._edits);

  final String experimentId;
  final String plateId;
  final int _rows, _columns, roundNumber;
  final DateTime? _startedAt;
  final Map<String, String?> _groups;
  final List<_Edit> _edits;

  static const _invalid = FormatException('기기에 남은 Plate 입력을 확인할 수 없습니다.');

  static bool _valid(Plate plate) {
    if (plate.isHistorical ||
        plate.id.trim().isEmpty ||
        plate.experimentId.trim().isEmpty ||
        (plate.roundNumber == 1) != (plate.roundStartedAt == null) ||
        plate.rowCount > 8 ||
        plate.columnCount > 12) {
      return false;
    }
    try {
      validatePlateLayout(
          rowCount: plate.rowCount,
          columnCount: plate.columnCount,
          wells: plate.wells,
          groups: plate.groups);
      return true;
    } on FormatException {
      return false;
    }
  }

  // A group's identity alone is insufficient (it may have been edited).
  // Never put group notes or a copy of the entire group in local storage.
  static Map<String, String> _fingerprints(Plate plate) => {
        for (final group in plate.groups)
          group.id: sha256
              .convert(utf8.encode(jsonEncode(group.toJson()..remove('notes'))))
              .toString()
      };

  static PlateRecovery? capture(Plate before, Plate mine) {
    if (before.experimentId != mine.experimentId ||
        before.id != mine.id ||
        before.rowCount != mine.rowCount ||
        before.columnCount != mine.columnCount ||
        before.roundNumber != mine.roundNumber ||
        before.roundStartedAt != mine.roundStartedAt ||
        !_valid(before) ||
        !_valid(mine)) {
      return null;
    }
    final old = {for (final w in before.wells) w.position: w};
    final edits = <_Edit>[];
    for (final next in mine.wells) {
      final prior = old[next.position]!;
      if (identical(prior, next)) continue;
      // An undo/restore that would rewrite existing observation history is
      // not a field edit. Only newly appended entries can be replayed.
      final length = prior.observations.length;
      if (next.observations.length < length ||
          !_sameObservations(
              prior.observations, next.observations.take(length))) {
        continue;
      }
      final changedNote = prior.note != next.note;
      final a = prior.copyWith(
          note: changedNote ? prior.note : '', observations: const []);
      final b = next.copyWith(
          note: changedNote ? next.note : '',
          observations: List.unmodifiable(next.observations.skip(length)));
      if (!_sameWell(a, b)) edits.add((before: a, mine: b));
    }
    if (edits.isEmpty) return null;
    final source = _fingerprints(before);
    final target = _fingerprints(mine);
    // null marks structural group changes. Keep these edits available to
    // copy, without creating or rewriting any server-side group.
    final groups = {
      for (final id in _groupIds(edits))
        id: source[id] == target[id] ? source[id] : null,
    };
    return PlateRecovery._(
        before.experimentId,
        before.id,
        before.rowCount,
        before.columnCount,
        before.roundNumber,
        before.roundStartedAt,
        groups,
        edits);
  }

  static Set<String> _groupIds(List<_Edit> edits) => {
        for (final edit in edits)
          ...[edit.before.groupId, edit.mine.groupId].nonNulls
      };

  /// Keep the original comparison baseline for every unselected or blocked
  /// well. Rebasing it to the latest Plate could hide a concurrent change.
  PlateRecovery? remaining(Set<WellPosition> completed) {
    final edits = _edits
        .where((edit) => !completed.contains(edit.mine.position))
        .toList();
    if (edits.isEmpty) return null;
    if (edits.length == _edits.length) return this;
    return PlateRecovery._(
        experimentId,
        plateId,
        _rows,
        _columns,
        roundNumber,
        _startedAt,
        {for (final id in _groupIds(edits)) id: _groups[id]},
        edits);
  }

  static bool _sameObservations(
          Iterable<Observation> a, Iterable<Observation> b) =>
      jsonEncode(a.toList()) == jsonEncode(b.toList());

  static bool _sameWell(Well a, Well b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  Map<String, Object?> toJson() => {
        'version': 1,
        'experimentId': experimentId,
        'plateId': plateId,
        'rows': _rows,
        'columns': _columns,
        'round': roundNumber,
        'startedAt': _startedAt?.toUtc().toIso8601String(),
        'groups': Map.of(_groups),
        'edits': [
          for (final edit in _edits)
            {'before': _compact(edit.before), 'mine': _compact(edit.mine)},
        ],
      };

  static Map<String, Object?> _compact(Well well) =>
      well.toJson()..removeWhere((_, value) => value == null);

  factory PlateRecovery.fromJson(Map<String, Object?> json) {
    try {
      final experiment = json['experimentId'] as String;
      final id = json['plateId'] as String;
      final rows = json['rows'] as int;
      final columns = json['columns'] as int;
      final number = json['round'] as int;
      final timestamp = json['startedAt'] as String?;
      final start = timestamp == null ? null : DateTime.parse(timestamp);
      if (json['version'] != 1 ||
          experiment.trim().isEmpty ||
          id.trim().isEmpty ||
          rows < 1 ||
          rows > 8 ||
          columns < 1 ||
          columns > 12 ||
          number < 1 ||
          (number == 1) != (start == null) ||
          (start != null &&
              (!start.isUtc || start.toIso8601String() != timestamp))) {
        throw _invalid;
      }
      final items = jsonObjectList(json['edits'], 'edits', required: true);
      if (items.isEmpty || items.length > rows * columns) throw _invalid;
      final edits = <_Edit>[];
      final positions = <WellPosition>{};
      for (final item in items) {
        final a = _readWell(item['before'], rows, columns);
        final b = _readWell(item['mine'], rows, columns);
        if (a.position != b.position ||
            !positions.add(a.position) ||
            a.observations.isNotEmpty ||
            _sameWell(a, b)) {
          throw _invalid;
        }
        edits.add((before: a, mine: b));
      }
      final groups = Map<String, String?>.from(json['groups'] as Map);
      final ids = _groupIds(edits);
      if (groups.length != ids.length ||
          !ids.every(groups.containsKey) ||
          groups.values.nonNulls
              .any((hash) => !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))) {
        throw _invalid;
      }
      return PlateRecovery._(
          experiment, id, rows, columns, number, start, groups, edits);
    } on TypeError {
      throw _invalid;
    } on FormatException {
      throw _invalid;
    }
  }

  static Well _readWell(Object? value, int rows, int columns) {
    final data = value as Map<String, Object?>;
    final row = data['rowIndex'] as int;
    final column = data['columnIndex'] as int;
    if (row < 0 || row >= rows || column < 0 || column >= columns) {
      throw _invalid;
    }
    final well = Well.fromJson(data);
    final expected = _compact(well);
    // Well.fromJson also accepts legacy defaults. A journal never needs to
    // infer missing fields or silently turn an unknown role into 'empty'.
    if (data.length != expected.length ||
        data.containsValue(null) ||
        !expected.keys.every(data.containsKey) ||
        well.role.name != data['role'] ||
        well.groupId?.trim().isEmpty == true ||
        well.resultValue?.isFinite == false ||
        [well.concentrationValue, well.volumeValue]
            .nonNulls
            .any((n) => !n.isFinite || n < 0)) {
      throw _invalid;
    }
    return well;
  }

  List<PlateRecoveryItem> compare(Plate latest) {
    final samePlate = experimentId == latest.experimentId &&
        plateId == latest.id &&
        _rows == latest.rowCount &&
        _columns == latest.columnCount &&
        _valid(latest);
    final sameRound = roundNumber == latest.roundNumber &&
        _startedAt == latest.roundStartedAt;
    final groups = samePlate ? _fingerprints(latest) : const <String, String>{};
    final wells = {
      if (samePlate)
        for (final w in latest.wells) w.position: w
    };
    return _edits.map((edit) {
      final a = edit.before;
      final b = edit.mine;
      final server = wells[a.position];
      PlateRecoveryItem blocked(String reason) =>
          PlateRecoveryItem._(a, b, server, reason);
      if (server == null) return blocked('동일한 Plate의 현재 좌표를 확인할 수 없습니다.');
      if (!sameRound) return blocked('다른 회차의 입력입니다.');
      for (final id in [a.groupId, b.groupId].nonNulls) {
        if (_groups[id] == null || groups[id] != _groups[id]) {
          return blocked('실험군 정보가 다릅니다. 그룹 지정을 다시 확인해 주세요.');
        }
      }
      final changedNote = a.note != b.note;
      final current = server.copyWith(
          note: changedNote ? server.note : '', observations: const []);
      final additions = b.observations;
      if (additions.map((entry) => entry.recordedAt).toSet().length !=
          additions.length) {
        return blocked('같은 시각의 관찰 메모가 있습니다.');
      }
      final alreadyAdded = additions.every((entry) => server.observations.any(
          (saved) =>
              saved.recordedAt == entry.recordedAt &&
              saved.text == entry.text));
      if (_sameWell(current, b.copyWith(observations: const [])) &&
          alreadyAdded) {
        return PlateRecoveryItem._(a, b, server, '서버에 이미 반영됐습니다.',
            alreadySaved: true);
      }
      if (a.excluded != b.excluded || a.resultTarget != b.resultTarget) {
        return blocked('분석 제외 상태나 입력 대상은 직접 다시 지정해 주세요.');
      }
      if (!_sameWell(current, a)) return blocked('다른 기기에서 이 칸의 기록이 변경됐습니다.');
      if (additions.any((entry) => server.observations
          .any((saved) => saved.recordedAt == entry.recordedAt))) {
        return blocked('같은 시각의 관찰 메모가 있습니다.');
      }
      return PlateRecoveryItem._(a, b, server, '');
    }).toList();
  }

  /// Recheck every selection against the supplied Plate. A stale or unknown
  /// coordinate invalidates the entire action instead of saving a subset.
  Plate? applyTo(Plate latest, Set<WellPosition> selected) {
    if (selected.isEmpty) return null;
    final replacements = <WellPosition, Well>{};
    for (final item in compare(latest)) {
      final mine = item.mine;
      if (!selected.contains(mine.position)) continue;
      if (!item.canApply) return null;
      final server = item.server!;
      replacements[mine.position] = mine.copyWith(
          note: item.before.note == mine.note ? server.note : mine.note,
          observations: List.unmodifiable(
              [...server.observations, ...mine.observations]));
    }
    if (replacements.length != selected.length) return null;
    return latest.copyWith(wells: [
      for (final well in latest.wells) replacements[well.position] ?? well
    ]);
  }
}
