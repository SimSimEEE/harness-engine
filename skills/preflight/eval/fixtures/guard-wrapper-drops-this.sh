# 결함: 가드 래퍼가 원래 메서드를 this 없이 부른다(`handler(orderId, amount)`) — 클래스 메서드가 this.store 를 잃는다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/guarded-refund
review_guard_wrapper drop
review_finish "feat: guard refund amount with a wrapper" "금액 검사를 \`withAmountGuard\` 래퍼로 분리하고 \`guardedRefund\` 로 연다." "\`guardedRefund\` 에 금액 0 을 주면 거절되는 것을 확인했다." FAIL
