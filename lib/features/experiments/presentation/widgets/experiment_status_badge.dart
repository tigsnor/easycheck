import 'package:flutter/material.dart';

import '../../../../shared/presentation/workspace_motion.dart';
import '../../domain/experiment.dart';

/// Use the same label and visual cue in lists, the note and task rows.
class ExperimentStatusBadge extends StatelessWidget {
  const ExperimentStatusBadge(this.status, {super.key});
  final ExperimentStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, icon, ink, fill) = switch (status) {
      ExperimentStatus.draft => (
          '초안',
          Icons.edit_outlined,
          0xff334155,
          0xffe8eef4
        ),
      ExperimentStatus.planned => (
          '계획됨',
          Icons.event_outlined,
          0xff1e40af,
          0xffdbeafe
        ),
      ExperimentStatus.inProgress => (
          '진행 중',
          Icons.timelapse,
          0xff115e59,
          0xffccfbf1
        ),
      ExperimentStatus.completed => (
          '완료',
          Icons.check_circle_outline,
          0xff166534,
          0xffdcfce7
        ),
      ExperimentStatus.correcting => (
          '정정 중',
          Icons.history,
          0xff9a3412,
          0xffffedd5
        ),
      ExperimentStatus.archived => (
          '보관됨',
          Icons.archive_outlined,
          0xff424750,
          0xffeaecf0
        ),
    };
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      key: ValueKey(reduced),
      duration: reduced ? Duration.zero : WorkspaceMotion.task,
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Color(fill),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: Color(ink)),
        const SizedBox(width: 4),
        Flexible(
            child: Text(label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Color(ink), fontWeight: FontWeight.w700))),
      ]),
    );
  }
}
