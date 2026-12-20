# 17. 상단 상태 표시줄과 콘텐츠 경계 개선

> 7단계 · 색상과 화면 전환 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/progressive-fade
- **Needs new dependency** 없음

## Why · 사용자에게 미치는 영향

로그인은 상단 앱 바가 없지만 이미 SafeArea로 보호된다. 상태 표시줄과 실제로 겹친다는 근거가 없어 시각적 시험 항목으로 분류한다.

## The fix · 목표 동작

먼저 작은 기기에서 로그인 내용을 스크롤해 본다. 상단 경계에서 실제로 잘려 보이고 개선 효과가 있는 경우에만 아래 패턴을 사용한다.

```dart
Widget loginEdge(Widget child, bool scrolled) {
  if (!isNativeMobile) return child;
  return ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) {
      if (!scrolled || bounds.height <= 0) {
        return const LinearGradient(colors: [Colors.white, Colors.white])
            .createShader(bounds);
      }
      final end = (16 / bounds.height).clamp(0.0, 1.0).toDouble();
      return LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: const [Color(0x00FFFFFF), Color(0x26FFFFFF),
          Color(0x66FFFFFF), Color(0xB3FFFFFF), Colors.white],
        stops: [0, end * .25, end * .5, end * .75, end],
      ).createShader(bounds);
    },
    child: child,
  );
}
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_progressive_fade_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. plate_cloud_screen.dart의 모바일 _login만 대상이다. SafeArea와 Center를 유지한 상태로 키보드 열림·닫힘을 촬영하고 경계가 자연스러우면 적용을 생략한다.
3. 필요 시 세로 스크롤의 extentBefore > 0일 때만 16px 영역에 마스크를 적용한다. 스크롤 자식이 재생성되지 않도록 같은 ShaderMask를 유지하고 꺼진 상태는 불투명 흰색을 쓴다. bounds.height가 0이면 적용하지 않는다.
4. 고대비, 화면 읽기, 동작 줄이기, 필드 포커스, 오류 문구 표시 상태에서는 마스크를 끈다. 상태 표시줄 뒤로 본문을 옮기지 않는다.

## Check it · 완료 기준

- [ ] 로그인 첫 화면, 오류 문구, 키보드·가로 회전 시 글자가 흐려지거나 상태 표시줄에 닿지 않는다.
- [ ] 스크롤 위치와 입력값이 유지되고 화면이 짧아 스크롤되지 않으면 효과가 없다. 전후 차이가 없으면 적용 보류로 기록한다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'testWidgets(' test/app/mobile_progressive_fade_test.dart
flutter test test/app/mobile_progressive_fade_test.dart
flutter test test/app/mobile_account_start_test.dart test/features/cloud/account_usability_test.dart
```

## Don’t touch · 변경 제외

로그인 처리·오류 문구, SafeArea, 상단 닫기 버튼, 동적 아일랜드 영역과 시스템 UI 스타일. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:721-731
  Widget _login({required bool desktop}) => Scaffold(
        body: SafeArea(
            child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(desktop ? 32 : 16),
            child: SizedBox(
                width: 444,
                child: Card(
                    child: Padding(
                  padding: EdgeInsets.all(desktop ? 36 : 20),
                  child: Column(

// lib/features/cloud/plate_cloud_screen.dart:738-751
                              fit: BoxFit.scaleDown, child: _ProductName())),
                      const SizedBox(height: 32),
                      if (_busy) const LinearProgressIndicator(),
                      if (_client == null && _error != null)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error)))),
                      if (_client != null) ..._loginFields(),

// lib/features/cloud/plate_cloud_screen.dart:773-779
                      ],
                    ],
                  ),
                ))),
          ),
        )),
      );

// lib/features/cloud/plate_cloud_screen.dart:810
    if (!signedIn) return _login(desktop: false);
```

### `lib/app/easycheck_app.dart`

```dart
// lib/app/easycheck_app.dart:29-33
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
```

### `lib/app/theme.dart`

```dart
// lib/app/theme.dart:6-10
  const background = Color(0xFFF8FAFC);
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F766E),
    brightness: Brightness.light,
    primary: const Color(0xFF0F766E),
```
