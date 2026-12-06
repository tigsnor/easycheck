import 'package:flutter/material.dart';

import '../../../plates/data/plate_repository.dart';
import '../../../plates/domain/plate.dart';

class ExperimentResultSummary extends StatefulWidget {
  const ExperimentResultSummary(
      {super.key, required this.experimentId, required this.repository});
  final String experimentId;
  final PlateRepository repository;

  @override
  State<ExperimentResultSummary> createState() =>
      _ExperimentResultSummaryState();
}

class _ExperimentResultSummaryState extends State<ExperimentResultSummary> {
  late Future<Plate?> _plate;
  @override
  void initState() {
    super.initState();
    _plate = widget.repository.loadPlate(widget.experimentId);
  }

  @override
  Widget build(BuildContext context) => Card(
          child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<Plate?>(
            future: _plate,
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
                          onPressed: () => setState(() {
                                _plate = widget.repository
                                    .loadPlate(widget.experimentId);
                              }),
                          child: const Text('현황 다시 불러오기')),
                    ]);
              }
              final plate = snapshot.data;
              if (plate == null) {
                return const Text(
                    '아직 Plate 기록이 없습니다. 설계에서 배치를 만들거나 결과 입력을 시작하세요.');
              }
              final progress = plate.resultProgress;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('측정 현황',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                        '입력 대상 ${progress.target}개 중 ${progress.entered}개 완료 · ${progress.target - progress.entered}개 남음'),
                    Text(
                        '분석 제외 ${progress.excluded}개 · 미사용 ${progress.unused}개'),
                    const SizedBox(height: 8),
                    const Text('입력 대상은 사용 중인 well에서 분석 제외 자리를 뺀 수입니다.'),
                  ]);
            }),
      ));
}
