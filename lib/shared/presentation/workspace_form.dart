import 'package:flutter/material.dart';
import 'mobile_input.dart';
import 'workspace_motion.dart';

import 'workspace_dialog.dart';

/// Keep the mobile dialog route, and give shorter web forms the workspace
/// header, keyboard handling and room for their fields.
Future<T?> showWorkspaceForm<T>(
  BuildContext context, {
  required bool desktop,
  required String title,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  if (!desktop) dismissMobileInput();
  return desktop
      ? showWorkspaceDialog<T>(
          context: context,
          title: title,
          builder: builder,
          maxWidth: 640,
          expand: false)
      : showDialog<T>(
          animationStyle: WorkspaceMotion.dialog(context),
          context: context,
          barrierDismissible: barrierDismissible,
          builder: builder);
}

class WorkspaceForm extends StatelessWidget {
  const WorkspaceForm({
    super.key,
    required this.desktop,
    required this.title,
    required this.content,
    required this.actions,
    this.isDirty,
  });
  final bool desktop;
  final String title;
  final Widget content;
  final List<Widget> actions;
  // Omit when the editor provides its own PopScope (time and reason edits).
  final bool Function()? isDirty;

  @override
  Widget build(BuildContext context) {
    if (!desktop) {
      final form = AlertDialog(
        scrollable: true,
        title: Text(title),
        content: content,
        actions: actions,
      );
      return mobileFormScroll(form);
    }
    final body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
              child: SingleChildScrollView(
                  primary: false,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: content)),
          const Divider(height: 1),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Wrap(
                  alignment: WrapAlignment.end, spacing: 8, children: actions)),
        ]);
    final check = isDirty;
    return check == null
        ? body
        : WorkspaceDraftGuard(isDirty: check, child: body);
  }
}
