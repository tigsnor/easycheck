import 'dart:js_interop';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../shared/data/browser_store.dart';
import '../domain/experiment_attachment.dart';
import 'attachment_store.dart';

/// Stores the bytes separately from the note so loading a list never reads photos.
class BrowserAttachmentFileStore implements AttachmentFileStore {
  const BrowserAttachmentFileStore();

  @override
  Future<void> write(AttachmentBlob blob) => BrowserStore.write(
        [BrowserStore.attachments],
        (tx) => tx
            .objectStore(BrowserStore.attachments)
            .put(Uint8List.fromList(blob.bytes).toJS, blob.digest.toJS),
      );

  @override
  Future<Uint8List> read(ExperimentAttachment attachment) async {
    ExperimentAttachment.fromJson(attachment.toJson());
    final value =
        await BrowserStore.get(BrowserStore.attachments, attachment.digest);
    if (value == null || !value.isA<JSUint8Array>()) {
      throw FormatException(
          '${attachment.fileName}: 원본이 없거나 손상되었습니다. 백업에서 복원해주세요.');
    }
    final bytes = (value as JSUint8Array).toDart;
    if (bytes.length != attachment.byteLength ||
        sha256.convert(bytes).toString() != attachment.digest) {
      throw FormatException(
          '${attachment.fileName}: 원본이 손상되었습니다. 백업에서 복원해주세요.');
    }
    return bytes;
  }
}

/// Compatibility constructor for screens which use the device store by default.
class FileAttachmentFileStore extends BrowserAttachmentFileStore {
  const FileAttachmentFileStore({this.rootDirectory})
      : assert(rootDirectory == null);
  final String? rootDirectory;
}
