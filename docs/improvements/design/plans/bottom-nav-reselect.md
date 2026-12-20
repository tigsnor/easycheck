# 10. 현재 하단 탭을 다시 누르면 최상단 이동

> 3단계 · 저장 피드백과 화면 이동 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/bottom-nav-reselect
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

현재 탭을 다시 눌러도 최상단으로 가지 않고 완료 메시지가 사라질 수 있다. 긴 실행 단계 목록을 보던 중 상단 저장 상태로 바로 돌아갈 수 있게 한다.

## The fix · 목표 동작

기존 _selectSection의 저장·새로고침 가드 바로 다음 줄에 아래 분기를 추가한다. 별도의 전역 스크롤 컨트롤러를 만들지 않는다.

```dart
if (isNativeMobile && widget.exitGuard == null && index == _section) {
  FocusManager.instance.primaryFocus?.unfocus();
  WorkspaceMotion.revealStart(context, _mobileScroll);
  return;
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_bottom_nav_reselect_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. experiment_detail_screen.dart에서 _section 재선택만 조기 반환한다. 다른 탭 선택의 기존 가드와 setState는 유지한다.
3. workspace_motion.dart의 revealStart가 미연결 컨트롤러, 240ms easeOut과 동작 줄이기 시 즉시 이동을 이미 처리한다. 현재 탭에 검색창이 없으므로 정상에서의 재선택은 포커스 해제만 한다.
4. 설계, 실행, 결과 요약의 PageStorageKey와 기존 컨트롤러의 dispose를 유지한다.

## Check it · 완료 기준

- [ ] 각 탭 하단에서 같은 탭을 누르면 offset이 0이 되고 선택 탭은 그대로다. 상단 재선택 시 키보드가 새로 열리지 않는다.
- [ ] 단계 저장 직후 재선택해도 완료 안내가 남는다. 미저장 메모와 스크롤 외 상태가 바뀌지 않는다.
- [ ] 저장·새로고침 중 이동을 막고 동작 줄이기에서 애니메이션 없이 이동한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'index == _section' lib/features/experiments/presentation/experiment_detail_screen.dart
flutter test test/app/mobile_bottom_nav_reselect_test.dart
flutter test test/features/experiments/presentation/note_usability_test.dart test/app/workspace_motion_test.dart
```

## Don’t touch · 변경 제외

다른 탭 전환, 데스크톱 이탈 확인, 저장 실패 시 자동 스크롤과 임시 저장. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/experiments/presentation/experiment_detail_screen.dart`

```dart
// lib/features/experiments/presentation/experiment_detail_screen.dart:180
  final _mobileScroll = ScrollController();

// lib/features/experiments/presentation/experiment_detail_screen.dart:283
    _mobileScroll.dispose();

// lib/features/experiments/presentation/experiment_detail_screen.dart:366-380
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

// lib/features/experiments/presentation/experiment_detail_screen.dart:390-395
                  child: ListView(
                    key: PageStorageKey('experiment-section-$_section'),
                    controller: _mobileScroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),

// lib/features/experiments/presentation/experiment_detail_screen.dart:494-506
  Future<void> _selectSection(int index) async {
    if (_isSaving || _isReloading) return;
    if (_desktopPlate != null &&
        (!await _plateGuard.requestExit() || !mounted)) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (_desktopPlate != null) _plateSummary = null;
      _desktopPlate = null;
      _section = index;
      _lastFinishedTaskMessage = null;
    });
```

### `lib/shared/presentation/workspace_motion.dart`

```dart
// lib/shared/presentation/workspace_motion.dart:29-37
  static void revealStart(BuildContext context, ScrollController scroll) {
    if (!scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(0,
          duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
    }
  }
```
