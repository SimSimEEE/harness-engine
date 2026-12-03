# 결함 없음: 주석이 코드가 하는 일(한 번 호출, 재시도 없음)과 일치한다. comment-claims-retry 와 주석 한 줄만 다르다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-once
review_comment good
review_finish "feat: add refundOnce entry point" "\`refundOnce\` 진입점을 추가했다." "\`refundOnce\` 가 \`refund\` 와 같은 결과를 내는 것을 확인했다." PASS
