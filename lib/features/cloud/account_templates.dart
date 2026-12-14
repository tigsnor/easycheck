import '../plates/templates/data/plate_template_repository.dart';
import '../plates/templates/data/platform_plate_template_repository.dart';
import '../plates/templates/domain/plate_template.dart';
import 'plate_cloud_client.dart';

/// A captured editor can never start using a different account's store.
class AccountTemplates implements PlateTemplateRepository {
  AccountTemplates._(this._client, this._scope, this._store)
      : _generation = _client.sessionGeneration;

  static PlateTemplateRepository forSession(PlateCloudClient client,
      {required bool publicDevice}) {
    if (publicDevice || !client.signedIn) return const BuiltInTemplatesOnly();
    final scope = client.templateScope;
    if (scope == null) return const BuiltInTemplatesOnly();
    return AccountTemplates._(
        client, scope, accountPlateTemplateRepository(scope));
  }

  final PlateCloudClient _client;
  final int _generation;
  final String _scope;
  final PlateTemplateRepository _store;

  Future<T> _run<T>(Future<T> Function() action) async {
    void checkSession() {
      if (!_client.signedIn ||
          _client.sessionGeneration != _generation ||
          _client.templateScope != _scope) {
        throw StateError('로그인 세션이 변경되었습니다. 실험을 다시 열어 주세요.');
      }
    }

    checkSession();
    final result = await action();
    checkSession();
    return result;
  }

  @override
  Future<List<PlateTemplate>> loadTemplates() => _run(_store.loadTemplates);
  @override
  Future<void> saveTemplate(PlateTemplate template) =>
      _run(() => _store.saveTemplate(template));
  @override
  Future<void> deleteTemplate(String id) =>
      _run(() => _store.deleteTemplate(id));
}
