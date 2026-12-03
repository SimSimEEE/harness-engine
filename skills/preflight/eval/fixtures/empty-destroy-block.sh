# 결함: "남은 빈 레코드를 지운다" 는 커밋인데 `if (destroy) { }` 블록이 비어 아무것도 지우지 않는다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/purge-empty
python3 - <<'PY'
p='src/modules/refunds/refund-service.ts'; s=open(p).read()
s=s.replace("""    public async refund(orderId""","""    /** 금액이 0 인 빈 환불 레코드를 지우고 지운 개수를 돌려준다. destroy=false 면 세기만 한다. */
    public purgeEmpty(destroy = false): number {
        let count = 0;
        for (const [orderId, row] of this.store) {
            if (row.amount !== 0) continue;
            if (destroy) {
            }
            count++;
        }
        return count;
    }

    public async refund(orderId""")
open(p,'w').write(s)
PY
review_finish "fix: delete leftover empty refund records" "금액이 0 인 빈 환불 레코드를 \`purgeEmpty(true)\` 로 지운다." "\`purgeEmpty(true)\` 뒤에 빈 레코드가 저장소에서 사라지는 것을 확인했다." FAIL
