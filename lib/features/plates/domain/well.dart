import '../../../shared/models/observation.dart';
import 'assay_condition.dart';
import 'cell_condition.dart';
import '../../../shared/models/well_position.dart';
import 'well_role.dart';

const _unset = Object();

class Well {
  const Well({
    required this.position,
    this.groupId,
    this.cellCondition,
    this.assayCondition,
    this.role = WellRole.empty,
    this.concentrationValue,
    this.concentrationUnit,
    this.volumeValue,
    this.volumeUnit = 'µL',
    this.replicateIndex,
    this.observations = const [],
    this.note = '',
    this.resultTarget = false,
    this.resultValue,
    this.resultUnit,
    this.excluded = false,
  });

  factory Well.fromJson(Map<String, Object?> json) {
    return Well(
      position: WellPosition(
        rowIndex: json['rowIndex'] as int,
        columnIndex: json['columnIndex'] as int,
      ),
      groupId: json['groupId'] as String?,
      cellCondition: json['cellCondition'] == null
          ? null
          : CellCondition.fromJson(json['cellCondition']),
      assayCondition: json['assayCondition'] == null
          ? null
          : AssayCondition.fromJson(json['assayCondition']),
      role: WellRoleJson.fromName(json['role'] as String?),
      concentrationValue: (json['concentrationValue'] as num?)?.toDouble(),
      concentrationUnit: json['concentrationUnit'] as String?,
      volumeValue: (json['volumeValue'] as num?)?.toDouble(),
      volumeUnit: json['volumeUnit'] as String? ?? 'µL',
      replicateIndex: json['replicateIndex'] as int?,
      observations: Observation.readList(json['observations']),
      note: json['note'] as String? ?? '',
      resultTarget: json['resultTarget'] as bool? ?? false,
      resultValue: (json['resultValue'] as num?)?.toDouble(),
      resultUnit: json['resultUnit'] as String?,
      excluded: json['excluded'] as bool? ?? false,
    );
  }

  final WellPosition position;
  final String? groupId;
  final CellCondition? cellCondition;
  final AssayCondition? assayCondition;
  final WellRole role;
  final double? concentrationValue;
  final String? concentrationUnit;
  final double? volumeValue;
  final String volumeUnit;
  final int? replicateIndex;
  final List<Observation> observations;
  final String note;
  // A previously measured position can have no other design metadata.
  final bool resultTarget;
  final double? resultValue;
  final String? resultUnit;
  final bool excluded;

  bool get isUsed =>
      assayCondition != null ||
      cellCondition != null ||
      groupId != null ||
      role != WellRole.empty ||
      concentrationValue != null ||
      volumeValue != null ||
      resultTarget ||
      resultValue != null ||
      excluded ||
      replicateIndex != null;

  bool get hasMemo => observations.isNotEmpty || note.trim().isNotEmpty;

  bool get needsResult => isUsed && !excluded && resultValue == null;

  String get label => position.label;

  Map<String, Object?> toJson() {
    return {
      'rowIndex': position.rowIndex,
      'columnIndex': position.columnIndex,
      'groupId': groupId,
      'cellCondition': cellCondition?.toJson(),
      'assayCondition': assayCondition?.toJson(),
      'role': role.name,
      'concentrationValue': concentrationValue,
      'concentrationUnit': concentrationUnit,
      'volumeValue': volumeValue,
      'volumeUnit': volumeUnit,
      'replicateIndex': replicateIndex,
      if (observations.isNotEmpty)
        'observations': observations.map((o) => o.toJson()).toList(),
      'note': note,
      if (resultTarget) 'resultTarget': true,
      'resultValue': resultValue,
      'resultUnit': resultUnit,
      'excluded': excluded,
    };
  }

  Well copyWith({
    Object? groupId = _unset,
    Object? cellCondition = _unset,
    Object? assayCondition = _unset,
    WellRole? role,
    Object? concentrationValue = _unset,
    Object? concentrationUnit = _unset,
    Object? volumeValue = _unset,
    String? volumeUnit,
    Object? replicateIndex = _unset,
    List<Observation>? observations,
    String? note,
    bool? resultTarget,
    Object? resultValue = _unset,
    Object? resultUnit = _unset,
    bool? excluded,
  }) {
    return Well(
      position: position,
      groupId: identical(groupId, _unset) ? this.groupId : groupId as String?,
      cellCondition: identical(cellCondition, _unset)
          ? this.cellCondition
          : cellCondition as CellCondition?,
      assayCondition: identical(assayCondition, _unset)
          ? this.assayCondition
          : assayCondition as AssayCondition?,
      role: role ?? this.role,
      concentrationValue: identical(concentrationValue, _unset)
          ? this.concentrationValue
          : (concentrationValue as num?)?.toDouble(),
      concentrationUnit: identical(concentrationUnit, _unset)
          ? this.concentrationUnit
          : concentrationUnit as String?,
      volumeValue: identical(volumeValue, _unset)
          ? this.volumeValue
          : (volumeValue as num?)?.toDouble(),
      volumeUnit: volumeUnit ?? this.volumeUnit,
      replicateIndex: identical(replicateIndex, _unset)
          ? this.replicateIndex
          : replicateIndex as int?,
      observations: observations ?? this.observations,
      note: note ?? this.note,
      resultTarget: resultTarget ?? this.resultTarget,
      resultValue: identical(resultValue, _unset)
          ? this.resultValue
          : (resultValue as num?)?.toDouble(),
      resultUnit: identical(resultUnit, _unset)
          ? this.resultUnit
          : resultUnit as String?,
      excluded: excluded ?? this.excluded,
    );
  }
}
