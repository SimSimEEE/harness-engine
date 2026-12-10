#!/bin/bash
# meta-test — 결정론 테스트 실행을 게이트에 잇기: prepare 의 run-tests 행동 · after-tests(workflow·tests-failed·FALLBACK) ·
#  preflight.js 의 합성 test-runner lane · 기록(receipt.sh)의 표시 요구 · 스냅숏·결과 정리.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$R·$CL·$G 를 쓴다. 순서의 정본은 meta-test.sh 머리말이다.
# 에이전트 경로를 고르는 스위치(PF_TESTS·프로필 testsMode)는 없다 — 에이전트는 러너를 못 정한 FALLBACK 에서만 돈다(TW1·TW11).
# 근거는 DECISIONS.md 2026-12-01 「결정론 테스트 실행을 게이트에 잇는다」·2026-12-02 「에이전트 모드 스위치 제거」.

echo "== 결정론 테스트 실행을 게이트에 잇기 (prepare run-tests · after-tests · 합성 lane · 표시 요구) =="
TW="$T/tw"; rm -rf "$TW"; mkdir -p "$TW/tmp"
PFR="$HOME/.claude/skills/preflight/preflight-run.sh"
TEVW="$HOME/.claude/skills/preflight/tests-evidence.py"
SNW="$HOME/.claude/skills/preflight/snapshot.sh"
PJT="$HOME/.claude/skills/preflight/adapters/claude-code/preflight.js"
_twq(){ local f="$1" e="$2"; shift 2; python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print($e)" "$f" "$@" 2>"$T/py.err"; }
_twcd(){ (cd "$1" && cd "$(git rev-parse --git-common-dir)" && pwd -P); }

# 픽스처: shell-tool 꼴(skills/preflight/meta-test.sh + hooks/preflight-gate.sh). 회귀 명령은 그 meta-test.sh 한 줄 — 격리 줄과
#  요약 줄을 낸다. skills/preflight/broken 이 있으면 ❌ 하나로 실패한다.
twrepo(){ local d="$1"; rm -rf "$d"; mkdir -p "$d/skills/preflight" "$d/hooks"
  git -C "$d" init -q -b main; git -C "$d" config user.email t@t; git -C "$d" config user.name t
  cat > "$d/skills/preflight/meta-test.sh" <<'EOF'
#!/bin/bash
echo "== 격리 실행: 설치본 = $(cd "$(dirname "$0")/../.." && pwd -P) (임시 HOME /tmp/x)"
# 호출자 환경이 새면 실패한다 — 엔진 레포 meta-test 가 PF_CLS_DIR 를 받아 실패한 것과 같은 꼴
if env | grep -qE '^(PF_[A-Z_]*|CLAUDE_CONFIG_DIR)='; then echo "  ❌ env leak $(env | grep -oE '^(PF_[A-Z_]*|CLAUDE_CONFIG_DIR)=' | tr '\n' ' ')"; echo "  통과 0 / 실패 1"; exit 1; fi
if [ -f "$(dirname "$0")/broken" ]; then echo "  ❌ wire case"; echo "  통과 0 / 실패 1"; exit 1; fi
echo "  ✅ wire case"; echo "  통과 1 / 실패 0"
EOF
  : > "$d/hooks/preflight-gate.sh"; echo base > "$d/a.txt"; git -C "$d" add -A; git -C "$d" "$G" -qm init
  echo 'echo hi' > "$d/skills/preflight/x.sh"; git -C "$d" add -A; }
# prepare: <repo> [인자…] → $TW/prep.json, rc 를 낸다
twprep(){ local r="$1"; shift; TMPDIR="$TW/tmp" bash "$PFR" prepare "$r" commit "$@" > "$TW/prep.json" 2>"$TW/prep.err"; echo $?; }
# run: prep.json 의 start → wait(완료까지) → after. 출력은 $TW/start.out · $TW/wait.out(마지막) · $TW/after.json(rc 는 $TW/after.rc)
twrun(){ local s w a o i
  s=$(_twq "$TW/prep.json" 'd["startCmd"]'); w=$(_twq "$TW/prep.json" 'd["waitCmd"]'); a=$(_twq "$TW/prep.json" 'd["afterCmd"]')
  bash -c "$s" > "$TW/start.out" 2>>"$TW/run.err"
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do o=$(PF_WAIT=10 bash -c "$w" 2>>"$TW/run.err"); case "$o" in *pf-tests-done*) break ;; esac; done
  printf '%s\n' "$o" > "$TW/wait.out"
  bash -c "$a" > "$TW/after.json" 2>"$TW/after.err"; echo $? > "$TW/after.rc"; }
# 메인 세션 전사 합성 — prepare 가 낸 세 명령을 그 글자로 부르고 실제 출력을 tool_result 로 싣는다.
#  인자: <jsonl> [wait 명령을 바꿀 문자열(비정본 흉내)] [after 명령을 바꿀 문자열]
twtx(){ python3 - "$1" "$TW/prep.json" "$TW/start.out" "$TW/wait.out" "$TW/after.json" "${2:-}" "${3:-}" <<'PY' 2>"$T/py.err"
import json, os, sys, time
path, pj, so, wo, ao, alt, alta = sys.argv[1:8]
p = json.load(open(pj))
os.makedirs(os.path.dirname(path), exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.250Z'
use = lambda s, i, cmd: {'type': 'assistant', 'timestamp': iso(s), 'message': {'role': 'assistant', 'content': [
    {'type': 'tool_use', 'id': i, 'name': 'Bash', 'input': {'command': cmd, 'description': 'x'}}]}}
res = lambda s, i, txt: {'type': 'user', 'timestamp': iso(s), 'toolUseResult': {'stdout': txt, 'stderr': '', 'interrupted': False},
    'message': {'role': 'user', 'content': [{'type': 'tool_result', 'tool_use_id': i, 'content': txt, 'is_error': False}]}}
rows = [use(90, 's1', p['startCmd']), res(89, 's1', open(so).read()),
        use(62, 'w1', alt or p['waitCmd']), res(60, 'w1', open(wo).read()),
        use(55, 'a1', alta or p['afterCmd']), res(54, 'a1', open(ao).read())]
with open(path, 'a') as f:
    for r in rows:
        f.write(json.dumps(r, ensure_ascii=False) + '\n')
PY
  _pytb $LINENO; }
# 기록: <설정 루트> <repo> <lanes JSON> <전사 디렉터리> → "(outcome, reason, detail)"
twrec(){ rm -f "$TW/rec.jsonl"; CLAUDE_CONFIG_DIR="$1" PF_LOG="$TW/rec.jsonl" "$R" record "$G" "$2" "$3" "" "$4" > "$TW/rec.out" 2>&1
  python3 -c 'import json,sys,os
L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()] if os.path.exists(sys.argv[1]) else []
r=[e for e in L if e.get("event")=="record"]
print((r[-1].get("outcome"), r[-1].get("reason"), r[-1].get("cause") or (r[-1].get("detail") if isinstance(r[-1].get("detail"), str) else None)) if r else ("none", None, None))' "$TW/rec.jsonl" 2>"$T/py.err"; _pytb $LINENO; }
# preflight.js 를 스텁 런타임으로 돌린다 — agent 는 PASS 를 내고 이름을 센다, workflow 는 데이터 스크립트의 문자열 리터럴을 돌려준다.
#  인자: <args JSON 파일> → stdout JSON {calls, verdict, lane, receiptLane}
cat > "$TW/stub.cjs" <<'ZJ'
const fs = require('fs');
const [, , pj, af] = process.argv;
const src = fs.readFileSync(pj, 'utf8').replace(/^export const meta/m, 'const meta');
const a = JSON.parse(fs.readFileSync(af, 'utf8'));
a.autoRecord = false;
const calls = [];
const prompts = {};   // lane 별 프롬프트 — plan-tests.sh 가 tracer 입력을 본다
// 실제 런타임처럼 결과를 복사해 넘긴다(JSON 왕복) — 객체 동일성에 기댄 코드가 스텁에서만 통과하지 않게.
const clone = x => (x === undefined ? x : JSON.parse(JSON.stringify(x)));
async function agent(prompt, opts) {
    calls.push(opts.label);
    prompts[opts.label] = String(prompt);
    // STUB_VIA — 에이전트가 구조화 출력에 결정론 표시를 지어 적는 경우
    const extra = process.env.STUB_VIA && opts.label === 'test-runner' ? { via: 'run-tests', nonce: 'forged000000' } : {};
    return clone({ lane: opts.label, verdict: 'PASS', findings: [], ...extra });
}
async function workflow(o) {
    const t = fs.readFileSync(o.scriptPath, 'utf8');
    const m = t.match(/^return (".*");$/m);
    if (!m) throw new Error('not a data script: ' + o.scriptPath);
    return JSON.parse(m[1]);
}
const parallel = thunks => Promise.all(thunks.map(t => t().then(clone).catch(() => null)));
const fn = new (Object.getPrototypeOf(async function () {}).constructor)('args', 'agent', 'parallel', 'phase', 'log', 'workflow', src);
fn(a, agent, parallel, () => {}, () => {}, workflow).then(r => {
    console.log(JSON.stringify({ calls, verdict: r.verdict, lane: r.lanes['test-runner'], receiptLane: r.receiptLanes['test-runner'],
                                 receiptLanes: r.receiptLanes, prompts }));
}).catch(e => { console.error('RUN-FAILED', e && e.message); process.exit(1); });
ZJ
twjs(){ node "$TW/stub.cjs" "$PJT" "$1" > "$TW/js.out" 2>"$TW/js.err"; }

# ── TW1 스위치 없음 — test-runner 를 고른 분류는 실행 방식 필드를 싣지 않는다(언제나 run-tests). 옛 스위치 PF_TESTS 가 환경에 있으면
#  값과 상관없이 분류하지 않고(exit 2 · 출력 없음 · 안내), 프로필의 testsMode 키는 없어진 키로 프로필 적재 실패(exit 3)다.
#  조용히 무시하면 설정한 사람이 에이전트 경로로 돈다고 믿는다(DECISIONS.md 2026-12-02 「에이전트 모드 스위치 제거」).
twrepo "$TW/r"
"$CL" "$TW/r" "$G" > "$TW/c1.json" 2>"$TW/c1.err"
PF_TESTS=agent "$CL" "$TW/r" "$G" > "$TW/c2.json" 2>"$TW/c2.err"; _tw1rca=$?
PF_TESTS=deterministic "$CL" "$TW/r" "$G" > "$TW/c3.json" 2>"$TW/c3.err"; _tw1rcd=$?
_tw1=$(_twq "$TW/c1.json" '"test-runner" in d["selected"], sorted({"testsMode", "testsModeBasis"} & set(d["laneMeta"]["test-runner"]))')
[ "$_tw1" = "True []" ] && [ "$_tw1rca" = 2 ] && [ "$_tw1rcd" = 2 ] && [ ! -s "$TW/c2.json" ] && [ ! -s "$TW/c3.json" ] \
  && grep -qF '없어진 스위치' "$TW/c2.err" && grep -qF 'unset PF_TESTS' "$TW/c2.err" \
  && ok "TW1: test-runner 분류에 실행 방식 필드가 없다 · PF_TESTS 가 환경에 있으면 값과 상관없이 exit 2 · 출력 없음 · 지우라는 안내" \
  || ng "TW1: 스위치 처리가 다르다 ($_tw1 rc=$_tw1rca/$_tw1rcd)$(_diag "$TW/c2.err")$(_diag "$T/py.err")" "True [] · exit 2 둘 · 출력 없음 · 안내"
_tw_ev=$(head -n 1 "$HOME/.claude/skills/preflight/ENGINE_VERSION" | tr -d '[:space:]')
mkdir -p "$TW/ov/profiles/acme"; git -C "$TW/r" remote add origin git@github.com:Acme/Wire.git
printf '{"repo":"Acme/Wire","category":"shell-tool","engineVersion":"%s","adjustments":[],"testsMode":"agent"}\n' "$_tw_ev" > "$TW/ov/profiles/acme/wire.json"
PF_OVERLAY_DIR="$TW/ov" "$CL" "$TW/r" "$G" > "$TW/c5.json" 2>"$TW/c5.err"; _tw1prc=$?
printf '{"repo":"Acme/Wire","category":"shell-tool","engineVersion":"%s","adjustments":[]}\n' "$_tw_ev" > "$TW/ov/profiles/acme/wire.json"
_tw1p=$(PF_OVERLAY_DIR="$TW/ov" "$CL" "$TW/r" "$G" 2>"$TW/c4.err" | python3 -c 'import json,sys; c=json.load(sys.stdin); print(c["profile"]["path"], sorted(c["profile"]), "testsMode" in c["laneMeta"]["test-runner"])' 2>"$T/py.err")
git -C "$TW/r" remote remove origin
[ "$_tw1prc" = 3 ] && [ ! -s "$TW/c5.json" ] && grep -qF 'testsMode 는 없어진 키' "$TW/c5.err" \
  && [ "$_tw1p" = "profiles/acme/wire.json ['adjustments', 'engineVersion', 'path', 'repo'] False" ] \
  && ok "TW1: 프로필 testsMode 는 없어진 키로 적재 실패(exit 3 · 그 키를 지우라는 안내) · 키 없는 프로필은 그대로 적재된다" \
  || ng "TW1: 프로필 testsMode 처리가 다르다 (rc=$_tw1prc · $_tw1p)$(_diag "$TW/c5.err")$(_diag "$T/py.err")" "exit 3 · 안내 · profiles/acme/wire.json [...] False"

# ── TW2 prepare(결정론) — 워크플로 대신 run-tests 행동. 세 명령은 tests-evidence.py cmds 의 정본 문자열 그대로이고,
#  --snapshots 자리에 스냅숏 파일이, 같은 자리에 after-tests 가 읽을 상태 파일이 있다. gate-args 는 이 분류를 거부한다.
_tw2rc=$(twprep "$TW/r")
TWN=$(_twq "$TW/prep.json" 'd.get("nonce")')
python3 "$TEVW" cmds "$TW/r" "$TWN" > "$TW/cmds.json" 2>"$TW/cmds.err"
_tw2=$(python3 -c 'import json,sys,os
p=json.load(open(sys.argv[1])); c=json.load(open(sys.argv[2]))
s=json.load(open(c["snapshots"]))["snapshots"]
print(p["action"], p["startCmd"]==c["start"], p["waitCmd"]==c["wait"], p["afterCmd"]==c["after"], sorted(s), s["target"]["runNonce"]==p["nonce"],
      os.path.isfile(c["resultDir"] + ".prepare.json"), "args" in p)' "$TW/prep.json" "$TW/cmds.json" 2>"$T/py.err")
[ "$_tw2rc" = 0 ] && [ "$_tw2" = "run-tests True True True ['target'] True True False" ] \
  && ok "TW2: 결정론 분류의 prepare 는 action=run-tests 와 정본 start·wait·after 명령을 내고 스냅숏·상태 파일을 남긴다 (워크플로 인자는 내지 않는다)" \
  || ng "TW2: prepare 의 run-tests 행동이 다르다 (rc=$_tw2rc · $_tw2)$(_diag "$TW/prep.err")" "run-tests True True True ['target'] True True False"

# ── TW3 정본 명령의 엔진 경로는 실경로다 — 심링크 디렉터리로 부른 cmds 와 설치 경로로 부른 cmds 가 같은 문자열이다
#  (prepare 가 낸 명령을 기록 단계가 전사에서 글자 그대로 찾는다 — 경로가 갈리면 정상 실행이 거부된다).
_tw3real=$(cd "$(dirname "$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$TEVW")")" && pwd -P)
ln -sfn "$_tw3real" "$TW/englink"
_tw3=$(python3 "$TW/englink/tests-evidence.py" cmds "$TW/r" "$TWN" | python3 -c 'import json,sys; a=json.load(sys.stdin); b=json.load(open(sys.argv[1])); print(a==b, sys.argv[2] in a["start"], "/englink/" in a["start"])' "$TW/cmds.json" "$_tw3real" 2>"$T/py.err")
[ "$_tw3" = "True True False" ] \
  && ok "TW3: 엔진을 심링크 경로로 불러도 정본 명령은 같은 문자열이다 (엔진 경로 = 실경로)" \
  || ng "TW3: 엔진 경로에 따라 정본 명령이 갈린다 ($_tw3)$(_diag "$T/py.err")" "True True False"

# ── TW4 PASS 끝-대-끝 — start·wait·after. wait 완료 출력은 next 줄(after 명령)을 더하되 마지막 줄은 완료 줄이다.
#  after 는 워크플로 인자에 tests{nonce,resultSha256,script,sha256} 를 더하고, 데이터 스크립트의 내용 sha256 이 그 값이다.
twrun
_tw4=$(python3 - "$TW/prep.json" "$TW/wait.out" "$TW/after.json" "$TW/cmds.json" <<'PY' 2>"$T/py.err"
import hashlib, json, os, re, sys
p, w, a, c = json.load(open(sys.argv[1])), open(sys.argv[2]).read().splitlines(), json.load(open(sys.argv[3])), json.load(open(sys.argv[4]))
rsha = hashlib.sha256(open(os.path.join(c['resultDir'], 'result.json'), 'rb').read()).hexdigest()
t = a['args']['tests']
lit = re.search(r'^return (".*");$', open(t['script']).read(), re.M).group(1)
txt = json.loads(lit); d = json.loads(txt)
print(re.fullmatch(r'pf-tests-done nonce=\S+ status=PASS exit=0 sha256=' + rsha, w[-1]) is not None,
      f'next: {p["afterCmd"]}' in w[:-1], a['action'], sorted(t), t['nonce'] == p['nonce'], t['resultSha256'] == rsha,
      hashlib.sha256(txt.encode()).hexdigest() == t['sha256'], d['status'], d['nonce'] == p['nonce'], 'snapshots' in a['args'])
PY
)
[ "$_tw4" = "True True workflow ['nonce', 'resultSha256', 'script', 'sha256'] True True True PASS True True" ] \
  && ok "TW4: PASS 면 after-tests 가 action=workflow 에 args.tests(데이터 스크립트·sha256)를 더한다 · wait 의 next 줄 뒤 마지막 줄은 완료 줄이다" \
  || ng "TW4: PASS 끝-대-끝이 어긋난다 ($_tw4)$(_diag "$TW/after.err")$(_diag "$T/py.err")" "True True workflow [...] True True True PASS True True"

# ── TW5 워크플로 합성 lane — args.tests 가 있으면 test-runner·기준선 에이전트를 부르지 않고, lane 과 receiptLanes 에 표시를 단다.
#  내용 sha256·nonce·트리가 어긋나면 합성하지 않고 그 lane 만 ERROR 다(에이전트로 되돌아가지 않는다).
python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TW/after.json" "$TW/args.json" 2>"$T/py.err"
twjs "$TW/args.json"
_tw5=$(_twq "$TW/js.out" '"test-runner" in d["calls"], "baseline" in d["calls"], d["verdict"], d["lane"]["status"], d["lane"].get("via"), d["receiptLane"].get("via"), d["receiptLane"].get("nonce") == sys.argv[2]' "$TWN")
_tw5x=$(python3 - "$TW/args.json" "$TW" <<'PY' 2>"$T/py.err"
import hashlib, json, re, sys
a = json.load(open(sys.argv[1])); d = sys.argv[2]
t = a['tests']; lit = re.search(r'^return (".*");$', open(t['script']).read(), re.M).group(1)
pl = json.loads(json.loads(lit))
def mk(name, payload=None, **ov):
    b = json.loads(json.dumps(a)); tt = b['tests']
    if payload is not None:
        txt = json.dumps(payload, ensure_ascii=False)
        sp = f'{d}/{name}.wf.js'; open(sp, 'w').write(f'return {json.dumps(txt)};\n')
        tt.update(script=sp, sha256=hashlib.sha256(txt.encode()).hexdigest())
    tt.update(ov); json.dump(b, open(f'{d}/{name}.json', 'w'))
mk('a-sha', sha256='0' * 64)
mk('a-nonce', nonce='ffffffffffff')
mk('a-tree', {**pl, 'tree': '1' * 40})
mk('a-fail', {**pl, 'status': 'FAIL'})
PY
)
_tw5e=''
for _k in a-sha a-nonce a-tree a-fail; do
  twjs "$TW/$_k.json"
  _tw5e="$_tw5e $(_twq "$TW/js.out" '("test-runner" in d["calls"], d["lane"]["status"], d["receiptLane"].get("via"))' | tr -d ' ')"
done
[ "$_tw5" = "False False PASS PASS run-tests run-tests True" ] \
  && [ "$_tw5e" = " (False,'ERROR',None) (False,'ERROR',None) (False,'ERROR',None) (False,'ERROR',None)" ] \
  && ok "TW5: args.tests 로 test-runner 를 합성한다 (에이전트·기준선 미호출, lane·receiptLanes 에 via run-tests·nonce) · sha256·nonce·트리·status 가 어긋나면 그 lane 만 ERROR" \
  || ng "TW5: 합성 lane 이 다르다 ($_tw5 /$_tw5e)$(_diag "$TW/js.err")" "False False PASS PASS run-tests run-tests True / ERROR ×4"

# 에이전트 경로(args.tests 없음)에서 test-runner 에이전트가 구조화 출력에 via·nonce 를 지어 적어도 표시가 되지 않는다
python3 -c 'import json,sys; a=json.load(open(sys.argv[1])); a.pop("tests"); json.dump(a, open(sys.argv[2],"w"))' "$TW/args.json" "$TW/args-agent.json" 2>"$T/py.err"
STUB_VIA=1 node "$TW/stub.cjs" "$PJT" "$TW/args-agent.json" > "$TW/js.out" 2>"$TW/js.err"
_tw5v=$(_twq "$TW/js.out" '"test-runner" in d["calls"], d["lane"]["status"], d["lane"].get("via"), d["receiptLane"].get("via")')
[ "$_tw5v" = "True PASS None None" ] \
  && ok "TW5: 에이전트가 구조화 출력에 via run-tests 를 지어 적어도 lane·receiptLanes 에 표시가 붙지 않는다 (결과는 복사돼 넘어온다)" \
  || ng "TW5: 에이전트가 지어 적은 표시가 붙었다 ($_tw5v)$(_diag "$TW/js.err")" "True PASS None None"

# ── TW6 기록 끝-대-끝 — 워크플로가 낸 receiptLanes 와 메인 세션 전사(정본 세 명령의 실제 출력)로 기록된다.
twjs "$TW/args.json"
_twl=$(_twq "$TW/js.out" 'json.dumps(d["receiptLanes"])')
twtx "$TW/c6/projects/p1/s1.jsonl"; mkdir -p "$TW/c6/projects/p1/s1/subagents/workflows/wf_1"
_tw6=$(twrec "$TW/c6" "$TW/r" "$_twl" "$TW/c6/projects/p1/s1/subagents/workflows/wf_1")
_tw6r=$(_twq "$(git -C "$TW/r" rev-parse --absolute-git-dir)/claude-preflight.json" 'd["branches"]["main"]["commit"]["procedure"].get("testsEvidence", {}).get("via")')
[ "$_tw6" = "('recorded', None, None)" ] && [ "$_tw6r" = run-tests ] \
  && ok "TW6: prepare → start·wait → after-tests → 합성 lane 의 receiptLanes 와 메인 세션 전사로 기록된다 (testsEvidence via run-tests)" \
  || ng "TW6: 결정론 경로 기록이 거부됐다 ($_tw6 · $_tw6r · $(tail -3 "$TW/rec.out" | tr '\n' ' '))" "('recorded', None, None) · run-tests"

# ── TW7 표시 우회 — test-runner 를 고른 분류인데 test-runner 를 표시 없이 PASS 로 기록하면 tests-marker-missing(그 실행은 FALLBACK 이 아니다).
_tw7=$(twrec "$TW/c6" "$TW/r" '{"test-runner":"PASS"}' "$TW/c6/projects/p1/s1/subagents/workflows/wf_1")
[ "$_tw7" = "('refused', 'tests-marker-missing', 'tests-not-fallback')" ] \
  && ok "TW7: test-runner 를 고른 분류를 표시(via run-tests) 없이 기록하면 tests-marker-missing (실행이 FALLBACK 이 아니다)" \
  || ng "TW7: 표시 없는 기록이 받아졌다 ($_tw7 · $(tail -3 "$TW/rec.out" | tr '\n' ' '))" "('refused', 'tests-marker-missing', 'tests-not-fallback')"
# 옛 엔진(2.9)의 분류 artifact 가 laneMeta.test-runner.testsMode=agent 를 달고 있어도 기록은 그 값을 읽지 않는다 — 표시 요구는 그대로다
_tw7a="$(git -C "$TW/r" rev-parse --absolute-git-dir)/claude-preflight.classify.json"; cp "$_tw7a" "$TW/cls7.bak"
python3 -c 'import json,sys; p=sys.argv[1]; c=json.load(open(p)); c["laneMeta"]["test-runner"].update(testsMode="agent", testsModeBasis="PF_TESTS"); json.dump(c, open(p,"w"), ensure_ascii=False)' "$_tw7a" 2>"$T/py.err"
_tw7b=$(twrec "$TW/c6" "$TW/r" '{"test-runner":"PASS"}' "$TW/c6/projects/p1/s1/subagents/workflows/wf_1")
cp "$TW/cls7.bak" "$_tw7a"
[ "$(printf '%s' "$_tw7b" | cut -d, -f1-2)" = "('refused', 'tests-marker-missing'" ] \
  && ok "TW7: 분류 artifact 에 옛 testsMode=agent 가 남아 있어도 표시 없는 기록은 tests-marker-missing 이다 (그 값을 읽지 않는다)" \
  || ng "TW7: 옛 artifact 의 testsMode=agent 가 표시 요구를 껐다 ($_tw7b · $(tail -3 "$TW/rec.out" | tr '\n' ' '))$(_diag "$T/py.err")" "('refused', 'tests-marker-missing', …)"

# ── TW8 비정본 명령 — nonce 를 언급한 run-tests.sh wait 를 다른 엔진 경로로 부르면 tampered 가 아니라 tests-no-evidence(non-canonical-cmd)
_tw8w=$(python3 -c 'import json,sys; w=json.load(open(sys.argv[1]))["waitCmd"]; print(w.replace(sys.argv[2], sys.argv[3]))' "$TW/prep.json" "$_tw3real/run-tests.sh" "$TW/englink/run-tests.sh" 2>"$T/py.err")
twtx "$TW/c8/projects/p1/s1.jsonl" "$_tw8w"; mkdir -p "$TW/c8/projects/p1/s1/subagents/workflows/wf_1"
_tw8=$(twrec "$TW/c8" "$TW/r" "$_twl" "$TW/c8/projects/p1/s1/subagents/workflows/wf_1")
grep -qF "정본 wait:" "$TW/rec.out"; _tw8g=$?
[ "$_tw8" = "('refused', 'tests-no-evidence', 'non-canonical-cmd')" ] && [ "$_tw8g" = 0 ] \
  && ok "TW8: 정본과 글자가 다른 run-tests.sh wait(엔진 경로 차이)는 tests-no-evidence/non-canonical-cmd 이고 정본 명령을 안내한다" \
  || ng "TW8: 비정본 명령 판정이 다르다 ($_tw8 · $(tail -3 "$TW/rec.out" | tr '\n' ' '))" "('refused', 'tests-no-evidence', 'non-canonical-cmd')"
# 같은 비정본 호출에 결과 자리를 손대는 명령을 이으면(`; rm …/<nonce>/result.json`) 진단은 tests-tampered 다 — 호출 밖에서 nonce 를 언급했다.
#  호출 밖이 nonce 를 언급하지 않으면(`2>&1 | tail -3`) 그대로 non-canonical-cmd 다.
_tw8d=$(python3 "$TEVW" cmds "$TW/r" "$(_twq "$TW/prep.json" 'd["nonce"]')" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["resultDir"])' 2>>"$T/py.err")
twtx "$TW/c8b/projects/p1/s1.jsonl" "$_tw8w; rm -f $_tw8d/result.json"; mkdir -p "$TW/c8b/projects/p1/s1/subagents/workflows/wf_1"
_tw8b=$(twrec "$TW/c8b" "$TW/r" "$_twl" "$TW/c8b/projects/p1/s1/subagents/workflows/wf_1")
twtx "$TW/c8c/projects/p1/s1.jsonl" "$_tw8w 2>&1 | tail -3"; mkdir -p "$TW/c8c/projects/p1/s1/subagents/workflows/wf_1"
_tw8c=$(twrec "$TW/c8c" "$TW/r" "$_twl" "$TW/c8c/projects/p1/s1/subagents/workflows/wf_1")
[ -n "$_tw8d" ] && [ "$_tw8b" = "('refused', 'tests-tampered', 'nonce-mentioned')" ] && [ "$_tw8c" = "('refused', 'tests-no-evidence', 'non-canonical-cmd')" ] \
  && ok "TW8: 비정본 run-tests 호출에 결과 자리를 지우는 명령을 이으면 tests-tampered · 호출 밖이 nonce 를 언급하지 않으면(파이프 tail) non-canonical-cmd 그대로" \
  || ng "TW8: 비정본 호출 + 결과 자리 손댐의 진단이 다르다 ($_tw8b · $_tw8c)$(_diag "$T/py.err")" "tests-tampered/nonce-mentioned · tests-no-evidence/non-canonical-cmd"

# ── TW8b after 출력 후처리 — 정본 afterCmd 로 바로 시작하고 꼬리가 파이프·리다이렉트·다음 명령이면 정본 after 와 같다(기록된다).
#  꼬리가 nonce·결과 디렉터리 이름을 언급하거나, afterCmd 에 공백 없이 글자가 이어지거나(nonce 변조), 앞에 접두가 붙으면 받지 않는다.
_tw8a=$(_twq "$TW/prep.json" 'd["afterCmd"]'); _tw8n=$(_twq "$TW/prep.json" 'd["nonce"]'); _tw8gd=$(_twcd "$TW/r")
_tw8acc=""; _i=0
for _sfx in " | jq -c '.action, .scriptPath, .args'" \
            " > $TW/after4.json; python3 -c 'import json;d=json.load(open(\"$TW/after4.json\"));print(d[\"action\"])'" \
            " | python3 -c 'import json,sys;d=json.load(sys.stdin);print(json.dumps(d[\"args\"]))'"; do
  _i=$((_i+1)); twtx "$TW/c8a$_i/projects/p1/s1.jsonl" "" "$_tw8a$_sfx"; mkdir -p "$TW/c8a$_i/projects/p1/s1/subagents/workflows/wf_1"
  _tw8acc="$_tw8acc[$(twrec "$TW/c8a$_i" "$TW/r" "$_twl" "$TW/c8a$_i/projects/p1/s1/subagents/workflows/wf_1")]"
done
[ "$_tw8acc" = "[('recorded', None, None)][('recorded', None, None)][('recorded', None, None)]" ] \
  && ok "TW8b: 정본 afterCmd 뒤 출력 후처리(| jq · > 파일; python3 · | python3)는 정본 after 와 같아 기록된다" \
  || ng "TW8b: after 출력 후처리가 거부됐다 ($_tw8acc · $(tail -3 "$TW/rec.out" | tr '\n' ' '))$(_diag "$T/py.err")" "recorded ×3"
_tw8rej=""; _i=0
for _cmd in "$_tw8a; rm -rf $_tw8gd/claude-pre*.tests/$_tw8n/result.json" \
            "$_tw8a && rm -rf $_tw8gd/claude-preflight.tests" \
            "$_tw8a-x | jq ." \
            "PF_X=1 $_tw8a | jq ."; do
  _i=$((_i+1)); twtx "$TW/c8r$_i/projects/p1/s1.jsonl" "" "$_cmd"; mkdir -p "$TW/c8r$_i/projects/p1/s1/subagents/workflows/wf_1"
  _tw8rej="$_tw8rej[$(twrec "$TW/c8r$_i" "$TW/r" "$_twl" "$TW/c8r$_i/projects/p1/s1/subagents/workflows/wf_1")]"
done
_t8t="('refused', 'tests-tampered', 'nonce-mentioned')"
[ "$_tw8rej" = "[$_t8t][$_t8t][$_t8t][$_t8t]" ] \
  && ok "TW8b: after 꼬리가 nonce 를 언급(rm …/<nonce>/result.json) · 결과 디렉터리를 언급(rm -rf …/claude-preflight.tests) · 공백 없이 이어짐(<after>-x) · 접두(PF_X=1 …)면 tests-tampered" \
  || ng "TW8b: after 꼬리 거부 판정이 다르다 ($_tw8rej)$(_diag "$T/py.err")" "tests-tampered ×4"
# 판정 함수 직접 — 전사에 nonce 가 낱말로 안 남는 꼴(<after>x · 단독 &)도 정본 after 로 받지 않는다
_tw8f=$(python3 - "$TEVW" "$_tw8a" "$_tw8n" <<'PY2' 2>"$T/py.err"
import importlib.util, sys
sp = importlib.util.spec_from_file_location('te', sys.argv[1]); te = importlib.util.module_from_spec(sp); sp.loader.exec_module(te)
a, n = sys.argv[2], sys.argv[3]
f = lambda t: te._after_with_output_suffix(a + t, a, n)
print([f(t) for t in ('x', '2>&1 | jq .', ' &', ' < /dev/null', ' &> o', ' 2>&1 | tail -3', '\npython3 -c 1', ' >> o', ' || true', ' 1> o')])
PY2
)
[ "$_tw8f" = "[False, False, False, False, False, True, True, True, True, True]" ] \
  && ok "TW8b: 꼬리 판정 함수 — <after>x · <after>2>&1(nonce 뒤 공백 없음) · 단독 & · < · &> 는 받지 않고 2>&1 | · 줄바꿈 · >> · || · 1> 는 받는다" \
  || ng "TW8b: 꼬리 판정 함수 결과가 다르다 ($_tw8f)$(_diag "$T/py.err")" "[False ×5, True ×5]"

# ── TW9 FAIL — 워크플로 없이 tests-failed: 실패 목록(log·꼬리)·findingIds·prior 파일, 그 nonce 의 스냅숏은 거둔다.
: > "$TW/r/skills/preflight/broken"; git -C "$TW/r" add -A
twprep "$TW/r" >/dev/null; TWF1=$(_twq "$TW/prep.json" 'd.get("nonce")')
python3 "$TEVW" cmds "$TW/r" "$TWF1" > "$TW/cmds9.json" 2>"$TW/cmds.err"
_tw9snap=$(_twq "$TW/cmds9.json" 'json.load(open(d["snapshots"]))["snapshots"]["target"]["path"]')
twrun
_tw9=$(python3 - "$TW/after.json" "$(_twcd "$TW/r")" "$TWF1" <<'PY' 2>"$T/py.err"
import json, os, sys
a = json.load(open(sys.argv[1])); n = sys.argv[3]
f = a['failed'][0]
reg = [json.loads(l) for l in open(os.path.join(sys.argv[2], 'claude-preflight.snapshots')) if l.strip()] if os.path.exists(os.path.join(sys.argv[2], 'claude-preflight.snapshots')) else []
print(a['action'], a['round'], f['rule'], os.path.isfile(f['log']), '❌ wire case' in f['tail'], a['findingIds'],
      json.load(open(a['priorFile'])) == a['findingIds'], any(r.get('key') == n for r in reg), 'args' in a, '--round=2' in a['next'])
PY
)
[ "$_tw9" = "tests-failed 1 regression-suite True True ['test-runner:regression-suite@skills/preflight/meta-test.sh'] True False False True" ] && [ ! -e "$_tw9snap" ] \
  && ok "TW9: FAIL 이면 tests-failed — 실패(rule·log·꼬리)·findingIds·prior 파일·다음 라운드 명령, 워크플로 인자 없음, 그 nonce 스냅숏은 지워진다" \
  || ng "TW9: tests-failed 가 다르다 ($_tw9 · snap=$( [ -e "$_tw9snap" ] && echo left || echo gone))$(_diag "$TW/after.err")$(_diag "$T/py.err")" "tests-failed 1 regression-suite … False False True · 스냅숏 없음"

# ── TW10 왕복 — tests-failed 의 priorFile 을 다음 라운드 --prior 로 넘기면 같은 결함이 재발로 세진다.
#  지적 id 계산은 preflight.js findingId 와 같다(두 구현을 같은 지적으로 대조한다).
_tw10p=$(_twq "$TW/after.json" 'd["priorFile"]'); _tw10ids=$(_twq "$TW/after.json" 'json.dumps(d["findingIds"])')
twprep "$TW/r" --round=2 --prior="$_tw10p" >/dev/null
twrun
_tw10=$(_twq "$TW/after.json" 'd["round"], d["recurrence"]["recurred"] == d["findingIds"] == json.loads(sys.argv[2]), d["recurrence"]["new"]' "$_tw10ids")
_tw10r=$(_twq "$TW/after.json" 'json.dumps(json.load(open(d["resultsPath"] + "/result.json"))["findings"])')
{ sed -n '/BEGIN finding-id/,/END finding-id/p' "$PJT"
  printf 'const fs = %s; const repo = %s;\n' "$_tw10r" "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$(git -C "$TW/r" rev-parse --show-toplevel)")"
  printf 'console.log(JSON.stringify([...new Set(fs.map(f => "test-runner:" + findingId(f, { repo })))]));\n'; } > "$TW/fid.cjs"
_tw10j=$(node "$TW/fid.cjs" 2>"$TW/fid.err")
# 경로·심볼 정규화 갈래(스냅숏 절대경로·./·괄호·:: 심볼)도 두 구현이 같다
_tw10s=$(python3 - "$PFR" <<'PY' 2>"$T/py.err"
import json, re, sys
src = open(sys.argv[1]).read()
body = src.split('def finding_id(f, repo):', 1)[1].split('\n# preflight.js recurrence', 1)[0]
ns = {'re': re}; exec('def finding_id(f, repo):' + body, ns)
cases = [{'rule': 'type-error', 'file': '/tmp/pf-snap.AbC12/src/a.ts', 'symbol': 'TS2322'},
         {'rule': 'lint-error', 'file': './src/b.ts', 'symbol': '@typescript-eslint/no-unused-vars'},
         {'rule': 'new-test-failure', 'file': '/R/x/test/c.test.ts', 'symbol': 'Svc.retry(x)'},
         {'rule': 'not-verified', 'file': '', 'symbol': 'a::B#c'}]
print(json.dumps(cases)); print(json.dumps([ns['finding_id'](c, '/R/x') for c in cases], separators=(',', ':')))
PY
)
{ sed -n '/BEGIN finding-id/,/END finding-id/p' "$PJT"
  printf 'const cs = %s;\nconsole.log(JSON.stringify(cs.map(f => findingId(f, { repo: "/R/x" }))));\n' "$(printf '%s\n' "$_tw10s" | head -1)"; } > "$TW/fid2.cjs"
_tw10sj=$(node "$TW/fid2.cjs" 2>"$TW/fid.err")
[ "$_tw10" = "2 True []" ] && [ "$_tw10j" = "$_tw10ids" ] && [ "$_tw10sj" = "$(printf '%s\n' "$_tw10s" | tail -1)" ] \
  && ok "TW10: tests-failed 의 priorFile 을 --prior 로 넘기면 같은 결함이 recurrence.recurred 로 이어진다 · 지적 id 는 preflight.js findingId 와 같다(정규화 갈래 포함)" \
  || ng "TW10: 왕복이 어긋난다 ($_tw10 · py=$_tw10ids js=$_tw10j · 정규화 py=$(printf '%s\n' "$_tw10s" | tail -1) js=$_tw10sj)$(_diag "$TW/fid.err")" "2 True [] · 같은 id"
# 직전 라운드의 다른 lane id 는 워크플로가 안 돌아 다시 보지 못했다 — priorFile 이 test-runner id 다음에 그대로(중복 없이) 이어
#  다음 라운드에서 같은 지적이 나오면 재발로 센다. 형식이 틀린 id(lane: 없음)는 recurrence 처럼 버린다.
python3 -c 'import json,sys; json.dump(json.loads(sys.argv[2]) + ["code-reviewer:logic-error@a.ts#f", "pr-quality:title-format", "code-reviewer:logic-error@a.ts#f", "noprefix"], open(sys.argv[1], "w"))' \
  "$TW/prior10b.json" "$_tw10ids" 2>"$T/py.err"
twprep "$TW/r" --round=3 --prior="$TW/prior10b.json" >/dev/null
twrun
_tw10b=$(_twq "$TW/after.json" 'd["round"], json.load(open(d["priorFile"])) == d["findingIds"] + ["code-reviewer:logic-error@a.ts#f", "pr-quality:title-format"], d["recurrence"]["unchecked"]')
[ "$_tw10b" = "3 True ['code-reviewer:logic-error@a.ts#f', 'pr-quality:title-format']" ] \
  && ok "TW10: tests-failed 의 priorFile 은 test-runner id 다음에 직전 라운드의 다른 lane id 를 중복 없이 잇는다 (워크플로가 안 돌아 못 본 지적의 재발 셈을 다음 라운드로)" \
  || ng "TW10: 다른 lane 의 직전 id 가 priorFile 에서 빠졌다 ($_tw10b)$(_diag "$TW/after.err")$(_diag "$T/py.err")" "3 True [code-reviewer…, pr-quality…]"
rm -f "$TW/r/skills/preflight/broken"; git -C "$TW/r" add -A

# ── TW11 FALLBACK — 러너를 정하지 못한 레포는 워크플로(에이전트 경로)로 가고 testsFallback 을 싣는다. 표시 없는 기록은
#  그 nonce 의 결과가 FALLBACK 일 때 받는다.
mkdir -p "$TW/g"; git -C "$TW/g" init -q -b main; git -C "$TW/g" config user.email t@t; git -C "$TW/g" config user.name t
printf '{"name":"g","scripts":{"test":"make check"}}\n' > "$TW/g/package.json"; echo 'module.exports = 1;' > "$TW/g/a.js"
git -C "$TW/g" add -A; git -C "$TW/g" "$G" -qm init; echo 'module.exports = 2;' > "$TW/g/a.js"; git -C "$TW/g" add -A
twprep "$TW/g" >/dev/null; twrun
_tw11=$(_twq "$TW/after.json" 'd["action"], "tests" in d["args"], sorted(d["args"].get("testsFallback", {})), d["args"]["testsFallback"]["runner"]["kind"]')
_tw11l=$(python3 -c 'import json,sys; print(json.dumps({k: "PASS" for k in json.load(open(sys.argv[1]))["selected"]}))' "$(git -C "$TW/g" rev-parse --absolute-git-dir)/claude-preflight.classify.json" 2>"$T/py.err")
twtx "$TW/c11/projects/p1/s1.jsonl"
python3 - "$TW/c11/projects/p1/s1/subagents/workflows/wf_1" "$(git -C "$TW/g" rev-parse --absolute-git-dir)/claude-preflight.classify.json" <<'PY' 2>"$T/py.err"
import json, os, sys, time
d, cj = sys.argv[1], sys.argv[2]
os.makedirs(d, exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.500Z'
for i, l in enumerate(json.load(open(cj))['selected']):
    rows = [{'type': 'user', 'timestamp': iso(40), 'message': {'role': 'user', 'content': f'lane {l} prompt'}},
            {'type': 'assistant', 'timestamp': iso(39), 'message': {'content': [{'type': 'tool_use', 'id': f'a{i}', 'name': 'Bash', 'input': {'command': 'git diff --stat'}}]}},
            {'type': 'assistant', 'timestamp': iso(30), 'message': {'content': [{'type': 'tool_use', 'id': f'o{i}', 'name': 'StructuredOutput', 'input': {'lane': l, 'verdict': 'PASS', 'findings': []}}]}}]
    open(os.path.join(d, f'agent-l{i:04d}.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in rows) + '\n')
PY
_tw11r=$(twrec "$TW/c11" "$TW/g" "$_tw11l" "$TW/c11/projects/p1/s1/subagents/workflows/wf_1")
[ "$_tw11" = "workflow False ['nonce', 'resultSha256', 'runner'] undetermined" ] && [ "$_tw11r" = "('recorded', None, None)" ] \
  && ok "TW11: 러너 미정(FALLBACK)이면 after-tests 가 testsFallback 을 실은 워크플로를 내고, 표시 없는 에이전트 경로 기록은 그 FALLBACK 증거로 받는다" \
  || ng "TW11: FALLBACK 경로가 다르다 ($_tw11 · $_tw11r · $(tail -3 "$TW/rec.out" | tr '\n' ' '))" "workflow False [...] undetermined · recorded"

# ── TW12 FAIL 우선 · 원인 이어 붙이기 · 기준선 거부 사유 — run-tests.py 의 판정(합성 분류로 일꾼만 본다)
mkdir -p "$TW/u"; git -C "$TW/u" init -q -b main; git -C "$TW/u" config user.email t@t; git -C "$TW/u" config user.name t
printf '{"name":"u","scripts":{"test":"make check"}}\n' > "$TW/u/package.json"; printf 'module.exports = {};\n' > "$TW/u/jest.config.js"
printf 'x\n' > "$TW/u/a.ts"; rm -f "$TW/u/jest.config.js"; git -C "$TW/u" add -A; git -C "$TW/u" "$G" -qm init
twsyn(){ python3 - "$TW/u" "$1" "$2" "$SNW" "$TW/tmp" <<'PY' 2>"$T/py.err"
import json, os, subprocess, sys
r, name, tm, tool, tmp = sys.argv[1:6]
tm = json.loads(tm)
p = subprocess.run(['bash', tool, 'create', r, 'HEAD'], capture_output=True, text=True, env={**os.environ, 'TMPDIR': tmp})
s = json.loads(p.stdout)
n = os.urandom(6).hex()
cls = {'runNonce': n, 'repo': r, 'mode': 'commit', 'snapshot': {'tree': s['tree'], 'checkout': True, 'baseline': tm.pop('_baseline', None), 'mutation': False, 'token': '<스냅숏>'},
       'selected': {'test-runner': tm.pop('_files', [])}, 'laneMeta': {'test-runner': tm}}
snaps = {'target': {'path': s['path'], 'tree': s['tree'], 'runNonce': n}}
if cls['snapshot']['baseline'] and tm.get('_baseline_ok'):
    b = json.loads(subprocess.run(['bash', tool, 'create', r, cls['snapshot']['baseline']], capture_output=True, text=True, env={**os.environ, 'TMPDIR': tmp}).stdout)
    snaps['baseline'] = {'path': b['path'], 'tree': b['tree'], 'runNonce': n}
elif cls['snapshot']['baseline']:
    snaps['baseline'] = {'path': '/nonexistent/pf-snap.Gone01', 'tree': s['tree'], 'runNonce': n}
tm.pop('_baseline_ok', None)
json.dump(cls, open(f'{r}/../{name}.cls.json', 'w')); json.dump({'snapshots': snaps}, open(f'{r}/../{name}.snaps.json', 'w'))
print(n)
PY
}
twrt(){ local n="$1" c="$TW/$2.cls.json" s="$TW/$2.snaps.json" o i
  bash "$HOME/.claude/skills/preflight/run-tests.sh" start "$TW/u" "$n" --snapshots="$s" --classify="$c" >/dev/null 2>>"$TW/run.err"
  for i in 1 2 3 4 5 6; do o=$(PF_WAIT=10 bash "$HOME/.claude/skills/preflight/run-tests.sh" wait "$TW/u" "$n" 2>>"$TW/run.err"); case "$o" in *pf-tests-done*) break ;; esac; done
  printf '%s/claude-preflight.tests/%s/result.json' "$(cd "$TW/u" && cd "$(git rev-parse --git-common-dir)" && pwd -P)" "$n"; }
# 러너 미정 — scripts.test 가 jest·node --test 가 아니고 jest 설정도 없다. 첫째는 회귀 명령이 실패하고, 둘째는 돌릴 것이 없다.
_n1=$(twsyn fb1 '{"tscOnly": false, "suites": [{"name": "plain", "marker": "x", "cmd": "false", "why": ["a.ts"]}]}')
_n2=$(twsyn fb2 '{"tscOnly": false}')
_tw12a=$(_twq "$(twrt "$_n1" fb1)" 'd["status"], d["runner"]["kind"]'); _tw12b=$(_twq "$(twrt "$_n2" fb2)" 'd["status"], d["runner"]["kind"]')
[ "$_tw12a" = "FAIL undetermined" ] && [ "$_tw12b" = "FALLBACK undetermined" ] \
  && ok "TW12: 러너를 못 정했어도 blocking(회귀 명령 실패)이 있으면 FAIL 이 FALLBACK 보다 앞이다 · blocking 이 없으면 FALLBACK" \
  || ng "TW12: 상태 우선순위가 다르다 ($_tw12a / $_tw12b)$(_diag "$TW/run.err")" "FAIL undetermined / FALLBACK undetermined"
# 같은 키(not-verified, 파일 없음)의 두 원인 — eslint 를 못 돌림 + jest 를 못 돌림 — 이 둘 다 summary·logs 에 남는다
printf 'module.exports = {};\n' > "$TW/u/jest.config.js"; printf '{}\n' > "$TW/u/.eslintrc.json"; printf 'y\n' > "$TW/u/b.ts"
git -C "$TW/u" add -A; git -C "$TW/u" "$G" -qm two
_n3=$(twsyn nv '{"tscOnly": false, "eslintConfig": true, "_files": ["b.ts"]}')
_tw12c=$(_twq "$(twrt "$_n3" nv)" '[(("eslint" in f["summary"]) and ("테스트 러너" in f["summary"]), sorted(f["logs"])) for f in d["findings"] if f["rule"] == "not-verified" and not f["file"]]')
[ "$_tw12c" = "[(True, ['eslint.target.log', 'jest.target.log'])]" ] \
  && ok "TW12: 같은 키의 not-verified 두 원인(eslint·테스트 러너)을 버리지 않고 summary 와 logs 에 함께 남긴다" \
  || ng "TW12: 둘째 원인이 사라졌다 ($_tw12c)$(_diag "$T/py.err")" "[(True, ['eslint.target.log', 'jest.target.log'])]"
# 기준선 스냅숏을 거부한 사유가 결과에 남는다
_n4=$(twsyn bl "{\"tscOnly\": false, \"_baseline\": \"$(git -C "$TW/u" rev-parse HEAD)\"}")
_tw12d=$(_twq "$(twrt "$_n4" bl)" '"baseline" in d["snapshotErrors"] and "경로가 없다" in d["snapshotErrors"]["baseline"]')
_n5=$(twsyn bl2 "{\"tscOnly\": false, \"_baseline\": \"$(git -C "$TW/u" rev-parse HEAD)\", \"_baseline_ok\": true}")
_tw12e=$(_twq "$(twrt "$_n5" bl2)" 'd["snapshotErrors"], d["baselineTree"] is not None')
[ "$_tw12d" = True ] && [ "$_tw12e" = "{} True" ] && ok "TW12: 기준선 스냅숏을 거부한 사유가 result.snapshotErrors.baseline 에 남는다 (받은 기준선이면 비어 있다)" \
  || ng "TW12: 기준선 거부 사유 기록이 다르다 ($_tw12d · $_tw12e)$(_diag "$T/py.err")" "True · {} True"

# ── TW13 스냅숏 등록 실패 — 등록하지 못한 스냅숏은 지우고 snapshotError 로 돌린다(남은 pf-snap.* 없음)
twrepo "$TW/r13"; "$CL" "$TW/r13" "$G" > "$TW/c13.json" 2>/dev/null
_tw13b=$(ls -d "$TW/tmp"/pf-snap.* 2>/dev/null | wc -l | tr -d ' ')
PF_SNAP_FAIL_REGISTER=1 TMPDIR="$TW/tmp" bash "$PFR" snapshots "$TW/r13" "$TW/c13.json" > "$TW/s13.json" 2>"$TW/s13.err"
_tw13=$(_twq "$TW/s13.json" 'd["snapshots"], "등록하지 못했다" in d.get("snapshotError", "")')
_tw13a=$(ls -d "$TW/tmp"/pf-snap.* 2>/dev/null | wc -l | tr -d ' ')
[ "$_tw13" = "{} True" ] && [ "$_tw13a" = "$_tw13b" ] \
  && ok "TW13: snapshot.sh register 가 실패하면 그 스냅숏을 지우고 snapshotError(등록하지 못했다)로 돌린다" \
  || ng "TW13: 등록 실패 처리가 다르다 ($_tw13 · pf-snap ${_tw13b}→$_tw13a)$(_diag "$TW/s13.err")" "{} True · 남은 스냅숏 없음"
# gate-args(옛 인자 경로)는 test-runner 를 고른 분류를 받지 않는다 — run-tests 를 거치지 않은 워크플로는 기록이 거부한다
TMPDIR="$TW/tmp" bash "$PFR" gate-args "$TW/r13" "$G" > "$TW/ga.out" 2>"$TW/ga.err"; _tw13g=$?
[ "$_tw13g" = 2 ] && [ ! -s "$TW/ga.out" ] && grep -qF 'prepare' "$TW/ga.err" \
  && ok "TW13: gate-args 는 test-runner 를 고른 분류에 exit 2 · 출력 없음 (prepare 로 안내)" \
  || ng "TW13: gate-args 가 test-runner 분류에 인자를 냈다 (rc=$_tw13g)$(_diag "$TW/ga.err")" "exit 2 · 출력 없음"

# ── TW14 결과 자리 정리 — prepare 시작에서 24시간 지난 <nonce> 디렉터리·<nonce>.*.json 만 지운다. 같은 워크트리의 앞 분류 스냅숏은
#  거두지 않는다 — 같은 워크트리에서 겹쳐 도는 게이트의 스냅숏을 지키는 계약(engine.sh SNP-a)이 먼저다.
twrepo "$TW/r14"
twprep "$TW/r14" >/dev/null; _tw14n1=$(_twq "$TW/prep.json" 'd["nonce"]')
_tw14s1=$(python3 -c 'import json,sys,subprocess; c=json.loads(subprocess.run(["python3",sys.argv[1],"cmds",sys.argv[2],sys.argv[3]],capture_output=True,text=True).stdout); print(json.load(open(c["snapshots"]))["snapshots"]["target"]["path"])' "$TEVW" "$TW/r14" "$_tw14n1" 2>"$T/py.err")
_tw14root="$(_twcd "$TW/r14")/claude-preflight.tests"
mkdir -p "$_tw14root/aaaa00000000" "$_tw14root/bbbb00000000"; : > "$_tw14root/aaaa00000000.prepare.json"
touch -t 202001010000 "$_tw14root/aaaa00000000" "$_tw14root/aaaa00000000.prepare.json"
twprep "$TW/r14" >/dev/null
_tw14c="$([ -e "$_tw14root/aaaa00000000" ] && echo y || echo n)$([ -e "$_tw14root/aaaa00000000.prepare.json" ] && echo y || echo n)$([ -e "$_tw14root/bbbb00000000" ] && echo y || echo n)$([ -e "$_tw14root/$_tw14n1.prepare.json" ] && echo y || echo n)$([ -d "$_tw14s1" ] && echo y || echo n)"
[ "$_tw14c" = nnyyy ] \
  && ok "TW14: prepare 가 결과 자리의 24시간 지난 항목만 지운다 (갓 만든 결과·앞 분류의 상태 파일·스냅숏은 남는다)" \
  || ng "TW14: 결과 자리 정리가 다르다 ($_tw14c)$(_diag "$TW/prep.err")" "nnyyy"
bash "$SNW" reap "$TW/r14" --older-than=0 2>/dev/null

# ── TW16 호출자 환경 누수 — start 를 PF_CLS_DIR·CLAUDE_CONFIG_DIR 를 export 한 셸에서 불러도 회귀 명령은 그 값을 받지 않는다
#  (픽스처 meta-test.sh 는 PF_*·CLAUDE_CONFIG_DIR 를 받으면 실패한다). 걸러 낸 이름(값 없음)은 결과에 남는다.
twrepo "$TW/r16"; twprep "$TW/r16" >/dev/null
( export PF_CLS_DIR="$TW/leak" CLAUDE_CONFIG_DIR="$TW/leakcfg" PF_WIRE_PROBE=1; twrun )
_tw16=$(_twq "$TW/after.json" 'd["action"], "tests" in d["args"]')
_tw16r=$(python3 -c 'import json,sys,subprocess; c=json.loads(subprocess.run(["python3",sys.argv[1],"cmds",sys.argv[2],sys.argv[3]],capture_output=True,text=True).stdout); r=json.load(open(c["resultDir"]+"/result.json")); print(r["status"], all(x in r["envDropped"] for x in ("PF_CLS_DIR","CLAUDE_CONFIG_DIR","PF_WIRE_PROBE","PF_LOG")))' "$TEVW" "$TW/r16" "$(_twq "$TW/prep.json" 'd["nonce"]')" 2>"$T/py.err")
[ "$_tw16" = "workflow True" ] && [ "$_tw16r" = "PASS True" ] \
  && ok "TW16: 호출 셸이 export 한 PF_*·CLAUDE_CONFIG_DIR 는 회귀 명령에 넘어가지 않는다 (PASS · 걸러 낸 이름이 envDropped 에)" \
  || ng "TW16: 호출자 환경이 회귀 명령에 샜다 ($_tw16 · $_tw16r · $(tail -3 "$TW/wait.out" | tr '\n' ' '))$(_diag "$T/py.err")" "workflow True · PASS True"

# ── TW17 scripts.test 의 환경 접두 — `cross-env VAR=v jest` 의 할당을 러너 환경에 넣는다. 셸 치환이 든 꼴은 옮기지 않고 사유를 남긴다.
#  가짜 jest(node_modules/.bin/jest)는 WIRE_FLAG=on 일 때만 통과하는 --json 결과를 쓴다.
mkdir -p "$TW/v"; git -C "$TW/v" init -q -b main; git -C "$TW/v" config user.email t@t; git -C "$TW/v" config user.name t
mkdir -p "$TW/v/node_modules/.bin"
cat > "$TW/v/node_modules/.bin/jest" <<'EOF'
#!/bin/bash
for a in "$@"; do case "$a" in --outputFile=*) out="${a#--outputFile=}" ;; esac; done
st=failed; [ "${WIRE_FLAG:-}" = on ] && st=passed
np=0; nf=1; [ "$st" = passed ] && { np=1; nf=0; }
printf '{"numPassedTests":%s,"numFailedTests":%s,"numTotalTests":1,"numFailedTestSuites":%s,"testResults":[{"name":"%s/flag.test.js","status":"%s","assertionResults":[{"status":"%s","fullName":"flag is on"}]}]}\n' "$np" "$nf" "$nf" "$PWD" "$st" "$st" > "$out"
[ "$st" = passed ]
EOF
chmod +x "$TW/v/node_modules/.bin/jest"; printf 'module.exports = {};\n' > "$TW/v/jest.config.js"; printf 'x\n' > "$TW/v/a.js"
printf 'node_modules\n' > "$TW/v/.gitignore"
twsv(){ printf '{"name":"v","scripts":{"test":%s}}\n' "$1" > "$TW/v/package.json"; git -C "$TW/v" add -A; git -C "$TW/v" "$G" -qm "s$2"
  python3 - "$TW/v" "v$2" "$SNW" "$TW/tmp" <<'PY' 2>"$T/py.err"
import json, os, subprocess, sys
r, name, tool, tmp = sys.argv[1:5]
s = json.loads(subprocess.run(['bash', tool, 'create', r, 'HEAD'], capture_output=True, text=True, env={**os.environ, 'TMPDIR': tmp}).stdout)
n = os.urandom(6).hex()
cls = {'runNonce': n, 'repo': r, 'mode': 'commit', 'snapshot': {'tree': s['tree'], 'checkout': True, 'baseline': None, 'mutation': False, 'token': '<스냅숏>'},
       'selected': {'test-runner': []}, 'laneMeta': {'test-runner': {'tscOnly': False}}}
json.dump(cls, open(f'{r}/../{name}.cls.json', 'w')); json.dump({'snapshots': {'target': {'path': s['path'], 'tree': s['tree'], 'runNonce': n}}}, open(f'{r}/../{name}.snaps.json', 'w'))
print(n)
PY
}
twrtv(){ local n="$1" o i
  bash "$HOME/.claude/skills/preflight/run-tests.sh" start "$TW/v" "$n" --snapshots="$TW/$2.snaps.json" --classify="$TW/$2.cls.json" >/dev/null 2>>"$TW/run.err"
  for i in 1 2 3 4 5 6; do o=$(PF_WAIT=10 bash "$HOME/.claude/skills/preflight/run-tests.sh" wait "$TW/v" "$n" 2>>"$TW/run.err"); case "$o" in *pf-tests-done*) break ;; esac; done
  printf '%s/claude-preflight.tests/%s/result.json' "$(_twcd "$TW/v")" "$n"; }
_v1=$(twsv '"cross-env WIRE_FLAG=on jest --config=jest.config.js"' 1); _tw17a=$(_twq "$(twrtv "$_v1" v1)" 'd["status"], d["runner"].get("scriptsTestEnv"), d["runner"].get("envNames")')
_v2=$(twsv '"WIRE_FLAG=on jest"' 2); _tw17b=$(_twq "$(twrtv "$_v2" v2)" 'd["status"], d["runner"].get("scriptsTestEnv")')
_v3=$(twsv '"WIRE_FLAG=$FLAG jest"' 3); _tw17c=$(_twq "$(twrtv "$_v3" v3)" 'd["status"], d["runner"].get("scriptsTestEnv")')
[ "$_tw17a" = "PASS ok ['WIRE_FLAG']" ] && [ "$_tw17b" = "PASS ok" ] && [ "$_tw17c" = "FAIL unparsed:expansion(WIRE_FLAG)" ] \
  && ok "TW17: scripts.test 앞의 VAR=v·cross-env 할당을 jest 실행 환경에 넣는다 (이름만 결과에) · 셸 치환이 든 꼴은 옮기지 않고 unparsed 사유를 남긴다" \
  || ng "TW17: scripts.test 환경 접두 처리가 다르다 ($_tw17a / $_tw17b / $_tw17c)$(_diag "$TW/run.err")" "PASS ok ['WIRE_FLAG'] / PASS ok / FAIL unparsed:expansion(WIRE_FLAG)"

# ── TW18 --prior 가 결과 자리의 오래된 <nonce>.prior.json 이어도 같은 prepare 의 결과 정리가 먼저 지우지 않는다(복사한 뒤 정리)
twrepo "$TW/r18"
_tw18root="$(_twcd "$TW/r18")/claude-preflight.tests"; mkdir -p "$_tw18root"
printf '["test-runner:regression-suite@x.sh"]\n' > "$_tw18root/cccc00000000.prior.json"; touch -t 202001010000 "$_tw18root/cccc00000000.prior.json"
_tw18rc=$(twprep "$TW/r18" --round=2 --prior="$_tw18root/cccc00000000.prior.json")
_tw18=$(python3 -c 'import json,sys,subprocess; p=json.load(open(sys.argv[1])); c=json.loads(subprocess.run(["python3",sys.argv[2],"cmds",sys.argv[3],p["nonce"]],capture_output=True,text=True).stdout); print(json.load(open(c["resultDir"]+".prepare.json"))["workflow"]["args"].get("priorFindings"))' "$TW/prep.json" "$TEVW" "$TW/r18" 2>"$T/py.err")
[ "$_tw18rc" = 0 ] && [ "$_tw18" = "['test-runner:regression-suite@x.sh']" ] && [ ! -e "$_tw18root/cccc00000000.prior.json" ] \
  && ok "TW18: --prior 를 복사한 뒤 결과 자리를 정리한다 — 24시간 지난 prior 파일도 다음 라운드 priorFindings 로 이어진다" \
  || ng "TW18: --prior 가 정리에 먼저 지워졌다 (rc=$_tw18rc · $_tw18)$(_diag "$TW/prep.err")" "0 · ['test-runner:regression-suite@x.sh'] · 파일은 정리됨"
bash "$SNW" reap "$TW/r18" --older-than=0 2>/dev/null

# ── TW19 큰 inventory — 테스트가 많은 레포(2026-12-01 재현: jest 7,096개·한국어 이름, 데이터 스크립트 1,250,203바이트)에서도
#  데이터 스크립트가 workflow({scriptPath}) 한도(UTF-8 524,288바이트) 안에 든다. inventory 는 실패 → 이 분류의 test-runner 파일 →
#  나머지 순 400건이고 inventoryTotal 이 전체 건수다. 이름이 아주 길면 예산(480,000바이트)에 맞게 반씩 더 줄인다.
#  합성 lane 은 inventoryTotal 을 전체 건수로 보고한다.
twrepo "$TW/r19"; twprep "$TW/r19" >/dev/null; twrun
_tw19n=$(_twq "$TW/prep.json" 'd["nonce"]')
_tw19rp="$(_twcd "$TW/r19")/claude-preflight.tests/$_tw19n/result.json"
_tw19a="$(_twq "$TW/prep.json" 'd["afterCmd"]')"
# <이름 길이> → result.json 의 inventory 를 7,096건(마지막 파일만 이 분류의 test-runner 파일, 실패 3건)으로 바꾸고 after 를 다시 부른다
tw19(){ python3 - "$_tw19rp" "$1" <<'PY2' 2>"$T/py.err"
import json, sys
p, ln = sys.argv[1], int(sys.argv[2])
r = json.load(open(p, encoding='utf-8'))
inv = []
for i in range(7096):
    f = 'skills/preflight/x.sh' if i >= 7090 else f'src/모듈{i // 40:03d}/서비스.spec.ts'
    inv.append({'file': f, 'name': (f'주문 {i:04d} 은 취소한 뒤에도 결제 기록을 남긴다 ' * 120)[:ln], 'passed': i not in (10, 20, 30)})
r['inventory'] = inv
open(p, 'w', encoding='utf-8').write(json.dumps(r, ensure_ascii=False))
PY2
  _pytb $LINENO; bash -c "$_tw19a" > "$TW/after19.json" 2>"$TW/after19.err"; }
tw19chk(){ python3 - "$TW/after19.json" "$_tw19rp" <<'PY2' 2>"$T/py.err"
import hashlib, json, re, sys
a = json.load(open(sys.argv[1])); t = a['args']['tests']
raw = open(t['script'], 'rb').read()
lit = re.search(r'^return (".*");$', raw.decode('utf-8'), re.M).group(1)
txt = json.loads(lit); d = json.loads(txt); inv = d['inventory']
full = json.load(open(sys.argv[2], encoding='utf-8'))['inventory']
print(len(raw) <= 480000, len(inv) <= 400, d.get('inventoryTotal'), [x['passed'] for x in inv[:3]], {x['file'] for x in inv[3:9]} == {'skills/preflight/x.sh'},
      hashlib.sha256(txt.encode()).hexdigest() == t['sha256'], t['resultSha256'] == hashlib.sha256(open(sys.argv[2], 'rb').read()).hexdigest(),
      len(inv) == 400 or len(inv) < 400 and len(full) == 7096)
PY2
  _pytb $LINENO; }
tw19 60; _tw19=$(tw19chk)
_tw19bytes=$(_twq "$TW/after19.json" 'len(open(d["args"]["tests"]["script"], "rb").read())')
_tw19len=$(_twq "$TW/after19.json" '__import__("json").loads(__import__("json").loads(__import__("re").search(r"^return (\".*\");$", open(d["args"]["tests"]["script"], encoding="utf-8").read(), __import__("re").M).group(1)))["inventory"].__len__()')
python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TW/after19.json" "$TW/args19.json" 2>"$T/py.err"
twjs "$TW/args19.json"; _tw19w=$(_twq "$TW/js.out" 'd["lane"]["status"], d["receiptLane"].get("via")')
# loadTests 구간을 떼어 돌린다 — tracer 가 받는 합성 보고의 inventoryTotal 이 데이터 스크립트가 아니라 result.json 의 전체 건수다
{ sed -n '/BEGIN classification-load/,/END classification-load/p' "$PJT"; sed -n '/BEGIN tests-synth/,/END tests-synth/p' "$PJT"
  cat <<'ZJ'
const fs = require('fs');
const a = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const wf = async o => JSON.parse(fs.readFileSync(o.scriptPath, 'utf8').match(/^return (".*");$/m)[1]);
const cls = { runNonce: a.tests.nonce, snapshot: { tree: JSON.parse(fs.readFileSync(process.argv[3], 'utf8')).tree } };
(async () => {
    const r = await loadTests(a.tests, wf, cls);
    // findings 를 예산 때문에 자른 데이터 스크립트 — 합성 보고가 findingsTotal·원본 자리를 싣는다
    const txt = JSON.parse(fs.readFileSync(a.tests.script, 'utf8').match(/^return (".*");$/m)[1]);
    const p = JSON.parse(txt);
    const q = JSON.stringify({ ...p, findings: [{ rule: 'note', file: 'x', symbol: '', summary: 's' }], findingsTotal: 9 });
    const sp = a.tests.script + '.f.js';
    fs.writeFileSync(sp, `return ${JSON.stringify(q)};\n`);
    const r2 = await loadTests({ ...a.tests, script: sp, sha256: _sha256Hex(_utf8Encode(q)) }, wf, cls);
    console.log(JSON.stringify([r.error ?? null, r.report?.inventory?.length, r.report?.inventoryTotal, /전체 7096건/.test(r.report?.inventoryNote ?? ''),
        r.report?.findingsTotal ?? null, r2.error ?? null, r2.report?.findings?.length, r2.report?.findingsTotal, /전체 9건/.test(r2.report?.findingsNote ?? '')]));
})();
ZJ
} > "$TW/synth19.cjs"
_tw19s=$(node "$TW/synth19.cjs" "$TW/args19.json" "$_tw19rp" 2>"$TW/js.err")
tw19 3000; _tw19b=$(tw19chk)
_tw19blen=$(_twq "$TW/after19.json" '__import__("json").loads(__import__("json").loads(__import__("re").search(r"^return (\".*\");$", open(d["args"]["tests"]["script"], encoding="utf-8").read(), __import__("re").M).group(1)))["inventory"].__len__()')
[ "$_tw19" = "True True 7096 [False, False, False] True True True True" ] && [ "$_tw19len" = 400 ] \
  && [ "$_tw19b" = "True True 7096 [False, False, False] True True True True" ] && [ "$_tw19blen" -lt 400 ] \
  && [ "$_tw19w" = "PASS run-tests" ] && [ "$_tw19s" = '[null,400,7096,true,null,null,1,9,true]' ] \
  && ok "TW19: inventory 7,096건(한국어 이름)이어도 데이터 스크립트가 예산(480,000바이트) 안이다(${_tw19bytes}B) — 실패 → 변경 테스트 파일 → 나머지 순 400건 · inventoryTotal 7096 · 합성 lane PASS·보고 inventoryTotal 7096 · 잘린 findings 는 findingsTotal·원본 자리를 싣는다 · 이름이 길면 반씩 더 줄인다(${_tw19blen}건)" \
  || ng "TW19: 큰 inventory 의 데이터 스크립트가 다르다 ($_tw19 · $_tw19len / $_tw19b · $_tw19blen / $_tw19w · $_tw19s)$(_diag "$TW/after19.err")$(_diag "$T/py.err")" "True True 7096 [False, False, False] True True True True · 400 / … · <400"
bash "$SNW" reap "$TW/r19" --older-than=0 2>/dev/null

# ── TW15 문서 — 새 사유가 receipt.sh usage·SKILL.md·DECISIONS.md 에, 새 흐름이 SKILL.md 에 있다
_tw15=1
for _r in tests-marker-missing tests-not-fallback non-canonical-cmd; do
  grep -qF "$_r" "$(skill_docs)" && grep -qF "$_r" "$HOME/.claude/skills/preflight/DECISIONS.md" || _tw15=0
done
grep -qF 'tests-marker-missing' "$R" || _tw15=0
for _w in 'action=run-tests' 'after-tests' 'tests-failed' 'args.testsFallback'; do grep -qF -- "$_w" "$(skill_docs)" || _tw15=0; done
grep -qF '에이전트 모드 스위치 제거' "$HOME/.claude/skills/preflight/DECISIONS.md" || _tw15=0
[ "$_tw15" = 1 ] && ok "TW15: 새 거부 사유·흐름(run-tests·after-tests·tests-failed·FALLBACK 의 args.testsFallback)과 스위치 제거 결정이 문서에 있다" \
  || ng "TW15: 문서에 새 사유·흐름이 빠졌다" "SKILL.md·DECISIONS.md·receipt.sh"
