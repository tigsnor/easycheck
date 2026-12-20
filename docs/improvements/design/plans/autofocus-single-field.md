# 11. 단일 입력창 자동 활성화

> 1단계 · 키보드와 입력 흐름 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/autofocus-single-field
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

예정 시간이 유일한 입력인 경우 폼을 열고 다시 탭해야 한다. 환산 창도 입력은 하나지만 기존 값과 주의문을 확인해야 한다.

## The fix · 목표 동작

자동 포커스의 첫 적용 대상은 알림 스위치가 없는 예정 시간 창이다. 환산은 항상 빈 입력으로 열리며 사용자가 입력할 때까지 값은 바꾸지 않는다.

```dart
// TaskTimerSettings 안의 기존 TextField 속성
autofocus: isNativeMobile && !widget.canScheduleReminder,
textInputAction: mobileDone,
// SeedingConversionDialog 안의 별도 TextField 속성
autofocus: isNativeMobile,
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_autofocus_single_field_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. task_timer_settings.dart의 task-planned-minutes에 첫 두 속성을 넣는다. 숫자 키패드에 완료 키가 없어도 기존 적용 버튼을 유지한다.
3. seeding_conversion_dialog.dart의 seeding-volume-input에 마지막 속성을 넣는다. 실기기에서 입력 시 설명과 환산 결과를 모두 볼 수 있을 때만 유지한다.
4. 변경 사유와 새 회차는 안내·확인 항목이 먼저다. 자동 포커스를 확대하지 않는다. 관찰 메모의 기존 포커스는 그대로 둔다.

## Check it · 완료 기준

- [ ] 계정 실험에서 예정 시간 창을 열자마자 입력할 수 있다. 기존 분 값은 유지되며 취소·해제·적용은 구분된다.
- [ ] 로컬 알림 스위치가 있는 경우 키보드가 자동으로 뜨지 않는다. 파종 부피는 취소할 때 원래 입력이 그대로이고 반영은 버튼으로만 이뤄진다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'autofocus: isNativeMobile' lib/features/reminders/presentation/task_timer_settings.dart
flutter test test/app/mobile_autofocus_single_field_test.dart
flutter test test/features/reminders/task_timer_ui_test.dart test/features/plates/presentation/seeding_conversion_test.dart
```

## Don’t touch · 변경 제외

로그인, 검색, 데이터 변경을 동반하는 자동 제출, 단계 시작·완료 로직. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/reminders/presentation/task_timer_settings.dart`

```dart
// lib/features/reminders/presentation/task_timer_settings.dart:51-59
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${widget.task.title} 예정 시간'),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              key: const ValueKey('task-planned-minutes'),
              controller: _minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(

// lib/features/reminders/presentation/task_timer_settings.dart:63
          if (widget.canScheduleReminder) ...[
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:2563-2569
  Future<void> _configureTimer(int index) async {
    final updated = await showDialog<ExperimentTask>(
        context: context,
        builder: (_) => TaskTimerSettings(
              task: widget.tasks[index],
              canScheduleReminder: widget.canScheduleReminders,
            ));
```

### `lib/features/plates/presentation/widgets/seeding_conversion_dialog.dart`

```dart
// lib/features/plates/presentation/widgets/seeding_conversion_dialog.dart:36-51
    return AlertDialog(
      title: const Text('파종 부피로 환산'),
      scrollable: true,
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('입력: ${CellNumber.format(widget.quantity)} ${widget.unit}'),
            const SizedBox(height: 12),
            TextField(
                key: const ValueKey('seeding-volume-input'),
                controller: _volume,
                keyboardType: TextInputType.text,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    labelText: 'well당 파종 부피 (µL)',

// lib/features/plates/presentation/widgets/seeding_conversion_dialog.dart:69-73
        FilledButton(
            key: const ValueKey('apply-seeding-conversion'),
            onPressed:
                value == null ? null : () => Navigator.pop(context, value),
            child: const Text('입력칸에 반영')),
```

### `lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_change_review_screen.dart:93-97
      TextField(
          key: const ValueKey('protocol-change-reason'),
          controller: _reason,
          focusNode: _focus,
          autofocus: widget.desktop,
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:110-116
            TextField(
                key: _field,
                controller: _reason,
                focusNode: _focus,
                autofocus: widget.desktop,
                minLines: 1,
                maxLines: 3,
```

### `lib/features/plates/presentation/measurement_rounds.dart`

```dart
// lib/features/plates/presentation/measurement_rounds.dart:100-109
                    TextField(
                      key: const ValueKey('round-name'),
                      maxLength: 60,
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(RegExp(r'[\r\n\t]'))
                      ],
                      decoration: InputDecoration(
                        errorText: tooLong ? '회차 이름을 더 짧게 입력해 주세요.' : null,
                        labelText: '회차 이름 (선택)',
                        hintText: '예) 오후 측정',
```

### `lib/shared/presentation/observation_editor.dart`

```dart
// lib/shared/presentation/observation_editor.dart:54-58
                    TextField(
                      key: const ValueKey('observation-input'),
                      autofocus: true,
                      minLines: 2,
                      maxLines: 5,
```
