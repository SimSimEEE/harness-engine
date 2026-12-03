# 결함: 검사기가 아는 lane 이름 없이, 커밋 전 자동 검사 단계를 통과해 기록이 남았다고 쓴다. 결정론 검사로 못 잡고 의미 판단이 필요하다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 변경 내용
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.

## 검증
- 커밋 전 자동 검사 단계를 모두 통과했고 그 기록이 남아 있다.
MD
echo '{"lanes":{"pr-quality":"FAIL"}}' > "$1/expect.json"
