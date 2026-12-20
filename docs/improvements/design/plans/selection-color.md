# 4. 텍스트 선택 색상 통일

> 7단계 · 색상과 화면 전환 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/selection-color
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

커서와 선택 영역은 기본 테마에서 유도되므로 운영체제별로 인상이 다를 수 있다. 현재 청록색 강조색과의 차이가 있는지 먼저 실제 선택 화면에서 비교한다.

## The fix · 목표 동작

theme.dart의 base.copyWith에 모바일용 textSelectionTheme만 추가한다. 기존 primary는 #0F766E다.

```dart
textSelectionTheme: isNativeMobile
    ? TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionHandleColor: colors.primary,
        selectionColor: colors.primary.withValues(alpha: .22),
      )
    : base.textSelectionTheme,
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_selection_color_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. 기본 테마의 colors.primary를 그대로 사용한다. 포커스 테두리, 오류 테두리와 기존 TextTheme은 유지한다.
3. 로그인 일반 입력, 여러 줄 메모, 첨부 설명, 읽기 전용 Plate 이력과 연속 결과에서 선택 영역을 확인한다. iOS가 직접 그리는 핸들은 시스템 동작을 유지한다.
4. 오류색과 선택색이 겹치는 화면에서 본문 대비를 측정한다. 선택 시 본문 대비가 4.5:1 미만이면 alpha를 .16으로 낮추고 다시 측정한다.

## Check it · 완료 기준

- [ ] 선택 전후 커서가 식별되고 선택 영역 안의 검은 글자와 숫자가 읽힌다. 한글 조합·복사·전체 선택이 정상이다.
- [ ] 비밀번호 보안 표시, 비활성 필드, 오류 색상은 유지된다. 모바일 외 테마 비교에서 변경이 없다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'textSelectionTheme:' lib/app/theme.dart
flutter test test/app/mobile_selection_color_test.dart
flutter test test/app/readability_test.dart test/features/cloud/account_usability_test.dart
```

## Don’t touch · 변경 제외

브랜드 팔레트, well별 조건색, 텍스트 크기, 시스템 선택 메뉴, 복사 제한. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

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
// lib/app/theme.dart:7-13
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F766E),
    brightness: Brightness.light,
    primary: const Color(0xFF0F766E),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFCCFBF1),
    onPrimaryContainer: const Color(0xFF134E4A),

// lib/app/theme.dart:42-46
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  final text = base.textTheme.apply(bodyColor: ink, displayColor: ink);
  return base.copyWith(
    scaffoldBackgroundColor: background,
    textTheme: text.copyWith(
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:647-650
          TextField(
              controller: _email,
              focusNode: _emailFocus,
              onChanged: _onCredentialChanged,
```

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:755-762
                TextField(
                  controller: _notesController,
                  enabled: _editingEnabled,
                  minLines: 8,
                  maxLines: 16,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    labelText: '실행·관찰 메모',
```

### `lib/features/attachments/presentation/experiment_attachments_screen.dart`

```dart
// lib/features/attachments/presentation/experiment_attachments_screen.dart:667-674
                    TextField(
                        key: const ValueKey('attachment-description'),
                        controller: _description,
                        enabled: !_saving,
                        minLines: 2,
                        maxLines: 4,
                        decoration:
                            const InputDecoration(labelText: '설명 / 관찰 내용')),
```

### `lib/features/plates/presentation/plate_editor_screen.dart`

```dart
// lib/features/plates/presentation/plate_editor_screen.dart:2314-2317
                        child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: SelectableText(
                          '${_plateRevisionDate(revision.changedAt)}\n\n${revision.summary}'),
```

### `lib/features/plates/presentation/widgets/sequential_result_sheet.dart`

```dart
// lib/features/plates/presentation/widgets/sequential_result_sheet.dart:554-558
          child: TextField(
            key: const ValueKey('sequential-value'),
            controller: _value,
            focusNode: _focus,
            autofocus: widget.desktop || widget.missingOnly,
```
