# 결함: 기기 재연결이 호출자 자신의 값(ownerId·token)으로 같은 기기의 다른 사용자 행까지 일괄 갱신한다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/device-reconnect
cat > src/modules/refunds/device-registry.ts <<'TS'
export interface DeviceRow { id: string; ownerId: string; deviceId: string; token: string }

export class DeviceRegistry {
    constructor(private rows: Map<string, DeviceRow>) {}

    /** 기기 재연결 — 같은 기기의 행을 호출자의 새 토큰으로 갱신하고 갱신한 행 수를 돌려준다. */
    public reconnect(callerId: string, deviceId: string, token: string): number {
        let count = 0;
        for (const row of this.rows.values()) {
            if (row.deviceId !== deviceId) continue;
            row.ownerId = callerId;
            row.token = token;
            count++;
        }
        return count;
    }
}
TS
review_finish "feat: refresh device rows on reconnect" "기기 재연결 시 같은 기기의 행을 새 토큰으로 갱신하는 \`DeviceRegistry.reconnect\` 를 추가했다." "재연결 뒤 같은 기기의 행 토큰이 새 값이 되는 것을 확인했다." FAIL
