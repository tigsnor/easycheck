import 'package:flutter/material.dart';

import '../../../../shared/presentation/workspace_motion.dart';
import '../../../plates/domain/plate.dart';
import '../../../plates/domain/well.dart';
import '../../../plates/presentation/widgets/analysis_warnings.dart';

class ExperimentResultSummary extends StatelessWidget {
  const ExperimentResultSummary(
      {super.key,
      required this.plate,
      required this.onRefresh,
      required this.onOpenAnalysis,
      this.onFillMissing});
  final VoidCallback? onFillMissing;
  final VoidCallback? onOpenAnalysis;
  final Future<Plate?> plate;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => Card(
          child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<Plate?>(
            future: plate,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Text('측정 현황을 불러오는 중…');
              }
              if (snapshot.hasError) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('측정 현황을 읽지 못했습니다. 저장된 데이터를 확인할 수 없습니다.'),
                      TextButton(
                          onPressed: onRefresh,
                          child: const Text('현황 다시 불러오기')),
                    ]);
              }
              final plate = snapshot.data;
              final progress = plate?.resultProgress;
              final missing = plate?.missingResults() ?? const <Well>[];
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text('측정 현황',
                              style: Theme.of(context).textTheme.titleMedium)),
                      IconButton(
                          tooltip: '현황 다시 불러오기',
                          onPressed: onRefresh,
                          icon: const Icon(Icons.refresh)),
                    ]),
                    if (plate != null && plate.hasMultipleRounds)
                      Text('현재 ${plate.roundTitle}'),
                    if (progress == null)
                      const Text(
                          '아직 Plate 기록이 없습니다. 설계에서 배치를 만들거나 결과 입력을 시작하세요.')
                    else ...[
                      Text(
                          '입력 대상 ${progress.target}개 중 ${progress.entered}개 완료 · ${progress.target - progress.entered}개 남음'),
                      Text(
                          '분석 제외 ${progress.excluded}개 · 미사용 ${progress.unused}개'),
                      const SizedBox(height: 8),
                      if (progress.target > 0)
                        WorkspaceProgress(
                          value: progress.entered / progress.target,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      if (plate != null && progress.entered > 0)
                        AnalysisWarningAction(
                            plate: plate, onPressed: onOpenAnalysis),
                      if (missing.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        if (missing.length <= 6)
                          Text(
                              '미입력 위치 · ${missing.map((w) => w.label).join(', ')}')
                        else
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text('미입력 위치 ${missing.length}칸'),
                            children: [
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                      missing.map((w) => w.label).join(', '))),
                            ],
                          ),
                        if (onFillMissing != null)
                          FilledButton.tonalIcon(
                            key: const ValueKey('note-fill-missing'),
                            onPressed: onFillMissing,
                            icon: const Icon(Icons.playlist_add_check),
                            label: Text('미입력 ${missing.length}칸 채우기'),
                          ),
                      ] else if (progress.target == 0)
                        const Text('입력 대상은 사용 중인 well에서 분석 제외 자리를 뺀 수입니다.'),
                    ],
                  ]);
            }),
      ));
}
