import 'package:flutter/material.dart';

import 'app/easycheck_app.dart';
import 'shared/presentation/friendly_error_view.dart';
import 'shared/presentation/mobile_input.dart';

void installMobileErrorView() {
  if (isNativeMobile) {
    ErrorWidget.builder = (_) => const FriendlyErrorView();
  }
}

void main() {
  installMobileErrorView();
  runApp(const EasyCheckApp());
}
