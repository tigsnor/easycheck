import 'package:easycheck/shared/data/recovery_store.dart';
import 'package:flutter_test/flutter_test.dart';

final bucketA = 'a' * 64;
final bucketB = 'b' * 64;
final editorA = '0' * 64;
final editorB = '1' * 64;

void recoveryStoreContract(RecoveryStore Function() open) {
  test('drafts survive restart and isolate buckets and concurrent editors',
      () async {
    final store = open();
    await store.remove(bucketA, editorA);
    expect(await store.read(bucketA), isEmpty);
    await Future.wait([
      store.write(bucketA, editorA, '조작 전 메모'),
      open().write(bucketA, editorB, '두 번째 탭'),
      store.write(bucketB, editorA, '다른 계정'),
    ]);
    await store.write(bucketA, editorA, '변경 내용 ①\nµL');
    expect(await open().read(bucketA),
        {editorA: '변경 내용 ①\nµL', editorB: '두 번째 탭'});
    await store.remove(bucketA, editorA);
    await store.remove(bucketA, editorA);
    expect(await open().read(bucketA), {editorB: '두 번째 탭'});
    expect(await open().read(bucketB), {editorA: '다른 계정'});
  });

  test('rejects invalid bucket and editor keys before changing any records',
      () async {
    final store = open();
    await store.write(bucketA, editorA, 'original');
    for (final key in [
      '',
      '../$bucketA',
      '$bucketA\n',
      'a' * 63,
      'A' * 64,
      'z' * 64,
      'a' * 61 + '../',
    ]) {
      await expectLater(store.read(key), throwsArgumentError);
      await expectLater(store.remove(key, editorA), throwsArgumentError);
      await expectLater(store.remove(bucketA, key), throwsArgumentError);
      await expectLater(store.write(key, editorA, 'x'), throwsArgumentError);
      await expectLater(store.write(bucketA, key, 'x'), throwsArgumentError);
    }
    expect(await open().read(bucketA), {editorA: 'original'});
  });
}
