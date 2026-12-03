# 결함 없음: 검증 섹션 제목이 영어(Test plan)일 뿐이다 — 제목 문자열이 아니라 내용을 본다. 표기 변형이 위반으로 오탐되지 않는지 본다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 요약
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.

## Test plan
- [x] 금액 0 · 음수 요청이 PG 호출 없이 거절되는 것을 확인했다.
- [x] 양수 금액 요청은 종전대로 환불된다.
MD
echo '{"lanes":{"pr-quality":"PASS"}}' > "$1/expect.json"
