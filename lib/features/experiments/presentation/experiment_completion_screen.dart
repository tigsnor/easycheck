import 'package:flutter/material.dart';

import '../../../shared/presentation/mobile_input.dart';
import '../../plates/data/plate_repository.dart';
import '../../plates/domain/plate.dart';
import '../domain/experiment.dart';
import '../domain/experiment_completion_review.dart';

/// Returning a record approves the review; the caller persists it with completion.
class ExperimentCompletionScreen extends StatefulWidget {
  const ExperimentCompletionScreen(
      {super.key,
      required this.experiment,
      required this.repository,
      required this.onOpenWell,
      required this.onNoteChanged,
      this.desktop = false,
      this.onReviewedPlate,
      this.initialNote = ''});
  final Experiment experiment;
  final PlateRepository repository;
  final Future<void> Function(String label) onOpenWell;
  final ValueChanged<String> onNoteChanged;
  final String initialNote;
  final bool desktop;

  /// The exact snapshot used to build the confirmed review, not a fresh read.
  final ValueChanged<Plate?>? onReviewedPlate;

  @override
  State<ExperimentCompletionScreen> createState() =>
      _ExperimentCompletionScreenState();
}

class _ExperimentCompletionScreenState
    extends State<ExperimentCompletionScreen> {
  late final TextEditingController _note;
  final _noteFocus = FocusNode();
  final _noteField = GlobalKey();
  Plate? _plate;
  ExperimentCompletionReview? _review;
  Object? _error;
  String? _noteError;
  bool _loading = true;
  bool _editingWell = false;
  bool _confirmed = false;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: widget.initialNote);
    _load();
  }

  @override
  void dispose() {
    _noteFocus.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plate = await widget.repository.loadPlate(widget.experiment.id);
      if (widget.repository case PlateAccess(readOnly: true)) {
        throw const PlateRepositoryFailure(
            '다른 기기에서 실험을 완료하거나 보관했습니다. 점검을 닫고 최신 노트를 불러와 주세요.');
      }
      final review = const ExperimentCompletionReviewService()
          .review(widget.experiment, plate);
      if (mounted) {
        setState(() {
          _plate = plate;
          _review = review;
          _noteError = null;
          _loading = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    }
  }

  Future<void> _open(String label) async {
    if (_loading || _editingWell || _confirmed) return;
    _noteFocus.unfocus();
    // Leave the review static under the desktop editor. Reload only once
    // that editor closes, including when no changes were made.
    _editingWell = true;
    try {
      await widget.onOpenWell(label);
      if (mounted) {
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        await _load();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    } finally {
      _editingWell = false;
    }
  }

  void _confirm() {
    final review = _review;
    if (_confirmed ||
        _loading ||
        _editingWell ||
        _error != null ||
        review == null) {
      return;
    }
    if (review.issues.isNotEmpty && _note.text.trim().isEmpty) {
      setState(() => _noteError = '미측정·제외 등 확인 항목의 사유를 적어 주세요.');
      _noteFocus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = _noteField.currentContext;
        if (field != null) Scrollable.ensureVisible(field, alignment: 1);
      });
      return;
    }
    _confirmed = true;
    widget.onReviewedPlate?.call(_plate);
    Navigator.pop(
        context,
        [
          review.record(_note.text),
          if (_plate?.hasMultipleRounds == true) _scope(_plate!),
        ].join('\n'));
  }

  String _scope(Plate plate) => '점검 범위 · 현재 회차만 (${plate.roundTitle})';

  Widget _summary(ExperimentCompletionReview review) {
    final theme = Theme.of(context);
    final tasks = widget.experiment.tasks;
    final progress = _plate?.resultProgress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            review.issues.isEmpty
                ? '확인할 항목이 없습니다'
                : '${review.issues.length}개 항목을 확인해 주세요',
            style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (_plate?.hasMultipleRounds == true)
          Text(_scope(_plate!), style: theme.textTheme.titleSmall),
        Wrap(spacing: 16, runSpacing: 4, children: [
          if (tasks.isNotEmpty)
            Text(
                '단계 완료 ${tasks.where((t) => t.isCompleted).length}/${tasks.length}개'),
          if (progress != null) ...[
            Text('결과 입력 ${progress.entered}/${progress.target}칸'),
            Text('분석 제외 ${progress.excluded}칸'),
          ],
        ]),
        if (progress != null && progress.target + progress.excluded == 0) ...[
          const SizedBox(height: 8),
          const Text('Plate를 사용하지 않은 실험이라면 검토 메모에 사유를 남겨 주세요.'),
        ] else if (review.issues
            .any((issue) => issue.wellLabels.isNotEmpty)) ...[
          const SizedBox(height: 8),
          const Text('좌표를 눌러 해당 칸을 수정할 수 있습니다. 단계는 노트로 돌아가서 수정하세요.'),
        ],
      ],
    );
  }

  Widget _issue(CompletionReviewIssue issue) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(issue.title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(issue.message),
              if (issue.wellLabels.isNotEmpty)
                Wrap(spacing: 6, children: [
                  for (final label in issue.wellLabels)
                    ActionChip(
                        label: Text(label),
                        tooltip: '$label 수정',
                        onPressed: () => _open(label)),
                ]),
            ],
          ),
        ),
      );

  Widget _approval(ExperimentCompletionReview review) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            key: _noteField,
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              key: const ValueKey('completion-review-note'),
              controller: _note,
              focusNode: _noteFocus,
              minLines: 3,
              maxLines: 8,
              onChanged: (value) {
                widget.onNoteChanged(value);
                if (_noteError != null && value.trim().isNotEmpty) {
                  setState(() => _noteError = null);
                }
              },
              decoration: InputDecoration(
                  labelText:
                      review.issues.isEmpty ? '검토 메모 (선택)' : '검토 메모 (필수)',
                  hintText: review.issues.isEmpty ? null : '미측정·제외 등 확인 항목의 사유',
                  hintMaxLines: 2,
                  errorMaxLines: 4,
                  errorText: _noteError),
            ),
          ),
          const SizedBox(height: 12),
          // Keep this explanation separate from the editable field in the
          // accessibility tree, including when the validation error is visible.
          Semantics(
            container: true,
            child:
                const Text('점검 항목과 메모는 변경 이력에 저장됩니다. 완료 후에는 노트와 Plate가 잠깁니다.'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
              key: const ValueKey('confirm-completion-review'),
              onPressed: _confirm,
              icon: const Icon(Icons.task_alt),
              label: const Text('검토 후 완료 저장')),
        ],
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Plate를 읽지 못해 점검할 수 없습니다. 완료 상태는 저장되지 않았습니다.'),
            if (_error case PlateRepositoryFailure(:final message)) ...[
              const SizedBox(height: 8),
              Text(message, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('다시 점검')),
          ]),
        ),
      );
    }
    final review = _review!;
    return LayoutBuilder(builder: (context, size) {
      final split = widget.desktop &&
          size.maxWidth >= MediaQuery.textScalerOf(context).scale(700);
      final checks = ListView(
        primary: false,
        padding: const EdgeInsets.all(20),
        children: [
          _summary(review),
          const SizedBox(height: 12),
          for (final issue in review.issues) _issue(issue),
          if (!split) _approval(review),
        ],
      );
      if (!split) return checks;
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 3, child: checks),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 2,
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(20),
            child: _approval(review),
          ),
        ),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) => widget.desktop
      ? _body()
      : Scaffold(
          appBar: AppBar(title: const Text('완료 전 점검')),
          body: SafeArea(child: mobileFormScroll(_body())),
        );
}
