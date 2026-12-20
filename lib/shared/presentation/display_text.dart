import 'mobile_input.dart';

/// For read-only labels only. A literal "null", zero or a padded name is data.
extension DisplayText on String? {
  String orPlaceholder(String fallback, {bool desktop = false}) {
    final raw = this;
    if (raw == null || (!desktop && isNativeMobile && raw.trim().isEmpty)) {
      return fallback;
    }
    return raw;
  }
}
