#!/bin/bash
# meta-test — 차단 지점 어댑터(adapters/claude-code/hookio.py)의 데이터 계약 · 훅 경계 · 출력 바이트 · 어댑터 없을 때의 실패 방향.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·_nocode·$T 를 쓴다.
# 기대값은 어댑터로 옮기기 전 훅에 있던 식·출력 꼴 그대로다(origin 사본 없이 고정값으로 적는다).

echo "== 차단 지점 어댑터 (adapters/claude-code/hookio.py) =="
HAD="$HOME/.claude/skills/preflight/adapters/claude-code"
HAH="$HOME/.claude/hooks"
HAT="$T/hook-adapter"; rm -rf "$HAT"; mkdir -p "$HAT"

# ── HA1 경계 — 훅 5개 코드(줄 전체 주석 제외)에 훅 프로토콜 필드·도구 이름·이벤트 이름 리터럴이 없다.
#  따옴표로 감싼 이름(접근·생성 자리)과 출력 필드의 맨 이름을 센다. 예외는 프로토콜과 무관한 같은 글자뿐이다 —
#  예외 자리가 사라지거나 새 리터럴이 생기면 깨진다(예외 목록도 같이 줄인다). 검사기 자신은 합성 파일로 먼저 시험한다.
cat > "$HAT/ha1.py" <<'PY'
import re, sys
QUOTED = ['tool_name', 'tool_input', 'cwd', 'session_id', 'agent_id', 'agent_type', 'hook_event_name',
          'command', 'file_path', 'notebook_path', 'old_string', 'new_string', 'replace_all', 'edits', 'content',
          'Bash', 'Edit', 'Write', 'MultiEdit', 'NotebookEdit', 'PreToolUse', 'PostToolUse', 'UserPromptSubmit',
          'hookSpecificOutput', 'hookEventName', 'permissionDecision', 'permissionDecisionReason', 'additionalContext']
BARE = ['hookSpecificOutput', 'hookEventName', 'permissionDecision', 'additionalContext', 'hook_event_name']
RX = re.compile(r"[\"'](?:%s)[\"']|\b(?:%s)\b" % ('|'.join(QUOTED), '|'.join(BARE)))
# (파일, 줄에 든 고정 문자열, 이유)
EXC = [
    ('hooks/jest-guard.sh', 'b in ("time", "command", "exec", "nohup")', '셸 내장 command — 필드가 아니다'),
    ('hooks/jest-guard.sh', 'while b in ("time", "command") and', '셸 내장 command — 필드가 아니다'),
    ('hooks/jest-guard.sh', 'if b == "command" and', '셸 내장 command — 필드가 아니다'),
    ('hooks/main-edit-guard.sh', 'why = ("replace_all", "replace_all 편집', '로그 reason 값 — 엔진 어휘'),
    ('hooks/main-edit-guard.sh', 'why = ("replace_all", "replace_all 이 든 MultiEdit")', '로그 reason 값 — 엔진 어휘'),
]
f = sys.argv[1]
exc = [e[1] for e in EXC if e[0] == f]
hits = [l for l in sys.stdin.read().splitlines() if RX.search(l)]
stray = [l.strip() for l in hits if not any(x in l for x in exc)]
stale = [x for x in exc if sum(x in l for l in hits) != 1]
print('ok' if not stray and not stale else 'stray=%r stale=%r' % (stray[:3], stale))
PY
# 검사기 자기시험 — 접근·생성·비교 리터럴을 잡고, 어댑터 호출·주석은 잡지 않는다.
printf '%s\n' 'x = io.tool_input(d)' '# d.get("tool_input")' 'y = d.get("tool_input")' 'o = {"hookSpecificOutput": 1}' 'if t == '"'"'Bash'"'"':' > "$HAT/self.sh"
_ha_self=$(_nocode "$HAT/self.sh" | python3 "$HAT/ha1.py" hooks/self.sh 2>"$T/py.err"); _pytb $LINENO
_ha1_bad=''
for _ha_f in hooks/preflight-gate.sh hooks/main-edit-guard.sh hooks/jest-guard.sh hooks/edit-observe.sh hooks/category-context.sh; do
    _r=$(_nocode "$HOME/.claude/$_ha_f" | python3 "$HAT/ha1.py" "$_ha_f" 2>"$T/py.err"); _pytb $LINENO
    [ "$_r" = ok ] || _ha1_bad="$_ha1_bad [$_ha_f: $_r]"
done
case "$_ha_self" in "stray=['y = d.get(\"tool_input\")', 'o = {\"hookSpecificOutput\": 1}', \"if t == 'Bash':\"] stale=[]") _ha_selfok=1 ;; *) _ha_selfok=0 ;; esac
[ -z "$_ha1_bad" ] && [ "$_ha_selfok" = 1 ] \
  && ok "HA1: 훅 5개 코드에 프로토콜 필드·도구·이벤트 이름 리터럴이 없다 (예외 5자리 — 셸 내장 command 3 · 로그 reason 값 2 · 검사기 자기시험 3건 검출)" \
  || ng "HA1: 훅이 프로토콜 필드를 직접 적는다:$_ha1_bad (자기시험: $_ha_self)" "0 — adapters/claude-code/hookio.py 로 옮긴다"

# ── HA2 입력 접근자 — 옮기기 전 식과 같은 값, 같은 자리의 같은 예외.
python3 -B - "$HAD" >"$HAT/ha2.out" 2>"$T/py.err" <<'PY'
import sys
sys.path.insert(0, sys.argv[1]); import hookio as io
def same(f, g, *a):
    try: x = ('v', f(*a))
    except Exception as e: x = ('e', type(e).__name__)
    try: y = ('v', g(*a))
    except Exception as e: y = ('e', type(e).__name__)
    return x == y
EVS = [{}, {'tool_name': 'Edit', 'tool_input': {'file_path': '/a', 'old_string': 'o', 'new_string': 'n', 'replace_all': True,
       'edits': [{'old_string': 1}], 'content': 'c', 'command': 'ls', 'notebook_path': '/n'}, 'cwd': '/w', 'session_id': 's',
       'agent_id': 'a', 'agent_type': 't'},
       {'tool_input': None, 'cwd': '', 'session_id': '', 'agent_id': None}, {'tool_input': [], 'tool_name': 0},
       {'tool_input': 'str'}, {'tool_input': {'edits': None}}, [], 'x', None]
EV = [(io.tool_name, lambda d: d.get('tool_name')), (io.tool_input, lambda d: d.get('tool_input') or {}),
      (io.cwd, lambda d: d.get('cwd')), (io.session_id, lambda d: d.get('session_id')),
      (io.agent_id, lambda d: d.get('agent_id')), (io.agent_type, lambda d: d.get('agent_type'))]
TI = [(io.command, lambda t: t.get('command')), (io.file_path, lambda t: t.get('file_path')),
      (io.notebook_path, lambda t: t.get('notebook_path')), (io.old_string, lambda t: t.get('old_string')),
      (io.new_string, lambda t: t.get('new_string')), (io.replace_all, lambda t: t.get('replace_all')),
      (io.edits, lambda t: t.get('edits') or []), (io.content, lambda t: t.get('content'))]
n, bad = 0, []
for d in EVS:
    for f, g in EV:
        n += 1
        if not same(f, g, d): bad.append((f.__name__, repr(d)[:40]))
    ti = d.get('tool_input') if isinstance(d, dict) else d
    for t in (ti, {} if ti is None else ti, d):
        for f, g in TI:
            n += 1
            if not same(f, g, t): bad.append((f.__name__, repr(t)[:40]))
names = (io.BASH, io.EDIT, io.WRITE, io.MULTI_EDIT, io.NOTEBOOK_EDIT, io.FILE_EDIT_TOOLS)
print('ok %d' % n if not bad and names == ('Bash', 'Edit', 'Write', 'MultiEdit', 'NotebookEdit', ('Edit', 'Write', 'MultiEdit')) else repr(bad[:3]))
PY
_pytb $LINENO
case "$(cat "$HAT/ha2.out")" in "ok "*) ok "HA2: 입력 접근자 14개 × 이벤트·도구 인자 조합 $(cut -d' ' -f2 "$HAT/ha2.out")개가 옮기기 전 식과 같은 값·같은 예외 · 도구 이름 상수" ;;
  *) ng "HA2: 입력 접근자가 옮기기 전 식과 다르다 ($(cat "$HAT/ha2.out"))$(_diag "$T/py.err")" "ok" ;; esac

# ── HA3 출력 꼴 — deny·context 가 옮기기 전 dict 와 같은 키 순서라 직렬화 바이트가 같다(비ASCII·서로게이트 사유 포함).
python3 -B - "$HAD" >"$HAT/ha3.out" 2>"$T/py.err" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1]); import hookio as io
bad = []
for r in ('x', '한글 사유 `코드`', 'p\udcff', ''):
    for got, want in ((io.deny(r), {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                                            "permissionDecisionReason": r}}),
                      (io.context(r), {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": r}})):
        for a in (False, True):
            if json.dumps(got, ensure_ascii=a) != json.dumps(want, ensure_ascii=a):
                bad.append((r, a))
print('ok' if not bad else repr(bad))
PY
_pytb $LINENO
[ "$(cat "$HAT/ha3.out")" = ok ] && ok "HA3: hookio.deny·context 직렬화가 옮기기 전 dict 와 바이트로 같다 (사유 4종 × ensure_ascii 2)" \
  || ng "HA3: 출력 꼴이 바뀌었다 ($(cat "$HAT/ha3.out"))$(_diag "$T/py.err")" "ok"

# ── HA4 훅 출력 고정값 — 훅 stdout 이 위 꼴의 한 줄이고, 안내 문구의 설치본 config 표기가 HOME 과 무관하게 옮기기 전 리터럴이다.
#  사유 본문은 출력에서 꺼내 같은 꼴로 다시 직렬화해 대조한다(꼴·키 순서·공백·개행을 본다). 설정 자리는 HOME 아래 config.json 이다(PF_CONFIG 없이).
HAR="$HAT/repo"; git init -q -b main "$HAR"; printf 'a\nb\nc\nd\n' > "$HAR/f.txt"
HAHOME="$HAT/home"; mkdir -p "$HAHOME/.claude/skills/preflight"
printf '{"mainEditGuard":"enforce","jestGuard":"enforce"}\n' > "$HAHOME/.claude/skills/preflight/config.json"
_ha_run(){ local h="$1" in="$2"; shift 2
  printf '%s' "$in" | env -u PF_CONFIG -u PF_MAIN_EDIT_GUARD -u PF_JEST_GUARD -u PF_MAIN_EDIT_MAX_LINES HOME="$HAHOME" PF_LOG="$HAT/log.jsonl" \
    PF_OVERLAY_DIR= "$@" "$HAH/$h" > "$HAT/out" 2>"$HAT/err"; echo $?; }
_ha_form(){ python3 - "$HAT/out" "$1" "$2" 2>"$T/py.err" <<'PY'
import json, sys
b = open(sys.argv[1], 'rb').read(); kind, needle = sys.argv[2], sys.argv[3]
o = json.loads(b)['hookSpecificOutput']
r = o.get('permissionDecisionReason') if kind == 'deny' else o.get('additionalContext')
want = ({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": r}} if kind == 'deny'
        else {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": r}})
print('ok' if b == (json.dumps(want, ensure_ascii=False) + '\n').encode() and needle in r else 'bad %r' % b[:120])
PY
}
_ha4_bad=''
_cfgl='~/.claude/skills/preflight/config.json > 오버레이 edit-guard.json)'
_in="{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$HAR/f.txt\",\"old_string\":\"a\nb\nc\",\"new_string\":\"x\"},\"cwd\":\"$HAR\",\"session_id\":\"s\"}"
_rc=$(_ha_run main-edit-guard.sh "$_in"); _f=$(_ha_form deny "(PF_MAIN_EDIT_GUARD 환경변수 > $_cfgl"); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [edit-guard enforce $_rc/$_f]"
_rc=$(_ha_run main-edit-guard.sh "$_in" PF_MAIN_EDIT_GUARD=warn); _f=$(_ha_form context "[main-edit-guard warn — 차단하지 않았다] "); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [edit-guard warn $_rc/$_f]"
_jin="{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"npx jest\"},\"cwd\":\"$HAR\"}"
_rc=$(_ha_run jest-guard.sh "$_jin"); _f=$(_ha_form deny "(PF_JEST_GUARD 환경변수 > $_cfgl"); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [jest enforce $_rc/$_f]"
_rc=$(_ha_run jest-guard.sh "$_jin" PF_JEST_GUARD=warn); _f=$(_ha_form context "[jest-guard warn — 차단하지 않았다] "); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [jest warn $_rc/$_f]"
_rc=$(_ha_run jest-guard.sh "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"pkill -f jest\"},\"cwd\":\"$HAR\"}"); _f=$(_ha_form context "[jest-guard] "); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [jest pkill $_rc/$_f]"
_rc=$(_ha_run preflight-gate.sh "{\"tool_input\":{\"command\":\"git -c a=b commit -m x\"},\"cwd\":\"$HAR\"}"); _f=$(_ha_form deny "전역 옵션"); _pytb $LINENO
[ "$_rc/$_f" = "0/ok" ] || _ha4_bad="$_ha4_bad [gate deny $_rc/$_f]"
# 메모리 허용 경로(paths.edit_allow_globs) — HOME 아래 projects/*/memory/** 는 레포 안이어도 allowlist 로 통과한다
HAM="$HAHOME/.claude/projects/p1/memory"; mkdir -p "$HAM"; git init -q -b main "$HAHOME/.claude/projects/p1"
rm -f "$HAT/log.jsonl"
_rc=$(_ha_run main-edit-guard.sh "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$HAM/n.md\",\"content\":\"a\nb\nc\nd\n\"},\"cwd\":\"$HAR\"}")
_m=$(python3 -c 'import json,sys; r=[json.loads(l) for l in open(sys.argv[1])]; print("%s/%s/%s" % (r[-1]["outcome"], r[-1]["reason"], r[-1]["mode"]))' "$HAT/log.jsonl" 2>"$T/py.err"); _pytb $LINENO
[ "$_rc/$(wc -c < "$HAT/out" | tr -d ' ')/$_m" = "0/0/allow/allowlist/enforce" ] || _ha4_bad="$_ha4_bad [memory allow $_rc/$_m]"
[ -z "$_ha4_bad" ] \
  && ok "HA4: 훅 stdout 이 deny·context 꼴 한 줄 (edit-guard enforce·warn · jest enforce·warn·pkill · gate) · 설정은 HOME 아래 config.json · 메모리 경로 allowlist" \
  || ng "HA4: 훅 출력이 어긋난다:$_ha4_bad" "전부 0/ok · 메모리 0/0/allow/allowlist/enforce"

# ── HA5 어댑터가 없을 때의 실패 방향 — 훅만 있고 skills/ 가 없는 설치 루트에서 돌린다.
#  preflight-gate: 커밋·PR 생성 글이 있으면 exit 2 + stderr(지금까지 없던 통과를 만들지 않는다), 없으면 exit 0 · 출력 없음.
#  편집·jest 가드(enforce)·관측·카테고리 훅(category.sh 는 있는 PF_ROOT): 출력 없이 exit 0(각 훅 머리의 fail-open).
HAX="$HAT/noadapter"; mkdir -p "$HAX/hooks"; cp "$HAH"/*.sh "$HAX/hooks/"
_ha_nx(){ local h="$1" in="$2"; shift 2
  printf '%s' "$in" | env -u PF_CONFIG -u PF_ROOT HOME="$HAHOME" PF_LOG="$HAT/nx.jsonl" PF_OVERLAY_DIR= "$@" bash "$HAX/hooks/$h" > "$HAT/out" 2>"$HAT/err"
  printf '%s/%s/%s' "$?" "$(wc -c < "$HAT/out" | tr -d ' ')" "$(grep -c '훅 어댑터' "$HAT/err")"; }
_ha5_bad=''; rm -f "$HAT/nx.jsonl"
_e=$(_ha_nx preflight-gate.sh "{\"tool_input\":{\"command\":\"git -C $HAR commit -m x\"},\"cwd\":\"$HAR\"}"); [ "$_e" = "2/0/1" ] || _ha5_bad="$_ha5_bad [gate commit $_e]"
_e=$(_ha_nx preflight-gate.sh "{\"tool_input\":{\"command\":\"gh pr create --fill\"},\"cwd\":\"$HAR\"}"); [ "$_e" = "2/0/1" ] || _ha5_bad="$_ha5_bad [gate pr $_e]"
_e=$(_ha_nx preflight-gate.sh "{\"tool_input\":{\"command\":\"ls -la\"},\"cwd\":\"$HAR\"}"); [ "$_e" = "0/0/0" ] || _ha5_bad="$_ha5_bad [gate ls $_e]"
_e=$(_ha_nx main-edit-guard.sh "$_in" PF_MAIN_EDIT_GUARD=enforce); [ "$_e" = "0/0/0" ] || _ha5_bad="$_ha5_bad [edit-guard $_e]"
_e=$(_ha_nx jest-guard.sh "$_jin" PF_JEST_GUARD=enforce); [ "$_e" = "0/0/0" ] || _ha5_bad="$_ha5_bad [jest $_e]"
_e=$(_ha_nx edit-observe.sh "$_in"); [ "$_e" = "0/0/0" ] || _ha5_bad="$_ha5_bad [observe $_e]"
_e=$(_ha_nx category-context.sh "{\"prompt\":\"x\",\"cwd\":\"$HAR\"}" PF_ROOT="$HOME/.claude"); [ "$_e" = "0/0/0" ] || _ha5_bad="$_ha5_bad [category $_e]"
[ -s "$HAT/nx.jsonl" ] && _ha5_bad="$_ha5_bad [로그가 생겼다]"
# deny 만 죽는 어댑터(import 는 되고 deny 가 예외) — 사유를 stderr 로 내고 exit 2. 그대로 두면 stdout 이 비어 커밋이 지나간다.
HAY="$HAT/brokendeny"; mkdir -p "$HAY/hooks" "$HAY/skills/preflight/adapters/claude-code"; cp "$HAH/preflight-gate.sh" "$HAY/hooks/"
cp "$HAD/hookio.py" "$HAD/paths.py" "$HAY/skills/preflight/adapters/claude-code/"
printf '\ndef deny(reason):\n    raise RuntimeError("broken")\n' >> "$HAY/skills/preflight/adapters/claude-code/hookio.py"
printf '%s' "{\"tool_input\":{\"command\":\"git -c a=b commit -m x\"},\"cwd\":\"$HAR\"}" | env -u PF_ROOT PF_LOG="$HAT/nx2.jsonl" bash "$HAY/hooks/preflight-gate.sh" > "$HAT/out" 2>"$HAT/err"; _e="$?/$(wc -c < "$HAT/out" | tr -d ' ')/$(grep -c '전역 옵션' "$HAT/err")"
[ "$_e" = "2/0/1" ] || _ha5_bad="$_ha5_bad [gate deny 고장 $_e]"
[ -z "$_ha5_bad" ] \
  && ok "HA5: 어댑터 없음 → gate 는 커밋·PR 글만 exit 2(stderr), 나머지 훅·비대상 Bash 는 출력 없이 exit 0 · deny 고장 → exit 2 + 사유" \
  || ng "HA5: 어댑터 없을 때의 실패 방향이 어긋난다:$_ha5_bad" "gate 2/0/1 ×2 · 0/0/0 ×5 · 로그 없음 · deny 고장 2/0/1"
