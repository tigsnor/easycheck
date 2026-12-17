import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'recovery_store_api.dart';

RecoveryStore platformRecoveryStore() => const FileRecoveryStore();

class FileRecoveryStore implements RecoveryStore {
  const FileRecoveryStore({this.rootDirectory});

  final String? rootDirectory;

  Future<Directory> _directory(String bucket) async {
    final root = rootDirectory ?? (await getApplicationSupportDirectory()).path;
    return Directory('$root/$recoveryNamespace/$bucket');
  }

  @override
  Future<Map<String, String>> read(String bucket) async {
    checkRecoveryKeys(bucket);
    final directory = await _directory(bucket);
    final records = <String, String>{};
    try {
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File) continue;
        final id = entry.uri.pathSegments.last;
        if (!isRecoveryKey(id)) continue;
        try {
          final bytes = await entry.readAsBytes();
          try {
            records[id] = utf8.decode(bytes);
          } on FormatException {
            // One damaged file must not hide intact drafts. An invalid
            // envelope still permits an explicit, byte-checked discard.
            records[id] = 'invalid-utf8:${base64Encode(bytes)}';
          }
        } on PathNotFoundException {
          // Another editor has already removed this draft.
        }
      }
    } on PathNotFoundException {
      // No drafts for this bucket yet.
    }
    return records;
  }

  @override
  Future<void> write(String bucket, String id, String value) async {
    checkRecoveryKeys(bucket, id);
    final directory = await _directory(bucket);
    await directory.create(recursive: true);
    // Publish only a fully flushed file. A crash before rename leaves the
    // prior record intact and the temporary file invisible to readers.
    final target = '${directory.path}/$id';
    final temporary = File('$target.${const Uuid().v4()}.tmp');
    await temporary.create(exclusive: true);
    try {
      await temporary.writeAsString(value, flush: true);
      await temporary.rename(target);
    } on Object {
      try {
        await temporary.delete();
      } on FileSystemException {
        // Preserve the original write failure if cleanup also fails.
      }
      rethrow;
    }
  }

  @override
  Future<void> remove(String bucket, String id) async {
    checkRecoveryKeys(bucket, id);
    final directory = await _directory(bucket);
    try {
      await File('${directory.path}/$id').delete();
    } on PathNotFoundException {
      // Idempotent even when another editor has already removed the record.
    }
  }
}
