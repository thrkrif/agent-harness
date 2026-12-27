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
    if [ -n "${3:-}" ] && [ -s "$3" ]; then
      echo "# 파일 기록 (file: 하네스가 마지막으로 넣은 내용, keep: 프로젝트 것을 유지하기로 한 파일)"
      cat "$3"
    fi
  } > "$1/.harness-version"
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
