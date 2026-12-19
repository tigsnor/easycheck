import 'package:flutter/widgets.dart';

/// A desktop editor can stay mounted below its initial opening width.
abstract final class WorkspaceLayout {
  static const editorWidth = 800.0;
  static const sidebarWidth = 1024.0;

  static bool stacked(BuildContext context) =>
      MediaQuery.sizeOf(context).width < editorWidth;

  static bool compactForm(BuildContext context) =>
      stacked(context) || MediaQuery.sizeOf(context).height < 690;
}
