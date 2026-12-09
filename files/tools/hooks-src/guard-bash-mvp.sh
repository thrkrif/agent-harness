#!/usr/bin/env bash
# [MVP 모드] guard-bash.sh 를 MVP 모드로 실행한다 (gh pr merge 허용, --admin 차단).
# 규칙은 guard-bash.sh 한 곳에만 둔다. 이 파일에는 규칙을 넣지 않는다.
# 모드는 guard-bash.sh 가 실행된 파일 이름($0 = 이 파일)으로 판단한다.
. "$(cd "$(dirname "$0")" && pwd)/guard-bash.sh"
