import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'picked_bytes.dart';

class ImportedTextDocument {
  const ImportedTextDocument({required this.name, required this.content});

  final String name;
  final String content;
}

enum DocumentShareStatus { success, dismissed, unavailable }

abstract interface class DocumentExchangeService {
  Future<DocumentShareStatus> shareTextDocument({
    required String content,
    required String fileName,
    required String mimeType,
    String? subject,
    Rect? sharePositionOrigin,
  });

  Future<ImportedTextDocument?> pickTextDocument({
    required List<String> allowedExtensions,
    int? maxBytes,
  });
}

class PlatformDocumentExchangeService implements DocumentExchangeService {
  const PlatformDocumentExchangeService();

  @override
  Future<DocumentShareStatus> shareTextDocument({
    required String content,
    required String fileName,
    required String mimeType,
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(content), mimeType: mimeType)],
        fileNameOverrides: [fileName],
        subject: subject,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
    return switch (result.status) {
      ShareResultStatus.success => DocumentShareStatus.success,
      ShareResultStatus.dismissed => DocumentShareStatus.dismissed,
      ShareResultStatus.unavailable => DocumentShareStatus.unavailable,
    };
  }

  @override
  Future<ImportedTextDocument?> pickTextDocument({
    required List<String> allowedExtensions,
    int? maxBytes,
  }) async {
    final result = await FilePicker.pickFiles(
      allowMultiple: false,
      withReadStream: kIsWeb,
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (result == null || result.files.isEmpty) {
      return null;
    }

    final file = result.files.single;
    return ImportedTextDocument(
      name: file.name,
      content: utf8.decode(await readPickedBytes(file, maxBytes: maxBytes)),
    );
  }
}
