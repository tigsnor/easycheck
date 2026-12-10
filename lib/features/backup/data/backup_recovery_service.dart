import '../domain/easycheck_backup_service.dart';

abstract interface class BackupRecoveryService {
  Future<void> recover(EasyCheckBackup backup);
}
