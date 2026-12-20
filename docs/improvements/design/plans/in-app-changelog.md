# 1. 업데이트 후 변경 사항 안내

> 8단계 · 버전과 변경 안내 · Android와 iOS · 기준 커밋 `3aaece3`
> [전체 일정과 적용 순서](../README.md) · [검토 결과](../findings.md)

- **Link** https://flutterpro.design/details/md/in-app-changelog
- **Needs new dependency** package_info_plus ^9.0.1로 버전 조회, shared_preferences ^2.5.5로 기기 상태 보관, pub_semver ^2.2.0으로 정렬한다.

## Why · 사용자에게 미치는 영향

새 기능과 수정된 동작을 모르면 업데이트 후에도 이전의 긴 입력 절차를 반복할 수 있다. 실험을 진행 중이거나 복구 확인이 필요한 경우에는 변경 안내가 기록 흐름을 가리지 않아야 한다.

## The fix · 목표 동작

lib/shared/presentation/mobile_changelog.dart에 기기별 버전 비교와 안내 상태를 둔다. 다음 버전의 실제 배포가 확정된 문구만 최신순으로 등록한다.

```dart
import 'package:pub_semver/pub_semver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';

const releaseNotes = <String, List<String>>{};
const seenKey = 'platenote.mobile.last_seen_version';

List<String> unseenChanges(String last, String current,
    Map<String, List<String>> notes) {
  final from = Version.parse(last);
  final to = Version.parse(current);
  final versions = notes.keys.map(Version.parse)
      .where((v) => v > from && v <= to).toList()
    ..sort((a, b) => b.compareTo(a));
  return [for (final v in versions) ...notes[v.toString()]!];
}

Future<List<String>> pendingNotes(SharedPreferencesAsync prefs) async {
  final current = (await PackageInfo.fromPlatform()).version;
  final last = await prefs.getString(seenKey);
  final now = Version.parse(current);
  if (last == null) {
    await prefs.setString(seenKey, current);
    return const [];
  }
  if (Version.parse(last) >= now) return const [];
  final result = unseenChanges(last, current, releaseNotes);
  if (result.isEmpty) await prefs.setString(seenKey, current);
  return result;
}
// 안내를 닫은 후 표시한 버전만 기록한다.
// await prefs.setString(seenKey, displayedVersion);
```

### 모바일 적용 경계

기기 판별은 화면 너비와 분리한다. `lib/shared/presentation/mobile_input.dart`의 `isNativeMobile`을 재사용한다. 이 값은 웹을 제외한 Android와 iOS에서만 참이다. 명시적인 데스크톱 화면에서는 기존 입력 동작을 유지한다. `part of` 파일의 import는 상위 라이브러리에 둔다.

## Steps · 구현 순서

1. `test/app/mobile_in_app_changelog_test.dart`에 아래 완료 기준을 먼저 작성한다. 기존 테스트의 가짜 저장소와 위젯 구성을 재사용한다. 재현 전 상태를 기록한다.
2. pubspec.yaml의 직접 의존성을 확인한다. package_info_plus가 있으면 재사용한다. SharedPreferencesAsync에 seenKey만 기록한다. 개인 식별자와 실험 데이터는 넣지 않는다.
3. 네이티브 앱의 첫 홈 구성에서 한 번만 PackageInfo.fromPlatform().version과 이전 값을 읽는다. 첫 설치 또는 기능 도입 후 첫 실행은 현재 버전만 저장한다. 같은 버전과 다운그레이드는 아무것도 쓰지 않는다. 형식 오류는 화면을 막지 않게 처리하고 잘못된 저장값만 현재 버전으로 복구한다. pendingNotes의 호출부에서 Version.parse의 FormatException과 플랫폼 조회 예외를 처리한다. 현재 설치 버전을 해석할 수 없을 때는 이전 값을 덮어쓰지 않는다.
4. 업데이트 시 unseenChanges를 계산한다. 문구가 없으면 현재 버전만 기록한다. 새 문구가 있으면 계정 홈 또는 로컬 홈의 첫 안전한 프레임에 변경 내용을 자동으로 보여준다. 로그인 중, 복구·알림 이동·편집 도중에는 대기한다.
5. 한 번에 하나의 스크롤 가능한 안내창과 확인 버튼을 사용한다. 닫는 순간 현재 버전을 기록하고 세션 표시 플래그를 갱신한다. 저장 실패나 재빌드가 표시 루프를 일으키지 않도록 한다. 같은 설치에서 계정 전환을 해도 중복 표시하지 않는다.
6. 빈 배포 목록은 의도적이다. 릴리스 전에 실제 배포 승인 문구를 추가하고 중간 버전을 건너뛰는 테스트에는 별도 가짜 목록을 주입한다.

## Check it · 완료 기준

- [ ] 첫 설치, 첫 도입, 재실행, 빌드 번호만 변경, 다운그레이드에는 표시되지 않는다. 1.0.0에서 1.2.0으로 올라가면 1.2.0과 1.1.0 문구만 한 번 나온다.
- [ ] 안내를 닫고 앱을 다시 열거나 계정을 바꿔도 중복되지 않는다. 1.10.0이 1.9.0보다 최신으로 판정된다.
- [ ] 강제 오프라인, 저장소 실패, 알림 진입, 노트 복구 대기 시 실험 화면 진입과 복구 결정을 방해하지 않는다.

기본 화면은 390×844, 좁은 화면은 320×640 논리 픽셀로 확인한다. 테스트의 플랫폼을 Android와 iOS로 각각 바꾸고 종료 후 원복한다. 공유 경로는 비모바일 분기가 그대로인지 대조한다.

아래 명령은 구현 세션에서 프로젝트 루트 기준으로 실행한다. 검색은 지정 파일에 일치하는 코드가 있어야 한다. 동작은 새 테스트와 기존 회귀 테스트로 확인한다.

```sh
dart analyze
rg -F 'unseenChanges(' lib/shared/presentation/mobile_changelog.dart
flutter test test/app/mobile_in_app_changelog_test.dart
flutter test test/app/mobile_account_start_test.dart test/features/reminders/reminder_navigation_test.dart test/features/experiments/presentation/note_recovery_test.dart
```

## Don’t touch · 변경 제외

계정·실험 레코드 및 서버, 배포 전 문구의 노출, 강제 업데이트, 외부 원격 설정이나 사용자 추적. 웹·PC 화면, 서버 스키마와 동기화 형식은 유지한다. 명시한 의존성 외의 패키지나 관련 없는 리팩터링을 추가하지 않는다.

## STOP if · 중단 조건

기준 코드와 현재 구현의 의미가 달라졌거나, 제외 범위 변경이 필요하거나, 같은 검사가 두 번 실패하면 해당 항목의 작업을 멈추고 원인과 재현 절차를 기록한다. 앞선 단계에서 줄 번호만 달라진 경우에는 인용한 코드와 주변 함수를 기준으로 다시 찾는다.

## When you’re done · 결과 보고

사용자가 확인할 화면과 변경 동작을 두 문장으로 설명한다. 자동 테스트 결과, 실기기에서 확인한 범위, 남은 제약을 구분한다.

## Where · 현재 코드와 확인 지점

아래는 기준 커밋의 발췌다. 변경할 곳과 회귀 검사용 비교 지점을 함께 담았다. 위 구현 순서에서 지정한 경로에만 수정한다.

### `pubspec.yaml`

```yaml
# pubspec.yaml:4-14
version: 0.1.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  crypto: ^3.0.7
  file_picker: ^11.0.2
  http: ^1.6.0
```

### `lib/app/easycheck_app.dart`

```dart
// lib/app/easycheck_app.dart:15-25
  Widget build(BuildContext context) {
    final mobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    const provided = bool.hasEnvironment('SUPABASE_URL') ||
        bool.hasEnvironment('SUPABASE_PUBLISHABLE_KEY');
    // Never silently start writing new phone records locally in a build
    // with a missing or incomplete deployment configuration.
    final useAccount = provided ||
        (mobile && !const bool.fromEnvironment('PLATENOTE_LOCAL_ONLY'));
    return MaterialApp(

// lib/app/easycheck_app.dart:29-40
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
      home: useAccount
          ? PlateCloudScreen(
              previousRecords: mobile
                  ? const LocalDataRecoveryListener(
                      child: ExperimentsHomeScreen(legacyOnly: true))
                  : null)
          : const LocalDataRecoveryListener(child: localHome),
```

### `lib/features/cloud/plate_cloud_screen.dart`

```dart
// lib/features/cloud/plate_cloud_screen.dart:298-305
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.createClient == null && !PlateCloudScreen.configured) {
      _error = '서버 연결 설정이 빠진 앱입니다. 서버 주소와 공개 키가 설정된 버전을 사용해 주세요.';
      return;
    }
    try {

// lib/features/cloud/plate_cloud_screen.dart:781-789
  @override
  Widget build(BuildContext context) {
    final signedIn = _client?.signedIn == true;
    if (_useDesktop) {
      return Theme(
        data: _desktopTheme(Theme.of(context)),
        child: signedIn || _workspace != null
            ? _DesktopWorkspace(
                editor: _workspace?.editor,

// lib/features/cloud/plate_cloud_screen.dart:810-821
    if (!signedIn) return _login(desktop: false);
    return _MobileWorkspace(
      email: _email.text.trim(),
      search: _search,
      experiments: _experiments,
      filter: _filter,
      onFilter: _selectFilter,
      busy: _busy,
      error: _error,
      listFailed: _listFailed,
      onRefresh: () => _run(_load),
      onSignOut: _signOut,
```

### `lib/features/cloud/mobile_workspace.dart`

```dart
// lib/features/cloud/mobile_workspace.dart:32-42
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(fit: BoxFit.scaleDown, child: _ProductName()),
        actions: [
          TextButton(
              onPressed: busy ? null : onSignOut, child: const Text('로그아웃')),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),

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

// lib/features/experiments/presentation/experiments_home_screen.dart:428-436
              body: SafeArea(
                child: RefreshIndicator(
                  onRefresh: () => _loadExperiments(showLoading: false),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
                    children: [
                      if (widget.legacyOnly)
                        const Text('이전 기록과 변경 사항은 이 기기에만 저장되며 계정과 동기화되지 않습니다.')
```
