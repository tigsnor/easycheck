import 'dart:async';

import 'package:easycheck/shared/data/draft_journal.dart';
import 'package:easycheck/shared/data/recovery_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements RecoveryStore {
  final buckets = <String, Map<String, String>>{};
  int reads = 0, writes = 0, deletes = 0;
  bool failRead = false, failWrite = false, failRemove = false;
  Completer<void>? readDelay, writeDelay;

  @override
  Future<Map<String, String>> read(String bucket) async {
    reads++;
    final rows = {...?buckets[bucket]};
    if (readDelay != null) await readDelay!.future;
    if (failRead) throw StateError('storage unavailable');
    return rows;
  }

  @override
  Future<void> write(String bucket, String id, String value) async {
    writes++;
    if (writeDelay != null) await writeDelay!.future;
    if (failWrite) throw StateError('storage full');
    (buckets[bucket] ??= {})[id] = value;
  }

  @override
  Future<void> remove(String bucket, String id) async {
    deletes++;
    if (failRemove) throw StateError('locked');
    buckets[bucket]?.remove(id);
  }
}

class _ConditionalStore extends _Store implements ConditionalRecoveryStore {
  int conditionalDeletes = 0;

  @override
  Future<bool> removeIfUnchanged(
      String bucket, String id, String expected) async {
    conditionalDeletes++;
    final value = buckets[bucket]?[id];
    if (value == null) return true;
    if (value != expected) return false;
    await remove(bucket, id);
    return true;
  }
}

void main() {
  late _Store store;
  late bool signedIn;
  DraftJournal open(
          {String? scope,
          String experiment = 'sample',
          String kind = 'note'}) =>
      DraftJournal(
          scope: scope ?? 'a' * 64,
          experimentId: experiment,
          kind: kind,
          isActive: () => signedIn,
          store: store);
  setUp(() {
    store = _Store();
    signedIn = true;
  });

  test('editors, experiments, accounts and note/Plate data are independent',
      () async {
    final first = open();
    final second = open();
    final reader = open();
    final plate = first.sibling('plate');
    await first.put({'notes': '한글 🔬'});
    await second.put({'notes': '다른 탭'});
    await plate.put({'well': 'H12'});
    final pending = await reader.pending();
    expect(pending.map((d) => d.data['notes']),
        unorderedEquals(['한글 🔬', '다른 탭']));
    expect(pending.every((d) => d.updatedAt.isUtc && !d.corrupt), isTrue);
    expect((await first.pending()).single.data['notes'], '다른 탭');
    expect((await open(kind: 'plate').pending()).single.data['well'], 'H12');
    expect(await open(scope: 'b' * 64).pending(), isEmpty);
    expect(await open(experiment: 'other').pending(), isEmpty);
    expect(
        store.buckets.keys
            .every((key) => RegExp(r'^[0-9a-f]{64}$').hasMatch(key)),
        isTrue);
    await second.clear();
    expect((await reader.pending()).single.data['notes'], '한글 🔬');
    await first.clear();
    expect(await reader.pending(), isEmpty);
    expect((await open(kind: 'plate').pending()).single.data['well'], 'H12');
  });

  test('rapid updates coalesce and keep the queued edit immutable', () async {
    final editor = open();
    final gate = store.writeDelay = Completer();
    final values = ['last'];
    final writes = [
      editor.put({'item': 'first'}),
      for (var i = 0; i < 20; i++) editor.put({'item': i}),
      editor.put({'item': values}),
    ];
    values.add('mutated');
    expect(store.writes, 1);
    gate.complete();
    await Future.wait(writes);
    expect(store.writes, 2);
    expect((await open().pending()).single.data, {
      'item': ['last']
    });
  });

  test('a confirmed save clears a slow in-flight write and pending keystrokes',
      () async {
    final editor = open();
    final gate = store.writeDelay = Completer();
    final writes = [
      editor.put({'value': 1}),
      editor.put({'value': 2}),
      editor.clear(),
    ];
    gate.complete();
    await Future.wait(writes);
    expect(store.writes, 1);
    expect(store.deletes, 1);
    expect(await open().pending(), isEmpty);
    await editor.put({'value': 3});
    expect((await open().pending()).single.data, {'value': 3});
  });

  test('a failed subsequent edit cannot revive an explicitly discarded draft',
      () async {
    final editor = open();
    await editor.put({'value': 'already saved'});
    final gate = store.readDelay = Completer();
    final reading = open().pending();
    final clearing = editor.clear();
    store.failWrite = true;
    final writing = editor.put({'value': 'new'});
    gate.complete();
    await reading;
    await clearing;
    await writing;
    expect(editor.failed.value, isTrue);
    expect(await open().pending(), isEmpty);
  });

  for (final conditional in [false, true]) {
    test(
        'stale review never restores or removes newer input, conditional=$conditional',
        () async {
      if (conditional) store = _ConditionalStore();
      final editor = open();
      final reader = open();
      await editor.put({'value': 1});
      final old = (await reader.pending()).single;
      expect(await reader.isCurrent(old), isTrue);
      await editor.put({'value': 2});
      expect(await reader.isCurrent(old), isFalse);
      await reader.dismiss(old);
      expect(reader.failed.value, isTrue);
      final latest = (await reader.pending()).single;
      expect(latest.id, old.id);
      expect(latest.data, {'value': 2});
      expect(await reader.isCurrent(latest), isTrue);
      await reader.dismiss(latest);
      expect(reader.failed.value, isFalse);
      expect(await reader.isCurrent(latest), isFalse);
      expect(await reader.pending(), isEmpty);
      if (conditional) {
        expect((store as _ConditionalStore).conditionalDeletes, 2);
      }
    });
  }

  test('sign-out during a read hides the result and blocks queued actions',
      () async {
    final editor = open();
    final viewer = open();
    await editor.put({'secret': 'draft'});
    final draft = (await viewer.pending()).single;
    final gate = store.readDelay = Completer();
    final checking = viewer.isCurrent(draft);
    final reading = viewer.pending();
    final changing = editor.put({'secret': 'second'});
    final discarding = viewer.dismiss(draft);
    final clearing = editor.clear();
    signedIn = false;
    gate.complete();
    expect(await checking, isFalse);
    expect(await reading, isEmpty);
    await Future.wait([changing, discarding, clearing]);
    await editor.put({'secret': 'third'});
    expect(await viewer.isCurrent(draft), isFalse);
    expect(await viewer.sibling('note').pending(), isEmpty);
    expect(store.writes, 1);
    expect(store.deletes, 0);
    expect(store.reads, 2);
  });

  test('a failed write warns the editor but preserves the previous version',
      () async {
    final editor = open();
    await editor.put({'value': 1});
    store.failWrite = true;
    await editor.put({'value': 2});
    expect(editor.failed.value, isTrue);
    expect((await open().pending()).single.data, {'value': 1});
    store.failWrite = false;
    await editor.put({'value': 3});
    expect(editor.failed.value, isFalse);
    await editor.put({'bad': double.nan});
    expect(editor.failed.value, isTrue);
    expect((await open().pending()).single.data, {'value': 3});
    store.failRemove = true;
    await editor.clear();
    expect(editor.failed.value, isTrue);
    expect((await open().pending()).single.data, {'value': 3});
    store.failRemove = false;
    await editor.clear();
    expect(editor.failed.value, isFalse);
    expect(await open().pending(), isEmpty);
  });

  test('storage read errors block recovery and never delete drafts', () async {
    await open().put({'value': 1});
    final reader = open();
    final draft = (await reader.pending()).single;
    store.failRead = true;
    expect(await reader.isCurrent(draft), isFalse);
    expect(await reader.pending(), isEmpty);
    await reader.dismiss(draft);
    expect(reader.failed.value, isTrue);
    expect(store.deletes, 0);
    store.failRead = false;
    expect(await reader.isCurrent(draft), isTrue);
  });

  test('a copied record cannot be restored or discarded from the wrong account',
      () async {
    final original = open();
    final other = open(scope: 'b' * 64);
    await original.put({'notes': 'private'});
    final valid = (await open().pending()).single;
    await other.put({'notes': 'other'});
    final rows = store.buckets.values.last;
    rows.addAll(store.buckets.values.first);
    expect(await other.isCurrent(valid), isFalse);
    await other.dismiss(valid);
    expect(rows.length, 2);
    final bad = (await other.pending()).single;
    expect(bad.corrupt, isTrue);
    expect(bad.data, isEmpty);
    expect(await other.isCurrent(bad), isFalse);
    await other.dismiss(bad);
    expect(rows.length, 1);
    expect(await open().isCurrent(valid), isTrue);
  });

  test(
      'corruption remains visible for explicit discard and does not hide valid drafts',
      () async {
    await open().put({'value': 1});
    final bucket = store.buckets.values.single;
    final id = bucket.keys.single;
    bucket[id] = bucket[id]!.replaceFirst('"value":1', '"value":2');
    bucket['b' * 64] = 'cut';
    await open().put({'value': 3});
    final reader = open();
    final entries = await reader.pending();
    expect(entries.first.data, {'value': 3});
    expect(entries.where((e) => e.corrupt).length, 2);
    for (final entry in entries.where((e) => e.corrupt)) {
      expect(entry.data, isEmpty);
      expect(await reader.isCurrent(entry), isFalse);
      await reader.dismiss(entry);
    }
    expect((await reader.pending()).single.data, {'value': 3});
  });
}
