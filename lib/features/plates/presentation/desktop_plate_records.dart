part of 'plate_editor_screen.dart';

class _DesktopPlateHistory extends StatefulWidget {
  const _DesktopPlateHistory({
    required this.revisions,
    required this.currentRound,
    required this.readOnly,
  });

  final List<PlateRevision> revisions;
  final int currentRound;
  final bool readOnly;

  @override
  State<_DesktopPlateHistory> createState() => _DesktopPlateHistoryState();
}

class _DesktopPlateHistoryState extends State<_DesktopPlateHistory> {
  late PlateRevision _selected = widget.revisions.last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final revisions = widget.revisions.reversed.toList();
    if (revisions.isEmpty) return const Center(child: Text('변경 이력이 없습니다.'));
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 2,
        child: Material(
          color: colors.surface,
          child: ListView.separated(
            primary: false,
            padding: const EdgeInsets.all(12),
            itemCount: revisions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, index) {
              final revision = revisions[index];
              return ListTile(
                selected: revision == _selected,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                selectedTileColor: colors.primaryContainer,
                selectedColor: colors.onPrimaryContainer,
                title: Text(revision.summary.split('\n').first,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(_revisionDate(revision, widget.currentRound)),
                onTap: () => setState(() => _selected = revision),
              );
            },
          ),
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        flex: 3,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('변경 상세', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(_revisionDate(_selected, widget.currentRound),
                  style: theme.textTheme.bodySmall),
              const Divider(height: 32),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey(_selected.id),
                  primary: false,
                  child: SelectableText(_selected.summary,
                      style: theme.textTheme.bodyLarge),
                ),
              ),
              if (!widget.readOnly) ...[
                const Divider(height: 32),
                if (_selected.roundNumber != widget.currentRound)
                  const Text('종료한 회차는 읽기 전용입니다.')
                else if (_selected.snapshot == null)
                  const Text('이 변경의 이전 상태가 저장되지 않아 복원할 수 없습니다.')
                else
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, _selected),
                      icon: const Icon(Icons.restore, size: 18),
                      label: const Text('변경 직전으로 복원'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ]);
  }
}

class _DesktopPlateExport extends StatelessWidget {
  const _DesktopPlateExport({
    required this.exportText,
    required this.fileName,
    required this.documentExchangeService,
  });

  final String exportText;
  final String fileName;
  final DocumentExchangeService documentExchangeService;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.table_view_outlined,
                size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message: fileName,
                child: Text(fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('아래 내용 전체를 복사해 스프레드시트에 붙여넣거나 TSV 파일로 공유할 수 있습니다.'),
          const SizedBox(height: 16),
          Expanded(
            child: Material(
              color: theme.colorScheme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              child: _TsvPreview(text: exportText),
            ),
          ),
          const SizedBox(height: 16),
          _PlateExportActions(
            desktop: true,
            exportText: exportText,
            fileName: fileName,
            documentExchangeService: documentExchangeService,
          ),
        ],
      ),
    );
  }
}

/// The inner horizontal viewport is as tall as every row put together.
/// Pin its scrollbar to the visible area so it is reachable at any row.
class _TsvPreview extends StatefulWidget {
  const _TsvPreview({required this.text});

  final String text;

  @override
  State<_TsvPreview> createState() => _TsvPreviewState();
}

class _TsvPreviewState extends State<_TsvPreview> {
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      key: const ValueKey('export-horizontal-scrollbar'),
      controller: _horizontal,
      thumbVisibility: true,
      interactive: true,
      notificationPredicate: (notification) =>
          notification.metrics.axis == Axis.horizontal,
      child: SingleChildScrollView(
        primary: false,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              widget.text,
              style: const TextStyle(
                  fontFamily: 'monospace', height: 1.6, fontSize: 13),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlateExportActions extends StatefulWidget {
  const _PlateExportActions({
    required this.exportText,
    required this.fileName,
    required this.documentExchangeService,
    this.desktop = false,
  });

  final String exportText;
  final String fileName;
  final DocumentExchangeService documentExchangeService;
  final bool desktop;

  @override
  State<_PlateExportActions> createState() => _PlateExportActionsState();
}

class _PlateExportActionsState extends State<_PlateExportActions> {
  String? _feedback;

  void _notify(String message) {
    if (!mounted) return;
    if (widget.desktop) {
      setState(() => _feedback = message);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.exportText));
      _notify('Plate 내보내기 텍스트를 복사했습니다.');
    } on Object {
      _notify('복사하지 못했습니다. 클립보드 권한을 확인하세요.');
    }
  }

  Future<void> _share(BuildContext shareContext) async {
    try {
      final status = await widget.documentExchangeService.shareTextDocument(
        content: widget.exportText,
        fileName: widget.fileName,
        mimeType: 'text/tab-separated-values',
        subject: 'PlateNote Plate 내보내기',
        sharePositionOrigin: _sharePositionOrigin(shareContext),
      );
      if (status == DocumentShareStatus.dismissed) return;
      _notify(status == DocumentShareStatus.success
          ? 'Plate TSV 파일을 공유했습니다.'
          : '이 기기에서는 파일 공유를 사용할 수 없습니다.');
    } on Object catch (error) {
      _notify('Plate 파일을 공유하지 못했습니다: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = OutlinedButton.icon(
      onPressed: _copy,
      icon: const Icon(Icons.copy_outlined),
      label: Text(widget.desktop ? '전체 복사' : '복사하기'),
    );
    final share = Builder(
      builder: (context) => FilledButton.icon(
        key: const ValueKey('share-plate-file-button'),
        onPressed: () => _share(context),
        icon: const Icon(Icons.ios_share_outlined),
        label: const Text('파일 공유'),
      ),
    );
    return Row(children: [
      if (widget.desktop)
        Expanded(
            child: Semantics(liveRegion: true, child: Text(_feedback ?? ''))),
      if (widget.desktop) copy else Expanded(child: copy),
      const SizedBox(width: 8),
      if (widget.desktop) share else Expanded(child: share),
    ]);
  }
}
