import 'group_concentrations.dart';
import 'plate.dart';
import 'well.dart';
import 'well_group.dart';

class PlateExportService {
  const PlateExportService();

  String buildTsv(Plate plate) {
    final buffer = StringBuffer()
      ..writeln('PlateNote plate export')
      ..writeln('Plate\t${_escape(plate.name)}')
      ..writeln('Experiment ID\t${_escape(plate.experimentId)}')
      ..writeln('Rows\t${plate.rowCount}')
      ..writeln('Columns\t${plate.columnCount}')
      ..writeln()
      ..writeln('Groups')
      ..writeln(
        'group_id\tname\tlabel\trole\tunit\twell_count\tconcentrations',
      );

    for (final group in plate.groups) {
      final wells =
          plate.wells.where((well) => well.groupId == group.id).toList();
      if (wells.isEmpty) {
        continue;
      }
      final doses = groupConcentrations(wells, group.concentrationUnit);
      buffer.writeln(
        [
          group.id,
          group.name,
          group.shortLabel,
          group.role.name,
          doses.isEmpty
              ? group.concentrationUnit
              : doses.map((dose) => dose.unit).toSet().join(', '),
          wells.length.toString(),
          doses
              .map((dose) =>
                  '${_formatNumber(dose.value)} ${dose.unit.isEmpty ? '단위 미지정' : dose.unit} (${dose.count}개)')
              .join(', '),
        ].map(_escape).join('\t'),
      );
    }

    buffer
      ..writeln()
      ..writeln('Wells')
      ..writeln(
        'well\trow\tcolumn\tgroup\trole\tconcentration\tunit\treplicate\tvolume\tvolume_unit\tresult\tresult_unit\texcluded\tnote\tcell_type\tcell_density\tcell_density_unit\tmedium\tvehicle\tvehicle_percent_vv',
      );

    for (final well in plate.wells) {
      buffer.writeln(_wellRow(well, plate.groups));
    }

    return buffer.toString();
  }

  String _wellRow(Well well, List<WellGroup> groups) {
    final group = groups.cast<WellGroup?>().firstWhere(
          (candidate) => candidate?.id == well.groupId,
          orElse: () => null,
        );
    return [
      well.label,
      well.position.rowLabel,
      well.position.columnNumber.toString(),
      group?.name ?? '',
      well.role.name,
      well.concentrationValue == null
          ? ''
          : _formatNumber(well.concentrationValue!),
      well.concentrationUnit ?? group?.concentrationUnit ?? '',
      well.replicateIndex?.toString() ?? '',
      well.volumeValue == null ? '' : _formatNumber(well.volumeValue!),
      well.volumeUnit,
      well.resultValue == null ? '' : _formatNumber(well.resultValue!),
      well.resultUnit ?? '',
      well.excluded.toString(),
      [
        if (well.note.isNotEmpty) well.note,
        for (final entry in well.observations)
          '[${entry.recordedAt.toIso8601String()}] ${entry.text}',
      ].join(' | '),
      well.cellCondition?.name ?? '',
      well.cellCondition?.density == null
          ? ''
          : _formatNumber(well.cellCondition!.density!),
      well.cellCondition?.unit ?? '',
      well.assayCondition?.medium ?? '',
      well.assayCondition == null ? '' : well.assayCondition!.vehicle ?? '없음',
      well.assayCondition == null
          ? ''
          : _formatNumber(well.assayCondition!.vehiclePercent),
    ].map(_escape).join('\t');
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  String _escape(String value) {
    return value
        .replaceAll('\t', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .trim();
  }
}
