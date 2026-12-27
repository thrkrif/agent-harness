#!/usr/bin/env bash
# tools/ci-changes.sh 테스트
#   bash tools/tests/ci-changes.sh
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${CI_CHANGES:-$ROOT/tools/ci-changes.sh}"

pass=0; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# 영역 표지를 둔 저장소들 (ci-changes.sh 의 "아직 만들지 않은 영역")
area() { local dir="$T/$1"; shift; mkdir -p "$dir"; local f; for f in "$@"; do mkdir -p "$dir/$(dirname "$f")"; : > "$dir/$f"; done; }
area full backend/build.gradle frontend/package.json
area none
area front_only frontend/package.json frontend/index.html
area back_kts backend/build.gradle.kts
area plain frontend/index.html frontend/app.js backend/README.md
ROOT_FOR="$T/full"
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "  ✗ FAIL: $1"; }
# paths <라벨> <backend 기대> <frontend 기대> <경로...>   (경로 목록을 --stdin 으로 전달, 영역은 $ROOT_FOR)
paths() { local label="$1" b="$2" f="$3"; shift 3; local out
  out="$(printf '%s\n' "$@" | bash "$SCRIPT" --stdin --root "$ROOT_FOR" 2>/dev/null | paste -sd ' ' -)"
  if [ "$out" = "backend=$b frontend=$f" ]; then ok; else bad "$label (기대: backend=$b frontend=$f, 실제: $out)"; fi; }
# run <라벨> <종료 코드 기대> <출력 기대> <인자...>
run() { local label="$1" rc_want="$2" want="$3"; shift 3; local out rc
  out="$(bash "$SCRIPT" "$@" 2>/dev/null | paste -sd ' ' -)"; bash "$SCRIPT" "$@" >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$rc_want" ] && [ "$out" = "$want" ]; then ok; else bad "$label (기대: $rc_want '$want', 실제: $rc '$out')"; fi; }

ALL="backend=true frontend=true"

echo "== ① 경로 규칙"
paths "백엔드만" true false backend/build.gradle backend/src/main/java/A.java
paths "프론트만" false true frontend/src/app/page.tsx
paths "둘 다" true true backend/README.md frontend/package.json
paths "문서만" false false docs/PLAN.md AGENTS.md README.md
paths "도구만" false false tools/docs-check.sh tools/tests/docs-check.sh
paths "변경 없음" false false ""
paths "CI 워크플로가 바뀌면 전부" true true .github/workflows/ci.yml
paths "이 스크립트가 바뀌면 전부" true true tools/ci-changes.sh
paths "PR 템플릿은 CI 가 아님" false false .github/pull_request_template.md
paths "이름이 비슷한 다른 디렉토리" false false backend-notes/x.md frontendish/y.ts docs/backend/z.md
paths "공백이 있는 경로" true false "backend/src/a b.java"

echo "== ② 아직 만들지 않은 영역"
ROOT_FOR="$T/none"
paths "표지가 없으면 CI 가 바뀌어도 둘 다 건너뜀" false false .github/workflows/ci.yml
paths "표지가 없으면 영역을 바꿔도 건너뜀" false false backend/a frontend/b
ROOT_FOR="$T/front_only"
paths "프론트 표지만 있으면 프론트만" false true .github/workflows/ci.yml
ROOT_FOR="$T/back_kts"
paths "build.gradle.kts 도 백엔드 표지" true false .github/workflows/ci.yml
ROOT_FOR="$T/plain"
paths "폴더가 있어도 표지가 없으면 건너뜀 (바닐라 프론트, 빈 백엔드)" false false .github/workflows/ci.yml frontend/app.js
ROOT_FOR="$T/full"
out="$(printf '%s\n' .github/workflows/ci.yml | bash "$SCRIPT" --stdin --root "$T/none" 2>&1 >/dev/null)"
case "$out" in *"backend job 을 건너뜁니다"*"frontend job 을 건너뜁니다"*) ok ;; *) bad "건너뛰면 표준 오류로 알림 (실제: $out)" ;; esac
out="$(printf '%s\n' docs/a.md | bash "$SCRIPT" --stdin --root "$T/none" 2>&1 >/dev/null)"
[ -z "$out" ] && ok || bad "돌릴 일이 없던 영역은 알리지 않음 (실제: $out)"

echo "== ③ 비교 대상"
run "인자가 없으면 전부 실행" 0 "$ALL" --root "$T/full"
run "인자가 없어도 만들지 않은 영역은 건너뜀" 0 "backend=false frontend=false" --root "$T/none"

d="$T/repo"; mkdir -p "$d/tools" "$d/backend" "$d/frontend" "$d/docs"
cp "$SCRIPT" "$d/tools/ci-changes.sh"; SCRIPT="$d/tools/ci-changes.sh"
g() { git -C "$d" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
put() { printf 'x\n' >> "$d/$1"; }
commit() { g add -A; g commit -q -m "$1"; }
put backend/a; put frontend/b; put docs/c; put backend/build.gradle; put frontend/package.json
git -C "$d" init -q -b develop; commit "chore: base"; g checkout -q -b feature/x

put docs/c; commit "docs: only"
run "문서만 바꾼 브랜치" 0 "backend=false frontend=false" --base develop
put frontend/b; commit "feat: front"
run "프론트를 바꾼 브랜치" 0 "backend=false frontend=true" --base develop
g checkout -q develop; put backend/a; commit "feat: develop moved"; g checkout -q feature/x
run "기준 브랜치가 앞서가도 갈라진 뒤의 변경만" 0 "backend=false frontend=true" --base develop
g merge -q develop
run "기준 브랜치를 병합해 온 변경은 내 변경이 아님" 0 "backend=false frontend=true" --base develop
put backend/a; commit "feat: back"
run "둘 다 바꾼 브랜치" 0 "$ALL" --base develop
run "없는 참조면 건너뛰지 않고 전부 실행" 0 "$ALL" --base nope

echo "== ④ 옵션"
run "알 수 없는 옵션" 2 "" --nope
run "--base 에 값이 없음" 2 "" --base
run "--root 에 값이 없음" 2 "" --root

echo
echo "통과 $pass · 실패 $fail"
[ "$fail" = 0 ]
