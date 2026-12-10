import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import '../../../shared/data/browser_store.dart';
import '../domain/easycheck_backup_service.dart';
import 'backup_recovery_service.dart';

class BrowserBackupRecoveryService implements BackupRecoveryService {
  const BrowserBackupRecoveryService();

  @override
  Future<void> recover(EasyCheckBackup backup) async {
    const EasyCheckBackupService().validate(backup);
    // Freeze caller-owned metadata before opening the transaction. Blob bytes
    // are already immutable. A v1 backup leaves the existing templates intact.
    final records = <String, Map<String, JSAny>>{
      BrowserStore.experiments: {
        for (final item in backup.experiments)
          item.id: jsonEncode(item.toJson()).toJS,
      },
      BrowserStore.plates: {
        for (final item in backup.plates)
          item.experimentId: jsonEncode(item.toJson()).toJS,
      },
      if (backup.includesTemplates)
        BrowserStore.templates: {
          for (final item in backup.templates)
            item.id: jsonEncode(item.toJson()).toJS,
        },
      BrowserStore.attachments: {
        for (final blob in backup.attachmentFiles.values)
          blob.digest: Uint8List.fromList(blob.bytes).toJS,
      },
      BrowserStore.deleted: {},
    };
    // Either the entire snapshot commits or IndexedDB rolls every change back,
    // including clears, on quota failures and other transaction errors.
    await BrowserStore.write(records.keys.toList(), (tx) {
      for (final entry in records.entries) {
        final store = tx.objectStore(entry.key);
        store.clear();
        for (final record in entry.value.entries) {
          store.put(record.value, record.key.toJS);
        }
      }
    });
  }
}

/// Compatibility constructor for screens which use device recovery by default.
class FileBackupRecoveryService extends BrowserBackupRecoveryService {
  const FileBackupRecoveryService({String? rootDirectory})
      : assert(rootDirectory == null);
}
