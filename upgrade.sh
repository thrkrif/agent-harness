#!/usr/bin/env bash
# 하네스가 설치된 프로젝트를 이 저장소의 버전으로 갱신한다. 사람이 실행한다(에이전트에게 맡기지 않는다).
#
#   bash upgrade.sh <대상 저장소>
#   bash upgrade.sh --adopt --stack <이름> <대상 저장소>   .harness-version 이 없는 기존 프로젝트를 처음 연결
#
# 파일별 처리 (manifest 의 모드)
#   managed  하네스 것으로 덮어쓴다      block   표시 구간만 하네스 것으로 바꾼다
#   seed     없을 때만 만든다            removed 지우지 않고 알린다
#
# 안전 장치: 대상의 작업 트리가 깨끗해야 한다(바뀐 내용을 git diff 로 확인하기 위해).
#            모든 파일을 임시 폴더에서 먼저 만들고 검증한 뒤 반영한다. 하나라도 실패하면 아무것도 바꾸지 않는다.
#            보안 파일(lib/harness.sh 의 h_is_guarded)이 바뀌면 diff 를 보여 주고 터미널에서 y 를 받아야 반영한다.
# 하지 않는 일: 커밋, 훅 설치. 훅 원본이 바뀌면 사람이 hooks-ctl.sh install 을 해야 한다(마지막에 안내).
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib/harness.sh"

TARGET=""; STACK=""; ADOPT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --adopt) ADOPT=1; shift ;;
    --stack) STACK="${2:-}"; shift 2 ;;
    --stack=*) STACK="${1#--stack=}"; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    -*) h_die "모르는 옵션: $1" ;;
    *) [ -z "$TARGET" ] || h_die "대상은 하나만 줄 수 있음"; TARGET="$1"; shift ;;
  esac
done
[ -n "$TARGET" ] || h_die "대상 저장소를 주세요" "bash upgrade.sh <대상 저장소>"
T="$(h_target_root "$TARGET")"

# 1. 버전과 스택
if [ -f "$T/.harness-version" ]; then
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

# 3. 임시 폴더에 만들고 검증한다
ENTRIES="$(h_entries "$STACK")"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/harness-upgrade.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
errors=(); removed=(); seeded=()
while IFS=$'\t' read -r mode path; do
  if [ "$mode" = removed ]; then
    [ -e "$T/$path" ] && removed+=("$path"); continue
  fi
  src="$(h_src "$STACK" "$path")"; base="$H_ROOT/files/$path"
  [ -f "$src" ] || { errors+=("하네스에 파일이 없음: $src"); continue; }
  case "$mode" in
    managed)
      mkdir -p "$STAGE/$(dirname "$path")"; cp "$src" "$STAGE/$path" ;;
    seed)
      [ -e "$T/$path" ] && continue
      mkdir -p "$STAGE/$(dirname "$path")"; cp "$src" "$STAGE/$path"; seeded+=("$path") ;;
    block)
      why="$(h_block_check "$base")" || { errors+=("하네스 공통 원본의 표시 오류: files/$path ($why)"); continue; }
      mkdir -p "$STAGE/$(dirname "$path")"
      h_block_extract "$base" > "$STAGE/.block"
      if [ -e "$T/$path" ]; then
        why="$(h_block_check "$T/$path")" || { errors+=("$path: $why. 하네스 구간을 표시 한 쌍으로 감싸 주세요"); continue; }
        h_block_replace "$T/$path" "$STAGE/.block" > "$STAGE/$path"
      else
        h_block_replace "$src" "$STAGE/.block" > "$STAGE/$path"; seeded+=("$path")
      fi ;;
    *) errors+=("manifest 의 모르는 모드: $mode $path") ;;
  esac
  if [ -f "$STAGE/$path" ] && h_is_exec "$path"; then chmod +x "$STAGE/$path"; fi
done <<< "$ENTRIES"
rm -f "$STAGE/.block"
if [ ${#errors[@]} -gt 0 ]; then
  h_die "갱신하지 않음 (문제 ${#errors[@]}개, 아무것도 바꾸지 않았다)" "${errors[@]}"
fi

# 4. 보안 파일이 바뀌면 diff 를 보여 주고 사람의 확인을 받는다.
#    답은 터미널(/dev/tty)에서만 받는다. 터미널이 없는 실행(에이전트·스크립트)은 거부하고, 건너뛰는 옵션은 두지 않는다.
guarded=()
while IFS= read -r f; do
  f="${f#./}"; h_is_guarded "$f" || continue
  if [ ! -e "$T/$f" ] || ! cmp -s "$T/$f" "$STAGE/$f"; then guarded+=("$f"); fi
done < <(cd "$STAGE" && find . -type f | sort)
if [ ${#guarded[@]} -gt 0 ]; then
  echo "== 보안 파일 변경 ${#guarded[@]}개 (가드·git 훅·CI·에이전트 규칙)"
  for f in "${guarded[@]}"; do
    old="$T/$f"; [ -e "$old" ] || old=/dev/null
    diff -u --label "a/$f" --label "b/$f" "$old" "$STAGE/$f" || true
  done
  { : < /dev/tty; } 2>/dev/null || h_die "보안 파일이 바뀌는데 확인할 터미널이 없음 (아무것도 바꾸지 않았다)" \
    "사람이 터미널에서 직접 실행하세요. 에이전트에게 맡기지 않습니다."
  printf '위 보안 파일 변경을 반영할까요? 하네스 저장소의 PR 에서 검토한 변경인지 확인하세요 [y/N] ' > /dev/tty
  ans=""; IFS= read -r ans < /dev/tty || true
  case "$ans" in y|Y|yes|YES) ;; *) h_die "반영하지 않음 (아무것도 바꾸지 않았다)" ;; esac
fi

# 5. 반영
(cd "$STAGE" && find . -type f) | while IFS= read -r f; do
  f="${f#./}"; mkdir -p "$T/$(dirname "$f")"; cp -p "$STAGE/$f" "$T/$f"
done
h_write_version "$T" "$STACK"

echo "== 하네스 $FROM → $H_VERSION (스택: $STACK) → $T"
changed="$(git -C "$T" status --porcelain)"
if [ -z "$(printf '%s\n' "$changed" | grep -v ' \.harness-version$' | grep -v '^$' || true)" ]; then
  h_ok "바뀐 파일 없음 (버전 기록만 갱신)"
else
  printf '%s\n' "$changed" | sed 's/^/  /'
fi
[ ${#seeded[@]} -gt 0 ] && h_note "새로 만든 파일: ${seeded[*]}"
[ ${#removed[@]} -gt 0 ] && h_note "하네스에서 빠진 파일(직접 확인 후 지우세요): ${removed[*]}"

echo
echo "다음은 사람이 한다:"
echo "  1. 바뀐 내용 확인: git -C $T diff   (managed 파일을 프로젝트에서 고쳐 썼다면 여기서 사라진 것이 보인다)"
if printf '%s\n' "$changed" | grep -q 'tools/hooks-src/'; then
  mode_hint=""
  grep -q 'guard-bash-mvp' "$T/.claude/settings.json" 2>/dev/null && mode_hint="HOOKS_MODE=mvp "
  echo "  2. 훅 원본이 바뀜: ${mode_hint}bash tools/hooks-ctl.sh install  → .claude/ 변경도 함께 커밋 (CI 가 원본·설치본 일치를 검사)"
fi
echo "  3. feature 브랜치에서 커밋하고 develop 대상 PR 로 올린다"
