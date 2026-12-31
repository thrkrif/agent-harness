#!/usr/bin/env bash
# 새 프로젝트에 하네스를 설치한다. 사람이 실행한다(에이전트에게 맡기지 않는다).
#
#   bash install.sh <대상 저장소> [--stack <이름>] [--dev]
#
#   대상: git 저장소의 최상위 디렉터리. 하네스 파일이 하나도 없어야 한다
#         (이미 규칙 파일이 있는 프로젝트는 upgrade.sh --adopt 를 쓴다).
#   스택: none(기본) 또는 stacks/ 아래 이름. 스택은 CI job·검사 도구·설정 템플릿을 더한다.
#   하네스 폴더가 릴리스 태그(v<VERSION>)에 그대로 있어야 한다. --dev 는 이 확인을 건너뛴다(하네스 자체 시험용).
#
# 하는 일: manifest 의 파일을 임시 폴더에 만들고 검증한 뒤 대상에 복사하고, .harness-version 을 남긴다.
# 하지 않는 일: 커밋, 훅 설치(.claude/), GitHub 설정. 마지막에 사람이 할 일을 출력한다.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib/harness.sh"

TARGET=""; STACK=none; DEV=0
while [ $# -gt 0 ]; do
  case "$1" in
    --stack) STACK="${2:-}"; shift 2 ;;
    --stack=*) STACK="${1#--stack=}"; shift ;;
    --dev) DEV=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) h_die "모르는 옵션: $1" ;;
    *) [ -z "$TARGET" ] || h_die "대상은 하나만 줄 수 있음"; TARGET="$1"; shift ;;
  esac
done
[ -n "$TARGET" ] || h_die "대상 저장소를 주세요" "bash install.sh <대상 저장소> [--stack <이름>]"
h_check_stack "$STACK"
T="$(h_target_root "$TARGET")"
h_require_release "$DEV"
[ -e "$T/.harness-version" ] && h_die "이미 하네스가 설치됨: $T/.harness-version" "갱신은 bash upgrade.sh $T"

ENTRIES="$(h_entries "$STACK")"

# 1. 겹치는 파일이 있으면 아무것도 바꾸지 않고 멈춘다
conflicts=()
while IFS=$'\t' read -r mode path; do
  [ "$mode" = removed ] && continue
  if [ -e "$T/$path" ]; then conflicts+=("$path"); fi
done <<< "$ENTRIES"
if [ ${#conflicts[@]} -gt 0 ]; then
  h_die "대상에 이미 있는 파일 ${#conflicts[@]}개: ${conflicts[*]}" \
        "새 프로젝트가 아니라면 규칙 파일에 표시를 넣은 뒤 bash upgrade.sh --adopt --stack $STACK $T"
fi

# 2. 임시 폴더에 만들고 검증한다
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/harness-install.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
while IFS=$'\t' read -r mode path; do
  [ "$mode" = removed ] && continue
  src="$(h_src "$STACK" "$path")"; base="$H_ROOT/files/$path"
  [ -f "$src" ] || h_die "하네스에 파일이 없음: $src"
  mkdir -p "$STAGE/$(dirname "$path")"
  if [ "$mode" = block ]; then
    [ -f "$base" ] || h_die "block 파일의 공통 원본이 없음: files/$path"
    why="$(h_block_check "$base")" || h_die "공통 원본의 표시 오류: files/$path" "$why"
    why="$(h_block_check "$src")"  || h_die "원본의 표시 오류: ${src#"$H_ROOT"/}" "$why"
    h_block_extract "$base" > "$STAGE/.block"
    h_block_replace "$src" "$STAGE/.block" > "$STAGE/$path"
  else
    cp "$src" "$STAGE/$path"
  fi
  if h_is_exec "$path"; then chmod +x "$STAGE/$path"; fi
done <<< "$ENTRIES"
rm -f "$STAGE/.block"

# 3. 대상에 복사
(cd "$STAGE" && find . -type f) | while IFS= read -r f; do
  f="${f#./}"; mkdir -p "$T/$(dirname "$f")"; cp -p "$STAGE/$f" "$T/$f"
done
h_records_fresh "$STACK" > "$STAGE.rec"
h_write_version "$T" "$STACK" "$STAGE.rec"
rm -f "$STAGE.rec"

n="$(printf '%s\n' "$ENTRIES" | grep -vc '^removed' || true)"
echo "== 하네스 $H_VERSION 설치 완료 (스택: $STACK, 파일 ${n}개) → $T"
cat <<EOF

다음은 사람이 한다:
  1. 브랜치: main 에 바로 커밋하지 않는다. 첫 커밋은 develop 에서 (git switch -c develop)
  2. git 훅:      bash tools/setup-git-hooks.sh
  3. 에이전트 훅: bash tools/hooks-ctl.sh install
                  → 만들어진 .claude/ 를 함께 커밋한다 (CI 가 원본·설치본 일치를 검사)
  4. 시작:        에이전트 세션을 열면 docs/PRD.md 가 틀 그대로인 것을 보고 시작 인터뷰를 제안한다
                  → PRD 등의 <프로젝트 이름> 과 빈 칸은 인터뷰로 채운다 (먼저 손으로 채우면 제안이 나오지 않는다)
                  → AGENTS.md 2부(8~11장)는 스택을 정한 뒤(단계 2) 채운다. 순서: docs/guides/workflow.md
  5. GitHub:      CI 를 한 번 돌린 뒤 main 생성(git push origin develop:main)과 Ruleset 적용
                  gh api -X POST repos/<소유자>/<저장소>/rulesets --input $H_ROOT/rulesets/project.json
                  → 하네스 README "서버 규칙 적용", docs/PLAN.md 5장 H-1
EOF
