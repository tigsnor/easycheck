import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Web picker streams have neither a local path nor preloaded XFile bytes.
Future<Uint8List> readPickedBytes(PlatformFile file, {int? maxBytes}) async {
  void check(int size) {
    if (maxBytes != null && size > maxBytes) {
      throw const FormatException('선택한 파일이 지원 크기를 초과합니다.');
    }
  }

  check(file.size);
  final result = BytesBuilder(copy: false);
  await for (final chunk in file.readStream ?? file.xFile.openRead()) {
    check(result.length + chunk.length);
    result.add(chunk);
  }
  if (file.size > 0 && file.size != result.length) {
    throw const FormatException('원본을 모두 읽지 못했습니다. 파일을 다시 선택해 주세요.');
  }
  return result.takeBytes();
}
