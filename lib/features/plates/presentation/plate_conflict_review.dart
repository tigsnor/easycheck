part of 'plate_editor_screen.dart';

enum _ResultChoice { server, mine }

Future<_ResultChoice?> _reviewResult(BuildContext context,
    {required bool desktop,
    required WellResultDraft draft,
    required Well? server,
    required bool readOnly,
    required bool changedRound,
    required bool canApply}) {
  final same = !changedRound && server != null && draft.alreadySaved(server);
  final title = '${draft.mine.label} 결과 비교';
  return showWorkspaceForm<_ResultChoice>(
    context,
    title: title,
    desktop: desktop,
    builder: (context) => WorkspaceForm(
      title: title,
      desktop: desktop,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText('편집 전  ·  ${formatResultForReview(draft.before)}'),
          const SizedBox(height: 8),
          SelectableText(
              '최신 서버 값  ·  ${server == null ? '해당 칸 없음' : formatResultForReview(server)}'),
          const SizedBox(height: 8),
          SelectableText('내 입력  ·  ${formatResultForReview(draft.mine)}'),
          const Divider(height: 28),
          Text(readOnly
              ? '완료·보관한 실험입니다. 필요한 입력을 먼저 복사해 주세요. 수정하려면 노트를 다시 불러와 정정을 시작하세요.'
              : changedRound
                  ? '다른 기기에서 새 회차를 시작했습니다. 이전 회차의 입력을 현재 회차에 덮어쓸 수 없습니다. 필요한 내용은 먼저 복사해 주세요.'
                  : !canApply
                      ? '이 well의 조건이나 배치가 변경되었습니다. 내 입력을 따로 복사하고 최신 조건을 확인한 뒤 다시 입력해 주세요.'
                      : same
                          ? '내 입력과 서버 값이 같습니다. 다시 저장할 필요가 없습니다.'
                          : '내 입력을 저장하면 이 well의 결과와 단위만 바뀝니다. 나머지 서버 기록은 유지됩니다.'),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('나중에 결정')),
        TextButton(
            key: const ValueKey('keep-server-result'),
            onPressed: () => Navigator.pop(context, _ResultChoice.server),
            child: Text(same ? '서버 값 사용' : '내 입력 버리고 서버 값 사용')),
        if (!same && canApply)
          FilledButton(
              key: const ValueKey('apply-draft-result'),
              onPressed: () => Navigator.pop(context, _ResultChoice.mine),
              child: Text(
                  draft.mine.resultValue == null ? '결과 삭제 반영' : '내 입력 저장')),
      ],
    ),
  );
}
