import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

bool get isNativeMobile =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

TextInputAction? get mobileNext => isNativeMobile ? TextInputAction.next : null;
TextInputAction? get mobileDone => isNativeMobile ? TextInputAction.done : null;

void dismissMobileInput() {
  if (isNativeMobile) FocusManager.instance.primaryFocus?.unfocus();
}

/// Unlike onDrag, ignore notifications from nested pickers and text fields.
/// Programmatic scrolling to an invalid field must keep that field focused.
Widget mobileFormScroll(Widget child) {
  if (!isNativeMobile) return child;
  return NotificationListener<ScrollUpdateNotification>(
    onNotification: (event) {
      final context = event.context;
      if (context != null &&
          event.depth == 0 &&
          event.metrics.axis == Axis.vertical &&
          event.dragDetails != null) {
        final scope = FocusScope.of(context);
        if (scope.hasFocus && !scope.hasPrimaryFocus) dismissMobileInput();
      }
      return false;
    },
    child: child,
  );
}
