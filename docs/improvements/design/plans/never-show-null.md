# 5. 빈 데이터 표시 방식 통일

> 2단계 · 오입력 방지와 오류 안내 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/never-show-null
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

실험 제목과 첨부 이름 일부를 화면에 바로 보여준다. 필수값 검사가 있는 정상 데이터에서는 빈 제목이 생기지 않을 수 있으므로 과거 레코드와 모의 응답으로 확인한다.

## The fix · 목표 동작

lib/shared/presentation/display_text.dart에 읽기 전용 확장 함수를 둔다. 누락 표시는 필드의 의미에 맞춰 지정한다. 사용자가 직접 쓴 원문에서 문자열 null은 유효할 수도 있다.

```dart
extension DisplayText on String? {
  String orPlaceholder(String fallback, {bool apiSentinel = false}) {
    final raw = this;
    final value = raw?.trim();
    if (raw == null || value == null || value.isEmpty ||
        (apiSentinel && value == 'null')) return fallback;
    return raw;
  }
}
// 모바일 목록의 제목 식
item.title.orPlaceholder('제목 미입력')
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_never_show_null_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 모바일 목록·노트·첨부·이전 기록의 읽기 전용 제목 및 이름 슬롯에서 빈 값은 각각 제목 미입력, 이름 미입력, 파일명 미입력으로 표시한다. 제목 옆의 식별 코드를 유지한다.
3. API가 문자열 null을 결측으로 정의한 필드만 apiSentinel: true를 전달한다. 근거가 없는 제목, 파일명, 메모, 시약명과 결과 원문에는 false를 유지한다. 선택적 설명은 비어 있으면 행 자체를 생략한다.
4. 노트 이력, 분석·그룹명, 단계명, 템플릿명은 필수값 검증과 기존 대체 문구를 먼저 대조하고 빈 표시가 가능한 읽기 전용 슬롯만 바꾼다. 공통 렌더러는 네이티브 모바일 분기 안에서만 확장을 호출한다.

## Check it · 완료 기준

- [ ] null, 공백, 문자열 null, 0, 지수 표기, 원래 공백이 포함된 이름을 각각 확인한다. 원문은 변경되지 않는다.
- [ ] 제목이 없는 테스트 항목 두 개가 코드로 구별되고 각각 원래 실험을 연다. 읽고 나가기만 해도 저장이 발생하지 않는다.
- [ ] 미지정 용매, 명시적 없음, 0%와 단위 없는 측정값을 각각 보존한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'orPlaceholder(' lib/features/cloud/mobile_workspace.dart
flutter test test/app/mobile_never_show_null_test.dart
flutter test test/features/cloud/account_usability_test.dart test/features/plates/presentation/blank_status_test.dart
```

## Don’t touch · 변경 제외

데이터 파서와 모델의 유효성 검사, 검색 키, 컨트롤러 초기값, 원문·백업·내보내기. 기존 오류를 결측값으로 숨기지 않는다. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:103-105
                Text(item.title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:899
        appBar: AppBar(title: Text(widget.experiment.title), actions: [

// lib/features/cloud/plate_cloud_screen.dart:1102
                            Text(widget.experiment.title,
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:363
              Text(_experiment.title,

// lib/features/attachments/presentation/experiment_attachments_screen.dart:438
                              Text(a.fileName,

// lib/features/attachments/presentation/experiment_attachments_screen.dart:445
                              if (a.description.isNotEmpty) Text(a.description),

// lib/features/attachments/presentation/experiment_attachments_screen.dart:486
                      title: Text(item.fileName),
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:1852-1856
                title: Text(revision.summary),
                subtitle: Text(
                  revision.reason.isEmpty
                      ? _historyDate(revision.changedAt)
                      : '${_historyDate(revision.changedAt)} · ${revision.reason}',

// lib/features/experiments/presentation/experiment_detail_screen.dart:1980-1981
                title: Text(resources[index].name),
                subtitle: Text(_resourceDetails(resources[index])),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2299
      title: Text(task.title,

// lib/features/experiments/presentation/experiment_detail_screen.dart:2395
                  Text(widget.tasks[index].title,

// lib/features/experiments/presentation/experiment_detail_screen.dart:2438
          target: task.title,
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:900
                                    title: Text(entry.experiment.title),

// lib/features/experiments/presentation/experiments_home_screen.dart:1619
                          experiment.title,

// lib/features/experiments/presentation/experiments_home_screen.dart:1743
              '${experiment.title}\n예정 종료 ${local.month}/${local.day} ${two(local.hour)}:${two(local.minute)}'),
```

### `lib/features/experiments/presentation/widgets/experiment_revision_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:41-42
        '프로젝트: ${before.projectName ?? '미지정'}',
        '담당자: ${before.researcher ?? '미지정'}',

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:54
          '${task.title} · ${task.isSkipped ? '생략' : task.isCompleted ? '완료' : '미완료'}\n'

// lib/features/experiments/presentation/widgets/experiment_revision_screen.dart:76-78
          '${attachment.fileName} · ${attachment.targetLabel}\n'
              '관찰: ${date(attachment.observedAt)} / 등록: ${date(attachment.addedAt)}\n'
              '${attachment.description}',
```

### `lib/features/experiments/presentation/widgets/task_execution_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:89
            Text(widget.task.title),

// lib/features/experiments/presentation/widgets/task_execution_dialog.dart:184
                        '변경 시각: ${_time(record.recordedAt)}\n사유: ${record.reason}\n변경 전 단계: ${record.title}\n변경 전 상태: ${record.metadata.skippedAt != null ? '생략' : record.wasCompleted ? '완료' : record.startedAt == null ? '시작 전' : '진행 중'}\n시작: ${_time(record.startedAt)}\n완료: ${_time(record.completedAt)}\n예정 시간: ${record.plannedMinutes == null ? '없음' : '${record.plannedMinutes}분'}\n알림 설정: ${record.reminderEnabled ? '켜짐' : '꺼짐'}${_metadata(record.metadata)}'),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:485
                    ? '${plate!.roundNumber}회차 · ${plate.name}'

// lib/features/plates/presentation/plate_editor_screen.dart:1006
              title: Text(template.name),

// lib/features/plates/presentation/plate_editor_screen.dart:3306
                '${summary.name} (${summary.shortLabel})',

// lib/features/plates/presentation/plate_editor_screen.dart:5852
                  title: Text(template.name),
```

### `lib/shared/presentation/observation_editor.dart`

```dart
// lib/shared/presentation/observation_editor.dart:112
        SelectableText(entry.text),
```
