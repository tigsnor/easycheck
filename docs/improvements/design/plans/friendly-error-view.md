# 20. 화면 오류 발생 시 안내 화면 제공

> 2단계 · 오입력 방지와 오류 안내 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/friendly-error-view
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

개별 위젯의 빌드 오류가 발생할 때 사용자에게 상황을 설명하는 별도 대체 화면이 없다. 저장 여부를 알 수 없는 상황에서 완료 메시지를 표시하거나 예외에 포함된 기록을 노출해서는 안 된다.

## The fix · 목표 동작

main.dart에서 runApp 전에 모바일 한정으로 등록한다. lib/shared/presentation/friendly_error_view.dart에 상위 Theme, Navigator, MediaQuery에 의존하지 않는 대체 화면을 둔다.

```dart
if (isNativeMobile) {
  ErrorWidget.builder = (details) => const FriendlyErrorView();
}

// FriendlyErrorView.build의 반환식
return Directionality(
  textDirection: TextDirection.ltr,
  child: Semantics(
    label: '화면 일부를 표시할 수 없습니다. 저장 상태를 확인해 주세요.',
    child: ExcludeSemantics(child: LayoutBuilder(builder: (_, box) {
      const color = Color(0xFF134E4A);
      if (box.hasBoundedWidth && box.hasBoundedHeight &&
          box.maxWidth >= 300 && box.maxHeight >= 320) {
        return const ColoredBox(color: Color(0xFFCCFBF1),
          child: Center(child: Padding(padding: EdgeInsets.all(16),
            child: Text('화면 일부를 표시할 수 없습니다. 저장 상태를 확인해 주세요.',
              textAlign: TextAlign.center, style: TextStyle(color: color, fontSize: 16)))));
      }
      return const SizedBox.square(dimension: 24,
        child: FittedBox(child: Icon(Icons.error_outline, color: color)));
    })),
  ),
);
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_friendly_error_view_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 순수 표시용 StatelessWidget과 const 생성자를 만든다. 넓은 영역에는 안내문을, 작은 영역이나 무한 높이 목록에는 크기가 제한된 아이콘을 표시한다. 큰 글씨에서 차지할 높이를 초과하면 스크롤 가능한 안내문으로 바꾼다.
3. 메인에서 등록하고 기존 FlutterError 보고 경로를 그대로 둔다. 릴리스 화면·클립보드·접근성 레이블에 원본 예외, 스택, 사용자 값이 들어가지 않도록 한다. 디버그 상세는 개발 로그로만 본다.
4. 단위 테스트에서는 기존 ErrorWidget.builder를 저장해 addTearDown으로 복구한다. 실패하는 테스트 위젯을 별도로 주입하고 tester.takeException()으로 의도한 예외만 소비한다.

## Check it · 완료 기준

- [ ] 상위 MaterialApp이 없는 트리와 24×24, 320×480, 높이가 무한한 목록에서 대체 위젯 자체가 추가 예외를 일으키지 않는다.
- [ ] 더미 민감 문구가 화면과 의미 정보에 나타나지 않으며 길게 눌러도 복사되지 않는다. 저장이나 재시작이 자동 실행되지 않는다.
- [ ] 네트워크 실패와 저장 충돌은 기존 재시도·복구 패널 그대로다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'ErrorWidget.builder' lib/main.dart
flutter test test/app/mobile_friendly_error_view_test.dart
flutter test test/app/mobile_account_start_test.dart test/features/reminders/task_action_save_test.dart
```

## Don’t touch · 변경 제외

네트워크·인증·저장 예외 처리, FlutterError.onError, 전역 재시작, 원문 오류의 클립보드 복사. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/main.dart`

```dart
// lib/main.dart:1-7
import 'package:flutter/material.dart';

import 'app/easycheck_app.dart';

void main() {
  runApp(const EasyCheckApp());
}
```

### `lib/app/easycheck_app.dart`

```dart
// lib/app/easycheck_app.dart:15-18
  Widget build(BuildContext context) {
    final mobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

// lib/app/easycheck_app.dart:25-33
    return MaterialApp(
      title: 'PlateNote',
      debugShowCheckedModeBanner: false,
      theme: buildEasyCheckTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
```

### `lib/app/theme.dart`

```dart
// lib/app/theme.dart:10-13
    primary: const Color(0xFF0F766E),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFCCFBF1),
    onPrimaryContainer: const Color(0xFF134E4A),
```

### `lib/shared/presentation/inline_error_panel.dart`

```dart
// lib/shared/presentation/inline_error_panel.dart:1-12
import 'package:flutter/material.dart';

class InlineErrorPanel extends StatelessWidget {
  const InlineErrorPanel({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('inline-error-panel'),
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:1569-1579
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _failedCompletion = completingAccount;
          _saveError = error;
        });
        if (completingAccount) _showSaveFailure();
      }
      return false;
    }
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:2172-2174
        if (mounted && _failedPlate != null && _mobileScroll.hasClients) {
          WorkspaceMotion.revealStart(context, _mobileScroll);
        }
```
