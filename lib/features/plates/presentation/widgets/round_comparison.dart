import 'package:flutter/material.dart';

import '../../../../shared/models/well_position.dart';
import '../../../../shared/presentation/workspace_dialog.dart';
import '../../domain/measured_condition_review.dart';
import '../../domain/plate.dart';
import '../../domain/well.dart';
import 'result_overwrite_dialog.dart';

Future<void> showRoundComparison(
  BuildContext context, {
  required Plate plate,
  required bool desktop,
  WellPosition? initialPosition,
}) async {
  if (plate.roundNumber < 2) return;
  const title = '회차별 결과 비교';
  final body = _Comparison(plate: plate, initial: initialPosition);
  if (desktop) {
    await showWorkspaceDialog<void>(
        context: context, title: title, builder: (_) => body);
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: .96,
      child: SafeArea(
        top: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: Row(children: [
              Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleLarge)),
              IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(child: body),
        ]),
      ),
    ),
  );
}

class _Comparison extends StatefulWidget {
  const _Comparison({required this.plate, required this.initial});
  final Plate plate;
  final WellPosition? initial;

  @override
  State<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends State<_Comparison> {
  late final _rounds = [
    for (int n = 1; n <= widget.plate.roundNumber; n++) widget.plate.roundAt(n),
  ];
  late int _before = widget.plate.roundNumber - 1;
  late int _after = widget.plate.roundNumber;
  bool _measuredOnly = true;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _measuredOnly = _rounds.skip(_before - 1).any((round) => round.wells
          .any((w) => w.position == initial && w.resultValue != null));
    }
  }

  Widget _picker(bool first, Plate plate) {
    final time = plate.roundStartedAt?.toLocal();
    final choices = first ? _rounds.take(_rounds.length - 1) : _rounds.skip(1);
    Widget title(Plate entry) => Container(
          alignment: Alignment.centerLeft,
          constraints:
              const BoxConstraints(minHeight: kMinInteractiveDimension),
          child: Text(entry.roundTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_rounds.length == 2)
        title(plate)
      else
        DropdownButton<int>(
          key: ValueKey(first ? 'compare-before' : 'compare-after'),
          value: plate.roundNumber,
          isExpanded: true,
          itemHeight: null,
          selectedItemBuilder: (context) => [
            for (final entry in choices) title(entry),
          ],
          items: [
            for (final entry in choices)
              DropdownMenuItem(
                  value: entry.roundNumber,
                  child: Text(entry.roundTitle,
                      style: Theme.of(context).textTheme.titleSmall)),
          ],
          onChanged: (number) {
            if (number == null) return;
            setState(() {
              // Always subtract the earlier round from the later one.
              if (first) {
                _before = number;
                if (_after <= _before) _after = _before + 1;
              } else {
                _after = number;
                if (_before >= _after) _before = _after - 1;
              }
            });
          },
        ),
      Text(
          time == null ? '시작 시각 미기록' : '${time.toString().substring(0, 16)} 시작',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final before = _rounds[_before - 1];
    final after = _rounds[_after - 1];
    // Share the correction review's definition of a changed condition,
    // including changes to the group behind an otherwise unchanged well.
    final changes = {
      for (final c in MeasuredConditionReview.compare(before, after).changes)
        c.before.position: c.fields,
    };
    final later = {for (final w in after.wells) w.position: w};
    final wells = before.wells
        .where((w) =>
            !_measuredOnly ||
            w.resultValue != null ||
            later[w.position]?.resultValue != null)
        .toList()
      ..sort((a, b) {
        if (a.position == b.position) return 0;
        if (a.position == widget.initial) return -1;
        if (b.position == widget.initial) return 1;
        final row = a.position.rowIndex.compareTo(b.position.rowIndex);
        return row != 0
            ? row
            : a.position.columnIndex.compareTo(b.position.columnIndex);
      });
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, size) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final wide = size.maxWidth >= 560 * scale;
      final padding = wide ? 24.0 : 16.0;
      final header = Padding(
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _picker(true, before)),
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 14, 6, 0),
              child: Icon(Icons.arrow_forward, size: 20),
            ),
            Expanded(child: _picker(false, after)),
          ]),
          const SizedBox(height: 12),
          Text('차이 = $_after회차 − $_before회차 · 단위와 조건이 같은 값만 비교합니다.',
              style: theme.textTheme.bodySmall),
          Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                    key: const ValueKey('compare-measured'),
                    label: const Text('측정값 있는 칸만'),
                    selected: _measuredOnly,
                    onSelected: (value) =>
                        setState(() => _measuredOnly = value)),
                Text('${wells.length} / ${before.wells.length}칸',
                    style: theme.textTheme.labelMedium),
              ]),
          if (wide) ...[
            const SizedBox(height: 8),
            DefaultTextStyle(
                style: theme.textTheme.labelMedium!,
                child: _Columns(
                  position: const Text('Well'),
                  before: Text('$_before회차'),
                  after: Text('$_after회차'),
                  delta: const Text('차이'),
                )),
          ],
        ]),
      );
      // On short screens the controls scroll away along with the values.
      final fixed = size.maxHeight >= 460 * scale;
      return Column(children: [
        if (fixed) header,
        Expanded(
          child: ListView.builder(
            key: ValueKey((_before, _after, _measuredOnly)),
            primary: false,
            itemCount: wells.length + (fixed ? 0 : 1),
            itemBuilder: (context, index) {
              if (!fixed && index == 0) return header;
              final a = wells[fixed ? index : index - 1];
              final b = later[a.position]!;
              final selected = a.position == widget.initial;
              final label = Text(a.label,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.primary));
              final delta = Text(
                  _difference(a, b, changes[a.position] ?? const []),
                  style: theme.textTheme.labelLarge);
              return Container(
                key: ValueKey('compare-${a.label}'),
                padding:
                    EdgeInsets.symmetric(horizontal: padding, vertical: 12),
                decoration: BoxDecoration(
                  color: selected ? theme.colorScheme.primaryContainer : null,
                  border: Border(
                      top: BorderSide(color: theme.colorScheme.outlineVariant)),
                ),
                child: wide
                    ? _Columns(
                        position: label,
                        before: _value(a),
                        after: _value(b),
                        delta: delta)
                    : Column(children: [
                        Row(children: [
                          label,
                          const SizedBox(width: 12),
                          Expanded(
                              child: Align(
                                  alignment: Alignment.centerRight,
                                  child: delta)),
                        ]),
                        const SizedBox(height: 6),
                        Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _value(a, round: _before)),
                              const SizedBox(width: 12),
                              Expanded(child: _value(b, round: _after)),
                            ]),
                      ]),
              );
            },
          ),
        ),
      ]);
    });
  }

  Widget _value(Well well, {int? round}) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (round != null) Text('$round회차', style: theme.textTheme.bodySmall),
      Text(formatResultForReview(well)),
      if (well.excluded) Text('분석 제외', style: theme.textTheme.labelSmall),
    ]);
  }

  String _difference(
      Well before, Well after, List<ConditionFieldChange> fields) {
    final a = before.resultValue;
    final b = after.resultValue;
    if (a == null || b == null) return '—';
    if (before.excluded || after.excluded) return '비교 제외';
    final unit = before.resultUnit?.trim() ?? '';
    if (unit.isEmpty || (after.resultUnit?.trim() ?? '').isEmpty) {
      return '단위 미지정';
    }
    if (fields.isNotEmpty) {
      return '${fields.map((field) => field.label).join(' · ')} 변경';
    }
    final difference = b - a;
    if (!difference.isFinite) return '계산 범위 초과';
    final rounded = double.parse(difference.toStringAsPrecision(12));
    final value = rounded.isFinite ? rounded : difference;
    return '${difference > 0 ? '+' : ''}$value $unit';
  }
}

class _Columns extends StatelessWidget {
  const _Columns(
      {required this.position,
      required this.before,
      required this.after,
      required this.delta});
  final Widget position, before, after, delta;
  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: position),
        Expanded(flex: 3, child: before),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: after),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: delta),
      ]);
}
