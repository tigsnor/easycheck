import '../domain/experiment.dart';

abstract class ExperimentRepository {
  Future<List<Experiment>> loadExperiments();
  Future<void> saveExperiment(Experiment experiment);
  Future<void> deleteExperiment(String id);
}

/// A newer copy of this note is already stored on the server.
class ExperimentWriteConflict implements Exception {
  const ExperimentWriteConflict();
}

class ExperimentRepositoryFailure implements Exception {
  const ExperimentRepositoryFailure(this.message);

  final String message;
}
