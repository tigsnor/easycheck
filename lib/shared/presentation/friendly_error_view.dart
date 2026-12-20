import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The failed subtree may have no theme or even a Directionality ancestor.
/// Keep the fallback a leaf so intrinsic measurements in dialogs also work.
class FriendlyErrorView extends LeafRenderObjectWidget {
  const FriendlyErrorView({super.key});

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _ErrorNotice(MediaQuery.textScalerOf(context));

  @override
  void updateRenderObject(
      BuildContext context, covariant RenderBox renderObject) {
    (renderObject as _ErrorNotice).scaler = MediaQuery.textScalerOf(context);
  }
}

class _ErrorNotice extends RenderBox {
  _ErrorNotice(this._scaler);

  static const _message = '화면 일부를 표시할 수 없습니다. 저장 상태를 확인해 주세요.';
  static const _ink = Color(0xff134e4a);
  TextScaler _scaler;
  set scaler(TextScaler value) {
    if (value == _scaler) return;
    _scaler = value;
    markNeedsPaint();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..textDirection = TextDirection.ltr
      ..label = _message;
  }

  @override
  double computeMaxIntrinsicWidth(double height) => 24;
  @override
  double computeMaxIntrinsicHeight(double width) => 24;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.hasBoundedWidth &&
              constraints.hasBoundedHeight &&
              constraints.maxWidth >= 300 &&
              constraints.maxHeight >= 320
          ? constraints.biggest
          : constraints.constrain(const Size.square(24));

  @override
  void performLayout() => size = computeDryLayout(constraints);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final canvas = context.canvas;
    final center = size.center(offset);
    if (size.width < 300 || size.height < 320) {
      final radius = size.shortestSide.clamp(0.0, 24.0) * .42;
      final pen = Paint()
        ..color = _ink
        ..strokeWidth = radius * .18
        ..style = PaintingStyle.stroke;
      canvas.drawCircle(center, radius, pen);
      canvas.drawLine(center.translate(0, -radius * .55),
          center.translate(0, radius * .15), pen);
      canvas.drawCircle(center.translate(0, radius * .48), radius * .12,
          pen..style = PaintingStyle.fill);
      return;
    }
    canvas.drawRect(offset & size, Paint()..color = const Color(0xffccfbf1));
    final text = TextPainter(
      text: const TextSpan(
          text: _message, style: TextStyle(color: _ink, fontSize: 16)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: _scaler.clamp(maxScaleFactor: 2.0),
    )..layout(maxWidth: size.width - 32);
    text.paint(canvas, center - text.size.center(Offset.zero));
    text.dispose();
  }
}
