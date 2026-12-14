import '../../../../shared/data/json_validation.dart';
import '../../domain/plate_layout_validation.dart';
import '../../domain/plate.dart';
import '../../domain/well.dart';
import '../../domain/well_group.dart';

class PlateTemplate {
  const PlateTemplate({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.rowCount,
    required this.columnCount,
    required this.wells,
    required this.groups,
    this.notes = '',
  });

  factory PlateTemplate.fromPlate({
    required String id,
    required String name,
    required Plate plate,
    bool includeNotes = false,
    DateTime? createdAt,
  }) {
    final now = (createdAt ?? DateTime.now()).toUtc();
    return PlateTemplate(
      id: id,
      name: name.trim(),
      createdAt: now,
      updatedAt: now,
      rowCount: plate.rowCount,
      columnCount: plate.columnCount,
      wells: plate.wells
          .map((well) => _withoutResult(well, includeNotes: includeNotes))
          .toList(),
      groups: [
        for (final group in plate.groups)
          if (includeNotes || group.notes.isEmpty)
            group
          else
            WellGroup.fromJson({...group.toJson(), 'notes': ''}),
      ],
      notes: includeNotes ? plate.notes : '',
    );
  }

  factory PlateTemplate.fromJson(Map<String, Object?> json) {
    final template = PlateTemplate(
      id: json['id'] as String,
      name: json['name'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
      rowCount: json['rowCount'] as int? ?? 8,
      columnCount: json['columnCount'] as int? ?? 12,
      wells: jsonObjectList(json['wells'], 'wells', required: true)
          .map(Well.fromJson)
          .map(_withoutResult)
          .toList(),
      groups: jsonObjectList(json['groups'], 'groups')
          .map(WellGroup.fromJson)
          .toList(),
      notes: json['notes'] as String? ?? '',
    );
    validatePlateLayout(
        rowCount: template.rowCount,
        columnCount: template.columnCount,
        wells: template.wells,
        groups: template.groups);
    return template;
  }

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int rowCount;
  final int columnCount;
  final List<Well> wells;
  final List<WellGroup> groups;
  final String notes;

  bool get hasNotes =>
      notes.trim().isNotEmpty ||
      groups.any((group) => group.notes.trim().isNotEmpty) ||
      wells.any((well) => well.note.trim().isNotEmpty);

  Plate instantiate({
    required String plateId,
    required String experimentId,
    String plateName = '96-well Plate',
  }) {
    return Plate(
      id: plateId,
      experimentId: experimentId,
      name: plateName,
      rowCount: rowCount,
      columnCount: columnCount,
      wells: wells.map(_withoutResult).toList(),
      groups: [...groups],
      notes: notes,
    );
  }

  PlateTemplate copyWith({String? name, DateTime? updatedAt}) {
    return PlateTemplate(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowCount: rowCount,
      columnCount: columnCount,
      wells: wells,
      groups: groups,
      notes: notes,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'rowCount': rowCount,
      'columnCount': columnCount,
      'wells': wells.map((well) => _withoutResult(well).toJson()).toList(),
      'groups': groups.map((group) => group.toJson()).toList(),
      'notes': notes,
    };
  }

  static Well _withoutResult(Well well, {bool includeNotes = true}) {
    return well.copyWith(
        observations: const [],
        note: includeNotes ? well.note : '',
        resultTarget: false,
        resultValue: null,
        resultUnit: null,
        excluded: false);
  }
}
