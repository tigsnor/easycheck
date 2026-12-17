part of 'plate_editor_screen.dart';

/// The failed edit and an interrupted editor use the same comparison. Raw
/// incomplete input is copy-only and can never be coerced to a result of 0.
class _PlateCheckpoint {
  const _PlateCheckpoint(this.label, this.fence, this.patch, {this.raw = ''});
  final String label, fence, raw;
  final PlateRecovery? patch;

  Map<String, Object?> toJson() => {
        'label': label,
        'fence': fence,
        if (patch != null) 'patch': patch!.toJson(),
        if (raw.isNotEmpty) 'raw': raw,
      };

  static _PlateCheckpoint? read(RecoveryDraft draft, String experimentId) {
    try {
      final data = draft.data;
      final patch = data['patch'] == null
          ? null
          : PlateRecovery.fromJson(data['patch'] as Map<String, Object?>);
      if (patch != null && patch.experimentId != experimentId) return null;
      return _PlateCheckpoint(
          data['label'] as String, data['fence'] as String, patch,
          raw: data['raw'] as String? ?? '');
    } on Object {
      return null;
    }
  }
}

Plate _cellEdit(
        Plate plate, Set<WellPosition> positions, CellConditionDraft draft) =>
    plate.copyWith(wells: [
      for (final well in plate.wells)
        positions.contains(well.position)
            ? well.copyWith(cellCondition: draft.applyTo(well.cellCondition))
            : well,
    ]);

Plate _mediumEdit(
        Plate plate, Set<WellPosition> positions, AssayConditionDraft draft) =>
    plate.copyWith(wells: [
      for (final well in plate.wells)
        positions.contains(well.position)
            ? well.copyWith(assayCondition: draft.applyTo(well.assayCondition))
            : well,
    ]);

extension _PlateRecoveryReview on _PlateEditorScreenState {
  String get _recoveryFence {
    final repository = widget.repository;
    return repository is PlateRecoveryScope
        ? (repository as PlateRecoveryScope).recoveryFence
        : 'active';
  }

  _PlateCheckpoint? _checkpoint(Plate base, Plate after, String label) {
    final patch = PlateRecovery.capture(base, after);
    return patch == null
        ? null
        : _PlateCheckpoint(label, _recoveryFence, patch);
  }

  void _trackCells(Plate base, Set<WellPosition> positions,
          CellConditionDraft? draft, String raw) =>
      _trackPlateInput(
          base,
          draft == null ? null : _cellEdit(base, positions, draft),
          '세포 조건 · ${positions.length}칸',
          raw,
          positions: positions);

  void _trackMedium(Plate base, Set<WellPosition> positions,
          AssayConditionDraft? draft, String raw) =>
      _trackPlateInput(
          base,
          draft == null ? null : _mediumEdit(base, positions, draft),
          '배지 조건 · ${positions.length}칸',
          raw,
          positions: positions);

  void _trackResult(Well well, String input, String unit, bool dirty) {
    final plate = _plate;
    if (widget.recovery == null || plate == null || !mounted) return;
    final value = double.tryParse(input.trim());
    unit = unit.trim();
    final valid = value != null && value.isFinite && unit.runes.length <= 64;
    _trackWell(
        plate,
        valid
            ? well.copyWith(
                resultValue: value,
                resultUnit: unit == (well.resultUnit ?? '')
                    ? well.resultUnit
                    : unit.isEmpty
                        ? null
                        : unit)
            : null,
        '${well.label} 결과',
        dirty ? '측정값  $input\n단위  $unit' : '');
  }

  void _trackWell(Plate base, Well? updated, String label, String raw) =>
      _trackPlateInput(
          base,
          updated == null
              ? null
              : base.copyWith(wells: [
                  for (final well in base.wells)
                    if (well.position == updated.position) updated else well,
                ]),
          label,
          raw);

  void _trackPlateInput(Plate base, Plate? after, String label, String raw,
      {Set<WellPosition>? positions}) {
    final journal = widget.recovery;
    if (!mounted ||
        journal == null ||
        !journal.active ||
        _readOnly ||
        !identical(base, _plate) ||
        _reviewingDraft ||
        _failedPlate != null) {
      return;
    }
    if (raw.isEmpty) {
      unawaited(journal.clear());
      return;
    }
    final change = after == null ? null : _checkpoint(base, after, label);
    final entry = change ??
        _PlateCheckpoint(label, _recoveryFence, null,
            raw: positions == null ? raw : '${positions.join(', ')}\n$raw');
    unawaited(journal.put(entry.toJson()));
  }

  Future<void> _readRecoveries() async {
    final journal = widget.recovery;
    if (journal == null) return;
    final list = await journal.pending();
    if (mounted && identical(widget.recovery, journal) && journal.active) {
      _updateRecovery(() => _recoveries = list);
    }
  }

  List<Widget> _recoveryNotices() {
    final journal = widget.recovery;
    if (journal == null || !journal.active) return const [];
    return [
      if (journal.failed.value)
        const InlineErrorPanel(
            message:
                '이 기기에서 Plate 초안을 처리하지 못했습니다. 화면을 닫기 전에 입력 내용을 복사하거나 서버 저장을 확인해 주세요.'),
      if (_recoveries.isNotEmpty && _failedPlate == null)
        Card(
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  const Icon(Icons.restore_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                      child:
                          Text('이 기기에 Plate 초안 ${_recoveries.length}개가 있습니다.')),
                  TextButton(
                      key: const ValueKey('review-plate-recovery'),
                      onPressed: _reviewingDraft || _locked || _isLoading
                          ? null
                          : _chooseDraft,
                      child: const Text('초안 확인')),
                ]))),
    ];
  }

  Future<void> _chooseDraft() async {
    if (_recoveries.length == 1) {
      await _reviewCheckpoint(entry: _recoveries.first);
      return;
    }
    const title = '이 기기의 Plate 초안';
    final entry = await showWorkspaceForm<RecoveryDraft>(context,
        desktop: _desktop,
        title: title,
        builder: (context) => WorkspaceForm(
                desktop: _desktop,
                title: title,
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final draft in _recoveries)
                    ListTile(
                        title: Text(
                            _PlateCheckpoint.read(draft, widget.experimentId)
                                    ?.label ??
                                '읽을 수 없는 초안',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        subtitle:
                            draft.corrupt ? null : Text(_draftTime(draft)),
                        onTap: () => Navigator.pop(context, draft)),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('닫기'))
                ]));
    if (mounted && entry != null) await _reviewCheckpoint(entry: entry);
  }

  void _notifyRecovery(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _reviewCheckpoint({RecoveryDraft? entry}) async {
    final live = entry == null;
    final journal = widget.recovery;
    if (_reviewingDraft ||
        _isLoading ||
        _isSaving ||
        _confirmingExit ||
        journal?.active == false ||
        (live ? _failedBatch == null : _locked)) {
      return;
    }
    final checkpoint =
        live ? _failedBatch : _PlateCheckpoint.read(entry, widget.experimentId);
    _updateRecovery(() => _reviewingDraft = true);
    try {
      // Compare against a fresh server version. The optimistic write will
      // still reject changes made while the comparison itself is open.
      await _loadPlate(refresh: true, keepConflict: live);
      if (!mounted || _loadError != null || journal?.active == false) {
        return;
      }
      final latest = _plate!;
      final patch = checkpoint?.patch;
      final items = patch?.compare(latest) ?? const <PlateRecoveryItem>[];
      final block = _readOnly
          ? '완료·보관한 실험입니다. 복사만 가능합니다.'
          : checkpoint != null && checkpoint.fence != _recoveryFence
              ? '정정 상태나 버전이 변경됐습니다. 필요한 내용을 복사해 주세요.'
              : null;
      final choice = await _showPlateReview(context,
          desktop: _desktop,
          checkpoint: checkpoint,
          entry: entry,
          items: items,
          blocked: block);
      if (!mounted || choice == null || journal?.active == false) {
        return;
      }
      if (choice.isEmpty) {
        if (live) {
          _updateRecovery(_clearFailedDraft);
          await journal?.clear();
        } else {
          await journal!.dismiss(entry);
          if (mounted) await _readRecoveries();
        }
        return;
      }
      if (entry != null && !await journal!.isCurrent(entry)) {
        _notifyRecovery('초안이 변경되었거나 삭제되었습니다. 다시 확인해 주세요.');
        if (mounted) await _readRecoveries();
        return;
      }
      if (!mounted ||
          _readOnly ||
          block != null ||
          patch == null ||
          checkpoint == null ||
          !identical(latest, _plate) ||
          checkpoint.fence != _recoveryFence ||
          journal?.active == false) {
        return;
      }
      final updated = patch.applyTo(latest, choice);
      if (updated == null) return;
      final saved = await _savePlate(updated,
          recovering: true,
          showSuccessMessage: false,
          changeSummary:
              '미저장 입력 복구 · ${choice.length}칸 · ${choice.join(', ')}');
      if (!mounted) return;
      if (!saved) {
        _notifyRecovery('저장을 확인하지 못해 초안을 유지했습니다. 최신 기록과 다시 비교해 주세요.');
        return;
      }
      final rest = patch.remaining({
        ...choice,
        for (final item in items)
          if (item.alreadySaved) item.mine.position
      });
      // Publish the remainder before deleting anything. A failed disk write
      // leaves the original intact, including already acknowledged values.
      bool replaced = rest == null;
      if (rest != null) {
        final remaining =
            _PlateCheckpoint(checkpoint.label, _recoveryFence, rest);
        final next = journal?.sibling('plate');
        await next?.put(remaining.toJson());
        replaced = next != null && next.active && !next.failed.value;
        if (!replaced && live && mounted) {
          _updateRecovery(() {
            _failedPlate = updated;
            _failedBatch = remaining;
            _saveError = const PlateWriteConflict();
          });
        }
      }
      if (replaced) {
        if (entry == null) {
          await journal?.clear();
        } else {
          await journal!.dismiss(entry);
        }
      }
      if (!mounted) return;
      await _readRecoveries();
      _notifyRecovery(rest == null
          ? '${choice.length}칸을 복구해 저장했습니다.'
          : '${choice.length}칸을 저장했습니다. 남은 초안은 다시 확인할 수 있습니다.');
    } finally {
      if (mounted) _updateRecovery(() => _reviewingDraft = false);
    }
  }
}

String _draftTime(RecoveryDraft draft) =>
    draft.updatedAt.toLocal().toString().substring(0, 16);

String _changes(PlateRecoveryItem item, Well value) {
  final a = item.before;
  final b = item.mine;
  String quantity(double? n, String? unit) =>
      n == null ? '없음' : '$n ${unit ?? ''}'.trim();
  return [
    if (a.resultValue != b.resultValue || a.resultUnit != b.resultUnit)
      value.resultValue == null && value.resultUnit != null
          ? '측정값 없음 · ${value.resultUnit}'
          : formatResultForReview(value),
    if (a.cellCondition != b.cellCondition)
      value.cellCondition?.label ?? '세포 없음',
    if (a.assayCondition != b.assayCondition)
      value.assayCondition?.label ?? '배지 없음',
    if (a.concentrationValue != b.concentrationValue ||
        a.concentrationUnit != b.concentrationUnit)
      '농도 ${quantity(value.concentrationValue, value.concentrationUnit)}',
    if (a.volumeValue != b.volumeValue || a.volumeUnit != b.volumeUnit)
      '부피 ${quantity(value.volumeValue, value.volumeUnit)}',
    if (a.groupId != b.groupId) '실험군 ${value.groupId ?? '없음'}',
    if (a.role != b.role) '역할 ${value.role.name}',
    if (a.replicateIndex != b.replicateIndex)
      '반복 ${value.replicateIndex ?? '없음'}',
    if (a.excluded != b.excluded) value.excluded ? '분석 제외' : '분석 포함',
    if (a.resultTarget != b.resultTarget)
      value.resultTarget ? '입력 대상' : '입력 대상 아님',
    if (a.note != b.note) '메모 ${value.note.isEmpty ? '없음' : value.note}',
    if (b.observations.isNotEmpty)
      if (identical(value, b))
        ...b.observations.map((o) => '관찰 메모 추가 · ${o.text}')
      else
        '관찰 메모 ${value.observations.length}건',
  ].join(' · ');
}

/// Null defers the decision, an empty selection is a confirmed discard.
Future<Set<WellPosition>?> _showPlateReview(
  BuildContext context, {
  required bool desktop,
  required _PlateCheckpoint? checkpoint,
  required RecoveryDraft? entry,
  required List<PlateRecoveryItem> items,
  required String? blocked,
}) {
  const title = 'Plate 초안 비교';
  final selected = <WellPosition>{};
  final eligible = {
    if (blocked == null)
      for (final item in items)
        if (item.canApply) item.mine.position
  };
  Future<void> discard(BuildContext context) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
                title: const Text('이 초안을 삭제할까요?'),
                content: const Text('이 기기에 남은 입력만 삭제합니다. 서버 기록은 유지됩니다.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('취소')),
                  FilledButton(
                      key: const ValueKey('confirm-discard-plate-recovery'),
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('초안 삭제')),
                ]));
    if (yes == true && context.mounted) {
      Navigator.pop(context, <WellPosition>{});
    }
  }

  Widget builder(BuildContext context) =>
      StatefulBuilder(builder: (context, update) {
        final theme = Theme.of(context);
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                  child: ListView.builder(
                primary: false,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                itemCount: items.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(checkpoint?.label ?? '읽을 수 없는 초안입니다.',
                              style: theme.textTheme.titleMedium),
                          if (entry != null && !entry.corrupt)
                            Text('이 기기에 저장 · ${_draftTime(entry)}',
                                style: theme.textTheme.bodySmall),
                          const SizedBox(height: 8),
                          if (blocked != null)
                            Text(blocked)
                          else if (items.isNotEmpty)
                            Text(
                                '${checkpoint!.patch!.roundNumber}회차 · ${items.length}칸 중 ${eligible.length}칸 복구 가능\n선택한 칸만 서버에 저장합니다. 다른 기기에서 바뀐 칸은 복사만 할 수 있습니다.'),
                          if (checkpoint != null &&
                              checkpoint.raw.isNotEmpty) ...[
                            const Text('직접 적용할 수 없는 입력입니다. 필요한 내용을 복사해 주세요.'),
                            const SizedBox(height: 12),
                            reviewValue(checkpoint.raw),
                          ],
                          if (eligible.length > 1)
                            CheckboxListTile(
                                key: const ValueKey('recover-all-wells'),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                value: selected.length == eligible.length,
                                title: const Text('복구 가능한 칸 전체 선택'),
                                onChanged: (v) => update(() {
                                      if (v == true) {
                                        selected.addAll(eligible);
                                      } else {
                                        selected.clear();
                                      }
                                    })),
                        ]);
                  }
                  final item = items[index - 1];
                  final pos = item.mine.position;
                  final enabled = eligible.contains(pos);
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(height: 22),
                        if (enabled)
                          CheckboxListTile(
                              key: ValueKey('recover-well-${pos.label}'),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text('${pos.label} 복구',
                                  style: theme.textTheme.titleSmall),
                              value: selected.contains(pos),
                              onChanged: (v) => update(() {
                                    if (v == true) {
                                      selected.add(pos);
                                    } else {
                                      selected.remove(pos);
                                    }
                                  }))
                        else
                          Text(
                              [
                                pos.label,
                                if (item.reason.isNotEmpty) item.reason
                              ].join(' · '),
                              style: theme.textTheme.titleSmall),
                        if (item.server case final server?)
                          reviewValue('서버  ·  ${_changes(item, server)}'),
                        reviewValue('내 입력  ·  ${_changes(item, item.mine)}',
                            style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600)),
                      ]);
                },
              )),
              const Divider(height: 1),
              Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child:
                      Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    TextButton(
                        key: const ValueKey('discard-plate-recovery'),
                        onPressed: () => discard(context),
                        child: const Text('초안 삭제')),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('나중에')),
                    if (eligible.isNotEmpty)
                      FilledButton(
                          key: const ValueKey('apply-plate-recovery'),
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(context, selected),
                          child: Text('선택한 ${selected.length}칸 저장')),
                  ])),
            ]);
      });
  if (desktop) {
    return showWorkspaceDialog<Set<WellPosition>>(
        context: context, title: title, maxWidth: 720, builder: builder);
  }
  return showDialog<Set<WellPosition>>(
      context: context,
      builder: (context) => Dialog.fullscreen(
          child: SafeArea(
              child: Scaffold(
                  appBar: AppBar(title: const Text(title)),
                  body: builder(context)))));
}
