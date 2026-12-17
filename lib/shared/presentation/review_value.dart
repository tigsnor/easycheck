import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Flutter web otherwise exposes the selection control as an empty, disabled
/// text area. Keep the full comparison, including its source, readable.
SelectableText reviewValue(String text, {TextStyle? style}) => SelectableText(
      text,
      style: style,
      semanticsLabel: kIsWeb ? text : null,
    );
