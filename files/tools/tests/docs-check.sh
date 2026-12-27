#!/usr/bin/env bash
# tools/docs-check.sh 테스트
#   bash tools/tests/docs-check.sh
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="${DOCS_CHECK:-$ROOT/tools/docs-check.sh}"

pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "  ✗ FAIL: $1"; }
# expect <0|1> <라벨> <인자...>   (인자는 docs-check.sh 로 전달)
expect() { local want="$1" label="$2"; shift 2; bash "$CHECK" "$@" >/dev/null 2>&1; local rc=$?
  if [ "$rc" = "$want" ]; then ok; else bad "$label (기대=$want 실제=$rc)"; fi; }
# expect_msg <라벨> <패턴> <인자...>   (stderr 에 패턴이 있어야 함)
expect_msg() { local label="$1" pat="$2"; shift 2; local out; out="$(bash "$CHECK" "$@" 2>&1 >/dev/null)"
  if printf '%s' "$out" | grep -q -- "$pat"; then ok; else bad "$label (메시지에 '$pat' 없음: $out)"; fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# 정상 문서 세트를 만든다: <디렉토리>
good() {
  mkdir -p "$1/docs/adr"
  printf -- '---\nstatus: confirmed\nversion: "0.3"\n---\n\n# PRD\n' > "$1/docs/PRD.md"
  printf -- '---\nstatus: draft\nversion: "0.1"\nbased_on:\n  - docs/PRD.md@0.3\n---\n\n# ARCH\n[PRD](PRD.md)\n' > "$1/docs/ARCH.md"
  printf -- '---\nstatus: draft\nbased_on:\n  - docs/PRD.md@0.3\n  - docs/ARCH.md@0.1\n---\n\n# ADR\n[arch](../ARCH.md) [dir](./)\n' > "$1/docs/adr/0001.md"
}
fresh() { local d; d="$(mktemp -d "$T/r.XXXXXX")"; good "$d"; printf '%s' "$d"; }

echo "== ① 정상"
d="$(fresh)"; expect 0 "정상 문서 세트" --root "$d"
expect 0 "실제 저장소 문서"
d="$(mktemp -d "$T/empty.XXXXXX")"; expect 0 "docs 디렉토리가 없으면 통과" --root "$d"

echo "== ② 머리말"
d="$(fresh)"; printf '# 머리말 없음\n' > "$d/docs/NOFM.md"
expect 1 "머리말 없음" --root "$d"; expect_msg "머리말 없음 메시지" "머리말이 없음" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\n\n# 닫힘 없음\n' > "$d/docs/OPEN.md"
expect 1 "머리말이 닫히지 않음" --root "$d"; expect_msg "닫힘 없음 메시지" "닫히지 않음" --root "$d"
d="$(fresh)"; printf -- '---\nversion: "1"\n---\n# status 없음\n' > "$d/docs/NOSTATUS.md"
expect 1 "status 없음" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: done\n---\n# 잘못된 status\n' > "$d/docs/BADSTATUS.md"
expect 1 "status 값 오류" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\nversion: v1\n---\n# 잘못된 version\n' > "$d/docs/BADVER.md"
expect 1 "version 형식 오류" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: superseded # 주석\nversion: '"'"'2.0'"'"'\n---\n# 주석과 작은따옴표\n' > "$d/docs/OK.md"
expect 0 "주석·작은따옴표 허용" --root "$d"
d="$(fresh)"; mkdir -p "$d/docs/guides"; printf -- '---\nstatus: confirmed\ncovers:\n  - tools/**\n---\n# 하위 디렉토리\n' > "$d/docs/guides/g.md"
expect 0 "하위 디렉토리 문서" --root "$d"

echo "== ③ based_on"
d="$(fresh)"; printf -- '---\nstatus: confirmed\nversion: "0.4"\n---\n# PRD\n' > "$d/docs/PRD.md"
expect 1 "상위 버전이 올라가면 오래됨" --root "$d"; expect_msg "오래됨 메시지" "오래됨" --root "$d"
expect 0 "--warn 은 오래됨이어도 0" --warn --root "$d"; expect_msg "--warn 메시지" "경고" --warn --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\nbased_on:\n  - docs/NOPE.md@1\n---\n# x\n' > "$d/docs/X.md"
expect 1 "대상 파일 없음" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\nbased_on:\n  - docs/PRD.md\n---\n# x\n' > "$d/docs/X.md"
expect 1 "@버전 누락" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\n---\n# 버전 없는 문서\n' > "$d/docs/NOVER.md"
printf -- '---\nstatus: draft\nbased_on:\n  - docs/NOVER.md@1\n---\n# x\n' > "$d/docs/X.md"
expect 1 "대상에 version 없음" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\nbased_on: [docs/PRD.md@0.3]\n---\n# x\n' > "$d/docs/X.md"
expect 1 "한 줄 목록 형식은 거부" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\nbased_on:\n  - "docs/PRD.md@0.3"  # 주석\n---\n# x\n' > "$d/docs/X.md"
expect 0 "따옴표·주석 있는 based_on" --root "$d"

echo "== ④ 링크"
d="$(fresh)"; printf -- '---\nstatus: draft\n---\n[끊김](NOPE.md)\n' > "$d/docs/L.md"
expect 1 "끊어진 링크" --root "$d"; expect_msg "끊어진 링크 메시지" "끊어진 링크" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\n---\n[끊김](adr/NOPE.md#앵커)\n' > "$d/docs/L.md"
expect 1 "앵커 붙은 끊어진 링크" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\n---\n[ok](PRD.md#절) [web](https://example.com/x.md) [m](mailto:a@b) [a](#top) [ok2](../docs/PRD.md)\n' > "$d/docs/L.md"
expect 0 "앵커·외부·상대 링크 허용" --root "$d"
d="$(fresh)"; printf -- '---\nstatus: draft\n---\n```\n[예시](NOPE.md)\n```\n본문 `[코드](NOPE2.md)` 끝\n' > "$d/docs/L.md"
expect 0 "코드 블록·인라인 코드의 링크는 무시" --root "$d"
d="$(fresh)"; printf '# 머리말 없는 문서\n[끊김](NOPE.md)\n' > "$d/docs/L.md"
expect_msg "머리말 없는 문서도 링크 검사" "끊어진 링크" --root "$d"

echo "== ⑤ covers (--base)"
# git 저장소를 만든다: develop 에 기준 커밋을 두고 feature 브랜치로 옮긴 상태. 문서 C.md 가 코드 경로를 covers 로 가진다.
g() { git -C "$d" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
put() { mkdir -p "$d/$(dirname "$1")"; printf '%s\n' "${2:-x}" >> "$d/$1"; }   # put <경로> [내용]
commit() { g add -A; g commit -q --allow-empty -m "$1" ${2:+-m "$2"}; }          # commit <제목> [본문]
repo() {
  d="$(fresh)"
  printf -- '---\nstatus: draft\ncovers:\n  - src/app/**\n  - conf/app.yml\n  - lib/*.sh\n---\n# C\n' > "$d/docs/C.md"
  put src/app/A.java; put src/app/deep/B.java; put src/other/O.java; put conf/app.yml; put conf/other.yml
  put lib/a.sh; put lib/sub/b.sh
  git -C "$d" init -q -b develop; commit "chore: base"; g checkout -q -b feature/x
}

repo; put src/app/A.java; commit "feat: code"
expect 0 "--base 가 없으면 covers 를 검사하지 않음" --root "$d"
expect 1 "코드만 바뀌고 문서는 그대로" --root "$d" --base develop
expect_msg "covers 메시지에 문서와 파일" "docs/C.md: covers 에 해당하는 코드가 바뀌었는데 이 문서는 바뀌지 않음: src/app/A.java" --root "$d" --base develop
expect_msg "예외 방법 안내" "Docs-Unchanged: <사유>" --root "$d" --base develop
expect 0 "--warn 은 covers 위반이어도 0" --warn --root "$d" --base develop
expect_msg "--warn covers 메시지" "경고" --warn --root "$d" --base develop
put docs/C.md "갱신"; commit "docs: update"
expect 0 "코드와 문서가 함께 바뀜 (다른 커밋이어도 됨)" --root "$d" --base develop

repo; put docs/C.md "갱신"; put src/other/O.java; put conf/other.yml; put lib/sub/b.sh; commit "feat: unrelated"
expect 0 "covers 밖의 파일과 문서만 바뀜 (* 는 / 를 넘지 않음)" --root "$d" --base develop
repo; put src/other/O.java; commit "feat: unrelated"
expect 0 "covers 밖의 파일만 바뀜" --root "$d" --base develop
repo; put src/app/deep/B.java; commit "feat: deep"
expect 1 "** 는 하위 디렉토리까지" --root "$d" --base develop
repo; put conf/app.yml; commit "feat: conf"
expect 1 "파일 하나를 가리키는 패턴" --root "$d" --base develop
repo; put lib/a.sh; commit "feat: lib"
expect 1 "* 패턴" --root "$d" --base develop
repo; put src/app/New.java; commit "feat: new file"
expect 1 "새 파일" --root "$d" --base develop
repo; rm "$d/src/app/A.java"; commit "feat: delete"
expect 1 "삭제된 파일" --root "$d" --base develop
repo; put src/app/A.java; g add -A
expect 1 "스테이징만 한 변경도 본다 (pre-commit)" --root "$d" --base develop
repo; put src/app/A.java; put src/app/deep/B.java; put src/app/C.java; put src/app/D.java; put conf/app.yml; commit "feat: many"
expect_msg "파일이 많으면 3개와 나머지 수" "외 2개" --root "$d" --base develop
repo; put src/app/A.java; commit "feat: code"; g checkout -q develop; put src/other/O.java; commit "feat: develop moved"; g checkout -q feature/x
expect_msg "develop 이 앞서가도 갈라진 뒤의 변경만 본다" "src/app/A.java" --root "$d" --base develop
repo; g checkout -q develop; put src/app/A.java; commit "feat: on develop"; g checkout -q feature/x; g merge -q develop; put src/other/O.java; commit "feat: mine"
expect 0 "기준 브랜치에서 온 변경은 내 변경이 아님" --root "$d" --base develop

repo; printf -- '---\nstatus: draft\ncovers:\n  - src/**\n---\n# D\n' > "$d/docs/D.md"; commit "docs: second doc"
g checkout -q develop; g merge -q feature/x; g checkout -q feature/x
put src/app/A.java; put docs/C.md "갱신"; commit "feat: one doc updated"
expect 1 "같은 코드를 가리키는 두 문서 중 하나만 바뀜" --root "$d" --base develop
out="$(bash "$CHECK" --root "$d" --base develop 2>&1 >/dev/null)"
if printf '%s' "$out" | grep -q '^✖ docs/D.md' && ! printf '%s' "$out" | grep -q '^✖ docs/C.md'; then ok; else bad "바뀌지 않은 문서만 보고 ($out)"; fi

echo "== ⑥ covers 예외 (Docs-Unchanged)"
repo; put src/app/A.java; commit "refactor: rename" "Docs-Unchanged: 이름만 바꿔 설명이 달라지지 않음"
expect 0 "사유가 있는 예외" --root "$d" --base develop
expect_msg "건너뛴 문서와 사유를 보여 줌" "docs/C.md: covers 검사를 건너뜀 (Docs-Unchanged: 이름만 바꿔 설명이 달라지지 않음)" --root "$d" --base develop
repo; put src/app/A.java; commit "refactor: rename" "Docs-Unchanged:   "
expect 1 "사유가 없는 예외는 인정하지 않음" --root "$d" --base develop
repo; put src/app/A.java; commit "refactor: rename" "본문에 Docs-Unchanged: 라고 쓰기만 함"
expect 1 "줄 맨 앞이 아니면 예외가 아님" --root "$d" --base develop
repo; g checkout -q develop; commit "chore: old" "Docs-Unchanged: 예전 커밋"; g checkout -q feature/x; g merge -q develop; put src/app/A.java; commit "feat: code"
expect 1 "기준 브랜치에 있던 예외는 내 변경에 적용되지 않음" --root "$d" --base develop
repo; put src/app/A.java; commit "refactor: rename" "Docs-Unchanged: 사유"; printf '# 머리말 없음\n' > "$d/docs/NOFM.md"; commit "docs: bad"
expect 1 "예외는 covers 만 건너뛰고 다른 검사는 그대로" --root "$d" --base develop

echo "== ⑦ 옵션"
expect 2 "알 수 없는 옵션" --nope
expect 2 "--root 에 없는 디렉토리" --root "$T/없음"
expect 2 "--base 에 값이 없음" --base
repo; expect 2 "--base 에 없는 참조" --root "$d" --base nope
d="$(fresh)"; expect 2 "git 저장소가 아닌데 --base" --root "$d" --base develop

echo "== ⑧ FR 추적 (PRD FR 표 · API 요구사항 열 · PLAN FR 줄)"
# <디렉토리> <API 표 본문 행들> <PLAN 작업 줄들>. PLAN 이 비면 PLAN.md 를 만들지 않는다
frset() {
  printf -- '---\nstatus: confirmed\nversion: "0.3"\n---\n\n# PRD\n\n## 4. 기능\n\n| ID | 기능 | 구현 | 화면 |\n|---|---|---|---|\n| FR-0102 | 온보딩 | BE + FE | SCR-02 온보딩 |\n| FR-0103 | 정보 수정 | BE + FE | SCR-10 마이페이지, SCR-15 내 정보 수정 |\n| FR-0603 | 자동 판정 | BE | - |\n\n## 5. 화면 목록\n\n| ID | 화면 | 담는 내용 |\n|---|---|---|\n| SCR-02 | 온보딩 | 입력 |\n| SCR-10 | 마이페이지 | 지표 |\n| SCR-15 | 내 정보 수정 | 수정 |\n\n## 6. 다음\n\n| SCR-99 | 5장 밖 | 무시 |\n' > "$1/docs/PRD.md"
  printf -- '---\nstatus: draft\n---\n\n# API\n\n| 메서드 경로 | 권한 | 요구사항 | 설명 |\n|---|---|---|---|\n%s\n\n본문\n' "$2" > "$1/docs/API.md"
  [ -n "$3" ] && printf -- '---\nstatus: draft\n---\n\n# PLAN\n\n%s\n' "$3" > "$1/docs/PLAN.md"
  [ -n "$3" ] && archive "$1" "$(printf '%s\n' "$3" | sed -n 's/^- \[x\] \(T-[0-9A-Za-z]*\).*/\1/p')"
  return 0
}
# <디렉토리> <작업 번호들>: 완료 작업의 보관 절을 docs/plan-archive/M1.md 에 만든다 (검사 7번)
archive() {
  mkdir -p "$1/docs/plan-archive"
  { printf -- '---\nstatus: confirmed\n---\n\n# 보관\n'; for t in $2; do printf '\n## %s 제목\n\n- 완료: 기준\n' "$t"; done; } > "$1/docs/plan-archive/M1.md"
}
API_OK='| `PUT /api/v1/me/profile` | 회원 | FR-0102, FR-0103 | 온보딩·수정 |
| `GET /a\|b` | 운영자 | 없음: API 로만 조회 | 셀 안의 \| 는 구분자가 아님 |'
PLAN_OK='- [x] T-006 [BE] 내 정보 API
  - FR: FR-0102, FR-0103
- [x] T-031 [BE] 판정 배치
  - FR: FR-0603
- [x] T-001 [공통] 뼈대
- [x] T-007 [FE] 온보딩 화면
  - FR: FR-0102
- [ ] T-072 [FE] 정보 수정 화면
  - FR: FR-0103'
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
expect 0 "FR·요구사항·태그가 모두 맞음 (열린 작업도 인정, 화면 없는 FR 은 BE 만)" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "${PLAN_OK%$'\n'*}"
expect 1 "FR-0103 을 맡은 FE 작업 없음 (T-072 사례)" --root "$d"
expect_msg "FE 없음 메시지" "FR-0103 는 구현이 BE + FE 인데 맡은 \[FE\] 작업이 PLAN 에 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$(printf '%s\n' "$PLAN_OK" | grep -vxF -- '  - FR: FR-0603')"
expect 1 "화면 없는 FR 도 BE 작업은 필요" --root "$d"; expect_msg "BE 없음 메시지" "FR-0603 를 맡은 \[BE\] 작업" --root "$d"
d="$(fresh)"; frset "$d" '| `PUT /me/nickname` | 회원 |  | FR 없는 새 기능 |' "$PLAN_OK"
expect 1 "요구사항 칸이 빔 (범위 추가)" --root "$d"; expect_msg "빈 칸 메시지" "요구사항 칸이 비었음" --root "$d"
d="$(fresh)"; frset "$d" '| `PUT /me/x` | 회원 | FR-0999 | 없는 FR |' "$PLAN_OK"
expect 1 "API 가 PRD 에 없는 FR 을 적음" --root "$d"; expect_msg "없는 FR 메시지" "PRD FR 표에 없는 FR: FR-0999" --root "$d"
d="$(fresh)"; frset "$d" '| `PUT /me/x` | 회원 | 2 | 화면 번호를 적음 |' "$PLAN_OK"
expect 1 "요구사항 값이 FR ID 가 아님" --root "$d"
d="$(fresh)"; frset "$d" '| `GET /x` | 회원 | 없음: | 이유 없음 |' "$PLAN_OK"
expect 1 "이유 없는 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
printf '\n| 메서드 경로 | 권한 | 설명 |\n|---|---|---|\n| `GET /y` | 회원 | 열 없음 |\n' >> "$d/docs/API.md"
expect 1 "요구사항 열이 없는 표" --root "$d"; expect_msg "열 없음 메시지" "\"요구사항\" 열이 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-099 태그 없는 작업"
expect 1 "태그 없는 작업" --root "$d"; expect_msg "태그 메시지" "태그가 없음: T-099" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-099 [공통] 도구
  - FR: FR-0102"
expect 1 "공통 작업의 FR 줄" --root "$d"; expect_msg "공통 FR 메시지" "\[BE\]·\[FE\] 작업에만" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-099 [BE] 없는 기능
  - FR: FR-0999"
expect 1 "PLAN 이 PRD 에 없는 FR 을 적음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
python3 - "$d/docs/PRD.md" <<'PY'
import sys;p=sys.argv[1];s=open(p).read();s=s.replace('| FR-0603 |','| FR-0103 | 중복 | BE | - |\n| FR-14 | 형식 틀림 | BE | - |\n| FR-0701 | 없는 화면 | BE + FE | SCR-14 공개 프로필 |\n| FR-0702 | 이름 다름 | BE + FE | SCR-10 마이 |\n| FR-0801 | 구현 틀림 | 서버 | - |\n| FR-0804 | 화면 없는 FE | FE | - |\n| FR-0802 | BE 인데 화면 | BE | SCR-10 마이페이지 |\n| FR-0803 | 화면 없는 FE | BE + FE | - |\n| FR-0603 |',1);open(p,'w').write(s)
PY
expect 1 "PRD FR 표 오류" --root "$d"
expect_msg "중복 메시지" "FR ID 가 겹침: FR-0103" --root "$d"
expect_msg "형식 메시지" "FR ID 형식이 틀림" --root "$d"
expect_msg "없는 화면 메시지" "FR-0701 의 화면이 5장에 없음" --root "$d"
expect_msg "화면 이름 다름 메시지" "FR-0702 의 화면 이름이 5장" --root "$d"
expect_msg "구현 값 메시지" "FR-0801 의 구현 칸은" --root "$d"
expect_msg "BE 인데 화면 메시지" "FR-0802 는 구현이 BE 라" --root "$d"
expect_msg "BE + FE 인데 화면 없음 메시지" "FR-0803 는 구현이 BE + FE 인데 화면이 없음" --root "$d"
expect_msg "FE 인데 화면 없음 메시지" "FR-0804 는 구현이 FE 인데 화면이 없음" --root "$d"
# 구현이 FE(서버 없이 화면만): [FE] 작업만 있으면 되고 [BE] 작업은 요구하지 않는다
FE_ONLY='s/| FR-0603 |/| FR-0901 | 소리 설정 | FE | SCR-10 마이페이지 |\n| FR-0603 |/'
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-080 [FE] 소리 설정
  - FR: FR-0901"; sed -i.bak "$FE_ONLY" "$d/docs/PRD.md"; rm "$d/docs/PRD.md.bak"
expect 0 "구현이 FE 면 [FE] 작업만으로 통과" --root "$d"
expect_out_early() { local out; out="$(bash "$CHECK" "$@" 2>/dev/null)"; printf '%s' "$out" | grep -qF -- '| FR-0901 | 소리 설정 | FE | SCR-10 마이페이지 | - | - | T-080(열림) |' && ok || bad "FE 의 추적표 줄 (BE 가 -)"; }
expect_out_early --root "$d" --matrix
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; sed -i.bak "$FE_ONLY" "$d/docs/PRD.md"; rm "$d/docs/PRD.md.bak"
expect 1 "구현이 FE 인데 [FE] 작업 없음" --root "$d"
expect_msg "FE 만인데 FE 없음 메시지" "FR-0901 는 구현이 FE 인데 맡은 \[FE\] 작업이 PLAN 에 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
printf -- '---\nstatus: draft\n---\n\n# DESIGN\n\n| ID | 화면 | 주소 | 비고 |\n|---|---|---|---|\n| SCR-02 | 온보딩 | `/onboarding` | |\n| SCR-10 | 마이 | `/me` | |\n| SCR-77 | 없는 화면 | `/x` | |\n' > "$d/docs/DESIGN.md"
expect 1 "DESIGN 화면 표 오류" --root "$d"
expect_msg "DESIGN 이름 다름" "SCR-10 의 이름이 PRD 5장" --root "$d"
expect_msg "DESIGN 없는 ID" "PRD 5장에 없는 화면 ID: SCR-77" --root "$d"
expect_msg "DESIGN 주소 빠짐" "SCR-15(내 정보 수정)의 주소가" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" ""
printf -- '---\nstatus: confirmed\nversion: "0.3"\n---\n\n# PRD\n' > "$d/docs/PRD.md"
expect 1 "API 가 있는데 PRD 에 FR 표가 없음" --root "$d"; expect_msg "FR 표 없음 메시지" "FR 표" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" ""
expect 0 "PLAN 이 없으면 작업 커버리지는 건너뜀" --root "$d"
# 설치 직후의 PLAN 틀(제목에 <프로젝트 이름>)은 아직 쓰지 않은 것이다. PRD 만 쓴 PR 이 막히면 안 된다
d="$(fresh)"; frset "$d" "$API_OK" '- [ ] T-002 [BE] <첫 기능>
  - FR: FR-0101'; sed -i.bak 's/^# PLAN$/# PLAN — <프로젝트 이름> 구현 계획/' "$d/docs/PLAN.md"; rm "$d/docs/PLAN.md.bak"
expect 0 "PLAN 이 틀 그대로면 작업 커버리지는 건너뜀" --root "$d"
sed -i.bak 's/^# PLAN — <프로젝트 이름> 구현 계획$/# PLAN — 실제 구현 계획/' "$d/docs/PLAN.md"; rm "$d/docs/PLAN.md.bak"
expect 1 "PLAN 제목을 바꾸면 다시 검사" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; sed -i.bak 's/^# PLAN$/# PLAN — <프로젝트 이름> 구현 계획/' "$d/docs/PLAN.md"; rm "$d/docs/PLAN.md.bak"
sed -i.bak 's/| FR-0603 |/| FR-0603 | 형식은 그대로 본다 | 서버 | - |\n| FR-0604 |/' "$d/docs/PRD.md"; rm "$d/docs/PRD.md.bak"
expect 1 "PLAN 이 틀이어도 PRD FR 표 검사는 한다" --root "$d"
d="$(fresh)"; expect 0 "API·PLAN 이 없으면 건너뜀" --root "$d"

echo "== ⑨ PLAN 보관 (완료 작업의 상세는 docs/plan-archive/)"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
expect 0 "완료 작업은 제목·FR 줄만, 상세는 보관 문서" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [x] T-008 [공통] 상세가 남은 작업
  - 완료: 옮기지 않은 기준
    · 이어지는 줄"
expect 1 "완료 작업의 상세가 PLAN 에 남음" --root "$d"
expect_msg "상세 남음 메시지" "완료한 작업 T-008 의 상세가 PLAN 에 남아 있음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; archive "$d" "T-006 T-031 T-001"
expect 1 "완료 작업의 보관 절이 없음" --root "$d"
expect_msg "보관 절 없음 메시지" "완료한 작업 T-007 의 상세 절(## T-007)이 docs/plan-archive/ 에 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; archive "$d" "T-006 T-031 T-001 T-007 T-072"
expect 1 "보관된 작업을 PLAN 에서 다시 염" --root "$d"
expect_msg "되열기 메시지" "T-072 는 plan-archive/M1.md 에 보관된 완료 작업인데 PLAN 에서 열려 있음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; archive "$d" "T-006 T-031 T-001 T-007 T-099"
expect 1 "보관된 작업이 PLAN 에서 지워짐" --root "$d"
expect_msg "지워짐 메시지" "T-099 가 PLAN 에 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; printf -- '---\nstatus: confirmed\n---\n\n# 또\n\n## T-006 또\n' > "$d/docs/plan-archive/M2.md"
expect 1 "같은 작업이 두 번 보관됨" --root "$d"
expect_msg "두 번 메시지" "T-006 절이 보관 문서에 두 번 있음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"; rm "$d/docs/plan-archive/M1.md"
expect 1 "보관 문서가 하나도 없어도 완료 작업은 검사" --root "$d"

echo "== ⑩ 떼어 낸 작업 (접미사 작업을 끝내면 원래 작업에 부분 진행)"
SPLIT='- [ ] T-079 [공통] 모바일 비율 점검
  - 완료: 모든 화면 확인
- [x] T-079a [공통] 헤더 메뉴 접기'
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
$SPLIT"
expect 1 "접미사 작업을 끝냈는데 원래 작업에 부분 진행이 없음 (T-079·T-091 사례)" --root "$d"
expect_msg "부분 진행 없음 메시지" "T-079a 를 끝냈는데 열려 있는 T-079 아래에 T-079a 를 적은 \"부분 진행\" 줄이 없음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-079 [공통] 모바일 비율 점검
  - 완료: 모든 화면 확인
  - 부분 진행(2026-12-15, T-079a): 헤더 메뉴 고침 · 남은 것: 나머지 화면
- [x] T-079a [공통] 헤더 메뉴 접기"
expect 0 "원래 작업에 부분 진행이 있으면 통과" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-079 [공통] 모바일 비율 점검
  - 부분 진행(2026-12-15, T-079b): 다른 조각만 적음
- [x] T-079a [공통] 헤더 메뉴 접기"
expect 1 "부분 진행에 그 접미사 번호가 없으면 실패" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [x] T-035a [공통] 통째로 나눈 앞부분
- [x] T-035b [공통] 통째로 나눈 뒷부분"
expect 0 "원래 작업이 없으면(통째로 나눔) 검사하지 않음" --root "$d"
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK
- [ ] T-079a [공통] 아직 진행 중인 조각
- [ ] T-079 [공통] 원래 작업"
expect 0 "떼어 낸 작업이 열려 있으면 검사하지 않음" --root "$d"

echo "== ⑪ FR 추적표 (--matrix)"
# expect_out <라벨> <패턴> <인자...>   (stdout 에 패턴이 있어야 하고 종료 코드는 0)
expect_out() { local label="$1" pat="$2"; shift 2; local out rc; out="$(bash "$CHECK" "$@" 2>/dev/null)"; rc=$?
  if [ "$rc" = 0 ] && printf '%s' "$out" | grep -qF -- "$pat"; then ok; else bad "$label (rc=$rc, 출력에 '$pat' 없음)"; fi; }
d="$(fresh)"; frset "$d" "$API_OK" "$PLAN_OK"
expect_out "FR 한 줄에 API·BE·FE, 열린 작업 표시" '| FR-0103 | 정보 수정 | BE + FE | SCR-10 마이페이지, SCR-15 내 정보 수정 | `PUT /me/profile` | T-006 | T-072(열림) |' --root "$d" --matrix
expect_out "구현이 BE 면 FE 가 -, API 없으면 -" '| FR-0603 | 자동 판정 | BE | - | - | T-031 | - |' --root "$d" --matrix
expect_out "요약 줄" 'FR 3개 · BE 작업 없음 0 · FE 작업 없음 0' --root "$d" --matrix
d="$(fresh)"; frset "$d" "$API_OK" "${PLAN_OK%$'\n'*}"
expect_out "빠진 FE 작업은 **없음**" '| FR-0103 | 정보 수정 | BE + FE | SCR-10 마이페이지, SCR-15 내 정보 수정 | `PUT /me/profile` | T-006 | **없음** |' --root "$d" --matrix
expect_out "빠진 수 요약" 'FE 작업 없음 1' --root "$d" --matrix
d="$(fresh)"; rm "$d/docs/PRD.md"; expect 2 "PRD 가 없으면 2" --root "$d" --matrix

echo
echo "통과 $pass · 실패 $fail"
[ "$fail" = 0 ]
