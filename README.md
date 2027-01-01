# agent-harness

AI 에이전트(Claude Code, Codex 등)와 사람이 **같은 규칙으로** 일하도록 저장소에 까는 하네스다. 새 프로젝트에 설치하고, 하네스가 바뀌면 각 프로젝트를 갱신한다.

## 들어 있는 것

| 묶음 | 파일 | 하는 일 |
|---|---|---|
| 규칙 | `AGENTS.md` 1부, `CLAUDE.md` | git flow, MVP 연속 진행, 결정 게이트, 시크릿, 코드 작업 원칙. Codex 는 `AGENTS.md` 를, Claude Code 는 `CLAUDE.md` 의 `@AGENTS.md` 로 같은 파일을 읽는다 |
| ① 에이전트 훅 | `tools/hooks-src/`, `tools/hooks-ctl.sh` | 위험한 명령·시크릿 접근·보안 파일 수정·서버 규칙 변경을 막는 PreToolUse 가드. 설치본(`.claude/`)은 사람이 `hooks-ctl.sh install` 로만 만든다 |
| ② 로컬 git 훅 | `.githooks/`, `tools/git-policy.sh` | 커밋 메시지·브랜치 이름·main 직접 push·시크릿 파일명 |
| ③ CI | `.github/workflows/ci.yml` 하네스 구간 | 위 규칙을 서버에서 다시 검사. 서버 규칙(Ruleset)의 필수 검사 `CI 통과` |
| 문서 | `docs/README.md`·`docs/PLAN.md` 하네스 구간, `tools/docs-check.sh`, 문서 뼈대 | 문서 계층·머리말(`based_on`·`covers`)·FR 추적·PLAN 진행 규칙과 그 검사 |
| 시작 절차 | `docs/guides/workflow.md` | 새 프로젝트 감지와 시작 인터뷰 제안, 인터뷰 → PRD → 구조 → 명세 → PLAN → 구현. 단계마다 만드는 것과 다음 단계로 넘어가는 조건, 인터뷰 질문 목록 |

자세한 동작은 [`files/docs/guides/agent-hooks.md`](files/docs/guides/agent-hooks.md).

## oh-my-claudecode(OMC) 플러그인 권장

**지금 하네스의 시작 절차가 OMC 의 스킬을 쓰는 구조라서** Claude Code 에 OMC 플러그인을 설치하길 권장한다. `/deep-interview`·`/ralplan` 은 Claude Code 기본 기능이 아니라 OMC 의 스킬이다.

| OMC 스킬 | 쓰는 단계 (`docs/guides/workflow.md`) |
|---|---|
| `/deep-interview` | 0. 인터뷰: 처음 설명을 질문으로 구체화해 PRD 의 칸을 채운다 |
| `/ralplan` | 4. 계획: PLAN 을 쓰고 다른 에이전트의 검토를 거쳐 확정한다 |

- OMC 가 없어도 절차는 끊기지 않는다. `workflow.md` 4장에 단계마다 OMC 없이 하는 방법(대화로 질문, 다른 에이전트에게 검토)이 있다. `AGENTS.md` 만 읽는 Codex 도 이 방법을 따른다.
- 훅·CI·문서 검사는 OMC 와 관계없이 동작한다. OMC 에 기대는 곳은 위 두 단계뿐이다.
- 나중에 OMC 스킬을 직접 만든 스킬로 바꾸려면 `workflow.md` 2장 표의 도구 열만 바꾸면 된다.

## 쓸 버전 고르기 (릴리스 태그)

`install.sh`·`upgrade.sh`·`status.sh` 는 git 에서 받아 오지 않고 **이 폴더에 체크아웃된 파일을 그대로 쓴다.** 그래서 `install.sh`·`upgrade.sh` 는 이 폴더가 릴리스 태그(`v<VERSION>`, `main` 에 올린 것)에 그대로 있을 때만 돈다. 이 저장소의 기본 브랜치는 `develop` 이라, clone 한 그대로나 파일을 고친 채로 실행하면 멈추고 옮기는 명령을 알려 준다.

```bash
git -C ../agent-harness fetch --tags
git -C ../agent-harness tag --sort=-v:refname | head -1     # 가장 최근 릴리스
git -C ../agent-harness switch --detach v0.7.0              # 그 태그로 (작업 트리가 깨끗해야 한다)
# 설치·갱신을 마친 뒤 하네스를 고치려면 다시 develop 으로: git -C ../agent-harness switch develop
```

하네스 자체를 시험할 때만 `--dev` 로 이 확인을 건너뛴다. 그렇게 넣은 프로젝트는 `.harness-version` 에 `build=dev <커밋>` 이 남고 `status.sh` 가 알린다. 릴리스로 다시 upgrade 하면 사라진다.

## 새 프로젝트에 설치

먼저 위 "쓸 버전 고르기"대로 릴리스 태그로 체크아웃한다.

```bash
git init -b develop my-project
bash install.sh my-project --stack spring-next   # 스택이 없으면 --stack 생략(none)
```

설치가 끝나면 사람이 할 일(git 훅 연결, 에이전트 훅 설치, `AGENTS.md` 2부 채우기, GitHub Ruleset — 아래 "서버 규칙 적용")이 출력된다. 설치는 겹치는 파일이 하나라도 있으면 아무것도 바꾸지 않고 멈춘다.

## 서버 규칙(Ruleset) 적용

가드와 git 훅은 명령 문자열을 읽는 검사라 놓치는 것이 있다. **최종 방어선은 GitHub 서버 규칙**이라 설치마다 함께 건다. 설정은 `rulesets/` 에 있다.

| 파일 | 쓰는 곳 | 필수 검사 |
|---|---|---|
| `rulesets/project.json` | 하네스를 설치한 프로젝트 | `CI 통과` (프로젝트 `ci.yml` 의 마지막 job) |
| `rulesets/harness.json` | 이 저장소 | `test` (`.github/workflows/test.yml`) |

내용: 대상 `main`·`develop`, PR 필수(승인 수 0), 필수 검사 통과, force push·삭제 금지, **건너뛸 수 있는 계정 없음**(`bypass_actors: []`, 관리자도 못 건너뜀). 필수 검사는 GitHub Actions(`integration_id: 15368`)가 보낸 결과만 인정한다. 다른 앱이나 토큰이 같은 이름의 성공 상태를 올려 검사를 통과시키지 못하게 하기 위해서다.

**적용 순서** (사람이 한다. 에이전트의 가드는 서버 규칙을 바꾸는 요청을 막는다)

1. `develop` 을 push 하고 PR 하나로 CI 를 한 번 돌린다. 필수 검사 이름이 GitHub 에 한 번 보고돼야 고르기 쉽고, 이름이 틀렸을 때 바로 드러난다.
2. `main` 을 `develop` 과 같은 커밋으로 만든다: `git push origin develop:main`
3. 규칙을 건다:
   ```bash
   gh api -X POST repos/<소유자>/<저장소>/rulesets --input ../agent-harness/rulesets/project.json
   ```
4. 확인: `gh api repos/<소유자>/<저장소>/rulesets` 에 규칙이 보이고, `git push origin HEAD:develop` 이 거부되면 된다.

- 무료 개인 계정은 **공개 저장소에서만** Ruleset 을 쓸 수 있다(비공개는 Pro 이상).
- 승인 수 0 은 혼자 쓰는 MVP 단계용이다. 에이전트용 계정을 따로 두면(템플릿 PLAN 5장 H-2) 승인 수를 1 로 올려, 에이전트가 만든 PR 을 사람이 승인해야 병합되게 한다.
- `ci.yml` 의 마지막 job 이름(`CI 통과`)을 바꾸면 `project.json` 도 함께 바꾼다. 테스트(`tests/run.sh` 0번)가 둘이 같은지 검사한다.

## 프로젝트에서 고쳐 쓰기와 갱신

하네스는 **프로젝트가 고쳐 써도 되는 템플릿**이다. 프로젝트에서 고친 것이 다른 프로젝트에도 좋으면 이 저장소에 올리고, 아니면 그 프로젝트에만 둔다. 갱신(upgrade)은 하고 싶을 때만 하며, 해도 프로젝트가 고친 내용을 지우지 않는다.

**보통은 한 줄이면 된다** (0.8.0 부터):

```bash
bash ../agent-harness/update.sh my-project     # 보안 파일이 바뀌면 diff 를 보여 주고 y 를 묻는다
```

`update.sh` 가 차례로 한다: 하네스 폴더를 가장 최근 릴리스 태그로 옮김(`fetch --tags` → `switch --detach`) → 대상의 `develop` 을 pull → `feature/harness-<버전>` 브랜치 → `upgrade.sh` → 훅 원본이 바뀌었으면 `hooks-ctl.sh install` → 커밋(본문에 `Docs-Unchanged` 줄) → push → develop 대상 PR(`gh` 가 있을 때). **병합은 사람이** PR 에서 diff 와 CI 를 보고 한다.

- 둘 다 바뀐 파일이 있어 멈추면 대상을 `develop` 으로 돌려 두므로, 안내대로 `--keep <경로>`·`--take <경로>` 를 붙여 다시 실행한다.
- `--to v<버전>` 특정 릴리스로, `--no-pr` push 까지만, `--no-push` 커밋까지만.
- 하네스 폴더가 태그로 옮겨지므로, 하네스를 고치던 중이면 끝난 뒤 `git -C ../agent-harness switch develop`.

단계를 직접 나눠 하려면 먼저 릴리스 태그로 체크아웃한 뒤(위 "쓸 버전 고르기"):

```bash
bash ../agent-harness/status.sh my-project          # 버전 차이와 파일별 상태 (아무것도 바꾸지 않음). --diff 로 차이까지
cd my-project && git switch -c feature/harness-upgrade
bash ../agent-harness/upgrade.sh .
git diff        # 바뀐 내용 확인. 훅 원본이 바뀌었으면 안내대로 hooks-ctl.sh install
```

upgrade 는 설치·갱신 때 남긴 파일별 해시(`.harness-version` 의 `file` 줄)와 비교해 파일마다 정한다.

| 프로젝트가 고쳤나 | 하네스가 바뀌었나 | upgrade |
|---|---|---|
| 아니오 | 예 | 받는다 (보안 파일이면 diff 확인) |
| 예 | 아니오 | 그대로 둔다. `status.sh` 가 "하네스에 올릴 후보"로 보여 준다 |
| 예 | 예 | **아무것도 바꾸지 않고 멈춘다.** 파일마다 `--keep <경로>`(프로젝트 것 유지) 또는 `--take <경로>`(하네스 것 받기) |

- `--keep` 은 `.harness-version` 에 `keep` 줄로 남아 다음 upgrade 부터 묻지 않고 건너뛴다. 그 뒤 하네스가 그 파일을 다시 바꾸면 `status.sh`·`upgrade.sh` 가 "유지 중인데 하네스가 바뀜"으로 경고한다. 보안 파일이면 `⚠️` 로 표시하고 `status.sh` 가 종료 코드 3 을 돌려준다(보안 수정을 놓치지 않게). 확인하고도 계속 유지하려면 `--keep` 을 다시 준다.
- 일부만 받지 않고 전체를 멈추는 이유: 가드 파일은 서로 맞물려 있어 일부만 바뀌면 가드가 망가질 수 있다. 같은 이유로 upgrade 는 반영하기 전에 **갱신 결과로 훅·git 정책 테스트를 임시 폴더에서 돌리고**, 실패하면 아무것도 바꾸지 않는다(`--keep`·`--take` 를 섞어 안 맞게 된 경우도 여기서 걸린다).
- 하네스에서 갈라져 나와 더는 받지 않을 프로젝트는 `.harness-version` 에 `upgrade=off` 줄을 넣는다. upgrade 가 거부하고 `status.sh` 는 차이만 보여 준다.
- 기록이 없는 파일(`--adopt` 로 처음 연결, 0.1.0 설치본)은 하네스 새 내용과 같을 때만 고치지 않은 것으로 본다. 다르면 "둘 다 바뀜"으로 멈추므로 파일마다 `--keep`·`--take` 로 정한다.

- 대상의 작업 트리가 깨끗해야 한다. 바뀐 내용을 `git diff` 로 확인하기 위해서다.
- 모든 파일을 임시 폴더에서 만들고 검증한 뒤 반영한다. 하나라도 실패하면 아무것도 바꾸지 않는다.
- **보안 파일**(가드 원본, `hooks-ctl.sh`, git 정책과 훅, CI 워크플로, `AGENTS.md`. 목록은 `lib/harness.sh` 의 `h_is_guarded`)이 바뀌면 diff 를 먼저 보여 주고, 터미널에서 `y` 를 입력해야 반영한다. 터미널이 없는 실행은 거부하고 건너뛰는 옵션은 없다. 이 저장소는 에이전트도 고칠 수 있으므로, 약해진 가드가 사람 확인 없이 프로젝트에 들어가지 않게 하는 장치다. 보이는 변경이 이 저장소의 PR 에서 검토한 것인지 확인한다.
- 이미 규칙 파일이 있는 프로젝트를 처음 연결할 때: 공통 구간을 표시로 감싼 뒤 `bash upgrade.sh --adopt --stack <이름> <대상>`.

**install·upgrade 는 사람이 실행한다.** 두 스크립트는 훅 원본과 `tools/hooks-ctl.sh` 를 쓴다. 에이전트가 실행하면 "보안 파일은 사람만 바꾼다"는 구조를 스크립트로 돌아가는 셈이 된다.

## 파일 관리 방식 (`manifest`)

| 모드 | install | upgrade | 예 |
|---|---|---|---|
| `managed` | 만든다 | 파일 전체를 받는다 (위 표의 규칙대로) | 훅 원본, `docs-check.sh`, `agent-hooks.md` |
| `block` | 만든다 | `harness:begin`~`harness:end` 구간만 받는다 (위 표의 규칙대로, 구간 밖은 항상 그대로) | `AGENTS.md`, `ci.yml`, `.gitignore`, `docs/README.md`, `docs/PLAN.md` |
| `seed` | 만든다 | 없을 때만 만든다 | `CLAUDE.md`, `docs/PRD.md` 등 뼈대, `.editorconfig` |
| `removed` | — | 지우지 않고 알린다 | (예전 버전에서 빠진 파일) |

- 표시는 줄 전체가 `<!-- harness:begin -->`(마크다운) 또는 `# harness:begin`(YAML·gitignore)인 줄만 인정한다. 설명 문장 안에 들어간 표시 문자열은 표시가 아니다.
- 공통으로 필요한 변경은 이 저장소에서 고치고 PR 로 합친 뒤 각 프로젝트가 upgrade 로 받는다. 프로젝트에서 먼저 고쳐 본 것이면 `status.sh` 의 "프로젝트가 고침" 목록에서 찾아 옮긴다.
- 프로젝트 전용 내용은 `block` 파일의 구간 밖(예: `AGENTS.md` 2부, `ci.yml` 의 프로젝트 job, `PLAN.md` 2.1절)에 둔다.

## 스택

스택은 공통 파일 위에 CI job·검사 도구·설정 템플릿을 더한다(`stacks/<이름>/`). 같은 경로는 스택 것이 이기고, `block` 파일은 구간 밖만 스택 것을 쓴다.

| 스택 | 내용 |
|---|---|
| `none` | 공통만. CI 는 하네스 job 4개 |
| `spring-next` | Spring Boot(Gradle, Flyway) `backend/` + Next.js(npm) `frontend/`. Flyway 파일명 검사, 바뀐 경로별 job, 샌드박스 허용(`~/.gradle`, npm) |

## 버전

`VERSION` 이 원본이고, 프로젝트에는 `.harness-version` 으로 적용된 버전과 스택이 남는다. 버전은 semver 를 따른다.

- patch: 오탈자, 설명 보강, 규칙 의미가 같은 수정
- minor: 규칙·검사 추가나 변경 (프로젝트가 갱신 후 확인할 것이 생김)
- major: manifest·표시 형식처럼 갱신 방법 자체가 바뀌는 변경

바뀐 내용은 [CHANGELOG.md](CHANGELOG.md).

## 이 저장소에서 작업하기

- `develop` 에서 작업하고 PR 로 합친다. 릴리스는 `main` 에 병합하고 `vX.Y.Z` 태그를 단다(사람).
- 이 저장소에도 프로젝트와 같은 서버 규칙(Ruleset)을 건다: `main`·`develop` 에 PR 필수, 필수 검사 `test`, force push·삭제 금지, 건너뛸 수 있는 계정 없음. 가드 원본이 여기서 프로젝트로 퍼지므로, 여기의 변경도 PR 과 CI 를 거쳐야 한다.
- 변경마다 `bash tests/run.sh` 를 통과시킨다. 임시 저장소에 실제로 install·upgrade 를 해서 결과를 확인한다.
- 훅 로직을 바꾸면 `files/tools/hooks-src/tests/run.sh` 에도 사례를 더한다.

## 한계

- 가드는 셸 문자열 검사라 오탐과 놓침이 모두 있다. 최종 방어선은 서버 규칙(Ruleset)이다.
- 에이전트의 `gh` 가 사람(관리자) 계정이면 서버도 사람과 에이전트를 구분하지 못한다. 운영 단계에서는 관리자 권한 없는 에이전트용 계정을 검토한다(템플릿 PLAN 5장 H-2).
- 스택을 바꾸는 갱신은 지원하지 않는다.
