part of 'plate_cloud_screen.dart';

const _edge = Color(0xffdce5ef);
const _tint = Color(0xffe1f4f0);

ThemeData _desktopTheme(ThemeData base) {
  const radius = BorderRadius.all(Radius.circular(8));
  const shape = RoundedRectangleBorder(borderRadius: radius);
  const border = OutlineInputBorder(
      borderSide: BorderSide(color: Color(0xffcbd8e5)), borderRadius: radius);
  final primary = base.colorScheme.primary;
  return base.copyWith(
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    scaffoldBackgroundColor: const Color(0xfff5f8fb),
    dividerTheme: const DividerThemeData(color: _edge, thickness: 1, space: 1),
    cardTheme: const CardThemeData(
      margin: EdgeInsets.zero,
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: _edge),
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: border,
      enabledBorder: border,
      focusedBorder:
          border.copyWith(borderSide: BorderSide(color: primary, width: 1.5)),
    ),
    textTheme: base.textTheme.copyWith(
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 12),
      titleLarge: base.textTheme.titleLarge
          ?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 38),
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 16))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 36),
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            side: const BorderSide(color: _edge))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 36),
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 10))),
    iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
            minimumSize: const Size(34, 34), shape: shape, iconSize: 19)),
  );
}

class _ProductName extends StatelessWidget {
  const _ProductName();

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(9)),
          child: const Icon(Icons.grain, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 10),
        const Text('PlateNote',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 22,
                letterSpacing: -0.7)),
      ]);
}

class _DesktopWorkspace extends StatelessWidget {
  const _DesktopWorkspace({
    required this.editor,
    required this.activeId,
    required this.email,
    required this.search,
    required this.experiments,
    required this.filter,
    required this.onFilter,
    required this.busy,
    required this.error,
    required this.onRefresh,
    required this.onSignOut,
    required this.onNew,
    required this.onOpen,
  });
  final Widget? editor;
  final String? activeId;
  final String email;
  final TextEditingController search;
  final List<CloudExperiment> experiments;
  final _ListFilter filter;
  final ValueChanged<_ListFilter> onFilter;
  final bool busy;
  final String? error;
  final VoidCallback onRefresh, onSignOut;
  final ValueChanged<BuildContext> onNew;
  final ValueChanged<CloudExperiment> onOpen;

  @override
  Widget build(BuildContext context) {
    // A narrow window must not dispose a form mid-edit. Keep an accessible
    // minimum canvas until the user finishes, scrolling only below this size.
    return Scaffold(body: LayoutBuilder(builder: (context, constraints) {
      final width = math.max(1024.0, constraints.maxWidth);
      final railWidth = math.min(width - 864, (width / 6).clamp(198.0, 270.0));
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: SizedBox(
                height: math.max(560.0, constraints.maxHeight),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ColoredBox(
                          color: Colors.white,
                          child: SizedBox(
                            height: 56,
                            child: Row(children: [
                              const SizedBox(width: 20),
                              const _ProductName(),
                              const Spacer(),
                              const Icon(Icons.account_circle_outlined,
                                  size: 18),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 420),
                                  child: Text(email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                              const SizedBox(width: 12),
                              TextButton(
                                  onPressed: busy ? null : onSignOut,
                                  child: const Text('로그아웃')),
                              const SizedBox(width: 16),
                            ]),
                          )),
                      SizedBox(
                          height: 2,
                          child: busy
                              ? const LinearProgressIndicator()
                              : const Divider()),
                      Expanded(
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                            SizedBox(
                                width: railWidth,
                                child: Material(
                                    color: Colors.white,
                                    child: _sidebar(context))),
                            const VerticalDivider(width: 1),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                  if (error != null)
                                    Semantics(
                                        liveRegion: true,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 20, vertical: 8),
                                          color: Theme.of(context)
                                              .colorScheme
                                              .errorContainer,
                                          child: Text(error!,
                                              style: TextStyle(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onErrorContainer)),
                                        )),
                                  Expanded(
                                      child: AbsorbPointer(
                                          absorbing: busy,
                                          child: ExcludeFocus(
                                            excluding: busy,
                                            child: editor ?? _welcome(context),
                                          ))),
                                ])),
                          ])),
                    ]),
              ),
            )),
      );
    }));
  }

  Widget _sidebar(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text('내 실험  ${experiments.length}',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold))),
            IconButton.filled(
              key: const ValueKey('workspace-create'),
              tooltip: '새 실험 만들기',
              onPressed: busy ? null : () => onNew(context),
              icon: const Icon(Icons.add),
            ),
          ]),
          const SizedBox(height: 14),
          ValueListenableBuilder(
              valueListenable: search,
              builder: (context, value, _) => TextField(
                    key: const ValueKey('workspace-search'),
                    controller: search,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      fillColor: const Color(0xfff5f8fb),
                      hintText: '실험 제목 검색',
                      prefixIcon: const Icon(Icons.search, size: 17),
                      prefixIconConstraints: const BoxConstraints(minWidth: 32),
                      suffixIcon: value.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: search.clear,
                              icon: const Icon(Icons.close, size: 16)),
                    ),
                  )),
          const SizedBox(height: 12),
          if (experiments.any((e) => e.status != null))
            _StatusMenu(experiments, filter, onFilter),
          Row(children: [
            Expanded(
                child: Text(
                    experiments.any((e) => e.updatedAt != null)
                        ? '최근 작업순'
                        : '생성일순',
                    style: Theme.of(context).textTheme.bodySmall)),
            IconButton(
                onPressed: busy ? null : onRefresh,
                tooltip: '실험 목록 새로고침',
                icon: const Icon(Icons.refresh)),
          ]),
          Expanded(
              child: ValueListenableBuilder(
                  valueListenable: search,
                  builder: (context, value, _) {
                    final query = value.text.trim().toLowerCase();
                    final items = filter.matching(experiments, query);
                    if (items.isEmpty) {
                      return SingleChildScrollView(
                          padding: const EdgeInsets.only(top: 20),
                          child: _EmptyExperiments(
                              experiments, query, onFilter, '등록한 실험이 없습니다.'));
                    }
                    return ListView.builder(
                      key: ValueKey((query, filter)),
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final active = activeId == item.id;
                        final date =
                            (item.updatedAt ?? item.createdAt)?.toLocal();
                        String two(int n) => n.toString().padLeft(2, '0');
                        return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Material(
                              color: active ? _tint : Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              child: Semantics(
                                  selected: active,
                                  button: true,
                                  child: InkWell(
                                    key: ValueKey('workspace-open-${item.id}'),
                                    onTap: busy || active
                                        ? null
                                        : () => onOpen(item),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 11),
                                      child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(Icons.article_outlined,
                                                size: 17,
                                                color: active ? primary : null),
                                            const SizedBox(width: 7),
                                            Expanded(
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                  Tooltip(
                                                      message: item.title,
                                                      excludeFromSemantics:
                                                          true,
                                                      child: Text(item.title,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          maxLines: 2,
                                                          style: TextStyle(
                                                              color: active
                                                                  ? primary
                                                                  : null,
                                                              fontSize: 14,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600))),
                                                  if (item.status
                                                      case final status?) ...[
                                                    const SizedBox(height: 4),
                                                    _StatusBadge(status),
                                                  ],
                                                  if (date != null) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                        '${date.year}.${two(date.month)}.${two(date.day)} ${item.updatedAt == null ? '생성' : '수정'}',
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .bodySmall
                                                            ?.copyWith(
                                                                color: active
                                                                    ? primary
                                                                    : null)),
                                                  ],
                                                ])),
                                          ]),
                                    ),
                                  )),
                            ));
                      },
                    );
                  })),
          const Divider(),
          const SizedBox(height: 6),
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  onPressed: () => _shortcuts(context),
                  icon: const Icon(Icons.keyboard_outlined, size: 18),
                  label: const Text('단축키 안내'))),
        ]));
  }

  Widget _welcome(BuildContext context) => Center(
          child: SizedBox(
        width: 480,
        child: Card(
            child: Padding(
                padding: const EdgeInsets.all(36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.auto_stories_outlined,
                        size: 36, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 20),
                    Text(experiments.isEmpty ? '첫 실험을 시작하세요' : '실험 노트 이어쓰기',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 10),
                    Text(experiments.isEmpty
                        ? '실험을 만들면 같은 계정으로 휴대폰과 PC에서 노트와 Plate를 함께 볼 수 있습니다.'
                        : '왼쪽 목록에서 실험을 선택하세요. 휴대폰에 저장한 기록이 보이지 않으면 목록을 새로고침하세요.'),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                        onPressed: busy ? null : () => onNew(context),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('새 실험 만들기')),
                  ],
                ))),
      ));

  void _shortcuts(BuildContext context) => showWorkspaceDialog<void>(
        context: context,
        expand: false,
        maxWidth: 600,
        title: '단축키 안내',
        builder: (context) => SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (keys, description) in const [
                ('Ctrl / Cmd + S', '편집 중인 노트 또는 입력값 저장'),
                ('Ctrl / Cmd + Enter', '편집한 단계 구성을 노트에 적용'),
                ('Esc', '열린 창 닫기 또는 취소'),
                ('방향키', 'Plate에서 옆 칸으로 이동'),
                ('Shift + 방향키 또는 클릭', '범위 선택'),
                ('Enter', '결과 입력 또는 저장 후 다음 칸'),
                ('Ctrl / Cmd + V', '결과 탭에서 표 붙여넣기'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(
                        flex: 4,
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: DecoratedBox(
                                decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainer,
                                    borderRadius: BorderRadius.circular(6)),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    child: Text(keys,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)))))),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: Text(description)),
                  ]),
                ),
            ],
          ),
        ),
      );
}
