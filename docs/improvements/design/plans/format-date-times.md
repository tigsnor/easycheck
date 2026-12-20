# 14. 날짜 및 시간 표시 방식 통일

> 6단계 · 숫자와 시각 읽기 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/format-date-times
- **Needs new dependency** intl ^0.20.2. DateFormat과 지역별 날짜 데이터에 사용한다.

## Why · 사용자에게 미치는 영향

첨부 시각은 문자열을 잘라 표시하고 다른 화면은 각자 날짜를 조립한다. 기록 시각을 대조할 때는 날짜 순서와 정밀도가 예측 가능해야 한다.

## The fix · 목표 동작

lib/shared/presentation/display_time.dart로 화면 표시만 묶는다. 날짜는 기기 지역의 숫자 날짜, 시각은 24시간제, 이력에는 초를 포함한다.

```dart
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

String displayTime(DateTime? value, String locale,
    {bool seconds = false, String missing = '미기록'}) {
  if (value == null) return missing;
  final date = DateFormat.yMd(locale);
  final format = seconds ? date.add_Hms() : date.add_Hm();
  return format.format(value.toLocal());
}
// main에서 runApp 전에 네이티브 앱만 실행
WidgetsFlutterBinding.ensureInitialized();
await initializeDateFormatting();
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_format_date_times_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. intl이 없으면 직접 추가한다. main을 Future<void> main() async로 만들고 모바일에서만 초기화한다. main을 통하지 않는 위젯 테스트는 setUpAll에서 initializeDateFormatting을 호출한다. 지역 데이터 미지원 시 ko_KR로 대체한다.
3. 기기 locale은 WidgetsBinding.instance.platformDispatcher.locale.toString()으로 읽는다. 모바일일 때만 기존 표시 함수에서 displayTime을 호출한다. 홈, 첨부, 실험 수정, 복구, 단계 예정, 회차 시작, Plate 변경 요약은 분 단위다.
4. 관찰·제외·실행 변경·삭제 이력은 초 단위다. 기존 기록에 소수초까지 보이는 실험 변경 상세는 소수초 원문도 보존한다. 저장 표시줄은 DateFormat.Hm, 템플릿은 yMd만 사용한다. 날짜 없음, 코드, 생성·수정, 기기 현지 표시는 유지한다.
5. 수정 가능한 실제 시각 입력 형식은 파서와 결합되어 있다. 화면용 함수로 바꾸지 않는다. UTC 저장과 백업 파일명, 복구 비교 문자열을 검색해 변경이 없는지 확인한다.

## Check it · 완료 기준

- [ ] 동일 UTC 시각을 한국과 미국 시간대에서 각각 표시한다. 자정을 넘는 경우에도 목록·첨부·이력에 같은 현지 날짜가 나온다.
- [ ] 누락된 생성일에는 기존 코드만 보이고 날짜 없음이 임의의 현재 시각으로 대체되지 않는다. 초와 소수초 원문이 보존된다.
- [ ] 실제 시각을 열고 그대로 저장할 때 타임스탬프가 바뀌지 않는다. 알림 예약 시각도 같다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'displayTime(' lib/features/attachments/presentation/experiment_attachments_screen.dart
flutter test test/app/mobile_format_date_times_test.dart
flutter test test/features/reminders/task_action_save_test.dart test/features/attachments/experiment_attachments_screen_test.dart test/features/plates/presentation/round_comparison_test.dart
```

## Don’t touch · 변경 제외

UTC 저장, 시간대 계산, actualTimeInput과 parseActualTime, 이력 원문·복구 식별자·백업명·서버 요청. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/main.dart`

```dart
// lib/main.dart:5-6
void main() {
  runApp(const EasyCheckApp());
```

### `pubspec.yaml`

```yaml
# pubspec.yaml:9-13
dependencies:
  flutter:
    sdk: flutter
  crypto: ^3.0.7
  file_picker: ^11.0.2
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:29-37
String _experimentSubtitle(CloudExperiment experiment, {bool stacked = false}) {
  final date = (experiment.updatedAt ?? experiment.createdAt)?.toLocal();
  final code = experiment.id.split('-').first;
  if (date == null) return '#$code';
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${date.year}.${two(date.month)}.${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
  final separator = stacked ? '\n' : '  ·  ';
  return '$time ${experiment.updatedAt == null ? '생성' : '수정'}$separator#$code';
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:442-444
                              Text('추가: ${_time(a.addedAt)}'),
                              if (a.observedAt != null)
                                Text('촬영/측정: ${_time(a.observedAt!)}'),

// lib/features/attachments/presentation/experiment_attachments_screen.dart:506
String _time(DateTime time) => time.toLocal().toString().substring(0, 16);

// lib/features/attachments/presentation/experiment_attachments_screen.dart:705
                        : '촬영/측정: ${_time(_observedAt!)}'),
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:1855-1856
                      ? _historyDate(revision.changedAt)
                      : '${_historyDate(revision.changedAt)} · ${revision.reason}',

// lib/features/experiments/presentation/experiment_detail_screen.dart:1865-1869
  static String _historyDate(DateTime value) {
    value = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)} '
        '${twoDigits(value.hour)}:${twoDigits(value.minute)}';

// lib/features/experiments/presentation/experiment_detail_screen.dart:2524-2528
        '생략 · ${m.skipReason}\n${_dateTimeLabel(m.skippedAt!)} 기록',
      if (m.startRecordedAt != null)
        '시작 시각 사후 입력 · ${_dateTimeLabel(m.startRecordedAt!)} 기록',
      if (m.completionRecordedAt != null)
        '완료 시각 사후 입력 · ${_dateTimeLabel(m.completionRecordedAt!)} 기록',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2583
        : '${_dateTimeLabel(due.toLocal())} 예정 · ${remaining!.isNegative ? '${_durationLabel(-remaining)} 초과' : '${_durationLabel(remaining)} 남음'}';

// lib/features/experiments/presentation/experiment_detail_screen.dart:2708
      '${_dateTimeLabel(startedAt)} 시작 · ${_durationLabel(DateTime.now().difference(startedAt))} 경과',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2717
      completedAt == null ? '완료 시각 미기록' : '${_dateTimeLabel(completedAt)} 완료';

// lib/features/experiments/presentation/experiment_detail_screen.dart:2725-2728
String _dateTimeLabel(DateTime timestamp) {
  final value = timestamp.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)} ${twoDigits(value.hour)}:${twoDigits(value.minute)}';
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:902
                                        '삭제: ${entry.deletedAt.toLocal().toString().split('.').first}'),

// lib/features/experiments/presentation/experiments_home_screen.dart:1743
              '${experiment.title}\n예정 종료 ${local.month}/${local.day} ${two(local.hour)}:${two(local.minute)}'),

// lib/features/experiments/presentation/experiments_home_screen.dart:2331-2333
String _backupFileName(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return 'platenote-backup-${value.year}${twoDigits(value.month)}${twoDigits(value.day)}-${twoDigits(value.hour)}${twoDigits(value.minute)}.json';
```

### `lib/features/experiments/presentation/note_recovery.dart`

```dart
// lib/features/experiments/presentation/note_recovery.dart:194
                            : _dateTimeLabel(draft.updatedAt)),

// lib/features/experiments/presentation/note_recovery.dart:356
                      Text('${_dateTimeLabel(draft.updatedAt)} · 이 기기에서 임시 저장'),
```

### `lib/features/experiments/presentation/widgets/experiment_revision_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:17
    String date(DateTime? value) => value?.toLocal().toString() ?? '미기록';

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:20
      '기록 시각: ${date(revision.changedAt)}',

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:45
        '생성: ${date(before.createdAt)}',

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:55
              '시작: ${date(task.startedAt)} / 완료: ${date(task.completedAt)}\n'

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:62
            '${task.title} · 관찰 메모 · ${date(entry.recordedAt)}\n${entry.text}',

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:66-67
                '기록: ${date(record.recordedAt)} · 사유: ${record.reason}\n'
                '시작: ${date(record.startedAt)} / 완료: ${date(record.completedAt)}',

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:77
              '관찰: ${date(attachment.observedAt)} / 등록: ${date(attachment.addedAt)}\n'
```

### `lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:5-12
String actualTimeInput(DateTime? value) {
  if (value == null) return '';
  final date = value.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}:${two(date.second)}';
}

/// Strict local input; unchanged fields preserve their original subsecond value.
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:143-150
  String _time(DateTime? value) => value == null
      ? '미기록'
      : value
          .toLocal()
          .toIso8601String()
          .split('.')
          .first
          .replaceFirst('T', ' ');
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:2317
                          '${_plateRevisionDate(revision.changedAt)}\n\n${revision.summary}'),

// lib/features/plates/presentation/plate_editor_screen.dart:2382-2386
String _plateRevisionDate(DateTime value) {
  final local = value.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${local.year}.${twoDigits(local.month)}.${twoDigits(local.day)} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';

// lib/features/plates/presentation/plate_editor_screen.dart:6026-6028
String _formatTemplateDate(DateTime date) {
  final local = date.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
```

### `lib/features/plates/presentation/plate_recovery_review.dart`

```dart
// lib/features/plates/presentation/plate_recovery_review.dart:333-334
String _draftTime(RecoveryDraft draft) =>
    draft.updatedAt.toLocal().toString().substring(0, 16);
```

### `lib/features/plates/presentation/widgets/exclusion_review_screen.dart`

```dart
// lib/features/plates/presentation/widgets/exclusion_review_screen.dart:143
                  '${event.changedAt.toLocal().toIso8601String().replaceFirst('T', ' ').split('.').first} · 기기 현지 시각 · ${event.source.label}'),
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:81
    final time = plate.roundStartedAt?.toLocal();

// lib/features/plates/presentation/widgets/round_comparison.dart:126
          time == null ? '시작 시각 미기록' : '${time.toString().substring(0, 16)} 시작',
```

### `lib/shared/presentation/observation_editor.dart`

```dart
// lib/shared/presentation/observation_editor.dart:109
        Text(entry.recordedAt.toLocal().toString().split('.').first,
```

### `lib/shared/presentation/save_status_indicator.dart`

```dart
// lib/shared/presentation/save_status_indicator.dart:111-114
  static String _time(DateTime value) {
    final local = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
```
