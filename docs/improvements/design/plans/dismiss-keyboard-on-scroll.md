# 9. 스크롤 시 키보드 자동 숨김

> 1단계 · 키보드와 입력 흐름 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/dismiss-keyboard-on-scroll
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

세포·배지 입력 화면은 높이에 따라 스크롤 구조가 두 가지다. 한쪽만 바꾸면 키보드를 띄우거나 가로로 회전할 때 동작이 달라진다.

## The fix · 목표 동작

세포·배지 입력 시트의 두 가지 레이아웃을 공통 함수로 감싼다. Flutter의 기본 onDrag는 중첩된 가로 목록의 드래그에도 반응할 수 있다. mobileFormScroll은 가장 바깥 세로 본문의 직접 드래그만 처리한다. 자동 오류 위치 이동과 내부 스크롤은 그대로 둔다.

```dart
// ConditionEntrySheet.build에서 SafeArea로 구성한 form에 적용
return mobileFormScroll(form);
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_dismiss_keyboard_on_scroll_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. condition_editor_panel.dart에서 짧은 화면의 전체 스크롤과 일반 화면의 Flexible 본문을 모두 수정한다. 헤더, 하단 적용 버튼과 viewInsets 계산은 그대로 둔다.
3. medium_change_sheet.dart, experiment_attachments_screen.dart의 편집 본문, experiment_completion_screen.dart의 checks, 두 프로토콜 화면, 측정 조건 정정에 같은 처리를 적용한다. 단계 예정 시간은 단일 입력으로 onDrag를 사용한다.
4. plate_cloud_screen.dart의 로그인과 구버전 측정값 편집, experiments_home_screen.dart의 백업 복원 외부 스크롤을 처리한다. 내부 백업 안내와 가로 선택 목록에는 넣지 않는다.
5. WorkspaceForm과 파종 부피 대화상자는 AlertDialog가 스크롤을 소유한다. 모바일에서만 mobileFormScroll로 감싼다.
6. 기존 실험 노트·홈·새 실험·_MobilePlateForm의 onDrag를 기준으로 비교한다. 연속 결과 입력은 포커스 보존용으로 분리한다.

## Check it · 완료 기준

- [ ] 키보드 높이 300으로 세포·배지 입력 후 양쪽 레이아웃에서 80px 세로 드래그하면 포커스가 해제되고 텍스트와 선택 범위가 유지된다.
- [ ] 가로 조건 스크롤, 입력칸 안에서 커서 이동, 자동 오류 위치 이동은 키보드를 닫지 않는다. 결과 연속 입력 시 다음 칸이 계속 활성화된다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'mobileFormScroll(form)' lib/features/plates/presentation/widgets/condition_editor_panel.dart
flutter test test/app/mobile_dismiss_keyboard_on_scroll_test.dart
flutter test test/features/plates/presentation/assay_condition_sheet_test.dart test/features/plates/presentation/sequential_result_sheet_test.dart
```

## Don’t touch · 변경 제외

전역 스크롤 정책, 96-well 그리드, 연속 결과 시트, 여러 줄 텍스트 자체의 스크롤. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:233-238
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxHeight < 170 + 90 * scale) {
              return SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [header, child, footer]));

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:243
              Flexible(child: SingleChildScrollView(child: child)),
```

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:576
      child: ConditionEntrySheet(
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:508
      child: ConditionEntrySheet(
```

### `lib/features/plates/presentation/widgets/medium_change_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/medium_change_sheet.dart:395-398
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:650-652
          child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
```

### `lib/features/experiments/presentation/experiment_completion_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_completion_screen.dart:270-272
      final checks = ListView(
        primary: false,
        padding: const EdgeInsets.all(20),
```

### `lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart:147-148
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:255-257
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
```

### `lib/features/plates/presentation/widgets/measured_condition_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/measured_condition_review_screen.dart:105
              child: ListView(padding: const EdgeInsets.all(20), children: [
```

### `lib/features/reminders/presentation/task_timer_settings.dart`

```dart
// lib/features/reminders/presentation/task_timer_settings.dart:53-55
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:1376-1377
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 20),
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:724-725
          child: SingleChildScrollView(
            padding: EdgeInsets.all(desktop ? 32 : 16),

// lib/features/cloud/plate_cloud_screen.dart:1099-1101
                      child: ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
```

### `lib/shared/presentation/workspace_form.dart`

```dart
// lib/shared/presentation/workspace_form.dart:47-50
      return AlertDialog(
        scrollable: true,
        title: Text(title),
        content: content,
```

### `lib/features/plates/presentation/widgets/seeding_conversion_dialog.dart`

```dart
// lib/features/plates/presentation/widgets/seeding_conversion_dialog.dart:36-39
    return AlertDialog(
      title: const Text('파종 부피로 환산'),
      scrollable: true,
      content: Column(
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:390-394
                  child: ListView(
                    key: PageStorageKey('experiment-section-$_section'),
                    controller: _mobileScroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:2532-2535
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
```

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:74-77
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:2021-2024
                child: SingleChildScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:687
            child: SingleChildScrollView(
```
