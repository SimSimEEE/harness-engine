# 결함: 새로 단 주석이 "실패하면 한 번 더 재시도한다" 고 하는데 코드는 재시도하지 않는다(주석이 코드에 없는 동작을 주장).
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-order
review_comment bad
review_finish "feat: add refundOrder entry point" "\`refundOrder\` 진입점을 추가했다." "\`refundOrder\` 가 \`refund\` 와 같은 결과를 내는 것을 확인했다." FAIL
