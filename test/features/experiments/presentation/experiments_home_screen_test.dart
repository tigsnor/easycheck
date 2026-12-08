import 'dart:async';

import 'package:easycheck/features/experiments/data/deleted_experiment_repository.dart';
import 'package:easycheck/features/attachments/domain/experiment_attachment.dart';
import '../../../support/deleted_experiment_fixture.dart';
import 'package:easycheck/features/backup/data/file_backup_recovery_service.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/features/backup/domain/easycheck_backup_service.dart';
import 'package:easycheck/features/experiments/data/experiment_repository.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiments_home_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/domain/well_role.dart';
import 'package:easycheck/features/plates/templates/data/plate_template_repository.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/models/well_position.dart';
import 'package:easycheck/shared/services/document_exchange_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_document_exchange_service.dart';

class FakeExperimentRepository implements ExperimentRepository {
  FakeExperimentRepository(this.experiments);

  final List<Experiment> experiments;
  Future<void>? writeDelay;

  @override
  Future<void> deleteExperiment(String id) async {
    await writeDelay;
    experiments.removeWhere((experiment) => experiment.id == id);
  }

  @override
  Future<List<Experiment>> loadExperiments() async => [...experiments];

  @override
  Future<void> saveExperiment(Experiment experiment) async {
    await writeDelay;
    final index = experiments.indexWhere((item) => item.id == experiment.id);
    if (index == -1) {
      experiments.add(experiment);
    } else {
      experiments[index] = experiment;
    }
  }
}

class FlakyExperimentRepository implements ExperimentRepository {
  FlakyExperimentRepository(this.experiments, {this.remainingLoadFailures = 0});

  final List<Experiment> experiments;
  int remainingLoadFailures;

  @override
  Future<void> deleteExperiment(String id) async {
    experiments.removeWhere((experiment) => experiment.id == id);
  }

  @override
  Future<List<Experiment>> loadExperiments() async {
    if (remainingLoadFailures > 0) {
      remainingLoadFailures--;
      throw StateError('simulated load failure');
    }
    return [...experiments];
  }

  @override
  Future<void> saveExperiment(Experiment experiment) async {
    experiments.add(experiment);
  }
}

class FakePlateRepository implements PlateRepository {
  Plate? plate;
  bool failNextSave = false;

  @override
  Future<void> deletePlate(String experimentId) async {
    plate = null;
  }

  @override
  Future<Plate?> loadPlate(String experimentId) async => plate;

  @override
  Future<void> savePlate(Plate plate) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('simulated Plate save failure');
    }
    this.plate = plate;
  }
}

class FakePlateTemplateRepository implements PlateTemplateRepository {
  FakePlateTemplateRepository([List<PlateTemplate> templates = const []])
      : templates = [...templates];

  final List<PlateTemplate> templates;
  Future<void>? loadDelay;
  int loadCount = 0;

  @override
  Future<void> deleteTemplate(String id) async {
    templates.removeWhere((template) => template.id == id);
  }

  @override
  Future<List<PlateTemplate>> loadTemplates() async {
    loadCount++;
    await loadDelay;
    return [...templates];
  }

  @override
  Future<void> saveTemplate(PlateTemplate template) async {
    templates.add(template);
  }
}

class _DesignPlateRepository implements PlateRepository {
  final plates = <String, Plate>{};
  bool failSave = false;
  @override
  Future<Plate?> loadPlate(String id) async => plates[id];
  @override
  Future<void> savePlate(Plate plate) async {
    if (failSave) throw StateError('save failed');
    plates[plate.experimentId] = plate;
  }

  @override
  Future<void> deletePlate(String id) async {
    plates.remove(id);
  }
}

void main() {
  testWidgets('rapid create taps load once and a failed load can be retried',
      (tester) async {
    final gate = Completer<void>();
    final templates = FakePlateTemplateRepository()..loadDelay = gate.future;
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
      repository: FakeExperimentRepository([]),
      plateTemplateRepository: templates,
    )));
    await tester.pumpAndSettle();
    final create = find.byType(FloatingActionButton);
    await tester.tap(create);
    await tester.tap(find.byTooltip('새 실험'));
    await tester.pump();
    expect(templates.loadCount, 1);
    expect(find.text('템플릿 불러오는 중…'), findsOneWidget);
    gate.completeError(StateError('read failed'));
    await tester.pumpAndSettle();
    expect(find.text('템플릿 불러오는 중…'), findsNothing);
    expect(find.textContaining('템플릿을 불러오지 못했습니다'), findsOneWidget);
    templates.loadDelay = null;
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('새 실험 노트'), findsOneWidget);
    expect(templates.loadCount, 2);
  });

  testWidgets(
      'confirms design duplication and opens the copied layout through details',
      (tester) async {
    final source = Experiment(
        id: 'source',
        title: 'Source',
        createdAt: DateTime.utc(2025),
        updatedAt: DateTime.utc(2025),
        status: ExperimentStatus.completed);
    final experiments = FakeExperimentRepository([source]);
    final plates = _DesignPlateRepository();
    final base = Plate(id: 'p', experimentId: source.id, name: 'Saved layout');
    plates.plates[source.id] = base.copyWith(wells: [
      base.wells.first.copyWith(
          concentrationValue: 42,
          role: WellRole.sample,
          resultValue: 5,
          resultUnit: 'OD'),
      ...base.wells.skip(1),
    ]);
    final templates = FakePlateTemplateRepository();
    final exchange = FakeDocumentExchangeService();
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
            deletedRepository: FakeDeletedExperimentRepository(),
            repository: experiments,
            plateRepository: plates,
            plateTemplateRepository: templates,
            documentExchangeService: exchange)));
    await tester.pumpAndSettle();
    Future<void> openDuplicate() async {
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('설계 복제'));
      await tester.pumpAndSettle();
    }

    await openDuplicate();
    expect(find.text('실험 설계를 복제할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(experiments.experiments, hasLength(1));
    expect(plates.plates, hasLength(1));
    await openDuplicate();
    await tester
        .tap(find.byKey(const ValueKey('confirm-duplicate-experiment')));
    await tester.pumpAndSettle();
    final copy = experiments.experiments.singleWhere((e) => e.id != source.id);
    expect(copy.status, ExperimentStatus.draft);
    expect(plates.plates[copy.id]!.wells.first.concentrationValue, 42);
    expect(plates.plates[copy.id]!.wells.first.resultValue, isNull);
    expect(plates.plates[source.id]!.wells.first.resultValue, 5);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text(copy.title));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('96-well Plate 열기'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('96-well Plate 열기'));
    await tester.pumpAndSettle();
    final editor =
        tester.widget<PlateEditorScreen>(find.byType(PlateEditorScreen));
    expect(editor.repository, same(plates));
    expect(editor.templateRepository, same(templates));
    expect(editor.documentExchangeService, same(exchange));
    expect(find.text('Saved layout'), findsOneWidget);
    expect(plates.plates[copy.id]!.wells.first.concentrationValue, 42);
  });

  testWidgets('shows a duplication failure without publishing a partial copy',
      (tester) async {
    final source = Experiment(
        id: 'source',
        title: 'Source',
        createdAt: DateTime.utc(2025),
        updatedAt: DateTime.utc(2025));
    final experiments = FakeExperimentRepository([source]);
    final plates = _DesignPlateRepository()..failSave = true;
    plates.plates[source.id] =
        Plate(id: 'p', experimentId: source.id, name: 'Source');
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
            deletedRepository: FakeDeletedExperimentRepository(),
            repository: experiments,
            plateRepository: plates)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('설계 복제'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('confirm-duplicate-experiment')));
    await tester.pumpAndSettle();
    expect(find.textContaining('실험 설계를 복제하지 못했습니다'), findsOneWidget);
    expect(experiments.experiments, hasLength(1));
    expect(plates.plates, hasLength(1));
    expect(find.text('Source 설계 복사본'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('home opens completed experiments with a read-only plate',
      (tester) async {
    final experiment = Experiment(
        id: 'e',
        title: 'Completed',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        status: ExperimentStatus.completed);
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
      deletedRepository: FakeDeletedExperimentRepository(),
      repository: FakeExperimentRepository([experiment]),
      plateRepository: FakePlateRepository()
        ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate'),
      plateTemplateRepository: FakePlateTemplateRepository(),
    )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<PlateEditorScreen>(find.byType(PlateEditorScreen))
            .readOnly,
        isTrue);
    expect(
        find.byKey(const ValueKey('edit-selected-well-action')), findsNothing);
  });

  testWidgets('home opens archived experiments with a read-only plate',
      (tester) async {
    final experiment = Experiment(
        id: 'e',
        title: 'Completed',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        status: ExperimentStatus.archived);
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
      deletedRepository: FakeDeletedExperimentRepository(),
      repository: FakeExperimentRepository([experiment]),
      plateRepository: FakePlateRepository()
        ..plate = Plate(id: 'p', experimentId: 'e', name: 'Plate'),
      plateTemplateRepository: FakePlateTemplateRepository(),
    )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<PlateEditorScreen>(find.byType(PlateEditorScreen))
            .readOnly,
        isTrue);
    expect(
        find.byKey(const ValueKey('edit-selected-well-action')), findsNothing);
  });

  testWidgets('renders saved experiments and filters by search query', (
    tester,
  ) async {
    final repository = FakeExperimentRepository([
      Experiment(
        id: 'experiment-1',
        title: 'Drug A CCK-8',
        experimentType: 'CCK-8',
        createdAt: DateTime.utc(2026, 6, 4),
        updatedAt: DateTime.utc(2026, 6, 4),
        cellCountLabel: 'hek293: 1×10^6/ml',
        notes: 'passage 4\n세포수: hek293: 1×10^6/ml',
        tags: const ['CCK8'],
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
          home: ExperimentsHomeScreen(
              deletedRepository: FakeDeletedExperimentRepository(),
              repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('실험 노트'), findsOneWidget);
    expect(find.text('Drug A CCK-8'), findsOneWidget);
    expect(find.text('passage 4'), findsOneWidget);
    expect(find.text('세포수 · hek293: 1×10^6/ml'), findsOneWidget);
    expect(find.textContaining('세포수:'), findsNothing);

    await tester.enterText(find.byType(SearchBar), 'hek293');
    await tester.pumpAndSettle();

    expect(find.text('Drug A CCK-8'), findsOneWidget);

    await tester.enterText(find.byType(SearchBar), 'missing');
    await tester.pumpAndSettle();

    expect(find.text('Drug A CCK-8'), findsNothing);
    expect(find.text('검색·필터에 맞는 실험이 없습니다.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reset-home-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Drug A CCK-8'), findsOneWidget);
  });

  testWidgets('shows a recoverable error when experiments fail to load', (
    tester,
  ) async {
    final repository = FlakyExperimentRepository(
      [
        Experiment(
          id: 'experiment-recovered',
          title: 'Recovered experiment',
          createdAt: DateTime.utc(2026, 9, 16),
          updatedAt: DateTime.utc(2026, 9, 16),
        ),
      ],
      remainingLoadFailures: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
          home: ExperimentsHomeScreen(
              deletedRepository: FakeDeletedExperimentRepository(),
              repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('experiment-load-error')),
      findsOneWidget,
    );
    expect(find.textContaining('simulated load failure'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('retry-experiment-load')));
    await tester.pumpAndSettle();

    expect(find.text('Recovered experiment'), findsOneWidget);
    expect(find.byKey(const ValueKey('experiment-load-error')), findsNothing);
  });

  testWidgets('refreshes the experiment list with a pull gesture', (
    tester,
  ) async {
    final repository = FlakyExperimentRepository([]);
    await tester.pumpWidget(
      MaterialApp(
          home: ExperimentsHomeScreen(
              deletedRepository: FakeDeletedExperimentRepository(),
              repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('아직 실험 노트가 없습니다.'), findsOneWidget);

    repository.experiments.add(
      Experiment(
        id: 'experiment-refreshed',
        title: 'Newly refreshed experiment',
        createdAt: DateTime.utc(2026, 9, 16),
        updatedAt: DateTime.utc(2026, 9, 16),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text('Newly refreshed experiment'), findsOneWidget);
  });

  testWidgets(
      'restoring deleted attachments over budget keeps the archived experiment',
      (tester) async {
    final now = DateTime.utc(2026);
    Experiment record(String id, int start) => Experiment(
        id: id,
        title: id,
        createdAt: now,
        updatedAt: now,
        attachments: List.generate(
            3,
            (i) => ExperimentAttachment(
                id: '$i',
                fileName: '$i.png',
                digest: (start + i).toString().padLeft(64, '0'),
                byteLength: maxAttachmentBytes,
                addedAt: now)));
    final live = FakeExperimentRepository([record('live', 0)]);
    final archive = FakeDeletedExperimentRepository();
    await archive.save(DeletedExperiment(
        experiment: record('deleted', 3), plate: null, deletedAt: now));
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
            repository: live,
            deletedRepository: archive,
            plateRepository: FakePlateRepository())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('최근 삭제한 작업'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('복구'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10240 KiB 초과'), findsOneWidget);
    expect(archive.entries, hasLength(1));
    expect(live.experiments.map((e) => e.id), ['live']);
  });

  for (final recovery in [
    'undo',
    'timeout',
    'close',
    'save failure',
    'restore failure',
    'accessible',
    'narrow'
  ]) {
    testWidgets('deletion recovery: $recovery', (
      tester,
    ) async {
      if (recovery == 'narrow') {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final experiment = Experiment(
        id: 'experiment-1',
        title: 'Delete safety test',
        experimentType: 'CCK-8',
        createdAt: DateTime.utc(2026, 6, 8),
        updatedAt: DateTime.utc(2026, 6, 8),
      );
      final deletedRepository = FakeDeletedExperimentRepository()
        ..failSave = recovery == 'save failure';
      final repository = FakeExperimentRepository([experiment]);
      final plateRepository = FakePlateRepository()
        ..plate = Plate(
          id: 'plate-1',
          experimentId: experiment.id,
          name: '96-well Plate',
        );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                accessibleNavigation: recovery == 'accessible',
                textScaler: TextScaler.linear(recovery == 'narrow' ? 1.6 : 1),
              ),
              child: child!),
          home: ExperimentsHomeScreen(
            deletedRepository: deletedRepository,
            repository: repository,
            plateRepository: plateRepository,
            plateTemplateRepository: FakePlateTemplateRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();

      expect(find.text('실험을 삭제할까요?'), findsOneWidget);
      expect(repository.experiments, hasLength(1));
      final deletion = Completer<void>();
      final restoration = Completer<void>();
      if (recovery == 'undo') repository.writeDelay = deletion.future;
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-experiment-button')),
      );
      if (recovery == 'undo') {
        await tester.pump();
        expect(find.text('삭제 중 · Delete safety test'), findsOneWidget);
        deletion.complete();
      }
      await tester.pumpAndSettle();

      if (recovery == 'save failure') {
        expect(repository.experiments, hasLength(1));
        expect(plateRepository.plate, isNotNull);
        expect(find.textContaining('실험을 삭제하지 못했습니다'), findsOneWidget);
        return;
      }
      expect(repository.experiments, isEmpty);
      expect(plateRepository.plate, isNull);
      if (recovery == 'accessible') {
        await tester.pump(const Duration(seconds: 12));
        expect(find.text('실행 취소'), findsOneWidget);
      }
      if (recovery == 'undo' || recovery == 'accessible') {
        if (recovery == 'undo') repository.writeDelay = restoration.future;
        await tester.tap(find.text('실행 취소'));
        if (recovery == 'undo') {
          await tester.pump();
          expect(find.text('복구 중 · Delete safety test'), findsOneWidget);
          restoration.complete();
        }
      } else {
        if (recovery == 'close' || recovery == 'narrow') {
          await tester.tap(find.descendant(
              of: find.byType(SnackBar), matching: find.byType(IconButton)));
        } else {
          await tester.pump(const Duration(seconds: 9));
        }
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(repository.experiments, isEmpty);
        // Recreate the home screen to ensure recovery does not rely on its callback.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(MaterialApp(
            home: ExperimentsHomeScreen(
          repository: repository,
          plateRepository: plateRepository,
          deletedRepository: deletedRepository,
          plateTemplateRepository: FakePlateTemplateRepository(),
        )));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('최근 삭제한 작업'));
        await tester.pumpAndSettle();
        if (recovery == 'restore failure') plateRepository.failNextSave = true;
        await tester.tap(find.text('복구'));
      }
      await tester.pumpAndSettle();

      if (recovery == 'restore failure') {
        expect(repository.experiments, isEmpty);
        expect(deletedRepository.entries, hasLength(1));
        await tester.tap(find.byTooltip('최근 삭제한 작업'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('복구'));
        await tester.pumpAndSettle();
      }
      expect(repository.experiments.single.id, experiment.id);
      expect(plateRepository.plate?.experimentId, experiment.id);
      expect(find.text('Delete safety test'), findsOneWidget);
      expect(deletedRepository.entries, isEmpty);
    });
  }

  testWidgets(
      'opens recovery when existing data cannot be read and requires explicit confirmation',
      (tester) async {
    final repository = FlakyExperimentRepository([], remainingLoadFailures: 2);
    final recovered = Experiment(
        id: 'e',
        title: 'Recovered experiment',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026));
    final exchange = FakeDocumentExchangeService()
      ..documentToPick = ImportedTextDocument(
          name: 'backup.json',
          content: const EasyCheckBackupService()
              .encode(experiments: [recovered], plates: []));
    final recovery = _CallbackRecovery((backup) async {
      repository.experiments.addAll(backup.experiments);
    });
    await tester.pumpWidget(MaterialApp(
        home: ExperimentsHomeScreen(
            deletedRepository: FakeDeletedExperimentRepository(),
            repository: repository,
            plateRepository: FakePlateRepository(),
            plateTemplateRepository: FakePlateTemplateRepository(),
            documentExchangeService: exchange,
            recoveryService: recovery)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('전체 데이터 백업 및 복원'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('backup-export-unavailable')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('share-backup-file-button')), findsNothing);
    await tester
        .ensureVisible(find.byKey(const ValueKey('pick-backup-file-button')));
    await tester.tap(find.byKey(const ValueKey('pick-backup-file-button')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('backup-replace-mode')));
    await tester.tap(find.byKey(const ValueKey('backup-replace-mode')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('restore-backup-button')));
    await tester.tap(find.byKey(const ValueKey('restore-backup-button')));
    await tester.pumpAndSettle();
    expect(find.text('백업으로 전체 복구할까요?'), findsOneWidget);
    expect(recovery.calls, 0);
    await tester
        .tap(find.byKey(const ValueKey('confirm-restore-backup-button')));
    await tester.pumpAndSettle();
    expect(recovery.calls, 1);
    expect(find.text('Recovered experiment'), findsOneWidget);
  });

  testWidgets('exports and merges a full backup with connected plates', (
    tester,
  ) async {
    final original = Experiment(
      id: 'experiment-1',
      title: 'Original experiment',
      experimentType: 'CCK-8',
      createdAt: DateTime.utc(2026, 6, 8),
      updatedAt: DateTime.utc(2026, 6, 8),
    );
    final restored = Experiment(
      id: 'experiment-2',
      title: 'Restored experiment',
      experimentType: 'ELISA',
      createdAt: DateTime.utc(2026, 6, 8),
      updatedAt: DateTime.utc(2026, 6, 8),
    );
    final restoredPlate = Plate(
      id: 'plate-2',
      experimentId: restored.id,
      name: 'Restored Plate',
    );
    final repository = FakeExperimentRepository([original]);
    final plateRepository = FakePlateRepository();
    final backupText = const EasyCheckBackupService().encode(
      experiments: [restored],
      plates: [restoredPlate],
      exportedAt: DateTime.utc(2026, 6, 8, 12),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: repository,
          plateRepository: plateRepository,
          plateTemplateRepository: FakePlateTemplateRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('전체 데이터 백업 및 복원'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('backup-export-text')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('backup-restore-field')),
      backupText,
    );
    await tester.pumpAndSettle();
    expect(find.text('실험 1 · Plate 1'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('restore-backup-button')),
    );
    await tester.tap(find.byKey(const ValueKey('restore-backup-button')));
    await tester.pumpAndSettle();

    expect(find.text('백업을 복원할까요?'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('confirm-restore-backup-button')),
    );
    await tester.pumpAndSettle();

    expect(repository.experiments, hasLength(2));
    expect(find.text('Original experiment'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Restored experiment'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Restored experiment'), findsOneWidget);
    expect(plateRepository.plate?.name, 'Restored Plate');
  });

  testWidgets('shares a backup file and loads a backup from Files', (
    tester,
  ) async {
    final experiment = Experiment(
      id: 'experiment-file',
      title: 'File backup experiment',
      createdAt: DateTime.utc(2026, 6, 9),
      updatedAt: DateTime.utc(2026, 6, 9),
    );
    final backupText = const EasyCheckBackupService().encode(
      experiments: [experiment],
      plates: const [],
      exportedAt: DateTime.utc(2026, 6, 9),
    );
    final exchange = FakeDocumentExchangeService()
      ..documentToPick = ImportedTextDocument(
        name: 'easycheck-backup.json',
        content: backupText,
      );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: FakeExperimentRepository([]),
          plateRepository: FakePlateRepository(),
          documentExchangeService: exchange,
          plateTemplateRepository: FakePlateTemplateRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('전체 데이터 백업 및 복원'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-backup-file-button')));
    await tester.pumpAndSettle();

    expect(exchange.shareCalls, 1);
    expect(exchange.sharedFileName, endsWith('.json'));
    expect(exchange.sharedMimeType, 'application/json');

    await tester.tap(find.byKey(const ValueKey('pick-backup-file-button')));
    await tester.pumpAndSettle();

    expect(exchange.pickCalls, 1);
    expect(exchange.pickedExtensions, ['json']);
    expect(find.text('실험 1 · Plate 0'), findsOneWidget);
  });

  for (final scenario in [
    (
      name: 'keyboard open',
      size: const Size(390, 844),
      inset: 300.0,
      scale: 1.0
    ),
    (
      name: 'small screen and large text',
      size: const Size(320, 640),
      inset: 240.0,
      scale: 1.6
    ),
    (
      name: 'keyboard closed',
      size: const Size(390, 844),
      inset: 0.0,
      scale: 1.0
    ),
  ]) {
    testWidgets('new experiment title error is visible with ${scenario.name}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = scenario.size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final repository = FakeExperimentRepository([]);
      final plates = FakePlateRepository();
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scenario.scale)),
          child: child!,
        ),
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: repository,
          plateRepository: plates,
          plateTemplateRepository: FakePlateTemplateRepository(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('첫 실험 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('첫 실험 만들기'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: scenario.inset);
      await tester.pumpAndSettle();
      final title = find.widgetWithText(TextField, '실험 제목');
      final error = find.text('실험 제목을 입력해주세요.');
      expect(error, findsNothing);
      await tester.enterText(find.widgetWithText(TextField, '프로젝트'), '농도 비교');
      await tester.enterText(find.widgetWithText(TextField, '메모'), '유지할 메모');

      Future<void> submit() async {
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('생성'));
        await tester.pumpAndSettle();
        expect(tester.getBottomRight(find.text('생성')).dy,
            lessThan(scenario.size.height - scenario.inset));
        await tester.tap(find.text('생성'));
        await tester.pumpAndSettle();
      }

      await submit();
      expect(repository.experiments, isEmpty);
      expect(plates.plate, isNull);
      expect(error, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.widget<TextField>(title).focusNode!.hasFocus, isTrue);
      expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(0));
      expect(tester.getBottomRight(error).dy,
          lessThan(scenario.size.height - scenario.inset));
      expect(title.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Whitespace and repeated submission remain invalid without losing drafts.
      await tester.enterText(title, '   ');
      await submit();
      expect(error, findsOneWidget);
      expect(repository.experiments, isEmpty);
      await tester.enterText(title, '  세포 농도 비교  ');
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      await tester.enterText(title, '');
      await tester.pumpAndSettle();
      expect(error, findsOneWidget);
      await tester.enterText(title, '  세포 농도 비교  ');
      await submit();
      expect(repository.experiments.single.title, '세포 농도 비교');
      expect(repository.experiments.single.projectName, '농도 비교');
      expect(repository.experiments.single.notes, '유지할 메모');
      expect(find.text('새 실험 노트'), findsNothing);
      expect(error, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('creates a new experiment through the bottom sheet', (
    tester,
  ) async {
    final repository = FakeExperimentRepository([]);
    final plateRepository = FakePlateRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: repository,
          plateRepository: plateRepository,
          plateTemplateRepository: FakePlateTemplateRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('첫 실험 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '실험 제목'), 'MTT test');
    final cellSection =
        find.byKey(const ValueKey('create-cell-reference-section'));
    await tester.ensureVisible(cellSection);
    await tester.tap(cellSection);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '세포 이름'), 'hek293');
    await tester.enterText(find.widgetWithText(TextField, '세포수'), '1');
    await tester.enterText(find.widgetWithText(TextField, '10^n'), '6');
    await tester.ensureVisible(find.text('생성'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('생성'));
    await tester.pumpAndSettle();

    expect(repository.experiments.single.title, 'MTT test');
    expect(repository.experiments.single.cellCountLabel, 'hek293: 1×10^6/ml');
    expect(find.text('세포수 · hek293: 1×10^6/ml'), findsOneWidget);
    expect(find.text('MTT test'), findsOneWidget);
    await tester.ensureVisible(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plate 열기'));
    await tester.pumpAndSettle();
    expect(plateRepository.plate!.groups, isEmpty);
    expect(plateRepository.plate!.wells.map((w) => w.role),
        everyElement(WellRole.empty));
    expect(plateRepository.plate!.wells.map((w) => w.concentrationValue),
        everyElement(isNull));
  });

  testWidgets('creates a new experiment with a selected Plate template', (
    tester,
  ) async {
    final repository = FakeExperimentRepository([]);
    final plateRepository = FakePlateRepository();
    final sourcePlate = Plate(
      id: 'source-plate',
      experimentId: 'source-experiment',
      name: 'Source',
    );
    final template = PlateTemplate.fromPlate(
      id: 'template-1',
      name: 'CCK-8 3반복',
      createdAt: DateTime.utc(2026, 6, 12),
      plate: sourcePlate.copyWith(
        wells: sourcePlate.wells.map((well) {
          if (well.position ==
              const WellPosition(rowIndex: 0, columnIndex: 0)) {
            return well.copyWith(
              role: WellRole.treatment,
              concentrationValue: 10,
              resultValue: 2.4,
            );
          }
          return well;
        }).toList(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: repository,
          plateRepository: plateRepository,
          plateTemplateRepository: FakePlateTemplateRepository([template]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('첫 실험 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '실험 제목'), 'Repeat');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('new-experiment-template-field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('new-experiment-template-field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('CCK-8 3반복').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('생성'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('생성'));
    await tester.pumpAndSettle();

    expect(repository.experiments.single.title, 'Repeat');
    expect(plateRepository.plate, isNotNull);
    expect(
      plateRepository.plate!
          .wellAt(const WellPosition(rowIndex: 0, columnIndex: 0))
          .concentrationValue,
      10,
    );
    expect(
      plateRepository.plate!
          .wellAt(const WellPosition(rowIndex: 0, columnIndex: 0))
          .resultValue,
      isNull,
    );
    expect(find.textContaining('템플릿을 적용했습니다'), findsOneWidget);
  });

  testWidgets('removes a new experiment when template Plate creation fails', (
    tester,
  ) async {
    final repository = FakeExperimentRepository([]);
    final plateRepository = FakePlateRepository()..failNextSave = true;
    final template = PlateTemplate.fromPlate(
      id: 'template-failure',
      name: 'Failure template',
      createdAt: DateTime.utc(2026, 6, 12),
      plate: Plate(id: 'source', experimentId: 'source', name: 'Source'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ExperimentsHomeScreen(
          deletedRepository: FakeDeletedExperimentRepository(),
          repository: repository,
          plateRepository: plateRepository,
          plateTemplateRepository: FakePlateTemplateRepository([template]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('첫 실험 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '실험 제목'), 'Fail');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('new-experiment-template-field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('new-experiment-template-field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Failure template').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('생성'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('생성'));
    await tester.pumpAndSettle();

    expect(repository.experiments, isEmpty);
    expect(plateRepository.plate, isNull);
    expect(find.textContaining('실험을 생성하지 못했습니다'), findsOneWidget);
  });

  testWidgets(
    'offers the built-in CCK-8 template when creating an experiment',
    (tester) async {
      final repository = FakeExperimentRepository([]);
      final plateRepository = FakePlateRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: ExperimentsHomeScreen(
            deletedRepository: FakeDeletedExperimentRepository(),
            repository: repository,
            plateRepository: plateRepository,
            plateTemplateRepository: FakePlateTemplateRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('첫 실험 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '실험 제목'),
        'Default',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('new-experiment-template-field')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('new-experiment-template-field')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('기본 · CCK-8 2배 희석 3반복').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('생성'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('생성'));
      await tester.pumpAndSettle();

      expect(repository.experiments.single.title, 'Default');
      expect(
        plateRepository.plate!
            .wellAt(const WellPosition(rowIndex: 0, columnIndex: 6))
            .concentrationValue,
        100,
      );
      expect(
        plateRepository.plate!
            .wellAt(const WellPosition(rowIndex: 0, columnIndex: 0))
            .role,
        WellRole.blank,
      );
    },
  );
}

class _CallbackRecovery implements BackupRecoveryService {
  _CallbackRecovery(this.callback);
  final Future<void> Function(EasyCheckBackup) callback;
  int calls = 0;
  @override
  Future<void> recover(EasyCheckBackup backup) async {
    calls++;
    await callback(backup);
  }
}
