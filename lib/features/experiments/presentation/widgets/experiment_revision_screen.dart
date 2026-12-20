import 'package:flutter/material.dart';

import '../../../../shared/presentation/display_text.dart';
import '../../domain/experiment.dart';
import '../../domain/protocol_editing.dart';
import 'experiment_history_desktop.dart';

/// Historical metadata only; never opens current Plate/files as old originals.
class ExperimentRevisionScreen extends StatelessWidget {
  const ExperimentRevisionScreen(
      {super.key, required this.revision, this.desktop = false});
  final ExperimentRevision revision;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final before = revision.before;
    String label(String? value, [String fallback = '미지정']) =>
        value.orPlaceholder(fallback, desktop: desktop);
    String date(DateTime? value) => value?.toLocal().toString() ?? '미기록';
    final summary = <String>[
      label(revision.summary, '변경 요약 미입력'),
      '기록 시각: ${date(revision.changedAt)}',
      if (revision.reason.isNotEmpty) '사유·검토 메모: ${revision.reason}',
      if (before != null && revision.protocolAfterTasks != null) ...[
        ...ProtocolEditing.describe(before.tasks, revision.protocolAfterTasks!),
        '이하 수행 기록은 변경 당시 보존한 원본입니다. 현재 노트와 다를 수 있습니다.',
      ],
    ];
    final details = <String>[
      if (before != null) ...[
        '',
        '변경 전 노트',
        '제목: ${label(before.title, '제목 미입력')}',
        '유형: ${before.experimentType}',
        '상태: ${switch (before.status) {
          ExperimentStatus.draft => '초안',
          ExperimentStatus.planned => '계획됨',
          ExperimentStatus.inProgress => '진행 중',
          ExperimentStatus.completed => '완료',
          ExperimentStatus.archived => '보관됨',
          ExperimentStatus.correcting => '정정 중',
        }}',
        '프로젝트: ${label(before.projectName)}',
        '담당자: ${label(before.researcher)}',
        '세포수: ${label(before.cellCountLabel)}',
        '태그: ${label(before.tags.join(', '))}',
        '생성: ${date(before.createdAt)}',
        '저장: ${date(before.updatedAt)}',
        '최초 완료: ${date(before.completedAt)}',
        '',
        '메모',
        before.notes,
        '',
        '실행 단계',
        for (final task in before.tasks)
          '${label(task.title, '단계명 미입력')} · ${task.isSkipped ? '생략' : task.isCompleted ? '완료' : '미완료'}\n'
              '시작: ${date(task.startedAt)} / 완료: ${date(task.completedAt)}\n'
              '시작 사후 기록: ${date(task.executionMetadata.startRecordedAt)} / 완료 사후 기록: ${date(task.executionMetadata.completionRecordedAt)}\n'
              '생략 기록: ${date(task.executionMetadata.skippedAt)} / 사유: ${task.executionMetadata.skipReason ?? '없음'}\n'
              '예정: ${task.plannedMinutes == null ? '미지정' : '${task.plannedMinutes}분'} / 알림 설정: ${task.reminderEnabled ? '켜짐' : '꺼짐'}',
        '',
        for (final task in before.tasks)
          for (final entry in task.observations)
            '${label(task.title, '단계명 미입력')} · 관찰 메모 · ${date(entry.recordedAt)}\n${entry.text}',
        for (final task in before.tasks)
          for (final record in task.executionHistory)
            '${label(task.title, '단계명 미입력')}의 이전 수행: ${label(record.title, '단계명 미입력')} · ${record.action.label}\n'
                '기록: ${date(record.recordedAt)} · 사유: ${record.reason}\n'
                '시작: ${date(record.startedAt)} / 완료: ${date(record.completedAt)}',
        '시약·장비',
        for (final resource in before.resources)
          '${resource.type == ExperimentResourceType.reagent ? '시약' : '장비'}: ${label(resource.name, '이름 미입력')}\n'
              '제조사: ${label(resource.manufacturer)} / 제품·모델: ${label(resource.catalogOrModel)}\n'
              'Lot·일련번호: ${label(resource.lotOrSerial)}\n${resource.note}',
        '',
        '첨부 목록',
        for (final attachment in before.attachments)
          '${label(attachment.fileName, '파일명 미입력')} · ${attachment.targetLabel}\n'
              '관찰: ${date(attachment.observedAt)} / 등록: ${date(attachment.addedAt)}\n'
              '${attachment.description}',
        '',
        '이 이력에는 노트 내용과 첨부 목록이 보존됩니다. 삭제된 첨부 원본은 복원하지 않습니다. Plate 변경 전 상태는 Plate의 최근 변경 이력에서 확인하세요.',
      ] else ...[
        '',
        '이 기록에는 변경 전 노트가 저장되어 있지 않습니다.',
      ],
    ];
    if (desktop) {
      final heading = Theme.of(context).textTheme.titleMedium;
      return ExperimentHistoryDesktop(
        summary: [
          Text(summary.first, style: heading),
          for (final line in summary.skip(1)) Text(line),
        ],
        details: [
          for (final line in details)
            if (line.isEmpty)
              const Divider(height: 1)
            else
              Text(line,
                  style: const {'변경 전 노트', '메모', '실행 단계', '시약·장비', '첨부 목록'}
                          .contains(line)
                      ? heading
                      : null),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('노트 변경 상세')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: SelectableText([...summary, ...details].join('\n\n')),
        ),
      ),
    );
  }
}
