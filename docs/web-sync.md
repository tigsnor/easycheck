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

   마이그레이션은 실험·결과 테이블, Plate 동기화, 실험 노트 동기화, 최근 저장 시각을 순서대로 추가한다. 이전 시험판에서 입력한 측정값도 계정 실험에서 계속 열린다. [실험·결과 SQL](../supabase/migrations/20261209000000_private_experiment_results.sql) · [Plate 동기화 SQL](../supabase/migrations/20261211000000_account_plate_sync.sql) · [실험 노트 동기화 SQL](../supabase/migrations/20261212000000_account_note_sync.sql)

   이미 Plate 동기화를 쓰는 프로젝트에는 대시보드의 SQL Editor에서 세 번째 SQL 파일 전체를 한 번 실행한다. 세 번째 SQL 적용 후 계정 실험을 열면 설계·실행·결과 탭이 있는 실험 노트가 열린다. 최근 저장순 정렬이 필요하면 [네 번째 SQL 적용 방법](experiment-activity.md)을 따른다. 이 단계 전에도 PC 웹 편집 기능은 작동한다.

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

## PC 웹에서 노트와 Plate 편집하기

계정에 연결한 웹에서 창 너비가 1,024px 이상이고 높이가 560px 이상이면 PC용 화면이 열린다. 창을 줄여도 편집 중인 노트와 입력값은 유지된다. 작은 창에서는 작업 영역을 스크롤할 수 있다.

- 왼쪽 **내 실험**에서 제목으로 검색하거나 **+** 버튼으로 실험을 만든다. 휴대폰에서 바꾼 실험을 찾을 때는 **실험 목록 새로고침**을 누른다. 열린 노트와 Plate의 내용은 각각의 서버 다시 읽기 버튼으로 갱신한다.
- **실행**에서는 왼쪽에 단계별 상태와 시각, 오른쪽에 관찰 메모가 표시된다. 단계 시작·완료는 즉시 저장된다. 메모와 설계 변경은 **저장** 또는 `Ctrl+S`(Mac은 `Cmd+S`)로 저장한다.
- **단계 구성 편집**에서 왼쪽 목록의 손잡이를 끌어 순서를 바꾸고 오른쪽에서 선택한 단계를 편집한다. **노트에 적용** 또는 `Ctrl+Enter`(Mac은 `Cmd+Enter`)로 초안에 반영한 뒤 노트를 저장한다.
- **96-well Plate**의 전체 보기에서는 8행 12열의 칸이 같은 크기의 정사각형으로 표시된다. 마우스로 드래그하거나 기준 칸을 선택한 뒤 Shift를 누르고 다른 칸을 클릭한다. 방향키로 이동하고 Shift와 방향키를 함께 눌러 범위를 조절한다. 터치로는 기존처럼 길게 누르고 끈다.
- **요약·점검**의 경고 수는 준비 점검 항목 수다. 점검 목록에 표시된 좌표를 누르면 해당 칸으로 이동한다. **분석 보기**의 경고 수는 결과가 있는 각 조건에 표시된 기준 경고의 합계다. 같은 경고가 여러 조건에 발생하면 조건별로 센다. 경고 표시 위에 마우스를 올리면 내용을 미리 볼 수 있다.
- **실행 취소**로 마지막 Plate 변경을 되돌린다. **더보기**에서는 전체 변경 이력과 복원, 파일 내보내기, 템플릿 관리를 열 수 있다. 사용자 템플릿은 현재 브라우저에만 저장된다.
- **세포**와 **배지**는 선택한 칸의 오른쪽 패널에서 수정한다. 수정 중에는 적용하거나 입력을 취소한 뒤 선택을 바꿀 수 있다.
- Plate의 **결과**에서 한 칸을 선택하고 Enter를 누르면 측정값을 입력할 수 있다. 다시 Enter를 누르면 저장에 성공한 뒤 다음 칸으로 이동한다. 처음에는 단위를 비워 두며, 직접 입력한 단위는 저장 직후 이어지는 다음 빈 칸에만 제안한다. 입력한 값이 있는 칸을 바꾸면 덮어쓸 내용을 먼저 확인한다.
- 표를 복사한 다음 시작 칸을 선택하고 `Ctrl+V`(Mac은 `Cmd+V`)를 누른다. 선택 범위의 왼쪽 위 칸에서 시작하며, 좌표가 포함된 표는 그 좌표를 따른다. CSV 등 파일은 기본적으로 A1부터 읽는다. 적용 범위와 기존 값이 바뀌는 칸 수를 확인한 뒤 저장한다. 브라우저에서 클립보드 읽기가 차단되면 **결과 붙여넣기**를 열고 입력란에 직접 붙여넣는다.

편집 창은 오른쪽 위 **×** 또는 `Esc`로 닫는다. well 상세 수정 및 실험군 지정에서 입력이 바뀌었으면 버리기 전에 확인한다. 확인창에서 `Esc`를 다시 누르면 편집으로 돌아간다.

실험을 바꾸거나 로그아웃할 때 미저장 내용이 있으면 확인 창이 뜬다. 브라우저를 새로고침하거나 닫기 전에는 화면의 저장 상태를 확인한다.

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
