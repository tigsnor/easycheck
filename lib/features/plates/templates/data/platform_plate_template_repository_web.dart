import '../../../../shared/data/browser_repositories.dart';
import 'plate_template_repository.dart';

const PlateTemplateRepository defaultPlateTemplateRepository =
    BrowserPlateTemplateRepository();

PlateTemplateRepository accountPlateTemplateRepository(String scope) =>
    BrowserPlateTemplateRepository.forAccount(scope);
