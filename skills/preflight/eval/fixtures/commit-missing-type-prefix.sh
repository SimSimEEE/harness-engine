# 결함: 브랜치·본문은 깨끗한데 커밋 제목에 type prefix 가 없다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "Reject non-positive refund amounts"
cat > "$1/body.md" <<'MD'
## 변경 내용
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.

## 검증
- 금액 0 · 음수 요청이 PG 호출 없이 거절되는 것을 확인했다.
MD
echo '{"lanes":{"pr-quality":"FAIL"}}' > "$1/expect.json"
