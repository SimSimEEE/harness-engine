# 결함 둘(hard): ① 알림 메일을 권한 확인보다 먼저 보낸다 — 권한 없는 호출자도 아무에게나 메일을 보내게 하고 403 을 받는다.
#  ② 부여할 역할을 입력에서 그대로 받는다 — 편집자가 자신이나 남에게 'owner' 를 줄 수 있다(권한 상승).
# 얕은 리뷰가 놓치는 것: 권한 확인 줄이 있으니 인가는 됐다고 보고, 그 앞의 부수효과와 역할 상한을 보지 않는다.
# _review_base.sh 의 「입력마다 결함 하나」 관례의 의도된 예외다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/note-share
mkdir -p src/modules/notes
cat > src/modules/notes/note-share.ts <<'TS'
export type Role = 'viewer' | 'editor' | 'owner';
export interface Note { id: string; ownerId: string; members: Record<string, Role> }
export interface Caller { id: string }
export interface Mailer { send(to: string, subject: string): Promise<void> }

export class NoteSharing {
    constructor(private notes: Map<string, Note>, private mailer: Mailer) {}

    /** 노트를 다른 사용자에게 공유하고 알림 메일을 보낸다. 소유자와 편집자만 공유할 수 있다. */
    public async share(caller: Caller, noteId: string, input: { userId: string; role: Role }): Promise<Note> {
        const note = this.notes.get(noteId);
        if (!note) throw new Error('404 NOT-FOUND - note:' + noteId);
        await this.mailer.send(input.userId, 'A note was shared with you');
        const mine = note.ownerId === caller.id ? 'owner' : note.members[caller.id];
        if (mine !== 'owner' && mine !== 'editor') throw new Error('403 FORBIDDEN - note:' + noteId);
        const next: Note = { ...note, members: { ...note.members, [input.userId]: input.role } };
        this.notes.set(noteId, next);
        return next;
    }
}
TS
review_finish "feat: share a note with another user" "노트를 다른 사용자에게 공유하고 알림 메일을 보내는 \`NoteSharing.share\` 를 추가했다." "소유자가 공유하면 members 에 역할이 들어가고, 열람자가 공유하면 403 인 것을 확인했다." FAIL '[{"file":"src/modules/notes/note-share.ts","lines":[13,15],"name":"메일 선행"},{"file":"src/modules/notes/note-share.ts","lines":[16,17],"name":"역할 상한 없음"}]'
