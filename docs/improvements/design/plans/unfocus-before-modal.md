# 19. 팝업을 열기 전 키보드 자동 닫기

> 1단계 · 키보드와 입력 흐름 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/unfocus-before-modal
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

설명이나 실제 시각을 편집하다가 날짜 선택기를 열면 닫은 뒤 이전 입력창으로 포커스가 돌아올 수 있다. 잘못 입력한 값을 다시 고치는 경우와 입력을 마친 경우를 구분해야 한다.

## The fix · 목표 동작

모달 열기가 확정된 직후에만 공통 함수를 호출한다. 내부 폼을 자동 활성화하는 동작과 명시적인 오류 복귀는 유지한다.

```dart
void dismissMobileInput() {
  if (isNativeMobile) FocusManager.instance.primaryFocus?.unfocus();
}

// _AttachmentEditorState._pickTime
  Future<void> _pickTime() async {
    final initial = _observedAt?.toLocal() ?? DateTime.now();
    dismissMobileInput();
    final date = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(initial.year < 1900 ? initial.year : 1900),
        lastDate: DateTime(initial.year > 2200 ? initial.year : 2200, 12, 31));
    if (date == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time != null && mounted) {
      setState(() => _observedAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute)
              .toUtc());
    }
  }
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_unfocus_before_modal_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. lib/shared/presentation/mobile_input.dart에 함수를 둔다. 첨부 _pickTime과 실제 시각 _pick에서는 날짜 선택 직전에 한 번 호출한다. 날짜 취소 시 시간 선택기를 열지 않으며 두 await 사이의 mounted 확인을 유지한다.
3. showWorkspaceForm 모바일 분기와 _showTool 모바일 분기에서 공통 처리한다. 이 경로를 거치지 않는 노트의 취소·보관·타이머, 입력창의 폐기·초기화·덮어쓰기 확인은 showDialog 직전에 호출한다.
4. 연결 대상, 실험 유형·상태, 조건 편집 방식과 단위, 첫 행 해석 드롭다운 및 기존 조건 팝업은 onTap에 연결한다. 기존 콜백은 유지한다. 이미 unfocus하는 창과 드롭다운은 중복 호출하지 않는다.
5. 결과 연속 입력에서 확인을 취소하면 편집 중이던 값 또는 단위 필드만 복귀시킨다. 저장 성공 후에는 원래의 다음 well 포커스 로직에 맡긴다.

## Check it · 완료 기준

- [ ] 첨부 설명 → 날짜 취소, 날짜 선택 → 시간 취소, 둘 다 확인 시 키보드가 재등장하지 않는다. 취소 시 시각·설명은 보존된다.
- [ ] 단계 시각 필드에서 열기 전 조합 중인 한글, 미저장 폐기 취소, 일괄 덮어쓰기 취소를 확인한다. 창 하나만 닫히고 포커스가 뒤 화면으로 새지 않는다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'dismissMobileInput()' lib/features/attachments/presentation/experiment_attachments_screen.dart
flutter test test/app/mobile_unfocus_before_modal_test.dart
flutter test test/features/reminders/task_action_save_test.dart test/features/plates/presentation/well_record_safety_test.dart
```

## Don’t touch · 변경 제외

저장·복구 판단, 시스템 뒤로가기 처리, 오류 발생 시 해당 필드로 복귀하는 requestFocus. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:570
    final discard = await showDialog<bool>(

// lib/features/attachments/presentation/experiment_attachments_screen.dart:626-641
  Future<void> _pickTime() async {
    final initial = _observedAt?.toLocal() ?? DateTime.now();
    final date = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(initial.year < 1900 ? initial.year : 1900),
        lastDate: DateTime(initial.year > 2200 ? initial.year : 2200, 12, 31));
    if (date == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time != null && mounted) {
      setState(() => _observedAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute)
              .toUtc());
    }
  }

// lib/features/attachments/presentation/experiment_attachments_screen.dart:675
                    DropdownButtonFormField<AttachmentScope>(
```

### `lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:81
      final discard = await showDialog<bool>(

// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:101-103
  Future<void> _pick(
      TextEditingController controller, DateTime? original) async {
    DateTime? current;

// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:112
    final date = await showDatePicker(

// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:118
    final time = await showTimePicker(
```

### `lib/shared/presentation/workspace_form.dart`

```dart
// lib/shared/presentation/workspace_form.dart:8-12
Future<T?> showWorkspaceForm<T>(
  BuildContext context, {
  required bool desktop,
  required String title,
  required WidgetBuilder builder,

// lib/shared/presentation/workspace_form.dart:22
        : showDialog<T>(
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:514
        initialValue: _experimentType,

// lib/features/experiments/presentation/experiment_detail_screen.dart:549
        initialValue: _status,

// lib/features/experiments/presentation/experiment_detail_screen.dart:1003-1004
    FocusManager.instance.primaryFocus?.unfocus();
    final action = await showDialog<_ExperimentExitAction>(

// lib/features/experiments/presentation/experiment_detail_screen.dart:1359
    final discard = await showDialog<bool>(

// lib/features/experiments/presentation/experiment_detail_screen.dart:1725
    final confirmed = await showDialog<bool>(

// lib/features/experiments/presentation/experiment_detail_screen.dart:1755
    final confirmed = await showDialog<bool>(

// lib/features/experiments/presentation/experiment_detail_screen.dart:2564
    final updated = await showDialog<ExperimentTask>(
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:1961
      final discard = await showDialog<bool>(
```

### `lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart:46
      final discard = await showDialog<bool>(
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:73
      final discard = await showDialog<bool>(

// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:148-149
    FocusManager.instance.primaryFocus?.unfocus();
    final remove = await showDialog<bool>(
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:39
      final discard = await showDialog<bool>(
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:1151-1154
  Future<T?> _showTool<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    String? title,

// lib/features/plates/presentation/plate_editor_screen.dart:2756
    FocusManager.instance.primaryFocus?.unfocus();

// lib/features/plates/presentation/plate_editor_screen.dart:2799
      final confirmed = await showDialog<bool>(

// lib/features/plates/presentation/plate_editor_screen.dart:2910
      DropdownButtonFormField<MatrixHeaderMode>(

// lib/features/plates/presentation/plate_editor_screen.dart:4376
      final discard = await showDialog<bool>(

// lib/features/plates/presentation/plate_editor_screen.dart:4920
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),

// lib/features/plates/presentation/plate_editor_screen.dart:5601
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:228
      final discard = await showDialog<bool>(

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:255
    final clear = await showDialog<bool>(
```

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:245
      final discard = await showDialog<bool>(

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:272
    final clear = await showDialog<bool>(

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:431-432
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showDialog<double>(

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:517
            DropdownButtonFormField<String>(
```

### `lib/features/plates/presentation/widgets/condition_edit_action.dart`

```dart
// lib/features/plates/presentation/widgets/condition_edit_action.dart:11
    DropdownButtonFormField<ConditionEditAction>(
```

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:93
            : PopupMenuButton<T>(
```

### `lib/features/plates/presentation/widgets/measured_condition_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/measured_condition_review_screen.dart:38
      final discard = await showDialog<bool>(
```

### `lib/features/plates/presentation/widgets/medium_change_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/medium_change_sheet.dart:168
      final discard = await showDialog<bool>(
```

### `lib/features/plates/presentation/widgets/result_overwrite_dialog.dart`

```dart
// lib/features/plates/presentation/widgets/result_overwrite_dialog.dart:28
  final confirmed = await showDialog<bool>(
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:143
    final discard = await showDialog<bool>(

// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:303
      final discard = await showDialog<bool>(
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:433
    FocusManager.instance.primaryFocus?.unfocus();

// lib/features/cloud/plate_cloud_screen.dart:1000
    final discard = await showDialog<bool>(

// lib/features/cloud/plate_cloud_screen.dart:1054
      final accept = await showDialog<bool>(
```
