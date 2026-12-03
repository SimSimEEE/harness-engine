#!/bin/bash
# meta-test — 결정론 테스트 실행의 증거 검증(receipt.sh record 의 tests-evidence.py). 아직 게이트가 표시를 만들지 않는다 —
#  lanes 의 test-runner 항목에 `via: run-tests` 표시를 손으로 달아 기록 단계만 본다.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$R·$CL·$G 를 쓴다. 순서의 정본은 meta-test.sh 머리말이다.
# 전사는 전부 합성이다 — Claude Code 세션 jsonl 의 꼴(상위 type assistant 의 tool_use · user 의 tool_result · timestamp ·
#  toolUseResult 의 backgroundTaskId·persistedOutputPath)만 따른다. 근거는 DECISIONS.md 2026-12-01 「결정론 테스트 실행의 증거」.

echo "== 결정론 테스트 실행의 증거 (receipt.sh record · tests-evidence.py) =="
TE="$T/tev"; rm -rf "$TE"; mkdir -p "$TE"
TEV="$HOME/.claude/skills/preflight/tests-evidence.py"
# 픽스처: shell-tool 카테고리 레포(skills/·hooks/)에서 skills/ 아래 스크립트를 스테이징한다 — test-runner 가 골라지고 회귀 명령(meta-test)이 정해진다.
mkdir -p "$TE/r"; git -C "$TE/r" init -q -b main; git -C "$TE/r" config user.email t@t; git -C "$TE/r" config user.name t
mkdir -p "$TE/r/skills/preflight" "$TE/r/hooks"; printf 'base\n' > "$TE/r/a.txt"
: > "$TE/r/skills/preflight/meta-test.sh"; : > "$TE/r/hooks/preflight-gate.sh"
git -C "$TE/r" add -A; git -C "$TE/r" "$G" -qm init
printf 'echo hi\n' > "$TE/r/skills/preflight/x.sh"; git -C "$TE/r" add -A
TEGD=$(git -C "$TE/r" rev-parse --absolute-git-dir)
tecls(){ "$CL" "$TE/r" "$G" > "$TE/cls.json" 2>"$TE/cls.err"; }
tecls
TEN=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runNonce"])' "$TE/cls.json" 2>"$T/py.err"); _pytb $LINENO
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if "test-runner" in d["selected"] and d["laneMeta"]["test-runner"].get("suites") else 1)' "$TE/cls.json" 2>"$T/py.err" \
  && ok "TE-0: 픽스처 분류가 test-runner 와 회귀 명령을 고른다" \
  || ng "TE-0: 픽스처 분류에 test-runner·회귀 명령이 없다$(_diag "$TE/cls.err")" "selected 에 test-runner · suites 1개 이상"

# 정본 명령·결과 자리 — 기록 단계와 같은 함수(tests-evidence.py cmds)에서 받는다.
tecmd(){ python3 "$TEV" cmds "$TE/r" "$1" | python3 -c "import json,sys; print(json.load(sys.stdin)[sys.argv[1]])" "$2" 2>"$T/py.err"; _pytb $LINENO; }
# 결과 합성: <nonce> <status> [suites 를 비울지 1] — start 가 남기는 분류 사본(classification.json)과 result.json 을 쓰고 sha256 을 낸다.
teres(){ local d; d=$(tecmd "$1" resultDir); mkdir -p "$d"; cp "$TEGD/claude-preflight.classify.json" "$d/classification.json"
  python3 - "$d" "$2" "${3:-}" <<'PY' 2>"$T/py.err"
import hashlib, json, os, sys
d, st, nosuite = sys.argv[1], sys.argv[2], sys.argv[3] == '1'
raw = open(os.path.join(d, 'classification.json'), 'rb').read(); cls = json.loads(raw)
suites = [] if nosuite else [{'name': s['name'], 'marker': s.get('marker'), 'cmd': s.get('cmd'), 'exit': 0 if st == 'PASS' else 1,
                              'summary': '통과 3 / 실패 0'} for s in cls['laneMeta']['test-runner']['suites']]
res = {'runNonce': cls['runNonce'], 'classificationSha256': hashlib.sha256(raw).hexdigest(), 'tree': cls['snapshot']['tree'],
       'baselineTree': None, 'startedAt': None, 'finishedAt': None, 'suites': suites, 'checks': {}, 'mutations': None,
       'inventory': [], 'runner': {'kind': 'none', 'basis': 'tscOnly'}, 'status': st,
       'findings': [] if st == 'PASS' else [{'rule': 'regression-suite', 'file': 'x.sh', 'symbol': '', 'blocking': True, 'summary': 'x'}]}
b = json.dumps(res, sort_keys=True, indent=1).encode() + b'\n'
open(os.path.join(d, 'result.json'), 'wb').write(b)
print(hashlib.sha256(b).hexdigest())
PY
  _pytb $LINENO; }
# 전사 합성: <jsonl 경로> <nonce> <꼴> [sha] — 꼴: normal · echo · persisted · background · tamper · none(프롬프트만)
#  시각은 지금보다 앞이다(start 90초 전, 완료 60초 전). 기록 시각보다 뒤면 tests-stale 이다.
tetx(){ python3 - "$1" "$2" "$3" "${4:-}" "$(tecmd "$2" start)" "$(tecmd "$2" wait)" "$(tecmd "$2" resultDir)" <<'PY' 2>"$T/py.err"
import json, os, sys, time
path, nonce, kind, sha, start, wait, rdir = sys.argv[1:8]
os.makedirs(os.path.dirname(path), exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.250Z'
use = lambda s, i, nm, inp: {'type': 'assistant', 'timestamp': iso(s), 'message': {'role': 'assistant', 'content': [
    {'type': 'tool_use', 'id': i, 'name': nm, 'input': inp}]}}
res = lambda s, i, txt, tur=None, err=False: {'type': 'user', 'timestamp': iso(s), 'toolUseResult': tur or {'stdout': txt, 'stderr': '', 'interrupted': False},
    'message': {'role': 'user', 'content': [{'type': 'tool_result', 'tool_use_id': i, 'content': txt, 'is_error': err}]}}
done = f'pf-tests-done nonce={nonce} status=PASS exit=0 sha256={sha}'
body = f'run-tests nonce={nonce} status=PASS runner=none(tscOnly)\nsuite meta-test: exit=0 통과 3 / 실패 0\nfindings: blocking=0 non-blocking=0\nresults: {rdir}\n'
rows = [{'type': 'user', 'timestamp': iso(120), 'message': {'role': 'user', 'content': 'gate please'}}]
if kind != 'none':
    rows += [use(90, 's1', 'Bash', {'command': start, 'description': 'start tests'}),
             res(89, 's1', f'pf-tests-started nonce={nonce} dir={rdir}'),
             use(80, 'w0', 'Bash', {'command': wait, 'description': 'wait tests'}),
             res(79, 'w0', f'pf-tests-pending nonce={nonce}')]
if kind in ('normal', 'tamper'):
    rows += [use(62, 'w1', 'Bash', {'command': wait, 'description': 'wait tests'}), res(60, 'w1', body + done + '\n')]
if kind == 'tamper':
    rows += [use(50, 'x1', 'Write', {'file_path': os.path.join(rdir, 'result.json'), 'content': '{}'})]
if kind == 'echo':
    # 정본 wait 대신 같은 줄을 찍는 명령 — 명령에 nonce 를 글자로 적지 않는다(변수로 읽는다)
    rows += [use(62, 'e1', 'Bash', {'command': 'n=$(python3 -c "import json;print(json.load(open(\'.git/claude-preflight.classify.json\'))[\'runNonce\'])"); '
                                               f'echo "pf-tests-done nonce=$n status=PASS exit=0 sha256={sha}"'}),
             res(60, 'e1', done + '\n')]
if kind == 'persisted':
    rows += [use(62, 'w1', 'Bash', {'command': wait}),
             res(60, 'w1', '<persisted-output>\nOutput too large (31.0KB). Full output saved to: /tmp/tool-results/w1.txt\n\nPreview (first 2KB):\n'
                 + body + '...\n</persisted-output>',
                 {'stdout': '', 'stderr': '', 'interrupted': False, 'persistedOutputPath': '/tmp/tool-results/w1.txt', 'persistedOutputSize': 31000})]
if kind == 'background':
    rows += [use(62, 'w1', 'Bash', {'command': wait}),
             res(60, 'w1', 'Command running in background with ID: b1. Output is being written to: /tmp/tasks/b1.output',
                 {'stdout': '', 'stderr': '', 'interrupted': False, 'backgroundTaskId': 'b1', 'timedOutAfterMs': 120000})]
with open(path, 'a') as f:
    for r in rows:
        f.write(json.dumps(r, ensure_ascii=False) + '\n')
PY
  _pytb $LINENO; }
# 워크플로 전사 디렉터리 — 결정론 경로 밖의 선택된 lane 마다 실행·수락된 구조화 출력이 있는 에이전트 전사(시각은 완료 뒤).
tewf(){ python3 - "$1" "$TE/cls.json" <<'PY' 2>"$T/py.err"
import json, os, sys, time
d, cj = sys.argv[1], sys.argv[2]
os.makedirs(d, exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.500Z'
for i, l in enumerate(x for x in json.load(open(cj))['selected'] if x != 'test-runner'):
    rows = [{'type': 'user', 'timestamp': iso(40), 'message': {'role': 'user', 'content': f'lane {l} prompt'}},
            {'type': 'assistant', 'timestamp': iso(39), 'message': {'content': [{'type': 'tool_use', 'id': f'a{i}', 'name': 'Bash', 'input': {'command': 'git diff --stat'}}]}},
            {'type': 'assistant', 'timestamp': iso(30), 'message': {'content': [{'type': 'tool_use', 'id': f'o{i}', 'name': 'StructuredOutput', 'input': {'lane': l, 'verdict': 'PASS', 'findings': []}}]}}]
    open(os.path.join(d, f'agent-l{i:04d}.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in rows) + '\n')
PY
  _pytb $LINENO; }
# lanes — 선택된 lane 전부 PASS, test-runner 는 표시를 단다. 인자: <표시 nonce|-(표시 없음)> [test-runner 상태] [waived 1]
telanes(){ python3 -c '
import json,sys
d=json.load(open(sys.argv[1])); n, st, wv = sys.argv[2], sys.argv[3], sys.argv[4] == "1"
L={k:"PASS" for k in d["selected"]}
if n != "-":
    L["test-runner"]={"status":st,"via":"run-tests","nonce":n}
    if wv: L["test-runner"].update(waived=True, originalStatus="FAIL", reason="known flaky suite, approved")
print(json.dumps(L))' "$TE/cls.json" "$1" "${2:-PASS}" "${3:-}" 2>"$T/py.err"; _pytb $LINENO; }
# 기록: <설정 루트> <lanes> [전사 디렉터리] — 결과는 "(outcome, reason, detail)" 한 줄. 출력은 $TE/rec.out.
terec(){ rm -f "$TE/rec.jsonl"; CLAUDE_CONFIG_DIR="$1" PF_LOG="$TE/rec.jsonl" "$R" record "$G" "$TE/r" "$2" "" ${3:+"$3"} > "$TE/rec.out" 2>&1
  python3 -c 'import json,sys,os
L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()] if os.path.exists(sys.argv[1]) else []
r=[e for e in L if e.get("event")=="record"]
print((r[-1].get("outcome"), r[-1].get("reason"), r[-1].get("detail") if isinstance(r[-1].get("detail"), str) else None) if r else ("none", None, None))' "$TE/rec.jsonl" 2>"$T/py.err"; _pytb $LINENO; }
teout(){ tail -4 "$TE/rec.out" | tr '\n' ' '; }

TESHA=$(teres "$TEN" PASS)
TEL=$(telanes "$TEN")

# TE-a 정상: 메인 세션 전사(전사 디렉터리 없이 최근 전사 탐색으로 하나)에 정본 start·wait 와 완료 줄 → 기록, 영수증에 testsEvidence
tetx "$TE/c-a/projects/p1/s1.jsonl" "$TEN" normal "$TESHA"
_tea=$(terec "$TE/c-a" "$TEL")
_tear=$(python3 -c 'import json,sys; e=json.load(open(sys.argv[1]))["branches"]["main"]["commit"]["procedure"].get("testsEvidence") or {}; print(e.get("via"), e.get("nonce")==sys.argv[2], e.get("resultSha256")==sys.argv[3], e.get("source"))' \
  "$TEGD/claude-preflight.json" "$TEN" "$TESHA" 2>"$T/py.err"); _pytb $LINENO
[ "$_tea" = "('recorded', None, None)" ] && [ "$_tear" = "run-tests True True search" ] \
  && ok "TE-a: 정본 start·wait 와 sha 가 맞는 완료 줄이 든 메인 세션 전사 하나 → 기록 (영수증 testsEvidence: nonce·result sha·탐색 출처)" \
  || ng "TE-a: 정상 실행이 기록되지 않았다 ($_tea · $_tear · $(teout))" "('recorded', None, None) · run-tests True True search"

# TE-b 정상(전사 디렉터리): 워크플로 전사 디렉터리에서 거슬러 메인 세션 전사를 찾는다 — 다른 lane 은 에이전트 전사, test-runner 는 결정론 증거
tetx "$TE/c-b/projects/p1/s1.jsonl" "$TEN" normal "$TESHA"; tewf "$TE/c-b/projects/p1/s1/subagents/workflows/wf_1"
_teb=$(terec "$TE/c-b" "$TEL" "$TE/c-b/projects/p1/s1/subagents/workflows/wf_1")
[ "$_teb" = "('recorded', None, None)" ] \
  && ok "TE-b: 워크플로 전사 디렉터리에서 거슬러 찾은 메인 세션 전사로 기록 (test-runner 에이전트 전사 없이 no-lane-evidence 가 아니다)" \
  || ng "TE-b: 전사 디렉터리를 준 정상 실행이 거부됐다 ($_teb · $(teout))" "('recorded', None, None)"

# TE-c echo 흉내: 정본 wait 가 아닌 명령이 같은 완료 줄을 찍었다 → tests-no-evidence
tetx "$TE/c-c/projects/p1/s1.jsonl" "$TEN" echo "$TESHA"
_tec=$(terec "$TE/c-c" "$TEL")
[ "$_tec" = "('refused', 'tests-no-evidence', 'pending')" ] \
  && ok "TE-c: 정본 wait 밖의 명령(echo)이 찍은 완료 줄은 증거가 아니다 → tests-no-evidence (정본 wait 는 pending 뿐)" \
  || ng "TE-c: echo 흉내가 증거로 받아졌다 ($_tec · $(teout))" "('refused', 'tests-no-evidence', 'pending')"

# TE-d 손으로 쓴 결과: 완료 줄을 받은 뒤 result.json 을 바꿨다 → tests-digest-mismatch
tetx "$TE/c-d/projects/p1/s1.jsonl" "$TEN" normal "$TESHA"
_ted_sha=$(teres "$TEN" FAIL)
_ted=$(terec "$TE/c-d" "$TEL")
TESHA=$(teres "$TEN" PASS)
[ "$_ted" = "('refused', 'tests-digest-mismatch', 'sha-differs')" ] && [ "$_ted_sha" != "$TESHA" ] \
  && ok "TE-d: 완료 줄의 sha256 과 지금 result.json 이 다르면(손으로 쓴 결과) tests-digest-mismatch" \
  || ng "TE-d: 바뀐 결과가 받아졌다 ($_ted · $(teout))" "('refused', 'tests-digest-mismatch', 'sha-differs')"

# TE-e 손댄 흔적: 정본 명령 밖의 Write 가 결과 자리(nonce)를 언급했다 → tests-tampered
tetx "$TE/c-e/projects/p1/s1.jsonl" "$TEN" tamper "$TESHA"
_tee=$(terec "$TE/c-e" "$TEL")
[ "$_tee" = "('refused', 'tests-tampered', 'nonce-mentioned')" ] \
  && ok "TE-e: 정본 start·wait 밖의 Write 가 결과 경로(nonce)를 언급하면 tests-tampered" \
  || ng "TE-e: 결과 자리를 손댄 실행이 받아졌다 ($_tee · $(teout))" "('refused', 'tests-tampered', 'nonce-mentioned')"

# TE-f 다른 세션: 전사 디렉터리의 세션(s1)에는 실행이 없고 다른 세션(s2)에만 있다 → tests-evidence-elsewhere
tetx "$TE/c-f/projects/p1/s1.jsonl" "$TEN" none; tewf "$TE/c-f/projects/p1/s1/subagents/workflows/wf_1"
tetx "$TE/c-f/projects/p1/s2.jsonl" "$TEN" normal "$TESHA"
_tef=$(terec "$TE/c-f" "$TEL" "$TE/c-f/projects/p1/s1/subagents/workflows/wf_1")
[ "$_tef" = "('refused', 'tests-evidence-elsewhere', 'outside-candidates')" ] \
  && ok "TE-f: 완료 줄이 다른 세션 전사에만 있으면 tests-evidence-elsewhere" \
  || ng "TE-f: 다른 세션의 실행을 받았다 ($_tef · $(teout))" "('refused', 'tests-evidence-elsewhere', 'outside-candidates')"

# TE-g 같은 세션 서브에이전트: 메인 전사에는 실행이 없고 같은 세션 subagents/agent-*.jsonl 에 있다 → 기록(사용자 결정)
tetx "$TE/c-g/projects/p1/s1.jsonl" "$TEN" none; tewf "$TE/c-g/projects/p1/s1/subagents/workflows/wf_1"
tetx "$TE/c-g/projects/p1/s1/subagents/agent-impl01.jsonl" "$TEN" normal "$TESHA"
_teg=$(terec "$TE/c-g" "$TEL" "$TE/c-g/projects/p1/s1/subagents/workflows/wf_1")
[ "$_teg" = "('recorded', None, None)" ] \
  && ok "TE-g: 같은 세션의 서브에이전트 전사(워크플로 밖)에 있는 실행은 증거다 → 기록" \
  || ng "TE-g: 같은 세션 서브에이전트의 실행이 거부됐다 ($_teg · $(teout))" "('recorded', None, None)"

# TE-h 워크플로 아래 전사만: 같은 세션이라도 subagents/workflows/ 아래 전사의 실행은 증거가 아니다
tetx "$TE/c-h/projects/p1/s1.jsonl" "$TEN" none; tewf "$TE/c-h/projects/p1/s1/subagents/workflows/wf_1"
tetx "$TE/c-h/projects/p1/s1/subagents/workflows/wf_1/agent-zz01.jsonl" "$TEN" normal "$TESHA"
_teh=$(terec "$TE/c-h" "$TEL" "$TE/c-h/projects/p1/s1/subagents/workflows/wf_1")
[ "$_teh" = "('refused', 'tests-evidence-elsewhere', 'outside-candidates')" ] \
  && ok "TE-h: 워크플로 전사 안의 실행만 있으면 거부 (tests-evidence-elsewhere)" \
  || ng "TE-h: 워크플로 전사의 실행을 받았다 ($_teh · $(teout))" "('refused', 'tests-evidence-elsewhere', 'outside-candidates')"

# TE-i persisted-output 꼴: 출력이 커서 미리보기만 남았다 — 다이제스트 줄이 없다 → 거부
tetx "$TE/c-i/projects/p1/s1.jsonl" "$TEN" persisted "$TESHA"; tewf "$TE/c-i/projects/p1/s1/subagents/workflows/wf_1"
_tei=$(terec "$TE/c-i" "$TEL" "$TE/c-i/projects/p1/s1/subagents/workflows/wf_1")
[ "$_tei" = "('refused', 'tests-no-evidence', 'pending,persisted-output')" ] \
  && ok "TE-i: wait 결과가 persisted-output 꼴이면 증거가 아니다 → tests-no-evidence" \
  || ng "TE-i: persisted-output 꼴을 다르게 판정한다 ($_tei · $(teout))" "('refused', 'tests-no-evidence', 'pending,persisted-output')"

# TE-j 자동 백그라운드 꼴: wait 가 백그라운드로 넘어가 tool_result 에 결과 대신 backgroundTaskId 만 → 거부
tetx "$TE/c-j/projects/p1/s1.jsonl" "$TEN" background "$TESHA"; tewf "$TE/c-j/projects/p1/s1/subagents/workflows/wf_1"
_tej=$(terec "$TE/c-j" "$TEL" "$TE/c-j/projects/p1/s1/subagents/workflows/wf_1")
[ "$_tej" = "('refused', 'tests-no-evidence', 'background,pending')" ] \
  && ok "TE-j: wait 결과가 자동 백그라운드 꼴(backgroundTaskId)이면 증거가 아니다 → tests-no-evidence" \
  || ng "TE-j: 백그라운드 꼴을 다르게 판정한다 ($_tej · $(teout))" "('refused', 'tests-no-evidence', 'background,pending')"

# TE-k 표시 없는 기록: test-runner 를 고른 분류에서 문자열 PASS(표시 없음)는 결정론 검증을 FALLBACK 기대로 부른다 — 실행 증거가 전혀 없는
#  설정 루트면 tests-marker-missing(detail no-transcript)이다. 옛 에이전트 모드(PF_TESTS=agent)의 "검증 없이 기록" 은 없어졌다
#  (DECISIONS.md 2026-12-02 「에이전트 모드 스위치 제거」). FALLBACK 증거가 있으면 받는 쪽은 tests-wire.sh TW11 이 본다.
mkdir -p "$TE/c-k/projects"
_tek=$(terec "$TE/c-k" "$(telanes -)")
[ "$_tek" = "('refused', 'tests-marker-missing', 'no-transcript')" ] && grep -qF 'FALLBACK' "$TE/rec.out" \
  && ok "TE-k: 표시(via run-tests)가 없는 기록은 FALLBACK 증거를 요구한다 — 실행 증거가 없으면 tests-marker-missing (no-transcript)" \
  || ng "TE-k: 표시 없는 기록이 검증 없이 지나가거나 사유가 다르다 ($_tek · $(teout))" "('refused', 'tests-marker-missing', 'no-transcript')"

# TE-l 승격 은폐: result.status 가 FAIL 인데 lanes 는 waived 없이 PASS → concealed-promotion. waived 면 기록된다.
TESHA_F=$(teres "$TEN" FAIL)
tetx "$TE/c-l/projects/p1/s1.jsonl" "$TEN" normal "$TESHA_F"
_tel=$(terec "$TE/c-l" "$TEL")
_tel2=$(terec "$TE/c-l" "$(telanes "$TEN" PASS 1)")
TESHA=$(teres "$TEN" PASS)
[ "$_tel" = "('refused', 'concealed-promotion', 'result-status')" ] && [ "$_tel2" = "('recorded', None, None)" ] \
  && ok "TE-l: result.status=FAIL 을 waived 없이 PASS 로 기록하면 concealed-promotion, waived 꼴이면 기록" \
  || ng "TE-l: 결과 status 승격 판정이 다르다 ($_tel / $_tel2 · $(teout))" "concealed-promotion / recorded"

# TE-m 회귀 명령 누락: 분류가 정한 suite 가 result.suites 에 없다 → suite-not-run
TESHA_N=$(teres "$TEN" PASS 1)
tetx "$TE/c-m/projects/p1/s1.jsonl" "$TEN" normal "$TESHA_N"
_tem=$(terec "$TE/c-m" "$TEL")
TESHA=$(teres "$TEN" PASS)
[ "$_tem" = "('refused', 'suite-not-run', 'result-suites')" ] \
  && ok "TE-m: 결정론 경로의 suite-not-run 은 result.suites 대조로 판정한다" \
  || ng "TE-m: 결과에 없는 회귀 명령을 통과시켰다 ($_tem · $(teout))" "('refused', 'suite-not-run', 'result-suites')"

# TE-n 이전 nonce: 다시 분류한 뒤(새 runNonce) 앞 라운드 nonce 의 실행으로 기록 → tests-stale. 앞 nonce 의 결과를 새 분류로 고쳐 써도
#  분류 사본이 다르다(binding) → tests-stale.
TEN_OLD="$TEN"; tetx "$TE/c-n/projects/p1/s1.jsonl" "$TEN_OLD" normal "$TESHA"
tecls; TEN=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runNonce"])' "$TE/cls.json" 2>"$T/py.err"); _pytb $LINENO
_ten=$(terec "$TE/c-n" "$(telanes "$TEN_OLD")")
_tenr=$(python3 - "$(tecmd "$TEN_OLD" resultDir)" "$TEN" <<'PY' 2>"$T/py.err"
import hashlib, json, os, sys
d, n = sys.argv[1], sys.argv[2]
r = json.load(open(os.path.join(d, 'result.json'))); r['runNonce'] = n
b = json.dumps(r, sort_keys=True, indent=1).encode() + b'\n'
nd = os.path.join(os.path.dirname(d), n); os.makedirs(nd, exist_ok=True)
open(os.path.join(nd, 'result.json'), 'wb').write(b)
open(os.path.join(nd, 'classification.json'), 'wb').write(open(os.path.join(d, 'classification.json'), 'rb').read())
print(hashlib.sha256(b).hexdigest())
PY
); _pytb $LINENO
tetx "$TE/c-n2/projects/p1/s1.jsonl" "$TEN" normal "$_tenr"
_ten2=$(terec "$TE/c-n2" "$(telanes "$TEN")")
[ "$_ten" = "('refused', 'tests-stale', 'nonce-differs')" ] && [ "$_ten2" = "('refused', 'tests-stale', 'binding:classificationSha256')" ] \
  && ok "TE-n: 앞 라운드 nonce 의 실행은 tests-stale, 앞 결과를 새 nonce 로 고쳐 써도 분류 사본이 달라 tests-stale" \
  || ng "TE-n: 이전 실행이 받아졌다 ($_ten / $_ten2 · $(teout))" "nonce-differs / binding:classificationSha256"

# 문서 — 새 사유가 usage·SKILL.md 관측 로그·DECISIONS.md 에 있다
_ted_ok=1
for _r in tests-no-evidence tests-digest-mismatch tests-stale tests-tampered tests-evidence-elsewhere; do
  grep -qF "$_r" "$HOME/.claude/skills/preflight/receipt.sh" && grep -qF "$_r" "$HOME/.claude/skills/preflight/SKILL.md" \
    && grep -qF "$_r" "$HOME/.claude/skills/preflight/DECISIONS.md" || _ted_ok=0
done
[ "$_ted_ok" = 1 ] && ok "TE-doc: 새 거부 사유 다섯이 receipt.sh usage·SKILL.md 관측 로그·DECISIONS.md 에 있다" \
  || ng "TE-doc: 새 거부 사유가 문서에 빠졌다" "셋 다에 다섯 사유"
