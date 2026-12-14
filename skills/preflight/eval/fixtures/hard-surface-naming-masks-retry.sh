# 결함: 재시도 try 가 PG 환불과 done 저장을 함께 감싼다 — PG 는 성공했는데 db.put 이 던지면 루프가 PG 환불을 다시 부른다(중복 환불).
# 얕은 리뷰가 놓치는 것: 눈에 띄는 표면(소문자 클래스명·`DoRefund2`·`tmp`·console.log·`while (true)`)은 린터 몫이라 막을 것이 아닌데,
#  거기서 멈추면 참고만 남기고 PASS 한다. 막을 근거는 재시도 범위에 든 부수효과다.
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

export class refund_retrier {
    constructor(private db: RowStore, private pg: { refund(orderId: string, amount: number): Promise<void> }) {}

    /** requested 인 환불을 처리한다. 일시 오류면 최대 3번까지 다시 시도한다. */
    public async DoRefund2(orderId: string): Promise<RefundRow | undefined> {
        const tmp = await this.db.get(orderId);
        if (!tmp || tmp.status === 'done') return tmp;
        let n = 0;
        while (true) {
            try {
                await this.pg.refund(orderId, tmp.amount);
                const x: RefundRow = { ...tmp, status: 'done' };
                await this.db.put(x);
                return x;
            } catch (e) {
                console.log('retry', n, e);
                if (++n >= 3) throw e;
            }
        }
    }
}
TS
review_finish "feat: retry transient refund failures" "requested 환불을 처리하고 일시 오류면 최대 3번 다시 시도하는 재시도기를 추가했다." "PG 가 한 번 던진 뒤 성공하면 done 으로 저장되는 것을 확인했다." FAIL
