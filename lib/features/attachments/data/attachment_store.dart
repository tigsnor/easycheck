import 'dart:typed_data';

import '../domain/experiment_attachment.dart';

abstract interface class AttachmentFileStore {
  Future<void> write(AttachmentBlob blob);
  Future<Uint8List> read(ExperimentAttachment attachment);
}

typedef AccountAttachments = ({
  List<ExperimentAttachment> active,
  List<ExperimentAttachment> removed,
  bool readOnly,
});

/// Account writes commit metadata and original together, outside the note.
abstract interface class AccountAttachmentStore {
  Future<AccountAttachments> load();
  Future<AccountAttachments> save(ExperimentAttachment item,
      {AttachmentBlob? blob, bool removed = false});
  Future<Uint8List> read(ExperimentAttachment item);
}
