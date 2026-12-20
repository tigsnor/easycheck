import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../shared/presentation/display_text.dart';
import '../../shared/presentation/mobile_input.dart';
import '../../shared/presentation/workspace_motion.dart';
import '../../shared/data/draft_journal.dart';
import '../../shared/data/recovery_store.dart';
import '../../shared/presentation/workspace_exit_guard.dart';
import '../../shared/presentation/workspace_layout.dart';
import '../../shared/presentation/workspace_form.dart';
import '../../shared/presentation/workspace_dialog.dart';
import '../experiments/domain/experiment.dart';
import '../experiments/presentation/widgets/experiment_status_badge.dart';
import '../experiments/presentation/experiment_detail_screen.dart';
import '../plates/presentation/plate_editor_screen.dart';
import 'account_templates.dart';
import 'cloud_note_repository.dart';
import 'cloud_plate_repository.dart';
import 'plate_cloud_client.dart';

part 'desktop_workspace.dart';
part 'mobile_workspace.dart';

String _errorText(Object error) =>
    error is CloudFailure ? error.message : '요청을 처리하지 못했습니다. 다시 시도해 주세요.';

String _experimentSubtitle(CloudExperiment experiment, {bool stacked = false}) {
  final date = (experiment.updatedAt ?? experiment.createdAt)?.toLocal();
  final code = experiment.id.split('-').first;
  if (date == null) return '#$code';
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${date.year}.${two(date.month)}.${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
  final separator = stacked ? '\n' : '  ·  ';
  return '$time ${experiment.updatedAt == null ? '생성' : '수정'}$separator#$code';
}

bool _matchesQuery(CloudExperiment item, String query) {
  if (item.title.toLowerCase().contains(query)) return true;
  // Short title searches like "A" should not match unrelated UUIDs.
  if (!query.startsWith('#') && query.length < 3) return false;
  final code = query.startsWith('#') ? query.substring(1) : query;
  return code.isNotEmpty && item.id.toLowerCase().startsWith(code);
}

enum _ListFilter {
  current('보관 제외'),
  all('전체 상태'),
  draft('초안', ExperimentStatus.draft),
  planned('계획됨', ExperimentStatus.planned),
  inProgress('진행 중', ExperimentStatus.inProgress),
  correcting('정정 중', ExperimentStatus.correcting),
  completed('완료', ExperimentStatus.completed),
  archived('보관함', ExperimentStatus.archived);

  const _ListFilter(this.label, [this.status]);
  final String label;
  final ExperimentStatus? status;

  String summary(String query, int count, int total) {
    final scope = query.isNotEmpty ? '검색 결과' : label;
    return '$scope $count건 / 전체 $total건';
  }

  bool includes(CloudExperiment item) => switch (this) {
        current => item.status != ExperimentStatus.archived,
        all => true,
        _ => item.status == status,
      };

  List<CloudExperiment> matching(
          List<CloudExperiment> experiments, String query) =>
      experiments.where((e) => includes(e) && _matchesQuery(e, query)).toList();
}

class _StatusMenu extends StatelessWidget {
  const _StatusMenu(this.experiments, this.filter, this.select, this.search);
  final TextEditingController search;
  final List<CloudExperiment> experiments;
  final _ListFilter filter;
  final ValueChanged<_ListFilter> select;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_ListFilter>(
        key: const ValueKey('experiment-status-filter'),
        onOpened: isNativeMobile ? dismissMobileInput : null,
        tooltip: '실험 상태별 보기 및 보관함',
        initialValue: filter,
        onSelected: select,
        itemBuilder: (_) {
          final query = search.text.trim().toLowerCase();
          final matches = _ListFilter.all.matching(experiments, query);
          return [
            for (final choice in _ListFilter.values)
              CheckedPopupMenuItem<_ListFilter>(
                key: ValueKey('filter-${choice.name}'),
                value: choice,
                checked: filter == choice,
                child: Text(
                    '${choice.label}  ${matches.where(choice.includes).length}'),
              ),
          ];
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          decoration: BoxDecoration(
            border: Border.fromBorderSide(Theme.of(context)
                    .inputDecorationTheme
                    .enabledBorder
                    ?.borderSide ??
                BorderSide(color: Theme.of(context).colorScheme.outline)),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            Icon(
                filter == _ListFilter.archived
                    ? Icons.archive_outlined
                    : Icons.filter_list,
                size: 18),
            const SizedBox(width: 6),
            Expanded(
                child: Text(filter.label,
                    style: Theme.of(context).textTheme.labelLarge)),
            const Icon(Icons.expand_more, size: 18),
          ]),
        ),
      );
}

class _EmptyExperiments extends StatelessWidget {
  const _EmptyExperiments(
      this.experiments, this.query, this.select, this.emptyLabel, this.reset);
  final List<CloudExperiment> experiments;
  final String query;
  final ValueChanged<_ListFilter> select;
  final String emptyLabel;
  final VoidCallback reset;

  @override
  Widget build(BuildContext context) {
    final matches = _ListFilter.all.matching(experiments, query);
    final archived =
        matches.isNotEmpty && matches.every(_ListFilter.archived.includes);
    return Column(children: [
      Icon(experiments.isEmpty ? Icons.auto_stories_outlined : Icons.search_off,
          size: 32, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(height: 12),
      Text(
          experiments.isEmpty && query.isEmpty
              ? emptyLabel
              : query.isEmpty
                  ? '해당 상태의 실험이 없습니다.'
                  : '검색 결과가 없습니다.',
          textAlign: TextAlign.center),
      if (matches.isNotEmpty)
        TextButton(
            onPressed: () =>
                select(archived ? _ListFilter.archived : _ListFilter.all),
            child: Text(archived
                ? '보관함에서 보기 (${matches.length})'
                : '전체 상태에서 보기 (${matches.length})')),
      if (query.isNotEmpty)
        TextButton(onPressed: reset, child: const Text('검색 조건 초기화')),
    ]);
  }
}

class _ListError extends StatelessWidget {
  const _ListError(this.message, {required this.hasItems, required this.retry});

  final String message;
  final bool hasItems;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(message, style: TextStyle(color: colors.onErrorContainer)),
              if (hasItems)
                Text('마지막 목록을 표시하고 있습니다.',
                    style: TextStyle(color: colors.onErrorContainer)),
              TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 18),
                  style: TextButton.styleFrom(
                      foregroundColor: colors.onErrorContainer),
                  onPressed: retry,
                  label: const Text('목록 다시 불러오기')),
            ],
          ),
        ),
      ),
    );
  }
}

class PlateCloudScreen extends StatefulWidget {
  const PlateCloudScreen(
      {this.createClient, this.previousRecords, this.draftStore, super.key});

  // Unowned device files stay outside the signed-in notebook.
  final Widget? previousRecords;

  final PlateCloudClient Function()? createClient;
  final RecoveryStore? draftStore;
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static bool get configured => _url.isNotEmpty && _key.isNotEmpty;

  @override
  State<PlateCloudScreen> createState() => _PlateCloudScreenState();
}

class _PlateCloudScreenState extends State<PlateCloudScreen>
    with WidgetsBindingObserver {
  bool _backgrounded = false;
  bool _publicDevice = false;
  PlateCloudClient? _client;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _showPassword = false;
  bool _validateLogin = false;
  bool _listFailed = false;
  final _title = TextEditingController();
  List<CloudExperiment> _experiments = [];
  _ListFilter _filter = _ListFilter.current;
  ({String id, Widget editor, WorkspaceExitGuard guard})? _workspace;
  final _search = TextEditingController();

  void _selectFilter(_ListFilter filter) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _filter = filter);
  }

  void _rememberNote(Experiment note,
      {required bool supportsLifecycle, bool saved = false}) {
    final index = _experiments.indexWhere((e) => e.id == note.id);
    if (index < 0) return;
    final item = _experiments[index];
    final updated = (
      id: item.id,
      title: note.title,
      createdAt: item.createdAt,
      updatedAt: saved ? note.updatedAt : item.updatedAt,
      status: supportsLifecycle ? note.status : item.status,
    );
    // Follow a visible record across a transition without resetting a search
    // the user has made in the sidebar while editing a different record.
    if (_filter.includes(item) &&
        !_filter.includes(updated) &&
        _matchesQuery(item, _search.text.trim().toLowerCase())) {
      _filter = note.status == ExperimentStatus.archived
          ? _ListFilter.archived
          : _ListFilter.current;
    }
    _experiments = [..._experiments]..[index] = updated;
  }

  bool get _useDesktop {
    // Keep the editor mounted when resizing a window mid-edit.
    if (_workspace != null) return true;
    final size = MediaQuery.sizeOf(context);
    return size.width >= WorkspaceLayout.editorWidth &&
        size.height >= 560 &&
        (kIsWeb ||
            const {
              TargetPlatform.macOS,
              TargetPlatform.linux,
              TargetPlatform.windows
            }.contains(defaultTargetPlatform));
  }

  Future<bool> _canLeave() async {
    final active = _workspace;
    if (active != null && !await active.guard.requestExit()) return false;
    return mounted;
  }

  bool _busy = false;
  String? _error;
  ({String id, String title})? _pendingCreate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.createClient == null && !PlateCloudScreen.configured) {
      _error = '서버 연결 설정이 빠진 앱입니다. 서버 주소와 공개 키가 설정된 버전을 사용해 주세요.';
      return;
    }
    try {
      _client = widget.createClient?.call() ??
          PlateCloudClient(PlateCloudScreen._url, PlateCloudScreen._key);
    } catch (e) {
      _error = _errorText(e);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _showPassword) {
      setState(() => _showPassword = false);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgrounded = true;
    } else if (state == AppLifecycleState.resumed && _backgrounded) {
      _backgrounded = false;
      // Only the list can refresh in the background. Never replace an editor
      // or interfere with a create dialog or an ongoing save.
      if (mounted &&
          !_busy &&
          _client?.signedIn == true &&
          !_useDesktop &&
          ModalRoute.of(context)?.isCurrent == true) {
        _run(_load);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client?.dispose();
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _title.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(PlateCloudClient) fn,
      {bool leaving = false}) async {
    final client = _client;
    if (_busy || client == null) return;
    if (leaving && (!await _canLeave() || !mounted || _busy)) return;
    setState(() {
      _busy = true;
      _error = null;
      _listFailed = false;
    });
    try {
      await fn(client);
    } catch (e) {
      if (mounted) _error = _errorText(e);
    } finally {
      if (mounted) {
        if (!client.signedIn && _workspace == null) {
          _search.clear();
          _filter = _ListFilter.current;
          _experiments = [];
          _pendingCreate = null;
          _title.clear();
        }
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _load(PlateCloudClient client) async {
    final List<CloudExperiment> experiments;
    try {
      experiments = await client.experiments();
    } catch (_) {
      _listFailed = true;
      rethrow;
    }
    if (!mounted) return;
    _experiments = experiments;
    if (!experiments.any((e) => e.status != null)) {
      _filter = _ListFilter.current;
    }
    // A lost create response can be confirmed by a later list refresh.
    // The next intentional creation must then get its own id, even if its
    // title happens to match.
    final pending = _pendingCreate;
    if (pending != null && experiments.any((item) => item.id == pending.id)) {
      _pendingCreate = null;
      if (_title.text.trim() == pending.title) _title.clear();
    }
  }

  void _onCredentialChanged(String _) {
    if (_validateLogin || _error != null) setState(() => _error = null);
  }

  Future<void> _signIn() async {
    if (_busy || _client == null) return;
    final missingEmail = _email.text.trim().isEmpty;
    if (missingEmail || _password.text.isEmpty) {
      setState(() {
        _error = null;
        _validateLogin = true;
      });
      final focus = missingEmail ? _emailFocus : _passwordFocus;
      focus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focus.context != null) {
          Scrollable.ensureVisible(focus.context!, alignment: .35);
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    _validateLogin = false;
    _showPassword = false;
    await _run((client) async {
      await client.signIn(_email.text.trim(), _password.text);
      if (!mounted) return;
      _password.clear();
      await _load(client);
    });
  }

  Future<void> _newExperiment(BuildContext workspaceContext) async {
    final desktop = _useDesktop;
    FocusManager.instance.primaryFocus?.unfocus();
    final original = _title.text;
    final confirmed = await showWorkspaceForm<bool>(
      workspaceContext,
      desktop: desktop,
      barrierDismissible: false,
      title: '새 실험',
      builder: (context) => WorkspaceForm(
        desktop: desktop,
        title: '새 실험',
        isDirty: () => _title.text != original,
        content: SizedBox(
            width: 400,
            child: TextField(
              autofocus: true,
              maxLength: 200,
              controller: _title,
              decoration: const InputDecoration(labelText: '새 실험 제목'),
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) Navigator.pop(context, true);
              },
            )),
        actions: [
          TextButton(
              onPressed: () => Navigator.maybePop(context),
              child: const Text('취소')),
          ValueListenableBuilder(
              valueListenable: _title,
              builder: (context, value, _) => FilledButton(
                    onPressed: value.text.trim().isEmpty
                        ? null
                        : () => Navigator.pop(context, true),
                    child: const Text('실험 만들기'),
                  )),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed == true) {
      await _create(desktop: desktop);
    } else {
      _title.text = original;
    }
  }

  Future<void> _create({required bool desktop}) => _run((client) async {
        final title = _title.text.trim();
        if (title.isEmpty) throw const CloudFailure('실험 제목을 입력해 주세요.');
        if (_pendingCreate?.title != title) {
          _pendingCreate = (id: const Uuid().v4(), title: title);
        }
        final id = _pendingCreate!.id;
        await client.create(id, title);
        if (!mounted) return;
        _title.clear();
        _pendingCreate = null;
        _search.clear();
        _filter = _ListFilter.current;
        // The insert succeeded. Keep the new entry available for retry even
        // if fetching the note fails. Always open by id, never by title.
        final created = (
          id: id,
          title: title,
          createdAt: null,
          updatedAt: null,
          status: _experiments.any((e) => e.status != null)
              ? ExperimentStatus.draft
              : null
        );
        _experiments = [
          created,
          for (final item in _experiments)
            if (item.id != id) item,
        ];
        if (desktop) {
          await _load(client);
          if (!mounted) return;
        }
        await _loadEditor(client, created, desktop: desktop);
      }, leaving: desktop);

  Future<void> _returnHome() => _run((client) async {
        FocusManager.instance.primaryFocus?.unfocus();
        ScaffoldMessenger.of(context).clearSnackBars();
        _workspace = null;
        if (client.signedIn) await _load(client);
      }, leaving: true);

  Future<void> _signOut() => _run((client) async {
        _workspace = null;
        ScaffoldMessenger.of(context).clearSnackBars();
        _email.clear();
        _password.clear();
        _title.clear();
        _experiments = [];
        _pendingCreate = null;
        await client.signOut();
      }, leaving: true);

  Future<void> _open(CloudExperiment experiment, {bool desktop = false}) =>
      _run((client) async {
        FocusManager.instance.primaryFocus?.unfocus();
        await _loadEditor(client, experiment, desktop: desktop);
      }, leaving: desktop);

  Future<void> _loadEditor(PlateCloudClient client, CloudExperiment experiment,
      {required bool desktop}) async {
    final noteRepository =
        CloudNoteRepository(client: client, experimentId: experiment.id);
    final note = await noteRepository.loadExperiment();
    if (!mounted) return;
    final plateRepository = CloudPlateRepository(
      client: client,
      experimentId: experiment.id,
      experimentTitle: note?.title ?? experiment.title,
    );
    final hasSharedPlate = note != null || await plateRepository.prepare();
    if (!mounted) return;
    final guard = desktop && hasSharedPlate ? WorkspaceExitGuard() : null;
    final templates =
        AccountTemplates.forSession(client, publicDevice: _publicDevice);
    // Only a verified project/user scope may select a recovery bucket.
    // Public sessions cannot even enumerate earlier private drafts.
    final scope = _publicDevice ? null : client.templateScope;
    final generation = client.sessionGeneration;
    final recovery = scope == null || !client.signedIn
        ? null
        : DraftJournal(
            scope: scope,
            experimentId: experiment.id,
            kind: note == null ? 'plate' : 'note',
            store: widget.draftStore,
            isActive: () =>
                client.signedIn &&
                client.sessionGeneration == generation &&
                client.templateScope == scope,
          );
    final Widget editor;
    if (note != null) {
      void remember(Experiment value, {bool saved = false}) {
        if (!mounted) return;
        setState(() => _rememberNote(value,
            supportsLifecycle: noteRepository.supportsLifecycle, saved: saved));
      }

      remember(note);
      editor = ExperimentDetailScreen(
        key: ObjectKey(noteRepository),
        exitGuard: guard,
        accountAttachments: CloudAttachmentStore(client, experiment.id),
        experiment: note,
        recovery: recovery,
        onChanged: (updated) async {
          await noteRepository.saveExperiment(updated);
          remember(updated, saved: true);
        },
        onReviewedCompletion: noteRepository.supportsLifecycle
            ? (updated, plate) async {
                await noteRepository.saveExperiment(updated,
                    reviewedPlateRevision: plateRepository.revisionOf(plate));
                remember(updated, saved: true);
              }
            : null,
        reloadFromServer: () async {
          final updated = await noteRepository.reloadExperiment();
          remember(updated);
          return updated;
        },
        plateRepository: plateRepository,
        plateTemplateRepository: templates,
      );
    } else if (hasSharedPlate) {
      editor = PlateEditorScreen(
        key: ObjectKey(plateRepository),
        exitGuard: guard,
        experimentId: experiment.id,
        experimentTitle: experiment.title,
        repository: plateRepository,
        templateRepository: templates,
        recovery: recovery,
        cloudSync: true,
      );
    } else {
      editor = _CloudPlate(client: client, experiment: experiment);
    }
    if (guard != null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      _workspace = (id: experiment.id, editor: editor, guard: guard);
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => editor));
    if (!mounted) return;
    if (!client.signedIn) {
      _error = '세션이 만료되었습니다. 다시 로그인해 주세요.';
    } else {
      await _load(client);
    }
  }

  List<Widget> _loginFields() => [
        Semantics(
            header: true,
            child: Text('이메일로 로그인',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontSize: 22, fontWeight: FontWeight.w700))),
        const SizedBox(height: 8),
        Text('휴대폰과 PC에서 같은 실험 노트를 이어서 작성하세요.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        AutofillGroup(
            child: Column(children: [
          TextField(
              controller: _email,
              focusNode: _emailFocus,
              onChanged: _onCredentialChanged,
              autocorrect: false,
              enabled: _client != null && !_busy,
              autofillHints: const [AutofillHints.username],
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                  labelText: '이메일',
                  errorMaxLines: 2,
                  errorText: _validateLogin && _email.text.trim().isEmpty
                      ? '이메일을 입력해 주세요.'
                      : null)),
          const SizedBox(height: 16),
          TextField(
              textInputAction: mobileDone,
              controller: _password,
              enabled: _client != null && !_busy,
              autofillHints: const [AutofillHints.password],
              focusNode: _passwordFocus,
              onChanged: _onCredentialChanged,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: !_showPassword,
              decoration: InputDecoration(
                  labelText: '비밀번호',
                  errorMaxLines: 2,
                  errorText: _validateLogin && _password.text.isEmpty
                      ? '비밀번호를 입력해 주세요.'
                      : null,
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? '비밀번호 숨기기' : '비밀번호 보기',
                    icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _showPassword = !_showPassword),
                  )),
              onSubmitted: (_) => _signIn()),
        ])),
        const SizedBox(height: 8),
        CheckboxListTile(
          key: const ValueKey('public-device'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _publicDevice,
          onChanged: _busy
              ? null
              : (value) => setState(() => _publicDevice = value == true),
          title: const Text('공용 기기'),
          subtitle: Text('개인 템플릿과 미저장 초안을 이 기기에서 읽거나 저장하지 않습니다.',
              style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Semantics(
              liveRegion: true,
              child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)))),
        FilledButton(
            style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                visualDensity: VisualDensity.standard),
            onPressed: _busy ? null : _signIn,
            child: _busy ? const Text('로그인 중…') : const Text('로그인')),
      ];

  Widget _login({required bool desktop}) => Scaffold(
        body: SafeArea(
            child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: isNativeMobile
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : null,
            padding: EdgeInsets.all(desktop ? 32 : 16),
            child: SizedBox(
                width: 444,
                child: Card(
                    child: Padding(
                  padding: EdgeInsets.all(desktop ? 36 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                              fit: BoxFit.scaleDown, child: _ProductName())),
                      const SizedBox(height: 32),
                      if (_busy) const LinearProgressIndicator(),
                      if (_client == null && _error != null)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error)))),
                      if (_client != null) ..._loginFields(),
                      if (widget.previousRecords case final records?) ...[
                        const SizedBox(height: 20),
                        const Divider(),
                        TextButton.icon(
                          key: const ValueKey('open-previous-records'),
                          onPressed: _busy
                              ? null
                              : () {
                                  FocusScope.of(context).unfocus();
                                  setState(() {
                                    _password.clear();
                                    _showPassword = false;
                                    _validateLogin = false;
                                  });
                                  Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                          builder: (_) => records));
                                },
                          icon: const Icon(Icons.history),
                          label: const Text('이전 기기 기록 열기'),
                        ),
                      ],
                    ],
                  ),
                ))),
          ),
        )),
      );

  @override
  Widget build(BuildContext context) {
    final signedIn = _client?.signedIn == true;
    if (_useDesktop) {
      return Theme(
        data: _desktopTheme(Theme.of(context)),
        child: signedIn || _workspace != null
            ? _DesktopWorkspace(
                editor: _workspace?.editor,
                activeId: _workspace?.id,
                email: _email.text.trim(),
                search: _search,
                experiments: _experiments,
                filter: _filter,
                onFilter: _selectFilter,
                busy: _busy,
                listFailed: _listFailed && signedIn,
                error: signedIn
                    ? _error
                    : '세션이 만료되었습니다. 입력한 내용을 확인한 뒤 로그아웃하고 다시 로그인해 주세요.',
                onRefresh: () => _run(_load),
                onSignOut: _signOut,
                onHome: _returnHome,
                onNew: _newExperiment,
                onOpen: (item) => _open(item, desktop: true),
              )
            : _login(desktop: true),
      );
    }
    if (!signedIn) return _login(desktop: false);
    return _MobileWorkspace(
      email: _email.text.trim(),
      search: _search,
      experiments: _experiments,
      filter: _filter,
      onFilter: _selectFilter,
      busy: _busy,
      error: _error,
      listFailed: _listFailed,
      onRefresh: () => _run(_load),
      onSignOut: _signOut,
      onNew: () => _newExperiment(context),
      onOpen: _open,
    );
  }
}

class _CloudPlate extends StatefulWidget {
  const _CloudPlate({required this.client, required this.experiment});
  final PlateCloudClient client;
  final CloudExperiment experiment;
  @override
  State<_CloudPlate> createState() => _CloudPlateState();
}

class _CloudPlateState extends State<_CloudPlate> {
  Map<String, CloudResult>? _results;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final results = await widget.client.results(widget.experiment.id);
      if (mounted) _results = results;
    } catch (e) {
      if (mounted) {
        _error = _errorText(e);
        _results = null;
        if (!widget.client.signedIn &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(String well) async {
    if (_busy || _results == null) return;
    final initial = _results![well];
    final saved = await Navigator.push<CloudResult>(
        context,
        MaterialPageRoute(
          builder: (_) => _WellEditor(
              client: widget.client,
              experiment: widget.experiment,
              well: well,
              initial: initial),
        ));
    if (!mounted) return;
    if (!widget.client.signedIn) {
      Navigator.pop(context);
      return;
    }
    if (saved != null) {
      setState(() => _results![well] = saved);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text('$well 서버 저장 완료'), showCloseIcon: true));
    } else {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(widget.experiment.title.orPlaceholder('제목 미입력')),
            actions: [
              IconButton(
                  onPressed: _busy ? null : _reload,
                  tooltip: '서버에서 다시 읽기',
                  icon: const Icon(Icons.refresh)),
            ]),
        body: SafeArea(
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child:
                        ListView(padding: const EdgeInsets.all(16), children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (_error != null) Text(_error!),
                      if (_results != null) ...[
                        Text('96-well 결과 · ${_results!.length}개 입력',
                            style: Theme.of(context).textTheme.titleLarge),
                        const Text(
                            '현재 서버에서는 측정값을 입력할 수 있습니다. 세포·배지 조건은 서버 업데이트 후 사용할 수 있습니다.'),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Column(children: [
                              for (final row in 'ABCDEFGH'.split(''))
                                Row(children: [
                                  for (var col = 1; col <= 12; col++)
                                    _wellButton('$row$col')
                                ]),
                            ])),
                      ],
                    ])))),
      );

  Widget _wellButton(String well) {
    final value = _results![well];
    return SizedBox(
        width: 70,
        height: 50,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: OutlinedButton(
            onPressed: _busy ? null : () => _edit(well),
            style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: value == null
                    ? null
                    : Theme.of(context).colorScheme.secondaryContainer),
            child: Text(value == null ? well : '✓ $well',
                semanticsLabel: value == null
                    ? '$well 미입력'
                    : '$well ${value.value} ${value.unit}'),
          ),
        ));
  }
}

class _WellEditor extends StatefulWidget {
  const _WellEditor(
      {required this.client,
      required this.experiment,
      required this.well,
      required this.initial});
  final PlateCloudClient client;
  final CloudExperiment experiment;
  final String well;
  final CloudResult? initial;
  @override
  State<_WellEditor> createState() => _WellEditorState();
}

class _WellEditorState extends State<_WellEditor> {
  late CloudResult? _base;
  late final TextEditingController _value, _unit;
  bool _busy = false;
  bool _conflict = false;
  bool _allowExit = false;
  bool _confirmingExit = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _base = widget.initial;
    _value = TextEditingController(text: _base?.value.toString() ?? '');
    _unit = TextEditingController(text: _base?.unit ?? '');
  }

  @override
  void dispose() {
    _value.dispose();
    _unit.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _value.text != (_base?.value.toString() ?? '') ||
      _unit.text != (_base?.unit ?? '');

  Future<void> _confirmExit() async {
    if (_busy || _allowExit || _confirmingExit) return;
    _confirmingExit = true;
    dismissMobileInput();
    final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('입력한 값을 버릴까요?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('계속 입력')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('버리고 닫기'))
              ],
            ));
    _confirmingExit = false;
    if (mounted && discard == true) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_busy || _conflict || !widget.client.signedIn) return;
    final value = double.tryParse(_value.text.trim());
    if (value == null || !value.isFinite) {
      setState(() => _error = '유한한 숫자를 입력해 주세요.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.client.save(widget.experiment.id, widget.well,
          value, _unit.text.trim(), _base?.revision ?? 0);
      if (mounted) {
        _allowExit = true;
        Navigator.pop(context, saved);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _errorText(e);
          _conflict = e is CloudFailure && e.conflict;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final rows = await widget.client.results(widget.experiment.id);
      if (!mounted) return;
      final current = rows[widget.well];
      dismissMobileInput();
      final accept = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('${widget.well} 서버 기록 확인'),
                content: Text(
                    '서버 값  ${current == null ? '미입력' : '${current.value} ${current.unit}'}\n내 입력  ${_value.text} ${_unit.text}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('서버 값 사용')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('내 입력으로 계속'))
                ],
              ));
      if (!mounted || accept == null) return;
      if (!accept) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _base = current;
        _error = null;
        _conflict = false;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<CloudResult>(
        canPop: _allowExit || (!_busy && !_dirty),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmExit();
        },
        child: Scaffold(
          appBar: AppBar(title: Text('${widget.well} 결과')),
          body: SafeArea(
              child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: ListView(
                          keyboardDismissBehavior: isNativeMobile
                              ? ScrollViewKeyboardDismissBehavior.onDrag
                              : null,
                          padding: const EdgeInsets.all(20),
                          children: [
                            Text(
                                widget.experiment.title.orPlaceholder('제목 미입력'),
                                style: Theme.of(context).textTheme.titleMedium),
                            TextField(
                                textInputAction: mobileNext,
                                controller: _value,
                                enabled: !_busy,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                    labelText: '측정값', hintText: '예: 0.25'),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true, signed: true)),
                            TextField(
                                textInputAction: mobileDone,
                                controller: _unit,
                                enabled: !_busy,
                                maxLength: 64,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                    labelText: '단위 (선택)')),
                            if (_error != null)
                              Semantics(
                                  liveRegion: true,
                                  child: Text(_error!,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error))),
                            if (!widget.client.signedIn)
                              OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          if (_dirty) {
                                            _confirmExit();
                                          } else {
                                            Navigator.pop(context);
                                          }
                                        },
                                  child: const Text('로그인 화면으로')),
                            if (_conflict && widget.client.signedIn)
                              OutlinedButton(
                                  onPressed: _busy ? null : _review,
                                  child: const Text('서버 값과 비교')),
                            FilledButton(
                                onPressed: _busy ||
                                        _conflict ||
                                        !widget.client.signedIn
                                    ? null
                                    : _save,
                                child: Text(_busy ? '처리 중…' : '서버에 저장')),
                          ])))),
        ),
      );
}
