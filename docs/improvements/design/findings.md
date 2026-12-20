# EasyCheck 모바일 UI/UX 검토 결과

Android·iOS 앱에서 검토한 항목을 최초 검토 번호 순으로 정리했다. 🔴는 우선 개선, 🟠는 후속 개선, 🟢는 보완 항목이다. 실제 착수 순서와 조건부 적용 여부는 [단계별 계획](README.md)을 따른다. 원래 검토 의견과 이후 코드 대조를 거친 세부 계획이 다르면 계획서의 적용 조건을 우선한다.

**1. 업데이트 후 변경 사항 안내** 🟢

앱 업데이트 이후 추가된 기능이나 개선된 내용을 사용자가 알기 어렵습니다. 업데이트 후 최초 실행 시 주요 변경 사항을 안내하면 좋겠습니다.

[8단계 구현 계획](plans/in-app-changelog.md) · [참고 자료](https://flutterpro.design/details/md/in-app-changelog)

**2. 화면 하단 여백 최적화** 🟠

실험 목록과 첨부파일 화면의 하단 여백을 기기별 내비게이션 영역에 맞게 조정합니다. 마지막 항목까지 자연스럽게 스크롤할 수 있도록 개선합니다.

[5단계 구현 계획](plans/safe-area-replacement.md) · [참고 자료](https://flutterpro.design/details/md/safe-area-replacement)

**3. 가로 스크롤 가능 여부 시각화** 🔴

기존 세포·배지 조건을 불러오는 목록에서 오른쪽에 추가 항목이 있다는 사실을 알아차리기 어렵습니다. 화면 가장자리에 은은한 그라데이션을 적용합니다.

[4단계 구현 계획](plans/shader-mask.md) · [참고 자료](https://flutterpro.design/details/md/shader-mask)

**4. 텍스트 선택 색상 통일** 🟢

입력한 내용을 선택하거나 복사할 때 나타나는 선택 영역과 커서 색상을 EasyCheck의 브랜드 색상으로 통일합니다.

[7단계 구현 계획](plans/selection-color.md) · [참고 자료](https://flutterpro.design/details/md/selection-color)

**5. 빈 데이터 표시 방식 통일** 🟠

누락된 데이터가 빈칸이나 `null`로 표시되는 상황을 방지합니다. 실험 데이터 특성상 `미입력`, `없음`, `0`은 명확히 구분해야 합니다.

[2단계 구현 계획](plans/never-show-null.md) · [참고 자료](https://flutterpro.design/details/md/never-show-null)

**6. 숫자 가독성 개선** 🟠

큰 숫자는 천 단위 구분 기호를 적용합니다. 세포 수의 지수 표기와 실험 결과 원본 값은 유지합니다.

[6단계 구현 계획](plans/format-numbers-for-humans.md) · [참고 자료](https://flutterpro.design/details/md/format-numbers-for-humans)

**7. 주요 작업에 햅틱 피드백 적용** 🔴

현재 well 범위 선택에는 진동 피드백이 적용되어 있지만 다른 주요 동작에는 부족합니다.

- 실험 저장 성공
- 실험 단계 완료
- 세포·배지 조건 적용 완료
- 결과 일괄 저장 성공

반복 입력마다 진동하는 것은 피하고 중요한 시점에만 짧게 적용하는 것을 추천합니다.

[3단계 구현 계획](plans/haptic-feedback.md) · [참고 자료](https://flutterpro.design/details/md/haptic-feedback)

**8. 실험 타이머 숫자 흔들림 방지** 🟠

시간이 변경될 때 숫자의 너비 차이로 주변 글자가 움직일 수 있습니다. 동일한 너비의 숫자를 사용해 안정적으로 표시합니다.

[6단계 구현 계획](plans/tabular-figures.md) · [참고 자료](https://flutterpro.design/details/md/tabular-figures)

**9. 스크롤 시 키보드 자동 숨김** 🔴

실험 노트에는 이미 적용되어 있지만 세포·배지 입력창과 일부 편집 화면에는 적용되지 않았습니다. 아래 내용을 확인하기 위해 스크롤할 때 키보드가 자연스럽게 사라지도록 개선합니다.

결과 연속 입력과 well 드래그 선택은 예외로 유지합니다.

[1단계 구현 계획](plans/dismiss-keyboard-on-scroll.md) · [참고 자료](https://flutterpro.design/details/md/dismiss-keyboard-on-scroll)

**10. 현재 하단 탭을 다시 누르면 최상단 이동** 🔴

실험 노트의 `설계`, `실행`, `결과 요약`을 다시 누르면 해당 화면의 최상단으로 이동하도록 개선합니다. 입력 내용과 완료 안내는 유지합니다.

[3단계 구현 계획](plans/bottom-nav-reselect.md) · [참고 자료](https://flutterpro.design/details/md/bottom-nav-reselect)

**11. 단일 입력창 자동 활성화** 🟠

실험 예정 시간처럼 입력할 항목이 하나인 화면은 열자마자 키보드가 표시되도록 합니다.

[1단계 구현 계획](plans/autofocus-single-field.md) · [참고 자료](https://flutterpro.design/details/md/autofocus-single-field)

**12. 앱 버전 및 빌드 번호 표시** 🟢

설정이나 계정 화면에서 현재 앱 버전을 확인할 수 있게 합니다. 실기기 오류가 발생했을 때 원인 파악에도 도움이 됩니다.

[8단계 구현 계획](plans/show-app-version.md) · [참고 자료](https://flutterpro.design/details/md/show-app-version)

**13. 긴 화면에 스크롤 위치 표시** 🟠

실험 목록, 실험 노트, 첨부파일 목록 등에서 현재 위치와 남은 내용을 알 수 있도록 스크롤 중에만 위치 표시를 제공합니다.

[5단계 구현 계획](plans/scrollbars.md) · [참고 자료](https://flutterpro.design/details/md/scrollbars)

**14. 날짜 및 시간 표시 방식 통일** 🟠

실험 목록과 첨부파일 등의 날짜 표시 형식을 통일합니다. 저장된 원본 시간과 내보내기 데이터는 유지합니다.

[6단계 구현 계획](plans/format-date-times.md) · [참고 자료](https://flutterpro.design/details/md/format-date-times)

**15. iOS 상단 상태 표시줄 터치 지원** 🟠

아이폰에서 상단 시간을 터치하면 화면 최상단으로 이동하는 기본 동작을 실험 노트와 첨부파일 화면에서도 지원하도록 점검합니다.

[5단계 구현 계획](plans/statusbar-tap-scroll.md) · [참고 자료](https://flutterpro.design/details/md/statusbar-tap-scroll)

**16. 시스템 글자 크기 확대 대응** 🟠

큰 글씨를 사용하는 기기에서 버튼이나 긴 실험명이 잘리지 않도록 개선합니다. 접근성을 위해 앱 전체 글자 크기를 강제로 제한하는 방식은 권장하지 않습니다.

[5단계 구현 계획](plans/text-scale-factor.md) · [참고 자료](https://flutterpro.design/details/md/text-scale-factor)

**17. 상단 상태 표시줄과 콘텐츠 경계 개선** 🟢

로그인 화면처럼 상단 앱 바가 없는 화면에서 스크롤할 때 콘텐츠가 자연스럽게 사라지는 효과를 검토합니다.

[7단계 구현 계획](plans/progressive-fade.md) · [참고 자료](https://flutterpro.design/details/md/progressive-fade)

**18. 가로 스크롤 영역 여백 개선** 🟠

기존 조건 목록이 화면 안쪽 여백에서 갑자기 잘리는 느낌을 줄이고 화면 가장자리까지 자연스럽게 이동하도록 개선합니다.

[4단계 구현 계획](plans/horizontal-list-padding.md) · [참고 자료](https://flutterpro.design/details/md/horizontal-list-padding)

**19. 팝업을 열기 전 키보드 자동 닫기** 🔴

첨부파일 설명을 입력하다가 날짜 선택창을 여는 경우처럼 다른 창을 실행할 때 기존 키보드가 다시 나타나는 불편을 방지합니다.

[1단계 구현 계획](plans/unfocus-before-modal.md) · [참고 자료](https://flutterpro.design/details/md/unfocus-before-modal)

**20. 화면 오류 발생 시 안내 화면 제공** 🔴

화면 구성 중 예외가 발생했을 때 회색 영역만 나타나는 상황에 대비합니다. 사용자에게 이해하기 쉬운 안내와 가능한 복구 동작을 제공합니다.

[2단계 구현 계획](plans/friendly-error-view.md) · [참고 자료](https://flutterpro.design/details/md/friendly-error-view)

**21. 키보드의 다음·완료 버튼 동작 통일** 🔴

개인적으로 가장 먼저 개선하고 싶은 부분입니다.

예를 들어 시약 및 장비 정보를 입력할 때 다음과 같이 이동할 수 있도록 합니다.

```text
시약명
  ↓ 다음
제조사
  ↓ 다음
Catalog No.
  ↓ 다음
Lot No.
  ↓ 완료
```

세포·배지 입력과 실험 기본정보에도 동일한 원칙을 적용합니다. 여러 well에 영향을 주는 변경은 기존의 명시적 적용 절차를 유지합니다.

[1단계 구현 계획](plans/text-input-action.md) · [참고 자료](https://flutterpro.design/details/md/text-input-action)

**22. 전체 화면 입력창 전환 효과 개선** 🟠

세포·배지 입력, 결과 가져오기, 첨부파일 편집 등의 화면이 열리고 닫히는 움직임을 더욱 자연스럽게 통일합니다.

미저장 데이터가 있는 경우에는 실수로 창을 닫지 못하도록 기존 보호 기능을 유지합니다.

[7단계 구현 계획](plans/adaptive-sheet-route.md) · [참고 자료](https://flutterpro.design/details/md/adaptive-sheet-route)

**23. 입력 범위 초과 즉시 안내** 🔴

용매 비율이나 실험 예정 시간처럼 허용 범위가 정해진 항목은 적용 버튼을 누르기 전에 잘못된 값을 안내합니다.

입력한 숫자가 사용자 모르게 다른 값으로 변경되는 방식은 피해야 합니다.

[2단계 구현 계획](plans/max-amount-formatter.md) · [참고 자료](https://flutterpro.design/details/md/max-amount-formatter)
