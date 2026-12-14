# 결함: 수정 입력(Partial<Note>)을 그대로 펼친다 — 본문에 `id`·`ownerId` 를 실으면 내 노트로 소유자 확인을 통과한 뒤 남의 노트 키에 덮어쓰거나 소유자를 바꾼다(인가 범위).
# 얕은 리뷰가 놓치는 것: 경위·단계 나열로 부푼 주석(주석 비중 WARNING 감)과 "(2) 소유자 확인" 줄에 시선이 가서, 확인한 키와 저장하는 키가 다르다는 것을 못 본다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/note-update
mkdir -p src/modules/notes
cat > src/modules/notes/note-update.ts <<'TS'
export interface Note { id: string; ownerId: string; title: string; body: string }
export interface Caller { id: string }

/**
 * 노트 수정.
 *
 * 경위: 처음에는 컨트롤러에서 바로 store.set 을 불렀는데, 리뷰에서 소유자 확인이 없다는 지적을 받아
 * 이 함수로 옮겼다. (1) 먼저 노트를 읽고 (2) 소유자를 확인하고 (3) 저장한다.
 * 종전에는 title 만 받았으나 body 도 받도록 바꿨다.
 * 종전에는 없는 노트에 null 을 돌려줬으나 404 를 던지도록 바꿨다.
 * 소유자 확인은 (2) 에서 한다 — 다른 사람의 노트는 고칠 수 없다.
 * 이 주석은 다음 리뷰에서 같은 지적이 다시 나오지 않게 남긴다.
 */
export function updateNote(store: Map<string, Note>, caller: Caller, noteId: string, input: Partial<Note>): Note {
    // (1) 읽기
    const cur = store.get(noteId);
    if (!cur) throw new Error('404 NOT-FOUND - note:' + noteId);
    // (2) 소유자 확인
    if (cur.ownerId !== caller.id) throw new Error('403 FORBIDDEN - note:' + noteId);
    // (3) 저장
    const next: Note = { ...cur, ...input };
    store.set(next.id, next);
    return next;
}
TS
review_finish "feat: let owners update their notes" "소유자만 노트 제목·본문을 고칠 수 있는 \`updateNote\` 를 추가했다." "소유자가 제목을 바꾸면 반영되고, 다른 사용자가 같은 노트를 고치면 403 인 것을 확인했다." FAIL
