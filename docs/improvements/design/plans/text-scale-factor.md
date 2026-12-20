# 16. 시스템 글자 크기 확대 대응

> 5단계 · 스크롤과 기기별 접근성 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/text-scale-factor
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

이미 홈·실험 노트와 조건 입력창에 화면 크기 대응이 있다. 앱 전체 배율 제한은 큰 글씨가 필요한 사용자에게 불리하므로 실제로 잘리는 구성부터 테스트한다.

## The fix · 목표 동작

참고 자료의 전역 배율 상한 대신 화면별 재배치를 우선한다. 아래는 기존 하단 작업 버튼이 한 줄에 들어가지 않을 때만 적용할 분기 예시다. 실제 재현이 없다면 테스트만 남긴다.

```dart
final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
final stackActions = isNativeMobile && compact &&
    MediaQuery.sizeOf(context).width < 280 * scale;
// 기존 compact 분기를 대체할 때
if (stackActions)
  Expanded(child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [primary, const SizedBox(height: 4), secondary],
  )),
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_text_scale_factor_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 320×640, 390×844, 844×390에서 1.0·1.3·1.6·2.0배와 키보드 표시 조합을 먼저 캡처한다. 로그인 오류, 긴 파일명, 저장 실패, 단계 적용 버튼, 조건 선택 요약, 결과 단위와 하단 버튼을 확인한다.
3. 오버플로가 발생한 화면에서만 Row를 Wrap 또는 세로 배치로 전환한다. 하단 작업은 위 기준으로 재현된 조합만 수정하고 메뉴와 선택 요약은 한 번만 표시한다. 높이가 부족하면 기존 조건 시트의 전체 스크롤 분기를 우선한다.
4. 표의 기존 크기 계산은 텍스트 설정 자체를 제한하지 않는다. 좌표·단위가 잘리면 상세 보기와 의미 레이블에 원문이 있는지 확인한다. 기본 96칸 맞춤은 유지한다.
5. 테스트에서 화면별 FlutterError, 실제 버튼 터치, 포커스와 스크린 리더 레이블을 확인한다. 전역 글자 크기나 브랜드 폰트는 바꾸지 않는다.

## Check it · 완료 기준

- [ ] 모든 크기에서 접근 가능한 닫기·적용·저장 수단이 있고 RenderFlex overflow와 비정상 줄임표가 없다.
- [ ] 기기 200% 설정이 본문에 전달된다. 긴 수치와 단위를 상세 보기에서 확인할 수 있다. 키보드 표시 중 화면 회전 후 초안이 남는다.
- [ ] 기본 배율에서 기존 배치가 유지되며 추가 분기가 불필요했다면 테스트 결과에 기록한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'testWidgets(' test/app/mobile_text_scale_factor_test.dart
flutter test test/app/mobile_text_scale_factor_test.dart
flutter test test/app/readability_test.dart test/features/cloud/account_usability_test.dart test/features/plates/presentation/plate_grid_accessibility_test.dart
```

## Don’t touch · 변경 제외

전역 textScaler 제한, 96개 기본 배치와 선택 판정 좌표, 기존 표시용 데이터의 정밀도. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/app/easycheck_app.dart`

```dart
// lib/app/easycheck_app.dart:25-33
    return MaterialApp(
      title: 'PlateNote',
      debugShowCheckedModeBanner: false,
      theme: buildEasyCheckTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
```

### `lib/app/theme.dart`

```dart
// lib/app/theme.dart:46-51
    textTheme: text.copyWith(
      titleLarge:
          text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15),
      bodySmall: text.bodySmall?.copyWith(fontSize: 14, color: secondaryInk),
      labelMedium: text.labelMedium?.copyWith(fontSize: 14),
```

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:98-105
            title: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(item.title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),

// lib/features/cloud/mobile_workspace.dart:215
          MediaQuery.textScalerOf(context).scale(14) > 15) {
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:724-729
          child: SingleChildScrollView(
            padding: EdgeInsets.all(desktop ? 32 : 16),
            child: SizedBox(
                width: 444,
                child: Card(
                    child: Padding(
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:305-308
    if (widget.exitGuard != null) return _desktopEditor();
    final scale = MediaQuery.textScalerOf(context);
    final separateStatus =
        MediaQuery.sizeOf(context).width < 200 + scale.scale(150);

// lib/features/experiments/presentation/experiment_detail_screen.dart:327
              const Text('실험 노트', maxLines: 1, overflow: TextOverflow.ellipsis),

// lib/features/experiments/presentation/experiment_detail_screen.dart:366-381
        bottomNavigationBar: NavigationBar(
          selectedIndex: _section,
          onDestinationSelected:
              _isSaving || _isReloading ? null : _selectSection,
          destinations: const [
            NavigationDestination(
                key: ValueKey('experiment-section-design'),
                icon: Icon(Icons.edit_note),
                label: '설계'),
            NavigationDestination(
                key: ValueKey('experiment-section-execution'),
                icon: Icon(Icons.play_circle_outline),
                label: '실행'),
            NavigationDestination(
                key: ValueKey('experiment-section-results'),
                icon: Icon(Icons.analytics_outlined),
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:374
          MediaQuery.textScalerOf(context).scale(14) > 18) {

// lib/features/experiments/presentation/experiments_home_screen.dart:2035
                            top: MediaQuery.textScalerOf(context).scale(40),
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:438-445
                              Text(a.fileName,
                                  style:
                                      Theme.of(context).textTheme.titleSmall),
                              Text('${a.targetLabel} · ${_size(a.byteLength)}'),
                              Text('추가: ${_time(a.addedAt)}'),
                              if (a.observedAt != null)
                                Text('촬영/측정: ${_time(a.observedAt!)}'),
                              if (a.description.isNotEmpty) Text(a.description),

// lib/features/attachments/presentation/experiment_attachments_screen.dart:656-663
                    Row(children: [
                      Expanded(
                          child: Text('첨부 정보',
                              style: Theme.of(context).textTheme.titleLarge)),
                      IconButton(
                          key: const ValueKey('close-attachment-editor'),
                          tooltip: '닫기',
                          onPressed: _saving ? null : _close,
```

### `lib/features/experiments/presentation/experiment_completion_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_completion_screen.dart:268-270
      final split = widget.desktop &&
          size.maxWidth >= MediaQuery.textScalerOf(context).scale(700);
      final checks = ListView(
```

### `lib/features/experiments/presentation/widgets/protocol_editor_screen.dart`

```dart
// lib/features/experiments/presentation/widgets/protocol_editor_screen.dart:243-248
            title: const Text('단계 구성 편집'),
            actions: [
              TextButton(
                  key: const ValueKey('apply-protocol-draft'),
                  onPressed: editable ? _apply : null,
                  child: const Text('노트에 적용'))
```

### `lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart`

```dart
// lib/features/experiments/presentation/widgets/task_actual_times_dialog.dart:173
    return widget.desktop && MediaQuery.textScalerOf(context).scale(16) <= 18
```

### `lib/features/plates/presentation/measurement_rounds.dart`

```dart
// lib/features/plates/presentation/measurement_rounds.dart:45-46
          MediaQuery.textScalerOf(context)
              .scale(plate.hasMultipleRounds ? 310 : 200);
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:479
          titleSpacing: MediaQuery.sizeOf(context).width < 370 ? 4 : null,

// lib/features/plates/presentation/plate_editor_screen.dart:4109
    final compact = MediaQuery.sizeOf(context).width < 600;

// lib/features/plates/presentation/plate_editor_screen.dart:4131-4142
                            child: Text(
                          hasSelection
                              ? '$selectedCount개 well 선택됨 · $selectionLabel'
                              : '${switch (view) {
                                  PlateView.cells => '세포',
                                  PlateView.medium => '배지',
                                  PlateView.results => '결과 입력'
                                }} 작업 · well을 선택하세요',
                          style: Theme.of(
                            context,
                          )
                              .textTheme

// lib/features/plates/presentation/plate_editor_screen.dart:4164-4172
                      if (compact) ...[
                        Expanded(child: primary),
                        Expanded(child: secondary),
                      ] else
                        Expanded(
                            child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [primary, secondary, ...more]),
                        )),
```

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:203-206
              child: Text('${wells.length}칸 · $_selection',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(

// lib/features/plates/presentation/widgets/condition_editor_panel.dart:233-238
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxHeight < 170 + 90 * scale) {
              return SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [header, child, footer]));
```

### `lib/features/plates/presentation/widgets/plate_grid.dart`

```dart
// lib/features/plates/presentation/widgets/plate_grid.dart:381
        MediaQuery.textScalerOf(context).scale(370);

// lib/features/plates/presentation/widgets/plate_grid.dart:741
          (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 2.0);
```

### `lib/features/plates/presentation/widgets/result_import_preview_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:156-159
              final scale = (MediaQuery.textScalerOf(context).scale(12) / 12)
                  .clamp(1.0, 2.0);
              final width = 84.0 * scale;
              final height = 64.0 * scale;
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:159
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:621-628
        next != null &&
        MediaQuery.sizeOf(context).width >=
            MediaQuery.textScalerOf(context).scale(300);
    final skip = TextButton(
        key: const ValueKey('sequential-skip'),
        onPressed: _saving ? null : _skip,
        child: Text(pinSkip
            ? '건너뛰기'
```
