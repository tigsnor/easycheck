import '../../../shared/models/well_position.dart';
import 'plate.dart';
import 'well.dart';

/// A reviewed snapshot. The preview is also the exact plate passed to save.
class DoseGrid {
  const DoseGrid._(this.preview, this.changed, this.overwritten, this.summary);

  final Plate preview;
  final int changed;
  final int overwritten;
  final String summary;

  static DoseGrid create(Plate plate, Set<WellPosition> area,
      {required double start, required double factor, required String unit}) {
    final (first: origin, last: last) = bounds(plate, area);
    if (!start.isFinite || start <= 0) {
      throw const FormatException('시작 농도는 0보다 큰 숫자로 입력하세요.');
    }
    if (!factor.isFinite || factor <= 1) {
      throw const FormatException('배수는 1보다 큰 숫자로 입력하세요.');
    }
    unit = unit.trim();
    if (unit.isEmpty ||
        unit.runes.length > 64 ||
        unit.contains(RegExp(r'[\t\n\r]'))) {
      throw const FormatException('농도 단위를 1~64자로 입력하세요.');
    }

    if (RegExp(r'^[=+@-]').hasMatch(unit)) {
      throw const FormatException('농도 단위는 수식 기호로 시작할 수 없습니다.');
    }

    // One stored double per diagonal. Never feed rounded display text back
    // into the next cell or silently turn a tiny positive value into zero.
    final values = [start];
    var changed = 0;
    var overwritten = 0;
    Well update(Well well) {
      final p = well.position;
      if (!area.contains(p)) return well;
      final index =
          p.rowIndex - origin.rowIndex + p.columnIndex - origin.columnIndex;
      while (values.length <= index) {
        final next = values.last / factor;
        if (next <= 0 || next == values.last) {
          throw const FormatException('작은 농도를 구분할 수 없습니다. 값이나 범위를 확인하세요.');
        }
        values.add(next);
      }
      final value = values[index];
      if (well.concentrationValue == value && well.concentrationUnit == unit) {
        return well;
      }
      if (well.concentrationValue != null) overwritten++;
      changed++;
      return well.copyWith(concentrationValue: value, concentrationUnit: unit);
    }

    final preview = plate.copyWith(wells: plate.wells.map(update).toList());
    return DoseGrid._(preview, changed, overwritten,
        '약물 농도표 ${origin.label}–${last.label} · $start $unit · 아래·오른쪽 $factor배 · $changed칸 변경');
  }

  static ({WellPosition first, WellPosition last}) bounds(
      Plate plate, Set<WellPosition> area) {
    final rows = area.map((p) => p.rowIndex).toList()..sort();
    final cols = area.map((p) => p.columnIndex).toList()..sort();
    if (area.isEmpty ||
        !plate.wells.map((w) => w.position).toSet().containsAll(area) ||
        (rows.last - rows.first + 1) * (cols.last - cols.first + 1) !=
            area.length) {
      throw const FormatException('빈틈없는 사각형으로 범위를 다시 선택하세요.');
    }
    return (
      first: WellPosition(rowIndex: rows.first, columnIndex: cols.first),
      last: WellPosition(rowIndex: rows.last, columnIndex: cols.last)
    );
  }
}
