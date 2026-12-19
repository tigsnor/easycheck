part of 'plate_cloud_screen.dart';

class _MobileWorkspace extends StatelessWidget {
  const _MobileWorkspace({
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

  final String email;
  final TextEditingController search;
  final List<CloudExperiment> experiments;
  final _ListFilter filter;
  final ValueChanged<_ListFilter> onFilter;
  final bool busy;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onSignOut, onNew;
  final ValueChanged<CloudExperiment> onOpen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(fit: BoxFit.scaleDown, child: _ProductName()),
        actions: [
          TextButton(
              onPressed: busy ? null : onSignOut, child: const Text('로그아웃')),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: busy
              ? const LinearProgressIndicator(minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: onRefresh,
              child: ValueListenableBuilder(
                valueListenable: search,
                builder: (context, value, _) {
                  return WorkspaceFeedback(
                      change: filter,
                      child: _experimentList(
                          context, value.text.trim().toLowerCase()));
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _experimentList(BuildContext context, String query) {
    final theme = Theme.of(context);
    final items = filter.matching(experiments, query);
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: 1 + items.length,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _header(context, query, items.length);
        }
        final item = items[index - 1];
        return Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 10),
          elevation: 0,
          child: ListTile(
            key: ValueKey('mobile-open-${item.id}'),
            title: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(item.title,
                    style: theme.textTheme.titleMedium?.copyWith(fontSize: 15)),
                if (item.status case final status?)
                  ExperimentStatusBadge(status),
              ],
            ),
            subtitle: Text(_experimentSubtitle(item),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy ? null : () => onOpen(item),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, String query, int count) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.cloud_outlined,
              size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text('내 실험',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontSize: 20, fontWeight: FontWeight.w700))),
          IconButton(
            onPressed: busy ? null : onRefresh,
            tooltip: '실험 목록 새로고침',
            icon: const Icon(Icons.refresh),
          ),
          FilledButton.icon(
            key: const ValueKey('mobile-create'),
            onPressed: busy ? null : onNew,
            icon: const Icon(Icons.add),
            label: const Text('새 실험'),
          ),
        ]),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(error!,
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          ),
        if (experiments.isNotEmpty || search.text.isNotEmpty) ...[
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('mobile-experiment-search'),
            controller: search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '실험 제목 검색',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '검색어 지우기',
                      onPressed: search.clear,
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
          if (experiments.any((e) => e.status != null)) ...[
            const SizedBox(height: 10),
            _StatusMenu(experiments, filter, onFilter),
          ],
          const SizedBox(height: 16),
        ],
        if (count > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(filter.summary(query, count, experiments.length),
                style: theme.textTheme.labelLarge),
          )
        else if (!busy && error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: _EmptyExperiments(experiments, query, onFilter,
                '새 실험을 만들면 같은 계정으로 PC에서도 이어서 기록할 수 있습니다.'),
          ),
      ],
    );
  }
}
