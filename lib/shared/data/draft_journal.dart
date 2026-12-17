import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'recovery_store.dart';

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

/// An independent record per editor. A successful save in another tab must
/// never erase an unsaved draft on this device.
class RecoveryDraft {
  const RecoveryDraft._(
      this.id, this.updatedAt, this.data, this._encoded, this._bucket,
      {this.corrupt = false});

  final String id;
  final DateTime updatedAt;
  final Map<String, Object?> data;
  final bool corrupt;
  final String _encoded, _bucket;
}

/// Private to the verified project, account, experiment and editor kind.
/// This is a local checkpoint, never an authorization to write to the server.
class DraftJournal {
  DraftJournal({
    required String scope,
    required String experimentId,
    required String kind,
    required bool Function() isActive,
    RecoveryStore? store,
  })  : _scope = scope,
        _experimentId = experimentId,
        _bucket = _digest(jsonEncode([scope, experimentId, kind])),
        _isActive = isActive,
        _store = store ?? platformRecoveryStore();

  final String _scope, _experimentId, _bucket;
  final String _id = _digest(const Uuid().v4());
  final bool Function() _isActive;
  final RecoveryStore _store;
  final _failed = ValueNotifier(false);
  ValueListenable<bool> get failed => _failed;
  bool get active => _isActive();

  DraftJournal sibling(String kind) => DraftJournal(
        scope: _scope,
        experimentId: _experimentId,
        kind: kind,
        isActive: _isActive,
        store: _store,
      );

  // Serialize writes, confirmed discards and reads across editors within
  // this process. Start immediately on an idle queue so localStorage is
  // updated synchronously on input, even just before a browser reload.
  static final _queues = <String, Future<void>>{};
  int _generation = 0;
  bool _ownsRecord = false;

  Future<void> _run(Future<void> Function() action) {
    final prior = _queues[_bucket];
    final done = Completer<void>();
    _queues[_bucket] = done.future;
    Future<void> perform() async {
      try {
        if (prior != null) await prior;
        if (!active) return;
        await action();
      } on Object {
        // Quota, unavailable private storage, and stale concurrent changes
        // must not cause a server save to fail or expose the user's data.
        if (active) _failed.value = true;
      } finally {
        if (identical(_queues[_bucket], done.future)) _queues.remove(_bucket);
        done.complete();
      }
    }

    unawaited(perform());
    return done.future;
  }

  Future<void> put(Map<String, Object?> data) {
    if (!active) return Future.value();
    final generation = ++_generation;
    _ownsRecord = true;
    // Capture a value, even if an earlier disk write is still pending and
    // the editor reuses its mutable list before the queue can run.
    final String body;
    try {
      body = jsonEncode({
        'v': 1,
        'time': DateTime.now().toUtc().toIso8601String(),
        'data': data,
      });
    } on Object {
      _failed.value = true;
      return Future.value();
    }
    return _run(() async {
      // Skip intermediate keystrokes while a disk write is in progress.
      if (generation != _generation) return;
      final checksum = _digest('$_bucket/$_id/$body');
      await _store.write(_bucket, _id, '$checksum\n$body');
      if (active && generation == _generation) _failed.value = false;
    });
  }

  Future<void> clear() {
    if (!_ownsRecord || !active) return Future.value();
    final generation = ++_generation;
    return _run(() async {
      // A confirmed save or discard is a boundary between edits. Always
      // remove the old version, even if a new queued write might fail.
      await _store.remove(_bucket, _id);
      if (active && generation == _generation) {
        _ownsRecord = false;
        _failed.value = false;
      }
    });
  }

  RecoveryDraft _decode(String id, String value) {
    try {
      final body = value.substring(65);
      if (value[64] != '\n' ||
          value.substring(0, 64) != _digest('$_bucket/$id/$body')) {
        throw const FormatException();
      }
      final decoded = jsonDecode(body) as Map<String, Object?>;
      if (decoded['v'] != 1) throw const FormatException();
      return RecoveryDraft._(
          id,
          DateTime.parse(decoded['time'] as String).toUtc(),
          decoded['data'] as Map<String, Object?>,
          value,
          _bucket);
    } on Object {
      return RecoveryDraft._(
          id,
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          const {},
          value,
          _bucket,
          corrupt: true);
    }
  }

  Future<List<RecoveryDraft>> pending() async {
    final drafts = <RecoveryDraft>[];
    await _run(() async {
      final rows = await _store.read(_bucket);
      for (final entry in rows.entries) {
        if (entry.key != _id) drafts.add(_decode(entry.key, entry.value));
      }
      drafts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    });
    return active ? drafts : [];
  }

  /// A draft may have been edited or discarded elsewhere while its preview
  /// was open. Re-check the exact bytes and the authenticated session.
  Future<bool> isCurrent(RecoveryDraft draft) async {
    if (!active || draft.corrupt || draft._bucket != _bucket) return false;
    var matches = false;
    await _run(() async {
      matches = (await _store.read(_bucket))[draft.id] == draft._encoded;
    });
    return active && matches;
  }

  /// Delete only the version shown in the review, never a later edit from
  /// another tab or a newer version held in another editor.
  Future<void> dismiss(RecoveryDraft draft) => _run(() async {
        if (draft._bucket != _bucket) return;
        final store = _store;
        if (store is ConditionalRecoveryStore) {
          final removed =
              await store.removeIfUnchanged(_bucket, draft.id, draft._encoded);
          if (!removed) throw StateError('Draft changed');
        } else {
          final value = (await store.read(_bucket))[draft.id];
          if (value == null || !active) return;
          if (value != draft._encoded) throw StateError('Draft changed');
          await store.remove(_bucket, draft.id);
        }
        if (active) _failed.value = false;
      });
}
