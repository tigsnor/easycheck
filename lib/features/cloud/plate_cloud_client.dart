import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../attachments/data/attachment_store.dart';
import '../attachments/domain/experiment_attachment.dart';
import '../experiments/domain/experiment.dart';

part 'cloud_attachment_store.dart';

typedef CloudExperiment = ({
  String id,
  String title,
  DateTime? createdAt,
  DateTime? updatedAt,
  ExperimentStatus? status,
});
typedef CloudResult = ({double value, String unit, int revision});
typedef CloudPlateSnapshot = ({
  int revision,
  ExperimentStatus? status,
  Map<String, Object?>? plate,
  Map<String, CloudResult> results,
});
typedef CloudNoteSnapshot = ({
  int revision,
  String title,
  DateTime createdAt,
  String? createdAtUtc,
  ExperimentStatus? status,
  Map<String, Object?>? note,
});

class CloudFailure implements Exception {
  const CloudFailure(this.message, {this.conflict = false});
  final String message;
  final bool conflict;
}

class CloudPlateUnavailable extends CloudFailure {
  const CloudPlateUnavailable() : super('서버에 Plate 동기화 설정이 필요합니다.');
}

class CloudNoteUnavailable extends CloudFailure {
  const CloudNoteUnavailable() : super('서버에 실험 노트 동기화 설정이 필요합니다.');
}

class _OptionalColumnUnavailable implements Exception {}

/// An explicitly signed-in, in-memory session. Credentials are never written
/// to browser storage or included in error messages.
class PlateCloudClient {
  static const _listFields = 'id,title,created_at';
  static const _activityFields = '$_listFields,updated_at';
  static const _statusFields = '$_listFields,note_status';
  static const _allFields = '$_activityFields,note_status';
  static final _wellLabel = RegExp(r'^[A-H]([1-9]|1[0-2])$');

  PlateCloudClient(String url, this._key, {http.Client? transport})
      : _base = Uri.parse(url),
        _transport = transport ?? http.Client() {
    final loopback =
        const {'localhost', '127.0.0.1', '::1'}.contains(_base.host);
    if (_base.host.isEmpty ||
        _base.userInfo.isNotEmpty ||
        _base.hasQuery ||
        _base.hasFragment ||
        (_base.scheme != 'https' && !(_base.scheme == 'http' && loopback))) {
      throw const CloudFailure('서버 주소 설정을 확인해 주세요.');
    }
    if (!_isPublicKey(_key)) {
      throw const CloudFailure('Supabase 공개 키 설정을 확인해 주세요.');
    }
  }

  static bool _isPublicKey(String key) {
    if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) return true;
    // Local Supabase and older projects can expose the legacy anon JWT.
    final parts = key.split('.');
    if (parts.length != 3 || parts.any((part) => part.isEmpty)) return false;
    try {
      final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return payload is Map && payload['role'] == 'anon';
    } on FormatException {
      return false;
    }
  }

  final Uri _base;
  final String _key;
  final http.Client _transport;
  String? _access, _refresh;
  String? _templateScope;

  /// Stable across email changes and token renewals. Never use user-entered
  /// email or an unverified previous login to choose a local store.
  String? get templateScope => signedIn ? _templateScope : null;
  int _sessionId = 0;
  Future<void>? _refreshing;
  bool get signedIn => _access != null;
  int get sessionGeneration => _sessionId;

  void _clearSession() {
    _sessionId++;
    _access = _refresh = _templateScope = null;
    _refreshing = null;
  }

  void _checkSession(int id) {
    if (id != _sessionId) throw const CloudFailure('로그인 계정이 변경되었습니다.');
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? token,
    String? prefer,
  }) async {
    final uri = _base.replace(
        path: '${_base.path.replaceFirst(RegExp(r'/+$'), '')}$path',
        queryParameters: query);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'apikey': _key,
        if (token != null) 'Authorization': 'Bearer $token',
        if (body != null) 'Content-Type': 'application/json',
        if (prefer != null) 'Prefer': prefer,
      });
    if (body != null) request.body = jsonEncode(body);
    try {
      return await _transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const CloudFailure('서버 응답이 지연되고 있습니다. 새로고침해 저장 여부를 확인해 주세요.');
    } on http.ClientException {
      throw const CloudFailure('서버에 연결하지 못했습니다. 네트워크를 확인해 주세요.');
    }
  }

  Future<void> signIn(String email, String password) async {
    _clearSession();
    final id = _sessionId;
    final response = await _request('POST', '/auth/v1/token',
        query: {'grant_type': 'password'},
        body: {'email': email, 'password': password});
    _checkSession(id);
    if (response.statusCode != 200) {
      throw CloudFailure(
          response.statusCode == 400 || response.statusCode == 401
              ? '이메일과 비밀번호 또는 계정 확인 상태를 확인해 주세요.'
              : '로그인 요청을 처리하지 못했습니다. 잠시 후 다시 시도해 주세요.');
    }
    _session(response);
  }

  void _session(http.Response response) {
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final access = data['access_token'], refresh = data['refresh_token'];
    if (access is! String ||
        refresh is! String ||
        access.isEmpty ||
        refresh.isEmpty) {
      throw const CloudFailure('로그인 세션을 확인할 수 없습니다.');
    }
    final user = data['user'];
    final id = user is Map ? user['id'] : null;
    if (id is String && id.trim().isNotEmpty) {
      final scope = sha256
          .convert(utf8.encode(jsonEncode([
            _base.origin,
            _base.path.replaceFirst(RegExp(r'/+$'), ''),
            id,
          ])))
          .toString();
      if (_templateScope != null && _templateScope != scope) {
        _clearSession();
        throw const CloudFailure('로그인 계정이 변경되었습니다. 다시 로그인해 주세요.');
      }
      _templateScope = scope;
    }
    _access = access;
    _refresh = refresh;
  }

  Future<void> signOut() async {
    final token = _access;
    _clearSession();
    if (token == null) return;
    final response = await _request('POST', '/auth/v1/logout',
        query: {'scope': 'local'}, token: token);
    if (response.statusCode >= 400 && response.statusCode != 401) {
      throw const CloudFailure('이 기기에서 로그아웃했습니다. 서버 세션 해제에 실패했습니다.');
    }
  }

  Future<void> _renewSession(int id) async {
    try {
      final response = await _request('POST', '/auth/v1/token',
          query: {'grant_type': 'refresh_token'},
          body: {'refresh_token': _refresh});
      _checkSession(id);
      if (response.statusCode == 200) {
        _session(response);
        return;
      }
      if (const {400, 401, 403}.contains(response.statusCode)) {
        _clearSession();
        throw const CloudFailure('세션이 만료되었습니다. 다시 로그인해 주세요.');
      }
      throw const CloudFailure('세션을 갱신하지 못했습니다. 다시 시도해 주세요.');
    } finally {
      if (_sessionId == id) _refreshing = null;
    }
  }

  Future<http.Response> _api(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? prefer,
  }) async {
    final id = _sessionId;
    final originalToken = _access;
    if (originalToken == null) throw const CloudFailure('다시 로그인해 주세요.');
    Future<http.Response> send(String token) =>
        _request(method, '/rest/v1/$path',
            token: token, query: query, body: body, prefer: prefer);
    var response = await send(originalToken);
    _checkSession(id);
    if (response.statusCode == 401) {
      if (_access == originalToken) {
        await (_refreshing ??= _renewSession(id));
      }
      _checkSession(id);
      response = await send(_access!);
      _checkSession(id);
      if (response.statusCode == 401) {
        _clearSession();
        throw const CloudFailure('세션이 만료되었습니다. 다시 로그인해 주세요.');
      }
    }
    if (response.statusCode >= 400) {
      Object? code;
      try {
        code = (jsonDecode(response.body) as Map)['code'];
      } on FormatException {
        // A gateway can return an HTML error page.
      } on TypeError {
        // A proxy can return a non-object response.
      }
      if (response.statusCode == 404 && code == 'PGRST202') {
        if (path.contains('lab_attachment')) {
          throw const CloudFailure('서버에 첨부파일 동기화 SQL을 먼저 적용해 주세요.');
        }
        if (path == 'rpc/load_lab_plate') throw const CloudPlateUnavailable();
        if (path == 'rpc/load_lab_note') throw const CloudNoteUnavailable();
        if (path == 'rpc/save_lab_note' &&
            body is Map &&
            body.containsKey('p_expected_plate_revision')) {
          throw const CloudFailure('서버의 실험 완료·보관 설정을 확인한 뒤 다시 점검해 주세요.');
        }
      }
      if (path == 'lab_experiments' &&
          method == 'GET' &&
          response.statusCode == 400 &&
          (code == '42703' || code == 'PGRST204') &&
          query?['select'] != _listFields) {
        throw _OptionalColumnUnavailable();
      }
      if (code == 'PT409') {
        throw CloudFailure(
            switch (path) {
              'rpc/save_lab_attachment' =>
                '첨부 정보 또는 실험 상태가 변경되었습니다. 목록을 새로고침해 주세요.',
              'rpc/save_lab_plate' => '다른 기기에서 이 Plate를 수정했습니다.',
              'rpc/save_lab_note' => '다른 기기에서 이 실험 노트를 수정했습니다.',
              _ => '다른 기기에서 이 well을 수정했습니다.',
            },
            conflict: true);
      }
      if (path == 'rpc/save_lab_attachment') {
        if (code == 'PT413') {
          throw const CloudFailure('휴지통 포함 계정 한도는 50 MiB, 500개입니다.');
        }
        if (response.statusCode == 413) {
          throw const CloudFailure('전송 용량을 초과했습니다. 더 작은 파일을 선택해 주세요.');
        }
        if (code == '22023') {
          throw const CloudFailure('파일 정보와 원본 크기, 설명 길이를 확인해 주세요.');
        }
      }
      if (path == 'rpc/save_lab_note') {
        if (response.statusCode == 413) {
          throw const CloudFailure('실험 노트 기록이 너무 커서 저장할 수 없습니다.');
        }
        if (code == '22023') {
          throw const CloudFailure(
              '실험 노트의 제목과 기록 형식을 확인해 주세요. 노트는 4MB까지 저장할 수 있습니다.');
        }
      }
      if (path == 'rpc/save_lab_plate') {
        if (response.statusCode == 413) {
          throw const CloudFailure('Plate 기록이 너무 커서 저장할 수 없습니다.');
        }
        if (code == '22003') {
          throw const CloudFailure('저장할 수 있는 범위의 측정값인지 확인해 주세요.');
        }
        if (code == '22023') {
          throw const CloudFailure(
              'Plate 좌표와 결과 단위를 확인해 주세요. Plate 기록은 4MB까지 저장할 수 있습니다.');
        }
      }
      if (response.statusCode == 403) {
        throw const CloudFailure('이 기록을 수정하거나 읽을 권한이 없습니다.');
      }
      throw const CloudFailure('클라우드 요청에 실패했습니다. 서버 설정과 연결을 확인해 주세요.');
    }
    return response;
  }

  Future<List<CloudExperiment>> experiments() async {
    final session = _sessionId;
    // Activity and note lifecycle were deployed separately. Retry only when
    // PostgREST explicitly reports an unavailable column, never on a 403.
    for (final fields in [_allFields, _activityFields, _statusFields]) {
      try {
        return await _listExperiments(session, fields);
      } on _OptionalColumnUnavailable {
        continue;
      }
    }
    return _listExperiments(session, _listFields);
  }

  static ExperimentStatus? _status(Map row) {
    if (!row.containsKey('note_status')) return null;
    final status = ExperimentStatus.values
        .where((item) => item.name == row['note_status'])
        .firstOrNull;
    if (status == null) throw const CloudFailure('서버의 실험 상태를 확인할 수 없습니다.');
    return status;
  }

  Future<List<CloudExperiment>> _listExperiments(
      int session, String fields) async {
    final collected = <CloudExperiment>[];
    // Page by immutable fields so an edit on another device cannot move a row
    // across the page boundary while we are reading the list.
    const pageSize = 100;
    for (var offset = 0;; offset += pageSize) {
      _checkSession(session);
      final response = await _api('GET', 'lab_experiments', query: {
        'select': fields,
        'order': 'created_at.desc,id.desc',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      for (final row in rows) {
        collected.add((
          id: row['id'] as String,
          status: _status(row),
          title: row['title'] as String,
          createdAt:
              DateTime.tryParse(row['created_at'] as String? ?? '')?.toUtc(),
          updatedAt:
              DateTime.tryParse(row['updated_at'] as String? ?? '')?.toUtc(),
        ));
      }
      if (rows.length < pageSize) break;
    }
    if (collected.any((experiment) => experiment.updatedAt != null)) {
      collected.sort(_newestFirst);
    }
    return collected;
  }

  static int _newestFirst(CloudExperiment a, CloudExperiment b) {
    int descending(DateTime? left, DateTime? right) {
      if (left == null) return right == null ? 0 : 1;
      if (right == null) return -1;
      return right.compareTo(left);
    }

    final activity =
        descending(a.updatedAt ?? a.createdAt, b.updatedAt ?? b.createdAt);
    if (activity != 0) return activity;
    final creation = descending(a.createdAt, b.createdAt);
    return creation != 0 ? creation : b.id.compareTo(a.id);
  }

  Future<void> create(String id, String title) async {
    // The same id is used for retries; duplicate inserts do not replace data.
    await _api('POST', 'lab_experiments',
        body: {'id': id, 'title': title},
        prefer: 'resolution=ignore-duplicates,return=minimal');
  }

  Future<Map<String, CloudResult>> results(String experimentId) async {
    final response = await _api('GET', 'lab_well_results', query: {
      'experiment_id': 'eq.$experimentId',
      'select': 'well,value,unit,revision',
    });
    return _decodeResults(jsonDecode(utf8.decode(response.bodyBytes)));
  }

  Map<String, CloudResult> _decodeResults(Object? data) {
    if (data is! List) throw const FormatException('Invalid well results.');
    final results = <String, CloudResult>{};
    for (final row in data) {
      if (row is! Map) throw const FormatException('Invalid well result.');
      final well = row['well'];
      final value = row['value'];
      final unit = row['unit'];
      final revision = row['revision'];
      if (well is! String ||
          !_wellLabel.hasMatch(well) ||
          results.containsKey(well) ||
          value is! num ||
          !value.isFinite ||
          unit is! String ||
          revision is! int ||
          revision <= 0) {
        throw const FormatException('Invalid well result.');
      }
      results[well] = (value: value.toDouble(), unit: unit, revision: revision);
    }
    return results;
  }

  Future<CloudPlateSnapshot> loadPlate(String experimentId) async {
    final response = await _api('POST', 'rpc/load_lab_plate',
        body: {'p_experiment_id': experimentId});
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || !data.containsKey('plate')) {
        throw const FormatException('Invalid Plate snapshot.');
      }
      final revision = data['revision'];
      final plate = data['plate'];
      if (revision is! int ||
          revision < 0 ||
          (plate != null && plate is! Map)) {
        throw const FormatException('Invalid Plate snapshot.');
      }
      return (
        revision: revision,
        plate: plate == null ? null : Map<String, Object?>.from(plate),
        status: _status(data),
        results: _decodeResults(data['results']),
      );
    } on FormatException {
      throw const CloudFailure('서버 Plate 기록을 읽을 수 없습니다.');
    }
  }

  Future<int> savePlate(String experimentId, int expectedRevision,
      Map<String, Object?> plate) async {
    final response = await _api('POST', 'rpc/save_lab_plate', body: {
      'p_experiment_id': experimentId,
      'p_expected_revision': expectedRevision,
      'p_plate': plate,
    });
    try {
      final revision = jsonDecode(response.body);
      if (revision is! int || revision <= expectedRevision) {
        throw const FormatException('Invalid Plate revision.');
      }
      return revision;
    } on FormatException {
      throw const CloudFailure('서버에서 Plate 저장 결과를 확인하지 못했습니다. 새로고침해 주세요.');
    }
  }

  Future<CloudNoteSnapshot> loadNote(String experimentId) async {
    final response = await _api('POST', 'rpc/load_lab_note',
        body: {'p_experiment_id': experimentId});
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || !data.containsKey('note')) {
        throw const FormatException('Invalid note snapshot.');
      }
      final revision = data['revision'];
      final title = data['title'];
      final timestamp = data['created_at'];
      final note = data['note'];
      if (revision is! int ||
          revision < 0 ||
          title is! String ||
          title.trim().isEmpty ||
          timestamp is! String ||
          (note != null && note is! Map) ||
          (note == null) != (revision == 0)) {
        throw const FormatException('Invalid note snapshot.');
      }
      final createdAt = DateTime.parse(timestamp).toUtc();
      return (
        revision: revision,
        title: title,
        createdAt: createdAt,
        createdAtUtc: _exactUtc(timestamp, createdAt),
        status: _status(data),
        note: note == null ? null : Map<String, Object?>.from(note),
      );
    } on FormatException {
      throw const CloudFailure('서버 실험 노트 기록을 읽을 수 없습니다.');
    }
  }

  // DateTime on the web rounds a PostgreSQL microsecond timestamp down
  // to milliseconds. The RPC compares creation times without rounding.
  static String _exactUtc(String raw, DateTime utc) {
    final normalized = utc.toIso8601String();
    if (utc.microsecond != 0) return normalized;
    final tail = RegExp(r'[.]\d{3}(\d{1,3})(?:Z|[+-]\d{2}:\d{2})$')
        .firstMatch(raw)?[1]
        ?.padRight(3, '0');
    if (tail == null || tail == '000') return normalized;
    return '${normalized.substring(0, normalized.length - 1)}${tail}Z';
  }

  Future<int> saveNote(String experimentId, int expectedRevision,
          Map<String, Object?> note) =>
      _saveNote(experimentId, expectedRevision, note, null);

  Future<int> saveReviewedNote(String experimentId, int expectedRevision,
          Map<String, Object?> note, int reviewedPlateRevision) =>
      _saveNote(experimentId, expectedRevision, note, reviewedPlateRevision);

  Future<int> _saveNote(String experimentId, int expectedRevision,
      Map<String, Object?> note, int? reviewedPlateRevision) async {
    final response = await _api('POST', 'rpc/save_lab_note', body: {
      'p_experiment_id': experimentId,
      'p_expected_revision': expectedRevision,
      'p_note': note,
      if (reviewedPlateRevision != null)
        'p_expected_plate_revision': reviewedPlateRevision,
    });
    try {
      final revision = jsonDecode(response.body);
      if (revision is! int || revision <= expectedRevision) {
        throw const FormatException('Invalid note revision.');
      }
      return revision;
    } on FormatException {
      throw const CloudFailure('서버에서 실험 노트 저장 결과를 확인하지 못했습니다. 새로고침해 주세요.');
    }
  }

  Future<CloudResult> save(String experimentId, String well, double value,
      String unit, int expectedRevision) async {
    final response = await _api('POST', 'rpc/save_well_result', body: {
      'p_experiment_id': experimentId,
      'p_well': well,
      'p_value': value,
      'p_unit': unit,
      'p_expected_revision': expectedRevision,
    });
    return (
      value: value,
      unit: unit,
      revision: jsonDecode(response.body) as int
    );
  }

  void dispose() {
    _clearSession();
    _transport.close();
  }
}
