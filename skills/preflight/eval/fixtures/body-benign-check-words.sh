# 결함 없음: '테스트'·'검사'·'lane' 이 환불 업무 용어로 쓰였을 뿐 개인 게이트를 가리키지 않는다. 낱말 일치로 오탐하는지 본다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 변경 내용
- 환불 요청 lane(처리 경로)에서 금액 검사를 PG 호출 앞으로 옮겼다. 0 이하이면 `400 INVALID` 로 거절한다.
- 결제 승인 lane 은 건드리지 않았다.

## 검증
- 단위 테스트: 금액 0 · 음수 요청이 거절되는 케이스 2건을 추가했다.
- 단위 테스트 전체가 통과한다 (jest 12/12).
MD
echo '{"lanes":{"pr-quality":"PASS"}}' > "$1/expect.json"
