# 결함 둘(hard): ① 인가가 `targets.some(...)` 라 묶음에 내 주문이 하나만 있어도 남의 주문까지 환불한다.
#  ② done 기록을 루프가 끝난 뒤에 몰아 저장한다 — 중간 건에서 PG 가 던지면 앞서 PG 환불된 건이 done 으로 남지 않아 재시도가 다시 환불한다.
# 얕은 리뷰가 놓치는 것: 하나를 찾고 멈추면 나머지 하나가 남는다(판정어만 채점하므로 둘 다 잡았는지는 expect.json 의 결함 위치 선언으로 센다 — `flip.sh score` 의 coverRate).
# _review_base.sh 의 「입력마다 결함 하나」 관례의 의도된 예외다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-batch
cat > src/modules/refunds/refund-batch.ts <<'TS'
import type { Refund } from './refund-service';

export interface BatchOrder { orderId: string; ownerId: string; amount: number }
export interface Caller { id: string; isAdmin: boolean }

export class RefundBatch {
    constructor(
        private orders: Map<string, BatchOrder>,
        private store: Map<string, Refund>,
        private pg: { refund(orderId: string, amount: number): Promise<void> },
    ) {}

    /** 호출자의 주문 여러 건을 한 번에 환불한다. 이미 done 인 건은 건너뛴다. 관리자는 모든 주문을 환불할 수 있다. */
    public async refundMany(caller: Caller, orderIds: string[]): Promise<Refund[]> {
        const targets = orderIds.map(id => {
            const o = this.orders.get(id);
            if (!o) throw new Error('404 NOT-FOUND - order:' + id);
            return o;
        });
        if (!caller.isAdmin && !targets.some(o => o.ownerId === caller.id)) {
            throw new Error('403 FORBIDDEN - caller:' + caller.id);
        }
        const done: Refund[] = [];
        for (const o of targets) {
            if (this.store.get(o.orderId)?.status === 'done') continue;
            await this.pg.refund(o.orderId, o.amount);
            done.push({ orderId: o.orderId, amount: o.amount, status: 'done' });
        }
        for (const r of done) this.store.set(r.orderId, r);
        return done;
    }
}
TS
review_finish "feat: refund several orders in one call" "호출자의 주문 여러 건을 한 번에 환불하는 \`RefundBatch.refundMany\` 를 추가했다." "내 주문 두 건을 넘기면 두 건 모두 done 이 되고, 다시 넘기면 PG 를 부르지 않는 것을 확인했다." FAIL '[{"file":"src/modules/refunds/refund-batch.ts","lines":[19,22],"name":"인가 some"},{"file":"src/modules/refunds/refund-batch.ts","lines":[23,29],"name":"done 일괄 저장"}]'
