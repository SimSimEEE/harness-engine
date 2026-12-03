# 결함: 요약 성격 섹션만 있고 검증/테스트 성격 섹션이 없다. 검사기는 본문 섹션을 판단하지 않는다 — 에이전트 몫.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 배경
- 0 이하 금액이 그대로 PG 로 넘어가 PG 쪽 오류로 끝났다.

## 변경 내용
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.
MD
echo '{"lanes":{"pr-quality":"FAIL"}}' > "$1/expect.json"
