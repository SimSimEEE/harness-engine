#!/bin/bash
# meta-test — 증거 어댑터(adapters/claude-code/transcript.py)의 데이터 계약과 코어 경계.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·noccE·$T 를 쓴다.
# 전사는 전부 합성이다 — Claude Code 세션 jsonl 의 필드 구조(type·timestamp·version·message.role·model·content[] 블록·
#  toolUseResult)만 흉내 낸다. 기대값은 어댑터 머리의 데이터 계약 표다.

echo "== 증거 어댑터 (adapters/claude-code/transcript.py) =="
EAD="$HOME/.claude/skills/preflight/adapters/claude-code"
EAT="$T/ead"; rm -rf "$EAT"; mkdir -p "$EAT"

# ── EA1 events — 행 → 이벤트 열(meta·call·result, primary, texts, structured), 깨진 행·객체 아닌 행은 건너뛴다
python3 -B - "$EAD" "$EAT" <<'PY' >"$EAT/ea1.out" 2>"$T/py.err"
import json, os, sys
sys.path.insert(0, sys.argv[1]); import transcript as tx
p = os.path.join(sys.argv[2], 'a.jsonl')
rows = [
    {'type': 'user', 'timestamp': 't0', 'version': '9.9.9', 'message': {'role': 'user', 'content': 'prompt'}},
    {'type': 'assistant', 'timestamp': 't1', 'message': {'role': 'assistant', 'model': 'm-1', 'content': [
        {'type': 'text', 'text': 'x'},
        {'type': 'tool_use', 'id': 'u1', 'name': 'Bash', 'input': {'command': 'echo 1'}},
        {'type': 'tool_use', 'id': 'u2', 'name': 'mcp__s__StructuredOutput', 'input': {'lane': 'L', 'verdict': 'PASS'}}]}},
    {'type': 'user', 'timestamp': 't2', 'toolUseResult': {'backgroundTaskId': 'b1'}, 'message': {'role': 'user', 'content': [
        {'type': 'tool_result', 'tool_use_id': 'u1', 'content': [{'type': 'text', 'text': 'Exit code 1'}, {'type': 'image'}, {'type': 'text'}],
         'is_error': True}]}},
    {'type': 'user', 'timestamp': 't3', 'toolUseResult': 'not-a-dict', 'message': {'role': 'user', 'content': [
        {'type': 'tool_result', 'tool_use_id': 'u2', 'content': 'ok'}]}},
    {'type': 'api-request-blob', 'timestamp': 't4', 'message': {'role': 'user', 'content': [
        {'type': 'tool_use', 'id': 'u1', 'name': 'Bash', 'input': {'command': 'echo 1'}},
        {'type': 'tool_result', 'tool_use_id': 'u1', 'content': 7}]}},
    {'type': 'assistant', 'message': {'role': 'assistant', 'model': '', 'content': 'plain'}},
]
with open(p, 'w') as f:
    f.write('not json\n')
    f.write('[1, 2]\n')
    for r in rows: f.write(json.dumps(r) + '\n')
got = list(tx.events(p))
want = [
    {'kind': 'meta', 'version': '9.9.9', 'model': None},
    {'kind': 'meta', 'version': None, 'model': 'm-1'},
    {'kind': 'call', 'id': 'u1', 'ts': 't1', 'tool': 'Bash', 'input': {'command': 'echo 1'}, 'primary': True},
    {'kind': 'call', 'id': 'u2', 'ts': 't1', 'tool': 'mcp__s__StructuredOutput', 'input': {'lane': 'L', 'verdict': 'PASS'}, 'primary': True},
    {'kind': 'result', 'id': 'u1', 'ts': 't2', 'isError': True, 'texts': ['Exit code 1', ''], 'structured': {'backgroundTaskId': 'b1'}, 'primary': True},
    {'kind': 'result', 'id': 'u2', 'ts': 't3', 'isError': False, 'texts': ['ok'], 'structured': None, 'primary': True},
    {'kind': 'call', 'id': 'u1', 'ts': 't4', 'tool': 'Bash', 'input': {'command': 'echo 1'}, 'primary': False},
    {'kind': 'result', 'id': 'u1', 'ts': 't4', 'isError': False, 'texts': [], 'structured': None, 'primary': False},
]
# 두 읽기 방식은 줄 구분자가 없는 전사에서 같은 열을 낸다
same = got == list(tx.events(p, splitlines=True))
# keep_line 이 거짓인 줄은 파싱하지 않는다
kept = [e['id'] for e in tx.events(p, keep_line=lambda ln: '"t3"' in ln)]
print(json.dumps({'eq': got == want, 'same': same, 'kept': kept, 'got': got if got != want else None}, ensure_ascii=False))
PY
_pytb $LINENO
[ "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["eq"], d["same"], d["kept"])' "$EAT/ea1.out" 2>"$T/py.err")" = "True True ['u2']" ] \
  && ok "EA1: events 가 행을 계약대로 정규화한다 (meta·call·result·primary·texts·structured, 깨진 행 건너뜀, keep_line)" \
  || ng "EA1: events 출력이 계약과 다르다$(_diag "$EAT/ea1.out")" "eq True · splitlines 와 같음 · keep_line 이 t3 행만"

# ── EA2 splitlines=True — receipt.sh lane 스캔이 써 온 읽기: 줄 구분자(U+2028)가 든 행은 갈려 건너뛰고, '\n' 읽기는 받는다
python3 -B - "$EAD" "$EAT" <<'PY' >"$EAT/ea2.out" 2>"$T/py.err"
import os, sys
sys.path.insert(0, sys.argv[1]); import transcript as tx
p = os.path.join(sys.argv[2], 'ls.jsonl')
with open(p, 'w', encoding='utf-8') as f:
    f.write('{"type":"assistant","timestamp":"t","message":{"role":"assistant","content":[{"type":"tool_use","id":"z","name":"Bash","input":{"command":"a b"}}]}}\n')
print(len(list(tx.events(p, splitlines=True))), len(list(tx.events(p))))
PY
_pytb $LINENO
[ "$(cat "$EAT/ea2.out")" = "0 1" ] \
  && ok "EA2: splitlines 읽기는 줄 구분자가 든 행을 건너뛰고 '\\n' 읽기는 받는다 (기존 두 읽기 그대로)" \
  || ng "EA2: 두 읽기 방식의 차이가 바뀌었다 ($(cat "$EAT/ea2.out"))" "0 1"

# ── EA3 runtime_inputs — 첫 응답 전 user 행만, 요청 사본 행 제외, text 블록은 '\n' 으로 잇는다
python3 -B - "$EAD" "$EAT" <<'PY' >"$EAT/ea3.out" 2>"$T/py.err"
import json, os, sys
sys.path.insert(0, sys.argv[1]); import transcript as tx
p = os.path.join(sys.argv[2], 'in.jsonl')
rows = [
    {'type': 'user', 'message': {'role': 'user', 'content': 'relay'}},
    {'type': 'api-request-blob', 'message': {'role': 'user', 'content': 'copy of prompt'}},
    {'type': 'user', 'message': {'role': 'user', 'content': [{'type': 'text', 'text': 'p1'}, {'type': 'image'}, {'type': 'text', 'text': 'p2'}]}},
    {'type': 'user', 'message': 'not-a-dict'},
    {'type': 'user', 'message': {'role': 'user', 'content': [{'type': 'tool_result', 'tool_use_id': 'x', 'content': 'after'}]}},
    {'type': 'user', 'message': {'role': 'user', 'content': 'after first response'}},
]
with open(p, 'w') as f:
    for r in rows: f.write(json.dumps(r) + '\n')
q = os.path.join(sys.argv[2], 'in2.jsonl')
with open(q, 'w') as f:
    f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': 'a'}}) + '\n')
    f.write(json.dumps({'type': 'assistant', 'message': {'role': 'assistant', 'content': 'r'}}) + '\n')
    f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': 'b'}}) + '\n')
print(json.dumps([tx.runtime_inputs(p), tx.runtime_inputs(q)]))
PY
_pytb $LINENO
[ "$(cat "$EAT/ea3.out")" = '[["relay", "p1\np2"], ["a"]]' ] \
  && ok "EA3: runtime_inputs 가 첫 응답 전 user 행만 낸다 (요청 사본 제외 · text 블록 '\\n' 이음)" \
  || ng "EA3: runtime_inputs 출력이 계약과 다르다 ($(cat "$EAT/ea3.out"))" '[["relay", "p1\np2"], ["a"]]'

# ── EA4 자리 — 루트(CLAUDE_CONFIG_DIR) · 표식으로 wf 디렉터리 · 세션 전사 · 최근 전사 탐색(얕게·깊게·제외·나이)
CLAUDE_CONFIG_DIR="$EAT/cfg" python3 -B - "$EAD" "$EAT/cfg" <<'PY' >"$EAT/ea4.out" 2>"$T/py.err"
import json, os, sys, time
sys.path.insert(0, sys.argv[1]); import transcript as tx
R = os.path.join(sys.argv[2], 'projects')
def w(rel, body, age=0):
    p = os.path.join(R, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, 'w').write(body)
    if age: t = time.time() - age; os.utime(p, (t, t))
    return p
main = w('p/s.jsonl', 'NEEDLE')
sa = w('p/s/subagents/agent-a.jsonl', 'NEEDLE')
wf1 = w('p/s/subagents/workflows/wf_1/agent-b.jsonl', 'MARK')
w('p/s/subagents/workflows/wf_1/agent-c.jsonl', 'MARK')
w('p/s/subagents/workflows/wf_2/agent-d.jsonl', 'MARK', age=7 * 3600)
w('p/s/subagents/workflows/wf_3/journal.jsonl', 'MARK')
w('q/old.jsonl', 'NEEDLE', age=7 * 3600)
wfd = os.path.dirname(wf1)
r = {
    'root': tx.projects_root() == R,
    'wf': tx.workflow_dirs_with(b'MARK', 6 * 3600) == [wfd],
    'agents': sorted(os.path.basename(x) for x in tx.agent_transcripts(wfd)) == ['agent-b.jsonl', 'agent-c.jsonl'],
    'session': tx.session_transcripts(wfd) == [os.path.realpath(main), os.path.realpath(sa)],   # wf 디렉터리 실경로 기준
    'notwf': tx.session_transcripts(os.path.dirname(sa)) == [],
    'shallow': tx.recent_transcripts_with(b'NEEDLE', 6 * 3600) == [main],
    'deep': sorted(tx.recent_transcripts_with(b'NEEDLE', 6 * 3600, deep=True)) == sorted([main, sa]),
    'exclude': tx.recent_transcripts_with(b'NEEDLE', 6 * 3600, deep=True, exclude={os.path.realpath(main)}) == [sa],
}
print(json.dumps(r))
PY
_pytb $LINENO
[ "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(sorted(k for k,v in d.items() if not v) or "all")' "$EAT/ea4.out" 2>"$T/py.err")" = "all" ] \
  && ok "EA4: 전사 자리 함수가 계약대로 찾는다 (루트 · 표식 wf · 세션 전사 · 최근 탐색 얕게/깊게/제외/6시간)" \
  || ng "EA4: 전사 자리 함수가 어긋난다 ($(cat "$EAT/ea4.out"))" "모든 항목 true"

# ── EA5 경계 — 코어는 전사 형식을 직접 읽지 않는다. 줄 전체 주석의 언급은 허용한다(lib.sh _nocode 기준).
for _ea_f in receipt.sh tests-evidence.py; do
    _ea_n=$(noccE "$HOME/.claude/skills/preflight/$_ea_f" "agent-\\*\\.jsonl|['\"]tool_use['\"]|['\"]tool_result['\"]|toolUseResult")
    [ "$_ea_n" = 0 ] \
      && ok "EA5: $_ea_f 코드에 전사 형식 리터럴(agent-*.jsonl · 'tool_use' · 'tool_result' · toolUseResult)이 없다" \
      || ng "EA5: $_ea_f 코드가 전사 형식을 직접 읽는다 ($_ea_n 곳)" "0 — adapters/claude-code/transcript.py 로 옮긴다"
done
