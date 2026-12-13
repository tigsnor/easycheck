import 'package:easycheck/app/easycheck_app.dart';
import 'package:easycheck/features/cloud/plate_cloud_screen.dart';
import 'package:easycheck/features/experiments/presentation/experiments_home_screen.dart';
import 'package:easycheck/shared/presentation/local_data_recovery_listener.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mobile =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

  testWidgets('phones start at the account gate without opening device files',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const EasyCheckApp());
    await tester.pumpAndSettle();

    expect(find.byType(ExperimentsHomeScreen), findsNothing);
    expect(find.text('계정 실험 열기'), findsNothing);
    expect(find.text('새 실험'), findsNothing);
    final gate = tester.widget<PlateCloudScreen>(find.byType(PlateCloudScreen));
    final legacy = gate.previousRecords as LocalDataRecoveryListener;
    expect((legacy.child as ExperimentsHomeScreen).legacyOnly, isTrue);
    expect(find.text('이전 기기 기록 열기'), findsOneWidget);
    if (PlateCloudScreen.configured) {
      expect(find.text('로그인'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      await tester.tap(find.byType(TextField).last);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('로그인'));
      await tester.pumpAndSettle();
      expect(find.text('로그인').hitTestable(), findsOneWidget);
    } else {
      expect(find.textContaining('서버 연결 설정'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    }
    expect(tester.takeException(), isNull);
  },
      variant: mobile,
      skip: kIsWeb || const bool.fromEnvironment('PLATENOTE_LOCAL_ONLY'));
}
