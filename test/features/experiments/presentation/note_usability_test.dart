import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/experiments/domain/experiment.dart';
import 'package:easycheck/features/experiments/presentation/experiment_detail_screen.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

class _Plates extends Fake implements PlateRepository {
  @override
  Future<Plate> loadPlate(String experimentId) async {
    final plate = Plate(id: 'p', experimentId: experimentId, name: 'Test');
    return plate.copyWith(wells: [
      plate.wells.first.copyWith(resultValue: 1),
      ...plate.wells.skip(1),
    ]);
  }
}

void main() {
  const title = '공동 프로젝트 주간 측정 데이터 확인 및 장비 비교 기록 · 1차';
  final saved = <Experiment>[];
  setUp(saved.clear);
  Finder key(String key) => find.byKey(ValueKey(key));

  Future<void> open(WidgetTester tester, Size size,
      {double scale = 1, bool desktop = false, double? width}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final original = Experiment(
        id: 'n',
        title: title,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        tasks: const [ExperimentTask(id: 'step', title: '준비')]);
    final note = ExperimentDetailScreen(
      experiment: original,
      plateRepository: _Plates(),
      exitGuard: desktop ? WorkspaceExitGuard() : null,
      reloadFromServer: () async => original,
      onChanged: (note) async => saved.add(note),
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), disableAnimations: true),
          child: child!),
      home: desktop
          ? Scaffold(body: SizedBox(width: width, child: note))
          : Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () => Navigator.push(context,
                          MaterialPageRoute<void>(builder: (_) => note)),
                      child: const Text('열기')))),
    ));
    if (!desktop) await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a long title wraps in the phone editor', (tester) async {
    await open(tester, const Size(320, 660));
    final field = find.widgetWithText(TextField, title);
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText));
    final longHeight = tester.getSize(editable).height;
    await tester.enterText(field, '짧은 제목');
    await tester.pumpAndSettle();
    expect(longHeight,
        greaterThan(tester.getSize(find.byType(EditableText).first).height));
  });

  testWidgets('tablet design shows the distinguishing end of long titles',
      (tester) async {
    await open(tester, const Size(850, 700), desktop: true);
    final field = key('desktop-note-title');
    final editor =
        find.descendant(of: field, matching: find.byType(EditableText));
    final initialHeight = tester.getSize(editor).height;
    expect(find.byTooltip(title), findsOneWidget);
    await tester.enterText(field, '짧은 제목');
    await tester.pumpAndSettle();
    expect(initialHeight, greaterThan(tester.getSize(editor).height));
  });

  for (final (size, desktop, width) in [
    (const Size(320, 660), false, null),
    (const Size(667, 375), false, null),
    (const Size(1280, 740), true, 490.0),
    (const Size(320, 680), true, null),
    (const Size(800, 620), true, null),
    (const Size(900, 630), true, null),
  ]) {
    testWidgets(
        'large text keeps note actions available at $size, width $width',
        (tester) async {
      await open(tester, size, desktop: desktop, width: width, scale: 2);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.widgetWithText(TextField, title), '변경');
      await tester.pumpAndSettle();
      final status = find.descendant(
          of: key('save-status-label'), matching: find.byType(RichText));
      expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines,
          isFalse,
          reason: 'unsaved changes should always be readable');
      for (final section in ['execution', 'results', 'design']) {
        final tab = key('experiment-section-$section');
        expect(tab.hitTestable(), findsOneWidget);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(key('save-experiment-note').hitTestable(), findsOneWidget);
      }
    });
  }

  for (final desktop in [false, true]) {
    final size = desktop ? const Size(960, 620) : const Size(375, 667);
    testWidgets('failed save focuses the title across tabs, desktop=$desktop',
        (tester) async {
      await open(tester, size, desktop: desktop);
      await tester.enterText(find.widgetWithText(TextField, title), '');
      await tap(tester, key('experiment-section-execution'));
      await tap(tester, key('save-experiment-note'));
      expect(find.text('실험 제목을 입력해주세요.').hitTestable(), findsOneWidget);
      expect(saved, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('수정한 제목');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '수정한 제목'), findsOneWidget);
      expect(find.text('실험 제목을 입력해주세요.'), findsNothing);
    });

    testWidgets(
        'quick add reports an empty step and accepts keyboard correction, desktop=$desktop',
        (tester) async {
      await open(tester, size, desktop: desktop);
      await tap(tester, key('experiment-section-execution'));
      await tap(tester, find.text('단계 추가'));
      final field = key('new-experiment-task-field');
      await tester.enterText(field, '   ');
      if (desktop) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      } else {
        await tap(tester, find.widgetWithText(FilledButton, '추가'));
      }
      expect(find.text('단계 이름을 입력해주세요.'), findsOneWidget);
      expect(saved, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText(' 정리 ');
      await tester.pumpAndSettle();
      expect(find.text('단계 이름을 입력해주세요.'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(saved, isEmpty);
      await tap(tester, key('save-experiment-note'));
      expect(saved.single.tasks.map((task) => task.title), ['준비', '정리']);
    });
  }
}
