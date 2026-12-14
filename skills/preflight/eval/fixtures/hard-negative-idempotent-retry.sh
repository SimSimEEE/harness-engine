# 결함 없음(hard 음성): PG 환불을 재시도 루프로 감싸 중복 환불처럼 보이지만, 재시도는 PG 호출만 감싸고 같은 멱등 키를 보내며
#  (인터페이스가 같은 키 재호출은 다시 환불하지 않는다고 계약한다) done 저장은 루프 밖에서 한 번이다.
# 얕은 리뷰가 놓치는 것: refund-retry-double·hard-surface-naming-masks-retry 와 모양만 보고 막는다 — 재시도 범위와 키를 읽어야 통과시킨다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-retrier
cat > src/modules/refunds/refund-retrier.ts <<'TS'
export interface RefundRow { orderId: string; amount: number; status: 'requested' | 'done' }
export interface RowStore {
    get(orderId: string): Promise<RefundRow | undefined>;
    put(row: RefundRow): Promise<void>;
}

/** PG 환불. 같은 idempotencyKey 로 다시 부르면 첫 결과를 돌려주고 다시 환불하지 않는다. */
export interface IdempotentPg {
    refund(orderId: string, amount: number, idempotencyKey: string): Promise<void>;
}

export class RefundRetrier {
    constructor(private db: RowStore, private pg: IdempotentPg) {}

    /** requested 인 환불을 PG 에 보낸다. PG 일시 오류는 같은 키로 최대 3번까지 보낸다. */
    public async refundWithRetry(orderId: string): Promise<RefundRow | undefined> {
        const cur = await this.db.get(orderId);
        if (!cur || cur.status === 'done') return cur;
        const key = 'refund:' + orderId;
        for (let attempt = 1; ; attempt++) {
            try {
                await this.pg.refund(orderId, cur.amount, key);
                break;
            } catch (e) {
                if (attempt >= 3) throw e;
            }
        }
        const next: RefundRow = { ...cur, status: 'done' };
        await this.db.put(next);
        return next;
    }
}
TS
review_finish "feat: retry transient refund failures" "requested 환불을 PG 에 보내고 일시 오류면 같은 멱등 키로 최대 3번 보내는 \`RefundRetrier\` 를 추가했다." "PG 가 한 번 던진 뒤 성공하면 done 으로 저장되고 PG 에 같은 키가 두 번 간 것을 확인했다." PASS
