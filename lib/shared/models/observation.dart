/// An append-only entry on a task or well. The enclosing record owns its ID
/// and conflict checks, so the original timestamp is kept across save retries.
class Observation {
  Observation({required DateTime recordedAt, required String text})
      : recordedAt = recordedAt.toUtc(),
        text = text.trim() {
    if (this.text.isEmpty) {
      throw const FormatException('관찰 내용을 입력해 주세요.');
    }
  }

  final DateTime recordedAt;
  final String text;

  static List<Observation> readList(Object? data) {
    if (data == null) return const [];
    const invalid = FormatException('관찰 메모 형식을 확인해 주세요.');
    if (data is! List) throw invalid;
    return List.unmodifiable(data.map((item) {
      if (item is! Map || item['text'] is! String) throw invalid;
      final timestamp = item['recordedAt'];
      final date = timestamp is String ? DateTime.tryParse(timestamp) : null;
      if (date == null || !date.isUtc) throw invalid;
      return Observation(recordedAt: date, text: item['text'] as String);
    }));
  }

  Map<String, Object?> toJson() =>
      {'recordedAt': recordedAt.toIso8601String(), 'text': text};
}
