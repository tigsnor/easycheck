import 'well.dart';

/// Keep a dose and its unit together, including an explicitly unknown unit.
List<({double value, String unit, int count})> groupConcentrations(
    Iterable<Well> wells, String defaultUnit) {
  final counts = <(double, String), int>{};
  for (final well in wells) {
    final value = well.concentrationValue;
    if (value == null) continue;
    final key = (value, well.concentrationUnit ?? defaultUnit);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts.entries
      .map((e) => (value: e.key.$1, unit: e.key.$2, count: e.value))
      .toList()
    ..sort((a, b) {
      final unit = a.unit.compareTo(b.unit);
      return unit == 0 ? b.value.compareTo(a.value) : unit;
    });
}
