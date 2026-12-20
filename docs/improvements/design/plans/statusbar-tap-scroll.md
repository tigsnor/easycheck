# 15. iOS 상단 상태 표시줄 터치 지원

> 5단계 · 스크롤과 기기별 접근성 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/statusbar-tap-scroll
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

iOS에서 사용자 지정 스크롤 컨트롤러가 페이지의 기본 컨트롤러와 다르면 상단 시각을 눌러도 긴 페이지가 이동하지 않을 수 있다. iPhone에서 실제 상태 표시줄 탭으로 재현을 확인한다.

## The fix · 목표 동작

lib/shared/presentation/ios_primary_scroll.dart에 아래 래퍼를 둔다. 각 페이지의 Scaffold 바로 위에 배치해 본문과 같은 인스턴스를 전달한다.

```dart
Widget iosPrimaryScroll(ScrollController controller, Widget page) {
  if (!isNativeMobile || defaultTargetPlatform != TargetPlatform.iOS) {
    return page;
  }
  return PrimaryScrollController(controller: controller, child: page);
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_statusbar_tap_scroll_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 실험 노트와 Plate는 iosPrimaryScroll(_mobileScroll, Scaffold(...))로 감싼다. 기존 PopScope의 안쪽에 둔다. 본문 ListView의 controller는 유지한다.
3. 첨부 목록과 단계 구성 편집은 _scroll을 연결한다. 노트의 탭 전환 시 기존 컨트롤러가 한 목록에만 연결되는지 확인한다.
4. 독립 세로 스크롤을 가진 중첩 목록은 primary: false로 분리한다. 그리드의 확대·드래그 컨트롤러와 모달 내부 컨트롤러를 페이지 기본으로 등록하지 않는다.

## Check it · 완료 기준

- [ ] iOS 위젯 테스트에서 Scaffold 문맥의 PrimaryScrollController와 해당 세로 목록의 컨트롤러가 identical이다.
- [ ] iPhone에서 중간까지 내린 후 상단 시간을 누르면 활성 화면만 맨 위로 이동한다. 시트가 열려 있으면 배경 목록이 이동하지 않는다.
- [ ] 회전·탭 전환·뒤로 가기 후 중복 연결이나 dispose 이후 접근이 없고 Android 동작은 동일하다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'iosPrimaryScroll(' lib/features/experiments/presentation/experiment_detail_screen.dart
flutter test test/app/mobile_statusbar_tap_scroll_test.dart
flutter test test/features/experiments/presentation/protocol_editor_test.dart test/features/plates/presentation/plate_navigation_test.dart test/features/attachments/experiment_attachments_screen_test.dart
```

## Don’t touch · 변경 제외

Android·웹의 기본 컨트롤러, 내부 96-well 축과 모달, 기존 dispose 순서. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:49
  final _scroll = ScrollController();

// lib/features/attachments/presentation/experiment_attachments_screen.dart:53
    _scroll.dispose();

// lib/features/attachments/presentation/experiment_attachments_screen.dart:342
      child: Scaffold(

// lib/features/attachments/presentation/experiment_attachments_screen.dart:359-360
            child: ListView(
                controller: _scroll,
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:180
  final _mobileScroll = ScrollController();

// lib/features/experiments/presentation/experiment_detail_screen.dart:283
    _mobileScroll.dispose();

// lib/features/experiments/presentation/experiment_detail_screen.dart:322
      child: Scaffold(

// lib/features/experiments/presentation/experiment_detail_screen.dart:390-393
                  child: ListView(
                    key: PageStorageKey('experiment-section-$_section'),
                    controller: _mobileScroll,
                    keyboardDismissBehavior:
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:26
  final _scroll = ScrollController();

// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:59
    _scroll.dispose();

// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:236
  Widget _mobileEditor(bool editable) => Scaffold(

// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:255-257
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:160
  final _mobileScroll = ScrollController();

// lib/features/plates/presentation/plate_editor_screen.dart:209
    _mobileScroll.dispose();

// lib/features/plates/presentation/plate_editor_screen.dart:477
      child: Scaffold(

// lib/features/plates/presentation/plate_editor_screen.dart:538-539
                      : ListView(
                          controller: _mobileScroll,
```

### `lib/features/plates/presentation/widgets/plate_grid.dart`

```dart
// lib/features/plates/presentation/widgets/plate_grid.dart:100-101
  final _horizontalScroll = ScrollController();
  final _verticalScroll = ScrollController();

// lib/features/plates/presentation/widgets/plate_grid.dart:911-914
        child: SingleChildScrollView(
            key: const ValueKey('plate-vertical-scroll'),
            controller: _verticalScroll,
            physics: fit ? const NeverScrollableScrollPhysics() : null,

// lib/features/plates/presentation/widgets/plate_grid.dart:935-938
                    child: SingleChildScrollView(
                        key: const ValueKey('plate-horizontal-scroll'),
                        controller: _horizontalScroll,
                        scrollDirection: Axis.horizontal,
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:1910
  final _scrollController = ScrollController();

// lib/features/experiments/presentation/experiments_home_screen.dart:2021-2024
                child: SingleChildScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
```
