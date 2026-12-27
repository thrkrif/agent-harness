#!/usr/bin/env bash
# 문서 머리말·링크 검사. 규칙은 docs/README.md 3~4장.
#   bash tools/docs-check.sh                  # 오류가 있으면 1 (CI)
#   bash tools/docs-check.sh --warn           # 같은 검사를 하되 항상 0 (로컬 pre-commit)
#   bash tools/docs-check.sh --root <저장소>  # 다른 저장소 루트를 검사 (테스트용)
#   bash tools/docs-check.sh --base <git 참조> # covers 검사도 한다 (5번). 예: --base origin/develop
#   bash tools/docs-check.sh --matrix         # 검사 대신 FR 추적표(FR·구현·화면·API·BE·FE 작업)를 출력하고 0
#
# 검사 항목 (docs/**/*.md 전부)
#   1. 맨 위에 닫힌 YAML 머리말이 있고 status 가 draft|confirmed|superseded 인가
#   2. version 이 있으면 숫자와 점으로 된 형식인가
#   3. based_on 의 각 항목이 "경로@버전" 형식이고, 대상 문서가 있고, 그 버전과 같은가 (다르면 "오래됨")
#   4. 상대 경로 링크의 대상이 실제로 있는가 (코드 블록·인라인 코드·http 링크는 제외)
#   5. (--base 가 있을 때) <참조>에서 갈라진 뒤 바뀐 파일(커밋 + 스테이징)이 어떤 문서의 covers 에
#      해당하는데 그 문서는 바뀌지 않았는가.
#      문서를 고칠 내용이 없으면 커밋 메시지에 "Docs-Unchanged: <사유>" 줄을 넣어 건너뛴다.
#      covers 패턴: ** 는 / 를 포함한 아무 문자열, * 는 / 를 뺀 문자열, ? 는 / 를 뺀 한 글자.
#   6. (docs/PRD.md 와 API·PLAN 중 하나가 있을 때) FR 추적. PRD 4장 FR 표가 맞는가, API 오퍼레이션마다
#      "요구사항" 열에 PRD 에 있는 FR(또는 "없음: <이유>")이 있는가, PLAN 작업에 [BE]·[FE]·[공통] 태그가
#      있고 FR 줄이 PRD 에 있는 FR 인가, 구현이 BE·BE + FE 인 FR 마다 [BE] 작업이, BE + FE·FE 인 FR 마다
#      [FE] 작업이 있는가, FR 의 화면이 PRD 5장 화면 표에 같은 이름으로 있는가, DESIGN 6장에 화면마다 주소가 있는가.
#      PLAN 제목에 "<프로젝트 이름>" 이 남아 있으면(아직 쓰지 않은 틀) PLAN 쪽 검사는 건너뛴다
#   7. (docs/PLAN.md 가 있을 때) PLAN 보관. 완료([x]) 작업 아래에 FR 줄 말고 상세가 남았는가,
#      완료 작업마다 docs/plan-archive/*.md 에 "## T-번호" 절이 있는가, 보관된 작업이 PLAN 에서
#      다시 열리거나(- [ ]) 지워졌는가
#   8. (docs/PLAN.md 가 있을 때) 떼어 낸 작업. 접미사 작업(T-079a)을 끝냈는데 원래 작업(T-079)이 열려 있으면,
#      원래 작업 아래에 그 번호를 적은 "  - 부분 진행" 줄이 있는가
#
# 한계: 문서 내용이 바뀌었는데 version 을 올리지 않은 경우는 알 수 없다 (사람이 판단).
#       covers 검사는 문서 파일이 바뀌었는지만 본다. 맞게 고쳤는지는 리뷰가 본다.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WARN=0
BASE=""
MATRIX=0
while [ $# -gt 0 ]; do
  case "$1" in
    --warn) WARN=1 ;;
    --root) [ -n "${2:-}" ] && [ -d "$2" ] || { echo "--root 에 존재하는 디렉토리가 필요합니다" >&2; exit 2; }
            ROOT="$(cd "$2" && pwd)"; shift ;;
    --base) [ -n "${2:-}" ] || { echo "--base 에 git 참조가 필요합니다 (예: origin/develop)" >&2; exit 2; }
            BASE="$2"; shift ;;
    --matrix) MATRIX=1 ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "알 수 없는 옵션: $1" >&2; exit 2 ;;
  esac
  shift
done

[ -d "$ROOT/docs" ] || exit 0   # 문서가 없는 저장소는 검사할 것이 없다

# ── --matrix: FR 추적표. PRD FR 표를 기준으로 API 오퍼레이션과 PLAN 작업을 한 줄에 모은다 ──
# 마일스톤 종료 점검(PLAN 2장 규칙 11)에서 사람이 훑어보는 용도다. 손으로 관리하는 표가 아니라 매번 문서에서 만든다.
# 빠진 작업은 "**없음**", 구현이 BE 라 FE 가(FE 라 BE 가) 필요 없으면 "-", 아직 열린 작업은 "T-029(열림)" 으로 보인다.
if [ "$MATRIX" = 1 ]; then
  PRD_DOC="$ROOT/docs/PRD.md"; API_DOC="$ROOT/docs/API.md"; PLAN_DOC="$ROOT/docs/PLAN.md"
  [ -f "$PRD_DOC" ] || { echo "docs/PRD.md 가 없어 추적표를 만들 수 없습니다" >&2; exit 2; }
  files=("$PRD_DOC"); [ -f "$API_DOC" ] && files+=("$API_DOC"); [ -f "$PLAN_DOC" ] && files+=("$PLAN_DOC")
  LC_ALL=C awk -v prd="$PRD_DOC" -v api="$API_DOC" -v plan="$PLAN_DOC" '
    function trim(x) { gsub(/^[ \t]+|[ \t]+$/, "", x); return x }
    function add(arr, id, v) { arr[id] = (arr[id] == "" ? v : arr[id] ", " v) }
    FILENAME == prd && index($0, "| FR-") == 1 {
      split($0, c, "|"); id = trim(c[2]); if (id in name) next
      name[id] = trim(c[3]); impl[id] = trim(c[4]); sc[id] = trim(c[5]); order[++n] = id; next
    }
    FILENAME == api {
      row = $0; gsub(/\\\|/, "\001", row)
      if (index($0, "| 메서드 경로 |") == 1) {
        intable = 1; col = 0; m = split(row, h, "|")
        for (i = 2; i < m; i++) if (trim(h[i]) == "요구사항") col = i
        next
      }
      if (intable && $0 ~ /^[|][ :|-]+[|][ \t]*$/) next
      if (intable && substr($0, 1, 1) == "|") {
        if (!col) next
        m = split(row, c, "|")
        if (!match(c[2], /`[^`]+`/)) next
        op = substr(c[2], RSTART + 1, RLENGTH - 2); sub(/\/api\/v1/, "", op); sub(/[?].*$/, "", op)
        k = split(trim(c[col]), ids, /, */)
        for (i = 1; i <= k; i++) add(apis, trim(ids[i]), "`" trim(op) "`")
        next
      }
      intable = 0; next
    }
    FILENAME == plan && /^- \[.\] T-/ {
      t = $0; match(t, /T-[0-9A-Za-z]+/); t = substr(t, RSTART, RLENGTH)
      if ($0 !~ /^- \[x\]/) t = t "(열림)"
      tag = ""
      if ($0 ~ /^- \[.\] T-[0-9A-Za-z]+ \[BE\] /) tag = "BE"; else if ($0 ~ /^- \[.\] T-[0-9A-Za-z]+ \[FE\] /) tag = "FE"
      next
    }
    FILENAME == plan && /^  - FR:/ {
      v = $0; sub(/^  - FR:[ ]*/, "", v); k = split(v, ids, /, */)
      for (i = 1; i <= k; i++) { x = trim(ids[i]); if (tag == "BE") add(be, x, t); else if (tag == "FE") add(fe, x, t) }
      next
    }
    END {
      print "| FR | 기능 | 구현 | 화면 | API | BE | FE |"
      print "|---|---|---|---|---|---|---|"
      for (i = 1; i <= n; i++) {
        id = order[i]; ui = (impl[id] == "BE + FE" || impl[id] == "FE"); sv = (impl[id] != "FE")
        b = (id in be) ? be[id] : (sv ? "**없음**" : "-"); if (sv && !(id in be)) mb++
        f = (id in fe) ? fe[id] : (ui ? "**없음**" : "-"); if (ui && !(id in fe)) mf++
        a = (id in apis) ? apis[id] : "-"
        printf "| %s | %s | %s | %s | %s | %s | %s |\n", id, name[id], impl[id], sc[id], a, b, f
      }
      printf "\nFR %d개 · BE 작업 없음 %d · FE 작업 없음 %d\n", n, mb + 0, mf + 0
    }
  ' "${files[@]}"
  exit 0
fi

MERGE_BASE=""
if [ -n "$BASE" ]; then
  MERGE_BASE="$(git -C "$ROOT" merge-base "$BASE" HEAD 2>/dev/null)" \
    || { echo "--base 참조를 찾을 수 없음: $BASE (git 저장소가 아니거나 참조가 없습니다)" >&2; exit 2; }
fi

if [ "$WARN" = 1 ]; then MARK='⚠'; else MARK='✖'; fi
ERR=0
report() { # <파일> <사유> [<조치>]
  ERR=$((ERR + 1))
  printf '%s %s: %s\n' "$MARK" "$1" "$2" >&2
  [ -n "${3:-}" ] && printf '  → %s\n' "$3" >&2
  return 0
}

# 머리말 본문을 출력한다. 반환: 0 정상, 2 머리말 없음, 3 닫히지 않음
fm_block() {
  awk 'BEGIN { st = 0 }
       NR == 1 { if ($0 != "---") { st = 2; exit } next }
       /^---[[:space:]]*$/ { st = 1; exit }
       { print }
       END { exit (st == 1 ? 0 : (st == 2 ? 2 : 3)) }' "$1"
}

strip_quotes() {
  local v="$1"
  v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
  printf '%s' "$v"
}

# <머리말 본문> <키> → 한 줄 값 (주석·따옴표 제거)
fm_scalar() {
  local raw
  raw="$(printf '%s\n' "$1" | awk -v k="$2" '
    $0 ~ "^" k ":" { sub("^" k ":[[:space:]]*", ""); sub("[[:space:]]+#.*$", ""); sub("[[:space:]]+$", ""); print; exit }')"
  strip_quotes "$raw"
}

# <머리말 본문> <키> → "- 항목" 목록의 항목들 (한 줄에 하나)
fm_list() {
  printf '%s\n' "$1" | awk -v k="$2" '
    $0 ~ "^" k ":" { on = 1; next }
    on && /^[^[:space:]#-]/ { on = 0 }
    on && /^[[:space:]]*-[[:space:]]/ {
      sub(/^[[:space:]]*-[[:space:]]+/, ""); sub(/[[:space:]]+#.*$/, ""); sub(/[[:space:]]+$/, ""); print
    }' | while IFS= read -r item; do strip_quotes "$item"; printf '\n'; done
}

check_links() { # <절대경로> <표시 이름>
  local file="$1" name="$2" dir link path
  dir="$(dirname "$file")"
  while IFS= read -r link; do
    case "$link" in
      http://*|https://*|mailto:*|'#'*|/*) continue ;;
    esac
    path="${link%%#*}"; path="${path%%\?*}"
    [ -n "$path" ] || continue
    [ -e "$dir/$path" ] || report "$name" "끊어진 링크: $link" "대상 파일이 있는지, 상대 경로가 맞는지 확인하세요."
  done < <(awk '/^```/ { fence = !fence; next } !fence { print }' "$file" \
             | sed -E 's/`[^`]*`//g' \
             | grep -oE '\]\([^)[:space:]]+\)' \
             | sed -E 's/^\]\(//; s/\)$//')
}

# covers 패턴을 정규식으로 바꾼다 (** → .*, * → [^/]*, ? → [^/], 나머지 특수문자는 글자 그대로)
glob_to_regex() {
  local glob="$1" re="" i c
  for ((i = 0; i < ${#glob}; i++)); do
    c="${glob:i:1}"
    case "$c" in
      '*') if [ "${glob:i+1:1}" = '*' ]; then re="$re.*"; i=$((i + 1)); else re="$re[^/]*"; fi ;;
      '?') re="$re[^/]" ;;
      '.'|'+'|'('|')'|'['|']'|'{'|'}'|'^'|'$'|'|'|'\\') re="$re\\$c" ;;
      *) re="$re$c" ;;
    esac
  done
  printf '^%s$' "$re"
}

COVERS=""   # "<문서 경로><탭><covers 패턴>" 을 한 줄에 하나씩 (5번 검사용)
count=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  count=$((count + 1))
  name="${f#"$ROOT"/}"

  block="$(fm_block "$f")"; rc=$?
  if [ "$rc" = 2 ]; then
    report "$name" "머리말이 없음 (첫 줄이 --- 가 아님)" "docs/README.md 4장의 머리말을 맨 위에 추가하세요."
    check_links "$f" "$name"; continue
  elif [ "$rc" != 0 ]; then
    report "$name" "머리말이 닫히지 않음 (두 번째 --- 가 없음)"
    check_links "$f" "$name"; continue
  fi

  status="$(fm_scalar "$block" status)"
  case "$status" in
    draft|confirmed|superseded) ;;
    '') report "$name" "status 가 없음" "draft | confirmed | superseded 중 하나를 쓰세요." ;;
    *)  report "$name" "status 값이 잘못됨: $status" "draft | confirmed | superseded 중 하나를 쓰세요." ;;
  esac

  version="$(fm_scalar "$block" version)"
  if [ -n "$version" ] && ! [[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    report "$name" "version 형식이 잘못됨: $version" '숫자와 점만 쓰세요 (예: "0.3").'
  fi

  if [ -n "$(fm_scalar "$block" based_on)" ]; then
    report "$name" "based_on 은 한 줄에 하나씩 \"- 경로@버전\" 목록으로 써야 함"
  fi
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    if ! [[ "$ref" == *@* ]]; then
      report "$name" "based_on 항목에 @버전이 없음: $ref" "예: docs/PRD.md@0.3"; continue
    fi
    rpath="${ref%@*}"; rver="${ref##*@}"
    target="$ROOT/$rpath"
    if [ ! -f "$target" ]; then
      report "$name" "based_on 대상이 없음: $rpath"; continue
    fi
    tblock="$(fm_block "$target")" || { report "$name" "based_on 대상의 머리말을 읽을 수 없음: $rpath"; continue; }
    tver="$(fm_scalar "$tblock" version)"
    if [ -z "$tver" ]; then
      report "$name" "based_on 대상에 version 이 없어 고정할 수 없음: $rpath"
    elif [ "$tver" != "$rver" ]; then
      report "$name" "오래됨: $rpath 는 $tver 인데 이 문서는 @$rver 를 근거로 함" \
        "$rpath 의 변경을 확인해 이 문서를 고친 뒤 based_on 의 버전을 @$tver 로 올리세요."
    fi
  done < <(fm_list "$block" based_on)

  while IFS= read -r pattern; do
    [ -n "$pattern" ] && COVERS="${COVERS}${name}"$'\t'"${pattern}"$'\n'
  done < <(fm_list "$block" covers)

  check_links "$f" "$name"
done < <(find "$ROOT/docs" -type f -name '*.md' | sort)

# ── 5. covers: 코드가 바뀌었는데 그 코드를 설명하는 문서가 그대로인가 ──
if [ -n "$MERGE_BASE" ] && [ -n "$COVERS" ]; then
  # 갈라진 지점부터 인덱스까지. 커밋 전(pre-commit)에는 스테이징된 변경도 포함된다.
  changed="$(git -C "$ROOT" diff --cached --name-only --no-renames "$MERGE_BASE")"
  skip_reason="$(git -C "$ROOT" log --format=%B "$MERGE_BASE..HEAD" \
    | sed -n 's/^Docs-Unchanged:[[:space:]]*//p' | sed 's/[[:space:]]*$//' | grep -v '^$' | head -n 1)"

  while IFS= read -r doc; do
    [ -n "$doc" ] || continue
    printf '%s\n' "$changed" | grep -qxF -- "$doc" && continue   # 문서도 함께 바뀜

    hits=""; nhits=0
    while IFS=$'\t' read -r d pattern; do
      [ "$d" = "$doc" ] || continue
      re="$(glob_to_regex "$pattern")"
      while IFS= read -r path; do
        [ -n "$path" ] || continue
        if [[ "$path" =~ $re ]] && ! printf '%s\n' "$hits" | grep -qxF -- "$path"; then
          hits="${hits}${path}"$'\n'; nhits=$((nhits + 1))
        fi
      done <<< "$changed"
    done <<< "$COVERS"
    [ "$nhits" -gt 0 ] || continue

    shown="$(printf '%s' "$hits" | head -n 3 | paste -sd ' ' -)"
    [ "$nhits" -gt 3 ] && shown="$shown 외 $((nhits - 3))개"
    if [ -n "$skip_reason" ]; then
      printf 'ℹ %s: covers 검사를 건너뜀 (Docs-Unchanged: %s)\n' "$doc" "$skip_reason" >&2
    else
      report "$doc" "covers 에 해당하는 코드가 바뀌었는데 이 문서는 바뀌지 않음: $shown" \
        "문서가 코드와 같은지 확인해 고치세요. 고칠 내용이 없으면 커밋 메시지에 'Docs-Unchanged: <사유>' 줄을 넣으세요."
    fi
  done < <(printf '%s' "$COVERS" | cut -f1 | sort -u)
fi

# ── 6. FR 추적: PRD 기능 ID(FR)로 PRD·API·PLAN 을 잇는다 (PLAN T-073·T-074·T-075) ──
# 하위 문서가 PRD 에 없는 기능을 조용히 더하는 것과, PRD 기능을 맡은 작업이 빠지는 것을 막는다.
#   PRD   4장 FR 표: "| FR-0103 | 기능 | 구현 | 화면 |". 구현은 "BE + FE"·"BE"·"FE"(서버 없이 화면만),
#         화면은 5장의 "SCR-10 마이페이지" 를 쉼표로 (BE + FE·FE 면 하나 이상, BE 면 "-")
#         5장 화면 표: "| SCR-10 | 마이페이지 | 담는 내용 |"
#   DESIGN 6장 "| ID | 화면 | 주소 |" 표가 있으면 PRD 5장의 모든 화면이 같은 이름으로 있어야 한다
#   API   "| 메서드 경로 |" 로 시작하는 표마다 "요구사항" 열. 값은 FR ID(쉼표 구분) 또는 "없음: <이유>"
#   PLAN  작업 제목 "- [ ] T-번호 [BE|FE|공통] 제목", 기능 작업은 "  - FR: FR-0101, FR-0102" 줄
#   검사  구현이 "BE"·"BE + FE" 인 FR 은 [BE] 작업이, "BE + FE"·"FE" 인 FR 은 [FE] 작업이 있어야 한다
#   PLAN 제목에 "<프로젝트 이름>" 이 남아 있으면 설치 직후의 틀이다. PLAN 은 시작 절차 4단계에서 쓰므로
#   그 전(PRD 만 쓴 PR 등)에는 PLAN 쪽 검사를 건너뛰고 PRD·API·DESIGN 만 본다 (docs/guides/workflow.md)
PRD_DOC="$ROOT/docs/PRD.md"; API_DOC="$ROOT/docs/API.md"; PLAN_DOC="$ROOT/docs/PLAN.md"; DESIGN_DOC="$ROOT/docs/DESIGN.md"
if [ -f "$PRD_DOC" ] && { [ -f "$API_DOC" ] || [ -f "$PLAN_DOC" ]; }; then
  PLAN_USE="$PLAN_DOC"
  if [ -f "$PLAN_DOC" ] && grep -q '^# .*<프로젝트 이름>' "$PLAN_DOC"; then PLAN_USE=""; fi
  files=("$PRD_DOC"); [ -f "$API_DOC" ] && files+=("$API_DOC"); [ -n "$PLAN_USE" ] && files+=("$PLAN_DOC")
  [ -f "$DESIGN_DOC" ] && files+=("$DESIGN_DOC")
  while IFS=$'\t' read -r doc line msg; do
    [ -n "$doc" ] && report "$doc" "FR 추적 ${line}행: $msg" \
      "PRD 4장 FR 표가 기능의 원본입니다. API 오퍼레이션은 '요구사항' 열에, PLAN 작업은 'FR' 줄에 그 ID를 적고, 구현이 BE·BE + FE 면 [BE] 작업을, BE + FE·FE 면 [FE] 작업을 두세요. PRD 에 없는 기능이면 PRD 를 먼저 고치거나 PLAN 7장에 X 로 등록하세요."
  done < <(LC_ALL=C awk -v prd="$PRD_DOC" -v api="$API_DOC" -v plan="$PLAN_DOC" -v design="$DESIGN_DOC" -v hasplan="$([ -n "$PLAN_USE" ] && echo 1)" '
    function trim(x) { gsub(/^[ \t]+|[ \t]+$/, "", x); return x }
    function isid(x) { return x ~ /^FR-[0-9][0-9][0-9][0-9]$/ }
    # PRD: 5장 화면 표와 FR 표
    FILENAME == prd && /^## 5\. 화면 목록/ { s5 = 1; next }
    FILENAME == prd && /^## / { s5 = 0 }
    FILENAME == prd && s5 && index($0, "| SCR-") == 1 {
      split($0, c, "|"); id = trim(c[2]); nm = trim(c[3])
      if (id !~ /^SCR-[0-9][0-9]$/) { printf "PRD.md\t%d\t화면 ID 형식이 틀림: \"%s\" (SCR-10 형식)\n", FNR, id; next }
      if (id in scr) { printf "PRD.md\t%d\t화면 ID 가 겹침: %s\n", FNR, id; next }
      scr[id] = nm; scrline[id] = FNR; sorder[++nscr] = id; next
    }
    FILENAME == prd && index($0, "| FR-") == 1 {
      split($0, c, "|"); id = trim(c[2])
      if (!isid(id)) { printf "PRD.md\t%d\tFR ID 형식이 틀림: \"%s\" (FR-0103 형식)\n", FNR, id; next }
      if (id in fr) { printf "PRD.md\t%d\tFR ID 가 겹침: %s\n", FNR, id; next }
      fr[id] = FNR; frimpl[id] = trim(c[4]); frsc[id] = trim(c[5]); order[++nfr] = id; next
    }
    # API: 요구사항 열
    FILENAME == api {
      row = $0; gsub(/\\\|/, "\001", row)          # 셀 안의 \| 는 구분자가 아니다
      if (index($0, "| 메서드 경로 |") == 1) {
        intable = 1; col = 0; m = split(row, h, "|")
        for (i = 2; i < m; i++) if (trim(h[i]) == "요구사항") col = i
        if (!col) printf "API.md\t%d\t엔드포인트 표에 \"요구사항\" 열이 없음\n", FNR
        next
      }
      if (intable && $0 ~ /^[|][ :|-]+[|][ \t]*$/) next
      if (intable && substr($0, 1, 1) == "|") {
        if (!col) next
        m = split(row, c, "|"); v = trim(c[col])
        if (v ~ /^없음: *[^ ]/) next
        if (v == "") { printf "API.md\t%d\t요구사항 칸이 비었음\n", FNR; next }
        k = split(v, ids, /, */)
        for (i = 1; i <= k; i++) { x = trim(ids[i])
          if (!isid(x)) printf "API.md\t%d\t요구사항 값이 FR ID 가 아님: \"%s\" (\"없음: <이유>\" 도 가능)\n", FNR, x
          else if (!(x in fr)) printf "API.md\t%d\tPRD FR 표에 없는 FR: %s\n", FNR, x
        }
        next
      }
      intable = 0; next
    }
    # PLAN: 작업 태그와 FR 줄
    FILENAME == plan && /^- \[.\] T-/ {
      tag = ""
      if ($0 ~ /^- \[.\] T-[0-9A-Za-z]+ \[BE\] /) tag = "BE"
      else if ($0 ~ /^- \[.\] T-[0-9A-Za-z]+ \[FE\] /) tag = "FE"
      else if ($0 ~ /^- \[.\] T-[0-9A-Za-z]+ \[공통\] /) tag = "공통"
      t = $0; if (match(t, /T-[0-9A-Za-z]+/)) t = substr(t, RSTART, RLENGTH)
      if (tag == "") printf "PLAN.md\t%d\t작업 제목에 [BE]·[FE]·[공통] 태그가 없음: %s\n", FNR, t
      next
    }
    FILENAME == plan && /^  - FR:/ {
      if (tag != "BE" && tag != "FE") { printf "PLAN.md\t%d\tFR 줄은 [BE]·[FE] 작업에만 둔다\n", FNR; next }
      v = $0; sub(/^  - FR:[ ]*/, "", v); k = split(v, ids, /, */)
      if (trim(v) == "") { printf "PLAN.md\t%d\tFR 줄이 비었음\n", FNR; next }
      for (i = 1; i <= k; i++) { x = trim(ids[i])
        if (!isid(x)) printf "PLAN.md\t%d\tFR ID 형식이 틀림: \"%s\"\n", FNR, x
        else if (!(x in fr)) printf "PLAN.md\t%d\tPRD FR 표에 없는 FR: %s\n", FNR, x
        else if (tag == "BE") be[x] = 1; else fe[x] = 1
      }
      next
    }
    # DESIGN: 화면 ID와 주소 표
    FILENAME == design && index($0, "| ID | 화면 | 주소 |") == 1 { dtable = 1; hasd = 1; next }
    FILENAME == design && dtable && index($0, "| SCR-") == 1 {
      split($0, c, "|"); id = trim(c[2]); nm = trim(c[3])
      if (!(id in scr)) printf "DESIGN.md\t%d\tPRD 5장에 없는 화면 ID: %s\n", FNR, id
      else if (nm != scr[id]) printf "DESIGN.md\t%d\t%s 의 이름이 PRD 5장(\"%s\")과 다름: \"%s\"\n", FNR, id, scr[id], nm
      indesign[id] = 1; next
    }
    FILENAME == design && dtable && substr($0, 1, 1) != "|" { dtable = 0 }
    END {
      if (!nfr) { printf "PRD.md\t0\t4장 FR 표(\"| FR-0101 | 기능 | 구현 | 화면 |\" 행)를 찾지 못함\n"; exit }
      for (i = 1; i <= nfr; i++) {
        id = order[i]; im = frimpl[id]; sc = frsc[id]; ui = (im == "BE + FE" || im == "FE"); sv = (im != "FE")
        if (im != "BE + FE" && im != "BE" && im != "FE") { printf "PRD.md\t%d\t%s 의 구현 칸은 \"BE + FE\"·\"BE\"·\"FE\" 중 하나: \"%s\"\n", fr[id], id, im; continue }
        if (!ui && sc != "-") printf "PRD.md\t%d\t%s 는 구현이 BE 라 화면 칸이 \"-\" 여야 함: \"%s\"\n", fr[id], id, sc
        if (ui && (sc == "" || sc == "-")) printf "PRD.md\t%d\t%s 는 구현이 %s 인데 화면이 없음\n", fr[id], id, im
        if (ui && sc != "" && sc != "-") {
          k = split(sc, ns, /, */)
          for (j = 1; j <= k; j++) {
            it = trim(ns[j]); sid = it; sub(/ .*$/, "", sid); snm = it; sub(/^[^ ]+ */, "", snm)
            if (!(sid in scr)) printf "PRD.md\t%d\t%s 의 화면이 5장에 없음: \"%s\"\n", fr[id], id, it
            else if (snm != scr[sid]) printf "PRD.md\t%d\t%s 의 화면 이름이 5장(\"%s %s\")과 다름: \"%s\"\n", fr[id], id, sid, scr[sid], it
          }
        }
        if (!hasplan) continue
        if (sv && !(id in be)) printf "PRD.md\t%d\t%s 를 맡은 [BE] 작업이 PLAN 에 없음\n", fr[id], id
        if (ui && !(id in fe)) printf "PRD.md\t%d\t%s 는 구현이 %s 인데 맡은 [FE] 작업이 PLAN 에 없음\n", fr[id], id, im
      }
      if (hasd) for (i = 1; i <= nscr; i++) if (!(sorder[i] in indesign))
        printf "DESIGN.md\t0\t%s(%s)의 주소가 6장 \"화면 ID와 주소\" 표에 없음\n", sorder[i], scr[sorder[i]]
    }
  ' "${files[@]}")
fi

# ── 7. PLAN 보관: 완료한 작업의 상세는 docs/plan-archive/ 에 둔다 (PLAN 2장 규칙 2) ──
# PLAN 은 에이전트가 작업마다 읽으므로, 끝난 작업의 상세가 남으면 컨텍스트를 낭비한다.
#   PLAN     "- [x] T-번호 ..." 아래에는 "  - FR:" 줄만 둔다
#   보관     docs/plan-archive/*.md 의 "## T-번호 제목" 절. [x] 작업마다 하나 있어야 한다
#   되열기   보관된 작업이 PLAN 에서 "- [ ]" 이거나 없어지면 오류. 끝난 기능을 고치려면 새 작업을 만든다
if [ -f "$PLAN_DOC" ]; then
  archives=()
  for f in "$ROOT"/docs/plan-archive/*.md; do [ -f "$f" ] && archives+=("$f"); done
  while IFS=$'\t' read -r doc line msg; do
    [ -n "$doc" ] && report "$doc" "PLAN 보관 ${line}행: $msg" \
      "완료한 작업은 PLAN 4장에 제목·FR 줄만 남기고, 선행·참조·완료·문서 줄은 docs/plan-archive/M<번호>.md 의 '## T-번호 제목' 절로 옮기세요. 끝난 작업을 고쳐야 하면 체크를 풀지 말고 새 작업을 추가하세요 (PLAN 2장 규칙 2)."
  done < <(LC_ALL=C awk -v plan="$PLAN_DOC" '
    FILENAME == plan && /^- \[.\] T-/ {
      t = $0; match(t, /T-[0-9A-Za-z]+/); t = substr(t, RSTART, RLENGTH)
      done = ($0 ~ /^- \[x\]/); state[t] = done ? "x" : "o"; pline[t] = FNR; next
    }
    FILENAME == plan && done && /^  / {
      if ($0 !~ /^  - FR:/) printf "PLAN.md\t%d\t완료한 작업 %s 의 상세가 PLAN 에 남아 있음\n", FNR, t
      next
    }
    FILENAME == plan { if ($0 !~ /^[ \t]*$/) done = 0; next }
    /^## T-[0-9A-Za-z]+( |$)/ {
      a = $0; match(a, /T-[0-9A-Za-z]+/); a = substr(a, RSTART, RLENGTH)
      n = FILENAME; sub(/^.*\/docs\//, "", n)
      if (a in arch) printf "%s\t%d\t%s 절이 보관 문서에 두 번 있음 (%s)\n", n, FNR, a, arch[a]
      arch[a] = n; aline[a] = FNR
      if (!(a in state)) missing[a] = n
      else if (state[a] == "o") printf "PLAN.md\t%d\t%s 는 %s 에 보관된 완료 작업인데 PLAN 에서 열려 있음\n", pline[a], a, n
      next
    }
    END {
      for (t in state) if (state[t] == "x" && !(t in arch))
        printf "PLAN.md\t%d\t완료한 작업 %s 의 상세 절(## %s)이 docs/plan-archive/ 에 없음\n", pline[t], t, t
      for (a in missing) printf "%s\t%d\t%s 가 PLAN 에 없음 (보관된 작업은 PLAN 에서 지우지 않는다)\n", missing[a], aline[a], a
    }
  ' "$PLAN_DOC" ${archives[@]+"${archives[@]}"})
fi

# ── 8. 떼어 낸 작업: 원래 작업에 부분 진행을 남긴다 (PLAN 2장 규칙 1) ──
# 원래 작업의 일부만 떼어 내 끝내면, 원래 작업의 글은 처음 그대로 남아 이미 고친 문제가 열린 일로 보인다
# (일부를 새 번호로 떼어 내 연결이 제목 글자에만 남은 사례). 떼어 낸 작업은 접미사(T-079a)를 쓰므로 번호만으로 원래 작업을 찾는다.
#   T-079a 가 [x] 이고 T-079 가 PLAN 에 [ ] 로 있으면, T-079 아래에 "  - 부분 진행" 으로 시작하고
#   "T-079a" 를 담은 줄이 있어야 한다. 원래 작업이 없거나(통째로 나눔) 이미 끝났으면 검사하지 않는다
if [ -f "$PLAN_DOC" ]; then
  while IFS=$'\t' read -r doc line msg; do
    [ -n "$doc" ] && report "$doc" "떼어 낸 작업 ${line}행: $msg" \
      "원래 작업의 일부를 떼어 낸 작업(접미사 T-079a)을 끝내는 PR 에서, 열려 있는 원래 작업 아래에 '  - 부분 진행(날짜, T-079a): 끝난 것 · 남은 것' 줄을 더하세요 (PLAN 2장 규칙 1)."
  done < <(LC_ALL=C awk '
    /^- \[.\] T-/ {
      t = $0; match(t, /T-[0-9A-Za-z]+/); t = substr(t, RSTART, RLENGTH)
      state[t] = ($0 ~ /^- \[x\]/) ? "x" : "o"; pline[t] = FNR; cur = t; next
    }
    /^  / { if (cur != "" && $0 ~ /^  - 부분 진행/) partial[cur] = partial[cur] " " $0; next }
    /^[^ \t]/ { cur = "" }
    END {
      for (c in state) {
        if (state[c] != "x" || c !~ /^T-[0-9]+[a-z]$/) continue
        p = substr(c, 1, length(c) - 1)
        if (!(p in state) || state[p] != "o") continue
        if (index(partial[p], c) == 0)
          printf "PLAN.md\t%d\t%s 를 끝냈는데 열려 있는 %s 아래에 %s 를 적은 \"부분 진행\" 줄이 없음\n", pline[p], c, p, c
      }
    }
  ' "$PLAN_DOC")
fi

if [ "$ERR" -gt 0 ]; then
  if [ "$WARN" = 1 ]; then
    echo "docs-check: 경고 ${ERR}건 (문서 ${count}개). CI 에서는 오류로 처리됩니다." >&2
    exit 0
  fi
  echo "docs-check: 오류 ${ERR}건 (문서 ${count}개)" >&2
  exit 1
fi
echo "docs-check: 문서 ${count}개 통과"
