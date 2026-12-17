import 'dart:io';

import 'package:easycheck/shared/data/draft_journal.dart';
import 'package:easycheck/shared/data/recovery_store_native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recovery_store_contract.dart';

void main() {
  late Directory root;
  FileRecoveryStore open() => FileRecoveryStore(rootDirectory: root.path);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('platenote-recovery-');
  });
  tearDown(() => root.delete(recursive: true));

  recoveryStoreContract(open);

  test('a damaged UTF-8 record does not hide a valid draft after restart',
      () async {
    DraftJournal editor() => DraftJournal(
        scope: bucketA,
        experimentId: 'id',
        kind: 'note',
        isActive: () => true,
        store: open());
    await editor().put({'notes': '복구'});
    final files =
        await Directory('${root.path}/platenote-recovery-v1').list().toList();
    final damaged = File('${files.single.path}/$editorB');
    await damaged.writeAsBytes([0xC0, 0x80]);
    final reopened = editor();
    final drafts = await reopened.pending();
    expect(drafts.length, 2);
    expect(drafts.first.data['notes'], '복구');
    expect(drafts.last.corrupt, isTrue);
    expect(await reopened.isCurrent(drafts.first), isTrue);
    await reopened.dismiss(drafts.last);
    expect(await damaged.exists(), isFalse);
    expect((await reopened.pending()).single.data['notes'], '복구');
  });

  test('ignores an interrupted write and never revives a removed draft',
      () async {
    await open().write(bucketA, editorA, 'complete');
    final dir = Directory('${root.path}/platenote-recovery-v1/$bucketA');
    await File('${dir.path}/$editorA.123.tmp').writeAsString('incomplete');
    expect(await open().read(bucketA), {editorA: 'complete'});
    await open().remove(bucketA, editorA);
    expect(await open().read(bucketA), isEmpty);
  });

  test('failed rename keeps adjacent records and reports the write failure',
      () async {
    await open().write(bucketA, editorA, 'original');
    final dir = Directory('${root.path}/platenote-recovery-v1/$bucketA');
    await Directory('${dir.path}/$editorB').create();
    await expectLater(open().write(bucketA, editorB, 'rejected'),
        throwsA(isA<FileSystemException>()));
    expect(await open().read(bucketA), {editorA: 'original'});
    expect(await dir.list().length, 2);
  });
}
