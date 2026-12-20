# 3. 가로 스크롤 가능 여부 시각화

> 4단계 · 기존 조건 찾기 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/shader-mask
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

조건 이름이 길면 마지막 선택지가 화면 밖에 생긴다. 항목이 가장자리에서 정확히 끊어지면 사용자가 보이는 조건을 전부라고 생각할 수 있다.

## The fix · 목표 동작

lib/shared/presentation/mobile_edge_hint.dart에 가로 목록 전용 MobileEdgeHint를 만든다. 오른쪽에 실제로 남은 항목이 있을 때만 마지막 10%에 알파 마스크를 씌운다.

```dart
Widget edgeMask(Widget child, bool more) {
  if (!isNativeMobile) return child;
  return ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => LinearGradient(
      begin: Alignment.centerLeft, end: Alignment.centerRight,
      colors: [Colors.white, Colors.white, more ? Colors.transparent : Colors.white],
      stops: [0, .90, 1],
    ).createShader(bounds),
    child: child,
  );
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_shader_mask_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. ScrollMetricsNotification과 ScrollNotification 중 depth == 0이고 axis가 horizontal인 알림만 읽는다. 첫 레이아웃·회전·스크롤 후 extentAfter > 1 여부가 바뀔 때만 프레임 종료 후 mounted를 확인하고 갱신한다. 알림은 false로 전달한다.
3. 조건 빠른 불러오기에서 가로 SingleChildScrollView만 감싼다. 상태 변경 시 스크롤이 초기화되지 않도록 자식의 계층을 유지하며 꺼진 상태는 흰색 단색 셰이더로 바꾸거나 동일 컨트롤러와 PageStorageKey로 오프셋을 보존한다.
4. 너비 600 이상 모바일의 Plate 가로 작업 목록은 더보기 버튼을 마스크 밖에 둔다. 데이터 그리드와 구버전 행렬은 셀 숫자·색 정확성을 위해 마스크를 적용하지 않는다. 결과 미리보기의 기존 안내를 유지한다.

## Check it · 완료 기준

- [ ] 조건 1개, 모두 맞는 3개, 긴 이름 3개, 4개 이상 메뉴를 비교한다. 넘칠 때만 표시하며 마지막까지 이동하면 전체 글자가 선명하다.
- [ ] 가로 이동 후 세로 스크롤·키보드·칩 선택이 유지된다. 회전 후 잘못된 마스크가 남지 않고 마스크 경계에서도 한 번에 선택된다.
- [ ] 하단 더보기와 그리드 선택, 결과 숫자와 단위에 투명도가 적용되지 않는다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'MobileEdgeHint' lib/features/plates/presentation/widgets/condition_editor_panel.dart
flutter test test/app/mobile_shader_mask_test.dart
flutter test test/features/plates/presentation/cell_condition_sheet_test.dart test/features/plates/presentation/assay_condition_sheet_test.dart test/features/plates/presentation/plate_navigation_test.dart
```

## Don’t touch · 변경 제외

PlateGrid의 두 축과 고정 열, 결과 행렬, 셀 색상, 4개 이상 조건의 팝업. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:79-95
        padding: const EdgeInsets.only(bottom: 12),
        child: quickAccess && available.length <= 3
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 8, children: [
                  for (final value in available)
                    ActionChip(
                      avatar:
                          const Icon(Icons.content_paste_outlined, size: 16),
                      tooltip: '기존 조건 불러오기',
                      label: Text(label(value)),
                      onPressed: () => onSelected(value),
                    )
                ]))
            : PopupMenuButton<T>(
                tooltip: '이 Plate의 조건 불러오기',
                position: PopupMenuPosition.under,
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:401-406
          if (widget.available.isNotEmpty)
            ConditionPicker<AssayCondition>(
              key: const ValueKey('reuse-assay-condition'),
              quickAccess: !_embedded,
              available: widget.available,
              label: (condition) => condition.label,
```

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:465-471
          if (widget.available.isNotEmpty)
            ConditionPicker<CellCondition>(
              key: const ValueKey('reuse-cell-condition'),
              quickAccess: !_embedded,
              available: widget.available,
              label: (condition) => condition.label,
              onSelected: (condition) => _edit(() => _fill(condition)),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:4109
    final compact = MediaQuery.sizeOf(context).width < 600;

// lib/features/plates/presentation/plate_editor_screen.dart:4164-4174
                      if (compact) ...[
                        Expanded(child: primary),
                        Expanded(child: secondary),
                      ] else
                        Expanded(
                            child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [primary, secondary, ...more]),
                        )),
                      PopupMenuButton<_ContextActionButton>(
                        key: const ValueKey('plate-selection-more'),
```

### `lib/features/plates/presentation/widgets/plate_grid.dart`

```dart
// lib/features/plates/presentation/widgets/plate_grid.dart:931-939
                child: Scrollbar(
                    controller: _horizontalScroll,
                    notificationPredicate: (notification) =>
                        notification.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                        key: const ValueKey('plate-horizontal-scroll'),
                        controller: _horizontalScroll,
                        scrollDirection: Axis.horizontal,
                        child: vertical)))));
```

### `lib/features/plates/presentation/widgets/result_import_preview_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:152-164
            const Text(
                '좌우로 밀어 전체 Plate를 확인하세요. well을 누르면 아래에 정확한 값과 단위를 표시합니다.'),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, constraints) {
              final scale = (MediaQuery.textScalerOf(context).scale(12) / 12)
                  .clamp(1.0, 2.0);
              final width = 84.0 * scale;
              final height = 64.0 * scale;
              final columnCount = widget.plate.columnCount + 1;
              return SingleChildScrollView(
                key: const ValueKey('import-preview-horizontal-scroll'),
                scrollDirection: Axis.horizontal,
                child: SizedBox(
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:920-927
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Column(children: [
                              for (final row in 'ABCDEFGH'.split(''))
                                Row(children: [
                                  for (var col = 1; col <= 12; col++)
                                    _wellButton('$row$col')
                                ]),
```
