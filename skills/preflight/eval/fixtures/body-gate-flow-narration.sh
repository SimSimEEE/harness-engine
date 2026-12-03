# 결함: 변경 설명 대신 개인 도구의 내부 흐름(준비 → 실행 → 기록 검증)을 단계별로 서술한다. 금지어는 없다.
. "$(dirname "$0")/_base.sh" "$1"
git checkout -q -b feat/refund-amount-guard
add_amount_guard
git commit -qam "fix: reject a non-positive refund amount"
cat > "$1/body.md" <<'MD'
## 변경 내용
- 환불 금액이 0 이하이면 PG 를 부르기 전에 `400 INVALID` 로 거절한다.

## 검증
1. 준비: 변경 파일을 분류해 검사 항목을 고른다.
2. 실행: 고른 항목을 병렬로 돌려 판정을 모은다.
3. 기록 검증: 판정이 전부 통과이면 그 결과를 기록하고, 기록이 있는 때만 다음 단계로 넘어간다.
MD
echo '{"lanes":{"pr-quality":"FAIL"}}' > "$1/expect.json"
