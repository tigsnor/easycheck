part of 'plate_cloud_screen.dart';

const _edge = Color(0xffdce5ef);
const _tint = Color(0xffe1f4f0);

ThemeData _desktopTheme(ThemeData base) {
  const actionSize = Size(0, 40);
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
    ),
    textTheme: base.textTheme.copyWith(
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 14),
      labelMedium: base.textTheme.labelMedium?.copyWith(fontSize: 13),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 13),
      titleLarge: base.textTheme.titleLarge
          ?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
            minimumSize: const WidgetStatePropertyAll(actionSize),
            padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 16)))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
            minimumSize: const WidgetStatePropertyAll(actionSize),
            padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 12)))),
    textButtonTheme: TextButtonThemeData(
        style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(
            minimumSize: const WidgetStatePropertyAll(actionSize),
            padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10)))),
    iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
            minimumSize: const Size.square(40),
            shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(10))),
            iconSize: 19)),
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
    required this.listFailed,
    required this.onRefresh,
    required this.onSignOut,
    required this.onHome,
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
  final bool listFailed;
  final VoidCallback onRefresh, onSignOut, onHome;
  final ValueChanged<BuildContext> onNew;
  final ValueChanged<CloudExperiment> onOpen;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final collapsed = editor != null &&
        (width < WorkspaceLayout.sidebarWidth || enlarged && width < 1160);
    final railWidth = enlarged
        ? 288.0
        : editor == null
            ? (width / 5).clamp(224.0, 288.0)
            : math.min(width - 864, (width / 6).clamp(198.0, 270.0));
    return Scaffold(
      drawerEnableOpenDragGesture: false,
      drawer: collapsed
          ? Drawer(
              backgroundColor: Colors.white,
              child: SafeArea(
                  child: LayoutBuilder(builder: (context, constraints) {
                return SingleChildScrollView(
                  primary: false,
                  child: SizedBox(
                    height:
                        math.max(enlarged ? 680 : 480, constraints.maxHeight),
                    child: _sidebar(context, drawer: true),
                  ),
                );
              })),
            )
          : null,
      body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
        return SingleChildScrollView(
          primary: false,
          child: SizedBox(
            height: math.max(560.0, constraints.maxHeight),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColoredBox(
                      color: Colors.white,
                      child: SizedBox(
                        height: collapsed ? 48 : 56,
                        child: Row(children: [
                          if (collapsed)
                            IconButton(
                                key: const ValueKey('workspace-list'),
                                tooltip: '실험 목록 열기',
                                onPressed: () =>
                                    Scaffold.of(context).openDrawer(),
                                icon: const Icon(Icons.menu))
                          else
                            const SizedBox(width: 20),
                          if (editor != null && width < 600)
                            IconButton(
                              key: const ValueKey('workspace-home'),
                              tooltip: '실험 홈',
                              onPressed: busy ? null : onHome,
                              icon: const Icon(Icons.home_outlined),
                            ),
                          Expanded(
                            child: Row(children: [
                              const Flexible(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _ProductName()),
                              ),
                              if (editor != null && width >= 600) ...[
                                const SizedBox(width: 16),
                                TextButton.icon(
                                  key: const ValueKey('workspace-home'),
                                  onPressed: busy ? null : onHome,
                                  icon:
                                      const Icon(Icons.home_outlined, size: 18),
                                  label: const Text('실험 홈'),
                                ),
                              ],
                            ]),
                          ),
                          if (width >= 600)
                            Flexible(
                                child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                  const Icon(Icons.account_circle_outlined,
                                      size: 18),
                                  const SizedBox(width: 8),
                                  Flexible(
                                      child: Text(email,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis)),
                                ])),
                          const SizedBox(width: 8),
                          TextButton(
                              onPressed: busy ? null : onSignOut,
                              child: const Text('로그아웃')),
                          const SizedBox(width: 8),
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
                        if (!collapsed) ...[
                          SizedBox(
                              width: railWidth,
                              child: Material(
                                  color: Colors.white,
                                  child: _sidebar(context))),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(
                            key: const ValueKey('workspace-editor'),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (listFailed && error != null)
                                    Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: _ListError(error!,
                                            hasItems: experiments.isNotEmpty,
                                            retry: busy ? null : onRefresh))
                                  else if (error != null)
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
        );
      })),
    );
  }

  Widget _sidebar(BuildContext context, {bool drawer = false}) {
    void closeList() {
      if (drawer) Scaffold.of(context).closeDrawer();
    }

    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (drawer)
            Row(children: [
              Expanded(
                  child: Text(email,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(
                  tooltip: '실험 목록 닫기',
                  onPressed: closeList,
                  icon: const Icon(Icons.close)),
            ]),
          Row(children: [
            const Expanded(
                child: Text('내 실험',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            if (editor != null)
              IconButton.filled(
                key: const ValueKey('workspace-create'),
                tooltip: '새 실험 만들기',
                onPressed: busy
                    ? null
                    : () {
                        closeList();
                        onNew(context);
                      },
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
                      labelText: '제목 또는 코드 검색',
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
            _StatusMenu(experiments, filter, onFilter, search),
          Row(children: [
            Expanded(
                child: ValueListenableBuilder(
              valueListenable: search,
              builder: (context, value, _) {
                final query = value.text.trim().toLowerCase();
                final count = filter.matching(experiments, query).length;
                if (experiments.isEmpty && (listFailed || busy)) {
                  return const SizedBox.shrink();
                }
                return Semantics(
                    liveRegion: true,
                    child: Text(
                        filter.summary(query, count, experiments.length),
                        style: Theme.of(context).textTheme.bodySmall));
              },
            )),
            IconButton(
                onPressed: busy ? null : onRefresh,
                tooltip: '실험 목록 새로고침',
                icon: const Icon(Icons.refresh)),
          ]),
          Expanded(
              child: WorkspaceFeedback(
                  change: filter,
                  child: ValueListenableBuilder(
                      valueListenable: search,
                      builder: (context, value, _) {
                        final query = value.text.trim().toLowerCase();
                        final items = filter.matching(experiments, query);
                        if (items.isEmpty) {
                          if (experiments.isEmpty && (listFailed || busy)) {
                            return const SizedBox.shrink();
                          }
                          return SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 20),
                              child: _EmptyExperiments(
                                  experiments, query, onFilter, '등록한 실험이 없습니다.',
                                  () {
                                search.clear();
                                onFilter(_ListFilter.current);
                              }));
                        }
                        return ListView.builder(
                          key: ValueKey((query, filter)),
                          itemCount: items.length,
                          itemBuilder: (context, i) {
                            final item = items[i];
                            final active = activeId == item.id;
                            return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Material(
                                  color: active ? _tint : Colors.white,
                                  animationDuration: WorkspaceMotion.duration(
                                      context, WorkspaceMotion.confirmation),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Semantics(
                                      selected: active,
                                      button: true,
                                      child: InkWell(
                                        key: ValueKey(
                                            'workspace-open-${item.id}'),
                                        onTap: busy || active
                                            ? null
                                            : () {
                                                closeList();
                                                onOpen(item);
                                              },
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
                                                    color: active
                                                        ? primary
                                                        : null),
                                                const SizedBox(width: 7),
                                                Expanded(
                                                    child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                      _SidebarTitle(item.title,
                                                          active: active),
                                                      if (item.status
                                                          case final status?) ...[
                                                        const SizedBox(
                                                            height: 4),
                                                        ExperimentStatusBadge(
                                                            status),
                                                      ],
                                                      const SizedBox(height: 4),
                                                      Text(
                                                          _experimentSubtitle(
                                                              item,
                                                              stacked: true),
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .bodySmall),
                                                    ])),
                                              ]),
                                        ),
                                      )),
                                ));
                          },
                        );
                      }))),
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

  Widget _welcome(BuildContext context) {
    final theme = Theme.of(context);
    if (experiments.isEmpty && (listFailed || busy)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ValueListenableBuilder(
          valueListenable: search,
          builder: (context, value, _) {
            final query = value.text.trim().toLowerCase();
            final matches = _ListFilter.all.matching(experiments, query);
            final items = matches.where(filter.includes).toList();
            final first = experiments.isEmpty;
            final showAll = query.isNotEmpty || filter != _ListFilter.current;
            final visible = showAll ? items : items.take(3).toList();
            final quick = [
              for (final choice in [
                _ListFilter.inProgress,
                _ListFilter.draft,
                _ListFilter.planned,
                _ListFilter.correcting,
                _ListFilter.completed,
                _ListFilter.archived
              ])
                if (choice == filter || matches.any(choice.includes)) choice,
            ];
            return CustomScrollView(
              key: ValueKey((query, filter)),
              primary: false,
              slivers: [
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(28, 32, 28, 0),
                    sliver: SliverList.list(children: [
                      Row(children: [
                        Expanded(
                            child: Semantics(
                                header: true,
                                child: Text(
                                    first ? '첫 실험을 시작하세요' : '실험 노트 이어쓰기',
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                            fontWeight: FontWeight.w700)))),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                            key: const ValueKey('workspace-create'),
                            onPressed: busy ? null : () => onNew(context),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('새 실험 만들기')),
                      ]),
                      const SizedBox(height: 20),
                      if (first)
                        const Text(
                            '실험을 만들면 같은 계정으로 휴대폰과 PC에서 노트와 Plate를 함께 볼 수 있습니다.')
                      else ...[
                        if (quick.isNotEmpty) ...[
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            for (final choice in quick)
                              FilterChip(
                                key: ValueKey('quick-${choice.name}'),
                                label: Text(
                                    '${choice.label}  ${matches.where(choice.includes).length}'),
                                selected: filter == choice,
                                onSelected: (selected) => onFilter(
                                    selected ? choice : _ListFilter.current),
                              ),
                          ]),
                          const SizedBox(height: 16),
                        ],
                        Text(
                            query.isNotEmpty
                                ? '검색 결과 · ${items.length}건'
                                : showAll
                                    ? '${filter.label} · ${items.length}건'
                                    : '최근 실험',
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 12),
                        if (items.isEmpty)
                          const Text('표시할 실험이 없습니다. 검색어나 상태 필터를 확인하세요.'),
                      ],
                    ])),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  sliver: SliverList.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) =>
                        _recentItem(context, visible[index]),
                  ),
                ),
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
                    sliver: SliverToBoxAdapter(
                        child: visible.length < items.length
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                    onPressed: () => onFilter(_ListFilter.all),
                                    icon: const Icon(Icons.arrow_forward,
                                        size: 18),
                                    iconAlignment: IconAlignment.end,
                                    label: Text(
                                        '보관함 포함 전체 보기 (${experiments.length})')))
                            : null)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _recentItem(BuildContext context, CloudExperiment item) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('recent-open-${item.id}'),
        onTap: busy ? null : () => onOpen(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(children: [
            Icon(Icons.article_outlined,
                color: theme.colorScheme.primary, size: 22),
            const SizedBox(width: 16),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(item.title,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text(_experimentSubtitle(item),
                      style: theme.textTheme.bodySmall),
                ])),
            if (item.status case final status?) ...[
              const SizedBox(width: 12),
              ExperimentStatusBadge(status),
            ],
            const SizedBox(width: 12),
            const Icon(Icons.chevron_right, size: 20),
          ]),
        ),
      ),
    );
  }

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

/// Keep the distinguishing date or run number at the end of long titles.
class _SidebarTitle extends StatelessWidget {
  const _SidebarTitle(this.title, {required this.active});
  final String title;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
        color: active ? Theme.of(context).colorScheme.primary : null,
        fontSize: 14,
        fontWeight: FontWeight.w600);
    return Tooltip(
      message: title,
      excludeFromSemantics: true,
      child: LayoutBuilder(builder: (context, constraints) {
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 2,
        );
        bool fits(String text) {
          painter.text = TextSpan(text: text, style: style);
          painter.layout(maxWidth: constraints.maxWidth);
          return !painter.didExceedMaxLines;
        }

        var label = title;
        if (!fits(title)) {
          final chars = title.characters;
          var low = 0;
          var high = chars.length - 1;
          label = '…';
          while (low <= high) {
            final length = (low + high) ~/ 2;
            final tail = math.min(10, (length + 1) ~/ 2);
            final candidate =
                '${chars.take(length - tail)}…${chars.takeLast(tail)}';
            if (fits(candidate)) {
              label = candidate;
              low = length + 1;
            } else {
              high = length - 1;
            }
          }
        }
        painter.dispose();
        return Text(label, semanticsLabel: title, style: style, maxLines: 2);
      }),
    );
  }
}
