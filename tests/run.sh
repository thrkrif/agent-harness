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
inst() { "$BASH_BIN" "$H/install.sh" "$@"; }
upg()  { "$BASH_BIN" "$H/upgrade.sh" "$@" < /dev/null; }
# 보안 파일이 바뀌면 upgrade 는 터미널에서 답을 받는다. 가짜 터미널로 답을 넣는다: upg_tty <답> <인자...>
upg_tty() { local a="$1"; shift; python3 -I "$H/tests/fake_tty.py" "$a" "$BASH_BIN" "$H/upgrade.sh" "$@"; }
same_block() { diff <(h_block_extract "$1") <(h_block_extract "$2"); }
clean_tree() { [ -z "$(git -C "$1" status --porcelain)" ]; }
no_project_names() { ! grep -rqiE 'every-?study|모두의 스터디|everystudy' --exclude-dir=.git "$1"; }
has_line() { grep -qF -- "$2" "$1"; }
hooks_selftest() { # 대상의 훅 원본을 임시로 빌드해 훅 자체 테스트를 돌린다 (hooks-ctl.sh verify 와 같은 일)
  local d; d="$(mktemp -d "$T0/hooks.XXXXXX")"
  cp "$1"/tools/hooks-src/{_lib.sh,guard-bash.sh,guard-bash-mvp.sh,guard-files.sh,run-guard.sh} "$d/"
  (cd "$d" && shasum -a 256 _lib.sh guard-bash.sh guard-bash-mvp.sh guard-files.sh run-guard.sh > MANIFEST.sha256)
  HOOKS_DIR="$d" bash "$1/tools/hooks-src/tests/run.sh"
}
yaml_ok() { python3 -c 'import sys,yaml; yaml.safe_load(open(sys.argv[1]))' "$1"; }
HAVE_YAML=0; python3 -c 'import yaml' 2>/dev/null && HAVE_YAML=1

echo "== 0. 하네스 자체 구조"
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

echo "== 4. 갱신"
commit_all "$A"
printf '\nPROJECT-ONLY-LINE\n' >> "$A/AGENTS.md"
perl -pi -e 's/^## 1\. 기본 원칙$/## 1. 옛 원칙/' "$A/AGENTS.md"
echo "# local edit" >> "$A/tools/docs-check.sh"
echo "PRD-EDIT" >> "$A/docs/PRD.md"
git -C "$A" rm -q docs/API.md
perl -pi -e "s/^version=.*/version=0.0.1/" "$A/.harness-version"
commit_all "$A"
check_not "보안 파일(AGENTS.md)이 바뀌는데 터미널이 없으면 거부" upg "$A"
check "터미널 없이 거부하면 아무것도 바꾸지 않음" clean_tree "$A"
check_not "확인에 N 이면 거부" upg_tty n "$A"
check "N 이면 아무것도 바꾸지 않음" clean_tree "$A"
check "확인 전에 diff 를 보여 줌" bash -c 'upg_out="$(python3 -I "$1/tests/fake_tty.py" n "$2" "$1/upgrade.sh" "$3" 2>&1)"; printf "%s" "$upg_out" | grep -q "^+## 1. 기본 원칙"' _ "$H" "$BASH_BIN" "$A"
check "upgrade 성공 (확인에 y)" upg_tty y "$A"
check "구간이 공통 것으로 돌아옴" same_block "$H/files/AGENTS.md" "$A/AGENTS.md"
check "구간 밖 프로젝트 내용 보존" has_line "$A/AGENTS.md" "PROJECT-ONLY-LINE"
check "managed 파일은 덮어씀" cmp "$H/files/tools/docs-check.sh" "$A/tools/docs-check.sh"
check "seed 파일은 보존" has_line "$A/docs/PRD.md" "PRD-EDIT"
check "없어진 seed 파일은 다시 만듦" test -f "$A/docs/API.md"
check "버전 갱신" has_line "$A/.harness-version" "version=$H_VERSION"
commit_all "$A"
check "두 번째 upgrade 성공" upg "$A"
check "두 번째 upgrade 는 바꾸는 것이 없음" clean_tree "$A"

echo "# local edit" >> "$A/tools/docs-check.sh"; commit_all "$A"
check "보안 파일이 아닌 변경만 있으면 확인 없이 갱신" upg "$A"
commit_all "$A"

echo "== 5. 갱신을 거부해야 하는 경우"
echo "tmp" > "$A/untracked.txt"
check_not "작업 트리가 깨끗하지 않으면 거부" upg "$A"
rm -f "$A/untracked.txt"
echo "# keep" >> "$A/tools/docs-check.sh"
perl -ni -e 'print unless /^<!-- harness:end -->$/' "$A/docs/PLAN.md"
commit_all "$A"
check_not "표시가 깨지면 거부" upg "$A"
check "거부했을 때 아무것도 바꾸지 않음" bash -c 'tail -n1 "$1/tools/docs-check.sh" | grep -q "# keep" && [ -z "$(git -C "$1" status --porcelain)" ]' _ "$A"
git -C "$A" checkout -q HEAD~1 -- docs/PLAN.md tools/docs-check.sh && commit_all "$A"
check_not "스택 변경은 거부" upg --stack spring-next "$A"
check_not "이미 연결된 프로젝트에 --adopt 는 거부" upg --adopt --stack none "$A"
perl -pi -e "s/^version=.*/version=9.9.9/" "$A/.harness-version"; commit_all "$A"
check_not "하네스가 더 오래되면 거부" upg "$A"

echo "== 6. 기존 프로젝트 연결 (--adopt)"
D="$(newrepo adopt)"
inst "$D" --stack spring-next >/dev/null 2>&1; rm -f "$D/.harness-version"
perl -pi -e 's/^## 1\. 기본 원칙$/## 1. 옛 원칙/' "$D/AGENTS.md"
commit_all "$D"
check_not ".harness-version 없이 그냥 upgrade 는 거부" upg "$D"
check_not "--adopt 에 --stack 이 없으면 거부" upg --adopt "$D"
check_not "--adopt 도 보안 파일이 바뀌면 터미널 확인 필요" upg --adopt --stack spring-next "$D"
check "--adopt 성공 (확인에 y)" upg_tty y --adopt --stack spring-next "$D"
check "연결 후 .harness-version" has_line "$D/.harness-version" "stack=spring-next"
check "연결 후 구간 갱신" same_block "$H/files/AGENTS.md" "$D/AGENTS.md"

echo "== 결과: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
