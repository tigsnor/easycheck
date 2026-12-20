# 21. 키보드의 다음·완료 버튼 동작 통일

> 1단계 · 키보드와 입력 흐름 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/text-input-action
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

시약·장비 폼에는 Lot 또는 Serial 번호 뒤에 메모 입력란도 존재한다. 번호에서 폼을 닫으면 메모 작성을 놓치기 쉽다. 조건 편집은 키보드 완료와 여러 well에 적용을 구분해야 한다.

## The fix · 목표 동작

연속된 단일행은 next, 마지막은 done으로 명시한다. 기본 이동 대상이 버튼이나 드롭다운이면 다음 활성 입력칸에 FocusNode를 연결하고 onEditingComplete에서 직접 포커스를 요청한다. 명시적 이동과 기본 이동을 동시에 실행하지 않는다.

```dart
// _ResourceEditorDialogState의 메모 필드
TextField(
  controller: _noteController,
  textInputAction: mobileDone,
  onSubmitted: isNativeMobile ? (_) => _save() : null,
  decoration: const InputDecoration(labelText: '메모'),
)
// MediumChangeSheet._input의 기존 textInputAction 교체
textInputAction: isNativeMobile && key == 'medium'
    ? TextInputAction.done
    : TextInputAction.next,
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_text_input_action_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. experiment_detail_screen.dart에서 프로젝트 → 담당자 → 세포 정보 순으로 이동한다. 자원 추가는 이름 → 제조사 → Catalog/Model → Lot/Serial → 메모 → 기존 _save 검증으로 연결한다. 메모는 현재 단일행이다. 실제 시각은 시작 → 완료 → 여러 줄 사유로 이동한다.
3. 배지/버퍼 → 표시 중인 비율 → 용매 이름, 세포 종류 → 계수 → 지수 순이다. 유지·해제 상태로 비활성인 칸은 건너뛴다. scientific_cell_input.dart의 마지막 지수와 medium_change_sheet.dart의 medium에서 완료는 입력만 닫는다.
4. plate_editor_screen.dart에서 일괄 결과 단위 → 활성 파장, well 농도 → 단위 → 결과값 → 결과 단위, 그룹명 → 짧은 라벨 → 농도 단위를 순서대로 연결한다. 마지막 활성 칸에서 종료한다. 희석 폼은 이름부터 화면 순서로 진행하고 선택적으로 표시되는 부가 입력이 없다면 반복 수, 있으면 여유분에서 종료한다.
5. 로그인은 비밀번호에 done과 기존 _signIn 한 번, 구버전 측정값 → 단위에는 next와 done을 쓴다. 여러 줄 메모·결과 행렬에는 줄바꿈을 둔다. 기존 연속 결과 저장/이동은 그대로 유지한다.
6. 조건별 이동을 테스트에서 tester.testTextInput.receiveAction으로 검증한다. iOS 숫자 자판에 동작 키가 없을 때도 화면 버튼으로 모든 절차가 가능해야 한다.
7. 별도 명시적 포커스 이동을 구현할 때는 onEditingComplete에서 기본 이동을 대체하고 다음 대상 하나만 지정한다. 이름 등록 버튼을 누르는 경로와 키보드 제출 경로는 동일한 _save 함수를 쓰며 자동 저장을 중복 호출하지 않는다.

## Check it · 완료 기준

- [ ] 빈 이름에서 완료 시 오류가 남고 자원이 추가되지 않는다. 유효한 이름으로 다시 완료하면 한 번만 추가된다.
- [ ] 비율 비활성, 파장 비활성, 계산 옵션 변경 후 숨은 필드에 포커스가 가지 않는다. 다음·완료만으로 well을 변경하거나 일괄 저장하지 않는다.
- [ ] 메모 줄바꿈, 한글 조합, 계수와 지수 입력, 연속 결과의 마지막 칸 동작을 확인한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'TextInputAction.done' lib/features/plates/presentation/widgets/medium_change_sheet.dart
flutter test test/app/mobile_text_input_action_test.dart
flutter test test/features/experiments/presentation/note_usability_test.dart test/features/plates/presentation/medium_change_sheet_test.dart test/features/plates/presentation/sequential_result_sheet_test.dart
```

## Don’t touch · 변경 제외

다중 well 확인, 조건별 검증, 단위 변환, 결과 연속 입력의 onEditingComplete와 onSubmitted. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:587-590
  Widget _projectField() => TextField(
        controller: _projectController,
        enabled: _editingEnabled,
        decoration: const InputDecoration(labelText: '프로젝트'),

// lib/features/experiments/presentation/experiment_detail_screen.dart:593-596
  Widget _researcherField() => TextField(
        controller: _researcherController,
        enabled: _editingEnabled,
        textInputAction: TextInputAction.next,

// lib/features/experiments/presentation/experiment_detail_screen.dart:614-618
    return TextField(
      key: const ValueKey('note-cell-reference'),
      controller: _cellCountController,
      enabled: _editingEnabled,
      decoration: InputDecoration(

// lib/features/experiments/presentation/experiment_detail_screen.dart:669
        textInputAction: TextInputAction.next,

// lib/features/experiments/presentation/experiment_detail_screen.dart:755
                TextField(

// lib/features/experiments/presentation/experiment_detail_screen.dart:2095-2100
          TextField(
            key: const ValueKey('resource-name-field'),
            controller: _nameController,
            autofocus: true,
            decoration: InputDecoration(
              labelText: isReagent ? '시약명' : '장비명',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2105-2107
          TextField(
            controller: _manufacturerController,
            decoration: const InputDecoration(labelText: '제조사'),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2110-2113
          TextField(
            controller: _catalogController,
            decoration: InputDecoration(
              labelText: isReagent ? 'Catalog number' : 'Model',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2117-2121
          TextField(
            key: const ValueKey('resource-lot-field'),
            controller: _lotController,
            decoration: InputDecoration(
              labelText: isReagent ? 'Lot number' : 'Serial number',

// lib/features/experiments/presentation/experiment_detail_screen.dart:2125-2127
          TextField(
            controller: _noteController,
            decoration: const InputDecoration(labelText: '메모'),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2136
        FilledButton(onPressed: _save, child: const Text('추가')),

// lib/features/experiments/presentation/experiment_detail_screen.dart:2141
  void _save() {
```

### `lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:151-154
    final start = TextField(
        key: const ValueKey('task-actual-start'),
        controller: _start,
        decoration: InputDecoration(

// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:162-165
    final end = TextField(
        key: const ValueKey('task-actual-completion'),
        controller: _completion,
        decoration: InputDecoration(

// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:197-201
          TextField(
              key: const ValueKey('task-actual-reason'),
              controller: _reason,
              minLines: 1,
              maxLines: 3,
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:419-424
              child: TextField(
                  key: const ValueKey('assay-medium-input'),
                  enabled: _mediumAction == ConditionEditAction.change,
                  controller: _medium,
                  focusNode: _mediumFocus,
                  textInputAction: TextInputAction.next,

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:457-461
                child: TextField(
                    key: const ValueKey('assay-percent-input'),
                    controller: _percent,
                    focusNode: _percentFocus,
                    keyboardType: TextInputType.text,

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:468-470
            TextField(
                key: const ValueKey('assay-vehicle-input'),
                controller: _vehicle,
```

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:483-488
              child: TextField(
                  key: const ValueKey('cell-name-input'),
                  enabled: _nameAction == ConditionEditAction.change,
                  controller: _name,
                  focusNode: _nameFocus,
                  textInputAction: TextInputAction.next,

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:508
                child: ScientificCellInput(
```

### `lib/shared/presentation/scientific_cell_input.dart`

```dart
// lib/shared/presentation/scientific_cell_input.dart:33-38
              child: TextField(
                key: coefficientKey,
                controller: coefficientController,
                focusNode: coefficientFocusNode,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,

// lib/shared/presentation/scientific_cell_input.dart:51-57
              child: TextField(
                key: exponentKey,
                controller: exponentController,
                keyboardType:
                    const TextInputType.numberWithOptions(signed: true),
                decoration: const InputDecoration(
                    labelText: '10^n', hintText: '예: 4', prefixText: '10^ '),
```

### `lib/features/plates/presentation/widgets/medium_change_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/medium_change_sheet.dart:211-214
        child: TextField(
            key: ValueKey('medium-change-$key'),
            controller: _fields[key],
            focusNode: _focus[key],

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:222
            textInputAction: TextInputAction.next,

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:298
        _input('unit', '공통 농도 단위',

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:302-306
        _input('initial-volume', '기존 배지 부피 (µL)'),
        _input('initial-concentration', '기존 시약 농도'),
        _input('initial-percent', '기존 용매 비율 (% v/v)'),
        if (_mode == MediumChangeMode.replacePart)
          _input('removed-volume', '먼저 제거할 부피 (µL)'),

// lib/features/plates/presentation/widgets/medium_change_sheet.dart:313-319
      _input('incoming-volume', '추가 용액 부피 (µL)'),
      if (!_mediumOnly) _input('incoming-concentration', '추가 용액의 시약 농도'),
      if (!_mediumOnly) _input('incoming-percent', '추가 용액의 용매 비율 (% v/v)'),
      if (!_mediumOnly)
        _input('vehicle', '계산할 용매 이름 (없으면 빈칸)',
            helper: '용매가 없으면 해당 비율에 0을 명시하세요. 기존 용매와 이름이 같아야 합니다.'),
      _input('medium', '최종 배지/버퍼 이름',
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:2887-2892
      TextField(
        key: const ValueKey('bulk-result-matrix-field'),
        controller: _matrixController,
        autofocus: widget.desktop,
        minLines: 4,
        maxLines: widget.desktop ? 6 : 12,

// lib/features/plates/presentation/plate_editor_screen.dart:2949-2952
            child: TextField(
              key: const ValueKey('bulk-result-unit-field'),
              controller: _unitController,
              decoration: InputDecoration(

// lib/features/plates/presentation/plate_editor_screen.dart:2962-2966
            child: TextField(
              key: const ValueKey('bulk-result-wavelength-field'),
              controller: _wavelengthController,
              enabled: _usesWavelength,
              keyboardType: TextInputType.number,

// lib/features/plates/presentation/plate_editor_screen.dart:4530-4533
            child: TextField(
              key: const ValueKey('well-concentration-value-field'),
              controller: _concentrationController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:4542-4544
            child: TextField(
              key: const ValueKey('well-concentration-unit-field'),
              controller: _concentrationUnitController,

// lib/features/plates/presentation/plate_editor_screen.dart:4564-4567
            child: TextField(
              key: const ValueKey('well-result-value-field'),
              controller: _resultController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:4580-4583
            child: TextField(
              key: const ValueKey('well-result-unit-field'),
              controller: _resultUnitController,
              decoration: const InputDecoration(

// lib/features/plates/presentation/plate_editor_screen.dart:4593-4597
      TextField(
        key: const ValueKey('well-note-field'),
        controller: _noteController,
        minLines: 2,
        maxLines: 4,

// lib/features/plates/presentation/plate_editor_screen.dart:4621
            child: TextField(

// lib/features/plates/presentation/plate_editor_screen.dart:4859-4866
      TextField(
        controller: _groupController,
        decoration: const InputDecoration(labelText: '실험군/약물명'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _labelController,
        maxLength: 3,

// lib/features/plates/presentation/plate_editor_screen.dart:4873-4875
            child: TextField(
              controller: _startController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:4883-4885
            child: TextField(
              controller: _unitController,
              decoration: const InputDecoration(labelText: '단위'),

// lib/features/plates/presentation/plate_editor_screen.dart:4894-4896
            child: TextField(
              controller: _factorController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:4904-4906
            child: TextField(
              controller: _stepsController,
              keyboardType: TextInputType.number,

// lib/features/plates/presentation/plate_editor_screen.dart:4913-4915
      TextField(
        controller: _replicateController,
        keyboardType: TextInputType.number,

// lib/features/plates/presentation/plate_editor_screen.dart:4995-4998
            child: TextField(
              key: const ValueKey('pipetting-stock-field'),
              controller: _stockController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:5006-5009
            child: TextField(
              key: const ValueKey('pipetting-volume-field'),
              controller: _volumeController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:5024-5027
            child: TextField(
              key: const ValueKey('pipetting-overage-field'),
              controller: _overageController,
              keyboardType: const TextInputType.numberWithOptions(

// lib/features/plates/presentation/plate_editor_screen.dart:5578-5580
      TextField(
        key: const ValueKey('group-name-field'),
        controller: _nameController,

// lib/features/plates/presentation/plate_editor_screen.dart:5592-5595
      TextField(
        controller: _labelController,
        maxLength: 3,
        decoration: const InputDecoration(labelText: '짧은 라벨'),

// lib/features/plates/presentation/plate_editor_screen.dart:5620-5622
      TextField(
        controller: _unitController,
        decoration: const InputDecoration(labelText: '농도 단위'),
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:647
          TextField(

// lib/features/cloud/plate_cloud_screen.dart:655
              textInputAction: TextInputAction.next,

// lib/features/cloud/plate_cloud_screen.dart:663-666
          TextField(
              controller: _password,
              enabled: _client != null && !_busy,
              autofillHints: const [AutofillHints.password],

// lib/features/cloud/plate_cloud_screen.dart:689
              onSubmitted: (_) => _signIn()),

// lib/features/cloud/plate_cloud_screen.dart:1104-1106
                            TextField(
                                controller: _value,
                                enabled: !_busy,

// lib/features/cloud/plate_cloud_screen.dart:1113-1116
                            TextField(
                                controller: _unit,
                                enabled: !_busy,
                                maxLength: 64,
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:2045
                        textInputAction: TextInputAction.next,

// lib/features/experiments/presentation/experiments_home_screen.dart:2083
                        textInputAction: TextInputAction.next,

// lib/features/experiments/presentation/experiments_home_screen.dart:2087
                      TextField(

// lib/features/experiments/presentation/experiments_home_screen.dart:2111
                                textInputAction: TextInputAction.next,

// lib/features/experiments/presentation/experiments_home_screen.dart:2120
                          ScientificCellInput(
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:560-563
            textInputAction:
                next == null ? TextInputAction.done : TextInputAction.next,
            onEditingComplete: () {},
            onSubmitted: (_) => _save(advance: true),

// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:580-585
      TextField(
        key: const ValueKey('sequential-unit'),
        controller: _unit,
        focusNode: _unitFocus,
        enabled: !_saving,
        onSubmitted: (_) => _save(advance: true),
```
