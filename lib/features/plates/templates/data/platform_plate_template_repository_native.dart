import 'file_plate_template_repository.dart';
import 'plate_template_repository.dart';

const PlateTemplateRepository defaultPlateTemplateRepository =
    FilePlateTemplateRepository();

PlateTemplateRepository accountPlateTemplateRepository(String scope) =>
    FilePlateTemplateRepository.forAccount(scope);
