import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/data/plate_repository.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/features/plates/templates/data/plate_template_repository.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Templates extends Fake implements PlateTemplateRepository {
  final items = <String, PlateTemplate>{};
  @override
  Future<List<PlateTemplate>> loadTemplates() async => items.values.toList();

  @override
  Future<void> saveTemplate(PlateTemplate template) async {
    items[template.id] = template;
  }
}

class _Store extends Fake implements PlateRepository {
  final templates = _Templates();
  Plate plate = Plate(id: 'p', experimentId: 'e', name: 'Plate');
  int saves = 0;
  @override
  Future<Plate> loadPlate(String experimentId) async => plate;
  @override
  Future<void> savePlate(Plate plate) async {
    this.plate = plate;
    saves++;
  }
}

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder inDialog(Finder finder) =>
      find.descendant(of: find.byType(Dialog), matching: finder);
  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<_Store> open(WidgetTester tester, {bool readOnly = false}) async {
    final store = _Store();
    await tester.binding.setSurfaceSize(const Size(864, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildEasyCheckTheme(),
      home: PlateEditorScreen(
        experimentId: 'e',
        repository: store,
        templateRepository: store.templates,
        readOnly: readOnly,
        initialResultsView: true,
        exitGuard: WorkspaceExitGuard(),
      ),
    ));
    await tester.pumpAndSettle();
    await tap(tester, key('well-A1'));
    return store;
  }

  for (final (label, field, close, save) in [
    (
      '상세 수정',
      'well-note-field',
      'close-well-record',
      'save-well-record-button'
    ),
    (
      '실험군 지정',
      'group-name-field',
      'close-group-editor',
      'confirm-selected-group'
    ),
  ]) {
    testWidgets(
        '$label has a single close control and guards Esc, X and Cancel',
        (tester) async {
      final store = await open(tester);
      await tap(tester, find.text(label).hitTestable());
      expect(inDialog(find.byIcon(Icons.close)), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(key(save).hitTestable(), findsOneWidget);
      expect(key(close).hitTestable(), findsOneWidget);
      await escape(tester);
      expect(find.byType(Dialog), findsNothing);
      await tap(tester, find.text(label).hitTestable());
      await tester.enterText(key(field), '입력값');
      await escape(tester);
      expect(find.text('입력 버리고 닫기'), findsOneWidget);
      await escape(tester);
      expect(tester.widget<TextField>(key(field)).controller!.text, '입력값');
      await tap(tester, key(close));
      await tap(tester, find.text('계속 편집'));
      await tap(tester, inDialog(find.text('취소')));
      await tap(tester, find.text('입력 버리고 닫기'));
      expect(find.byType(Dialog), findsNothing);
      expect(store.saves, 0);
      await tap(tester, find.text(label).hitTestable());
      await tester.enterText(key(field), '저장값');
      await tester.pumpAndSettle();
      await tap(tester, key(save));
      expect(find.byType(Dialog), findsNothing);
      expect(store.saves, 1);
      expect(
          label == '상세 수정'
              ? store.plate.wells.first.note
              : store.plate.groups.single.name,
          '저장값');
    });
  }

  testWidgets('badges follow save and undo, draft blocks mutating actions',
      (tester) async {
    final store = await open(tester);
    for (final title in ['요약·점검', '분석 보기', '실행 취소', '더보기']) {
      expect(find.text(title).hitTestable(), findsOneWidget);
    }
    expect(find.text('안내 1'), findsOneWidget);
    expect(find.textContaining('경고 '), findsNothing);
    final input = key('desktop-result-value');
    await tester.showKeyboard(input);
    final focus = FocusManager.instance.primaryFocus;
    await tester.enterText(input, '0.5');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '0.5');
    expect(FocusManager.instance.primaryFocus, same(focus));
    for (final tool in [
      'desktop-result-import',
      'show-analysis-action',
      'desktop-plate-undo'
    ]) {
      final button =
          find.descendant(of: key(tool), matching: find.byType(OutlinedButton));
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    }
    await tester.ensureVisible(key('desktop-result-save'));
    await tester.pumpAndSettle();
    await tap(tester, key('desktop-result-save'));
    expect(store.saves, 1);
    expect(
        find.descendant(
            of: key('desktop-plate-overview'), matching: find.text('경고 2')),
        findsOneWidget);
    expect(
        find.descendant(
            of: key('show-analysis-action'),
            matching: find.textContaining('경고 ')),
        findsOneWidget);
    await tap(tester, key('desktop-plate-undo'));
    expect(store.saves, 2);
    expect(find.text('안내 1'), findsOneWidget);
    expect(find.textContaining('경고 '), findsNothing);
  });

  testWidgets('read only view allows inspection without mutable actions',
      (tester) async {
    final store = await open(tester, readOnly: true);
    expect(find.text('실험군 지정'), findsNothing);
    expect(find.text('상세 수정'), findsNothing);
    expect(key('desktop-result-import'), findsNothing);
    for (final action in ['desktop-plate-overview', 'show-analysis-action']) {
      await tap(tester, key(action));
      expect(find.byType(Dialog), findsOneWidget);
      await escape(tester);
      expect(find.byType(Dialog), findsNothing);
    }
    expect(store.saves, 0);
  });

  testWidgets('other editing dialogs keep a way out on short screens',
      (tester) async {
    final store = await open(tester);
    for (final target in [
      find.byTooltip('희석 적용'),
      key('desktop-result-import'),
      find.byTooltip('well 상세 정보')
    ]) {
      await tap(tester, target);
      expect(inDialog(find.byIcon(Icons.close)), findsOneWidget);
      await escape(tester);
      expect(find.byType(Dialog), findsNothing);
    }
    expect(store.saves, 0);
  });

  testWidgets('template management keeps name changes guarded and local',
      (tester) async {
    final store = await open(tester);
    Future<void> menu(String text) async {
      await tap(tester, key('plate-more-menu'));
      await tester.ensureVisible(find.text(text));
      await tester.pumpAndSettle();
      await tap(tester, find.text(text));
    }

    await menu('현재 Plate를 템플릿으로 저장');
    final name = key('plate-template-name-field');
    await tester.enterText(name, '임시');
    await escape(tester);
    await tap(tester, find.text('계속 편집'));
    expect(find.text('임시'), findsOneWidget);
    await tap(tester, key('confirm-save-plate-template'));
    expect(store.templates.items.values.single.name, '임시');
    await menu('템플릿 관리');
    final id = store.templates.items.keys.single;
    await tap(tester, key('rename-plate-template-$id'));
    await tester.enterText(key('rename-plate-template-name-field'), '임시 이름');
    await tap(tester, key('confirm-rename-plate-template'));
    expect(store.templates.items[id]?.name, '임시 이름');
    await escape(tester);
    await menu('저장된 템플릿 적용');
    expect(key('plate-template-$id'), findsOneWidget);
    await escape(tester);
    expect(store.saves, 0);
  });
}
