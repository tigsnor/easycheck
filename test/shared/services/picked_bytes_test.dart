import 'package:easycheck/shared/services/picked_bytes.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stream-only browser files preserve all binary chunks without a path',
      () async {
    final file = PlatformFile(
        name: 'file.csv',
        size: 4,
        readStream: Stream.fromIterable([
          [0, 255],
          [42, 10]
        ]));
    expect(await readPickedBytes(file, maxBytes: 4), [0, 255, 42, 10]);
  });
  test('reject size overflow before reading and while streaming', () async {
    final oversized = PlatformFile(name: 'big', size: 5);
    await expectLater(
        readPickedBytes(oversized, maxBytes: 4), throwsFormatException);
    final unknown = PlatformFile(
        name: 'unknown',
        size: 0,
        readStream: Stream.fromIterable([
          [1, 2],
          [3, 4]
        ]));
    await expectLater(
        readPickedBytes(unknown, maxBytes: 3), throwsFormatException);
  });
}
