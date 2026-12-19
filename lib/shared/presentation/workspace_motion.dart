import 'package:flutter/material.dart';

abstract final class WorkspaceMotion {
  static const selection = Duration(milliseconds: 110);
  static const confirmation = Duration(milliseconds: 120);
  static const section = Duration(milliseconds: 140);
  static const task = Duration(milliseconds: 180);
  static const progress = Duration(milliseconds: 220);

  static Duration duration(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 220),
              reverseDuration: Duration(milliseconds: 160));

  static AnimationStyle dialog(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: task,
              reverseDuration: confirmation,
              curve: Curves.easeOut,
              reverseCurve: Curves.easeIn);

  static void revealStart(BuildContext context, ScrollController scroll) {
    if (!scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(0,
          duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
    }
  }
}

/// Only the new state is mounted. Never retain an outgoing editor, focus node
/// or accessibility tree while giving feedback about a selection change.
class WorkspaceFeedback extends StatefulWidget {
  const WorkspaceFeedback(
      {super.key,
      required this.change,
      required this.child,
      this.duration = WorkspaceMotion.section,
      this.enabled = true,
      this.highlight = false});

  final Object? change;
  final Widget child;
  final Duration duration;
  final bool enabled;
  final bool highlight;

  @override
  State<WorkspaceFeedback> createState() => _WorkspaceFeedbackState();
}

class _WorkspaceFeedbackState extends State<WorkspaceFeedback>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);
  late final _progress = _controller.drive(CurveTween(curve: Curves.easeOut));
  late final _opacity = _progress.drive(Tween(begin: .65, end: 1.0));
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _controller.value = 1;
  }

  @override
  void didUpdateWidget(WorkspaceFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduced || !widget.enabled) {
      if (!_controller.isCompleted) _controller.value = 1;
    } else if (widget.change != oldWidget.change) {
      _controller.duration = widget.duration;
      _controller.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.highlight) {
      return FadeTransition(opacity: _opacity, child: widget.child);
    }
    final color = Theme.of(context).colorScheme.primaryContainer;
    return AnimatedBuilder(
        animation: _progress,
        child: widget.child,
        builder: (_, child) => DecoratedBox(
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: color.withValues(alpha: (1 - _progress.value) * .8)),
            child: child));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

/// The bar interpolates only changes. Announce the actual value immediately
/// so assistive technologies never report intermediate or premature completion.
class WorkspaceProgress extends StatelessWidget {
  const WorkspaceProgress({
    super.key,
    required this.value,
    required this.minHeight,
    required this.borderRadius,
  });

  final double value;
  final double minHeight;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    Widget bar(double fraction) => LinearProgressIndicator(
          value: fraction,
          semanticsValue: '${(value * 100).floor()}%',
          minHeight: minHeight,
          borderRadius: borderRadius,
        );

    if (MediaQuery.disableAnimationsOf(context)) return bar(value);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      curve: Curves.easeOut,
      duration: WorkspaceMotion.progress,
      builder: (_, fraction, child) => bar(fraction),
    );
  }
}
