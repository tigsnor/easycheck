import 'package:flutter/material.dart';

import '../../../../shared/presentation/mobile_input.dart';
import '../../domain/well.dart';

/// A unit change can already require the Plate's correction review, which
/// compares both values and records a reason. Don't ask twice for one change.
bool needsResultConfirmation(Well before, Well after,
    {required bool reviewUnitChangesOnSave}) {
  if (before.resultValue == null) return false;
  if (after.resultValue == null) return true;
  if (before.resultUnit != after.resultUnit) return !reviewUnitChangesOnSave;
  return before.resultValue != after.resultValue;
}

String formatResultForReview(Well well) {
  if (well.resultValue == null) return '측정값 없음';
  final unit = well.resultUnit?.trim() ?? '';
  return '${well.resultValue} ${unit.isEmpty ? '(단위 없음)' : unit}';
}

Future<bool> confirmResultOverwrite(
  BuildContext context, {
  required Well before,
  required Well after,
  required Key confirmKey,
}) async {
  final deleting = after.resultValue == null;
  dismissMobileInput();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text('${before.label} 결과를 ${deleting ? '삭제' : '변경'}할까요?'),
      content: Text(
          '기존 값  ${formatResultForReview(before)}\n새 값  ${formatResultForReview(after)}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('계속 편집'),
        ),
        FilledButton(
          key: confirmKey,
          onPressed: () => Navigator.pop(context, true),
          child: Text(deleting ? '삭제 후 저장' : '변경 후 저장'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
