import 'package:flutter/widgets.dart';

import 'mobile_input.dart';

const percentMessage = '최종 용매 비율을 0~100 사이 숫자로 입력해주세요.';
const minuteMessage = '1~43200분의 정수를 입력하세요.';

bool validPercent(double? value) =>
    value != null && value.isFinite && value >= 0 && value <= 100;

String? percentRange(String raw, {String message = percentMessage}) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  return validPercent(double.tryParse(text)) ? null : message;
}

bool validMinutes(int? value) => value != null && value >= 1 && value <= 43200;

String? minuteRange(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  return validMinutes(int.tryParse(text, radix: 10)) ? null : minuteMessage;
}

final _partialNumber = RegExp(r'^[+-]?(?:\.?|(?:\d+\.?\d*|\.\d+)[eE][+-]?)$');

/// Observe focus and composition too. An IME can commit without changing text.
/// This never rewrites the input or replaces the form's final validation.
Widget mobileRangeField({
  required TextEditingController controller,
  required FocusNode focus,
  required String? Function(String) validate,
  required Widget Function(String? error) builder,
  bool desktop = false,
}) {
  if (desktop || !isNativeMobile) return builder(null);
  return ListenableBuilder(
    listenable: Listenable.merge([controller, focus]),
    builder: (_, child) {
      final value = controller.value;
      if (focus.hasFocus &&
          (!value.composing.isCollapsed ||
              _partialNumber.hasMatch(value.text.trim()))) {
        return builder(null);
      }
      return builder(validate(value.text));
    },
  );
}
