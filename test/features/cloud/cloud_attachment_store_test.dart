import 'dart:convert';
import 'package:easycheck/features/attachments/domain/experiment_attachment.dart';
import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('originals are lazy, versioned, verified and scoped to the session',
      () async {
    final blob = AttachmentBlob([0, 1, 255]);
    final item = ExperimentAttachment(
        id: 'a',
        fileName: '자료.csv',
        digest: blob.digest,
        byteLength: 3,
        addedAt: DateTime.utc(2026));
    var version = 0;
    var reads = 0;
    var corrupt = false;
    final client =
        PlateCloudClient('https://test.invalid', 'sb_publishable_test',
            transport: MockClient((request) async {
      http.Response json(Object value) =>
          http.Response.bytes(utf8.encode(jsonEncode(value)), 200);
      if (request.url.path.endsWith('token')) {
        return json({'access_token': 'test', 'refresh_token': 'refresh'});
      }
      final body = jsonDecode(request.body);
      expect(body['p_experiment_id'], 'e');
      expect(request.headers['Authorization'], 'Bearer test');
      if (request.url.path.endsWith('read_lab_attachment')) {
        reads++;
        expect(body['p_id'], 'a');
        return json(base64Encode(corrupt ? [0, 0, 0] : blob.bytes));
      }
      if (request.url.path.endsWith('save_lab_attachment')) {
        expect(body['p_expected_revision'], version);
        expect(
            body['p_content'], version == 0 ? base64Encode(blob.bytes) : null);
        version++;
      }
      return json({
        'readOnly': false,
        'items': [
          if (version > 0)
            {
              ...item.toJson(),
              'revision': version,
              'removed': body['p_removed'] ?? false
            }
        ]
      });
    }));
    addTearDown(client.dispose);
    await client.signIn('one', 'test');
    final store = CloudAttachmentStore(client, 'e');
    expect((await store.load()).active, isEmpty);
    final saved = await store.save(item, blob: blob);
    expect(saved.active.single.fileName, '자료.csv');
    expect(reads, 0);
    expect(await store.read(item), blob.bytes);
    corrupt = true;
    await expectLater(store.read(item), throwsA(isA<FormatException>()));
    expect((await store.save(item, removed: true)).removed.single.id, 'a');
    expect((await store.save(item)).active.single.id, 'a');
    await client.signIn('two', 'test');
    await expectLater(store.load(), throwsA(isA<StateError>()));
    await expectLater(store.read(item), throwsA(isA<StateError>()));
    expect(reads, 2);
  });
}
