# 8. 실험 타이머 숫자 흔들림 방지

> 6단계 · 숫자와 시각 읽기 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/tabular-figures
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

실행 탭의 초 단위 경과·남은 시간과 홈의 분 단위 안내는 숫자가 계속 교체된다. 기기 글꼴에 따라 1과 8의 폭 차이가 생길 수 있으므로 라벨 위치로 검증한다.

## The fix · 목표 동작

lib/shared/presentation/timer_text.dart의 스타일 함수로 기존 색과 굵기를 유지한 채 숫자 기능만 추가한다.

```dart
import 'dart:ui' show FontFeature;

TextStyle stableDigits(TextStyle base) {
  if (!isNativeMobile) return base;
  return base.copyWith(fontFeatures: [
    ...?base.fontFeatures,
    const FontFeature.tabularFigures(),
  ]);
}
// 기존 스타일이 없는 _runningLabel의 Text 속성
style: stableDigits(DefaultTextStyle.of(context).style),
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_tabular_figures_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. experiment_detail_screen.dart의 _deadlineLabel에 있는 오류 색상 TextStyle을 stableDigits로 감싸고 _runningLabel에도 같은 함수를 쓴다. 시간 계산과 ticker는 유지한다.
3. 이전 기기 홈의 _HomeDeadlineCard와 비교표·연속 결과의 독립 진행 수에 적용한다. 매초 바뀌지 않는 설명 문장과 라벨은 제외한다.
4. 정렬 대상 숫자의 실제 폭을 기기 글꼴로 측정한다. 미지원 글꼴에서는 해당 영역만 가장 긴 같은 자릿수 문자열 폭으로 예약한다. 가로 공간이 부족하면 줄바꿈을 허용한다.

## Check it · 완료 기준

- [ ] 11:11과 18:58 등 자릿수가 같은 표시의 폭을 비교한다. 지원 글꼴에서 차이는 1 논리 픽셀 이하다.
- [ ] 59:59에서 1:00:00으로 넘어갈 때와 시간 초과 상태에서 글자 잘림이 없다. 진행 중 색과 초과 색이 유지된다.
- [ ] 페이지를 떠나면 기존 ticker가 정리되며 추가 타이머를 만들지 않는다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'stableDigits(' lib/features/experiments/presentation/experiment_detail_screen.dart
flutter test test/app/mobile_tabular_figures_test.dart
flutter test test/features/reminders/task_timer_ui_test.dart test/features/plates/presentation/round_comparison_test.dart
```

## Don’t touch · 변경 제외

전역 글꼴, 시간 계산과 알림 예약, 저장된 시각 및 소수 정밀도. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:2202-2207
      (task) => task.startedAt != null && !task.isFinished,
    );
    if (hasRunningTask && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });

// lib/features/experiments/presentation/experiment_detail_screen.dart:2313
        _deadlineLabel(task),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2399
                  _deadlineLabel(widget.tasks[index]),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2576-2590
  Widget _deadlineLabel(ExperimentTask task) {
    final minutes = task.plannedMinutes;
    if (minutes == null) return const Text('예정 시간 없음');
    final due = task.dueAt;
    final remaining = due?.difference(DateTime.now());
    final text = due == null || task.isCompleted
        ? '예정 $minutes분'
        : '${_dateTimeLabel(due.toLocal())} 예정 · ${remaining!.isNegative ? '${_durationLabel(-remaining)} 초과' : '${_durationLabel(remaining)} 남음'}';
    return Text(
        widget.canScheduleReminders
            ? '$text · ${task.reminderEnabled ? '알림 설정' : '알림 꺼짐'}'
            : text,
        style: TextStyle(
            color: !task.isFinished && (remaining?.isNegative ?? false)
                ? Theme.of(context).colorScheme.error

// lib/features/experiments/presentation/experiment_detail_screen.dart:2704-2709
  Widget? _runningLabel(ExperimentTask task) {
    final startedAt = task.startedAt;
    if (startedAt == null) return null;
    return Text(
      '${_dateTimeLabel(startedAt)} 시작 · ${_durationLabel(DateTime.now().difference(startedAt))} 경과',
    );

// lib/features/experiments/presentation/experiment_detail_screen.dart:2731-2739
String _durationLabel(Duration duration) {
  final safeSeconds = duration.isNegative ? 0 : duration.inSeconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}'
      : '${twoDigits(minutes)}:${twoDigits(seconds)}';
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:137
      _deadlineTicker = Timer.periodic(const Duration(seconds: 30), (_) {

// lib/features/experiments/presentation/experiments_home_screen.dart:1726-1731
    final minutes = (remaining.inMilliseconds.abs() / 60000).ceil();
    final timing = overdue
        ? '$minutes분 초과'
        : remaining == Duration.zero
            ? '예정 종료 시각'
            : '$minutes분 후 예정 종료';

// lib/features/experiments/presentation/experiments_home_screen.dart:1741
          title: Text('${task.title} · $timing'),
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:187-188
                Text('${wells.length} / ${before.wells.length}칸',
                    style: theme.textTheme.labelMedium),
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:480
        : Text('이번 입력: 저장 ${_savedWells.length}개 · 건너뜀 ${_skipped.length}개',

// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:487
            ? '선택한 ${_selection.length}개 well만 입력합니다. 선택하지 않은 well은 이동·저장 대상에 포함되지 않습니다.'

// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:498
                label: Text('선택한 ${_selection.length}개만'),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:3708
          '${series.role.label} · ${series.resultUnit} · n=${series.replicateCount} · ${series.includedWellLabels.join(', ')}',

// lib/features/plates/presentation/plate_editor_screen.dart:3770
            '분석 제외 ${series.excludedCount}개 · ${series.excludedWellLabels.join(', ')}',

// lib/features/plates/presentation/plate_editor_screen.dart:4133
                              ? '$selectedCount개 well 선택됨 · $selectionLabel'
```
