import 'package:flutter/material.dart';
import 'workspace_motion.dart';
import 'package:flutter/services.dart';

/// Bounded workspace for desktop editors. Editors with their own header omit
/// [title]. Both dismissal paths respect the active route's unsaved edits.
Future<T?> showWorkspaceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 920,
  double maxHeight = 740,
  bool barrierDismissible = false,
  String? title,
  bool expand = true,
}) =>
    showDialog<T>(
      animationStyle: WorkspaceMotion.dialog(context),
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogContext) {
        void close() => Navigator.of(dialogContext).maybePop();
        final body = Builder(builder: builder);
        return CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
          child: Focus(
            autofocus: true,
            skipTraversal: true,
            child: Dialog(
              clipBehavior: Clip.antiAlias,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              constraints:
                  BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: SizedBox(
                width: double.infinity,
                height: expand ? double.infinity : null,
                child: title == null
                    ? body
                    : Column(
                        mainAxisSize:
                            expand ? MainAxisSize.max : MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 10, 12, 10),
                            child: Row(children: [
                              Expanded(
                                  child: Text(title,
                                      style: Theme.of(dialogContext)
                                          .textTheme
                                          .titleLarge)),
                              IconButton(
                                tooltip: '닫기',
                                onPressed: close,
                                icon: const Icon(Icons.close),
                              ),
                            ]),
                          ),
                          const Divider(height: 1),
                          Flexible(
                              fit: expand ? FlexFit.tight : FlexFit.loose,
                              child: body),
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );

/// Read field values at the instant the user dismisses the editor, including
/// changes made since its last build. Explicit saves supply their own result.
class WorkspaceDraftGuard extends StatefulWidget {
  const WorkspaceDraftGuard(
      {super.key, required bool Function() isDirty, required this.child})
      : _isDirty = isDirty,
        _snapshot = null;

  const WorkspaceDraftGuard.track(
      {super.key, required Record Function() snapshot, required this.child})
      : _isDirty = null,
        _snapshot = snapshot;

  final bool Function()? _isDirty;
  final Record Function()? _snapshot;
  final Widget child;

  @override
  State<WorkspaceDraftGuard> createState() => _WorkspaceDraftGuardState();
}

class _WorkspaceDraftGuardState extends State<WorkspaceDraftGuard> {
  late final Record? _initial;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _initial = widget._snapshot?.call();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    if (widget._isDirty?.call() ?? (widget._snapshot!() != _initial)) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('입력한 내용을 버릴까요?'),
          content: const Text('변경한 내용은 저장되지 않았습니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('계속 편집')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('입력 버리고 닫기')),
          ],
        ),
      );
      if (!mounted) return;
      if (discard != true) {
        _closing = false;
        return;
      }
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: widget.child,
      );
}
