import 'package:flutter/material.dart';

/// Keep the summary in view while reading or copying longer records.
class ExperimentHistoryDesktop extends StatelessWidget {
  const ExperimentHistoryDesktop({
    super.key,
    required this.summary,
    required this.details,
  });
  final List<Widget> summary, details;

  @override
  Widget build(BuildContext context) {
    Widget pane(List<Widget> children) => SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(20),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: children),
        );
    return SelectionArea(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            flex: 40,
            child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: pane(summary))),
        const VerticalDivider(width: 1),
        Expanded(flex: 60, child: pane(details)),
      ]),
    );
  }
}
