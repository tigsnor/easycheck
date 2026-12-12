/// Embedded editors can't rely on Navigator.pop to intercept a tab switch.
/// Await this before replacing the active editor, including on sign out.
class WorkspaceExitGuard {
  Future<bool> Function()? onExit;
  bool _pending = false;

  Future<bool> requestExit() async {
    if (_pending) return false;
    _pending = true;
    try {
      return await onExit?.call() ?? true;
    } finally {
      _pending = false;
    }
  }
}
