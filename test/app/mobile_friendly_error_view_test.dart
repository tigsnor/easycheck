import 'package:easycheck/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _secret = 'private-test-draft';
const _notice = '화면 일부를 표시할 수 없습니다. 저장 상태를 확인해 주세요.';

class _Broken extends StatelessWidget {
  const _Broken();
  @override
  Widget build(BuildContext context) => throw StateError(_secret);
}

void main() {
  const phones =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  Future<void> withBuilder(Future<void> Function() body) async {
    final previous = ErrorWidget.builder;
    try {
      app.installMobileErrorView();
      await body();
    } finally {
      ErrorWidget.builder = previous;
    }
  }

  testWidgets(
      'build failures report the original error but expose only the safe notice',
      (t) async {
    final report = FlutterError.onError;
    await withBuilder(() async {
      expect(FlutterError.onError, same(report));
      await t.pumpWidget(const _Broken());
      expect(t.takeException(), isA<StateError>());
      expect(find.bySemanticsLabel(_notice), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(_secret)), findsNothing);
      expect(find.textContaining(_secret), findsNothing);
      expect(find.byType(SelectableText), findsNothing);
      await t.longPress(find.bySemanticsLabel(_notice));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }, variant: phones);
  testWidgets(
      'no app ancestor needed in small, unbounded and intrinsic layouts',
      (t) async {
    await withBuilder(() async {
      final error = ErrorWidget.builder(
          FlutterErrorDetails(exception: StateError(_secret)));
      for (final box in [
        const Size(24, 24),
        const Size(320, 480),
        const Size(390, 844),
        Size.zero
      ]) {
        await t.pumpWidget(Center(
            child: SizedBox.fromSize(
                size: box,
                child: MediaQuery(
                    data:
                        const MediaQueryData(textScaler: TextScaler.linear(2)),
                    child: error))));
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(Center(child: IntrinsicWidth(child: error)));
      expect(t.takeException(), isNull);
      await t.pumpWidget(Column(children: [error]));
      expect(t.getSize(find.byWidget(error)).height, lessThanOrEqualTo(24));
      expect(t.takeException(), isNull);
    });
  }, variant: phones);
  testWidgets('desktop retains its error builder', (t) async {
    final previous = ErrorWidget.builder;
    await withBuilder(() async {
      expect(ErrorWidget.builder, same(previous));
    });
  }, variant: TargetPlatformVariant.desktop());
}
