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
- 문서 검사: `bash tools/docs-check.sh` (머리말·`based_on` 버전·링크·PRD 기능 ID(FR)·화면 ID(SCR)로 API·PLAN·DESIGN 추적, 완료 작업의 PLAN 보관, 떼어 낸 작업의 부분 진행 기록, 자세한 내용은 [docs/README.md](../README.md)). CI 는 오류로, pre-commit(②)은 경고로만 처리한다. `--matrix`는 검사 대신 FR 추적표(FR마다 API·BE·FE 작업)를 출력한다(마일스톤 종료 점검용). `--base <참조>`를 주면 `covers` 검사(바뀐 코드를 설명하는 문서가 함께 바뀌었는지)도 한다. CI 는 PR 의 대상 브랜치를, pre-commit 은 `origin/develop` 을 기준으로 쓰고, 문서를 고칠 내용이 없는 PR 은 커밋 메시지의 `Docs-Unchanged: <사유>` 줄로 건너뛴다.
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

### 병합 허용 범위 (`gh pr merge`)

- 가드는 하나(`guard-bash.sh`)다. `gh pr merge` 는 **develop 대상 PR 일 때만** 허용한다. 대상은 `gh pr view <번호> --json baseRefName` 으로 확인하고, 확인하지 못하거나 develop 이 아니면(main 대상 포함) 차단한다. `--admin` 도 차단한다.
- 병합 전 CI 확인(`CI 통과` 성공)은 에이전트 규칙(`AGENTS.md` 4장)이고, 서버 규칙(develop 의 `CI 통과` 필수 검사)이 최종 방어선이다. main 병합은 사람만 한다(release/hotfix).
- 예전에는 병합을 막는 운영용과 허용하는 MVP 용 훅을 따로 두고 사람이 갈아 끼웠다. main 병합이 곧 배포(CD)가 되면서 릴리스마다 전환하는 비용이 보호 효과보다 커서 하나로 합쳤다(2026-12-11, 사용자 결정). 협업자가 생기면 develop 병합 허용을 다시 조일지 정한다(PLAN H-2).
