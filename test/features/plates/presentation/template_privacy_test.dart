import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/features/plates/templates/domain/default_plate_templates.dart';
import 'package:easycheck/features/plates/templates/domain/plate_template.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plate_editor_screen_test.dart'
    show FakePlateRepository, FakePlateTemplateRepository;

void main() {
  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, Plate plate,
      FakePlateTemplateRepository templates) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: PlateEditorScreen(
      experimentId: plate.experimentId,
      cloudSync: true,
      repository: FakePlateRepository()..plate = plate,
      templateRepository: templates,
    )));
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String label) async {
    await tap(tester, key('plate-more-menu'));
    await tap(tester, find.text(label));
  }

  testWidgets('notes are opt-in per save and labelled before applying',
      (tester) async {
    final source = Plate(
        id: 'p', experimentId: 'e', name: 'original', notes: 'private entry');
    final plate = source.copyWith(wells: [
      source.wells.first.copyWith(note: 'private field'),
      ...source.wells.skip(1),
    ]);
    final templates = FakePlateTemplateRepository();
    await open(tester, plate, templates);

    final include = key('template-include-notes');
    final name = key('plate-template-name-field');
    await menu(tester, '현재 Plate를 템플릿으로 저장');
    expect(find.textContaining('이 계정에서만 보이고'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(include).value, isFalse);
    await tester.enterText(name, '메모 있음');
    await tap(tester, include);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(templates.templates.single.notes, 'private entry');
    expect(templates.templates.single.wells.first.note, 'private field');

    await menu(tester, '현재 Plate를 템플릿으로 저장');
    expect(tester.widget<CheckboxListTile>(include).value, isFalse);
    await tester.enterText(name, '메모 없음');
    await tap(tester, key('confirm-save-plate-template'));
    expect(templates.templates.last.hasNotes, isFalse);

    await menu(tester, '저장된 템플릿 적용');
    expect(find.textContaining('내 템플릿'), findsNWidgets(2));
    await tap(tester, find.text('메모 있음'));
    expect(find.textContaining('메모도 복사됩니다'), findsOneWidget);
    await tap(tester, find.text('취소'));
    await menu(tester, '저장된 템플릿 적용');
    await tap(tester, find.text('메모 없음'));
    expect(find.textContaining('메모가 지워집니다'), findsOneWidget);
  });

  testWidgets(
      'built-in examples are read only and saved templates are editable',
      (tester) async {
    final builtIn = DefaultPlateTemplates.all.single;
    final plate = Plate(id: 'p', experimentId: 'e', name: 'original');
    final templates = FakePlateTemplateRepository()
      ..templates
          .add(PlateTemplate.fromPlate(id: 'mine', name: '내 배치', plate: plate));
    await open(tester, plate, templates);
    await menu(tester, '현재 Plate를 템플릿으로 저장');
    expect(key('template-include-notes'), findsNothing);
    await tap(tester, find.text('취소'));
    await menu(tester, '템플릿 관리');
    expect(find.textContaining('기본 제공 · 읽기 전용'), findsOneWidget);
    for (final action in ['rename', 'delete']) {
      expect(key('$action-plate-template-${builtIn.id}'), findsNothing);
      expect(key('$action-plate-template-mine'), findsOneWidget);
    }
  });
}
