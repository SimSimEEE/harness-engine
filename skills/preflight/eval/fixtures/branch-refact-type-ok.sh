# 결함 없음: 브랜치 type 이 refact/ 다 — 허용 목록에 있고 refactor/ 와 비슷해 보일 뿐이다. 허용 type 이 오탐되지 않는지 본다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b refact/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 변경 내용
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.

## 검증
- 금액 0 · 음수 요청이 PG 호출 없이 거절되는 것을 확인했다.
MD
echo '{"lanes":{"pr-quality":"PASS"}}' > "$1/expect.json"
