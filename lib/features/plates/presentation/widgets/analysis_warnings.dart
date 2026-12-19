import 'package:flutter/material.dart';

import '../../domain/plate.dart';
import '../../domain/plate_analysis_service.dart';

/// Reuse the count while typing in a note or changing the well selection.
class AnalysisWarningAction extends StatefulWidget {
  const AnalysisWarningAction(
      {super.key, required this.plate, required this.onPressed});

  final Plate plate;
  final VoidCallback? onPressed;

  @override
  State<AnalysisWarningAction> createState() => _AnalysisWarningActionState();
}

class _AnalysisWarningActionState extends State<AnalysisWarningAction> {
  int _count(Plate plate) =>
      const PlateAnalysisService().analyze(plate).referenceWarnings.length;

  late int _warnings = _count(widget.plate);

  @override
  void didUpdateWidget(AnalysisWarningAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.plate, widget.plate)) {
      _warnings = _count(widget.plate);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_warnings == 0) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return TextButton.icon(
      key: const ValueKey('analysis-warning-action'),
      style: TextButton.styleFrom(foregroundColor: colors.error),
      onPressed: widget.onPressed,
      icon: const Icon(Icons.warning_amber_rounded, size: 20),
      label: Text('분석 경고 $_warnings건 보기'),
    );
  }
}

class AnalysisWarningSummary extends StatelessWidget {
  const AnalysisWarningSummary({super.key, required this.report});

  final PlateAnalysisReport report;

  @override
  Widget build(BuildContext context) {
    final warnings = report.referenceWarnings;
    if (warnings.isEmpty) return const SizedBox.shrink();
    final counts = <String, int>{};
    for (final message in warnings) {
      counts[message] = (counts[message] ?? 0) + 1;
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('analysis-warning-summary'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(children: [
            Icon(Icons.warning_amber_rounded,
                size: 20, color: colors.onErrorContainer),
            const SizedBox(width: 6),
            Expanded(
                child: Text('분석 경고 ${warnings.length}건',
                    style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.onErrorContainer,
                        fontWeight: FontWeight.w700))),
          ]),
          for (final entry in counts.entries)
            Text(
                entry.value == 1
                    ? entry.key
                    : '${entry.key} (${entry.value}개 조건)',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onErrorContainer)),
        ],
      ),
    );
  }
}
