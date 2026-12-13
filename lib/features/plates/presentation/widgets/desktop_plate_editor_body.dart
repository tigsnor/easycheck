import 'package:flutter/material.dart';

/// A bounded editor keeps its close and commit actions in view while the form
/// scrolls. On a very short window let the whole dialog scroll instead.
class DesktopPlateEditorBody extends StatelessWidget {
  const DesktopPlateEditorBody({
    required this.header,
    required this.children,
    required this.actions,
    super.key,
  });

  final Widget header;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    final top = Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 16, 12), child: header);
    final body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children));
    final footer = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: actions),
    );
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: true,
          isDense: true,
          fillColor: colors.surfaceContainerLowest,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
              borderSide: BorderSide(color: colors.primary, width: 2)),
        ),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 580 ||
            constraints.maxHeight < MediaQuery.textScalerOf(context).scale(360);
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            const Divider(height: 1),
            if (compact)
              body
            else
              Flexible(
                  child: SingleChildScrollView(primary: false, child: body)),
            const Divider(height: 1),
            footer,
          ],
        );
        return compact
            ? SingleChildScrollView(primary: false, child: content)
            : content;
      }),
    );
  }
}

/// Keep the logical field order when zoom or a narrow window requires stacking.
class DesktopPlateColumns extends StatelessWidget {
  const DesktopPlateColumns({
    required this.left,
    required this.right,
    super.key,
  });

  final List<Widget> left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) {
    Widget section(List<Widget> fields) => Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: fields)),
        );

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(620)) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              section(left),
              const SizedBox(height: 16),
              section(right),
            ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: section(left)),
        const SizedBox(width: 16),
        Expanded(child: section(right)),
      ]);
    });
  }
}
