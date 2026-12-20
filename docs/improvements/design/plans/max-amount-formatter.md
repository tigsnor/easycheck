# 23. 입력 범위 초과 즉시 안내

> 2단계 · 오입력 방지와 오류 안내 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/max-amount-formatter
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

용매 비율과 단계 시간의 상세 오류는 주로 적용 시 보인다. 특히 101을 입력했는데 마지막 숫자가 버려져 10으로 보이면 의도와 다른 값을 확정할 수 있다.

## The fix · 목표 동작

기존 상한 검사를 편집 시점에도 호출한다. 참고 자료의 상한 초과 시 이전 값으로 되돌리는 예시는 기록 오입력 위험 때문에 쓰지 않는다. 원문이 남은 상태에서 유효하지 않은 값의 확정만 차단한다.

```dart
String? percentRange(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null; // 기존 필수값 규칙은 적용 시 검사
  final n = double.tryParse(s);
  if (n == null || !n.isFinite || n < 0 || n > 100) {
    return '0~100 사이의 숫자를 입력해 주세요.';
  }
  return null;
}
String? minuteRange(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final n = int.tryParse(s);
  return n != null && n >= 1 && n <= 43200
      ? null : '1~43,200분의 정수를 입력해 주세요.';
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_max_amount_formatter_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. lib/shared/presentation/input_range.dart에 두 함수를 추가한다. onChanged 또는 이미 등록된 리스너에서 composing이 끝났을 때만 사용한다. 편집 중인 값이 -, ., 1e, 1e-처럼 미완성인 경우에는 포커스 이탈 또는 적용까지 형식 오류를 보류한다.
3. assay_condition_sheet.dart의 _onInput에서 이전 오류가 없어도 현재 변경 중인 비율을 확인한다. 범위 메시지와 용매 이름 누락 메시지를 분리하고 유지·해제로 전환하면 비활성 필드 오류를 지운다.
4. medium_change_sheet.dart의 initial-percent와 incoming-percent만 해당한다. 기존 _invalidate로 계산 결과를 무효화하고 키별 범위 메시지를 해당 칸에 표시한다. 숨겨진 필드는 계산을 막지 않는다.
5. task_timer_settings.dart에 분 범위 검사를 연결한다. 기존 알림 필수 규칙, 빈칸과 예정 시간 해제 처리는 _apply에서 유지한다. 세 화면 모두 최종 검증과 오류 칸으로 이동하는 동작을 남긴다.

## Check it · 완료 기준

- [ ] 비율 -1, 0, 0.1, 100, 101, NaN, Infinity, 붙여넣기를 시험한다. 101은 101로 보이고 저장되지 않으며 수정 즉시 오류가 사라진다.
- [ ] 분 0, 1, 43200, 43201, 1.5, 공백을 구분한다. 오류 상태로 닫기 취소 후 원문을 보존한다.
- [ ] 조건 변경을 취소하면 데이터 변경이 없다. 측정값, 농도 지수 입력과 소수점 정밀도는 기존대로다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'minuteRange(' lib/features/reminders/presentation/task_timer_settings.dart
flutter test test/app/mobile_max_amount_formatter_test.dart
flutter test test/features/plates/presentation/assay_condition_sheet_test.dart test/features/plates/presentation/medium_change_sheet_test.dart test/features/reminders/task_timer_ui_test.dart
```

## Don’t touch · 변경 제외

계산식, 도메인 허용 범위, 데이터 정밀도, 결과값과 세포 입력. 100이나 43200으로 자동 보정하지 않는다. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:121-127
    if (_editing) return;
    if (_mediumError != null || _percentError != null || _mergeError != null) {
      final validation = _validate();
      setState(() {
        if (_mediumError != null) _mediumError = validation.primary;
        if (_percentError != null) _percentError = validation.secondary;
        _mergeError = null;

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:279-293
      _validate() {
    final medium = _medium.text.trim();
    final text = _percent.text.trim();
    final percent = double.tryParse(text);
    final mediumError =
        _mediumAction == ConditionEditAction.change && medium.isEmpty
            ? '배지/버퍼를 입력해주세요.'
            : null;
    final percentError = _vehicleAction != ConditionEditAction.change
        ? null
        : percent == null || !percent.isFinite || percent < 0 || percent > 100
            ? '최종 용매 비율을 0~100 사이 숫자로 입력해주세요.'
            : _vehicle.text.trim().isEmpty && percent != 0
                ? '용매 이름이 없으면 비율은 0이어야 합니다. 용매 이름도 확인해주세요.'
                : null;

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:338-350
  Future<void> _apply() async {
    if (_closing) return;
    final validation = _validate();
    final draft = validation.draft;
    setState(() {
      _mediumError = validation.primary;
      _percentError = validation.secondary;
      _mergeError = null;
    });
    if (draft == null) {
      (_mediumError != null ? _mediumFocus : _percentFocus).requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:457-466
                child: TextField(
                    key: const ValueKey('assay-percent-input'),
                    controller: _percent,
                    focusNode: _percentFocus,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                        labelText: '최종 용매 비율 (% v/v)',
                        hintText: '예: 0, 0.1',
                        errorText: _percentError,
                        errorMaxLines: 3))),
```

### `lib/features/plates/presentation/widgets/medium_change_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/medium_change_sheet.dart:84-89
  double _number(String key, String name) {
    final value = double.tryParse(_text(key));
    if (value == null || !value.isFinite) {
      _invalidField = key;
      throw FormatException('$name 값을 숫자로 입력해주세요. 미기록 값은 0으로 추정하지 않습니다.');
    }

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:106-107
        initialVehiclePercent:
            full ? 0 : _number('initial-percent', '기존 용매 비율'),

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:114-115
        incomingVehiclePercent:
            _mediumOnly ? 0 : _number('incoming-percent', '추가 용액의 용매 비율'),

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:211-229
        child: TextField(
            key: ValueKey('medium-change-$key'),
            controller: _fields[key],
            focusNode: _focus[key],
            onChanged: (_) {
              if (_plan != null ||
                  _error != null &&
                      (_invalidField == null || _invalidField == key)) {
                setState(_invalidate);
              }
            },
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
                labelText: label,
                helperText: helper,
                helperMaxLines: 3,
                error: _invalidField == key
                    ? Text(_error!, key: const ValueKey('medium-change-error'))
                    : null)),

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:304
        _input('initial-percent', '기존 용매 비율 (% v/v)'),

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:315
      if (!_mediumOnly) _input('incoming-percent', '추가 용액의 용매 비율 (% v/v)'),
```

### `lib/features/reminders/presentation/task_timer_settings.dart`

```dart
// lib/features/reminders/presentation/task_timer_settings.dart:34-43
  void _apply() {
    final text = _minutes.text.trim();
    final value = int.tryParse(text);
    if ((text.isNotEmpty && (value == null || value < 1 || value > 43200)) ||
        (_reminder && value == null)) {
      setState(() => _error = widget.canScheduleReminder
          ? '1~43200분의 정수를 입력하세요. 알림에는 예정 시간이 필요합니다.'
          : '1~43200분의 정수를 입력하세요.');
      return;
    }

// lib/features/reminders/presentation/task_timer_settings.dart:55-62
          TextField(
              key: const ValueKey('task-planned-minutes'),
              controller: _minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: '예정 시간 (분)',
                  hintText: '예: 30, 60, 1440',
                  errorText: _error)),
```
