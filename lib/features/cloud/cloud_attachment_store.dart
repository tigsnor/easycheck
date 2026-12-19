part of 'plate_cloud_client.dart';

/// Bound to one signed-in editor. A previous device's stale metadata can
/// never be rebased onto a newer revision without an explicit refresh.
class CloudAttachmentStore implements AccountAttachmentStore {
  CloudAttachmentStore(this._client, this._experimentId)
      : _session = _client.sessionGeneration;
  final PlateCloudClient _client;
  final String _experimentId;
  final int _session;
  Map<String, int> _versions = {};
  bool _busy = false;

  Future<T> _call<T>(
      String rpc, Map<String, Object?> args, T Function(Object?) parse) async {
    if (_busy || _session != _client.sessionGeneration || !_client.signedIn) {
      throw StateError('첨부 요청을 진행할 수 없습니다. 계정과 진행 중인 작업을 확인해 주세요.');
    }
    _busy = true;
    try {
      final response = await _client._api('POST', 'rpc/$rpc', body: {
        'p_experiment_id': _experimentId,
        ...args,
      });
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } on CloudFailure catch (e) {
      throw StateError(e.message);
    } on FormatException {
      throw const FormatException('첨부파일 형식이나 원본 내용이 일치하지 않습니다.');
    } on TypeError {
      throw const FormatException('첨부파일 응답을 확인하지 못했습니다.');
    } finally {
      _busy = false;
    }
  }

  AccountAttachments _list(Object? raw) {
    final data = raw as Map<String, dynamic>;
    final readOnly = data['readOnly'] as bool;
    final versions = <String, int>{};
    final active = <ExperimentAttachment>[];
    final removed = <ExperimentAttachment>[];
    for (final entry in data['items'] as List) {
      final item = ExperimentAttachment.fromJson(entry as Map<String, dynamic>);
      final revision = entry['revision'] as int;
      if (revision < 1 || versions.containsKey(item.id)) {
        throw const FormatException('첨부 목록의 버전이 올바르지 않습니다.');
      }
      versions[item.id] = revision;
      ((entry['removed'] as bool) ? removed : active).add(item);
    }
    _versions = versions;
    return (active: active, removed: removed, readOnly: readOnly);
  }

  @override
  Future<AccountAttachments> load() => _call('load_lab_attachments', {}, _list);

  @override
  Future<AccountAttachments> save(ExperimentAttachment item,
      {AttachmentBlob? blob, bool removed = false}) async {
    final revision = _versions[item.id];
    if ((blob == null) == (revision == null)) {
      throw StateError('첨부 목록을 새로고침해 주세요.');
    }
    return _call(
        'save_lab_attachment',
        {
          'p_item': item.toJson(),
          'p_expected_revision': revision ?? 0,
          'p_removed': removed,
          'p_content': blob == null ? null : base64Encode(blob.bytes),
        },
        _list);
  }

  @override
  Future<Uint8List> read(ExperimentAttachment item) =>
      _call('read_lab_attachment', {'p_id': item.id}, (raw) {
        final blob = AttachmentBlob(base64Decode(raw as String));
        if (blob.digest != item.digest ||
            blob.bytes.length != item.byteLength) {
          throw const FormatException('원본 파일의 내용이 일치하지 않습니다.');
        }
        return blob.bytes;
      });
}
