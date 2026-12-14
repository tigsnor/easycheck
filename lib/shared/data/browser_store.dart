import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Each record has its own IndexedDB key. Read-write transactions are serialized
/// across tabs and multi-store restore transactions commit or abort together.
abstract final class BrowserStore {
  static const experiments = 'experiments';
  static const plates = 'plates';
  static const templates = 'templates';
  static const deleted = 'deleted';
  static const attachments = 'attachments';
  static const _stores = [experiments, plates, templates, deleted, attachments];

  static Future<web.IDBDatabase> _open(String? templateScope) {
    final ready = Completer<web.IDBDatabase>();
    // Separate databases keep account templates out of device backups,
    // restores and the unowned, pre-account template collection.
    final name = templateScope == null
        ? 'platenote-local'
        : 'platenote-templates-$templateScope';
    final request = web.window.indexedDB.open(name, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      for (final name in templateScope == null ? _stores : [templates]) {
        db.createObjectStore(name);
      }
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (ready.isCompleted) {
        db.close();
      } else {
        ready.complete(db);
      }
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!ready.isCompleted) {
        ready.completeError(
            StateError('브라우저 저장소를 열지 못했습니다. ${request.error?.message ?? ''}'));
      }
    }).toJS;
    request.onblocked = ((web.Event _) {
      if (!ready.isCompleted) {
        ready.completeError(StateError('다른 PlateNote 탭을 닫은 뒤 다시 시도해 주세요.'));
      }
    }).toJS;
    return ready.future;
  }

  static Future<T> _run<T>(List<String> stores, String mode,
      T Function(web.IDBTransaction tx) enqueue,
      {String? templateScope}) async {
    final db = await _open(templateScope);
    try {
      final tx =
          db.transaction(stores.map((name) => name.toJS).toList().toJS, mode);
      late T result;
      try {
        result = enqueue(tx);
      } catch (_) {
        tx.abort();
        rethrow;
      }
      final done = Completer<void>();
      tx.oncomplete = ((web.Event _) => done.complete()).toJS;
      tx.onabort = ((web.Event _) => done.completeError(
          StateError('브라우저 저장소 작업이 취소되었습니다. ${tx.error?.message ?? ''}'))).toJS;
      await done.future;
      return result;
    } finally {
      db.close();
    }
  }

  /// Enqueue all requests synchronously while the native transaction is active.
  static Future<void> write(
          List<String> stores, void Function(web.IDBTransaction tx) update,
          {String? templateScope}) =>
      _run(stores, 'readwrite', update, templateScope: templateScope);

  static Future<JSAny?> get(String store, String id) async {
    final request = await _run(
        [store], 'readonly', (tx) => tx.objectStore(store).get(id.toJS));
    return request.result;
  }

  static Future<List<JSAny?>> all(String store, {String? templateScope}) async {
    final request = await _run(
        [store], 'readonly', (tx) => tx.objectStore(store).getAll(),
        templateScope: templateScope);
    return (request.result as JSArray<JSAny?>).toDart;
  }

  static Future<void> remove(String store, String id,
          {String? templateScope}) =>
      write([store], (tx) => tx.objectStore(store).delete(id.toJS),
          templateScope: templateScope);
}
