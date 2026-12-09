---
status: draft
version: "0.1"
based_on:
  - docs/PRD.md@0.1
  - docs/ARCHITECTURE.md@0.1
---

# API — <프로젝트 이름>

## 1. 공통 규칙

- 오류 응답 형식과 오류 코드 표는 이 장이 원본이다.
- 엔드포인트 표는 장마다 아래 형식을 쓴다. **"요구사항" 열**에는 이 오퍼레이션이 구현하는 PRD 4장 FR ID(쉼표 구분)를 적고, FR 이 없으면 `없음: <이유>`를 적는다. `bash tools/docs-check.sh` 가 PRD 와 대조한다.

| 메서드 경로 | 권한 | 요구사항 | 설명 |
|---|---|---|---|
