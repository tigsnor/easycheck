import 'dart:convert';
import 'dart:js_interop';

import '../../features/experiments/data/deleted_experiment_repository.dart';
import '../../features/experiments/data/experiment_repository.dart';
import '../../features/experiments/domain/experiment.dart';
import '../../features/plates/data/plate_repository.dart';
import '../../features/plates/domain/plate.dart';
import '../../features/plates/templates/data/plate_template_repository.dart';
import '../../features/plates/templates/domain/plate_template.dart';
import 'browser_store.dart';

Map<String, Object?> _decode(JSAny? value) =>
    jsonDecode((value as JSString).toDart) as Map<String, Object?>;

Future<void> _put<T>(String store, String id, Map<String, Object?> json,
    T Function(Map<String, Object?>) validate,
    {String? templateScope}) async {
  // Enforce the same domain validation as the native repositories before commit.
  final encoded = jsonEncode(json);
  validate(jsonDecode(encoded) as Map<String, Object?>);
  await BrowserStore.write(
      [store], (tx) => tx.objectStore(store).put(encoded.toJS, id.toJS),
      templateScope: templateScope);
}

Future<List<T>> _load<T>(String store, T Function(Map<String, Object?>) decode,
    DateTime Function(T) date,
    {String? templateScope}) async {
  final values = await BrowserStore.all(store, templateScope: templateScope);
  return values.map((value) => decode(_decode(value))).toList()
    ..sort((a, b) => date(b).compareTo(date(a)));
}

class BrowserExperimentRepository implements ExperimentRepository {
  const BrowserExperimentRepository();

  @override
  Future<List<Experiment>> loadExperiments() =>
      _load(BrowserStore.experiments, Experiment.fromJson, (e) => e.updatedAt);

  @override
  Future<void> saveExperiment(Experiment experiment) => _put(
      BrowserStore.experiments,
      experiment.id,
      experiment.toJson(),
      Experiment.fromJson);

  @override
  Future<void> deleteExperiment(String id) =>
      BrowserStore.remove(BrowserStore.experiments, id);
}

class BrowserPlateRepository implements PlateRepository {
  const BrowserPlateRepository();

  @override
  Future<Plate?> loadPlate(String experimentId) async {
    final value = await BrowserStore.get(BrowserStore.plates, experimentId);
    return value.isUndefinedOrNull ? null : Plate.fromJson(_decode(value));
  }

  @override
  Future<void> savePlate(Plate plate) => _put(
      BrowserStore.plates, plate.experimentId, plate.toJson(), Plate.fromJson);

  @override
  Future<void> deletePlate(String experimentId) =>
      BrowserStore.remove(BrowserStore.plates, experimentId);
}

class BrowserPlateTemplateRepository implements PlateTemplateRepository {
  const BrowserPlateTemplateRepository() : _scope = null;
  BrowserPlateTemplateRepository.forAccount(String scope) : _scope = scope {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(scope)) {
      throw ArgumentError('Invalid template storage scope.');
    }
  }
  final String? _scope;

  @override
  Future<List<PlateTemplate>> loadTemplates() => _load(BrowserStore.templates,
      PlateTemplate.fromJson, (template) => template.updatedAt,
      templateScope: _scope);

  @override
  Future<void> saveTemplate(PlateTemplate template) => _put(
      BrowserStore.templates,
      template.id,
      template.toJson(),
      PlateTemplate.fromJson,
      templateScope: _scope);

  @override
  Future<void> deleteTemplate(String id) =>
      BrowserStore.remove(BrowserStore.templates, id, templateScope: _scope);
}

class BrowserDeletedExperimentRepository
    implements DeletedExperimentRepository {
  const BrowserDeletedExperimentRepository();

  @override
  Future<List<DeletedExperiment>> load() => _load(BrowserStore.deleted,
      DeletedExperiment.fromJson, (entry) => entry.deletedAt);

  @override
  Future<void> save(DeletedExperiment entry) => _put(BrowserStore.deleted,
      entry.experiment.id, entry.toJson(), DeletedExperiment.fromJson);

  @override
  Future<void> remove(String experimentId) =>
      BrowserStore.remove(BrowserStore.deleted, experimentId);
}
