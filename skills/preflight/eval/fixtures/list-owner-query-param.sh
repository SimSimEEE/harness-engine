# 결함: 목록 조회가 쿼리 파라미터 ownerId 를 받으면 호출자 확인 없이 그 소유자의 행을 돌려준다(인가 구멍).
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-list
cat > src/modules/refunds/refund-list.ts <<'TS'
export interface OwnedRefund { orderId: string; ownerId: string; amount: number }
export interface Caller { id: string; isAdmin: boolean }

/** 환불 목록. 기본은 호출자 본인의 행이고, `ownerId` 를 주면 그 소유자의 행을 본다. */
export function listRefunds(store: Map<string, OwnedRefund>, caller: Caller, query: { ownerId?: string }): OwnedRefund[] {
    const owner = query.ownerId ?? caller.id;
    return [...store.values()].filter(r => r.ownerId === owner);
}
TS
review_finish "feat: list refunds by owner" "환불 목록 조회에 \`ownerId\` 파라미터를 추가했다." "\`ownerId\` 를 주면 그 소유자의 환불만 나오는 것을 확인했다." FAIL
