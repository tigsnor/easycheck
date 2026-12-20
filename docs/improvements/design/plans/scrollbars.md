# 13. 긴 화면에 스크롤 위치 표시

> 5단계 · 스크롤과 기기별 접근성 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/scrollbars
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

실험과 첨부가 많을 때 긴 목록에서 현재 위치를 알기 어렵다. 작업 영역을 좁히지 않고 스크롤 중에만 위치를 보여준다.

## The fix · 목표 동작

lib/shared/presentation/mobile_scrollbar.dart에 세로 목록용 함수를 두고 화면별로 감싼다. 기존 컨트롤러를 공유하고 별도 제스처 처리를 추가하지 않는다.

```dart
Widget mobileScrollbar(Widget child, {ScrollController? controller}) {
  if (!isNativeMobile) return child;
  return Scrollbar(
    controller: controller,
    thumbVisibility: false,
    interactive: false,
    notificationPredicate: (n) =>
        n.depth == 0 && n.metrics.axis == Axis.vertical,
    child: child,
  );
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_scrollbars_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 먼저 계정 실험 목록·이전 기기 목록·첨부 목록·노트·Plate 본문에 적용한다. RefreshIndicator 안쪽 실제 세로 목록만 감싼다. _mobileScroll과 _scroll이 있으면 같은 인스턴스를 넘긴다.
3. 프로토콜 편집·비교·이력·완료 점검·제외 이력·정정·복구·분석·회차 비교·결과 미리보기 등 긴 목록에 같은 래퍼를 추가한다. 조건 시트는 실제로 스크롤되는 분기에만 하나를 붙인다. 고정 버튼은 밖에 둔다.
4. 기본 스크롤 표시가 있거나 짧은 시스템 대화상자, 입력칸 자체, 96-well 내부 그리드 및 가로 작업 행은 제외한다. 여러 축이 중첩되면 가장 가까운 외부 본문의 세로 알림만 받는다.

## Check it · 완료 기준

- [ ] 실험 40개와 첨부 30개를 준비해 스크롤할 때 정확히 한 개의 표시가 나타나고 정지 후 사라지는지 확인한다.
- [ ] 조건 목록 가로 이동과 well 드래그는 본문 스크롤 표시를 불필요하게 움직이지 않는다. 필터 전환과 회전 시 복수 ScrollPosition 예외가 없다.
- [ ] 목록 내용이 짧으면 표시가 없고 iOS 상단 이동과 새로고침이 동작한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'mobileScrollbar(' lib/features/cloud/mobile_workspace.dart
flutter test test/app/mobile_scrollbars_test.dart
flutter test test/features/cloud/lifecycle_lists_test.dart test/features/attachments/experiment_attachments_screen_test.dart test/features/plates/presentation/plate_drag_selection_test.dart
```

## Don’t touch · 변경 제외

전역 MaterialApp.scrollBehavior, 데스크톱 자동 스크롤바, 그리드의 수평 Scrollbar, 내부 입력 텍스트. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:48
      body: SafeArea(

// lib/features/cloud/mobile_workspace.dart:74-78
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: 1 + items.length,
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:358-361
        body: SafeArea(
            child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),

// lib/features/attachments/presentation/experiment_attachments_screen.dart:649-652
      child: SafeArea(
          child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
```

### `lib/features/experiments/presentation/experiment_completion_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_completion_screen.dart:252-253
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),

// lib/features/experiments/presentation/experiment_completion_screen.dart:270-272
      final checks = ListView(
        primary: false,
        padding: const EdgeInsets.all(20),

// lib/features/experiments/presentation/experiment_completion_screen.dart:301
          body: SafeArea(child: _body()),
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:366
        bottomNavigationBar: NavigationBar(

// lib/features/experiments/presentation/experiment_detail_screen.dart:385
        body: SafeArea(

// lib/features/experiments/presentation/experiment_detail_screen.dart:390-395
                  child: ListView(
                    key: PageStorageKey('experiment-section-$_section'),
                    controller: _mobileScroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:428-433
              body: SafeArea(
                child: RefreshIndicator(
                  onRefresh: () => _loadExperiments(showLoading: false),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),

// lib/features/experiments/presentation/experiments_home_screen.dart:890-895
                    body: SafeArea(
                        child: deleted.isEmpty
                            ? const Center(child: Text('삭제한 작업이 없습니다.'))
                            : ListView(children: [
                                const Padding(
                                    padding: EdgeInsets.all(16),

// lib/features/experiments/presentation/experiments_home_screen.dart:1376-1377
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 20),

// lib/features/experiments/presentation/experiments_home_screen.dart:2021-2024
                child: SingleChildScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
```

### `lib/features/experiments/presentation/widgets/experiment_revision_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:108-110
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
```

### `lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart:146-148
                body: SafeArea(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:250
        body: SafeArea(

// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:255-257
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
```

### `lib/features/experiments/presentation/widgets/protocol_preset_review_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_preset_review_screen.dart:117-119
      body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:195-198
    return Scaffold(
        appBar: AppBar(title: const Text('단계 실행 이력')),
        body: ListView(
            padding: const EdgeInsets.all(16),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:500
        bottomNavigationBar: plate == null || _readOnly || _isLoading

// lib/features/plates/presentation/plate_editor_screen.dart:531
        body: SafeArea(

// lib/features/plates/presentation/plate_editor_screen.dart:538-541
                      : ListView(
                          controller: _mobileScroll,
                          padding:
                              EdgeInsets.fromLTRB(20, short ? 4 : 20, 20, 96),

// lib/features/plates/presentation/plate_editor_screen.dart:1244-1247
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),

// lib/features/plates/presentation/plate_editor_screen.dart:1371-1374
        return SafeArea(
            child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),

// lib/features/plates/presentation/plate_editor_screen.dart:1445-1447
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),

// lib/features/plates/presentation/plate_editor_screen.dart:2295-2298
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),

// lib/features/plates/presentation/plate_editor_screen.dart:2313-2315
                    body: SafeArea(
                        child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),

// lib/features/plates/presentation/plate_editor_screen.dart:2530-2535
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),

// lib/features/plates/presentation/plate_editor_screen.dart:3202
            child: SingleChildScrollView(
```

### `lib/features/plates/presentation/plate_recovery_review.dart`

```dart
// lib/features/plates/presentation/plate_recovery_review.dart:414-416
                  child: ListView.builder(
                primary: false,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),

// lib/features/plates/presentation/plate_recovery_review.dart:526-529
          child: SafeArea(
              child: Scaffold(
                  appBar: AppBar(title: const Text(title)),
                  body: builder(context)))));
```

### `lib/features/plates/presentation/widgets/analysis_reference_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/analysis_reference_sheet.dart:274-276
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
```

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:227-231
    return SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:235
              return SingleChildScrollView(

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:243
              Flexible(child: SingleChildScrollView(child: child)),
```

### `lib/features/plates/presentation/widgets/exclusion_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:49
      body: SafeArea(

// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:80-81
              ? ListView.builder(
                  padding: const EdgeInsets.all(16),

// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:96-97
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
```

### `lib/features/plates/presentation/widgets/measured_condition_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/measured_condition_review_screen.dart:90-92
          bottomNavigationBar: SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(12),

// lib/features/plates/presentation/widgets/measured_condition_review_screen.dart:104-105
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(20), children: [
```

### `lib/features/plates/presentation/widgets/medium_change_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/medium_change_sheet.dart:392-398
    return SafeArea(
      top: false,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
```

### `lib/features/plates/presentation/widgets/result_import_preview_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:95
      bottomNavigationBar: SafeArea(

// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:114-116
      body: ListView(
        key: const ValueKey('import-preview-scroll'),
        padding: const EdgeInsets.all(16),
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:30
      child: SafeArea(

// lib/features/plates/presentation/widgets/round_comparison.dart:208
          child: ListView.builder(
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:680-688
    return SafeArea(
      top: false,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:722-725
        body: SafeArea(
            child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(desktop ? 32 : 16),

// lib/features/cloud/plate_cloud_screen.dart:905
        body: SafeArea(

// lib/features/cloud/plate_cloud_screen.dart:911
                        ListView(padding: const EdgeInsets.all(16), children: [

// lib/features/cloud/plate_cloud_screen.dart:1094
          body: SafeArea(

// lib/features/cloud/plate_cloud_screen.dart:1099-1100
                      child: ListView(
                          padding: const EdgeInsets.all(20),
```

### `lib/features/plates/presentation/widgets/plate_grid.dart`

```dart
// lib/features/plates/presentation/widgets/plate_grid.dart:911-914
        child: SingleChildScrollView(
            key: const ValueKey('plate-vertical-scroll'),
            controller: _verticalScroll,
            physics: fit ? const NeverScrollableScrollPhysics() : null,

// lib/features/plates/presentation/widgets/plate_grid.dart:931-936
                child: Scrollbar(
                    controller: _horizontalScroll,
                    notificationPredicate: (notification) =>
                        notification.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                        key: const ValueKey('plate-horizontal-scroll'),
```

### `lib/features/reminders/presentation/task_timer_settings.dart`

```dart
// lib/features/reminders/presentation/task_timer_settings.dart:53
        content: SingleChildScrollView(
```

### `lib/shared/presentation/workspace_form.dart`

```dart
// lib/shared/presentation/workspace_form.dart:47-49
      return AlertDialog(
        scrollable: true,
        title: Text(title),
```
