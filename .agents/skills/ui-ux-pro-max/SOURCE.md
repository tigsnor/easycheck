# UI/UX Pro Max

[Next Level Builder 제공 원본](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill/tree/babcba7506f82f64221d38b2899698dcd046bced) · [MIT 라이선스](LICENSE)

원본의 `.claude/skills/ui-ux-pro-max`에서 지침과 참고 문서를, `src/ui-ux-pro-max`에서 데이터와 실행용 Python 스크립트를 가져왔습니다. `design_system.py`의 줄 끝 공백은 제거했습니다. Codex용 표시 정보와 자동 선택 설정은 `agents/openai.yaml`에 있습니다.

이 폴더를 통째로 복사하면 인터넷 연결 없이도 사용할 수 있습니다. Python 3으로 이 폴더에서 다음 명령을 실행해 검색을 확인하세요.

```sh
python3 -B scripts/search.py "responsive layout" --stack flutter -n 1
python3 -B scripts/search.py "focus not obscured" --domain ux -n 1
```

다른 저장소에도 적용하려면 해당 저장소의 `.agents/skills/ui-ux-pro-max/` 또는 사용자 홈의 `.agents/skills/ui-ux-pro-max/`에 이 폴더의 내용을 넣고 새 Codex 세션을 여세요. 기존에 설치된 버전이 있는 경우 내용을 먼저 비교하세요.
