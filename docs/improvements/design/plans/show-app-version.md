# 12. 앱 버전 및 빌드 번호 표시

> 8단계 · 버전과 변경 안내 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/show-app-version
- **Needs new dependency** package_info_plus ^9.0.1. 설치된 앱의 version과 buildNumber를 확인한다.

## Why · 사용자에게 미치는 영향

오류를 제보할 때 로그인에 실패한 사람도 버전과 빌드 번호를 확인할 수 있어야 한다. 계정 전용 설정 화면을 새로 만들지 않고 현재 로그인과 홈에서 접근할 수 있게 한다.

## The fix · 목표 동작

lib/shared/presentation/mobile_version.dart에 앱 메타데이터 읽기를 한 번만 수행하는 위젯을 둔다. 버전은 설치된 패키지에서 읽고 상수로 적지 않는다.

```dart
import 'package:package_info_plus/package_info_plus.dart';

Future<String> readVersionLabel() async {
  final info = await PackageInfo.fromPlatform();
  if (info.version.trim().isEmpty) return '버전 정보 확인 불가';
  return info.buildNumber.trim().isEmpty
      ? '버전 ${info.version}'
      : '버전 ${info.version} (빌드 ${info.buildNumber})';
}
// MobileVersionLabel의 State 안
late final Future<String> _label = readVersionLabel();

@override
Widget build(BuildContext context) => FutureBuilder<String>(
  future: _label,
  builder: (context, state) => Text(
    state.hasError ? '버전 정보 확인 불가' : (state.data ?? '버전 확인 중'),
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant),
  ),
);
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_show_app_version_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. pubspec.yaml에 package_info_plus를 직접 선언한다. 기존 win32 5.x와 호환되는 9.x부터 검증하고 강제 override는 사용하지 않는다.
3. 로그인 카드 하단의 이전 기록 버튼 조건문 밖에 if (isNativeMobile) const MobileVersionLabel()을 배치한다. 서버 초기화 실패 시에도 버전이 표시되게 한다.
4. 내 실험에서는 계정 이메일 아래 보조 행으로 두고 기존 새로고침·로그아웃 영역에 버튼을 추가하지 않는다. 로컬 단독 사용은 이전 기록 홈의 안내 아래에 같은 표시를 둔다.
5. 버전 조회 실패는 인증·목록 오류와 분리한다. 테스트에는 PackageInfo.setMockInitialValues로 가상 버전과 빌드를 공급하고 버전 안내 기능과 동일한 메타데이터를 쓴다.

## Check it · 완료 기준

- [ ] 로그인 전, 로그인 후, 이전 기기 홈에서 발행한 패키지와 같은 버전과 빌드가 표시된다. 테스트 값 1.2.3, 42이면 버전 1.2.3 (빌드 42)다.
- [ ] 빌드 번호가 비었거나 조회가 실패해도 로그인과 새 실험이 가능하다. 버전 정보에 계정·서버 주소를 포함하지 않는다.
- [ ] 작은 화면에서 여러 줄로 표시되어도 버튼이 가려지지 않는다. 홈에서 검색어를 바꿔도 매번 네이티브 요청을 보내지 않는다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'MobileVersionLabel(' lib/features/cloud/mobile_workspace.dart
flutter test test/app/mobile_show_app_version_test.dart
flutter test test/app/mobile_account_start_test.dart test/features/cloud/account_usability_test.dart
```

## Don’t touch · 변경 제외

실제 배포 버전, 번들 ID, 앱 명칭, 인증·로그아웃, 별도 업데이트 서버. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `pubspec.yaml`

```yaml
# pubspec.yaml:1-12
name: easycheck
description: A mobile-first Flutter lab notebook for 96-well plate experiment planning, dilution calculation, and result management.
publish_to: 'none'
version: 0.1.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  crypto: ^3.0.7
```

### `lib/app/easycheck_app.dart`

```dart
// lib/app/easycheck_app.dart:25-36
    return MaterialApp(
      title: 'PlateNote',
      debugShowCheckedModeBanner: false,
      theme: buildEasyCheckTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
      home: useAccount
          ? PlateCloudScreen(
              previousRecords: mobile
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:721-730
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

// lib/features/cloud/plate_cloud_screen.dart:751-755
                      if (_client != null) ..._loginFields(),
                      if (widget.previousRecords case final records?) ...[
                        const SizedBox(height: 20),
                        const Divider(),
                        TextButton.icon(

// lib/features/cloud/plate_cloud_screen.dart:770-775
                          icon: const Icon(Icons.history),
                          label: const Text('이전 기기 기록 열기'),
                        ),
                      ],
                    ],
                  ),

// lib/features/cloud/plate_cloud_screen.dart:810-813
    if (!signedIn) return _login(desktop: false);
    return _MobileWorkspace(
      email: _email.text.trim(),
      search: _search,
```

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:32-40
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(fit: BoxFit.scaleDown, child: _ProductName()),
        actions: [
          TextButton(
              onPressed: busy ? null : onSignOut, child: const Text('로그아웃')),
          const SizedBox(width: 8),
        ],

// lib/features/cloud/mobile_workspace.dart:123-138
  Widget _header(BuildContext context, String query, int count) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.cloud_outlined,
              size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall)),
        ]),
        const SizedBox(height: 12),
```

### `lib/features/experiments/presentation/experiments_home_screen.dart`

```dart
// lib/features/experiments/presentation/experiments_home_screen.dart:406-411
            child: Scaffold(
              appBar: AppBar(
                title: Text(widget.legacyOnly ? '이전 기기 기록' : 'PlateNote'),
                actions: [
                  IconButton(
                    tooltip: '최근 삭제한 작업',

// lib/features/experiments/presentation/experiments_home_screen.dart:435-440
                      if (widget.legacyOnly)
                        const Text('이전 기록과 변경 사항은 이 기기에만 저장되며 계정과 동기화되지 않습니다.')
                      else
                        Text(
                          '실험 노트',
                          style: Theme.of(
```
