# CHANGELOG

## 0.1.0

첫 버전. every-study 프로젝트에서 쓰던 하네스를 추출했다.

- 공통 규칙: `AGENTS.md` 1부(1~7장), `CLAUDE.md`(`@AGENTS.md`)
- 에이전트 훅: 운영용·MVP 가드를 `guard-bash.sh` 한 파일로 합친 구조(모드는 실행 파일 이름으로 결정), `gh api` 로 서버 규칙(Ruleset·브랜치 보호)을 바꾸는 요청 차단
- git 훅·정책, 문서 검사(`docs-check.sh`), PR 템플릿
- CI: 하네스 job(`policy`, `secrets`, `docs`, `hooks`)을 `harness:begin`~`harness:end` 구간으로
- 문서: `docs/README.md`·`docs/PLAN.md` 의 공통 규칙 구간, PRD·ARCHITECTURE·API·DATA-MODEL·ADR 뼈대
- `install.sh`·`upgrade.sh`(`--adopt` 포함), `manifest`(managed·block·seed·removed), `.harness-version`
- `upgrade.sh`: 보안 파일이 바뀌면 diff 를 보여 주고 터미널에서 사람의 확인(y)을 받아야 반영
- 가드: `gh auth token`·`gh auth status -t` 차단, `gh api graphql` 의 파일·`--input`·명령 치환 입력 차단
- 스택 `spring-next`: Flyway 파일명 검사, 바뀐 경로 감지와 backend·frontend job, 샌드박스 허용
