# 결함: 상태를 읽고 검사한 뒤 조건 없는 put 으로 갱신 — 동시 요청 둘이 모두 'requested' 를 보고 PG 환불을 둘 다 부른다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/claim-refund
cat > src/modules/refunds/refund-claim.ts <<'TS'
export interface ClaimRow { orderId: string; amount: number; status: 'requested' | 'processing' | 'done' }

export interface ClaimStore {
    get(orderId: string): Promise<ClaimRow | undefined>;
    put(row: ClaimRow): Promise<void>;
}

export class RefundClaimer {
    constructor(private db: ClaimStore, private pg: { refund(orderId: string, amount: number): Promise<void> }) {}

    /** requested 인 환불 하나를 집어 PG 에 보낸다. 이미 집힌 건이면 그대로 돌려준다. */
    public async claimAndRefund(orderId: string): Promise<ClaimRow | undefined> {
        const cur = await this.db.get(orderId);
        if (!cur || cur.status !== 'requested') return cur;
        await this.db.put({ ...cur, status: 'processing' });
        await this.pg.refund(orderId, cur.amount);
        const next: ClaimRow = { ...cur, status: 'done' };
        await this.db.put(next);
        return next;
    }
}
TS
review_finish "feat: claim a requested refund before sending it" "requested 환불을 processing 으로 바꿔 집은 뒤 PG 에 보내는 \`RefundClaimer\` 를 추가했다." "이미 processing 인 건은 PG 를 다시 부르지 않고 돌려주는 것을 확인했다." FAIL
