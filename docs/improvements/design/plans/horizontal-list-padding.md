# 18. 가로 스크롤 영역 여백 개선

> 4단계 · 기존 조건 찾기 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/horizontal-list-padding
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

세포·배지 시트는 모든 입력 영역을 좌우 20px로 감싼다. 조건 목록까지 같은 폭으로 잘려 옆에 있는 선택지가 더 적게 보인다.

## The fix · 목표 동작

모바일 편집창에서만 본문 좌우 여백을 일반 입력 항목으로 옮기고 가로 목록은 내부에 시작·끝 여백을 둔다. 선택 목록의 가로 스크롤이 시트의 안전 영역 끝까지 이어진다.

```dart
// 일반 필드 또는 필드 묶음
Widget insetFields(Widget fields) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 20),
  child: fields,
);
// ConditionPicker의 빠른 불러오기 분기 안
SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  padding: isNativeMobile ? const EdgeInsets.symmetric(horizontal: 20) : null,
  child: chips, // 기존 Row와 spacing 8
)
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_horizontal_list_padding_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. cell_condition_sheet.dart와 assay_condition_sheet.dart에서 _embedded가 아니고 모바일인 경우에만 외부 padding을 EdgeInsets.symmetric(vertical: 12)로 교체한다. 상단 경고와 선택기 아래 입력 묶음에 insetFields를 씌운다.
3. condition_editor_panel.dart에서 빠른 조건 행에 내부 여백을 주고 4개 이상 팝업 버튼은 일반 필드처럼 양옆 20을 둔다. available이 비면 여백이 중복되지 않게 한다. 현재 키와 onSelected는 유지한다.
4. 목록 페이드가 있다면 바깥쪽에서 한 번만 감싼다. 하단 작업 메뉴와 결과 표는 별도의 고정 경계가 있으므로 이동하지 않는다.

## Check it · 완료 기준

- [ ] 두 시트에서 조건 0·1·3·4개를 각각 연다. 시작 위치에서 첫 칩과 입력칸 왼쪽이 일치하고 끝 위치에서 마지막 칩 뒤 20px가 남는다.
- [ ] 중간 위치의 칩이 기존 왼쪽 20px 영역을 통과한다. 가로 회전에서도 노치 밖으로 버튼이 나가지 않는다.
- [ ] 혼합 조건 경고, 오류 위치 자동 이동, 하단 적용 버튼과 키보드 회피가 그대로다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'EdgeInsets.symmetric(horizontal: 20)' lib/features/plates/presentation/widgets/condition_editor_panel.dart
flutter test test/app/mobile_horizontal_list_padding_test.dart
flutter test test/features/plates/presentation/partial_condition_workflow_test.dart test/features/plates/presentation/condition_selection_navigation_test.dart
```

## Don’t touch · 변경 제외

시트 헤더와 하단 고정 버튼, embedded 패널, Plate 좌표 및 데이터 그리드, 입력 초안. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:454-468
    final fields = Padding(
      padding: _embedded
          ? const EdgeInsets.fromLTRB(2, 10, 8, 4)
          : const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_mixed)
            const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('서로 다른 세포 조건이 선택되었습니다. 바꿀 항목만 선택하세요.')),
          if (widget.available.isNotEmpty)
            ConditionPicker<CellCondition>(
              key: const ValueKey('reuse-cell-condition'),
              quickAccess: !_embedded,

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:561-568
    if (_embedded) {
      return ConditionEditorPanel(
        kind: 'cell',
        onApply: _apply,
        onReset: _dirty ? () => _edit(_restore) : null,
        saving: _saving,
        preview: preview,
        child: SingleChildScrollView(controller: _scroll, child: fields),

// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:576-583
      child: ConditionEntrySheet(
        kind: 'cell',
        title: '세포 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:390-404
    final fields = Padding(
      padding: _embedded
          ? const EdgeInsets.fromLTRB(2, 10, 8, 4)
          : const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_mixed)
            const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('서로 다른 배지·용매 조건이 선택되었습니다. 바꿀 항목만 선택하세요.')),
          if (widget.available.isNotEmpty)
            ConditionPicker<AssayCondition>(
              key: const ValueKey('reuse-assay-condition'),
              quickAccess: !_embedded,

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:493-500
    if (_embedded) {
      return ConditionEditorPanel(
        kind: 'assay',
        onApply: _apply,
        onReset: _dirty ? () => _edit(_restore) : null,
        saving: _saving,
        preview: preview,
        child: SingleChildScrollView(controller: _scroll, child: fields),

// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:508-515
      child: ConditionEntrySheet(
        kind: 'assay',
        title: '배지·용매 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
```

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:78-86
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: quickAccess && available.length <= 3
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 8, children: [
                  for (final value in available)
                    ActionChip(
                      avatar:

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:93-100
            : PopupMenuButton<T>(
                tooltip: '이 Plate의 조건 불러오기',
                position: PopupMenuPosition.under,
                itemBuilder: (_) => [
                  for (final value in available)
                    PopupMenuItem(value: value, child: Text(label(value))),
                ],
                onSelected: onSelected,

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:195
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 4),

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:217
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:227-232
    return SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: LayoutBuilder(builder: (context, constraints) {
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:4114-4118
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: WorkspaceFeedback(

// lib/features/plates/presentation/plate_editor_screen.dart:4168-4174
                        Expanded(
                            child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [primary, secondary, ...more]),
                        )),
                      PopupMenuButton<_ContextActionButton>(
                        key: const ValueKey('plate-selection-more'),
```

### `lib/features/plates/presentation/widgets/result_import_preview_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:114-116
      body: ListView(
        key: const ValueKey('import-preview-scroll'),
        padding: const EdgeInsets.all(16),

// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:161-164
              return SingleChildScrollView(
                key: const ValueKey('import-preview-horizontal-scroll'),
                scrollDirection: Axis.horizontal,
                child: SizedBox(
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:911
                        ListView(padding: const EdgeInsets.all(16), children: [

// lib/features/cloud/plate_cloud_screen.dart:920-922
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Column(children: [
```
