import 'dart:async';
import 'dart:convert';

import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const key = 'sb_publishable_test';
  http.Response json(Object data, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(data)), status,
          headers: {'content-type': 'application/json'});
  http.Response session(String access, String refresh) =>
      json({'access_token': access, 'refresh_token': refresh});
  PlateCloudClient client(
          Future<http.Response> Function(http.Request) handler) =>
      PlateCloudClient('https://pilot.example', key,
          transport: MockClient(handler));

  test('auth requires HTTPS outside loopback and a public key', () {
    String jwt(String role) =>
        'header.${base64Url.encode(utf8.encode(jsonEncode({
              'role': role
            })))}.signature';
    for (final url in [
      'http://example.com',
      'https://x@example.com',
      'file:///tmp'
    ]) {
      expect(() => PlateCloudClient(url, key), throwsA(isA<CloudFailure>()));
    }
    for (final invalid in [
      '',
      'sb_secret_hidden',
      jwt('service_role'),
      'x.@@.x'
    ]) {
      expect(() => PlateCloudClient('https://pilot.example', invalid),
          throwsA(isA<CloudFailure>()));
    }
    PlateCloudClient('http://localhost:54321', jwt('anon')).dispose();
  });

  test(
      'authenticated requests use a stable id, UTF-8 titles and expected well revisions',
      () async {
    final requests = <http.Request>[];
    final api = client((request) async {
      requests.add(request);
      expect(request.headers['apikey'], key);
      if (request.url.path == '/auth/v1/token') {
        expect(request.url.queryParameters, {'grant_type': 'password'});
        expect(jsonDecode(request.body),
            {'email': 'a@example.com', 'password': 'value'});
        return session('access', 'refresh');
      }
      expect(request.headers['Authorization'], 'Bearer access');
      switch (request.url.path) {
        case '/rest/v1/lab_experiments':
          if (request.method == 'GET') {
            return json([
              {
                'id': '1',
                'title': '실험 1',
                'created_at': '2026-01-01T09:00:00+09:00'
              }
            ]);
          }
          expect(jsonDecode(request.body), {'id': '1', 'title': '실험 1'});
          expect(request.headers['Prefer'], contains('ignore-duplicates'));
          return http.Response('', 201);
        case '/rest/v1/lab_well_results':
          expect(request.url.queryParameters['experiment_id'], 'eq.1');
          return json([
            {'well': 'H12', 'value': 0, 'unit': '단위', 'revision': 2}
          ]);
        case '/rest/v1/rpc/save_well_result':
          expect(jsonDecode(request.body), {
            'p_experiment_id': '1',
            'p_well': 'H12',
            'p_value': 2.5,
            'p_unit': '단위',
            'p_expected_revision': 2
          });
          return json(3);
        case '/auth/v1/logout':
          expect(request.url.queryParameters['scope'], 'local');
          return http.Response('', 204);
        default:
          throw StateError(request.url.path);
      }
    });
    addTearDown(api.dispose);
    await api.signIn('a@example.com', 'value');
    await api.create('1', '실험 1');
    expect(await api.experiments(), [
      (
        id: '1',
        title: '실험 1',
        createdAt: DateTime.utc(2026),
        updatedAt: null,
        status: null
      )
    ]);
    expect(
        (await api.results('1'))['H12'], (value: 0.0, unit: '단위', revision: 2));
    expect(await api.save('1', 'H12', 2.5, '단위', 2),
        (value: 2.5, unit: '단위', revision: 3));
    await api.signOut();
    expect(api.signedIn, false);
    await expectLater(api.experiments(), throwsA(isA<CloudFailure>()));
    expect(requests.length, 6);
  });

  test('recent saves sort across pages without fetching individual notes',
      () async {
    final offsets = <String>[];
    final api = client((request) async {
      if (request.url.path == '/auth/v1/token') {
        return session('access', 'refresh');
      }
      expect(request.url.path, '/rest/v1/lab_experiments');
      final query = request.url.queryParameters;
      expect(query['select'], 'id,title,created_at,updated_at,note_status');
      expect(query['order'], 'created_at.desc,id.desc');
      expect(query['limit'], '100');
      offsets.add(query['offset']!);
      if (query['offset'] == '0') {
        return json([
          for (var i = 100; i > 0; i--)
            {
              'id': 'exp-${i.toString().padLeft(3, '0')}',
              'title': '실험 $i',
              'created_at': '2026-12-01T03:00:00Z',
              'updated_at': null,
            }
        ]);
      }
      return json([
        {
          'id': 'older',
          'title': '같은 시각',
          'created_at': '2026-11-10T01:00:00Z',
          'updated_at': '2026-12-01T12:00:00+09:00'
        },
        {
          'id': 'recent',
          'title': '최근 저장',
          'note_status': 'correcting',
          'created_at': '2026-11-09T01:00:00Z',
          'updated_at': '2026-12-01T12:01:00+09:00'
        },
      ]);
    });
    addTearDown(api.dispose);
    await api.signIn('a', 'b');
    final experiments = await api.experiments();
    expect(offsets, ['0', '100']);
    expect(experiments.length, 102);
    expect(experiments.first.id, 'recent');
    expect(experiments.first.status, ExperimentStatus.correcting);
    expect(experiments.first.updatedAt, DateTime.utc(2026, 12, 1, 3, 1));
    expect(experiments[1].id, 'exp-100');
    expect(experiments.last.id, 'older');
  });

  test('servers before the activity migration retain creation dates and order',
      () async {
    for (final code in ['42703', 'PGRST204']) {
      final fields = <String>[];
      final api = client((request) async {
        if (request.url.path == '/auth/v1/token') {
          return session('access', 'refresh');
        }
        fields.add(request.url.queryParameters['select']!);
        if (fields.last != 'id,title,created_at') {
          return json({'code': code}, 400);
        }
        return json([
          {
            'id': '1',
            'title': '새 실험',
            'created_at': '2026-02-01T09:00:00+09:00'
          },
          {
            'id': '2',
            'title': '이전 실험',
            'created_at': '2026-01-01T09:00:00+09:00'
          },
        ]);
      });
      addTearDown(api.dispose);
      await api.signIn('a', 'b');
      final experiments = await api.experiments();
      expect(fields, [
        'id,title,created_at,updated_at,note_status',
        'id,title,created_at,updated_at',
        'id,title,created_at,note_status',
        'id,title,created_at',
      ]);
      expect(experiments.map((item) => item.id), ['1', '2']);
      expect(experiments.first.createdAt, DateTime.utc(2026, 2));
      expect(experiments.first.updatedAt, isNull);
    }
  });

  test('independent status and activity deployments keep available fields',
      () async {
    for (final missing in ['note_status', 'updated_at']) {
      final api = client((request) async {
        if (request.url.path == '/auth/v1/token') {
          return session('access', 'refresh');
        }
        final fields = request.url.queryParameters['select']!;
        if (fields.contains(missing)) return json({'code': '42703'}, 400);
        return json([
          {
            'id': '1',
            'title': '실험',
            if (fields.contains('note_status')) 'note_status': 'archived',
            if (fields.contains('updated_at'))
              'updated_at': '2026-12-01T12:00:00Z',
          }
        ]);
      });
      addTearDown(api.dispose);
      await api.signIn('a', 'b');
      final item = (await api.experiments()).single;
      expect(item.status,
          missing == 'note_status' ? null : ExperimentStatus.archived);
      expect(item.updatedAt,
          missing == 'updated_at' ? null : DateTime.utc(2026, 12, 1, 12));
    }
  });

  test('permission errors do not trigger a fallback list request', () async {
    var reads = 0;
    final api = client((request) async {
      if (request.url.path == '/auth/v1/token') {
        return session('access', 'refresh');
      }
      reads++;
      return json({'code': '42501'}, 403);
    });
    addTearDown(api.dispose);
    await api.signIn('a', 'b');
    await expectLater(api.experiments(), throwsA(isA<CloudFailure>()));
    expect(reads, 1);
  });

  test(
      'two expired reads share one token rotation; forbidden and stale writes preserve session',
      () async {
    var refreshes = 0;
    final rotating = Completer<void>();
    final allowRotation = Completer<void>();
    final api = client((request) async {
      if (request.url.path == '/auth/v1/token') {
        if (request.url.queryParameters['grant_type'] == 'password') {
          return session('old', 'r1');
        }
        refreshes++;
        expect(jsonDecode(request.body), {'refresh_token': 'r1'});
        rotating.complete();
        await allowRotation.future;
        return session('new', 'r2');
      }
      if (request.headers['Authorization'] == 'Bearer old') {
        return json({}, 401);
      }
      expect(request.headers['Authorization'], 'Bearer new');
      if (request.url.path.endsWith('save_well_result')) {
        return json({'code': 'PT409'}, 409);
      }
      if (request.method == 'POST') return json({'code': '42501'}, 403);
      return json([]);
    });
    addTearDown(api.dispose);
    await api.signIn('a', 'b');
    final reads = Future.wait([api.experiments(), api.experiments()]);
    await rotating.future;
    allowRotation.complete();
    expect(await reads, [[], []]);
    expect(refreshes, 1);
    await expectLater(
        api.save('e', 'A1', 3, '', 0),
        throwsA(
            isA<CloudFailure>().having((e) => e.conflict, 'conflict', true)));
    await expectLater(api.create('e', 'n'), throwsA(isA<CloudFailure>()));
    expect(api.signedIn, true);
  });

  test('permanent refresh rejection and a repeated 401 both require sign-in',
      () async {
    for (final rejectRefresh in [true, false]) {
      final api = client((request) async {
        if (request.url.path == '/auth/v1/token') {
          if (request.url.queryParameters['grant_type'] == 'password') {
            return session('old', 'r1');
          }
          return rejectRefresh ? json({}, 400) : session('new', 'r2');
        }
        return json({}, 401);
      });
      addTearDown(api.dispose);
      await api.signIn('a', 'b');
      await expectLater(api.experiments(), throwsA(isA<CloudFailure>()));
      expect(api.signedIn, false);
    }
  });

  test('a late refresh after logout cannot restore the former session',
      () async {
    final rotating = Completer<void>();
    final allowRotation = Completer<void>();
    final api = client((request) async {
      if (request.url.path == '/auth/v1/logout') return http.Response('', 204);
      if (request.url.path == '/auth/v1/token') {
        if (request.url.queryParameters['grant_type'] == 'password') {
          return session('old', 'r1');
        }
        rotating.complete();
        await allowRotation.future;
        return session('new', 'r2');
      }
      return json({}, 401);
    });
    addTearDown(api.dispose);
    await api.signIn('a', 'b');
    final read = expectLater(api.experiments(), throwsA(isA<CloudFailure>()));
    await rotating.future;
    await api.signOut();
    allowRotation.complete();
    await read;
    expect(api.signedIn, false);
  });
}
