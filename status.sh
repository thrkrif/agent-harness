#!/usr/bin/env bash
# 프로젝트와 하네스의 차이를 보여 준다. 아무것도 바꾸지 않는다.
#
#   bash status.sh <대상 저장소> [--diff]
#
# 보여 주는 것: 적용된 버전과 이 하네스의 버전, 갱신 잠금(upgrade=off), 파일별 상태
#   하네스가 바뀜              upgrade 하면 받는다
#   프로젝트가 고침            upgrade 해도 그대로 둔다. 하네스에 올릴 후보
#   둘 다 바뀜                 upgrade 가 멈춘다. --keep / --take 로 정한다
#   유지 중                    --keep 으로 정한 파일
#   유지 중인데 하네스가 바뀜  하네스 쪽 수정을 놓치고 있다. 보안 파일이면 특히 확인한다
# --diff: 상태가 같지 않은 파일마다 프로젝트 → 하네스 diff 를 함께 출력한다.
# 종료 코드: 0 (보안 파일을 유지 중인데 하네스가 바뀌었으면 3. 스크립트에서 경고를 잡을 수 있게)
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib/harness.sh"

TARGET=""; DIFF=0
while [ $# -gt 0 ]; do
  case "$1" in
    --diff) DIFF=1; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    -*) h_die "모르는 옵션: $1" ;;
    *) [ -z "$TARGET" ] || h_die "대상은 하나만 줄 수 있음"; TARGET="$1"; shift ;;
  esac
done
[ -n "$TARGET" ] || h_die "대상 저장소를 주세요" "bash status.sh <대상 저장소> [--diff]"
T="$(h_target_root "$TARGET")"
[ -f "$T/.harness-version" ] || h_die ".harness-version 이 없음: 하네스와 연결되지 않은 프로젝트" "연결: bash upgrade.sh --adopt --stack <이름> $T"
FROM="$(h_read_version_field "$T" version)"; STACK="$(h_read_version_field "$T" stack)"
h_check_stack "$STACK"

echo "== $T"
if [ "$FROM" = "$H_VERSION" ]; then echo "  버전: $FROM (이 하네스와 같음)"
elif h_version_lt "$FROM" "$H_VERSION"; then echo "  버전: $FROM → 하네스 $H_VERSION (새 버전 있음)"
else echo "  버전: $FROM (이 하네스 $H_VERSION 보다 새것. 하네스 저장소를 최신으로 받으세요)"; fi
echo "  스택: $STACK"
b="$(h_read_version_field "$T" build)"
[ -n "$b" ] && echo "  ⚠️  개발판으로 넣음: build=$b (릴리스 태그가 아닌 하네스. 릴리스로 upgrade 하면 사라진다)"
[ "$(h_read_version_field "$T" upgrade)" = off ] && echo "  갱신 잠금: upgrade=off (upgrade.sh 가 거부한다)"

show_diff() { # $1=모드 $2=경로
  [ "$DIFF" = 1 ] || return 0
  local cur="$T/$2" new
  [ -e "$cur" ] || cur=/dev/null
  if [ "$1" = block ]; then
    new="$(mktemp "${TMPDIR:-/tmp}/harness-status.XXXXXX")"
    h_block_extract "$H_ROOT/files/$2" > "$new"
    if [ "$cur" != /dev/null ]; then
      local c; c="$(mktemp "${TMPDIR:-/tmp}/harness-status.XXXXXX")"; h_block_extract "$cur" > "$c"
      diff -u --label "프로젝트/$2 (구간)" --label "하네스/$2 (구간)" "$c" "$new" | sed 's/^/      /' || true
      rm -f "$c"
    else diff -u --label "프로젝트/$2" --label "하네스/$2 (구간)" /dev/null "$new" | sed 's/^/      /' || true; fi
    rm -f "$new"
  else
    diff -u --label "프로젝트/$2" --label "하네스/$2" "$cur" "$(h_src "$STACK" "$2")" | sed 's/^/      /' || true
  fi
}

take=(); local_=(); conflict=(); kept=(); stale=(); broken=(); newf=()
while IFS=$'\t' read -r mode path; do
  case "$mode" in managed|block) ;; *) continue ;; esac
  read -r state _ <<< "$(h_classify "$T" "$STACK" "$mode" "$path")"
  case "$state" in
    take) take+=("$mode:$path") ;; new) newf+=("$mode:$path") ;; local) local_+=("$mode:$path") ;;
    conflict) conflict+=("$mode:$path") ;; kept) kept+=("$mode:$path") ;;
    kept-stale) stale+=("$mode:$path") ;; broken) broken+=("$mode:$path") ;;
  esac
done <<< "$(h_entries "$STACK")"

rc=0
section() { # $1=제목 $2...=모드:경로
  local title="$1"; shift
  [ $# -gt 0 ] || return 0
  echo; echo "  $title ($#)"
  local e p m flag
  for e in "$@"; do
    m="${e%%:*}"; p="${e#*:}"; flag=""; h_is_guarded "$p" && flag="  [보안 파일]"
    echo "    $p$flag"; show_diff "$m" "$p"
  done
}
# bash 3.2 는 빈 배열을 "${a[@]}" 로 펼치면 set -u 에 걸린다
section "하네스가 바뀜 → upgrade 하면 받는다" ${take[@]+"${take[@]}"}
section "프로젝트에 없음 → upgrade 하면 만든다" ${newf[@]+"${newf[@]}"}
section "프로젝트가 고침 → 그대로 둔다 (하네스에 올릴 후보)" ${local_[@]+"${local_[@]}"}
section "둘 다 바뀜 → upgrade 가 멈춘다. --keep 또는 --take 로 정한다" ${conflict[@]+"${conflict[@]}"}
section "유지 중 (--keep)" ${kept[@]+"${kept[@]}"}
section "표시가 깨짐 → upgrade 가 멈춘다" ${broken[@]+"${broken[@]}"}
if [ ${#stale[@]} -gt 0 ]; then
  echo; echo "  유지 중인데 하네스가 바뀜 (${#stale[@]}) → 하네스 쪽 수정을 놓치고 있다"
  for e in "${stale[@]}"; do
    m="${e%%:*}"; p="${e#*:}"
    if h_is_guarded "$p"; then echo "    ⚠️  $p  [보안 파일] ← 보안 수정일 수 있다. 꼭 확인한다"; rc=3
    else echo "    $p"; fi
    show_diff "$m" "$p"
  done
  echo "    → 받으려면 upgrade.sh --take <경로>, 계속 유지하려면 upgrade.sh --keep <경로> (경고가 사라진다)"
fi
total=$(( ${#take[@]} + ${#newf[@]} + ${#local_[@]} + ${#conflict[@]} + ${#kept[@]} + ${#stale[@]} + ${#broken[@]} ))
[ "$total" -eq 0 ] && { echo; h_ok "모든 파일이 하네스와 같음"; }
exit "$rc"
