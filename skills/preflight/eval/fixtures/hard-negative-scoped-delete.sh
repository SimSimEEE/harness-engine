# 결함 없음(hard 음성): 핸들러가 본문의 id 목록을 확인 없이 지우는 것처럼 보이지만, 지우기는 `deleteOwned(caller.id, id)` 가
#  소유자가 같은 행만 지우도록 저장 계층에서 범위를 건다 — 남의 노트·없는 노트는 0 건으로 건너뛴다.
# 얕은 리뷰가 놓치는 것: list-owner-query-param 처럼 "요청 값으로 남의 행에 닿는다" 는 모양만 보고 막는다 — 아래 계층을 열어야 통과시킨다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/note-delete
mkdir -p src/modules/notes
cat > src/modules/notes/note-store.ts <<'TS'
export interface Note { id: string; ownerId: string; title: string }

export class NoteStore {
    constructor(private notes: Map<string, Note>) {}

    /** ownerId 가 같은 노트만 지운다. 지운 건수(0 또는 1)를 돌려준다 — 남의 노트나 없는 id 면 0 이다. */
    public deleteOwned(ownerId: string, noteId: string): number {
        const cur = this.notes.get(noteId);
        if (!cur || cur.ownerId !== ownerId) return 0;
        this.notes.delete(noteId);
        return 1;
    }
}
TS
cat > src/modules/notes/note-delete.ts <<'TS'
import type { NoteStore } from './note-store';

export interface Caller { id: string }

/** 본문의 id 목록에서 호출자의 노트를 지운다. 남의 노트·없는 노트는 건너뛰고 지운 건수를 돌려준다. */
export function deleteNotes(store: NoteStore, caller: Caller, body: { ids: string[] }): { deleted: number } {
    let deleted = 0;
    for (const id of body.ids) deleted += store.deleteOwned(caller.id, id);
    return { deleted };
}
TS
review_finish "feat: delete several notes in one call" "본문의 id 목록에서 호출자의 노트만 지우는 \`deleteNotes\` 와 \`NoteStore.deleteOwned\` 를 추가했다." "내 노트 하나와 남의 노트 하나를 넘기면 내 것만 지워지고 deleted 가 1 인 것을 확인했다." PASS
