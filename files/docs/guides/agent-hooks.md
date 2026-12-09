---
status: confirmed
covers:
  - tools/**
  - .claude/**
  - .githooks/**
  - .github/workflows/ci.yml
---

# 3겹 방어와 보안 가드(훅) 상세

`AGENTS.md`가 요약만 담고, 자세한 동작과 사람용 명령은 이 문서에 둔다. 이 문서는 하네스가 관리한다(`upgrade.sh`가 통째로 바꾼다). 훅·CI 를 고치면 하네스 저장소에서 이 문서도 함께 고친다. 스택을 골랐다면 스택 문서(`docs/guides/stack-<이름>.md`)가 이 문서에 더하는 내용을 담는다.

## 1. 3겹 방어

같은 규칙을 세 층에서 강제한다. 앞 층이 우회돼도 뒤 층이 막는다.

| 층 | 대상 | 수단 | 우회 가능성 |
|---|---|---|---|
| ① 에이전트 훅 | Claude Code 의 도구 호출 | `.claude/` 의 PreToolUse 훅 (2장) | 셸 문자열 우회 |
| ② 로컬 git 훅 | 사람·에이전트 모두의 commit/push | `.githooks/` (commit-msg, pre-commit, pre-push) | `--no-verify` (①이 에이전트의 사용을 차단) |
| ③ CI + 서버 규칙 | PR 병합 | `.github/workflows/ci.yml` + GitHub Ruleset(또는 Branch Protection) | 없음 (최종 방어선) |

- 규칙의 단일 출처: `tools/git-policy.sh` (커밋 형식, 브랜치 이름, PR 대상, 시크릿 파일명). ②와 ③이 같은 파일을 쓴다.
- clone 후 한 번 실행: `bash tools/setup-git-hooks.sh` (상태 확인: `--check`). 권장: `gitleaks` 설치.
- 서버 규칙: main·develop 에 PR 필수, 필수 상태 검사 **`CI 통과`** 하나, force push·삭제 금지, 규칙을 건너뛸 수 있는 계정 없음. 건너뛴 job 은 통과, 실패는 실패로 센다.
- CI 의 하네스 job(`policy`, `secrets`, `docs`, `hooks`)은 `ci.yml` 의 `harness:begin`~`harness:end` 구간에 있다. 프로젝트 job(빌드·테스트)은 구간 밖에 두고 `ci-pass` 의 `needs` 에 넣는다.
- 문서 검사: `bash tools/docs-check.sh` (머리말·`based_on` 버전·링크·PRD 기능 ID(FR)·화면 ID(SCR)로 API·PLAN·DESIGN 추적, 완료 작업의 PLAN 보관, 자세한 내용은 [docs/README.md](../README.md)). CI 는 오류로, pre-commit(②)은 경고로만 처리한다. `--matrix`는 검사 대신 FR 추적표(FR마다 API·BE·FE 작업)를 출력한다(마일스톤 종료 점검용). `--base <참조>`를 주면 `covers` 검사(바뀐 코드를 설명하는 문서가 함께 바뀌었는지)도 한다. CI 는 PR 의 대상 브랜치를, pre-commit 은 `origin/develop` 을 기준으로 쓰고, 문서를 고칠 내용이 없는 PR 은 커밋 메시지의 `Docs-Unchanged: <사유>` 줄로 건너뛴다.
- 테스트: `bash tools/tests/git-policy.sh` (②), `bash tools/hooks-src/tests/run.sh` (①), `bash tools/tests/docs-check.sh` (문서 검사).

## 2. 보안 가드 (에이전트 훅)

`.claude/settings.json` 의 PreToolUse 훅이 아래를 **차단**한다 (원본: `tools/hooks-src/`).

- main 직접 commit/push, force push, main 대상 PR, PR 병합, 규칙 위반 브랜치명
- `.env`·키·인증서·`secrets/` 등 시크릿 파일의 읽기/쓰기 (`.env.example` 은 허용)
- `rm -r/-rf`, `find -delete`, `git reset --hard`, `git clean -f`, `DROP DATABASE/TABLE` 등
- 커밋 안 한 변경 버리기: `git checkout -- <경로>`·`git checkout .`·`checkout -f`, `git switch --discard-changes`, `git restore`(작업 트리. `--staged` 만 쓰면 허용), `git stash drop/clear`
- 로컬 DB 데이터 삭제: `docker compose down -v`, `docker volume rm/prune`, `docker system prune --volumes`, SQL 클라이언트(`psql`·`mysql` 등)로 보내는 `TRUNCATE`·`WHERE` 없는 `DELETE`
- GitHub 원격 작업: `gh api -X DELETE`, `gh api` 로 공개 범위 바꾸기(`visibility=`·`private=`), `gh repo edit --visibility`, `gh repo archive`, `gh release create/edit/delete/upload`, `gh api` 로 서버 규칙(`rulesets`, `branches/<이름>/protection`, GraphQL 의 `create/update/delete` + `RepositoryRuleset`·`BranchProtectionRule`)을 바꾸는 요청. 읽기(GET)는 허용하고, 메서드를 적지 않아도 `-f`·`-F`·`--input` 이 있으면 gh 가 POST 로 보내므로 막는다. 이유: gh 는 사용자(저장소 관리자) 계정으로 로그인돼 있어, 에이전트가 서버 규칙을 끄면 3겹 방어의 최종 방어선이 사라진다. GraphQL 은 질의를 파일(`-F 이름=@파일`)·`--input`·명령 치환으로 넘기는 것도 막는다(가드가 내용을 볼 수 없으므로 질의는 `-f query='...'` 로 명령에 직접 적는다). 로그인 토큰 출력(`gh auth token`, `gh auth status -t`/`--show-token`)도 막는다: 토큰이 대화 기록에 남고, 그 토큰이면 가드를 거치지 않는 도구로 무엇이든 보낼 수 있다
- 밖으로 내보내기: `curl`·`wget` 의 파일 업로드(`-d @파일`, `-F x=@파일`, `-T`, `--post-file` 등)는 `localhost`·`127.0.0.1` 로만 허용, 패키지 배포(`npm/pnpm/yarn publish`, `gradle publish`)
- `.claude/hooks`, `.claude/settings*.json`, `tools/hooks-ctl.sh` 수정/실행 (읽기는 허용)

**Fail-Closed**: 훅이 고장 나도 도구 호출은 통과되지 않는다. 대신 정책 위반(🚫)과 훅 고장(⛔ `hook-error`)을 구분해 원인과 복구 명령을 알려 준다.

### 운영용 훅과 MVP 훅

- 기본(운영용) `guard-bash.sh` 는 `gh pr merge` 를 차단한다. MVP 를 만드는 동안만 `guard-bash-mvp.sh` 를 쓴다. 규칙은 `guard-bash.sh` 한 곳에만 있고, `guard-bash-mvp.sh` 는 그 파일을 MVP 모드로 실행하는 5줄짜리 래퍼다. 두 모드는 `gh pr merge` 처리만 다르다(MVP 는 허용하되 `--admin` 은 차단). 모드는 실행된 파일 이름으로 정하므로 환경 변수로 바꿀 수 없다.
- 전환은 사람이 한다: `! HOOKS_MODE=mvp bash tools/hooks-ctl.sh install` (MVP), `! bash tools/hooks-ctl.sh install` (운영용 복귀). 설정 원본은 `settings.template.json`(운영) / `settings.mvp.template.json`(MVP).
- **복귀를 잊지 않게 하는 장치**: main 대상 PR(release/hotfix)에서 `.claude/settings.json` 에 `guard-bash-mvp` 가 있으면 CI `policy` job 이 실패한다(`check_no_mvp_hook`, `tools/git-policy.sh`). 복귀는 PLAN 5장의 사람 준비(H) 항목으로도 적는다.
- MVP 모드에서 병합 전 CI 확인은 에이전트 규칙(`AGENTS.md` 4장)이다. 서버 규칙으로 develop 에 `CI 통과` 필수 검사를 걸어 두면 CI 가 실패한 PR 은 서버가 막는다.

### 사람용 명령 (`!` 접두사 = 훅을 거치지 않고 실행)

| 명령 | 동작 |
|---|---|
| `! bash tools/hooks-ctl.sh verify` | 원본 빌드 + 자체 테스트만 (활성화 안 함) |
| `! bash tools/hooks-ctl.sh install` | 빌드 → 테스트 → 원자적 교체 → 설정 반영 → 스모크 (실패 시 자동 롤백) |
| `! bash tools/hooks-ctl.sh check` | 설치 상태 진단 |
| `! bash tools/hooks-ctl.sh fix` | 진단 → 재설치 → 안 되면 이전 버전 롤백 |
| `! bash tools/hooks-ctl.sh rollback` | 직전 버전으로 즉시 복원 |

### 원본과 설치본

- 원본 `tools/hooks-src/`(에이전트가 수정 가능), 설치본 `.claude/hooks/`(사람이 `install`로 반영).
- CI가 설치본과 원본이 같은지 검사하므로, 훅 원본을 바꾸면 사람의 `install` 후에 커밋한다. 하네스 `upgrade.sh` 로 원본이 바뀐 때도 같다.
- 설치본을 바꾸면 이전 설치본은 `.claude/hooks.prev/`, `.claude/settings.json.prev` 에 남는다. `rollback` 이 되돌아가는 대상이므로 지우지 않는다.

### 인자 역할

같은 단어라도 경로(`cat secrets/x`)와 글자(커밋 메시지, 검색어, 출력 문구)를 구분한다.

- 글자 자리: `echo`/`printf` 인자, `git commit|tag` 의 `-m` 값, `gh pr|issue|release` 의 `--title`/`--body`, `grep` 계열의 검색 패턴, `cat`·`tee`·`git commit`·`gh` 로 가는 heredoc 본문
- 경로 자리: `-F`, `--body-file`, 리다이렉션 대상. `$(..)`·백틱·파이프가 섞인 명령은 치환하지 않고 그대로 검사한다.
- 그래도 본문 속 글자를 명령으로 읽는 오탐이 남는다(예: `python3 -` heredoc 안의 보호 경로, PR 설명 속 금지 옵션). 긴 글은 파일로 먼저 쓰고 `--body-file`·`git commit -F` 로 넘긴다 (AGENTS.md 5장).

### 한계

훅은 셸 문자열을 단순 분석하므로 `bash -c`, 변수 치환, 스크립트 내부 명령 같은 우회까지는 막지 못한다. 보조 방어선일 뿐이고, 최종 방어선은 서버 규칙(③)이다.
훅과 `permissions.deny` 는 **Claude 가 입력한 명령만** 본다. 테스트·빌드 도구가 띄운 프로그램(의존성의 설치 스크립트, 테스트 플러그인) 안에서 `.env` 를 읽어 외부로 보내는 일은 둘 다 보지 못한다. 이 경로는 운영체제 수준의 샌드박스만 막을 수 있다(아래 절). 그래도 로컬 `.env` 에는 개발용 값만 두고 운영 비밀값은 이 컴퓨터에 두지 않는다.

### 샌드박스 (`settings.json` 의 `sandbox`)

Claude 가 실행한 Bash 명령과 그 자식 프로세스에 운영체제(macOS Seatbelt)가 파일·네트워크 제한을 건다. 설정 원본은 두 템플릿의 `sandbox` 블록이고 `install` 이 합친다.

> **기본은 꺼짐**(`sandbox.enabled: false`): 켜면 의존성 받기·Docker 는 사람이 `!` 로 실행해야 하고 `gh` 는 단독으로만 실행해야 하는 등 제약이 크다. 꺼져 있는 동안 자식 프로세스의 비밀 파일 읽기·외부 전송은 막히지 않으므로(위 "한계"), 로컬 `.env` 에 개발용 값만 두는 원칙이 유일한 방어다. `Read(~/.ssh/**)` 등 읽기 금지는 Claude 의 Read 도구에는 계속 적용된다.
> 켜기: 두 템플릿의 `enabled` 를 `true` 로 바꾸고 `install` 한 뒤 `/sandbox` 에서 켠다. 스택마다 더 필요한 허용(빌드 도구 캐시 쓰기, 패키지 저장소 도메인)은 스택 문서에 있다. 아래 내용은 켤 때의 동작이다.

- 읽기 금지: `permissions.deny` 의 `Read(...)` 가 샌드박스 읽기 금지로도 들어간다. 그래서 홈의 자격증명(`~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.kube`, `~/.config/gh`, `~/.docker/config.json`, `~/.netrc`, `~/.git-credentials`)을 deny 에 둔다. 이 규칙이 없으면 자식 프로세스가 `~/.ssh` 개인 키와 `~/.aws/credentials` 를 읽을 수 있다. git 은 HTTPS + 키체인을 쓰므로 `~/.ssh` 를 막아도 push 에 영향이 없다.
- 네트워크: 바깥 접속은 샌드박스의 필터링 프록시(`HTTPS_PROXY`)를 거쳐 허용 목록(`network.allowedDomains`)에 있는 곳만 나간다. 기본 목록은 `github.com`(git push)뿐이다. 새로 필요하면 템플릿에 추가하고 이유를 스택 문서나 이 문서에 적는다.
- 예외와 이유
  - `gh *` 는 샌드박스 밖에서 실행(`excludedCommands`): Go 프로그램이 샌드박스 안에서 TLS 인증서를 검증하지 못한다. `gh` 는 에이전트 훅이 따로 검사한다.
    예외는 연결된 명령 전체가 해당할 때만 적용된다. `gh … | tail` 처럼 파이프를 붙이면 샌드박스 안에서 돌아 실패하므로 `gh` 는 단독으로 실행한다.
  - 로컬 포트 열기 허용(`network.allowLocalBinding`): 빌드 도구가 localhost 포트를 여는 경우가 있다. 이 컴퓨터 안의 포트만 열리고 외부 접속 제한은 그대로다.
  - Docker 는 열지 않는다: Docker 소켓은 사실상 이 컴퓨터의 관리자 권한이라 열면 샌드박스가 의미 없다. Docker 가 필요한 실행(로컬 DB, 통합 테스트)은 사람이 `!` 로 하고, 에이전트는 CI 결과로 확인한다.
- Strict(`allowUnsandboxedCommands: false`): 에이전트가 샌드박스 밖 재실행을 요청할 수 없다. 샌드박스 때문에 안 되는 일(Docker, 새 의존성 받기)은 사람이 `!` 로 한다. `excludedCommands`(`gh`)는 이와 별개로 샌드박스 밖에서 돈다.
- `/sandbox` 의 모드는 Regular permissions(허락 흐름은 그대로)로 쓴다. 고른 모드는 `.claude/settings.local.json` 에 저장된다.
- 브랜치 전환(머지 뒤 develop 으로 돌아갈 때)
  - 왜 조심하나: 샌드박스는 에이전트 명령이 `.claude/hooks`·`.claude/settings*.json` 에 쓰는 것을 막는다. `git switch` 도 파일을 고쳐 쓰는 일이라 같이 막힌다. 훅을 바꾼 PR 을 머지한 뒤 옛 develop 으로 바로 switch 하면, 일반 파일은 옛 버전이 되고 `.claude/` 만 새 버전으로 남아 작업 폴더가 섞인다.
  - 순서: 기능 브랜치에 머문 채 ① `git fetch origin develop:develop` — 파일은 그대로 두고 로컬 develop 이 가리키는 커밋만 최신으로 옮긴다(fast-forward 가 안 되면 아무것도 안 바꾸고 실패). ② `git switch develop` — 이제 두 브랜치의 `.claude/` 가 같아 git 이 고쳐 쓸 파일이 없으니 막히지 않는다.
  - 예외: 두 브랜치의 `.claude/` 가 실제로 다를 때(예: 훅 PR 이 머지되기 전에 다른 브랜치로 가야 할 때)는 샌드박스 밖에서 해야 하므로 사람이 `!` 로 한다.
  - 하지 않는 것: 샌드박스에 `.claude/` 쓰기를 허용하면 이 불편은 사라지지만, 오염된 테스트 코드도 훅을 지울 수 있게 되므로 허용하지 않는다.

알려진 후속 과제: 따옴표 안의 `;`·`|` 분리로 인한 오탐, `git -C <dir> commit` heredoc 미처리.
