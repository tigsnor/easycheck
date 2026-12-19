import 'package:easycheck/app/theme.dart';
import 'package:easycheck/features/plates/domain/plate.dart';
import 'package:easycheck/features/plates/presentation/plate_editor_screen.dart';
import 'package:easycheck/shared/presentation/workspace_exit_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plate_editor_screen_test.dart'
    show FakePlateRepository, FakePlateTemplateRepository;

void main() {
  Finder key(String id) => find.byKey(ValueKey(id));
  for (final desktop in [false, true]) {
    testWidgets(
        'selected result shows exact stored number and unit, desktop=$desktop',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          desktop ? const Size(1050, 700) : const Size(390, 844);
      addTearDown(tester.view.reset);
      final base = Plate(id: 'p', experimentId: 'e', name: 'Review');
      final plate = base.copyWith(wells: [
        base.wells[0].copyWith(resultValue: -0.002841235, resultUnit: 'RFU'),
        base.wells[1].copyWith(resultValue: 0, resultUnit: 'OD'),
        base.wells[2].copyWith(resultTarget: true),
        base.wells[3].copyWith(resultValue: 5, excluded: true),
        base.wells[4],
        base.wells[5].copyWith(resultValue: 1.2e-12, resultUnit: 'RFU'),
        ...base.wells.skip(6)
      ]);
      final repository = FakePlateRepository()..plate = plate;
      await tester.pumpWidget(MaterialApp(
          theme: buildEasyCheckTheme(),
          home: PlateEditorScreen(
              experimentId: 'e',
              repository: repository,
              templateRepository: FakePlateTemplateRepository(),
              initialResultsView: true,
              exitGuard: desktop ? WorkspaceExitGuard() : null)));
      await tester.pumpAndSettle();
      for (final item in {
        'A1': '-0.002841235 RFU',
        'A2': '0 OD',
        'A3': '미입력',
        'A4': '분석 제외',
        'A5': '미사용',
        'A6': '1.2e-12 RFU'
      }.entries) {
        await tester.ensureVisible(key('well-${item.key}'));
        await tester.pumpAndSettle();
        await tester.tap(key('well-${item.key}'));
        await tester.pumpAndSettle();
        final label = tester.widget<Text>(key('selected-result-readout')).data!;
        expect(label, contains(item.value));
        if (item.key == 'A1') {
          expect(key('same-unit-A6'), findsOneWidget);
          expect(key('same-unit-A2'), findsNothing);
        } else if (item.key == 'A2') {
          expect(key('same-unit-A6'), findsNothing);
        }
        if (item.key == 'A4') expect(label, contains('단위 없음'));
        expect(tester.getBottomRight(key('selected-result-readout')).dy,
            lessThan(tester.view.physicalSize.height));
        if (desktop && (item.key == 'A1' || item.key == 'A3')) {
          await tester.enterText(key('desktop-result-value'), '2.56');
          await tester.pumpAndSettle();
          expect(find.text('수정 중 · 미저장'), findsOneWidget);
          expect(find.text('저장하거나 되돌린 후 다른 칸을 선택하세요.'), findsOneWidget);
          if (item.key == 'A1') {
            expect(tester.widget<Text>(key('selected-result-readout')).data,
                contains(item.value));
          } else {
            expect(key('selected-result-readout'), findsNothing);
          }
          await tester.tap(key('desktop-result-reset'));
          await tester.pumpAndSettle();
          expect(find.text('수정 중 · 미저장'), findsNothing);
          expect(tester.widget<Text>(key('selected-result-readout')).data,
              contains(item.value));
        }
      }
      expect(find.textContaining('단위 혼합'), findsWidgets);
      expect(find.textContaining('반올림'), findsWidgets);
      expect(repository.saveCount, 0);
      expect(repository.plate, same(plate));
    });
  }
}
