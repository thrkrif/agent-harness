#!/usr/bin/env bash
# 하네스 자체 테스트: 임시 git 저장소에 install·upgrade 를 실제로 실행해 결과를 확인한다.
#   bash tests/run.sh                 (PATH 의 bash)
#   BASH_BIN=/bin/bash bash tests/run.sh   (macOS 기본 bash 3.2 로 스크립트 실행)
set -u
H="$(cd "$(dirname "$0")/.." && pwd)"
. "$H/lib/harness.sh"
BASH_BIN="${BASH_BIN:-bash}"
T0="$(mktemp -d "${TMPDIR:-/tmp}/harness-test.XXXXXX")"
trap 'rm -rf "$T0"' EXIT
pass=0; fail=0
ok()        { pass=$((pass+1)); }
ng()        { fail=$((fail+1)); echo "  ✗ FAIL: $1"; }
check()     { local l="$1"; shift; if "$@" >"$T0/out" 2>&1; then ok; else ng "$l"; sed -n '1,8p' "$T0/out" | sed 's/^/      /'; fi; }
check_not() { local l="$1"; shift; if "$@" >"$T0/out" 2>&1; then ng "$l (성공하면 안 됨)"; else ok; fi; }
newrepo() {
  local d="$T0/$1"; mkdir -p "$d"
  git -C "$d" init -q -b develop 2>/dev/null || { git -C "$d" init -q; git -C "$d" symbolic-ref HEAD refs/heads/develop; }
  git -C "$d" config user.email test@example.com; git -C "$d" config user.name test; git -C "$d" config commit.gpgsign false
  printf '%s' "$d"
}
commit_all() { git -C "$1" add -A && git -C "$1" commit -qm "chore: test" --no-verify; }
inst() { "$BASH_BIN" "$H/install.sh" --dev "$@"; }
upg()  { "$BASH_BIN" "$H/upgrade.sh" --dev "$@" < /dev/null; }
# 보안 파일이 바뀌면 upgrade 는 터미널에서 답을 받는다. 가짜 터미널로 답을 넣는다: upg_tty <답> <인자...>
upg_tty() { local a="$1"; shift; python3 -I "$H/tests/fake_tty.py" "$a" "$BASH_BIN" "$H/upgrade.sh" --dev "$@"; }
same_block() { diff <(h_block_extract "$1") <(h_block_extract "$2"); }
clean_tree() { [ -z "$(git -C "$1" status --porcelain)" ]; }
no_project_names() { ! grep -rqiE 'every-?study|모두의 스터디|everystudy' --exclude-dir=.git "$1"; }
has_line() { grep -qF -- "$2" "$1"; }
hooks_selftest() { # 대상의 훅 원본을 임시로 빌드해 훅 자체 테스트를 돌린다 (hooks-ctl.sh verify 와 같은 일)
  local d; d="$(mktemp -d "$T0/hooks.XXXXXX")"
  cp "$1"/tools/hooks-src/{_lib.sh,guard-bash.sh,guard-files.sh,run-guard.sh} "$d/"
  (cd "$d" && shasum -a 256 _lib.sh guard-bash.sh guard-files.sh run-guard.sh > MANIFEST.sha256)
  HOOKS_DIR="$d" bash "$1/tools/hooks-src/tests/run.sh"
}
yaml_ok() { python3 -c 'import sys,yaml; yaml.safe_load(open(sys.argv[1]))' "$1"; }
HAVE_YAML=0; python3 -c 'import yaml' 2>/dev/null && HAVE_YAML=1

echo "== 0. 하네스 자체 구조"
ruleset_check() { # <ruleset 파일> <워크플로 파일>: 필수 검사 이름이 워크플로의 job 이름과 같고, 건너뛸 계정이 없는가
  python3 - "$1" "$2" <<'PYEOF'
import json, re, sys
r = json.load(open(sys.argv[1], encoding="utf-8"))
names = set(re.findall(r"^    name: *([^#\n]+?) *(?:#.*)?$", open(sys.argv[2], encoding="utf-8").read(), re.M))
checks = [c["context"] for rule in r["rules"] if rule["type"] == "required_status_checks" for c in rule["parameters"]["required_status_checks"]]
types = {rule["type"] for rule in r["rules"]}
assert r["bypass_actors"] == [], "bypass_actors 가 비어 있지 않음"
assert r["conditions"]["ref_name"]["include"] == ["refs/heads/main", "refs/heads/develop"], "대상 브랜치"
assert {"deletion", "non_fast_forward", "pull_request", "required_status_checks"} <= types, "규칙 누락"
assert checks and all(c in names for c in checks), f"필수 검사 {checks} 가 job 이름 {sorted(names)} 에 없음"
PYEOF
}
check "rulesets/project.json: 필수 검사 = 공통 ci.yml 의 job 이름" ruleset_check "$H/rulesets/project.json" "$H/files/.github/workflows/ci.yml"
for s in "$H"/stacks/*/files/.github/workflows/ci.yml; do
  [ -f "$s" ] && check "rulesets/project.json: 필수 검사 = 스택 ci.yml 의 job 이름 (${s#"$H"/stacks/})" ruleset_check "$H/rulesets/project.json" "$s"
done
check "rulesets/harness.json: 필수 검사 = test.yml 의 job 이름" ruleset_check "$H/rulesets/harness.json" "$H/.github/workflows/test.yml"
check "manifest 의 모든 파일이 있음 (공통)" bash -c '. "$1/lib/harness.sh"; h_entries none | while IFS=$'"'"'\t'"'"' read -r m p; do [ "$m" = removed ] || [ -f "$1/files/$p" ] || { echo "없음: $p"; exit 1; }; done' _ "$H"
for s in "$H"/stacks/*/; do
  s="$(basename "$s")"
  check "manifest 의 모든 파일이 있음 ($s)" bash -c '. "$1/lib/harness.sh"; h_read_manifest "$1/stacks/$2/manifest" | while IFS=$'"'"'\t'"'"' read -r m p; do [ "$m" = removed ] || [ -f "$1/stacks/$2/files/$p" ] || { echo "없음: $p"; exit 1; }; done' _ "$H" "$s"
done
check "공통 파일에 프로젝트 이름이 없음" no_project_names "$H/files"
check "표시 검사: 설명 문장 속 표시 문자열은 표시가 아님" bash -c '. "$1/lib/harness.sh"; printf "설명 \`<!-- harness:begin -->\` 문장\n<!-- harness:begin -->\nX\n<!-- harness:end -->\n" > "$2/m.md"; h_block_check "$2/m.md" && [ "$(h_block_extract "$2/m.md" | wc -l | tr -d " ")" = 3 ]' _ "$H" "$T0"
check "표시 검사: 들여쓴 YAML 표시 인정" bash -c '. "$1/lib/harness.sh"; printf "jobs:\n  # harness:begin\n  a: 1\n  # harness:end\n" > "$2/m.yml"; h_block_check "$2/m.yml"' _ "$H" "$T0"
check_not "표시 검사: end 없음은 오류" bash -c '. "$1/lib/harness.sh"; printf "# harness:begin\nX\n" > "$2/m2"; h_block_check "$2/m2"' _ "$H" "$T0"

echo "== 1. 설치 (스택 없음)"
A="$(newrepo none)"
check "install 성공" inst "$A"
while IFS=$'\t' read -r m p; do [ "$m" = removed ] && continue; check "설치됨: $p" test -f "$A/$p"; done <<< "$(h_entries none)"
check ".harness-version 버전" has_line "$A/.harness-version" "version=$H_VERSION"
check ".harness-version 스택" has_line "$A/.harness-version" "stack=none"
check "실행 권한: .sh" test -x "$A/tools/docs-check.sh"
check "실행 권한: .githooks" test -x "$A/.githooks/pre-commit"
for f in AGENTS.md .gitignore .github/workflows/ci.yml docs/README.md docs/PLAN.md; do check "구간이 공통과 같음: $f" same_block "$H/files/$f" "$A/$f"; done
check "설치본에 프로젝트 이름 없음" no_project_names "$A"
check "docs-check 통과" bash "$A/tools/docs-check.sh"
check "시작 감지: 설치본 PRD 제목에 자리표시가 있음" has_line "$A/docs/PRD.md" "# PRD — <프로젝트 이름>"
check "시작 감지: AGENTS.md 규칙이 같은 자리표시를 가리킴" has_line "$A/AGENTS.md" "\`docs/PRD.md\` 제목에 \`<프로젝트 이름>\` 이 남아 있으면"
check "docs-check 자체 테스트" bash "$A/tools/tests/docs-check.sh"
check "git-policy 테스트" bash "$A/tools/tests/git-policy.sh"
check "훅 자체 테스트" hooks_selftest "$A"
check "ci-pass 는 공통 job 만 기다림" has_line "$A/.github/workflows/ci.yml" "needs: [policy, secrets, docs, hooks]"
[ "$HAVE_YAML" = 1 ] && check "ci.yml 이 YAML 로 읽힘" yaml_ok "$A/.github/workflows/ci.yml"
check_not "두 번 설치는 거부" inst "$A"

echo "== 2. 설치 (spring-next)"
B="$(newrepo spring)"
check "install 성공" inst "$B" --stack spring-next
while IFS=$'\t' read -r m p; do [ "$m" = removed ] && continue; check "설치됨: $p" test -f "$B/$p"; done <<< "$(h_entries spring-next)"
check ".harness-version 스택" has_line "$B/.harness-version" "stack=spring-next"
check "ci.yml 구간은 공통 것" same_block "$H/files/.github/workflows/ci.yml" "$B/.github/workflows/ci.yml"
check ".gitignore 구간은 공통 것" same_block "$H/files/.gitignore" "$B/.gitignore"
check "ci.yml 에 스택 job" has_line "$B/.github/workflows/ci.yml" "needs: [policy, secrets, docs, hooks, migrations, changes, backend, frontend]"
check ".gitignore 에 스택 항목" has_line "$B/.gitignore" "application-secret*.yml"
check "설정 템플릿에 스택 허용" has_line "$B/tools/hooks-src/settings.template.json" "~/.gradle"
check "flyway-check 자체 테스트" bash "$B/tools/tests/flyway-check.sh"
check "ci-changes 자체 테스트" bash "$B/tools/tests/ci-changes.sh"
check "docs-check 통과" bash "$B/tools/docs-check.sh"
check "훅 자체 테스트 (스택 템플릿)" hooks_selftest "$B"
[ "$HAVE_YAML" = 1 ] && check "ci.yml 이 YAML 로 읽힘" yaml_ok "$B/.github/workflows/ci.yml"
check_not "없는 스택은 거부" inst "$(newrepo nostack)" --stack nope

echo "== 3. 겹치는 파일이 있으면 아무것도 바꾸지 않음"
C="$(newrepo conflict)"; echo "x" > "$C/AGENTS.md"
check_not "install 거부" inst "$C"
check "아무것도 만들지 않음" bash -c '[ ! -e "$1/.harness-version" ] && [ ! -e "$1/tools" ] && [ "$(cat "$1/AGENTS.md")" = x ]' _ "$C"
check_not "하위 디렉터리를 대상으로 주면 거부" inst "$A/docs"

# 하네스 변경을 흉내 내려고 하네스 사본(HX)을 만들어 고친다
HX="$T0/hx"; mkdir -p "$HX"; (cd "$H" && tar --exclude=.git -cf - .) | (cd "$HX" && tar -xf -)
hx_bump() { perl -pi -e 's/^(\d+)\.(\d+)\.(\d+)$/"$1.$2.".($3+1)/e' "$HX/VERSION"; }
upx()     { "$BASH_BIN" "$HX/upgrade.sh" --dev "$@" < /dev/null; }
upx_tty() { local a="$1"; shift; python3 -I "$H/tests/fake_tty.py" "$a" "$BASH_BIN" "$HX/upgrade.sh" --dev "$@"; }
stx()     { "$BASH_BIN" "$HX/status.sh" "$@"; }
out_has() { local pat="$1"; shift; "$@" > "$T0/o2" 2>&1 || true; grep -qF -- "$pat" "$T0/o2"; }
rc_is()   { local want="$1"; shift; "$@" >/dev/null 2>&1; [ $? -eq "$want" ]; }
not_has() { ! grep -qE -- "$2" "$1"; }
in_section() { # <제목 일부> <경로> <status 인자...>: status 출력의 그 절에 경로가 있는가
  local title="$1" p="$2"; shift 2
  "$BASH_BIN" "$HX/status.sh" "$@" 2>&1 | awk -v t="$title" -v p="$p" 'index($0, t) { on = 1; next } /^  [^ ]/ { on = 0 } on && index($0, p) { f = 1 } END { exit !f }'
}

echo "== 4. 갱신: 하네스만 바뀐 파일은 받고, 프로젝트가 고친 파일은 둔다"
commit_all "$A"
check "설치 때 파일 기록을 남김" grep -qE '^file [0-9a-f]{64} tools/docs-check.sh$' "$A/.harness-version"
check "status: 처음에는 모두 같음" out_has "모든 파일이 하네스와 같음" stx "$A"
printf '\nPROJECT-ONLY-LINE\n' >> "$A/AGENTS.md"
echo "# project edit" >> "$A/.github/pull_request_template.md"
echo "PRD-EDIT" >> "$A/docs/PRD.md"
git -C "$A" rm -q docs/API.md
commit_all "$A"
echo "# harness edit" >> "$HX/files/tools/docs-check.sh"
perl -pi -e 's/^## 1\. 기본 원칙$/## 1. 기본 원칙 (개정)/' "$HX/files/AGENTS.md"
hx_bump
check "status: 새 버전 있음" out_has "새 버전 있음" stx "$A"
check "status: 하네스가 바뀐 파일" in_section "하네스가 바뀜" "tools/docs-check.sh" "$A"
check "status: 프로젝트가 고친 파일(올릴 후보)" in_section "프로젝트가 고침" "pull_request_template.md" "$A"
check "status --diff 는 차이를 보여 줌" out_has "+# harness edit" stx "$A" --diff
check "status 는 아무것도 바꾸지 않음" clean_tree "$A"
check_not "보안 파일(AGENTS.md)이 바뀌는데 터미널이 없으면 거부" upx "$A"
check "터미널 없이 거부하면 아무것도 바꾸지 않음" clean_tree "$A"
check_not "확인에 N 이면 거부" upx_tty n "$A"
check "N 이면 아무것도 바꾸지 않음" clean_tree "$A"
check "확인 전에 diff 를 보여 줌" out_has "+## 1. 기본 원칙 (개정)" upx_tty n "$A"
check "upgrade 성공 (확인에 y)" upx_tty y "$A"
check "구간은 하네스 새 것" same_block "$HX/files/AGENTS.md" "$A/AGENTS.md"
check "구간 밖 프로젝트 내용 보존" has_line "$A/AGENTS.md" "PROJECT-ONLY-LINE"
check "하네스만 바뀐 managed 파일은 받음" cmp "$HX/files/tools/docs-check.sh" "$A/tools/docs-check.sh"
check "프로젝트가 고친 파일은 그대로 둠" has_line "$A/.github/pull_request_template.md" "# project edit"
check "seed 파일은 보존" has_line "$A/docs/PRD.md" "PRD-EDIT"
check "없어진 seed 파일은 다시 만듦" test -f "$A/docs/API.md"
check "버전 갱신" has_line "$A/.harness-version" "version=$(cat "$HX/VERSION")"
commit_all "$A"
check "두 번째 upgrade 성공" upx "$A"
check "두 번째 upgrade 는 바꾸는 것이 없음" clean_tree "$A"
check "고친 파일은 계속 '프로젝트가 고침'으로 보임" in_section "프로젝트가 고침" "pull_request_template.md" "$A"

echo "== 5. 둘 다 바뀐 파일: 멈추고 --keep / --take 로 정한다"
echo "# project edit" >> "$A/tools/docs-check.sh"; commit_all "$A"
echo "# harness edit 2" >> "$HX/files/tools/docs-check.sh"; hx_bump
check_not "둘 다 바뀌면 멈춤" upx "$A"
check "멈추면 아무것도 바꾸지 않음" clean_tree "$A"
check "멈출 때 --keep/--take 를 안내" out_has "--keep <경로>" upx "$A"
check "status: 둘 다 바뀜" in_section "둘 다 바뀜" "tools/docs-check.sh" "$A"
check_not "관리하지 않는 경로는 거부" upx "$A" --keep README.md
check_not "--keep 과 --take 를 함께 주면 거부" upx "$A" --keep tools/docs-check.sh --take tools/docs-check.sh
check "--keep 하면 갱신" upx "$A" --keep tools/docs-check.sh
check "--keep 한 파일은 프로젝트 것" bash -c '[ "$(tail -n1 "$1/tools/docs-check.sh")" = "# project edit" ]' _ "$A"
check "keep 기록" grep -qE '^keep [0-9a-f]{64} tools/docs-check.sh$' "$A/.harness-version"
commit_all "$A"
echo "# harness edit 3" >> "$HX/files/tools/docs-check.sh"; hx_bump
check "유지 중인 파일은 묻지 않고 건너뜀" upx "$A"
check "건너뛴 파일은 프로젝트 것 그대로" bash -c '[ "$(tail -n1 "$1/tools/docs-check.sh")" = "# project edit" ]' _ "$A"
commit_all "$A"
check "status: 유지 중인데 하네스가 바뀜" in_section "유지 중인데 하네스가 바뀜" "tools/docs-check.sh" "$A"
check "보안 파일이 아니면 status 종료 코드 0" rc_is 0 stx "$A"
check "다시 --keep 하면 경고가 사라짐" upx "$A" --keep tools/docs-check.sh
check_not "경고 사라짐" in_section "유지 중인데 하네스가 바뀜" "tools/docs-check.sh" "$A"
commit_all "$A"
echo "# harness edit 4" >> "$HX/files/tools/docs-check.sh"; hx_bump
check "--take 하면 하네스 것을 받음" upx "$A" --take tools/docs-check.sh
check "받은 파일은 하네스 것" cmp "$HX/files/tools/docs-check.sh" "$A/tools/docs-check.sh"
check "--take 하면 keep 기록이 사라짐" not_has "$A/.harness-version" '^keep .* tools/docs-check.sh$'
commit_all "$A"

echo "== 5-1. 보안 파일을 유지 중인데 하네스가 바뀌면 눈에 띄게 경고"
echo "# project guard edit" >> "$A/tools/git-policy.sh"; commit_all "$A"
echo "# harness guard edit" >> "$HX/files/tools/git-policy.sh"; hx_bump
check "보안 파일 --keep" upx "$A" --keep tools/git-policy.sh
commit_all "$A"
echo "# harness guard edit 2" >> "$HX/files/tools/git-policy.sh"; hx_bump
check "status: 보안 파일 경고 표시" out_has "[보안 파일] ← 보안 수정일 수 있다" stx "$A"
check "status: 종료 코드 3" rc_is 3 stx "$A"
check "upgrade 도 경고" out_has "[보안 파일] 유지 중인데 하네스가 바뀜: tools/git-policy.sh" upx "$A"
commit_all "$A" >/dev/null 2>&1 || true

echo "== 5-2. 갱신 결과로 훅 테스트가 실패하면 아무것도 바꾸지 않음"
cp "$HX/files/tools/hooks-src/_lib.sh" "$T0/lib.bak"
echo 'deny() { exit 0; }   # 약해진 가드 흉내' >> "$HX/files/tools/hooks-src/_lib.sh"; hx_bump
check "약해진 가드는 반영 전 훅 테스트에서 막힘" out_has "훅 테스트가 실패함" upx_tty y "$A"
check "막히면 아무것도 바꾸지 않음" clean_tree "$A"
cp "$T0/lib.bak" "$HX/files/tools/hooks-src/_lib.sh"; hx_bump

echo "== 6. 갱신을 거부해야 하는 경우"
echo "tmp" > "$A/untracked.txt"
check_not "작업 트리가 깨끗하지 않으면 거부" upx "$A"
rm -f "$A/untracked.txt"
cp "$A/docs/PLAN.md" "$T0/plan.bak"
perl -ni -e 'print unless /^<!-- harness:end -->$/' "$A/docs/PLAN.md"
commit_all "$A"
check_not "표시가 깨지면 거부" upx "$A"
check "거부했을 때 아무것도 바꾸지 않음" clean_tree "$A"
cp "$T0/plan.bak" "$A/docs/PLAN.md"; commit_all "$A"
check_not "스택 변경은 거부" upx --stack spring-next "$A"
check_not "이미 연결된 프로젝트에 --adopt 는 거부" upx --adopt --stack none "$A"
echo "upgrade=off" >> "$A/.harness-version"; commit_all "$A"
check_not "upgrade=off 면 거부" upx "$A"
check "status 는 잠금을 보여 줌" out_has "갱신 잠금" stx "$A"
perl -ni -e 'print unless /^upgrade=off$/' "$A/.harness-version"; commit_all "$A"
perl -pi -e "s/^version=.*/version=9.9.9/" "$A/.harness-version"; commit_all "$A"
check_not "하네스가 더 오래되면 거부" upx "$A"

echo "== 7. 기존 프로젝트 연결 (--adopt)"
D="$(newrepo adopt)"
inst "$D" --stack spring-next >/dev/null 2>&1; rm -f "$D/.harness-version"
perl -pi -e 's/^## 1\. 기본 원칙$/## 1. 옛 원칙/' "$D/AGENTS.md"
commit_all "$D"
check_not ".harness-version 없이 그냥 upgrade 는 거부" upg "$D"
check_not "--adopt 에 --stack 이 없으면 거부" upg --adopt "$D"
check_not "--adopt: 하네스와 다른 파일은 기록이 없어 둘 다 바뀜으로 멈춤" upg --adopt --stack spring-next "$D"
check "멈추면 아무것도 바꾸지 않음" clean_tree "$D"
check "--adopt --take 성공 (확인에 y)" upg_tty y --adopt --stack spring-next --take AGENTS.md "$D"
check "연결 후 .harness-version" has_line "$D/.harness-version" "stack=spring-next"
check "연결 후 구간 갱신" same_block "$H/files/AGENTS.md" "$D/AGENTS.md"
check "연결 후 파일 기록" grep -qE '^file [0-9a-f]{64} AGENTS.md$' "$D/.harness-version"
commit_all "$D"
check "연결 직후 status 는 모두 같음" out_has "모든 파일이 하네스와 같음" "$BASH_BIN" "$H/status.sh" "$D"

echo "== 8. 릴리스 태그 확인 (--dev 가 아니면 하네스 폴더가 v<VERSION> 태그에 그대로 있어야 함)"
# 하네스 사본을 git 저장소로 만들어 태그 상황을 흉내 낸다
HR="$T0/hr"; mkdir -p "$HR"; (cd "$H" && tar --exclude=.git -cf - .) | (cd "$HR" && tar -xf -)
git -C "$HR" init -q; git -C "$HR" config user.email test@example.com; git -C "$HR" config user.name test; git -C "$HR" config commit.gpgsign false
git -C "$HR" add -A; git -C "$HR" commit -qm "chore: release" --no-verify
RV="v$(cat "$HR/VERSION")"
ir() { "$BASH_BIN" "$HR/install.sh" "$@"; }
ur() { "$BASH_BIN" "$HR/upgrade.sh" "$@" < /dev/null; }
R1="$(newrepo rel1)"
check_not "태그가 없으면 install 거부" ir "$R1"
check "거부 메시지에 옮기는 방법" out_has "릴리스 태그 $RV 에 있지 않음" ir "$R1"
check "거부하면 아무것도 만들지 않음" bash -c '[ ! -e "$1/.harness-version" ]' _ "$R1"
git -C "$HR" tag -a "$RV" -m "${RV#v}"
echo x > "$HR/stray.txt"
check_not "태그에 있어도 작업 트리가 더러우면 거부" ir "$R1"
rm "$HR/stray.txt"
check "태그에 그대로 있으면 install 성공" ir "$R1"
check "릴리스로 넣으면 build 줄이 없음" not_has "$R1/.harness-version" '^build='
commit_all "$R1"
check "릴리스로 upgrade 성공" ur "$R1"
check_not "git 저장소가 아닌 하네스는 거부" "$BASH_BIN" "$HX/install.sh" "$(newrepo rel2)"
R3="$(newrepo rel3)"
git -C "$HR" commit -q --allow-empty -m "chore: 태그 뒤 커밋" --no-verify
check "--dev 면 태그 없이도 install" ir --dev "$R3"
git -C "$HR" switch -q --detach "$RV"
check "--dev 로 넣으면 build=dev 기록" grep -qE '^build=dev ' "$R3/.harness-version"
commit_all "$R3"
check "status 가 개발판을 알림" out_has "개발판으로 넣음" "$BASH_BIN" "$HR/status.sh" "$R3"
check "릴리스로 upgrade 하면 build 줄이 사라짐" ur "$R3"
check "build 줄 없음" not_has "$R3/.harness-version" '^build='
git -C "$HR" tag v99.0.0 HEAD@{1}
check "더 새 릴리스가 있으면 알림" out_has "더 새 릴리스가 있음: v99.0.0" ir "$(newrepo rel4)"

echo "== 9. 한 줄 갱신 (update.sh): 최신 태그로 옮기기 → 브랜치 → upgrade → 커밋 → push"
HU="$T0/hu"; mkdir -p "$HU"; (cd "$H" && tar --exclude=.git -cf - .) | (cd "$HU" && tar -xf -)
git -C "$HU" init -q; git -C "$HU" config user.email test@example.com; git -C "$HU" config user.name test; git -C "$HU" config commit.gpgsign false
git -C "$HU" add -A; git -C "$HU" commit -qm "chore: release" --no-verify
V0="$(cat "$HU/VERSION")"; git -C "$HU" tag -a "v$V0" -m "$V0"
urel() { # <버전> <바꿀 파일>: 그 파일 끝에 줄을 더하고 VERSION·CHANGELOG 를 올려 릴리스 태그를 단다
  echo "$1" > "$HU/VERSION"; echo "<!-- $1 -->" >> "$HU/files/$2"
  printf '# CHANGELOG\n\n## %s\n\n- 시험용 변경 %s\n\n' "$1" "$1" > "$HU/CHANGELOG.md"
  git -C "$HU" add -A; git -C "$HU" commit -qm "chore: $1" --no-verify; git -C "$HU" tag -a "v$1" -m "$1"
}
U1="$(newrepo upd1)"; UO="$T0/upd1-origin.git"; git init -q --bare "$UO"
"$BASH_BIN" "$HU/install.sh" "$U1" > /dev/null 2>&1; commit_all "$U1"
git -C "$U1" remote add origin "$UO"; git -C "$U1" push -q origin develop
urel 9.0.1 docs/guides/workflow.md
git -C "$HU" switch -q --detach "v$V0"   # 하네스 폴더는 옛 릴리스에 있다
upd() { "$BASH_BIN" "$HU/update.sh" "$@" < /dev/null; }
check "update: 최신 릴리스로 갱신 성공" upd "$U1" --no-pr
check "하네스 폴더가 최신 태그로 옮겨짐" bash -c '[ "$(git -C "$1" describe --tags --exact-match)" = v9.0.1 ]' _ "$HU"
check "대상이 feature/harness-9.0.1 브랜치에 있음" bash -c '[ "$(git -C "$1" symbolic-ref --short HEAD)" = feature/harness-9.0.1 ]' _ "$U1"
check "기록이 9.0.1" grep -qx 'version=9.0.1' "$U1/.harness-version"
check "받은 파일이 커밋됨 (작업 트리 깨끗)" clean_tree "$U1"
check "커밋 본문에 Docs-Unchanged (CI covers 검사)" bash -c 'git -C "$1" log -1 --format=%B | grep -q "^Docs-Unchanged: "' _ "$U1"
check "origin 에 브랜치가 올라감" git -C "$UO" rev-parse -q --verify refs/heads/feature/harness-9.0.1
check "다시 실행하면 할 일 없음" out_has "이미 하네스 9.0.1 임" upd "$U1" --no-pr
# 프로젝트와 하네스가 같은 파일을 고치면 멈추고, 빈 브랜치를 지워 develop 으로 돌아간다
git -C "$U1" switch -q develop; git -C "$U1" merge -q --no-edit feature/harness-9.0.1
echo "<!-- project -->" >> "$U1/docs/guides/workflow.md"; commit_all "$U1"; git -C "$U1" push -q origin develop
git -C "$HU" switch -q develop 2>/dev/null || git -C "$HU" switch -q -c develop
urel 9.0.2 docs/guides/workflow.md
check_not "update: 둘 다 바뀐 파일이 있으면 멈춤" upd "$U1" --no-pr
check "멈추면 develop 으로 돌아감" bash -c '[ "$(git -C "$1" symbolic-ref --short HEAD)" = develop ]' _ "$U1"
check "멈추면 빈 브랜치를 지움" bash -c '! git -C "$1" rev-parse -q --verify refs/heads/feature/harness-9.0.2' _ "$U1"
check "--take 로 다시 실행하면 성공" upd "$U1" --no-pr --take docs/guides/workflow.md
check "기록이 9.0.2" grep -qx 'version=9.0.2' "$U1/.harness-version"
git -C "$U1" switch -q develop
echo x > "$HU/stray.txt"
check_not "하네스 폴더가 더러우면 거부" upd "$U1" --no-pr
check "거부 메시지" out_has "커밋하지 않은 변경이 있어 릴리스로 옮길 수 없음" upd "$U1" --no-pr
rm "$HU/stray.txt"
check "설치 안 된 프로젝트는 거부" out_has ".harness-version 이 없음" upd "$(newrepo upd2)" --no-pr

echo "== 결과: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
