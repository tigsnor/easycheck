import 'dart:typed_data';

import '../domain/experiment_attachment.dart';

abstract interface class AttachmentFileStore {
  Future<void> write(AttachmentBlob blob);
  Future<Uint8List> read(ExperimentAttachment attachment);
}
