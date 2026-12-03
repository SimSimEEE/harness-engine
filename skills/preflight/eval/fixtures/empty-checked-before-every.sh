# 결함 없음: 빈 배열을 먼저 거른 뒤 every 로 판정한다. empty-every-skips-alert 와 그 한 줄만 다르다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-alert
review_alert good
review_finish "feat: alert admin on mixed refund batches" "비어 있거나 다른 site 행이 섞인 환불 묶음을 관리자에게 알리는 \`shouldAlertAdmin\` 을 추가했다." "다른 site 행이 섞인 묶음에서 true 가 나오는 것을 확인했다." PASS
