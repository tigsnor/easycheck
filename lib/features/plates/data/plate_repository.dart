import '../domain/plate.dart';

abstract class PlateRepository {
  Future<void> deletePlate(String experimentId);
  Future<Plate?> loadPlate(String experimentId);
  Future<void> savePlate(Plate plate);
}

/// The persisted Plate changed after this editor loaded its copy.
class PlateWriteConflict implements Exception {
  const PlateWriteConflict();
}

/// A storage error with a message suitable for the editor.
class PlateRepositoryFailure implements Exception {
  const PlateRepositoryFailure(this.message);

  final String message;
}
