# 6. 숫자 가독성 개선

> 6단계 · 숫자와 시각 읽기 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/format-numbers-for-humans
- **Needs new dependency** intl ^0.20.2. 지역별 정수 표기를 지원한다.

## Why · 사용자에게 미치는 영향

목록 건수와 예정 시간은 커질수록 자릿수를 세기 어렵다. 반면 결과값의 소수 자릿수나 지수는 측정 기록의 일부이므로 표시 변환 범위를 명확히 한다.

## The fix · 목표 동작

lib/shared/presentation/display_number.dart에 표시 전용 함수를 추가한다. 공유 문자열 생성 함수 안에서도 호출할 수 있게 기기 locale을 사용한다.

```dart
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

String displayCount(int count) {
  if (!isNativeMobile) return count.toString();
  final requested = WidgetsBinding.instance.platformDispatcher.locale.toString();
  final locale = Intl.verifiedLocale(requested, NumberFormat.localeExists,
      onFailure: (_) => 'ko_KR');
  return NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 0)
      .format(count);
}
// 기존 summary 안에서
return '$scope ${displayCount(count)}건 / 전체 ${displayCount(total)}건';
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_format_numbers_for_humans_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. pubspec.yaml에 intl을 직접 선언한다. 이미 있으면 중복 추가하지 않는다. 미지원 locale에는 ko_KR 형식으로 대체한다.
3. 계정 검색 요약·상태 메뉴·빈 화면, 첨부 및 휴지통 수, 실험 완료 점검과 단계 진행·관찰·실행 이력의 집계치를 displayCount로 감싼다. 화면을 그리기 직전까지 int를 유지한다.
4. 예정 시간은 노트, 단계 구성 편집, 이전 기록의 남은 시간 및 읽기 전용 이력 표시에서 처리한다. 분 입력칸의 controller에는 구분자를 넣지 않는다. 백업 수량은 안내 문구만 바꾼다.
5. 최대 96칸인 well 수와 식별자는 기존대로 둔다. 단위가 있는 파일 크기는 기존 환산과 소수 1자리 규칙을 유지한다.

## Check it · 완료 기준

- [ ] ko_KR과 en_US에서 0, 999, 1000, 43200은 각각 0, 999, 1,000, 43,200이다. de_DE에서는 1.000과 43.200이다.
- [ ] 검색·정렬·필터가 동일하고 예정 시간 편집칸에 43200이 들어간다. 입력·백업·내보내기 값에 지역 구분자가 섞이지 않는다.
- [ ] 지수, 음수 측정값, ID와 well 좌표는 원문 그대로다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'displayCount(' lib/features/cloud/plate_cloud_screen.dart
flutter test test/app/mobile_format_numbers_for_humans_test.dart
flutter test test/features/cloud/lifecycle_lists_test.dart test/features/reminders/task_timer_ui_test.dart test/shared/models/cell_number_test.dart
```

## Don’t touch · 변경 제외

과학 수치, 세포 수 표기, 라운드 번호, 식별 코드, HH:mm:ss, 파일 원문과 파서. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `pubspec.yaml`

```yaml
# pubspec.yaml:9-15
dependencies:
  flutter:
    sdk: flutter
  crypto: ^3.0.7
  file_picker: ^11.0.2
  http: ^1.6.0
  path_provider: ^2.1.5
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:62-64
  String summary(String query, int count, int total) {
    final scope = query.isNotEmpty ? '검색 결과' : label;
    return '$scope $count건 / 전체 $total건';

// lib/features/cloud/plate_cloud_screen.dart:101
                    '${choice.label}  ${matches.where(choice.includes).length}'),

// lib/features/cloud/plate_cloud_screen.dart:162-163
                ? '보관함에서 보기 (${matches.length})'
                : '전체 상태에서 보기 (${matches.length})')),
```

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:173-179
        if (count > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
                liveRegion: true,
                child: Text(filter.summary(query, count, experiments.length),
                    style: theme.textTheme.bodySmall)),
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:389
                    '첨부 ${_items.length}개 · ${_size(_items.fold(0, (sum, a) => sum + a.byteLength))}',

// lib/features/attachments/presentation/experiment_attachments_screen.dart:481
                Text('휴지통 · ${data.removed.length}개',

// lib/features/attachments/presentation/experiment_attachments_screen.dart:502-505
    ? '$bytes B'
    : bytes < 1024 * 1024
        ? '${(bytes / 1024).toStringAsFixed(1)} KB'
        : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
```

### `lib/features/experiments/presentation/experiment_completion_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_completion_screen.dart:156
                : '${review.issues.length}개 항목을 확인해 주세요',

// lib/features/experiments/presentation/experiment_completion_screen.dart:164
                '단계 완료 ${tasks.where((t) => t.isCompleted).length}/${tasks.length}개'),
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:353
                      '사진·원본 파일 (${_persistedExperiment.attachments.length})',

// lib/features/experiments/presentation/experiment_detail_screen.dart:816
                  '사진·원본 파일 (${_persistedExperiment.attachments.length})')),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2243
                          '$completedCount/${tasks.length} 완료${skippedCount == 0 ? '' : ' · $skippedCount 생략'}',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2310
          Text('관찰 메모 ${task.observations.length}건'),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2377
                      : '진행 중 ${running.length}개 단계',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2433
    final label = count == 0 ? '관찰 메모' : '관찰 메모 $count건';

// lib/features/experiments/presentation/experiment_detail_screen.dart:2516
            child: Text('실행 이력 ${task.executionHistory.length}건')),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2582
        ? '예정 $minutes분'
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:548
                        Text('확인할 단계 · ${urgent.length}개',

// lib/features/experiments/presentation/experiments_home_screen.dart:567
                                  : '나머지 ${urgent.length - 3}개 단계 보기')),

// lib/features/experiments/presentation/experiments_home_screen.dart:1037
        ? '템플릿 ${backup.templates.length}개'

// lib/features/experiments/presentation/experiments_home_screen.dart:1045
          '실험 ${backup.experiments.length}개 · Plate ${backup.plates.length}개 · 첨부 ${backup.attachmentCount}개 · $templateMessage\n\n'

// lib/features/experiments/presentation/experiments_home_screen.dart:1083
          '실험 ${backup.experiments.length}개와 Plate ${backup.plates.length}개를 복원했습니다. $templateMessage',

// lib/features/experiments/presentation/experiments_home_screen.dart:1478
                ? '사용자 템플릿 ${preview.templates.length}개 포함'

// lib/features/experiments/presentation/experiments_home_screen.dart:1511
                  '실험 ${preview.experiments.length} · Plate ${preview.plates.length}',

// lib/features/experiments/presentation/experiments_home_screen.dart:1728-1731
        ? '$minutes분 초과'
        : remaining == Duration.zero
            ? '예정 종료 시각'
            : '$minutes분 후 예정 종료';
```

### `lib/features/experiments/presentation/widgets/experiment_revision_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:58
              '예정: ${task.plannedMinutes == null ? '미지정' : '${task.plannedMinutes}분'} / 알림 설정: ${task.reminderEnabled ? '켜짐' : '꺼짐'}',
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:301
                                            '예정 시간 ${_tasks[i].plannedMinutes == null ? '미지정' : '${_tasks[i].plannedMinutes}분'} · 알림 ${_tasks[i].reminderEnabled ? '켜짐' : '꺼짐'}'),
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:190
        Text('변경 기록 ${details.length}건',
```

### `lib/features/plates/presentation/plate_recovery_review.dart`

```dart
// lib/features/plates/presentation/plate_recovery_review.dart:167
                          Text('이 기기에 Plate 초안 ${_recoveries.length}개가 있습니다.')),

// lib/features/plates/presentation/plate_recovery_review.dart:287
              '미저장 입력 복구 · ${choice.length}칸 · ${choice.join(', ')}');
```

### `lib/features/plates/presentation/widgets/exclusion_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:87
                              Text('제외·해제 이력 ${events.length}건'),

// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:109
                                  '측정값 있는 well 사용 수: 현재 ${comparison.current.includedWellCount}개 → 가상 ${comparison.hypothetical.includedWellCount}개'),
```

### `lib/features/reminders/presentation/task_timer_settings.dart`

```dart
// lib/features/reminders/presentation/task_timer_settings.dart:39-40
      setState(() => _error = widget.canScheduleReminder
          ? '1~43200분의 정수를 입력하세요. 알림에는 예정 시간이 필요합니다.'
```

### `lib/shared/presentation/observation_editor.dart`

```dart
// lib/shared/presentation/observation_editor.dart:109
        Text(entry.recordedAt.toLocal().toString().split('.').first,
```

### `lib/features/experiments/presentation/widgets/experiment_result_summary.dart`

```dart
// lib/features/experiments/presentation/widgets/experiment_result_summary.dart:83
                            title: Text('미입력 위치 ${missing.length}칸'),

// lib/features/experiments/presentation/widgets/experiment_result_summary.dart:96
                            label: Text('미입력 ${missing.length}칸 채우기'),
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:187
                Text('${wells.length} / ${before.wells.length}칸',
```
