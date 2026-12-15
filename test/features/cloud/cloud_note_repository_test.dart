import 'dart:async';
import 'dart:convert';

import 'package:easycheck/features/cloud/cloud_note_repository.dart';
import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/experiments/data/experiment_repository.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/shared/models/observation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _id = 'c6d58fe0-d914-4e3e-b9d3-3c66fd876a6c';
const _title = '실험 노트';
const _createdAt = '2026-12-11T08:01:00.123456+09:00';

void main() {
  http.Response response(Object? value, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(value)), status,
          headers: {'content-type': 'application/json'});

  Map<String, Object?> snapshot({
    int revision = 0,
    String title = _title,
    Map<String, Object?>? note,
  }) =>
      {
        'revision': revision,
        'title': title,
        'created_at': _createdAt,
        'note': note,
      };

  Future<PlateCloudClient> connect(
      FutureOr<http.Response> Function(http.Request) handle) async {
    final client =
        PlateCloudClient('https://pilot.example', 'sb_publishable_test',
            transport: MockClient((request) async {
      if (request.url.path == '/auth/v1/token') {
        return response({'access_token': 'access', 'refresh_token': 'refresh'});
      }
      expect(request.headers['Authorization'], 'Bearer access');
      return await handle(request);
    }));
    addTearDown(client.dispose);
    await client.signIn('test@example.com', 'example-password');
    return client;
  }

  CloudNoteRepository repository(PlateCloudClient client) =>
      CloudNoteRepository(client: client, experimentId: _id);

  test('opening a pilot experiment seeds identical steps without writing',
      () async {
    var loads = 0;
    final client = await connect((request) {
      expect(request.url.path, '/rest/v1/rpc/load_lab_note');
      expect(jsonDecode(request.body), {'p_experiment_id': _id});
      loads++;
      return response(snapshot());
    });
    final a = (await repository(client).loadExperiment())!;
    final b = (await repository(client).loadExperiment())!;
    expect(a.id, _id);
    expect(a.title, _title);
    expect(a.createdAt, DateTime.utc(2026, 12, 10, 23, 1, 0, 123, 456));
    expect(a.createdAt, a.updatedAt);
    expect(a.tasks.map((task) => task.id), isNotEmpty);
    expect(a.toJson(), b.toJson());
    expect(loads, 2);
  });

  test('a cleared label stays separate from literal text in a cloud memo',
      () async {
    Map<String, Object?>? payload;
    final repo = repository(await connect((request) {
      if (request.url.path.endsWith('/load_lab_note')) {
        return response(
            snapshot(revision: payload == null ? 0 : 1, note: payload));
      }
      payload =
          Map<String, Object?>.from(jsonDecode(request.body)['p_note'] as Map);
      expect(payload!['createdAt'], '2026-12-10T23:01:00.123456Z');
      return response(1);
    }));
    const memo = '관찰 기록\n세포수: 재확인 예정';
    final draft = (await repo.loadExperiment())!;
    await repo
        .saveExperiment(draft.copyWith(notes: memo, cellCountLabel: null));
    final reloaded = await repo.reloadExperiment();
    expect(reloaded.notes, memo);
    expect(reloaded.cellCountLabel, isNull);
    expect(reloaded.notesWithoutCellCountLine, memo);
  });

  test('only an explicitly missing load RPC selects the old flow', () async {
    for (final (status, code) in [
      (404, 'PGRST202'),
      (404, 'unrelated'),
      (403, '42501'),
      (503, 'unavailable'),
    ]) {
      final client = await connect((_) => response({'code': code}, status));
      final repo = repository(client);
      if (code == 'PGRST202') {
        expect(await repo.loadExperiment(), isNull);
      } else {
        await expectLater(repo.loadExperiment(), throwsA(isA<CloudFailure>()));
      }
      await expectLater(
          repo.reloadExperiment(), throwsA(isA<ExperimentRepositoryFailure>()));
    }
  });

  test(
      'two sessions retain completed steps, exact times, notes and history through conflicts',
      () async {
    Map<String, Object?>? payload;
    var revision = 0;
    final attempts = <int>[];
    http.Response serve(http.Request request) {
      final body = jsonDecode(request.body) as Map;
      expect(body['p_experiment_id'], _id);
      if (request.url.path.endsWith('/load_lab_note')) {
        return response(snapshot(
          revision: revision,
          title: payload?['title'] as String? ?? _title,
          note: payload,
        ));
      }
      expect(request.url.path, '/rest/v1/rpc/save_lab_note');
      final expected = body['p_expected_revision'] as int;
      attempts.add(expected);
      if (expected != revision) return response({'code': 'PT409'}, 409);
      payload = Map<String, Object?>.from(body['p_note'] as Map);
      return response(++revision);
    }

    final first = repository(await connect(serve));
    final second = repository(await connect(serve));
    final before = (await first.loadExperiment())!;
    final stale = (await second.loadExperiment())!;
    final startedAt = DateTime.parse('2026-12-11T11:45:00+09:00');
    final completedAt = startedAt.add(const Duration(minutes: 12));
    final now = DateTime(2026, 12, 12, 1, 25);
    final updatedTask = before.tasks.first.recordActualTimes(
      start: startedAt,
      completion: completedAt,
      reason: '시계로 측정',
      now: now,
    );
    await first.saveExperiment(before.copyWith(
      title: '이름을 바꾼 노트',
      notes: '휴대폰 관찰 메모',
      status: ExperimentStatus.inProgress,
      updatedAt: now,
      tasks: [
        updatedTask.copyWith(
            observations: [Observation(recordedAt: now, text: '단계 메모')]),
        ...before.tasks.skip(1)
      ],
      revisions: [
        ExperimentRevision(
            id: 'first-change',
            changedAt: now,
            summary: '단계 기록',
            before: before)
      ],
    ));
    await expectLater(second.saveExperiment(stale.copyWith(notes: '이전 PC 입력')),
        throwsA(isA<ExperimentWriteConflict>()));
    await expectLater(second.saveExperiment(stale.copyWith(notes: '이전 PC 입력')),
        throwsA(isA<ExperimentWriteConflict>()));
    final fresh = await second.reloadExperiment();
    expect(fresh.title, '이름을 바꾼 노트');
    expect(fresh.tasks.first.observations.single.text, '단계 메모');
    expect(fresh.tasks.first.isCompleted, true);
    expect(fresh.tasks.first.startedAt, startedAt);
    expect(fresh.tasks.first.completedAt, completedAt);
    expect(fresh.tasks.first.executionHistory.single.reason, '시계로 측정');
    expect(fresh.revisions.single.changedAt, now.toUtc());
    expect(fresh.revisions.single.before!.title, before.title);
    expect(fresh.notes, '휴대폰 관찰 메모');
    expect(fresh.updatedAt, now.toUtc());
    expect(payload!['updatedAt'], now.toUtc().toIso8601String());
    await second
        .saveExperiment(fresh.copyWith(notes: '${fresh.notes}\nPC에서 이어 쓴 메모'));
    final reread = await first.reloadExperiment();
    expect(reread.notes, '휴대폰 관찰 메모\nPC에서 이어 쓴 메모');
    expect(reread.tasks.first.observations.single.recordedAt, now.toUtc());
    expect(reread.tasks.first.completedAt, completedAt);
    expect(attempts, [0, 0, 0, 1]);
  });

  test('a malformed load cannot replace the saved revision', () async {
    Map<String, Object?>? badData;
    final client = await connect((request) {
      if (request.url.path.endsWith('/load_lab_note')) {
        return response(
            snapshot(revision: badData == null ? 0 : 2, note: badData));
      }
      expect((jsonDecode(request.body) as Map)['p_expected_revision'], 0);
      return response({'code': 'PT409'}, 409);
    });
    final repo = repository(client);
    final draft = (await repo.loadExperiment())!;
    badData = {
      ...draft.toJson(),
      'tasks': ['malformed']
    };
    await expectLater(
        repo.reloadExperiment(), throwsA(isA<ExperimentRepositoryFailure>()));
    await expectLater(
        repo.saveExperiment(draft), throwsA(isA<ExperimentWriteConflict>()));
  });

  test('a former account and unsupported statuses are blocked before writing',
      () async {
    var writes = 0;
    final client = await connect((request) {
      if (request.url.path.endsWith('/save_lab_note')) writes++;
      return response(snapshot());
    });
    final repo = repository(client);
    final draft = (await repo.loadExperiment())!;
    await expectLater(
        repo.saveExperiment(draft.copyWith(status: ExperimentStatus.completed)),
        throwsA(isA<ExperimentRepositoryFailure>()));
    await client.signIn('another@example.com', 'example-password');
    await expectLater(repo.saveExperiment(draft),
        throwsA(isA<ExperimentRepositoryFailure>()));
    await expectLater(
        repo.reloadExperiment(), throwsA(isA<ExperimentRepositoryFailure>()));
    expect(writes, 0);
  });

  test('lifecycle completion requires an acknowledged review and original time',
      () async {
    Map<String, Object?>? note;
    var revision = 0;
    var currentPlate = 1;
    final reviewed = <int?>[];
    final repo = repository(await connect((request) {
      if (request.url.path.endsWith('/load_lab_note')) {
        return response({
          ...snapshot(revision: revision, note: note),
          'note_status': note?['status'] ?? 'draft',
        });
      }
      final body = jsonDecode(request.body) as Map;
      expect(body['p_expected_revision'], revision);
      final plate = body['p_expected_plate_revision'] as int?;
      reviewed.add(plate);
      if (plate != null && plate != currentPlate) {
        return response({'code': 'PT409'}, 409);
      }
      note = Map<String, Object?>.from(body['p_note'] as Map);
      return response(++revision);
    }));
    final draft = (await repo.loadExperiment())!;
    expect(repo.supportsLifecycle, isTrue);
    final at = DateTime.utc(2026, 12, 14, 3, 4, 5);
    final completed = draft.copyWith(
        updatedAt: at,
        status: ExperimentStatus.completed,
        completedAt: at,
        revisions: [
          ExperimentRevision(
              id: 'first', changedAt: at, summary: '실험 완료', reason: '점검')
        ]);
    final failure = throwsA(isA<ExperimentRepositoryFailure>());
    await expectLater(repo.saveExperiment(completed), failure);
    await expectLater(
        repo.saveExperiment(completed.copyWith(completedAt: null),
            reviewedPlateRevision: 1),
        failure);
    await expectLater(repo.saveExperiment(completed, reviewedPlateRevision: 0),
        throwsA(isA<ExperimentWriteConflict>()));
    expect(note, isNull);
    await repo.saveExperiment(completed, reviewedPlateRevision: 1);
    expect(note!['createdAt'], '2026-12-10T23:01:00.123456Z');
    final locked = await repo.reloadExperiment();
    expect(locked.isReadOnly, isTrue);
    await expectLater(
        repo.saveExperiment(locked.copyWith(notes: '실수')), failure);
    final correcting =
        locked.beginCorrection('수정', at.add(const Duration(minutes: 5)));
    await expectLater(
        repo.saveExperiment(correcting.copyWith(notes: '우회')), failure);
    await repo.saveExperiment(correcting);
    final edited = correcting.copyWith(notes: '정정 문구', revisions: [
      ...correcting.revisions,
      ExperimentRevision(
          id: 'edit', changedAt: at, summary: '정정 내용 저장', before: correcting)
    ]);
    await expectLater(
        repo.saveExperiment(edited.copyWith(revisions: [])), failure);
    await repo.saveExperiment(edited);
    final done =
        edited.copyWith(status: ExperimentStatus.completed, revisions: [
      ...edited.revisions,
      ExperimentRevision(
          id: 'review',
          changedAt: at,
          summary: '정정 후 재검토 완료',
          reason: '재점검',
          before: edited)
    ]);
    currentPlate = 3;
    await expectLater(
        repo.saveExperiment(done.copyWith(completedAt: DateTime.utc(2027)),
            reviewedPlateRevision: currentPlate),
        failure);
    await repo.saveExperiment(done, reviewedPlateRevision: currentPlate);
    final archived =
        done.copyWith(status: ExperimentStatus.archived, revisions: [
      ...done.revisions,
      ExperimentRevision(
          id: 'archive', changedAt: at, summary: '노트 보관', before: done)
    ]);
    await repo.saveExperiment(archived);
    final stored = await repo.reloadExperiment();
    expect(stored.status, ExperimentStatus.archived);
    final restored =
        stored.copyWith(status: ExperimentStatus.completed, revisions: [
      ...stored.revisions,
      ExperimentRevision(
          id: 'restore', changedAt: at, summary: '보관 해제', before: stored)
    ]);
    await repo.saveExperiment(restored);
    final latest = await repo.reloadExperiment();
    expect(latest.completedAt, at);
    expect(latest.status, ExperimentStatus.completed);
    expect(latest.notes, '정정 문구');
    expect(latest.revisions[2].before!.notes, isEmpty);
    expect(reviewed, [0, 1, null, null, 3, null, null]);
  });

  test(
      'status changes preserve exact raw completion, creation and audit dates on web',
      () async {
    const completedAt = '2026-12-13T13:00:00.123456Z';
    final at = DateTime.parse(completedAt);
    final original = {
      ...Experiment(
              id: _id,
              title: _title,
              createdAt: DateTime.parse(_createdAt),
              updatedAt: at,
              completedAt: at,
              status: ExperimentStatus.completed)
          .toJson(),
      'createdAt': '2026-12-10T23:01:00.123456Z',
      'updatedAt': completedAt,
      'completedAt': completedAt,
      'revisions': [
        {
          'id': 'r',
          'summary': '실험 완료',
          'reason': '완료 점검',
          'changedAt': completedAt,
        }
      ],
    };
    final repo = repository(await connect((request) {
      if (request.url.path.endsWith('/load_lab_note')) {
        return response({
          ...snapshot(revision: 1, note: original),
          'note_status': 'completed'
        });
      }
      final body = jsonDecode(request.body) as Map;
      expect(body.containsKey('p_expected_plate_revision'), isFalse);
      final note = body['p_note'] as Map;
      expect(note['completedAt'], completedAt);
      expect(note['createdAt'], original['createdAt']);
      expect(note['revisions'][0], (original['revisions'] as List).first);
      expect(note['revisions'][1]['before'], {...original, 'revisions': []});
      return response(2);
    }));
    final locked = (await repo.loadExperiment())!;
    await repo.saveExperiment(
        locked.beginCorrection('수정 사유', DateTime.utc(2026, 12, 14)));
  });

  test('malformed or inconsistent status cannot unlock a loaded note',
      () async {
    final at = DateTime.parse(_createdAt);
    final note =
        Experiment(id: _id, title: _title, createdAt: at, updatedAt: at);
    var data = <String, Object?>{...snapshot(), 'note_status': 'draft'};
    final repo = repository(await connect((_) => response(data)));
    await repo.loadExperiment();
    for (final (status, payload) in [
      ('completed', note),
      ('unknown', note),
      ('completed', note.copyWith(status: ExperimentStatus.completed)),
      (
        'planned',
        note.copyWith(status: ExperimentStatus.planned, completedAt: at)
      ),
      (null, note),
    ]) {
      data = {
        ...snapshot(revision: 1, note: payload.toJson()),
        'note_status': status
      };
      await expectLater(
          repo.reloadExperiment(), throwsA(isA<ExperimentRepositoryFailure>()));
      expect(repo.supportsLifecycle, isTrue);
    }
  });
}
