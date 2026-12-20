# 22. 전체 화면 입력창 전환 효과 개선

> 7단계 · 색상과 화면 전환 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/adaptive-sheet-route
- **Needs new dependency** 기본안은 없음. iOS 읽기 전용 시제품에서만 stupid_simple_sheet 0.9.1+1 후보를 검증한다.

## Why · 사용자에게 미치는 영향

대부분의 편집 시트에는 이미 공통 전환과 닫기 보호가 있다. 회차 비교는 전환 설정이 다르고 결과 미리보기는 별도 높이를 사용한다. 새 전환은 읽기 전용 두 화면에 한정해 평가한다.

## The fix · 목표 동작

기본안은 회차 비교에도 WorkspaceMotion.sheet(context)를 전달하는 것이다. iOS의 새 시트는 아래 조건이 모두 맞을 때만 별도 시제품에서 비교한다.

```dart
// 기존 showModalBottomSheet<void>의 회차 비교 호출
sheetAnimationStyle: isNativeMobile ? WorkspaceMotion.sheet(context) : null,

// 선택 실험용 lib/shared/presentation/preview_sheet.dart
// import 'package:stupid_simple_sheet/stupid_simple_sheet.dart';

Route<void> iosPreviewRoute(Widget page) =>
    StupidSimpleGlassSheetRoute<void>(
      child: SafeArea(child: page),
      blurBehindBarrier: false,
      draggable: true,
    );
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_adaptive_sheet_route_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. round_comparison.dart가 기존 220ms 열기·160ms 닫기와 동작 줄이기 설정을 쓰도록 한다. 결과 가져오기 전체 미리보기의 .95와 회차 비교의 .96 높이는 첫 비교에서 유지한다.
3. 별도 시제품에서는 isNativeMobile && defaultTargetPlatform == TargetPlatform.iOS && !MediaQuery.disableAnimationsOf(context) && const bool.fromEnvironment('PREVIEW_IOS_SHEET')를 모두 만족할 때만 Navigator.of(context).push<void>(iosPreviewRoute(page))로 분기한다. 나머지는 기존 모달을 호출한다.
4. 기존의 내부 제목·닫기·본문을 재사용한다. 새 라우트에서 외부 높이 제약이나 SafeArea를 중복하지 않는다. 닫기 버튼은 한 개이며 기기 상단 영역과 겹치지 않아야 한다.
5. _showTool의 editing, 세포·배지·첨부·새 실험의 isDismissible: false와 enableDrag: false를 유지한다. 미리보기에서 아래로 당길 때 원래 편집창 입력이 그대로 남아야 한다. 기존 방식 대비 이점이 없으면 시제품 의존성과 분기는 채택하지 않는다.

## Check it · 완료 기준

- [ ] 회차 비교와 미리보기에서 닫기, 아래로 당기기, Android 뒤로가기로 정확히 한 겹만 닫힌다. 스크롤 도중 실수로 닫히지 않는다.
- [ ] 입력 시트는 바깥 탭과 드래그로 폐기할 수 없다. 닫기 취소 후 동일한 텍스트와 선택이 복원된다.
- [ ] 동작 줄이기에서는 추가 전환이 없고 iPhone 상단 센서와 Android 시스템 영역을 침범하지 않는다. 작은 화면·큰 글씨에서 X가 하나만 보인다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'WorkspaceMotion.sheet(context)' lib/features/plates/presentation/widgets/round_comparison.dart
flutter test test/app/mobile_adaptive_sheet_route_test.dart
flutter test test/app/workspace_motion_test.dart test/features/plates/presentation/round_comparison_test.dart test/features/plates/presentation/mobile_result_import_test.dart test/features/attachments/experiment_attachments_screen_test.dart
```

## Don’t touch · 변경 제외

기본 편집창의 종료 보호, 저장 결과 타입과 PopScope, 패널 내부 입력값, 바깥 앱 내비게이터. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/shared/presentation/workspace_motion.dart`

```dart
// lib/shared/presentation/workspace_motion.dart:10-18
  static Duration duration(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 220),
              reverseDuration: Duration(milliseconds: 160));
```

### `lib/features/plates/presentation/widgets/round_comparison.dart`

```dart
// lib/features/plates/presentation/widgets/round_comparison.dart:24-46
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: .96,
      child: SafeArea(
        top: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: Row(children: [
              Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleLarge)),
              IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(child: body),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:1170-1178
    return showModalBottomSheet<T>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: !editing,
      isDismissible: !editing,
      enableDrag: !editing,
      builder: builder,

// lib/features/plates/presentation/plate_editor_screen.dart:1203-1209
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PlateExportSheet(

// lib/features/plates/presentation/plate_editor_screen.dart:1238-1245
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(

// lib/features/plates/presentation/plate_editor_screen.dart:1269
    await _showTool<void>(

// lib/features/plates/presentation/plate_editor_screen.dart:1309
                  await _showTool<void>(

// lib/features/plates/presentation/plate_editor_screen.dart:1440
    await _showTool<void>(

// lib/features/plates/presentation/plate_editor_screen.dart:1537
    final draft = await _showTool<_BulkResultImportDraft>(

// lib/features/plates/presentation/plate_editor_screen.dart:1582
    final draft = await _showTool<_DilutionDraft>(

// lib/features/plates/presentation/plate_editor_screen.dart:1662
    final group = await _showTool<WellGroup>(

// lib/features/plates/presentation/plate_editor_screen.dart:1734-1739
    await _showTool<void>(
      context: context,
      editing: true,
      expand: false,
      maxWidth: 860,
      builder: (_) => SequentialResultSheet(

// lib/features/plates/presentation/plate_editor_screen.dart:1823-1830
    final draft = await showModalBottomSheet<CellConditionDraft>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => CellConditionSheet(

// lib/features/plates/presentation/plate_editor_screen.dart:1863-1870
    final draft = await showModalBottomSheet<AssayConditionDraft>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => AssayConditionSheet(

// lib/features/plates/presentation/plate_editor_screen.dart:1903-1908
    final draft = await _showTool<MediumChangeDraft>(
      context: context,
      editing: true,
      expand: false,
      maxWidth: 920,
      builder: (_) => MediumChangeSheet(

// lib/features/plates/presentation/plate_editor_screen.dart:1990
    final draft = await _showTool<_WellRecordDraft>(

// lib/features/plates/presentation/plate_editor_screen.dart:2289-2296
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(

// lib/features/plates/presentation/plate_editor_screen.dart:2767-2775
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.95,
        child: preview,
      ),
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:229-236
      await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          sheetAnimationStyle: WorkspaceMotion.sheet(context),
          isDismissible: false,
          enableDrag: false,
          builder: editor);
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:1014-1019
      final request = await showModalBottomSheet<_BackupRestoreRequest>(
        context: context,
        sheetAnimationStyle: WorkspaceMotion.sheet(context),
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _BackupRestoreSheet(

// lib/features/experiments/presentation/experiments_home_screen.dart:1113-1120
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: WorkspaceMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _CreateExperimentSheet(
```

### `lib/features/plates/presentation/widgets/assay_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/assay_condition_sheet.dart:503-515
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: ConditionEntrySheet(
        kind: 'assay',
        title: '배지·용매 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
```

### `lib/features/plates/presentation/widgets/cell_condition_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/cell_condition_sheet.dart:571-583
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: ConditionEntrySheet(
        kind: 'cell',
        title: '세포 조건',
        wells: widget.wells,
        preview: preview,
        onApply: _apply,
        onClose: _close,
        child: fields,
```

### `lib/features/plates/presentation/widgets/condition_editor_panel.dart`

```dart
// lib/features/plates/presentation/widgets/condition_editor_panel.dart:209-214
        IconButton(
            key: ValueKey('close-$kind-condition'),
            tooltip: '닫기',
            onPressed: onClose,
            icon: const Icon(Icons.close)),
      ]),
```

### `lib/features/plates/presentation/widgets/result_import_preview_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/result_import_preview_sheet.dart:81-86
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(widget.plate.hasMultipleRounds
            ? '${widget.plate.roundNumber}회차 · 결과 미리보기'
            : '전체 결과 미리보기'),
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
