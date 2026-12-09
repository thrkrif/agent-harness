# CHANGELOG

## 0.2.0

프로젝트가 하네스를 고쳐 써도 갱신 때 사라지지 않게 한다.

- 설치·갱신 때 파일별 해시를 `.harness-version` 에 기록(`file` 줄)
- `upgrade.sh`: 하네스만 바뀐 파일은 받고, 프로젝트만 고친 파일은 둔다. 둘 다 바뀌면 아무것도 바꾸지 않고 멈추고 `--keep`·`--take` 로 정한다
- `--keep` 은 `keep` 줄로 기록되어 다음부터 건너뛰고, 하네스가 다시 바꾸면 경고한다(보안 파일은 눈에 띄게)
- `upgrade.sh`: 반영 전에 갱신 결과로 훅·git 정책 테스트를 돌리고, 실패하면 아무것도 바꾸지 않는다
- `.harness-version` 의 `upgrade=off` 로 갱신 잠금
- `status.sh`: 버전 차이와 파일별 상태(하네스가 바뀜, 프로젝트가 고침, 둘 다 바뀜, 유지 중, 유지 중인데 하네스가 바뀜)를 보여 준다. `--diff`
- 0.1.0 설치본은 기록이 없어, 하네스와 다른 파일은 처음 한 번 `--keep`·`--take` 로 정해야 한다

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
