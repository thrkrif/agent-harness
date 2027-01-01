#!/usr/bin/env bash
# 하네스가 설치된 프로젝트를 이 저장소의 버전으로 갱신한다. 사람이 실행한다(에이전트에게 맡기지 않는다).
#
#   bash upgrade.sh <대상 저장소> [--keep <경로>]... [--take <경로>]...
#   bash upgrade.sh --adopt --stack <이름> <대상 저장소>   .harness-version 이 없는 기존 프로젝트를 처음 연결
#   --dev  하네스 폴더가 릴리스 태그가 아니어도 실행한다 (하네스 자체 시험용. .harness-version 에 build=dev 를 남긴다)
#
# 프로젝트는 하네스 파일을 고쳐 써도 된다. upgrade 는 파일마다 기록(.harness-version)과 비교해
#   하네스만 바뀜 → 받는다            프로젝트만 고침 → 그대로 둔다
#   둘 다 바뀜    → 아무것도 바꾸지 않고 멈춘다. 파일마다 사람이 정한다:
#                   --keep <경로>  프로젝트 것 유지 (기록되어 다음부터 건너뛴다. 하네스가 다시 바뀌면 경고)
#                   --take <경로>  하네스 것 받기 (프로젝트가 고친 내용은 사라진다)
#   .harness-version 에 upgrade=off 가 있으면 갱신하지 않는다.
#   seed 파일은 없을 때만 만들고, removed 파일은 지우지 않고 알린다.
#
# 안전 장치
#   · 하네스 폴더가 릴리스 태그(v<VERSION>)에 그대로 있어야 한다(lib/harness.sh 의 h_require_release).
#   · 대상의 작업 트리가 깨끗해야 한다(바뀐 내용을 git diff 로 확인하기 위해).
#   · 모든 파일을 임시 폴더에서 만들고, 갱신 결과로 훅·git 정책 테스트를 돌린 뒤 반영한다.
#     하나라도 실패하면 아무것도 바꾸지 않는다(--keep·--take 를 섞어 가드 파일이 서로 안 맞게 되는 경우를 막는다).
#   · 보안 파일(lib/harness.sh 의 h_is_guarded)이 바뀌면 diff 를 보여 주고 터미널에서 y 를 받아야 반영한다.
# 하지 않는 일: 커밋, 훅 설치. 훅 원본이 바뀌면 사람이 hooks-ctl.sh install 을 해야 한다(마지막에 안내).
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib/harness.sh"

TARGET=""; STACK=""; ADOPT=0; DEV=0; KEEP=" "; TAKE=" "
while [ $# -gt 0 ]; do
  case "$1" in
    --adopt) ADOPT=1; shift ;;
    --dev) DEV=1; shift ;;
    --stack) STACK="${2:-}"; shift 2 ;;
    --stack=*) STACK="${1#--stack=}"; shift ;;
    --keep) [ -n "${2:-}" ] || h_die "--keep 에 경로가 필요함"; KEEP="$KEEP$2 "; shift 2 ;;
    --take) [ -n "${2:-}" ] || h_die "--take 에 경로가 필요함"; TAKE="$TAKE$2 "; shift 2 ;;
    -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
    -*) h_die "모르는 옵션: $1" ;;
    *) [ -z "$TARGET" ] || h_die "대상은 하나만 줄 수 있음"; TARGET="$1"; shift ;;
  esac
done
[ -n "$TARGET" ] || h_die "대상 저장소를 주세요" "bash upgrade.sh <대상 저장소>"
T="$(h_target_root "$TARGET")"
h_require_release "$DEV"
in_list() { case "$1" in *" $2 "*) return 0 ;; esac; return 1; }

# 1. 버전과 스택
if [ -f "$T/.harness-version" ]; then
  [ "$(h_read_version_field "$T" upgrade)" = off ] && h_die "이 프로젝트는 갱신을 잠가 두었음 (.harness-version 의 upgrade=off)" \
    "하네스에서 갈라져 나온 프로젝트입니다. 받고 싶으면 그 줄을 지운 뒤 다시 실행하세요. 차이는 bash status.sh $T 로 봅니다."
  [ "$ADOPT" -eq 0 ] || h_die "이미 연결된 프로젝트에는 --adopt 를 쓰지 않음" "bash upgrade.sh $T"
  FROM="$(h_read_version_field "$T" version)"
  CUR_STACK="$(h_read_version_field "$T" stack)"
  [ -n "$FROM" ] && [ -n "$CUR_STACK" ] || h_die ".harness-version 형식 오류: $T/.harness-version"
  if [ -n "$STACK" ] && [ "$STACK" != "$CUR_STACK" ]; then
    h_die "스택 변경은 지원하지 않음 (지금: $CUR_STACK, 요청: $STACK)"
  fi
  STACK="$CUR_STACK"
  h_version_lt "$H_VERSION" "$FROM" && h_die "하네스($H_VERSION)가 프로젝트에 적용된 버전($FROM)보다 오래됨" "하네스 저장소를 최신으로 받으세요"
else
  [ "$ADOPT" -eq 1 ] || h_die ".harness-version 이 없음: 하네스가 설치되지 않은 프로젝트" \
    "새 프로젝트: bash install.sh $T --stack <이름>" \
    "이미 규칙 파일이 있는 프로젝트: bash upgrade.sh --adopt --stack <이름> $T"
  [ -n "$STACK" ] || h_die "--adopt 에는 --stack 이 필요함 (none 또는 stacks/ 아래 이름)"
  FROM="(연결 전)"
fi
h_check_stack "$STACK"

# 2. 작업 트리가 깨끗해야 한다
dirty="$(git -C "$T" status --porcelain)"
[ -z "$dirty" ] || h_die "대상의 작업 트리에 커밋하지 않은 변경이 있음" "커밋하거나 정리한 뒤 다시 실행하세요 (git -C $T status)"

# 3. 파일마다 상태를 정하고 임시 폴더에 만든다
ENTRIES="$(h_entries "$STACK")"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/harness-upgrade.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/files"; REC="$STAGE/records"; : > "$REC"
errors=(); removed=(); seeded=(); conflicts=(); stale=(); left=()
known=" "
while IFS=$'\t' read -r mode path; do
  known="$known$path "
  if [ "$mode" = removed ]; then
    if [ -e "$T/$path" ]; then removed+=("$path"); fi; continue
  fi
  src="$(h_src "$STACK" "$path")"; base="$H_ROOT/files/$path"
  [ -f "$src" ] || { errors+=("하네스에 파일이 없음: $src"); continue; }
  if [ "$mode" = block ]; then
    why="$(h_block_check "$base")" || { errors+=("하네스 공통 원본의 표시 오류: files/$path ($why)"); continue; }
  fi
  if [ "$mode" = seed ]; then
    [ -e "$T/$path" ] && continue
    mkdir -p "$STAGE/files/$(dirname "$path")"; cp "$src" "$STAGE/files/$path"; seeded+=("$path"); continue
  fi
  [ "$mode" = managed ] || [ "$mode" = block ] || { errors+=("manifest 의 모르는 모드: $mode $path"); continue; }

  read -r state keephash <<< "$(h_classify "$T" "$STACK" "$mode" "$path")"
  new="$(h_new_hash "$mode" "$STACK" "$path")"
  if in_list "$TAKE" "$path" && in_list "$KEEP" "$path"; then
    errors+=("$path: --keep 과 --take 를 함께 줄 수 없음"); continue
  elif in_list "$TAKE" "$path"; then
    [ "$state" = broken ] && { errors+=("$path: 하네스 표시가 깨져 받을 수 없음. 표시 한 쌍으로 감싸 주세요"); continue; }
    state=take
  elif in_list "$KEEP" "$path"; then
    printf 'keep %s %s\n' "$new" "$path" >> "$REC"; continue
  fi
  case "$state" in
    same)       printf 'file %s %s\n' "$new" "$path" >> "$REC"; continue ;;
    local)      printf 'file %s %s\n' "$keephash" "$path" >> "$REC"; left+=("$path"); continue ;;
    kept)       printf 'keep %s %s\n' "$keephash" "$path" >> "$REC"; continue ;;
    kept-stale) printf 'keep %s %s\n' "$keephash" "$path" >> "$REC"; stale+=("$path"); continue ;;
    conflict)   conflicts+=("$path"); continue ;;
    broken)     errors+=("$path: 표시가 깨짐. 하네스 구간을 표시 한 쌍으로 감싸 주세요"); continue ;;
    take|new)   ;;
  esac
  # 받는다
  mkdir -p "$STAGE/files/$(dirname "$path")"
  if [ "$mode" = block ]; then
    h_block_extract "$base" > "$STAGE/.block"
    if [ -e "$T/$path" ]; then h_block_replace "$T/$path" "$STAGE/.block" > "$STAGE/files/$path"
    else h_block_replace "$src" "$STAGE/.block" > "$STAGE/files/$path"; seeded+=("$path"); fi
  else
    cp "$src" "$STAGE/files/$path"
    [ -e "$T/$path" ] || seeded+=("$path")
  fi
  if h_is_exec "$path"; then chmod +x "$STAGE/files/$path"; fi
  printf 'file %s %s\n' "$new" "$path" >> "$REC"
done <<< "$ENTRIES"
rm -f "$STAGE/.block"
for p in $KEEP $TAKE; do in_list "$known" "$p" || errors+=("하네스가 관리하지 않는 경로: $p"); done
if [ ${#errors[@]} -gt 0 ]; then
  h_die "갱신하지 않음 (문제 ${#errors[@]}개, 아무것도 바꾸지 않았다)" "${errors[@]}"
fi
if [ ${#conflicts[@]} -gt 0 ]; then
  echo "== 프로젝트와 하네스가 둘 다 바꾼 파일 ${#conflicts[@]}개 (아무것도 바꾸지 않았다)" >&2
  for p in "${conflicts[@]}"; do
    flag=""; h_is_guarded "$p" && flag="  [보안 파일]"
    printf '  %s%s\n' "$p" "$flag" >&2
  done
  h_die "파일마다 정한 뒤 다시 실행하세요" \
    "프로젝트 것 유지: --keep <경로>   (다음 upgrade 부터 건너뛴다. 하네스가 다시 바뀌면 status.sh 가 경고)" \
    "하네스 것 받기:   --take <경로>   (프로젝트가 고친 내용은 사라진다. 필요한 부분은 받은 뒤 다시 고친다)" \
    "차이 보기: bash $H_ROOT/status.sh $T --diff"
fi

# 4. 갱신 결과로 훅·git 정책 테스트를 돌린다 (반영 전, 임시 폴더에서)
staged="$(cd "$STAGE/files" && find . -type f | sed 's#^\./##' | sort)"
run_hooks=0; run_policy=0
while IFS= read -r f; do
  case "$f" in
    tools/hooks-src/*) run_hooks=1 ;;
    tools/git-policy.sh|tools/tests/git-policy.sh|tools/setup-git-hooks.sh|.githooks/*) run_policy=1 ;;
  esac
done <<< "$staged"
if [ "$run_hooks" = 1 ] || [ "$run_policy" = 1 ]; then
  CHK="$STAGE/check"; mkdir -p "$CHK/tools/tests"
  for p in tools/hooks-src tools/git-policy.sh tools/tests/git-policy.sh tools/setup-git-hooks.sh .githooks; do
    if [ -e "$T/$p" ]; then mkdir -p "$CHK/$(dirname "$p")"; cp -R "$T/$p" "$CHK/$p"; fi
  done
  (cd "$STAGE/files" && find . -type f) | while IFS= read -r f; do
    f="${f#./}"; mkdir -p "$CHK/$(dirname "$f")"; cp -p "$STAGE/files/$f" "$CHK/$f"
  done
  if [ "$run_hooks" = 1 ]; then
    HK="$STAGE/hooks"; mkdir "$HK"; hf=()
    for f in _lib.sh guard-bash.sh guard-files.sh run-guard.sh; do
      if [ -f "$CHK/tools/hooks-src/$f" ]; then cp "$CHK/tools/hooks-src/$f" "$HK/"; hf+=("$f"); fi
    done
    (cd "$HK" && for f in "${hf[@]}"; do printf '%s  %s\n' "$(h_sha < "$f")" "$f"; done > MANIFEST.sha256)
    h_run "훅 테스트 실행 중 (1분 남짓 걸림)" "$STAGE/hooks-test.log" \
      env HOOKS_DIR="$HK" bash "$CHK/tools/hooks-src/tests/run.sh" \
      || h_die "갱신 결과로 훅 테스트가 실패함 (아무것도 바꾸지 않았다)" \
           "--keep·--take 를 섞어 가드 파일끼리 안 맞게 됐거나, 프로젝트가 고친 가드와 하네스 변경이 부딪친다" \
           "$(grep -E 'FAIL|결과' "$STAGE/hooks-test.log" | head -8 | tr '\n' ' ')"
    h_ok "훅 테스트 통과 (갱신 결과 기준)"
  fi
  if [ "$run_policy" = 1 ] && [ -f "$CHK/tools/tests/git-policy.sh" ]; then
    h_run "git 정책 테스트 실행 중" "$STAGE/policy-test.log" bash "$CHK/tools/tests/git-policy.sh" \
      || h_die "갱신 결과로 git 정책 테스트가 실패함 (아무것도 바꾸지 않았다)" "$(tail -5 "$STAGE/policy-test.log" | tr '\n' ' ')"
    h_ok "git 정책 테스트 통과 (갱신 결과 기준)"
  fi
fi

# 5. 보안 파일이 바뀌면 diff 를 보여 주고 사람의 확인을 받는다.
#    답은 터미널(/dev/tty)에서만 받는다. 터미널이 없는 실행(에이전트·스크립트)은 거부하고, 건너뛰는 옵션은 두지 않는다.
guarded=()
while IFS= read -r f; do
  [ -n "$f" ] || continue
  h_is_guarded "$f" || continue
  if [ ! -e "$T/$f" ] || ! cmp -s "$T/$f" "$STAGE/files/$f"; then guarded+=("$f"); fi
done <<< "$staged"
if [ ${#guarded[@]} -gt 0 ]; then
  echo "== 보안 파일 변경 ${#guarded[@]}개 (가드·git 훅·CI·에이전트 규칙)"
  for f in "${guarded[@]}"; do
    old="$T/$f"; [ -e "$old" ] || old=/dev/null
    diff -u --label "a/$f" --label "b/$f" "$old" "$STAGE/files/$f" || true
  done
  { : < /dev/tty; } 2>/dev/null || h_die "보안 파일이 바뀌는데 확인할 터미널이 없음 (아무것도 바꾸지 않았다)" \
    "사람이 터미널에서 직접 실행하세요. 에이전트에게 맡기지 않습니다."
  printf '위 보안 파일 변경을 반영할까요? 하네스 저장소의 PR 에서 검토한 변경인지 확인하세요 [y/N] ' > /dev/tty
  ans=""; IFS= read -r ans < /dev/tty || true
  case "$ans" in y|Y|yes|YES) ;; *) h_die "반영하지 않음 (아무것도 바꾸지 않았다)" ;; esac
fi

# 6. 반영
(cd "$STAGE/files" && find . -type f) | while IFS= read -r f; do
  f="${f#./}"; mkdir -p "$T/$(dirname "$f")"; cp -p "$STAGE/files/$f" "$T/$f"
done
h_write_version "$T" "$STACK" "$REC"

echo "== 하네스 $FROM → $H_VERSION (스택: $STACK) → $T"
changed="$(git -C "$T" status --porcelain)"
if [ -z "$(printf '%s\n' "$changed" | grep -v ' \.harness-version$' | grep -v '^$' || true)" ]; then
  h_ok "바뀐 파일 없음 (기록만 갱신)"
else
  printf '%s\n' "$changed" | sed 's/^/  /'
fi
[ ${#seeded[@]} -gt 0 ] && h_note "새로 만든 파일: ${seeded[*]}"
[ ${#left[@]} -gt 0 ] && h_note "프로젝트가 고친 파일이라 그대로 둠(하네스 변경 없음): ${left[*]}"
if [ ${#stale[@]} -gt 0 ]; then
  for p in "${stale[@]}"; do
    if h_is_guarded "$p"; then echo "  ⚠️  [보안 파일] 유지 중인데 하네스가 바뀜: $p  ← 보안 수정일 수 있다. status.sh --diff 로 꼭 확인" >&2
    else h_note "유지 중인데 하네스가 바뀜: $p (status.sh --diff 로 확인)"; fi
  done
fi
[ ${#removed[@]} -gt 0 ] && h_note "하네스에서 빠진 파일(직접 확인 후 지우세요): ${removed[*]}"

[ -n "${HARNESS_UPDATE_TAG:-}" ] && exit 0   # update.sh 가 부른 경우: 남은 일은 update.sh 가 한다
echo
echo "다음은 사람이 한다 (update.sh 를 쓰면 아래를 한 번에 한다):"
echo "  1. 바뀐 내용 확인: git -C $T diff"
if printf '%s\n' "$changed" | grep -q 'tools/hooks-src/'; then
  echo "  2. 훅 원본이 바뀜: bash tools/hooks-ctl.sh install  → .claude/ 변경도 함께 커밋 (CI 가 원본·설치본 일치를 검사)"
fi
echo "  3. feature 브랜치에서 커밋하고 develop 대상 PR 로 올린다 (커밋 본문에 Docs-Unchanged 줄이 필요할 수 있다)"
