part of 'plate_editor_screen.dart';

extension _MeasurementRounds on _PlateEditorScreenState {
  Widget? _roundControls(Plate plate) {
    if (!plate.hasMultipleRounds &&
        (widget.readOnly || !plate.hasMeasurements)) {
      return null;
    }
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, space) {
      final title = Tooltip(
        message: plate.roundTitle,
        child: Text(plate.roundTitle,
            key: const ValueKey('current-round'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary)),
      );
      final actions = Wrap(spacing: 4, children: [
        if (plate.hasMultipleRounds)
          TextButton.icon(
            key: const ValueKey('compare-rounds'),
            icon: const Icon(Icons.compare_arrows, size: 18),
            label: const Text('회차 비교'),
            onPressed: _locked
                ? null
                : () => showRoundComparison(
                      context,
                      plate: plate,
                      desktop: _desktop,
                      initialPosition: _selectedPositions.length == 1
                          ? _selectedPosition
                          : null,
                    ),
          ),
        if (!widget.readOnly && plate.hasMeasurements)
          TextButton.icon(
            key: const ValueKey('new-round'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('새 회차'),
            onPressed: _locked ? null : () => _startRound(plate),
          ),
      ]);
      final narrow = space.maxWidth <
          MediaQuery.textScalerOf(context)
              .scale(plate.hasMultipleRounds ? 310 : 200);
      return narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, actions])
          : Row(children: [Expanded(child: title), actions]);
    });
  }

  Future<void> _startRound(Plate plate) async {
    if (_locked || widget.readOnly || !plate.hasMeasurements) return;
    final next = plate.roundNumber + 1;
    final count = plate.wells.where((w) => w.resultValue != null).length;
    final missing = plate.missingResults();
    var confirmedMissing = false;
    var draft = '';
    final title = '$next회차 시작';
    final label = await showWorkspaceForm<String>(
      context,
      title: title,
      desktop: _desktop,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(builder: (context, update) {
        final tooLong = draft.trim().runes.length > 60;
        return WorkspaceDraftGuard(
          isDirty: () => draft.trim().isNotEmpty,
          child: WorkspaceForm(
            desktop: _desktop,
            title: title,
            content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${plate.roundTitle} 결과 $count칸을 보관합니다.',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    const Text('이전 회차는 조회와 비교만 가능하며, 시작 후에는 되돌릴 수 없습니다.'),
                    const SizedBox(height: 8),
                    Text(
                        '새 회차는 측정값을 비우고 조건과 단위, 메모, 분석 기준, 제외 상태(${plate.resultProgress.excluded}칸)를 유지합니다.'),
                    if (missing.isNotEmpty)
                      CheckboxListTile(
                        key: const ValueKey('accept-missing-results'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: confirmedMissing,
                        title: Text('미입력 ${missing.length}칸을 그대로 두고 진행'),
                        subtitle: Text(missing.map((w) => w.label).join(', ')),
                        onChanged: (value) =>
                            update(() => confirmedMissing = value ?? false),
                      ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('round-name'),
                      maxLength: 60,
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(RegExp(r'[\r\n\t]'))
                      ],
                      decoration: InputDecoration(
                        errorText: tooLong ? '회차 이름을 더 짧게 입력해 주세요.' : null,
                        labelText: '회차 이름 (선택)',
                        hintText: '예) 오후 측정',
                        helperText: '시작 시각은 자동으로 기록됩니다.',
                        helperMaxLines: 2,
                      ),
                      onChanged: (value) => update(() => draft = value),
                    ),
                  ],
                )),
            actions: [
              TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('취소')),
              FilledButton(
                key: const ValueKey('confirm-new-round'),
                onPressed: tooLong || (missing.isNotEmpty && !confirmedMissing)
                    ? null
                    : () => Navigator.pop(context, draft.trim()),
                child: Text(title),
              ),
            ],
          ),
        );
      }),
    );
    if (!mounted ||
        label == null ||
        widget.readOnly ||
        _locked ||
        !identical(plate, _plate)) {
      return;
    }
    final updated =
        plate.startNextRound(label: label, startedAt: DateTime.now());
    await _savePlate(updated,
        changeSummary:
            '${updated.roundTitle} 시작 · ${plate.roundNumber}회차 결과 $count칸 보관 · 미입력 ${missing.length}칸',
        successMessage: '${updated.roundTitle} 시작 · 이전 기록은 회차 비교에서 확인하세요.');
  }

  Widget _analysisRoundPicker(
      Plate current, int number, ValueChanged<int> select) {
    return Row(children: [
      const Text('분석 회차'),
      const SizedBox(width: 12),
      Expanded(
          child: DropdownButton<int>(
        key: const ValueKey('analysis-round'),
        value: number,
        isExpanded: true,
        itemHeight: null,
        items: [
          for (int i = current.roundNumber; i >= 1; i--)
            DropdownMenuItem(
              value: i,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                    '${current.roundAt(i).roundTitle} · ${i == current.roundNumber ? '현재' : '읽기 전용'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) select(value);
        },
      )),
    ]);
  }
}
