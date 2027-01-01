# CHANGELOG

## 0.8.0

프로젝트 갱신을 한 줄로 한다. 지금까지는 하네스 폴더 태그 옮기기·브랜치·upgrade·훅 설치·커밋·push·PR 을 사람이 차례로 입력해야 했고, 훅 설치나 커밋 본문의 `Docs-Unchanged` 줄을 빠뜨리면 CI 에서 걸렸다.

- `update.sh <대상>`: 하네스 폴더를 가장 최근 릴리스 태그로 옮기고(`--to` 로 지정 가능) 그 릴리스의 `update.sh` 로 다시 시작한다 → 대상 `develop` pull → `feature/harness-<버전>` → `upgrade.sh` → 훅 원본이 바뀌면 `hooks-ctl.sh install` → 커밋 → push → develop 대상 PR(`gh` 가 있을 때). 병합은 사람이 한다
  - upgrade 가 멈추면(둘 다 바뀐 파일·보안 파일 거절) 빈 브랜치를 지우고 `develop` 으로 돌려 두어 `--keep`·`--take` 를 붙여 다시 실행할 수 있다
  - 이미 그 버전이면 아무것도 하지 않는다. 하네스 폴더에 커밋하지 않은 변경이 있으면 옮기지 않고 멈춘다
- `upgrade.sh`: `update.sh` 가 부를 때는 끝의 "다음은 사람이 한다" 안내를 생략한다
- `docs/guides/workflow.md`: 단계 2 에서 언어·DB·인증·배포·앞단(리버스 프록시·CDN·TLS)·외부 서비스를 영역마다 사람에게 묻고, 에이전트가 익숙한 기본값을 골라 ADR 에 적지 않는다. `--stack` 은 CI·검사 도구만 더하고 이 결정을 대신하지 않는다
- `tests/run.sh` 9장: 최신 태그로 옮기기, 브랜치·커밋·push, 다시 실행, 멈췄을 때 되돌리기와 `--take` 재실행, 더러운 하네스 폴더·미설치 프로젝트 거부
- 갱신하는 프로젝트: `docs/guides/workflow.md` 만 바뀐다. 하네스 폴더에 아직 `update.sh` 가 없으므로 이번 한 번만 `git -C ../agent-harness fetch --tags && git -C ../agent-harness switch --detach v0.8.0` 으로 옮긴 뒤 `bash ../agent-harness/update.sh .` 을 실행한다. 다음부터는 그 한 줄로 충분하다

## 0.7.2

0.7.1 에서 넣은 `attribution` 의 `sessionUrl` 을 `false` 로 바꾼다. 프로젝트 설정이 전역 설정보다 우선하므로, 0.7.1 을 받은 프로젝트는 사람이 전역에서 끈 세션 링크가 커밋·PR 에 다시 붙었다.

- `tools/hooks-src/settings.template.json`(공통·spring-next): `"sessionUrl": false`. 이제 커밋·PR 에 공동 작업자 줄·생성 문구·세션 링크가 모두 붙지 않는다
- 갱신하는 프로젝트: 보안 파일이 바뀌어 upgrade 가 y 를 묻는다. 받은 뒤 `bash tools/hooks-ctl.sh install` 로 `.claude/settings.json` 을 다시 만들어 함께 커밋한다 (0.7.1 의 `true` 를 덮어쓴다)

## 0.7.1

설치한 프로젝트에서 Claude Code 가 커밋·PR 에 Claude 공동 작업자 줄과 "Generated with Claude Code" 문구를 붙이지 않게 한다.

- `tools/hooks-src/settings.template.json`(공통·spring-next): `attribution` 을 더한다. `commit`·`pr` 은 빈 문자열(붙이지 않음), `sessionUrl` 은 `true`(세션 링크는 남김). 프로젝트 설정이라 사람마다의 전역 설정보다 우선한다
- `tools/hooks-ctl.sh install`: 템플릿의 `attribution` 을 `.claude/settings.json` 에 합친다. 지금까지는 `permissions.deny`·`hooks`·`sandbox` 만 합쳐서 템플릿에 새 키를 넣어도 설치본에 들어가지 않았다. 다른 키(`model` 등)는 그대로 둔다
- 갱신하는 프로젝트: 보안 파일(`settings.template.json`·`hooks-ctl.sh`)이 바뀌어 upgrade 가 diff 를 보여 주고 y 를 묻는다. 받은 뒤 `bash tools/hooks-ctl.sh install` 로 `.claude/settings.json` 을 다시 만들어 함께 커밋한다

## 0.7.0

`install.sh`·`upgrade.sh` 가 하네스 폴더가 릴리스 태그에 있을 때만 돌게 한다. 스크립트는 이 폴더에 체크아웃된 파일을 그대로 복사하므로, clone 한 그대로(develop)나 파일을 고친 채로 실행하면 릴리스하지 않은 변경이 프로젝트에 조용히 들어갔다. README 의 "태그로 체크아웃하라" 는 안내를 사람이 기억하는 데 기대고 있었다.

- `lib/harness.sh` 의 `h_require_release`: HEAD 에 `v<VERSION>` 태그가 있고 작업 트리가 깨끗해야 한다. 아니면 멈추고, 가장 최근 태그와 옮기는 명령을 알려 준다. git 저장소가 아니면(압축 파일로 받음) 확인할 수 없어 멈춘다. 더 새 릴리스 태그가 있으면 알린다
- `--dev` (install·upgrade): 확인을 건너뛴다. 하네스 자체를 시험할 때 쓴다. `.harness-version` 에 `build=dev <커밋>` 을 남기고 `status.sh` 가 알린다. 릴리스로 다시 upgrade 하면 사라진다
- 보안 파일 변경 확인("하네스 PR 에서 검토한 변경인가")의 전제를 스크립트가 보장한다
- `tests/run.sh`: 기존 시험은 `--dev` 로 돌고, 8장에 태그 없음·더러운 작업 트리·git 아님·`--dev` 기록·릴리스로 되돌림·더 새 릴리스 알림을 더한다
- README "쓸 버전 고르기" 를 고친다
- 갱신하는 프로젝트: 바뀌는 파일 없음. 하네스 폴더를 `v0.7.0` 태그로 체크아웃한 뒤 upgrade 한다

## 0.6.1

spring-next 스택을 설치한 직후 첫 PR 의 CI 가 통과할 수 없던 문제를 고친다. 실제 프로젝트에 적용하다 드러났다.

- **아직 만들지 않은 영역의 job 은 건너뛴다** (`tools/ci-changes.sh`). 설치 PR 은 `.github/workflows/ci.yml` 을 바꾸므로 `backend`·`frontend` job 이 둘 다 도는데, 아직 `backend/` 의 Gradle 프로젝트나 `frontend/package.json` 이 없어 `working-directory` 가 없다는 오류와 `setup-node` 캐시 오류로 실패했다. 이제 `backend/build.gradle`(또는 `.kts`)이 없으면 backend 를, `frontend/package.json` 이 없으면 frontend 를 경로와 관계없이 끄고, 표준 오류로 알린다. `frontend/` 에 npm 없는 화면만 있는 경우(바닐라 시안)도 같다
- `--root <디렉터리>` 옵션: 영역이 만들어졌는지 볼 저장소. 기본은 스크립트의 저장소이고, 테스트가 쓴다
- `tools/tests/ci-changes.sh` 에 표지 없음·한쪽만 있음·`.kts`·폴더만 있음·알림 사례를 더한다
- `docs/guides/stack-spring-next.md` 2장에 규칙을 적는다
- 갱신하는 프로젝트(spring-next): `tools/ci-changes.sh`, `tools/tests/ci-changes.sh`, `docs/guides/stack-spring-next.md` 가 바뀐다. 이미 백엔드·프론트를 만든 프로젝트는 동작이 같다

## 0.6.0

FR 추적(docs-check 6번)이 시작 절차의 순서와 맞지 않던 두 곳을 고친다. 실제 프로젝트에 적용하다 드러났다.

- **PLAN 을 쓰기 전에는 PLAN 쪽 검사를 건너뛴다.** PLAN 은 시작 절차 4단계에서 쓰는데, 설치 때 들어간 PLAN 틀 때문에 단계 1(PRD 만 쓴 PR)부터 "FR 을 맡은 작업이 없음" 오류가 FR 마다 나서 CI 를 통과할 수 없었다. PLAN 제목에 `<프로젝트 이름>` 이 남아 있으면 아직 쓰지 않은 틀로 보고, PRD·API·DESIGN 만 검사한다. PRD 시작 감지와 같은 신호다
- **구현 칸에 `FE`(화면만, 서버 없음)를 더한다.** 기기 안에 저장하는 설정이나 소리처럼 서버가 없는 기능을 FR 로 적을 수 없어 FR 표 밖에 적어야 했다. `FE` 인 FR 은 화면이 하나 이상 있어야 하고 `[FE]` 작업만 요구한다(`[BE]` 작업은 요구하지 않음). `--matrix` 에서는 BE 칸이 `-` 로 보인다
- `docs/README.md` 검사 표, `docs/guides/workflow.md` 단계 4·인터뷰 질문, PRD·PLAN 틀의 설명을 새 규칙에 맞춘다
- 갱신하는 프로젝트: PLAN 을 이미 썼는데 제목에 `<프로젝트 이름>` 이 남아 있으면 PLAN 쪽 검사가 꺼진다. 제목을 실제 이름으로 바꾸세요. PRD·PLAN 틀의 설명 줄은 프로젝트 쪽 내용이라 갱신되지 않는다(규칙의 원본은 `docs/README.md` 검사 표)

## 0.5.1

`upgrade.sh` 가 갱신 결과로 훅 테스트를 도는 1분 남짓 동안 아무것도 찍지 않아, 멈춘 것인지 도는 것인지 알 수 없었다.

- `lib/harness.sh` 에 `h_run` 을 더한다. 명령의 출력은 로그 파일로 보내고, 터미널이면 끝날 때까지 도는 표시와 지난 시간(`⠇ 훅 테스트 실행 중 (1분 남짓 걸림)  72s`)을 한 줄로 보여 준 뒤 지운다. 터미널이 아니면(CI·에이전트) 이전처럼 아무것도 찍지 않는다
- `upgrade.sh` 4단계의 훅 테스트와 git 정책 테스트를 `h_run` 으로 돌린다
- 갱신하는 프로젝트: 바뀌는 파일 없음 (하네스 쪽 도구만 바뀐다)

## 0.5.0

프로젝트를 시작하는 단계(처음 설명 → PRD → … → PLAN)의 절차를 더한다. 지금까지는 `AGENTS.md` 의 순서 한 줄과 문서 뼈대만 있어서, 무엇을 묻고 언제 다음 단계로 넘어가는지가 에이전트의 판단에 맡겨져 있었다.

- `docs/guides/workflow.md` (managed, 새 파일): 단계별로 만드는 것·도구·끝 조건, PRD 틀의 장에서 뽑은 인터뷰 질문, OMC 가 없을 때의 방법
- `AGENTS.md` 2장: 순서에 인터뷰를 더하고 `/ralplan` 대신 `workflow.md` 를 가리킨다. 1부가 OMC 스킬 이름에 직접 기대지 않게 한다
- **시작 감지** (`AGENTS.md` 2장, `workflow.md` 1장): `docs/PRD.md` 제목에 `<프로젝트 이름>` 이 남아 있으면 에이전트가 요청받은 일보다 먼저 시작 인터뷰를 제안한다. 기존 기획 문서가 있으면 PRD 로 옮길지 함께 묻는다. 인터뷰를 시작하는 말을 사람이 기억하지 않아도 되게 하기 위해서다
- `install.sh` 마지막 안내 4번: "PRD 빈 칸을 손으로 채우기" 대신 "세션을 열면 시작 인터뷰를 제안한다"로 바꾼다. 손으로 먼저 채우면 감지되지 않는다
- `README.md`: 시작 절차가 OMC 의 `/deep-interview`·`/ralplan` 을 쓰는 구조라 OMC 설치를 권장한다고 적는다
- `docs/README.md` 1장(새로 설치할 때만 들어가는 칸)에 `workflow.md` 줄을 더한다
- 갱신하는 프로젝트: `workflow.md` 가 새로 생기고 `AGENTS.md` 구간이 바뀐다. `docs/README.md` 1장은 프로젝트 칸이라 필요하면 손으로 한 줄 더한다

## 0.4.0

작업의 일부를 떼어 내 끝냈는데 원래 작업 문서가 갱신되지 않아, 이미 고친 문제가 열린 일로 남던 허점을 막는다. 일부를 새 번호로 떼어 내면 연결이 제목 글자("(T-079 일부)")에만 남아 사람도 검사도 따라가지 못했다.

- `docs/PLAN.md` 2장 규칙 1: 작업을 나눌 때는 접미사를 쓴다. 통째로 나누면 `T-035a`·`T-035b`, 원래 작업을 열어 둔 채 일부만 떼면 `T-079a`. 새 번호는 관계없는 새 일에만. 떼어 낸 작업을 끝내는 PR 은 원래 작업 아래에 `  - 부분 진행(날짜, T-079a): 끝난 것 · 남은 것` 줄을 더한다
- `tools/docs-check.sh` 8번: 접미사 작업이 `[x]` 인데 원래 작업이 `[ ]` 이고 그 번호를 적은 `부분 진행` 줄이 없으면 오류. 원래 작업이 없거나(통째로 나눔) 이미 끝났으면 건너뛴다
- `docs/README.md` 검사 표와 `docs/guides/agent-hooks.md` 에 새 검사를 적는다
- 갱신하는 프로젝트: PLAN 에 접미사 작업이 끝났는데 원래 작업이 열려 있으면 CI 가 막는다. 원래 작업에 `부분 진행` 줄을 더하면 된다

## 0.3.0

에이전트 가드를 하나로 합친다. 릴리스(main 병합)마다 운영용·MVP 용 훅을 갈아 끼우는 비용이 보호 효과보다 커서다.

- `guard-bash.sh` 만 남긴다. `gh pr merge` 는 `gh pr view` 로 확인한 기준 브랜치가 develop 일 때만 허용하고, main 대상·확인 실패·`--admin` 은 차단한다
- 없어진 파일: `tools/hooks-src/guard-bash-mvp.sh`, `tools/hooks-src/settings.mvp.template.json` (manifest 의 `removed` 로 남겨 upgrade 가 알린다)
- `HOOKS_MODE` 설치 옵션과 main 대상 PR 의 MVP 훅 검사(`check_no_mvp_hook`, CI 단계)를 걷어 낸다
- `AGENTS.md` 4장을 "연속 진행과 develop 병합"으로 고치고, 가드 설명 문서와 템플릿 PLAN 의 복귀 작업(H-2)을 새 규칙에 맞춘다
- 0.2.0 설치본: 위 파일들을 프로젝트가 고친 경우 upgrade 가 멈춘다. 프로젝트가 같은 변경을 이미 했다면 `--take` 로 하네스 것을 받는다. 설치본 `.claude/` 는 사람이 `bash tools/hooks-ctl.sh install` 로 다시 만든다 (옛 `guard-bash-mvp.sh` 설치본은 사라진다)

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
