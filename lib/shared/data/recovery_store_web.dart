import 'package:web/web.dart' as web;

import 'recovery_store_api.dart';

RecoveryStore platformRecoveryStore() => const _BrowserRecoveryStore();

class _BrowserRecoveryStore implements ConditionalRecoveryStore {
  const _BrowserRecoveryStore();

  @override
  Future<Map<String, String>> read(String bucket) async {
    checkRecoveryKeys(bucket);
    final storage = web.window.localStorage;
    final prefix = '$recoveryNamespace:$bucket:';
    final records = <String, String>{};
    for (var index = 0; index < storage.length; index++) {
      final key = storage.key(index);
      if (key == null || !key.startsWith(prefix)) continue;
      final id = key.substring(prefix.length);
      if (!isRecoveryKey(id)) continue;
      final value = storage.getItem(key);
      if (value != null) records[id] = value;
    }
    return records;
  }

  // Keep both operations synchronous up to the actual storage call. An
  // immediate reload can interrupt async work. Quota errors reach the editor.
  @override
  Future<void> write(String bucket, String id, String value) async {
    checkRecoveryKeys(bucket, id);
    web.window.localStorage.setItem('$recoveryNamespace:$bucket:$id', value);
  }

  @override
  Future<void> remove(String bucket, String id) async {
    checkRecoveryKeys(bucket, id);
    web.window.localStorage.removeItem('$recoveryNamespace:$bucket:$id');
  }

  @override
  Future<bool> removeIfUnchanged(
      String bucket, String id, String expected) async {
    checkRecoveryKeys(bucket, id);
    final storage = web.window.localStorage;
    final key = '$recoveryNamespace:$bucket:$id';
    final current = storage.getItem(key);
    if (current == null) return true;
    if (current != expected) return false;
    storage.removeItem(key);
    return true;
  }
}
