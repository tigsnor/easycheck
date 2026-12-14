import '../domain/plate_template.dart';

abstract class PlateTemplateRepository {
  Future<List<PlateTemplate>> loadTemplates();
  Future<void> saveTemplate(PlateTemplate template);
  Future<void> deleteTemplate(String id);
}

/// Public-device sessions and unverified accounts can use built-in examples
/// without accessing templates saved under any account or on the device.
class BuiltInTemplatesOnly implements PlateTemplateRepository {
  const BuiltInTemplatesOnly();

  @override
  Future<List<PlateTemplate>> loadTemplates() async => const [];
  @override
  Future<void> saveTemplate(PlateTemplate template) async =>
      throw StateError('이 세션에서는 개인 템플릿을 저장할 수 없습니다.');
  @override
  Future<void> deleteTemplate(String id) async =>
      throw StateError('이 세션에서는 개인 템플릿을 삭제할 수 없습니다.');
}
