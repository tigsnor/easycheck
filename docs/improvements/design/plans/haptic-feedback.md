# 7. 주요 작업에 햅틱 피드백 적용

> 3단계 · 저장 피드백과 화면 이동 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/haptic-feedback
- **Needs new dependency** haptic_feedback ^0.6.5 후보. 성공 패턴과 지원 여부 확인용이다. 최신 1.x는 Flutter 3.47 이상을 요구하므로 프로젝트에 고정한 Flutter 3.44.1에서 호환성을 먼저 검증한다.

## Why · 사용자에게 미치는 영향

일괄 기록에 성공한 순간을 짧은 촉각으로 알려준다. 범위 선택에는 이미 진동이 있고 연속 결과는 반복 빈도가 높으므로 중복 진동을 피한다.

## The fix · 목표 동작

lib/shared/presentation/save_haptics.dart에서 haptic_feedback의 지원 여부 확인과 성공 패턴을 묶는다. 저장 Future의 성공이 확인된 한 지점에서만 unawaited로 호출한다.

```dart
import 'package:haptic_feedback/haptic_feedback.dart';

abstract final class SaveHaptics {
  static Future<bool>? _supported;
  static Future<void> success() async {
    if (!isNativeMobile) return;
    try {
      if (await (_supported ??= Haptics.canVibrate())) {
        await Haptics.vibrate(HapticsType.success);
      }
    } on Exception {
      _supported = null; // 플러그인 실패를 저장 실패로 전파하지 않는다.
    }
  }
}
// 저장이 성공하고 화면이 유효한 호출부에서
unawaited(SaveHaptics.success());
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_haptic_feedback_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. pubspec.yaml에 haptic_feedback 직접 의존성을 선언하고 Android 병합 매니페스트와 iOS 최소 버전 변화를 확인한다. 플랫폼 설정을 존중하는지 기기에서 확인한다.
3. 노트는 mounted 확인 후 showMessage && !hasNewEdits인 명시적 저장, 단계는 !pending.before.isFinished && pending.task.isCompleted인 성공 분기에서만 호출한다. 알림 예약 결과와 저장 결과를 섞지 않는다.
4. Plate의 _savePlate에 bool notifySuccess = false를 추가해 일괄 결과와 _saveConditionEdit에서만 true를 넘긴다. 변경이 실제 반영된 끝부분 한 곳에서 호출한다. 재시도는 원래 의도를 함께 보관하고 실패 상태 초기화 시 지운다.
5. dart:async의 unawaited를 사용한다. 모의 호출 횟수를 검사하고 기기가 효과를 지원하지 않을 때 화면 피드백만으로도 완료 여부가 명확한지 확인한다.

## Check it · 완료 기준

- [ ] 성공한 노트 저장·단계 완료·조건 변경·일괄 입력에 각 1회, 취소·실패·중복 탭·변경 없음·백그라운드 저장은 0회다.
- [ ] 실패 후 재시도에서 성공한 순간만 1회다. 연속 입력은 매 well마다 울리지 않고 드래그 시작의 기존 짧은 진동은 유지된다.
- [ ] 기능 미지원, 진동 차단, 플러그인 오류에서도 저장 결과와 실행 취소 안내가 그대로다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'notifySuccess' lib/features/plates/presentation/plate_editor_screen.dart
flutter test test/app/mobile_haptic_feedback_test.dart
flutter test test/features/reminders/task_action_save_test.dart test/features/plates/presentation/plate_entry_feedback_test.dart
```

## Don’t touch · 변경 제외

기존 그리드 선택 진동, 저장소와 백엔드, 개별 결과 자동 이동, 알림 권한 요청. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:1328-1329
    if (!mounted) return true;
    setState(() {

// lib/features/experiments/presentation/experiment_detail_screen.dart:1339-1351
      final task = pending.task;
      _tasks = [for (final item in _tasks) item.id == task.id ? task : item];
      if (task.observations.length > pending.before.observations.length) {
        _lastFinishedTaskMessage = '${task.title} · 관찰 메모 저장됨';
      } else if (!pending.before.isFinished && task.isFinished) {
        _lastFinishedTaskMessage =
            '${task.title} · ${task.isSkipped ? '생략' : '완료'} 기록 저장됨';
      }
      _lastSavedAt = pending.experiment.updatedAt;
      _pendingTask = null;
      _isSaving = false;
      _saveError = null;
    });

// lib/features/experiments/presentation/experiment_detail_screen.dart:1565-1569
        await save(updated, plate);
      } else {
        await widget.onChanged(updated);
      }
    } on Object catch (error) {

// lib/features/experiments/presentation/experiment_detail_screen.dart:1600-1606
    if (!mounted) {
      return true;
    }

    final hasNewEdits = _hasUnsavedChanges;
    if (showMessage || hasNewEdits) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:1569-1572
    await _savePlate(
      updated,
      successMessage: '${draft.preview.valueCount}개 well 결과를 입력했습니다.',
      changeSummary: '결과 일괄 입력: ${draft.preview.valueCount}개 well',

// lib/features/plates/presentation/plate_editor_screen.dart:1787-1791
            resultEdit: updated,
            changeSummary: '결과 연속 입력: ${updated.label}',
            retainFailedDraft: false,
            showSuccessMessage: false,
          );

// lib/features/plates/presentation/plate_editor_screen.dart:1973-1975
    final saved = await _savePlate(after,
        changeSummary: changeSummary,
        successMessage: '$label $description · $count개 well 변경');

// lib/features/plates/presentation/plate_editor_screen.dart:2026-2036
  Future<bool> _savePlate(
    Plate plate, {
    String successMessage = 'plate layout을 저장했습니다.',
    bool recordHistory = true,
    String changeSummary = 'Plate 수정',
    ExclusionChangeSource exclusionSource = ExclusionChangeSource.other,
    String? exclusionReason,
    bool retainFailedDraft = true,
    Well? resultEdit,
    bool showSuccessMessage = true,
    bool recovering = false,

// lib/features/plates/presentation/plate_editor_screen.dart:2193-2201
      _isSaving = false;
      _lastSavedAt = DateTime.now();
      _clearFailedDraft();
    });
    if (startsRound) {
      _editorController.clearSelection();
    }
    if (showSuccessMessage && !_desktop) {
      ScaffoldMessenger.of(context)

// lib/features/plates/presentation/plate_editor_screen.dart:2223-2226
    await _savePlate(
      plate,
      successMessage: _failedSuccessMessage ?? 'plate layout을 저장했습니다.',
      changeSummary: _failedChangeSummary ?? 'Plate 수정',
```

### `lib/features/plates/presentation/widgets/plate_grid.dart`

```dart
// lib/features/plates/presentation/widgets/plate_grid.dart:252
    if (!mouse) unawaited(HapticFeedback.selectionClick());
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:562-563
            onEditingComplete: () {},
            onSubmitted: (_) => _save(advance: true),
```

### `pubspec.yaml`

```yaml
# pubspec.yaml:9-14
dependencies:
  flutter:
    sdk: flutter
  crypto: ^3.0.7
  file_picker: ^11.0.2
  http: ^1.6.0
```
