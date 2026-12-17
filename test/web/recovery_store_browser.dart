@TestOn('browser')
library;

import 'package:easycheck/shared/data/draft_journal.dart';
import 'package:easycheck/shared/data/recovery_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import '../shared/data/recovery_store_contract.dart';

void main() {
  final storage = web.window.localStorage;
  final record = 'platenote-recovery-v1:$bucketA:$editorA';

  void cleanup() {
    for (final bucket in [bucketA, bucketB]) {
      for (final id in [editorA, editorB]) {
        storage.removeItem('platenote-recovery-v1:$bucket:$id');
      }
    }
    storage.removeItem('$record:other');
  }

  setUp(cleanup);
  tearDown(cleanup);
  recoveryStoreContract(platformRecoveryStore);

  test(
      'a reopened editor reads the latest browser checkpoint before navigation',
      () async {
    DraftJournal editor() => DraftJournal(
        scope: bucketA, experimentId: 'id', kind: 'note', isActive: () => true);
    final first = editor();
    final second = editor();
    addTearDown(first.clear);
    final writing = first.put({'notes': '복구할 입력'});
    expect([
      for (var i = 0; i < storage.length; i++) storage.getItem(storage.key(i)!)
    ], contains(contains('복구할 입력')));
    await writing;
    final pending = (await second.pending()).single;
    expect(await second.isCurrent(pending), isTrue);
    await first.put({'notes': '다른 탭에서 수정'});
    expect(await second.isCurrent(pending), isFalse);
    await second.dismiss(pending);
    expect((await second.pending()).single.data['notes'], '다른 탭에서 수정');
    await first.clear();
    expect(await second.pending(), isEmpty);
  });

  test('an immediate reload sees writes and removals before any async gap',
      () async {
    final store = platformRecoveryStore();
    storage.setItem('$record:other', 'unrelated');
    final writing = store.write(bucketA, editorA, 'draft');
    expect(storage.getItem(record), 'draft');
    await writing;
    expect(await store.read(bucketA), {editorA: 'draft'});
    final removing = store.remove(bucketA, editorA);
    expect(storage.getItem(record), isNull);
    await removing;
    expect(storage.getItem('$record:other'), 'unrelated');
  });

  test('exceeding browser quota surfaces the error and keeps the prior draft',
      () async {
    final store = platformRecoveryStore();
    await store.write(bucketA, editorA, 'saved');
    await expectLater(store.write(bucketA, editorA, 'x' * (12 * 1024 * 1024)),
        throwsA(anything));
    expect(await platformRecoveryStore().read(bucketA), {editorA: 'saved'});
  });

  test('conditional cleanup retains a newer draft written from another tab',
      () async {
    final store = platformRecoveryStore() as ConditionalRecoveryStore;
    await store.write(bucketA, editorA, 'old');
    await platformRecoveryStore().write(bucketA, editorA, 'new');
    expect(await store.removeIfUnchanged(bucketA, editorA, 'old'), isFalse);
    expect(storage.getItem(record), 'new');
    final removing = store.removeIfUnchanged(bucketA, editorA, 'new');
    expect(storage.getItem(record), isNull);
    expect(await removing, isTrue);
    expect(await store.removeIfUnchanged(bucketA, editorA, 'new'), isTrue);
    await expectLater(
        store.removeIfUnchanged(bucketA, '..', 'new'), throwsArgumentError);
  });
}
