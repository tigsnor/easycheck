import '../features/attachments/data/browser_attachment_file_store.dart';
import '../features/backup/data/browser_backup_recovery_service.dart';
import '../features/experiments/presentation/experiments_home_screen.dart';
import '../shared/data/browser_repositories.dart';

const localHome = ExperimentsHomeScreen(
  repository: BrowserExperimentRepository(),
  plateRepository: BrowserPlateRepository(),
  deletedRepository: BrowserDeletedExperimentRepository(),
  plateTemplateRepository: BrowserPlateTemplateRepository(),
  attachmentFileStore: BrowserAttachmentFileStore(),
  recoveryService: BrowserBackupRecoveryService(),
);
