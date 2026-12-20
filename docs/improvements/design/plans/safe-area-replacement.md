# 2. 화면 하단 여백 최적화

> 5단계 · 스크롤과 기기별 접근성 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/safe-area-replacement
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

일부 화면은 SafeArea 밖으로 스크롤할 수 없고 마지막 간격이 고정이다. 실제 버튼 가림은 아직 재현하지 않았으므로 먼저 시스템 하단 영역과 마지막 항목의 위치를 측정한다.

## The fix · 목표 동작

기기 하단까지 닿는 페이지에서만 바깥 SafeArea의 bottom을 false로 두고 목록 내부에서 최소 여백과 시스템 하단 중 큰 값을 쓴다. 측면과 상단의 보호는 유지한다.

```dart
double listEnd(BuildContext context, double minimum) {
  if (!isNativeMobile) return minimum;
  final inset = MediaQuery.viewPaddingOf(context).bottom;
  return inset > minimum ? inset : minimum;
}
// _MobileWorkspace의 SafeArea에는 bottom: !isNativeMobile
// ListView.builder 안
padding: EdgeInsets.fromLTRB(16, 4, 16, listEnd(context, 32)),
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_safe_area_replacement_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. lib/shared/presentation/mobile_list_padding.dart에 listEnd를 둔다. mobile_workspace.dart는 최소 32, 첨부 목록과 프로토콜 편집·실행 이력은 16, 노트 이력·변경 검토·프리셋·완료 점검·Plate 변경 상세는 20을 유지한다.
3. 이전 기기 기록의 목록은 기존 96, 최근 삭제는 16, 구버전 서버 목록과 값 입력은 각각 16·20을 쓴다. 하단까지 닿는 제외 이력은 두 목록 모두 16으로 확인한다. 해당 스크롤 분기만 SafeArea의 아래쪽을 대체한다.
4. Plate 본문은 하단 작업 바가 없는 읽기 전용일 때만 기존 96을 최소값으로 사용한다. 설계·실행·결과 요약과 고정 하단 바가 있는 화면은 바가 이미 안전 영역을 차지하므로 중복 추가하지 않는다.
5. 로그인·편집 시트·복구 대화상자처럼 상위에서 안전 영역과 키보드를 처리하는 경로는 기존 구조를 우선 검증한다. viewInsets.bottom에 시스템 바를 다시 더하지 않는다.

## Check it · 완료 기준

- [ ] 하단 인셋 0, 16, 34, 48에서 홈 마지막 카드와 첨부 휴지통의 끝 여백이 각각 max(기존 최소값, 인셋)이다. 마지막 삭제·복구 버튼을 터치할 수 있다.
- [ ] Android 3버튼 및 제스처, iPhone 홈 인디케이터에서 마지막 항목과 고정 버튼이 겹치지 않는다.
- [ ] 키보드를 열고 닫아도 빈 여백이 두 배가 되지 않는다. 새로고침을 위해 아래로 당기는 동작과 하단 바 높이는 유지된다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'listEnd(context, 32)' lib/features/cloud/mobile_workspace.dart
flutter test test/app/mobile_safe_area_replacement_test.dart
flutter test test/features/cloud/account_usability_test.dart test/features/attachments/experiment_attachments_screen_test.dart test/features/plates/presentation/plate_navigation_test.dart
```

## Don’t touch · 변경 제외

상단 노치·좌우 보호, 고정 내비게이션, 키보드 viewInsets, 시스템 UI 모드. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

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
