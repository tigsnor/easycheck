# 휴대폰과 PC에서 같은 실험 이어쓰기

PlateNote의 계정 실험은 이메일·비밀번호로 로그인한 연구원이 두 기기에서 실험 제목과 96-well 결과값·단위를 이어서 기록하는 기능이다. 각 계정에는 자신이 만든 실험만 보인다. 휴대폰에 이미 저장된 로컬 노트와 첨부는 기존 저장소에 보관한다.

## Supabase 프로젝트 연결

휴대폰과 PC에서 실기기 테스트를 하려면 두 기기가 접근할 수 있는 같은 HTTPS 프로젝트가 필요하다. 새 테스트용 Supabase 프로젝트를 만들고 아래 순서로 연결한다.

1. Supabase CLI를 설치하고 저장소 루트에서 다음 명령을 실행한다. `PROJECT_REF`에는 대시보드에 표시된 프로젝트 참조 ID를 입력한다.

   ```sh
   supabase login
   supabase link --project-ref "$PROJECT_REF"
   supabase migration list
   supabase db push
   ```

   마이그레이션은 실험·결과 테이블, 계정별 접근 정책, 저장 전 버전을 확인하는 함수 `save_well_result`를 생성한다. [마이그레이션 SQL](../supabase/migrations/20261209000000_private_experiment_results.sql)

2. 대시보드의 Authentication에서 Email 제공자를 활성화한다. 실험실 초대제로 운영할 경우 신규 사용자 가입을 끄고, Authentication → Users → Add user → Create new user에서 테스트 연구원별 이메일과 비밀번호를 등록한다. 즉시 테스트할 계정은 이메일 확인을 완료한 상태로 생성한다.
3. 프로젝트의 Connect 화면에서 Project URL과 **Publishable key**를 확인한다. 앱에 포함되는 키는 공개 키여야 한다. 구형 프로젝트에서는 `anon` 키도 지원한다. `service_role`과 `sb_secret_…` 키는 서버 관리용이다.
4. 개발 셸에 공개 연결 정보를 지정한다. 각 빌드 명령은 같은 셸에서 실행한다.

   ```sh
   export SUPABASE_URL='https://PROJECT_REF.supabase.co'
   export SUPABASE_PUBLISHABLE_KEY='sb_publishable_여기에_프로젝트_공개키'
   flutter pub get
   flutter run -d chrome --web-port 3000 \
     --dart-define=SUPABASE_URL="$SUPABASE_URL" \
     --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY"
   ```

5. 모바일 기기를 연결하고 `flutter devices`에 표시된 ID로 실행한다. 모바일에서는 홈의 **계정 실험 열기**를 누르고, 웹에서는 첫 로그인 화면을 사용한다.

   ```sh
   flutter run -d "$DEVICE_ID" \
     --dart-define=SUPABASE_URL="$SUPABASE_URL" \
     --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY"
   ```

## 배포용 웹 빌드

```sh
flutter build web --release --no-web-resources-cdn \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY"
```

생성된 `build/web` 디렉터리 전체를 HTTPS 정적 호스팅에 게시한다. 예를 들어 Cloudflare Pages의 정적 파일 업로드를 사용할 수 있다. URL과 공개 키는 빌드 시 결정되므로 프로젝트가 바뀌면 웹과 모바일을 각각 다시 빌드한다. 설정값을 모두 생략한 웹 빌드는 해당 브라우저의 로컬 실험 노트를 연다.

## 두 기기에서 확인

1. 휴대폰에서 계정 A로 로그인해 실험을 하나 만들고 A1에 `0 OD`를 저장한다.
2. PC에서 같은 계정으로 로그인해 실험을 열고 A1의 값과 단위를 확인한다. B1에 다른 값을 저장한 뒤 휴대폰 Plate를 새로고침해 확인한다.
3. 두 기기에서 같은 A1 편집창을 연다. PC에서 먼저 저장하고 휴대폰의 이전 화면에서 다른 값을 저장해 본다. 휴대폰은 충돌을 안내하고 입력값을 보존해야 한다. 최신 서버 값을 확인한 뒤 원하는 값을 다시 저장한다.
4. PC에서 로그아웃하고 계정 B로 로그인한다. 실험 목록에 A의 기록이 보이지 않아야 한다. 연구원이 브라우저 페이지를 다시 열거나 새로고침하면 다시 로그인한다. Plate 안의 새로고침 버튼은 현재 로그인 세션에서 최신 기록을 읽는다.

## 외부 계정 없이 SQL 검증

Docker와 Supabase CLI가 있는 개발 PC에서 저장소 루트 기준으로 시작한다. 이 테스트는 로컬 데이터베이스에서 두 계정 역할로 실행하고 테스트 트랜잭션을 롤백한다.

```sh
supabase start
supabase test db
supabase stop
```

기존 로컬 개발 DB에 새 마이그레이션을 적용하려면 `supabase migration up --local`을 실행한다. 로컬 Studio에서 테스트 사용자를 만들고 `supabase status`에 표시된 API URL과 공개 키로 브라우저 로그인을 확인할 수 있다. PC의 `127.0.0.1` 주소는 휴대폰에서 자기 자신을 가리키므로 두 실기기 검증에는 두 기기가 접근할 수 있는 HTTPS 주소를 사용한다. [계정 권한·동시 저장 SQL 테스트](../supabase/tests/private_experiment_results.sql)
