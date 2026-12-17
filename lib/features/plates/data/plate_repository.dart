import '../domain/plate.dart';

abstract class PlateRepository {
  Future<void> deletePlate(String experimentId);
  Future<Plate?> loadPlate(String experimentId);
  Future<void> savePlate(Plate plate);
}

/// A shared Plate can become read-only on another device. The access mode
/// is refreshed together with the Plate rather than trusting the open note.
abstract interface class PlateAccess {
  bool get readOnly;
}

/// A draft from before a completion must not enter a new correction session.
abstract interface class PlateRecoveryScope {
  String get recoveryFence;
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
