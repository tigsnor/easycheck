part of 'plate_editor_screen.dart';

class _DesktopPlateOverview extends StatelessWidget {
  const _DesktopPlateOverview({
    required this.plate,
    required this.report,
    this.onSelect,
  });

  final Plate plate;
  final PlateValidationReport report;
  final ValueChanged<WellPosition>? onSelect;

  @override
  Widget build(BuildContext context) {
    final progress = plate.resultProgress;
    return _PlateReportColumns(
      heading: Wrap(
        spacing: 24,
        runSpacing: 6,
        children: [
          Text('결과 입력 ${progress.entered} / ${progress.target}'),
          Text('분석 제외 ${progress.excluded}'),
          Text('미사용 ${progress.unused}'),
          if (onSelect != null &&
              report.issues.any((issue) => issue.wellLabels.isNotEmpty))
            Text('점검 목록에서 well을 선택하면 해당 위치로 이동합니다.',
                style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      left: _PlateSummaryCard(plate: plate),
      right: _PlateValidationCard(report: report, onSelect: onSelect),
    );
  }
}

class _DesktopPlateAnalysis extends StatelessWidget {
  const _DesktopPlateAnalysis({
    required this.report,
    required this.referenceActions,
    required this.feedback,
    required this.onCopy,
    required this.onShare,
  });

  final PlateAnalysisReport report;
  final List<Widget> referenceActions;
  final String? feedback;
  final Future<void> Function() onCopy;
  final Future<void> Function(BuildContext context) onShare;

  @override
  Widget build(BuildContext context) {
    if (!report.hasResults) {
      return const Center(
        child: Text('측정 결과를 입력하면 실험군·농도별 평균과 반복 오차를 계산합니다.'),
      );
    }

    final theme = Theme.of(context);
    return _PlateReportColumns(
      key: const ValueKey('plate-analysis-card'),
      leftFlex: 3,
      rightFlex: 2,
      heading: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text(
              '사용 ${report.includedWellCount} · 제외 ${report.excludedWellCount}',
              style: theme.textTheme.titleMedium),
          if (feedback case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          _AnalysisExportActions(onCopy: onCopy, onShare: onShare),
        ],
      ),
      left: _DesktopSeriesTable(report: report),
      right: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('분석 기준',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                  '같은 실험군·역할·농도에서 세포·배지·용매 조건과 결과 단위가 같은 well끼리 묶습니다. 배지·용매 미지정은 조건 일치를 보장하지 않습니다.',
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              Text('자동 선택 순서  Vehicle → Untreated → Negative control',
                  style: theme.textTheme.bodySmall),
              for (final button in referenceActions) ...[
                const SizedBox(height: 8),
                button,
              ],
              if (report.series
                  .any(_AnalysisConcentrationCharts._isChartSeries)) ...[
                const Divider(height: 28),
                _AnalysisConcentrationCharts(report: report),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlateReportColumns extends StatelessWidget {
  const _PlateReportColumns({
    super.key,
    required this.heading,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
  });

  final Widget heading;
  final Widget left;
  final Widget right;
  final int leftFlex;
  final int rightFlex;

  @override
  Widget build(BuildContext context) {
    return Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
        child: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 820 || constraints.maxHeight < 260) {
            return ListView(
              primary: false,
              children: [heading, const SizedBox(height: 12), left, right],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              const SizedBox(height: 12),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: leftFlex,
                      child: SingleChildScrollView(primary: false, child: left),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: rightFlex,
                      child:
                          SingleChildScrollView(primary: false, child: right),
                    ),
                  ],
                ),
              ),
            ],
          );
        }));
  }
}

class _DesktopSeriesTable extends StatelessWidget {
  const _DesktopSeriesTable({required this.report});

  final PlateAnalysisReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('실험군별 결과 · ${report.series.length}개 조건',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AnalysisWarningSummary(report: report),
          ),
          ColoredBox(
            color: theme.colorScheme.surfaceContainer,
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 12),
              title: _SeriesCells(),
              trailing: SizedBox(width: 24),
            ),
          ),
          for (final (index, series) in report.series.indexed) ...[
            if (index > 0) const Divider(height: 1),
            ExpansionTile(
              key: ValueKey('analysis-series-$index'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: _SeriesCells(series: series),
              children: [_AnalysisSeriesRow(series: series)],
            ),
          ],
        ],
      ),
    );
  }
}

class _SeriesCells extends StatelessWidget {
  const _SeriesCells({this.series});

  final PlateAnalysisSeries? series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = series;
    final warnings = item?.reference?.warnings ?? const <String>[];
    final stats = [
      item?.rawMean,
      item?.standardDeviation,
      item?.coefficientOfVariation,
      item?.normalizedPercent,
    ];
    const headings = ['평균', 'SD', 'CV (%)', 'Control (%)'];
    return DefaultTextStyle(
      style: item == null
          ? theme.textTheme.labelMedium!
          : theme.textTheme.bodyMedium!,
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: item == null
                ? const Text('실험군 · 조건')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.label,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                          [
                            item.role.label,
                            if (item.concentrationValue case final dose?)
                              '${_formatDose(dose)} ${item.concentrationUnit ?? ''}',
                            item.resultUnit,
                            if (item.cellCondition case final cell?) cell.label,
                            if (item.assayCondition case final assay?)
                              assay.label,
                          ].join(' · '),
                          style: theme.textTheme.labelMedium),
                      if (warnings.isNotEmpty)
                        Tooltip(
                          message: warnings.join('\n'),
                          child: Row(children: [
                            Icon(Icons.warning_amber_rounded,
                                color: theme.colorScheme.error, size: 16),
                            const SizedBox(width: 4),
                            Flexible(
                                child: Text('기준 경고 ${warnings.length}건',
                                    style:
                                        theme.textTheme.labelMedium?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w700,
                                    )))
                          ]),
                        ),
                    ],
                  ),
          ),
          Expanded(
              child: Text(item == null ? 'n' : '${item.replicateCount}',
                  textAlign: TextAlign.end)),
          for (var i = 0; i < headings.length; i++)
            Expanded(
              flex: i == 3 ? 3 : 2,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  item == null
                      ? headings[i]
                      : stats[i] == null
                          ? '—'
                          : _formatAnalysisNumber(stats[i]!),
                  textAlign: TextAlign.end,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
