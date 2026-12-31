#!/usr/bin/env bash
# install.sh · upgrade.sh 가 함께 쓰는 함수. 직접 실행하지 않는다.

H_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
H_VERSION="$(tr -d '[:space:]' < "$H_ROOT/VERSION")"
H_SOURCE="https://github.com/thrkrif/agent-harness"

h_die()  { printf '✖ %s\n' "$1" >&2; shift; for l in "$@"; do printf '  → %s\n' "$l" >&2; done; exit 1; }
h_ok()   { printf '  ✅ %s\n' "$*"; }
h_note() { printf '  ↳ %s\n' "$*"; }

# 오래 걸리는 명령을 돌린다. 출력은 로그 파일로 보내고 명령의 종료 코드를 돌려준다.
# 터미널(stderr)이면 끝날 때까지 도는 표시와 지난 시간을 보여 준다. 터미널이 아니면(CI·에이전트) 아무것도 찍지 않는다.
#   h_run <설명> <로그 파일> <명령...>
h_run() {
  local label="$1" log="$2"; shift 2
  if [ ! -t 2 ]; then "$@" > "$log" 2>&1; return; fi
  local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) i=0 start=$SECONDS rc=0 pid
  "$@" > "$log" 2>&1 & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r  %s %s  %ds' "${frames[i % 10]}" "$label" $((SECONDS - start)) >&2
    i=$((i + 1)); sleep 0.1
  done
  wait "$pid" || rc=$?
  printf '\r\033[K' >&2
  return "$rc"
}

# 스택 이름 확인. none 은 스택 없음.
h_check_stack() {
  [ "$1" = none ] && return 0
  [ -f "$H_ROOT/stacks/$1/manifest" ] || h_die "없는 스택: $1" "있는 스택: none $(ls "$H_ROOT/stacks" | tr '\n' ' ')"
}

# manifest 한 개를 "모드<TAB>경로" 로 출력 (주석·빈 줄 제외)
h_read_manifest() {
  awk '{ sub(/#.*/, ""); if (NF == 2) printf "%s\t%s\n", $1, $2; else if (NF) { print "manifest 형식 오류: " $0 > "/dev/stderr"; exit 1 } }' "$1"
}

# 공통 + 스택 목록을 합쳐 "모드<TAB>경로" 로 출력. 같은 경로는 스택 줄이 이긴다. 순서는 공통 목록 순서 뒤에 스택에만 있는 경로.
h_entries() { # $1=스택
  local stack_list=/dev/null
  [ "$1" != none ] && stack_list="$H_ROOT/stacks/$1/manifest"
  { h_read_manifest "$H_ROOT/manifest" | sed 's/^/B\t/'
    if [ "$1" != none ]; then h_read_manifest "$stack_list" | sed 's/^/S\t/'; fi
  } | awk -F'\t' '
    { if (!($3 in mode)) order[++n] = $3; if ($1 == "S" || !($3 in mode)) mode[$3] = $2 }
    END { for (i = 1; i <= n; i++) printf "%s\t%s\n", mode[order[i]], order[i] }'
}

# 파일의 원본 경로: 스택에 있으면 스택 것, 아니면 공통 것
h_src() { # $1=스택 $2=경로
  if [ "$1" != none ] && [ -f "$H_ROOT/stacks/$1/files/$2" ]; then printf '%s' "$H_ROOT/stacks/$1/files/$2"
  else printf '%s' "$H_ROOT/files/$2"; fi
}

# 표시 검사용 awk 함수. 줄 전체(앞뒤 공백 제외)가 표시일 때만 인정한다.
# 설명 문장 안에 표시 문자열이 들어 있는 줄은 표시가 아니다.
H_AWK_MARK='function mark(s,  t) { t = s; gsub(/^[ \t]+|[ \t\r]+$/, "", t)
  if (t == "<!-- harness:begin -->" || t == "# harness:begin") return 1
  if (t == "<!-- harness:end -->"   || t == "# harness:end")   return 2
  return 0 }'

# 표시가 정확히 한 쌍이고 순서가 맞으면 0. 아니면 사유를 출력하고 1.
h_block_check() { # $1=파일
  awk "$H_AWK_MARK"'
    { m = mark($0); if (m == 1) { b++; bl = NR } else if (m == 2) { e++; el = NR } }
    END {
      if (b != 1 || e != 1) { printf "표시가 한 쌍이 아님 (begin %d개, end %d개)\n", b, e; exit 1 }
      if (bl > el) { print "end 가 begin 보다 앞에 있음"; exit 1 }
    }' "$1"
}

# 표시 줄을 포함한 구간을 출력
h_block_extract() { # $1=파일
  awk "$H_AWK_MARK"'{ m = mark($0); if (m == 1) on = 1; if (on) print; if (m == 2) on = 0 }' "$1"
}

# $1 의 구간을 $2(구간 파일)로 바꿔 stdout 으로 출력. 구간 밖은 그대로.
h_block_replace() { # $1=대상 파일 $2=구간 파일
  awk "$H_AWK_MARK"'
    NR == FNR { blk = blk $0 "\n"; next }
    { m = mark($0)
      if (m == 1) { printf "%s", blk; skip = 1; next }
      if (m == 2) { skip = 0; next }
      if (!skip) print }' "$2" "$1"
}

# 버전 비교: $1 < $2 이면 0
h_version_lt() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1)" = "$1" ]; }

# 실행 권한이 필요한 파일
h_is_exec() { case "$1" in *.sh|.githooks/*) return 0 ;; esac; return 1; }

# 보안 파일: 바뀌면 upgrade.sh 가 diff 를 보여 주고 사람의 확인을 받는다.
# 하네스 저장소는 에이전트도 고칠 수 있으므로, 약해진 가드가 확인 없이 프로젝트에 들어가지 않게 한다.
h_is_guarded() {
  case "$1" in
    tools/hooks-src/*|tools/hooks-ctl.sh|tools/git-policy.sh|tools/setup-git-hooks.sh|tools/tests/git-policy.sh) return 0 ;;
    .githooks/*|.github/workflows/*|AGENTS.md) return 0 ;;
  esac
  return 1
}

# ── 파일 기록: 프로젝트가 고친 파일과 하네스가 바뀐 파일을 구분하기 위한 해시 ──
# .harness-version 의 줄
#   file <해시> <경로>   하네스가 마지막으로 넣은 내용 (block 파일은 표시 구간만)
#   keep <해시> <경로>   사람이 프로젝트 것을 유지하기로 한 파일. 해시는 그때의 하네스 내용
h_sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256; else sha256sum; fi | cut -d' ' -f1; }

# 프로젝트 파일의 지금 해시. 없으면 "-", block 표시가 깨졌으면 "broken"
h_cur_hash() { # $1=모드 $2=파일
  [ -e "$2" ] || { printf -- '-'; return 0; }
  if [ "$1" = block ]; then
    h_block_check "$2" >/dev/null || { printf 'broken'; return 0; }
    h_block_extract "$2" | h_sha
  else h_sha < "$2"; fi
}

# 하네스가 넣을 내용의 해시
h_new_hash() { # $1=모드 $2=스택 $3=경로
  if [ "$1" = block ]; then h_block_extract "$H_ROOT/files/$3" | h_sha
  else h_sha < "$(h_src "$2" "$3")"; fi
}

h_rec() { # $1=대상 $2=종류(file|keep) $3=경로
  [ -f "$1/.harness-version" ] || return 0
  awk -v k="$2" -v p="$3" '$1 == k && $3 == p { print $2; exit }' "$1/.harness-version"
}

# 모든 managed·block 파일의 "file <해시> <경로>" 줄 (설치 직후 기록용)
h_records_fresh() { # $1=스택
  local mode path
  while IFS=$'\t' read -r mode path; do
    case "$mode" in managed|block) printf 'file %s %s\n' "$(h_new_hash "$mode" "$1" "$path")" "$path" ;; esac
  done <<< "$(h_entries "$1")"
}

# managed·block 파일 하나의 상태. "상태 기준해시" 를 출력한다(기준해시: 기록을 유지할 때 쓸 값).
#   same        프로젝트 = 하네스 새 내용 (할 일 없음)
#   take        하네스만 바뀜 → 받는다
#   new         프로젝트에 없고 기록도 없음 → 새로 만든다
#   local       프로젝트만 고침 → 그대로 둔다 (하네스에 올릴 후보)
#   conflict    둘 다 바뀜 → 사람이 --keep / --take 로 정한다
#   kept        유지하기로 한 파일, 그 뒤 하네스 변경 없음
#   kept-stale  유지하기로 한 파일인데 하네스가 다시 바뀜 → 경고
#   broken      block 표시가 깨짐
# 기록이 없는 파일(--adopt, 0.1.0 설치본)은 하네스 새 내용과 같을 때만 고치지 않은 것으로 본다.
h_classify() { # $1=대상 $2=스택 $3=모드 $4=경로
  local base kept cur new
  base="$(h_rec "$1" file "$4")"; kept="$(h_rec "$1" keep "$4")"
  cur="$(h_cur_hash "$3" "$1/$4")"; new="$(h_new_hash "$3" "$2" "$4")"
  if [ -n "$kept" ]; then
    if [ "$kept" = "$new" ]; then echo "kept $kept"; else echo "kept-stale $kept"; fi; return 0
  fi
  [ "$cur" = broken ] && { echo "broken -"; return 0; }
  [ "$cur" = "$new" ] && { echo "same $new"; return 0; }
  if [ -z "$base" ]; then
    if [ "$cur" = - ]; then echo "new $new"; else echo "conflict -"; fi; return 0
  fi
  if [ "$cur" = "$base" ]; then echo "take $new"
  elif [ "$new" = "$base" ]; then echo "local $base"
  else echo "conflict $base"; fi
}

h_write_version() { # $1=대상 $2=스택 $3=기록 파일(선택)
  {
    cat <<EOF
# agent-harness 가 적용된 버전과 스택. install·upgrade 가 쓴다. 직접 고치지 않는다.
# 예외: 아래에 upgrade=off 줄을 넣으면 upgrade.sh 가 이 프로젝트를 갱신하지 않는다(하네스에서 갈라져 나온 프로젝트).
version=$H_VERSION
stack=$2
source=$H_SOURCE
EOF
    if [ -n "$H_BUILD" ]; then
      echo "# 릴리스 태그가 아닌 하네스(--dev)로 넣었다. 릴리스로 다시 upgrade 하면 이 줄이 사라진다."
      echo "build=$H_BUILD"
    fi
    if [ -n "${3:-}" ] && [ -s "$3" ]; then
      echo "# 파일 기록 (file: 하네스가 마지막으로 넣은 내용, keep: 프로젝트 것을 유지하기로 한 파일)"
      cat "$3"
    fi
  } > "$1/.harness-version"
}

# 하네스 폴더가 릴리스 태그(v<VERSION>)에 그대로 있는지 확인한다. install·upgrade 가 맨 앞에서 부른다.
# 스크립트는 이 폴더의 파일을 그대로 복사하므로, develop 이나 고친 파일로 돌면 릴리스하지 않은 변경이 프로젝트에 들어간다.
# 보안 파일 확인("하네스 PR 에서 검토한 변경인가")도 릴리스로 돈다는 전제에 선다.
#   h_require_release <dev>   dev=1(--dev) 이면 확인을 건너뛰고 H_BUILD 에 "dev <커밋>" 을 남긴다 (.harness-version 의 build 줄)
H_BUILD=""
h_require_release() {
  local want="v$H_VERSION" here latest
  if [ "${1:-0}" = 1 ]; then
    H_BUILD="dev $(git -C "$H_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    printf '  ⚠️  개발판으로 실행 (--dev): 릴리스 태그 확인을 건너뜀 (%s)\n' "$H_BUILD" >&2
    return 0
  fi
  git -C "$H_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || h_die "하네스 폴더가 git 저장소가 아니라 릴리스인지 확인할 수 없음: $H_ROOT" \
             "git clone $H_SOURCE 로 받은 뒤 릴리스 태그로 체크아웃하세요 (README \"쓸 버전 고르기\")"
  latest="$(git -C "$H_ROOT" tag -l 'v[0-9]*' --sort=-v:refname | head -n1)"
  if ! git -C "$H_ROOT" tag --points-at HEAD | grep -qxF -- "$want"; then
    here="$(git -C "$H_ROOT" symbolic-ref --short -q HEAD || echo "브랜치 없음")"; here="$here $(git -C "$H_ROOT" rev-parse --short HEAD)"
    h_die "하네스 폴더가 릴리스 태그 $want 에 있지 않음 (지금: $here)" \
      "develop 이나 고친 파일로 돌리면 릴리스하지 않은 변경이 프로젝트에 들어간다" \
      "git -C $H_ROOT fetch --tags" \
      "git -C $H_ROOT switch --detach ${latest:-v<버전>}   (가장 최근 릴리스${latest:+: $latest})" \
      "하네스 자체를 시험하는 중이면 --dev"
  fi
  [ -z "$(git -C "$H_ROOT" status --porcelain)" ] \
    || h_die "하네스 폴더에 커밋하지 않은 변경이 있음: 릴리스 $want 와 내용이 다르다" \
             "git -C $H_ROOT status 로 확인하고 되돌리세요" "하네스 자체를 시험하는 중이면 --dev"
  if [ -n "$latest" ] && h_version_lt "$H_VERSION" "${latest#v}"; then
    h_note "더 새 릴리스가 있음: $latest (지금 $want). 받으려면 git -C $H_ROOT switch --detach $latest"
  fi
  return 0
}

h_read_version_field() { # $1=대상 $2=필드
  sed -n "s/^$2=//p" "$1/.harness-version" | head -n1
}

# 대상이 git 저장소의 최상위인지 확인하고 절대 경로를 출력
h_target_root() { # $1=대상
  [ -d "$1" ] || h_die "대상 디렉터리가 없음: $1"
  local abs top
  abs="$(cd "$1" && pwd -P)"
  top="$(git -C "$abs" rev-parse --show-toplevel 2>/dev/null)" || h_die "git 저장소가 아님: $abs" "먼저 git init -b develop"
  top="$(cd "$top" && pwd -P)"
  [ "$abs" = "$top" ] || h_die "저장소의 최상위 디렉터리를 주세요: $top"
  printf '%s' "$abs"
}
