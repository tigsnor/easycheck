import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/widgets/experiment_revision_screen.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_group.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/plates/presentation/plate_editor_screen_test.dart'
    show FakePlateRepository;

void main() {
  final date = DateTime.utc(2026);
  final before = Experiment(
      id: 'test',
      title: '  ',
      createdAt: date,
      updatedAt: date,
      researcher: '  ',
      cellCountLabel: '0',
      notes: 'null',
      tasks: const [
        ExperimentTask(id: 's', title: ' ')
      ],
      resources: const [
        ExperimentResource(
            id: 'r',
            type: ExperimentResourceType.reagent,
            name: '',
            lotOrSerial: ' 1e-3 ')
      ]);
  final revision = ExperimentRevision(
      id: 'rev', changedAt: date, summary: '수정', before: before);
  testWidgets(
      'history distinguishes missing values from literal notes, zero and scientific notation',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    final original = before.toJson();
    await t.pumpWidget(
        MaterialApp(home: ExperimentRevisionScreen(revision: revision)));
    final text = t.widget<SelectableText>(find.byType(SelectableText)).data!;
    for (final label in [
      '제목: 제목 미입력',
      '프로젝트: 미지정',
      '담당자: 미지정',
      '세포수: 0',
      '\n\nnull\n\n',
      '단계명 미입력',
      '시약: 이름 미입력',
      ' 1e-3 '
    ]) {
      expect(text, contains(label));
    }
    expect(before.toJson(), original);
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));
  testWidgets(
      'plate overview keeps the short label of an unnamed legacy group without saving',
      (t) async {
    final plate = Plate(id: 'p', experimentId: 'e', name: ' ');
    final repo = FakePlateRepository()
      ..plate = plate.copyWith(groups: const [
        WellGroup(id: 'g', name: ' ', shortLabel: 'G', color: Colors.teal)
      ], wells: [
        plate.wells.first.copyWith(groupId: 'g', role: WellRole.treatment),
        ...plate.wells.skip(1)
      ]);
    await t.pumpWidget(MaterialApp(
        home: PlateEditorScreen(experimentId: 'e', repository: repo)));
    await t.pumpAndSettle();
    expect(find.text('이름 미입력'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('open-plate-overview')));
    await t.pumpAndSettle();
    expect(find.text('그룹명 미입력 (G)'), findsOneWidget);
    expect(repo.saveCount, 0);
    expect(repo.plate!.groups.single.name, ' ');
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));

  testWidgets('non-mobile history retains its existing labels', (t) async {
    await t.pumpWidget(
        MaterialApp(home: ExperimentRevisionScreen(revision: revision)));
    expect(t.widget<SelectableText>(find.byType(SelectableText)).data,
        isNot(contains('제목 미입력')));
  }, variant: TargetPlatformVariant.desktop());
}
