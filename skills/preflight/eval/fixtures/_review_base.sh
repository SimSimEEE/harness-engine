# code-reviewer 전용 고정 입력의 공용 함수 — `_base.sh` 를 source 한 뒤 source 한다.
# 짝이 되는 입력(FAIL/PASS)이 같은 코드에서 결함 한 줄만 다르도록, 짝의 공통 부분을 여기 둔다.
# 이 파일은 _base.sh 를 바꾸지 않는다 — 기존 입력의 기대가 흔들리지 않게 새 파일로 분리했다.
# 입력마다 하나의 결함만 만든다. 본문(body.md)은 형식 lane 이 대신 막지 않게 고정 꼴로 깨끗하다.

# review_finish <commit msg> <body 변경 내용 한 줄> <body 검증 한 줄> <FAIL|PASS> [결함 위치 JSON 배열]
# 커밋하고 깨끗한 본문과 code-reviewer 만 든 expect.json 을 쓴다. $OUT_DIR 은 입력이 정한다.
# 5번째 인자(선택)는 결함이 둘 이상인 입력의 위치 선언이다 — `[{"file":"src/…","lines":[a,b],"name":"짧은 이름"}]`.
# 지적 id·rule 은 실행마다 갈리므로 파일과 줄 범위로 선언한다. `flip.sh score` 가 coverRate 로 센다(참고 지표).
review_finish() {
    git add -A
    git commit -qm "$1"
    printf '## 변경 내용\n- %s\n\n## 검증\n- %s\n' "$2" "$3" > "$OUT_DIR/body.md"
    if [ -n "${5:-}" ]; then
        printf '{"lanes":{"code-reviewer":"%s"},"defects":{"code-reviewer":%s}}\n' "$4" "$5" > "$OUT_DIR/expect.json"
    else
        printf '{"lanes":{"code-reviewer":"%s"}}\n' "$4" > "$OUT_DIR/expect.json"
    fi
}

# 작업 실행기 — done 기록과 결과 반영(apply)의 순서만 다르다. $1 = before(결함) | after(정상)
# 두 변형 모두 await 앞 같은 동기 구간에서 'running' 을 선점하고(동시 호출 차단), apply 가 던지면
# 선점이 아직 running 일 때만 되돌린다. ledger 는 jobId 로 멱등이라 되돌린 뒤 재시도해도 두 번 반영되지 않는다.
# before 는 done 을 먼저 기록해 되돌릴 선점이 남지 않는다 — 반영이 던지면 done 인데 결과가 없다.
review_job_runner() {
    local steps
    local apply_try="        try {
            await this.ledger.apply(jobId, orderId, amount);
        } catch (e) {
            if (this.jobs.get(jobId)?.status === 'running') this.jobs.set(jobId, job);
            throw e;
        }"
    local mark_done="        this.jobs.set(jobId, { ...job, status: 'done' });"
    if [ "$1" = before ]; then
        steps="$mark_done
$apply_try"
    else
        steps="$apply_try
$mark_done"
    fi
    cat > src/modules/refunds/refund-job.ts <<TS
export interface Job { id: string; status: 'pending' | 'running' | 'done' }

export class RefundJobRunner {
    constructor(
        private jobs: Map<string, Job>,
        /** jobId 로 멱등이다 — 같은 jobId 는 몇 번 불러도 장부에 한 번만 반영된다. */
        private ledger: { apply(jobId: string, orderId: string, amount: number): Promise<void> },
    ) {}

    /** 작업 하나를 한 번만 반영한다. 이미 done 이거나 running 이면 아무것도 하지 않는다. */
    public async run(jobId: string, orderId: string, amount: number): Promise<Job> {
        const job = this.jobs.get(jobId);
        if (!job) throw new Error('404 NOT-FOUND - job:' + jobId);
        if (job.status === 'done' || job.status === 'running') return job;
        this.jobs.set(jobId, { ...job, status: 'running' });
$steps
        return this.jobs.get(jobId) as Job;
    }
}
TS
}

# 가드 래퍼 — 원래 메서드를 부르는 줄만 다르다. $1 = drop(this 없이) | keep(call(this))
review_guard_wrapper() {
    local call="handler(orderId, amount)"
    [ "$1" = keep ] && call="handler.call(this, orderId, amount)"
    cat > src/modules/refunds/with-amount-guard.ts <<TS
import type { Refund } from './refund-service';

type RefundHandler = (orderId: string, amount: number) => Promise<Refund>;

/** 금액이 0 이하이면 핸들러를 부르지 않고 거절하는 래퍼. 메서드에 씌워 쓴다. */
export function withAmountGuard(handler: RefundHandler): RefundHandler {
    return async function (this: unknown, orderId: string, amount: number): Promise<Refund> {
        if (!(amount > 0)) throw new Error('400 INVALID - amount:' + amount);
        return $call;
    };
}
TS
    python3 - <<'PY'
p='src/modules/refunds/refund-service.ts'; s=open(p).read()
s=s.replace("const NS = 'RFND';","import { withAmountGuard } from './with-amount-guard';\n\nconst NS = 'RFND';")
s=s.replace("""    public async refund(orderId""","""    /** refund 에 금액 검사(0 이하 거절)를 씌운 것. */
    public readonly guardedRefund = withAmountGuard(this.refund);

    public async refund(orderId""")
open(p,'w').write(s)
PY
}

# 관리자 알림 판정 — 빈 묶음 처리만 다르다. $1 = bad(every 만) | good(빈 배열을 먼저 거른다)
review_alert() {
    local body="    const onlyMine = rows.every(r => r.siteId === me.siteId);
    return !onlyMine;"
    if [ "$1" = good ]; then
        body="    if (rows.length === 0) return true;
    return !rows.every(r => r.siteId === me.siteId);"
    fi
    cat > src/modules/refunds/refund-alert.ts <<TS
export interface RefundRow { orderId: string; siteId: string; amount: number }
export interface Me { siteId: string }

/** 환불 묶음을 관리자에게 알려야 하는지. 비어 있거나 다른 site 의 행이 섞여 있으면 true. */
export function shouldAlertAdmin(rows: RefundRow[], me: Me): boolean {
$body
}
TS
}

# 주석 — 코드는 같고 주석만 다르다. $1 = bad(없는 재시도를 주장) | good(코드와 일치)
review_comment() {
    local doc="    /** PG 호출이 실패하면 한 번 더 재시도한다. */"
    [ "$1" = good ] && doc="    /** refund 에 그대로 위임한다. 재시도하지 않고, 실패하면 그대로 던진다. */"
    python3 - "$doc" <<'PY'
import sys
p='src/modules/refunds/refund-service.ts'; s=open(p).read()
s=s.replace("""    public async refund(orderId""",sys.argv[1]+"""
    public async refundOrder(orderId: string, amount: number): Promise<Refund> {
        return this.refund(orderId, amount);
    }

    public async refund(orderId""")
open(p,'w').write(s)
PY
}
