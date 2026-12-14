import 'dart:convert';

import 'plate.dart';
import 'well.dart';

/// Only a single measurement may be reapplied. Never copy a stale well or
/// Plate over the server's layout, history, exclusions or other measurements.
class WellResultDraft {
  const WellResultDraft._(
      this.before, this.mine, this._context, this._number, this._startedAt);
  final int _number;
  final DateTime? _startedAt;
  bool sameRound(Plate plate) =>
      plate.roundNumber == _number && plate.roundStartedAt == _startedAt;

  final Well before;
  final Well mine;
  final String _context;

  static WellResultDraft? capture(Plate base, Well edited) {
    final before = base.wellAt(edited.position);
    final resultOnly = _withResult(before, edited);
    if (_sameResult(before, edited) ||
        jsonEncode(resultOnly.toJson()) != jsonEncode(edited.toJson())) {
      return null;
    }
    return WellResultDraft._(before, edited, _contextOf(base, before),
        base.roundNumber, base.roundStartedAt);
  }

  static Well _withResult(Well target, Well source) => target.copyWith(
        resultValue: source.resultValue,
        resultUnit: source.resultUnit,
      );

  static bool _sameResult(Well a, Well b) =>
      a.resultValue == b.resultValue && a.resultUnit == b.resultUnit;

  bool alreadySaved(Well server) => _sameResult(server, mine);

  // A new note can coexist with the draft. A changed assignment, group,
  // condition or exclusion needs review in the full editor first.
  static String _contextOf(Plate plate, Well well) => jsonEncode([
        plate.experimentId,
        plate.id,
        plate.rowCount,
        plate.columnCount,
        well
            .copyWith(
                note: '',
                observations: const [],
                resultValue: null,
                resultUnit: null)
            .toJson(),
        plate.groups.where((g) => g.id == well.groupId).firstOrNull?.toJson()
          ?..remove('notes'),
      ]);

  Plate? applyTo(Plate latest) {
    if (latest.isHistorical || !sameRound(latest)) return null;
    final server =
        latest.wells.where((w) => w.position == mine.position).firstOrNull;
    if (server == null || _contextOf(latest, server) != _context) return null;
    return latest.copyWith(wells: [
      for (final well in latest.wells)
        if (well.position == mine.position) _withResult(well, mine) else well,
    ]);
  }
}
