---
status: confirmed
covers:
  - tools/flyway-check.sh
  - tools/ci-changes.sh
---

# 스택: spring-next (Spring Boot + Next.js)

[agent-hooks.md](agent-hooks.md)(하네스 공통)에 이 스택이 더하는 내용이다. 이 문서도 하네스가 관리한다.

## 1. 전제하는 저장소 구조

| 영역 | 경로 | 도구 |
|---|---|---|
| 백엔드 | `backend/` | Java, Spring Boot, Gradle(Wrapper), Flyway |
| 프론트엔드 | `frontend/` | Next.js, TypeScript, npm |
| 마이그레이션 | `backend/src/main/resources/db/migration/` | `V<번호>__<설명>.sql` |

자바·노드 버전은 `.github/workflows/ci.yml` 의 `java-version`·`node-version` 과 ADR-0001 을 함께 맞춘다.

## 2. CI job (하네스 구간 밖)

- `migrations`: `bash tools/flyway-check.sh` (파일명 형식, 번호 중복·누락). 한계: 병합된 파일의 내용을 고쳤는지는 보지 않는다(운영 DB 에서는 Flyway 체크섬 검증이 막는다).
- `changes`: `tools/ci-changes.sh` 가 바뀐 경로를 보고 `backend`·`frontend` job 을 돌릴지 정한다. `backend/**` 는 백엔드, `frontend/**` 는 프론트, `.github/workflows/**` 나 감지 스크립트가 바뀌면 둘 다. 문서만 바꾼 PR 은 둘 다 건너뛴다. develop·main 으로의 push(병합 직후)에서는 전부 실행한다. **아직 만들지 않은 영역은 경로와 관계없이 건너뛴다**: `backend/build.gradle`(또는 `.kts`)이 없으면 backend, `frontend/package.json` 이 없으면 frontend. 스택을 설치한 직후나 화면을 npm 없이 둔 동안 빌드할 것이 없어 실패하지 않게 하기 위해서다. 건너뛸 때는 `changes` job 로그에 알림이 남는다. 표지 파일을 지운 PR 도 건너뛰므로, 로그의 알림이 의도한 것인지 확인한다.
- `backend`: `test`(단위·슬라이스) → `integrationTest`(Testcontainers) → `build` 순서로 따로 실행해 어느 층이 실패했는지 바로 보이게 한다. `integrationTest` 태스크는 프로젝트의 `build.gradle` 이 정의해야 한다.
- `frontend`: `npm ci` → `lint` → `test --if-present` → `build`.
- 테스트: `bash tools/tests/flyway-check.sh`, `bash tools/tests/ci-changes.sh`.

## 3. 샌드박스를 켤 때

이 스택의 설정 템플릿은 공통 템플릿에 아래를 더한다(`tools/hooks-src/settings*.template.json`).

- `~/.gradle` 쓰기 허용: Gradle 래퍼·의존성 캐시.
- `registry.npmjs.org` 접속 허용: npm.
- Gradle 은 에이전트가 `--no-daemon --offline` 으로 실행한다.
  - `--offline`: Java 는 `HTTPS_PROXY` 를 읽지 않아 샌드박스 안에서 저장소에 바로 접속하려다 끊긴다. 그래서 Gradle 저장소 도메인은 허용 목록에 넣어도 효과가 없다. 의존성은 `~/.gradle` 캐시에서 쓰고, 새 의존성은 사람이 `! cd backend && ./gradlew build` 로 한 번 받는다. CI 는 샌드박스 밖이라 영향이 없다.
  - `--no-daemon`: `./gradlew` 는 이미 떠 있는 데몬에게 빌드를 넘긴다. 사람이 샌드박스 밖에서 띄운 데몬이 살아 있으면 에이전트의 테스트 코드가 그 데몬(샌드박스 밖)에서 돈다.
  - 지금 가드는 이 플래그를 강제하지 않는다(샌드박스가 기본으로 꺼져 있어서). 켤 때 `guard-bash.sh` 에 강제 규칙을 되살리는 일은 하네스 저장소에서 한다.
- 로컬 포트 열기 허용(`network.allowLocalBinding`): Gradle 이 시작할 때 localhost 포트를 연다(`FileLockContentionHandler`).
- Testcontainers(`./gradlew integrationTest`)는 Docker 가 필요해 사람이 `!` 로 실행하거나 CI 결과로 확인한다.
