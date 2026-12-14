import 'cell_condition.dart';
import 'assay_condition.dart';
import 'plate_analysis_reference.dart';
import 'plate_exclusion_event.dart';
import '../../../shared/data/json_validation.dart';
import 'plate_layout_validation.dart';
import '../../../shared/models/well_position.dart';
import 'well.dart';
import 'well_group.dart';

class PlateResultImportRecord {
  const PlateResultImportRecord({
    required this.id,
    required this.sourceName,
    required this.importedAt,
    required this.valueCount,
    required this.resultUnit,
  });

  factory PlateResultImportRecord.fromJson(Map<String, Object?> json) {
    return PlateResultImportRecord(
      id: json['id'] as String,
      sourceName: json['sourceName'] as String? ?? 'unknown',
      importedAt: DateTime.parse(json['importedAt'] as String).toUtc(),
      valueCount: json['valueCount'] as int? ?? 0,
      resultUnit: json['resultUnit'] as String? ?? '',
    );
  }

  final String id;
  final String sourceName;
  final DateTime importedAt;
  final int valueCount;
  final String resultUnit;

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'sourceName': sourceName,
      'importedAt': importedAt.toUtc().toIso8601String(),
      'valueCount': valueCount,
      'resultUnit': resultUnit,
    };
  }
}

class PlateRevision {
  const PlateRevision({
    required this.id,
    required this.changedAt,
    required this.summary,
    this.roundNumber = 1,
    this.snapshot,
  });

  factory PlateRevision.fromJson(Map<String, Object?> json) {
    return PlateRevision(
      id: json['id'] as String,
      changedAt: DateTime.parse(json['changedAt'] as String).toUtc(),
      summary: json['summary'] as String,
      roundNumber: json['roundNumber'] as int? ?? 1,
      snapshot: json['snapshot'] is Map<String, Object?>
          ? PlateSnapshot.fromJson(json['snapshot'] as Map<String, Object?>)
          : null,
    );
  }

  final String id;
  final DateTime changedAt;
  final String summary;
  final PlateSnapshot? snapshot;
  final int roundNumber;

  Map<String, Object?> toJson() => {
        'id': id,
        'changedAt': changedAt.toUtc().toIso8601String(),
        'summary': summary,
        if (roundNumber > 1) 'roundNumber': roundNumber,
        'snapshot': snapshot?.toJson(),
      };
}

class PlateSnapshot {
  const PlateSnapshot({
    required this.name,
    required this.rowCount,
    required this.columnCount,
    required this.wells,
    required this.groups,
    required this.notes,
    required this.importHistory,
    this.cellOrder = const [],
    this.mediumOrder = const [],
    this.analysisReferences = const [],
  });

  factory PlateSnapshot.fromPlate(Plate plate) => PlateSnapshot(
        name: plate.name,
        rowCount: plate.rowCount,
        columnCount: plate.columnCount,
        wells: plate.wells,
        groups: plate.groups,
        notes: plate.notes,
        importHistory: plate.importHistory,
        cellOrder: plate.cellOrder,
        mediumOrder: plate.mediumOrder,
        analysisReferences: plate.analysisReferences,
      );

  factory PlateSnapshot.fromJson(Map<String, Object?> json) {
    final snapshot = PlateSnapshot(
      name: json['name'] as String? ?? '96-well Plate',
      rowCount: json['rowCount'] as int? ?? 8,
      columnCount: json['columnCount'] as int? ?? 12,
      wells: jsonObjectList(json['wells'], 'wells', required: true)
          .map(Well.fromJson)
          .toList(),
      groups: jsonObjectList(json['groups'], 'groups')
          .map(WellGroup.fromJson)
          .toList(),
      cellOrder: jsonObjectList(json['cellOrder'], 'cellOrder')
          .map(CellCondition.fromJson)
          .toList(),
      mediumOrder: jsonObjectList(json['mediumOrder'], 'mediumOrder')
          .map(AssayCondition.fromJson)
          .toList(),
      notes: json['notes'] as String? ?? '',
      analysisReferences:
          PlateAnalysisReferenceSelection.parseList(json['analysisReferences']),
      importHistory: jsonObjectList(json['importHistory'], 'importHistory')
          .map(PlateResultImportRecord.fromJson)
          .toList(),
    );
    validatePlateLayout(
        rowCount: snapshot.rowCount,
        columnCount: snapshot.columnCount,
        wells: snapshot.wells,
        groups: snapshot.groups);
    return snapshot;
  }

  final String name;
  final int rowCount;
  final int columnCount;
  final List<CellCondition> cellOrder;
  final List<AssayCondition> mediumOrder;
  final List<Well> wells;
  final List<WellGroup> groups;
  final String notes;
  final List<PlateResultImportRecord> importHistory;
  final List<PlateAnalysisReferenceSelection> analysisReferences;

  Map<String, Object?> toJson() => {
        'name': name,
        'rowCount': rowCount,
        'columnCount': columnCount,
        'wells': wells.map((well) => well.toJson()).toList(),
        'groups': groups.map((group) => group.toJson()).toList(),
        'cellOrder': cellOrder.map((c) => c.toJson()).toList(),
        'mediumOrder': mediumOrder.map((c) => c.toJson()).toList(),
        'notes': notes,
        'analysisReferences':
            analysisReferences.map((item) => item.toJson()).toList(),
        'importHistory': importHistory.map((item) => item.toJson()).toList(),
      };

  Plate restore({required String id, required String experimentId}) => Plate(
        id: id,
        experimentId: experimentId,
        name: name,
        rowCount: rowCount,
        columnCount: columnCount,
        wells: wells,
        groups: groups,
        notes: notes,
        importHistory: importHistory,
        cellOrder: cellOrder,
        mediumOrder: mediumOrder,
        analysisReferences: analysisReferences,
      );
}

/// A closed round stores its design and results once. Undo snapshots never
/// contain a second copy of the archive or other revisions.
class MeasurementRound {
  const MeasurementRound._(this.label, this.startedAt, this.snapshot);

  final String label;
  final DateTime? startedAt;
  final PlateSnapshot snapshot;

  Map<String, Object?> toJson() => {
        'label': label,
        'startedAt': startedAt?.toIso8601String(),
        'snapshot': snapshot.toJson(),
      };

  static String _label(Object? value) {
    if (value is! String ||
        value.trim() != value ||
        value.runes.length > 60 ||
        value.contains(RegExp(r'[\r\n\t]'))) {
      throw const FormatException('회차 이름을 확인해 주세요.');
    }
    return value;
  }

  static DateTime? _start(Object? value, int number) {
    if (number == 1 && value == null) return null;
    final at = value is String ? DateTime.tryParse(value) : null;
    if (at == null ||
        !at.isUtc ||
        at.toIso8601String() != value ||
        number == 1) {
      throw const FormatException('회차 시작 시각을 확인해 주세요.');
    }
    return at;
  }

  static List<MeasurementRound> _read(Map<String, Object?> json) {
    if (!json.containsKey('previousRounds')) return const [];
    final items = jsonObjectList(json['previousRounds'], 'previousRounds',
        required: true);
    final rounds = <MeasurementRound>[];
    for (final item in items) {
      final data = item['snapshot'];
      if (data is! Map<String, Object?> || data.containsKey('previousRounds')) {
        throw const FormatException('회차별 Plate 기록을 확인해 주세요.');
      }
      final snapshot = PlateSnapshot.fromJson(data);
      if (snapshot.rowCount != (json['rowCount'] ?? 8) ||
          snapshot.columnCount != (json['columnCount'] ?? 12) ||
          !snapshot.wells.any((w) => w.resultValue != null)) {
        throw const FormatException('저장된 회차의 좌표 또는 결과가 올바르지 않습니다.');
      }
      rounds.add(MeasurementRound._(_label(item['label']),
          _start(item['startedAt'], rounds.length + 1), snapshot));
    }
    return List.unmodifiable(rounds);
  }
}

class Plate {
  Plate({
    required this.id,
    required this.experimentId,
    required this.name,
    this.rowCount = 8,
    this.columnCount = 12,
    List<Well>? wells,
    this.groups = const [],
    this.notes = '',
    this.importHistory = const [],
    this.revisions = const [],
    this.previousRounds = const [],
    this.roundLabel = '',
    this.roundStartedAt,
    this.isHistorical = false,
    this.exclusionEvents = const [],
    List<CellCondition> cellOrder = const [],
    List<AssayCondition> mediumOrder = const [],
    this.analysisReferences = const [],
  })  : _mediumOrder = mediumOrder,
        _cellOrder = cellOrder,
        wells = wells ?? _buildEmptyWells(rowCount, columnCount);

  factory Plate.fromJson(Map<String, Object?> json) {
    final archive = MeasurementRound._read(json);
    if (archive.isNotEmpty && json['roundLabel'] is! String) {
      throw const FormatException('현재 회차 이름을 확인해 주세요.');
    }
    final plate = Plate(
      previousRounds: archive,
      roundLabel: MeasurementRound._label(json['roundLabel'] ?? ''),
      roundStartedAt:
          MeasurementRound._start(json['roundStartedAt'], archive.length + 1),
      id: json['id'] as String,
      experimentId: json['experimentId'] as String,
      name: json['name'] as String? ?? '96-well Plate',
      rowCount: json['rowCount'] as int? ?? 8,
      columnCount: json['columnCount'] as int? ?? 12,
      wells: jsonObjectList(json['wells'], 'wells', required: true)
          .map(Well.fromJson)
          .toList(),
      groups: jsonObjectList(json['groups'], 'groups')
          .map(WellGroup.fromJson)
          .toList(),
      cellOrder: jsonObjectList(json['cellOrder'], 'cellOrder')
          .map(CellCondition.fromJson)
          .toList(),
      mediumOrder: jsonObjectList(json['mediumOrder'], 'mediumOrder')
          .map(AssayCondition.fromJson)
          .toList(),
      notes: json['notes'] as String? ?? '',
      analysisReferences:
          PlateAnalysisReferenceSelection.parseList(json['analysisReferences']),
      importHistory: jsonObjectList(json['importHistory'], 'importHistory')
          .map(PlateResultImportRecord.fromJson)
          .toList(),
      exclusionEvents: PlateExclusionEvent.parseList(json['exclusionEvents']),
      revisions: jsonObjectList(json['revisions'], 'revisions')
          .map(PlateRevision.fromJson)
          .toList(),
    );
    if ((archive.isEmpty && plate.roundLabel.isNotEmpty) ||
        plate.revisions.any(
            (r) => r.roundNumber < 1 || r.roundNumber > plate.roundNumber)) {
      throw const FormatException('Plate 회차 정보를 확인해 주세요.');
    }
    if (plate.id.trim().isEmpty || plate.experimentId.trim().isEmpty) {
      throw const FormatException('Plate IDs must not be empty.');
    }
    validatePlateLayout(
        rowCount: plate.rowCount,
        columnCount: plate.columnCount,
        wells: plate.wells,
        groups: plate.groups);
    return plate;
  }

  final List<CellCondition> _cellOrder;
  late final List<CellCondition> cellOrder = List.unmodifiable(
      {..._cellOrder, ...wells.map((w) => w.cellCondition).nonNulls});

  final List<AssayCondition> _mediumOrder;
  late final List<AssayCondition> mediumOrder = List.unmodifiable(
      {..._mediumOrder, ...wells.map((w) => w.assayCondition).nonNulls});

  final String id;
  final String experimentId;
  final String name;
  final int rowCount;
  final int columnCount;
  final List<Well> wells;
  final List<WellGroup> groups;
  final String notes;
  final List<PlateResultImportRecord> importHistory;
  final List<PlateAnalysisReferenceSelection> analysisReferences;
  final List<PlateRevision> revisions;
  final List<MeasurementRound> previousRounds;
  final String roundLabel;
  final DateTime? roundStartedAt;
  final bool isHistorical;

  int get roundNumber => previousRounds.length + 1;
  bool get hasMultipleRounds => isHistorical || previousRounds.isNotEmpty;
  String get roundTitle =>
      roundLabel.isEmpty ? '$roundNumber회차' : '$roundNumber회차 · $roundLabel';
  bool get hasMeasurements => wells.any((well) => well.resultValue != null);

  /// The editable wells always represent the current round. Existing entry,
  /// progress and cloud result paths therefore cannot mix different rounds.
  Plate startNextRound({required String label, required DateTime startedAt}) {
    if (isHistorical || !hasMeasurements) {
      throw StateError('현재 회차에 측정값이 있어야 새 회차를 시작할 수 있습니다.');
    }
    final current = MeasurementRound._(roundLabel, roundStartedAt,
        PlateSnapshot.fromJson(PlateSnapshot.fromPlate(this).toJson()));
    return copyWith(
      previousRounds: List.unmodifiable([...previousRounds, current]),
      roundLabel: MeasurementRound._label(label.trim()),
      roundStartedAt: DateTime.fromMillisecondsSinceEpoch(
          startedAt.millisecondsSinceEpoch,
          isUtc: true),
      importHistory: const [],
      wells: [
        for (final w in wells)
          w.copyWith(
              resultValue: null,
              resultTarget: w.resultTarget || w.resultValue != null),
      ],
    );
  }

  /// A read-only projection for analysis and comparison, never the editor base.
  Plate roundAt(int number) {
    RangeError.checkValueInInterval(number, 1, roundNumber, 'number');
    if (number == roundNumber) return this;
    final round = previousRounds[number - 1];
    return round.snapshot.restore(id: id, experimentId: experimentId).copyWith(
        isHistorical: true,
        previousRounds: List.unmodifiable(previousRounds.take(number - 1)),
        roundLabel: round.label,
        roundStartedAt: round.startedAt);
  }

  Plate restoreRevision(PlateRevision revision) {
    if (revision.roundNumber != roundNumber ||
        revision.snapshot == null ||
        isHistorical) {
      throw StateError('현재 회차의 변경만 복원할 수 있습니다.');
    }
    return revision.snapshot!
        .restore(id: id, experimentId: experimentId)
        .copyWith(
            previousRounds: previousRounds,
            roundLabel: roundLabel,
            roundStartedAt: roundStartedAt,
            exclusionEvents: exclusionEvents,
            revisions: revisions);
  }

  final List<PlateExclusionEvent> exclusionEvents;

  /// A null scope means the whole Plate. An empty scope has no targets.
  List<Well> missingResults({Set<WellPosition>? within}) => wells
      .where((w) =>
          w.needsResult && (within == null || within.contains(w.position)))
      .toList()
    ..sort((a, b) {
      final row = a.position.rowIndex.compareTo(b.position.rowIndex);
      return row != 0
          ? row
          : a.position.columnIndex.compareTo(b.position.columnIndex);
    });

  ({int target, int entered, int excluded, int unused}) get resultProgress {
    final used = wells.where((well) => well.isUsed).length;
    final excluded = wells.where((well) => well.excluded).length;
    final entered = wells
        .where((well) => !well.excluded && well.resultValue != null)
        .length;
    return (
      target: used - excluded,
      entered: entered,
      excluded: excluded,
      unused: wells.length - used
    );
  }

  Map<String, Object?> toJson() {
    if (isHistorical) {
      throw StateError('종료한 회차는 읽기 전용입니다.');
    }
    return {
      'id': id,
      if (previousRounds.isNotEmpty) ...{
        'previousRounds': previousRounds.map((r) => r.toJson()).toList(),
        'roundLabel': roundLabel,
        'roundStartedAt': roundStartedAt!.toUtc().toIso8601String(),
      },
      'experimentId': experimentId,
      'name': name,
      'rowCount': rowCount,
      'columnCount': columnCount,
      'wells': wells.map((well) => well.toJson()).toList(),
      'groups': groups.map((group) => group.toJson()).toList(),
      'cellOrder': cellOrder.map((c) => c.toJson()).toList(),
      'mediumOrder': mediumOrder.map((c) => c.toJson()).toList(),
      'notes': notes,
      'analysisReferences':
          analysisReferences.map((item) => item.toJson()).toList(),
      'importHistory': importHistory.map((record) => record.toJson()).toList(),
      'revisions': revisions.map((revision) => revision.toJson()).toList(),
      'exclusionEvents':
          exclusionEvents.map((event) => event.toJson()).toList(),
    };
  }

  Plate copyWith({
    String? id,
    String? experimentId,
    String? name,
    int? rowCount,
    int? columnCount,
    List<CellCondition>? cellOrder,
    List<AssayCondition>? mediumOrder,
    List<Well>? wells,
    List<WellGroup>? groups,
    String? notes,
    List<PlateResultImportRecord>? importHistory,
    List<PlateRevision>? revisions,
    List<MeasurementRound>? previousRounds,
    String? roundLabel,
    DateTime? roundStartedAt,
    bool? isHistorical,
    List<PlateExclusionEvent>? exclusionEvents,
    List<PlateAnalysisReferenceSelection>? analysisReferences,
  }) {
    return Plate(
      id: id ?? this.id,
      experimentId: experimentId ?? this.experimentId,
      name: name ?? this.name,
      rowCount: rowCount ?? this.rowCount,
      columnCount: columnCount ?? this.columnCount,
      cellOrder: cellOrder ?? this.cellOrder,
      mediumOrder: mediumOrder ?? this.mediumOrder,
      wells: wells ?? this.wells,
      groups: groups ?? this.groups,
      notes: notes ?? this.notes,
      importHistory: importHistory ?? this.importHistory,
      revisions: revisions ?? this.revisions,
      previousRounds: previousRounds ?? this.previousRounds,
      roundLabel: roundLabel ?? this.roundLabel,
      roundStartedAt: roundStartedAt ?? this.roundStartedAt,
      isHistorical: isHistorical ?? this.isHistorical,
      exclusionEvents: exclusionEvents ?? this.exclusionEvents,
      analysisReferences: analysisReferences ?? this.analysisReferences,
    );
  }

  static List<Well> _buildEmptyWells(int rowCount, int columnCount) {
    return [
      for (var row = 0; row < rowCount; row++)
        for (var column = 0; column < columnCount; column++)
          Well(
            position: WellPosition(rowIndex: row, columnIndex: column),
          ),
    ];
  }

  Well wellAt(WellPosition position) {
    return wells.firstWhere((well) => well.position == position);
  }
}
