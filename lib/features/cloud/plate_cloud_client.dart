import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

typedef CloudExperiment = ({String id, String title});
typedef CloudResult = ({double value, String unit, int revision});

class CloudFailure implements Exception {
  const CloudFailure(this.message, {this.conflict = false});
  final String message;
  final bool conflict;
}

/// An explicitly signed-in, in-memory session. Credentials are never written
/// to browser storage or included in error messages.
class PlateCloudClient {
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
  int _sessionId = 0;
  Future<void>? _refreshing;
  bool get signedIn => _access != null;

  void _clearSession() {
    _sessionId++;
    _access = _refresh = null;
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
      if (code == 'PT409') {
        throw const CloudFailure('다른 기기에서 이 well을 수정했습니다.', conflict: true);
      }
      if (response.statusCode == 403) {
        throw const CloudFailure('이 기록을 수정하거나 읽을 권한이 없습니다.');
      }
      throw const CloudFailure('클라우드 요청에 실패했습니다. 서버 설정과 연결을 확인해 주세요.');
    }
    return response;
  }

  Future<List<CloudExperiment>> experiments() async {
    final collected = <CloudExperiment>[];
    // PostgREST caps response sizes. Stable ordering lets large notebooks
    // retrieve additional pages without silently limiting the visible list.
    const pageSize = 100;
    for (var offset = 0;; offset += pageSize) {
      final response = await _api('GET', 'lab_experiments', query: {
        'select': 'id,title',
        'order': 'created_at.desc,id.desc',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      for (final row in rows) {
        collected.add((id: row['id'] as String, title: row['title'] as String));
      }
      if (rows.length < pageSize) return collected;
    }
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
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return {
      for (final row in rows)
        row['well'] as String: (
          value: (row['value'] as num).toDouble(),
          unit: row['unit'] as String,
          revision: row['revision'] as int,
        )
    };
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
