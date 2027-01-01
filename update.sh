#!/usr/bin/env bash
# 하네스를 설치한 프로젝트를 최신 릴리스로 갱신하는 한 줄 명령. 사람이 실행한다(에이전트에게 맡기지 않는다).
#
#   bash ../agent-harness/update.sh <대상 저장소> [--to v<버전>] [--keep <경로>]... [--take <경로>]... [--no-pr] [--no-push]
#
# 하는 일 (순서대로. 하나라도 실패하면 멈춘다)
#   1. 하네스 폴더: git fetch --tags → 가장 최근 릴리스 태그(또는 --to)로 switch --detach
#   2. 대상: develop 으로 옮겨 pull → feature/harness-<버전> 브랜치를 만든다
#   3. upgrade.sh 로 파일을 받는다 (보안 파일이 바뀌면 diff 를 보여 주고 y 를 묻는다)
#   4. 훅 원본이 바뀌었으면 tools/hooks-ctl.sh install 로 .claude/ 를 다시 만든다
#   5. 커밋 → push → develop 대상 PR (gh 가 있을 때). 병합은 사람이 PR 에서 확인한 뒤 한다
#
#   --to v<버전>  가장 최근이 아닌 릴리스로 (update.sh 가 있는 릴리스만)
#   --keep/--take upgrade.sh 에 그대로 넘긴다 (둘 다 바뀐 파일이 있어 멈췄을 때)
#   --no-pr       push 까지만 한다      --no-push  커밋까지만 한다
#
# 하네스 폴더가 릴리스 태그로 옮겨지므로, 하네스를 고치던 중이면 끝난 뒤 git -C <하네스> switch develop 으로 돌아간다.
# 세부 조정(--adopt, 기록만 남기기 등)이 필요하면 upgrade.sh 를 직접 쓴다.
set -euo pipefail

main() {
  . "$(cd "$(dirname "$0")" && pwd)/lib/harness.sh"

  local target="" to="" push=1 pr=1 pass=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --to) [ -n "${2:-}" ] || h_die "--to 에 태그가 필요함 (예: --to v0.8.0)"; to="$2"; shift 2 ;;
      --to=*) to="${1#--to=}"; shift ;;
      --keep|--take) [ -n "${2:-}" ] || h_die "$1 에 경로가 필요함"; pass+=("$1" "$2"); shift 2 ;;
      --no-pr) pr=0; shift ;;
      --no-push) push=0; pr=0; shift ;;
      -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
      -*) h_die "모르는 옵션: $1" ;;
      *) [ -z "$target" ] || h_die "대상은 하나만 줄 수 있음"; target="$1"; shift ;;
    esac
  done
  [ -n "$target" ] || h_die "대상 저장소를 주세요" "bash update.sh <대상 저장소>"
  local T; T="$(h_target_root "$target")"

  # 1. 하네스 폴더를 릴리스 태그로. 옮긴 뒤에는 그 릴리스의 update.sh 로 다시 시작한다(이 파일이 바뀔 수 있으므로).
  if [ -z "${HARNESS_UPDATE_TAG:-}" ]; then
    git -C "$H_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
      || h_die "하네스 폴더가 git 저장소가 아님: $H_ROOT" "git clone $H_SOURCE 로 받으세요"
    [ -z "$(git -C "$H_ROOT" status --porcelain)" ] \
      || h_die "하네스 폴더에 커밋하지 않은 변경이 있어 릴리스로 옮길 수 없음" "git -C $H_ROOT status 로 확인하세요"
    if git -C "$H_ROOT" remote get-url origin >/dev/null 2>&1; then
      h_run "하네스 릴리스 태그 받는 중" "$(mktemp "${TMPDIR:-/tmp}/harness-fetch.XXXXXX")" \
        git -C "$H_ROOT" fetch --tags --quiet origin || h_die "git fetch 실패: $H_ROOT" "네트워크를 확인하고 다시 실행하세요"
    else
      h_note "하네스 폴더에 origin 이 없어 태그를 받지 않음 (이미 있는 태그 중에서 고른다)"
    fi
    local tag="${to:-$(git -C "$H_ROOT" tag -l 'v[0-9]*' --sort=-v:refname | head -n1)}"
    [ -n "$tag" ] || h_die "릴리스 태그가 없음: $H_ROOT"
    git -C "$H_ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null || h_die "태그가 없음: $tag" "git -C $H_ROOT tag -l 'v*' 로 확인하세요"
    if [ "$(git -C "$H_ROOT" rev-parse HEAD)" != "$(git -C "$H_ROOT" rev-parse "$tag^{commit}")" ]; then
      local was; was="$(git -C "$H_ROOT" symbolic-ref --short -q HEAD || true)"
      git -C "$H_ROOT" switch -q --detach "$tag"
      h_ok "하네스 폴더를 $tag 로 옮김${was:+ (원래 브랜치 $was 로 돌아가려면: git -C $H_ROOT switch $was)}"
    fi
    [ -f "$H_ROOT/update.sh" ] || h_die "$tag 에는 update.sh 가 없음 (0.8.0 부터 있다)" \
      "그 릴리스는 README 의 단계대로 upgrade.sh 로 갱신하세요"
    local again=("$T")
    [ "$push" -eq 1 ] || again+=(--no-push)
    [ "$pr" -eq 1 ] || again+=(--no-pr)
    HARNESS_UPDATE_TAG="$tag" exec "$BASH" "$H_ROOT/update.sh" "${again[@]}" "${pass[@]+"${pass[@]}"}"
  fi
  h_require_release 0

  # 2. 대상: 확인 → develop 최신화 → 브랜치
  [ -f "$T/.harness-version" ] || h_die ".harness-version 이 없음: 하네스가 설치되지 않은 프로젝트" \
    "새 프로젝트: bash $H_ROOT/install.sh $T" "기존 프로젝트를 처음 연결: bash $H_ROOT/upgrade.sh --adopt --stack <이름> $T"
  [ -z "$(git -C "$T" status --porcelain)" ] || h_die "대상의 작업 트리에 커밋하지 않은 변경이 있음" "git -C $T status 로 확인하세요"
  local from build
  from="$(h_read_version_field "$T" version)"; build="$(h_read_version_field "$T" build)"
  if [ "$from" = "$H_VERSION" ] && [ -z "$build" ]; then
    h_ok "이미 하네스 $H_VERSION 임. 할 일 없음"; return 0
  fi

  local base=develop br="feature/harness-$H_VERSION" has_origin=0
  git -C "$T" remote get-url origin >/dev/null 2>&1 && has_origin=1
  git -C "$T" rev-parse -q --verify "refs/heads/$base" >/dev/null || h_die "대상에 $base 브랜치가 없음: $T"
  git -C "$T" rev-parse -q --verify "refs/heads/$br" >/dev/null \
    && h_die "브랜치가 이미 있음: $br" "이전 실행을 이어 가려면 그 브랜치에서 PR 을 올리고, 버리려면 git -C $T branch -D $br 후 다시 실행하세요"
  git -C "$T" switch -q "$base"
  if [ "$has_origin" -eq 1 ]; then
    git -C "$T" pull -q --ff-only origin "$base" || h_die "$base 를 최신으로 받지 못함 (fast-forward 불가)" "git -C $T status 로 확인하세요"
  fi
  git -C "$T" switch -q -c "$br"
  h_ok "대상에 $br 브랜치를 만듦 ($base 기준)"

  # 3. 파일 받기. 실패하면 빈 브랜치를 지우고 develop 으로 돌아간다(다시 실행할 수 있게)
  if ! "$BASH" "$H_ROOT/upgrade.sh" "$T" "${pass[@]+"${pass[@]}"}"; then
    git -C "$T" switch -q "$base" && git -C "$T" branch -q -d "$br"
    h_die "갱신을 멈춤 (대상은 $base 로 돌려 두었다)" \
      "둘 다 바뀐 파일이 있으면 위 안내대로 --keep/--take 를 붙여 다시: bash $H_ROOT/update.sh $T --take <경로>"
  fi

  # 4. 훅 원본이 바뀌었으면 설치본(.claude/)도 다시 만든다. CI 가 원본·설치본 일치를 검사한다
  if git -C "$T" status --porcelain | grep -q ' tools/hooks-src/' && [ -f "$T/tools/hooks-ctl.sh" ]; then
    echo "== 훅 원본이 바뀌어 tools/hooks-ctl.sh install 실행"
    (cd "$T" && bash tools/hooks-ctl.sh install) || h_die "hooks-ctl.sh install 실패 (받은 파일은 $br 에 커밋하지 않은 채 남아 있다)" \
      "원인을 고친 뒤: cd $T && bash tools/hooks-ctl.sh install && git add -A && git commit"
  fi

  # 5. 커밋 → push → PR
  local msg; msg="$(mktemp "${TMPDIR:-/tmp}/harness-msg.XXXXXX")"
  {
    printf 'chore: 하네스 %s 으로 갱신\n\n' "$H_VERSION"
    printf 'agent-harness v%s 릴리스를 update.sh 로 받았다 (이전: %s).\n' "$H_VERSION" "${from:-?}"
    printf '변경 내용: %s/releases/tag/v%s\n\n' "$H_SOURCE" "$H_VERSION"
    printf 'Docs-Unchanged: 하네스가 관리하는 파일을 그 문서와 함께 받음\n'
  } > "$msg"
  git -C "$T" add -A
  git -C "$T" commit -q -F "$msg"
  h_ok "커밋함: $(git -C "$T" log -1 --format='%h %s')"

  if [ "$push" -eq 0 ] || [ "$has_origin" -eq 0 ]; then
    [ "$has_origin" -eq 0 ] && h_note "대상에 origin 이 없어 push 하지 않음"
    echo; echo "다음은 사람이 한다: git -C $T push -u origin $br → develop 대상 PR 을 확인하고 병합"
    return 0
  fi
  git -C "$T" push -q -u origin "$br"
  h_ok "push 함: $br"
  if [ "$pr" -eq 1 ] && command -v gh >/dev/null 2>&1; then
    local body; body="$(mktemp "${TMPDIR:-/tmp}/harness-pr.XXXXXX")"
    {
      printf '하네스를 %s → %s 로 갱신한다 (`update.sh`).\n\n' "${from:-?}" "$H_VERSION"
      printf '## 이번 릴리스 (%s/releases/tag/v%s)\n\n' "$H_SOURCE" "$H_VERSION"
      awk -v v="## $H_VERSION" '$0==v{on=1;next} on&&/^## /{exit} on' "$H_ROOT/CHANGELOG.md"
    } > "$body"
    if (cd "$T" && gh pr create --base "$base" --head "$br" --title "chore: 하네스 $H_VERSION 으로 갱신" --body-file "$body"); then
      echo; echo "다음은 사람이 한다: PR 의 diff 와 CI 를 확인하고 병합"
      return 0
    fi
    h_note "PR 을 만들지 못함. GitHub 에서 직접 만드세요"
  fi
  echo; echo "다음은 사람이 한다: $br → develop PR 을 만들어 확인하고 병합"
}

main "$@"; exit $?
