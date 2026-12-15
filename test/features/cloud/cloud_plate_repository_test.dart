import 'dart:async';
import 'dart:convert';

import 'package:easycheck/features/cloud/cloud_plate_repository.dart';
import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/assay_condition.dart';
import 'package:easycheck/features/plates/domain/cell_condition.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _experimentId = '2d308210-967f-40fb-b1bb-a3f7a74c1d3c';
const _title = '96-well 실험';

void main() {
  http.Response response(Object? value, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(value)), status,
          headers: {'content-type': 'application/json'});

  Future<PlateCloudClient> client(
      FutureOr<http.Response> Function(http.Request) handler) async {
    final client =
        PlateCloudClient('https://pilot.example', 'sb_publishable_test',
            transport: MockClient((request) async {
      if (request.url.path == '/auth/v1/token') {
        return response({'access_token': 'access', 'refresh_token': 'refresh'});
      }
      expect(request.headers['Authorization'], 'Bearer access');
      return await handler(request);
    }));
    addTearDown(client.dispose);
    await client.signIn('tester@example.com', 'example-password');
    return client;
  }

  CloudPlateRepository repository(PlateCloudClient client) =>
      CloudPlateRepository(
          client: client, experimentId: _experimentId, experimentTitle: _title);

  test('first read reuses the capability probe and imports pilot measurements',
      () async {
    var loads = 0;
    final api = await client((request) {
      loads++;
      expect(request.url.path, '/rest/v1/rpc/load_lab_plate');
      expect(jsonDecode(request.body), {'p_experiment_id': _experimentId});
      return response({
        'revision': 0,
        'plate': null,
        'results': [
          {'well': 'A1', 'value': 0, 'unit': 'RFU', 'revision': 2},
          {'well': 'H12', 'value': -0.5, 'unit': '', 'revision': 1},
        ],
      });
    });
    final repo = repository(api);
    expect(await repo.prepare(), true);
    final plate = await repo.loadPlate(_experimentId);
    expect(loads, 1);
    expect(plate.id, _experimentId);
    expect(plate.wells, hasLength(96));
    expect(plate.wells.first.resultValue, 0);
    expect(plate.wells.first.resultUnit, 'RFU');
    expect(plate.wells.last.resultValue, -0.5);
    expect(plate.wells.last.resultUnit, isNull);
    await repo.loadPlate(_experimentId);
    expect(loads, 2);
  });

  test('a reviewed Plate retains its revision across independent refreshes',
      () async {
    var revision = 0;
    final api = await client((_) =>
        response({'revision': revision++, 'plate': null, 'results': []}));
    final repo = repository(api);
    await repo.prepare();
    final first = await repo.loadPlate(_experimentId);
    final latest = await repo.loadPlate(_experimentId);
    expect(repo.revisionOf(first), 0);
    expect(repo.revisionOf(latest), 1);
    expect(repo.revisionOf(first.copyWith()), isNull);
    expect(repository(api).revisionOf(first), isNull);
  });

  test('a refreshed lock blocks Plate saves until correction is loaded',
      () async {
    var status = 'inProgress';
    var writes = 0;
    final api = await client((request) {
      if (request.url.path.endsWith('/load_lab_plate')) {
        return response({
          'revision': 8,
          'plate': null,
          'results': [],
          'note_status': status
        });
      }
      writes++;
      return response(9);
    });
    final repo = repository(api);
    final initial = await repo.loadPlate(_experimentId);
    expect(repo.readOnly, isFalse);
    for (final locked in ['completed', 'archived']) {
      status = locked;
      await repo.loadPlate(_experimentId);
      expect(repo.readOnly, isTrue);
      await expectLater(
          repo.savePlate(initial), throwsA(isA<PlateWriteConflict>()));
    }
    status = 'unexpected';
    await expectLater(
        repo.loadPlate(_experimentId), throwsA(isA<PlateRepositoryFailure>()));
    expect(repo.readOnly, isTrue);
    expect(writes, 0);
    status = 'correcting';
    final latest = await repo.loadPlate(_experimentId);
    expect(repo.readOnly, isFalse);
    await repo.savePlate(latest);
    expect(writes, 1);
  });

  test('opening the editor while results load shares only the in-flight read',
      () async {
    final pending = Completer<void>();
    var loads = 0;
    final api = await client((request) async {
      loads++;
      await pending.future;
      return response({'revision': loads, 'plate': null, 'results': []});
    });
    final repo = repository(api);
    final summary = repo.loadPlate(_experimentId);
    final editor = repo.loadPlate(_experimentId);
    await expectLater(
        repo.savePlate(
            Plate(id: 'p', experimentId: _experimentId, name: _title)),
        throwsA(isA<PlateRepositoryFailure>()));
    pending.complete();
    expect(await summary, same(await editor));
    expect(loads, 1);
    await repo.loadPlate(_experimentId);
    expect(loads, 2);
  });

  test('only a missing load RPC permits the compatibility fallback', () async {
    for (final (status, code, expected) in [
      (404, 'PGRST202', false),
      (404, 'unrelated', null),
      (403, '42501', null),
    ]) {
      final api = await client((_) => response({'code': code}, status));
      final repo = repository(api);
      if (expected == false) {
        expect(await repo.prepare(), false);
      } else {
        await expectLater(repo.prepare(), throwsA(isA<CloudFailure>()));
      }
    }
  });

  test('legacy edits overlay only current measurements on the Plate payload',
      () async {
    final empty = Plate(id: 'p', experimentId: _experimentId, name: _title);
    const cells =
        CellCondition(name: 'HeLa', density: 1000, unit: 'cells/well');
    const medium =
        AssayCondition(medium: 'DMEM', vehicle: null, vehiclePercent: 0);
    final stored = empty.copyWith(wells: [
      empty.wells[0].copyWith(
          cellCondition: cells,
          assayCondition: medium,
          resultValue: 1,
          excluded: true,
          note: '샘플 보존'),
      empty.wells[1].copyWith(resultValue: 3, resultUnit: ''),
      empty.wells[2].copyWith(resultValue: 42, resultUnit: 'RFU'),
      ...empty.wells.skip(3),
    ]);
    final api = await client((_) => response({
          'revision': 11,
          'plate': stored.toJson(),
          'results': [
            {'well': 'A1', 'value': 0, 'unit': '', 'revision': 4},
            {'well': 'A2', 'value': 3, 'unit': '', 'revision': 1},
            {'well': 'A3', 'value': 42, 'unit': '또 다른 단위', 'revision': 2},
          ],
        }));
    final plate = await repository(api).loadPlate(_experimentId);
    final first = plate.wells.first;
    expect(first.resultValue, 0);
    expect(first.resultUnit, isNull);
    expect(first.cellCondition, cells);
    expect(first.assayCondition, medium);
    expect(first.excluded, true);
    expect(first.note, '샘플 보존');
    expect(plate.wells[1].resultUnit, '');
    expect(plate.wells[2].resultUnit, '또 다른 단위');
  });

  test('second device sees acknowledged saves and must reload after conflict',
      () async {
    var revision = 0;
    Map<String, Object?>? payload;
    final attempts = <int>[];
    http.Response serve(http.Request request) {
      final body = jsonDecode(request.body) as Map;
      expect(body['p_experiment_id'], _experimentId);
      if (request.url.path == '/rest/v1/rpc/load_lab_plate') {
        return response({
          'revision': revision,
          'plate': payload,
          'results': const [],
        });
      }
      expect(request.url.path, '/rest/v1/rpc/save_lab_plate');
      final expected = body['p_expected_revision'] as int;
      attempts.add(expected);
      if (expected != revision) return response({'code': 'PT409'}, 409);
      payload = Map<String, Object?>.from(body['p_plate'] as Map);
      return response(++revision);
    }

    final first = repository(await client(serve));
    final second = repository(await client(serve));
    final original = await first.loadPlate(_experimentId);
    final stale = await second.loadPlate(_experimentId);
    final entry =
        Observation(recordedAt: DateTime.utc(2026, 12, 14), text: 'well 메모');
    await first.savePlate(original.copyWith(notes: '휴대폰에서 기록', wells: [
      original.wells.first.copyWith(observations: [entry]),
      ...original.wells.skip(1),
    ]));
    for (var retry = 0; retry < 2; retry++) {
      await expectLater(second.savePlate(stale.copyWith(notes: 'PC의 이전 기록')),
          throwsA(isA<PlateWriteConflict>()));
    }
    final fresh = await second.loadPlate(_experimentId);
    expect(fresh.notes, '휴대폰에서 기록');
    expect(fresh.wells.first.observations.single.toJson(), entry.toJson());
    await second.savePlate(fresh.copyWith(notes: 'PC에서 이어 기록'));
    final reread = await first.loadPlate(_experimentId);
    expect(reread.notes, 'PC에서 이어 기록');
    expect(reread.wells.first.observations.single.toJson(), entry.toJson());
    expect(attempts, [0, 0, 0, 1]);
  });

  test('starting a round syncs its archive and rejects a stale round start',
      () async {
    var revision = 8;
    Map<String, Object?>? payload;
    final attempts = <int>[];
    http.Response serve(http.Request request) {
      final body = jsonDecode(request.body) as Map;
      expect(body['p_experiment_id'], _experimentId);
      if (request.url.path == '/rest/v1/rpc/load_lab_plate') {
        // The initial reading is from the pilot. After the first save the
        // server projects only the active wells, never the archived values.
        final wells = payload?['wells'] as List?;
        return response({
          'revision': revision,
          'plate': payload,
          'results': [
            if (wells == null)
              {'well': 'A1', 'value': 0, 'unit': 'RFU', 'revision': 8}
            else
              for (final well in wells)
                if (well['resultValue'] != null)
                  {
                    'well':
                        String.fromCharCode(65 + (well['rowIndex'] as int)) +
                            (well['columnIndex'] + 1).toString(),
                    'value': well['resultValue'],
                    'unit': well['resultUnit'] ?? '',
                    'revision': revision,
                  },
          ],
        });
      }
      expect(request.url.path, '/rest/v1/rpc/save_lab_plate');
      final expected = body['p_expected_revision'] as int;
      attempts.add(expected);
      if (expected != revision) return response({'code': 'PT409'}, 409);
      payload = Map<String, Object?>.from(body['p_plate'] as Map);
      return response(++revision);
    }

    final phone = repository(await client(serve));
    final pc = repository(await client(serve));
    final initial = await phone.loadPlate(_experimentId);
    final stale = await pc.loadPlate(_experimentId);
    final at = DateTime.utc(2026, 12, 14, 2);
    await phone
        .savePlate(initial.startNextRound(label: '추가 측정', startedAt: at));
    await expectLater(
        pc.savePlate(stale.startNextRound(label: '다른 기기', startedAt: at)),
        throwsA(isA<PlateWriteConflict>()));

    final second = await pc.loadPlate(_experimentId);
    expect(second.roundNumber, 2);
    expect(second.roundStartedAt, at);
    expect(second.roundLabel, '추가 측정');
    expect(second.wells.first.resultValue, isNull);
    expect(second.roundAt(1).wells.first.resultValue, 0);
    await pc.savePlate(second.copyWith(wells: [
      second.wells.first.copyWith(resultValue: -0.5, resultUnit: 'OD'),
      ...second.wells.skip(1),
    ]));
    final refreshed = await phone.loadPlate(_experimentId);
    expect(refreshed.wells.first.resultValue, -0.5);
    expect(refreshed.wells.first.resultUnit, 'OD');
    final old = refreshed.previousRounds.single.snapshot.wells.first;
    expect(old.resultValue, 0);
    expect(old.resultUnit, 'RFU');
    expect(attempts, [8, 8, 9]);
  });

  test('live projection overwrites and clears current wells only', () async {
    final base = Plate(id: 'p', experimentId: _experimentId, name: _title);
    final first = base.copyWith(wells: [
      base.wells.first.copyWith(resultValue: 7, resultUnit: 'RFU'),
      ...base.wells.skip(1).take(94),
      base.wells.last.copyWith(resultValue: 0, excluded: true),
    ]);
    final next = first.startNextRound(
        label: '확인', startedAt: DateTime.utc(2026, 12, 14));
    final stored = next.copyWith(wells: [
      next.wells.first.copyWith(resultValue: 8, resultUnit: 'RFU'),
      ...next.wells.skip(1).take(94),
      next.wells.last.copyWith(resultValue: 9, resultUnit: 'OD'),
    ]);
    final api = await client((_) => response({
          'revision': 13,
          'plate': stored.toJson(),
          'results': [
            {'well': 'A1', 'value': 0, 'unit': 'OD', 'revision': 13},
          ],
        }));
    final latest = await repository(api).loadPlate(_experimentId);
    expect(latest.wells.first.resultValue, 0);
    expect(latest.wells.first.resultUnit, 'OD');
    expect(latest.wells.last.resultValue, isNull);
    expect(latest.wells.last.resultUnit, isNull);
    final archived = latest.roundAt(1);
    expect(archived.wells.first.resultValue, 7);
    expect(archived.wells.first.resultUnit, 'RFU');
    expect(archived.wells.last.resultValue, 0);
    expect(archived.wells.last.excluded, isTrue);
  });

  test('a repository opened by the former account cannot save after sign-in',
      () async {
    var writes = 0;
    final api = await client((request) {
      if (request.url.path.endsWith('save_lab_plate')) writes++;
      return response({'revision': 0, 'plate': null, 'results': []});
    });
    final repo = repository(api);
    final plate = await repo.loadPlate(_experimentId);
    await api.signIn('second-account@example.com', 'example-password');
    await expectLater(
        repo.savePlate(plate), throwsA(isA<PlateRepositoryFailure>()));
    await expectLater(
        repo.loadPlate(_experimentId), throwsA(isA<PlateRepositoryFailure>()));
    expect(writes, 0);
  });

  test('lost confirmation never changes the next expected revision', () async {
    final attempts = <int>[];
    final api = await client((request) {
      if (request.url.path == '/rest/v1/rpc/load_lab_plate') {
        return response({'revision': 30, 'plate': null, 'results': []});
      }
      expect(request.url.path, '/rest/v1/rpc/save_lab_plate');
      final body = jsonDecode(request.body) as Map;
      attempts.add(body['p_expected_revision'] as int);
      return attempts.length == 1
          ? response({'code': 'gateway_timeout'}, 504)
          : response({'code': 'PT409'}, 409);
    });
    final repo = repository(api);
    final draft =
        (await repo.loadPlate(_experimentId)).copyWith(notes: '시험 입력');
    await expectLater(
        repo.savePlate(draft), throwsA(isA<PlateRepositoryFailure>()));
    await expectLater(
        repo.savePlate(draft), throwsA(isA<PlateWriteConflict>()));
    expect(attempts, [30, 30]);
  });
}
