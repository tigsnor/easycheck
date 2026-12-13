import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../shared/presentation/workspace_exit_guard.dart';
import '../../shared/presentation/workspace_form.dart';
import '../../shared/presentation/workspace_dialog.dart';
import '../experiments/presentation/experiment_detail_screen.dart';
import '../plates/presentation/plate_editor_screen.dart';
import 'cloud_note_repository.dart';
import 'cloud_plate_repository.dart';
import 'plate_cloud_client.dart';

part 'desktop_workspace.dart';

String _errorText(Object error) =>
    error is CloudFailure ? error.message : '요청을 처리하지 못했습니다. 다시 시도해 주세요.';

class PlateCloudScreen extends StatefulWidget {
  const PlateCloudScreen({this.createClient, super.key});

  final PlateCloudClient Function()? createClient;
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static bool get configured => _url.isNotEmpty && _key.isNotEmpty;

  @override
  State<PlateCloudScreen> createState() => _PlateCloudScreenState();
}

class _PlateCloudScreenState extends State<PlateCloudScreen> {
  PlateCloudClient? _client;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _title = TextEditingController();
  List<CloudExperiment> _experiments = [];
  ({String id, Widget editor, WorkspaceExitGuard guard})? _workspace;
  final _search = TextEditingController();

  bool get _useDesktop {
    // Keep the editor mounted when resizing a window mid-edit.
    if (_workspace != null) return true;
    final size = MediaQuery.sizeOf(context);
    return size.width >= 1024 &&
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
    if (widget.createClient == null && !PlateCloudScreen.configured) {
      _error = '클라우드 연결에 필요한 서버 주소와 공개 키를 설정해 주세요.';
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
  void dispose() {
    _client?.dispose();
    _email.dispose();
    _password.dispose();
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
    });
    try {
      await fn(client);
    } catch (e) {
      if (mounted) _error = _errorText(e);
    } finally {
      if (mounted) {
        if (!client.signedIn && _workspace == null) {
          _search.clear();
          _experiments = [];
          _pendingCreate = null;
          _title.clear();
        }
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _load(PlateCloudClient client) async {
    final experiments = await client.experiments();
    if (mounted) _experiments = experiments;
  }

  Future<void> _signIn() => _run((client) async {
        if (_email.text.trim().isEmpty || _password.text.isEmpty) {
          throw const CloudFailure('이메일과 비밀번호를 입력해 주세요.');
        }
        await client.signIn(_email.text.trim(), _password.text);
        if (!mounted) return;
        _password.clear();
        await _load(client);
      });

  Future<void> _newExperiment(BuildContext workspaceContext) async {
    final original = _title.text;
    final confirmed = await showWorkspaceForm<bool>(
      workspaceContext,
      desktop: true,
      title: '새 실험',
      builder: (context) => WorkspaceForm(
        desktop: true,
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
      await _create(desktop: true);
    } else {
      _title.text = original;
    }
  }

  Future<void> _create({bool desktop = false}) => _run((client) async {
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
        await _load(client);
        if (!mounted || !desktop) return;
        _search.clear();
        final created = _experiments.where((e) => e.id == id).firstOrNull;
        if (created != null) await _loadEditor(client, created, desktop: true);
      }, leaving: desktop);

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
    final Widget editor;
    if (note != null) {
      editor = ExperimentDetailScreen(
        key: ValueKey(experiment.id),
        exitGuard: guard,
        experiment: note,
        onChanged: (updated) async {
          await noteRepository.saveExperiment(updated);
          if (desktop && mounted) {
            setState(() {
              _experiments = [
                for (final item in _experiments)
                  if (item.id == updated.id)
                    (
                      id: item.id,
                      title: updated.title,
                      createdAt: item.createdAt,
                      updatedAt: item.updatedAt
                    )
                  else
                    item
              ];
            });
          }
        },
        reloadFromServer: noteRepository.reloadExperiment,
        plateRepository: plateRepository,
      );
    } else if (hasSharedPlate) {
      editor = PlateEditorScreen(
        key: ValueKey(experiment.id),
        exitGuard: guard,
        experimentId: experiment.id,
        experimentTitle: experiment.title,
        repository: plateRepository,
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
    } else if (note != null) {
      await _load(client);
    }
  }

  List<Widget> _loginFields() => [
        Text('이메일로 로그인', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('같은 계정으로 휴대폰과 PC에서 실험 노트와 Plate를 이어서 기록합니다.'),
        const SizedBox(height: 16),
        AutofillGroup(
            child: Column(children: [
          TextField(
              controller: _email,
              enabled: _client != null && !_busy,
              autofillHints: const [AutofillHints.username],
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '이메일')),
          if (_useDesktop) const SizedBox(height: 16),
          TextField(
              controller: _password,
              enabled: _client != null && !_busy,
              autofillHints: const [AutofillHints.password],
              obscureText: true,
              decoration: const InputDecoration(labelText: '비밀번호'),
              onSubmitted: (_) => _signIn()),
        ])),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: _client == null || _busy ? null : _signIn,
            child: const Text('로그인')),
      ];

  Widget _desktopLogin(List<Widget> fields) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: SizedBox(
                width: 444,
                child: Card(
                    child: Padding(
                  padding: const EdgeInsets.all(36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _ProductName(),
                      const SizedBox(height: 32),
                      if (_busy) const LinearProgressIndicator(),
                      if (_error != null)
                        Semantics(
                            liveRegion: true,
                            child: Text(_error!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      ...fields,
                    ],
                  ),
                ))),
          ),
        ),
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
                busy: _busy,
                error: signedIn
                    ? _error
                    : '세션이 만료되었습니다. 입력한 내용을 확인한 뒤 로그아웃하고 다시 로그인해 주세요.',
                onRefresh: () => _run(_load),
                onSignOut: _signOut,
                onNew: _newExperiment,
                onOpen: (item) => _open(item, desktop: true),
              )
            : _desktopLogin(_loginFields()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('클라우드 실험'), actions: [
        if (signedIn)
          TextButton(
              onPressed: _busy ? null : _signOut, child: const Text('로그아웃')),
      ]),
      body: SafeArea(
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(padding: const EdgeInsets.all(20), children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null)
                      Semantics(
                          liveRegion: true,
                          child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(_error!,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error)))),
                    if (!signedIn) ...[
                      ..._loginFields(),
                    ] else ...[
                      Row(children: [
                        Expanded(
                            child: Text('내 클라우드 실험',
                                style:
                                    Theme.of(context).textTheme.headlineSmall)),
                        IconButton(
                            onPressed: _busy ? null : () => _run(_load),
                            tooltip: '실험 목록 새로고침',
                            icon: const Icon(Icons.refresh)),
                      ]),
                      const Text('이 계정 전용 실험입니다. 기기에 저장된 노트는 별도로 관리합니다.'),
                      const SizedBox(height: 16),
                      TextField(
                          controller: _title,
                          enabled: !_busy,
                          maxLength: 200,
                          decoration:
                              const InputDecoration(labelText: '새 실험 제목'),
                          onSubmitted: (_) => _create()),
                      FilledButton(
                          onPressed: _busy ? null : _create,
                          child: const Text('클라우드 실험 만들기')),
                      const SizedBox(height: 16),
                      if (!_busy && _error == null && _experiments.isEmpty)
                        const Text('아직 클라우드 실험이 없습니다.'),
                      for (final experiment in _experiments)
                        ListTile(
                            title: Text(experiment.title),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _busy ? null : () => _open(experiment)),
                    ],
                  ])))),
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
        appBar: AppBar(title: Text(widget.experiment.title), actions: [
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
                          padding: const EdgeInsets.all(20),
                          children: [
                            Text(widget.experiment.title,
                                style: Theme.of(context).textTheme.titleMedium),
                            TextField(
                                controller: _value,
                                enabled: !_busy,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                    labelText: '측정값', hintText: '예: 0.25'),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true, signed: true)),
                            TextField(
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
