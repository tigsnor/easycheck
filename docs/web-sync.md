# 휴대폰과 PC에서 같은 실험 이어쓰기

PlateNote의 계정 실험은 이메일·비밀번호로 로그인한 연구원이 두 기기에서 같은 실험 노트와 96-well Plate를 이어서 쓰는 기능이다. 실행 단계와 실제 시각, 관찰 메모, 노트 이력, 세포·배지 조건과 측정값을 계정에 저장한다. 계정마다 자신이 만든 실험이 보인다. 기존 휴대폰 노트와 첨부는 로컬 저장소에서 사용할 수 있다.

## Supabase 프로젝트 연결

휴대폰과 PC에서 실기기 테스트를 하려면 두 기기가 접근할 수 있는 같은 HTTPS 프로젝트가 필요하다. 새 테스트용 Supabase 프로젝트를 만들고 아래 순서로 연결한다.

1. Supabase CLI를 설치하고 저장소 루트에서 다음 명령을 실행한다. `PROJECT_REF`에는 대시보드에 표시된 프로젝트 참조 ID를 입력한다.

   ```sh
   supabase login
   supabase link --project-ref "$PROJECT_REF"
   supabase migration list
   supabase db push
   ```

   마이그레이션은 실험·결과 테이블, Plate 동기화, 실험 노트 동기화를 순서대로 추가한다. 이전 시험판에서 입력한 측정값도 계정 실험에서 계속 열린다. [실험·결과 SQL](../supabase/migrations/20261209000000_private_experiment_results.sql) · [Plate 동기화 SQL](../supabase/migrations/20261211000000_account_plate_sync.sql) · [실험 노트 동기화 SQL](../supabase/migrations/20261212000000_account_note_sync.sql)

   이미 Plate 동기화를 쓰는 프로젝트에는 대시보드의 SQL Editor에서 세 번째 SQL 파일 전체를 한 번 실행한다. 세 번째 SQL 적용 후 계정 실험을 열면 설계·실행·결과 탭이 있는 실험 노트가 열린다.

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

1. 휴대폰에서 계정 A로 로그인해 계정 실험을 하나 만든다. 96-well 화면의 A1~A6에 세포·배지 조건을 지정하고 A1에 `0 OD`를 저장한다. Plate 제목 아래에 `서버 저장 완료`가 표시되는지 확인한다.
2. PC에서 같은 계정으로 로그인해 실험을 연다. 세포·배지 탭과 결과 탭에서 저장한 조건과 값을 확인한 뒤 A7에 값을 입력한다. 휴대폰에서 **Plate 더보기 → 서버에서 다시 읽기**를 눌러 A7을 확인한다.
3. 두 기기에서 같은 Plate를 열어 둔 상태에서 PC에 먼저 저장한다. 휴대폰의 이전 화면에서 저장하면 충돌 안내가 표시된다. **최신 Plate 불러오기**에서 변경을 폐기할지 확인하고, 최신 기록이 나타나면 입력을 다시 적용한다. 충돌은 Plate 단위로 확인하므로 다른 well을 수정해도 최신 Plate를 불러와야 할 수 있다.
4. PC에서 로그아웃하고 계정 B로 로그인한다. 실험 목록에서 계정 B의 기록만 보이는지 확인한다. 브라우저 페이지를 다시 열면 다시 로그인한다.

실험 노트는 **실행 탭**에서 한 단계의 시작·완료를 저장하고, 관찰 메모를 추가한 뒤 상단의 **저장**을 눌러 확인한다. PC에서 같은 계정 실험을 열면 단계 상태·시각·메모를 볼 수 있다. PC에서 추가 메모를 저장한 뒤 휴대폰에서 상단의 새로고침을 눌러 확인한다. 다른 기기가 노트를 먼저 저장했을 때는 최신 노트를 읽어 다시 편집한다. 최신 기록을 가져오지 못하면 현재 입력이 화면에 남는다.

계정 실험은 온라인에서 편집한다. 실험 전체의 완료·보관, 기기 종료 알림, 파일 첨부와 기존 휴대폰 기록 가져오기는 후속 작업이다. 계정 실험에서도 단계의 완료 시각과 예정 시간을 기록할 수 있다. Plate 템플릿은 각 기기에서 사용할 수 있다.

## 외부 계정 없이 SQL 검증

Docker와 Supabase CLI가 있는 개발 PC에서 저장소 루트 기준으로 시작한다. 이 테스트는 로컬 데이터베이스에서 두 계정 역할로 실행하고 테스트 트랜잭션을 롤백한다.

```sh
supabase start
supabase test db
supabase stop
```

기존 로컬 개발 DB에 새 마이그레이션을 적용하려면 `supabase migration up --local`을 실행한다. 로컬 Studio에서 테스트 사용자를 만들고 `supabase status`에 표시된 API URL과 공개 키로 브라우저 로그인을 확인할 수 있다. PC의 `127.0.0.1` 주소는 휴대폰에서 자기 자신을 가리키므로 두 실기기 검증에는 두 기기가 접근할 수 있는 HTTPS 주소를 사용한다. [계정 권한 SQL 테스트](../supabase/tests/private_experiment_results.sql) · [Plate 저장 SQL 테스트](../supabase/tests/account_plate_sync.sql) · [노트 저장 SQL 테스트](../supabase/tests/account_note_sync.sql)
