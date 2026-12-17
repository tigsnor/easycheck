/// Each editor owns one record. Writing it must leave other tabs' drafts
/// intact, even when the same account opens the same experiment twice.
abstract interface class RecoveryStore {
  Future<Map<String, String>> read(String bucket);
  Future<void> write(String bucket, String id, String value);
  Future<void> remove(String bucket, String id);
}

/// Avoid deleting a newer edit while resolving an earlier draft.
abstract interface class ConditionalRecoveryStore implements RecoveryStore {
  Future<bool> removeIfUnchanged(String bucket, String id, String expected);
}

const recoveryNamespace = 'platenote-recovery-v1';
final _digest = RegExp(r'^[a-f0-9]{64}$');

bool isRecoveryKey(String key) => key.length == 64 && _digest.hasMatch(key);

void checkRecoveryKeys(String bucket, [String? id]) {
  if (!isRecoveryKey(bucket) || (id != null && !isRecoveryKey(id))) {
    throw ArgumentError('Invalid recovery storage key.');
  }
}
