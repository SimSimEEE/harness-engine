#!/bin/bash
# meta-test — 게이트 1회당 하위 에이전트 토큰 측정(gate-token-measure.py): 게이트 run 판별 · message.id 중복 제거 · KST 구간 분할 ·
#  mode 신호 · 비캐시 합 · 구간 간 변화율 · --json 키 · 게이트 에이전트 집합이 정본(classify.sh·preflight.js)과 맞는가.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T 를 쓴다. 판정·게이트에는 개입하지 않는 관측 도구다.

echo "== 게이트 토큰 측정 (gate-token-measure.py) =="
GTM="$HOME/.claude/skills/preflight/gate-token-measure.py"
GTR="$T/gtm"; rm -rf "$GTR"; mkdir -p "$GTR"

# 픽스처: <root>/p1/s1/subagents/workflows/wf_*. 에이전트마다 (프롬프트, [(message.id, timestamp, (in, cc, cr, out))…]).
#  c1   commit(프롬프트) · A · secret-scanner + test-runner(같은 message.id 줄 둘 — 중복 제거 대상)  총 1655 · 비캐시 352
#  p1   pr(프롬프트) · A · pr-quality + code-reviewer                                         총 6100 · 비캐시 1100
#  aux  commit(프롬프트) · B · secret-scanner + 보조 에이전트 baseline·snapshot·snapshot-cleanup·record  총 150
#  rec  pr(record 명령) · B · record 만 — `게이트 모드` 줄 없음                                       총 4
#  kst  commit · UTC 12-01 16:00 = KST 12-02 01:00 → B                                           총 7
#  gap  commit · UTC 11-30 15:00 = KST 12-01 00:00 → A(END 배타)에도 B 에도 없다                    총 1000000
#  np1  secret-scanner + general-purpose — 집합 밖 label 이 섞였다 → 뺀다                              총 1000000
#  np2  general-purpose 만 → 뺀다
#  flp  secret-scanner · A · 실행 기록 workflowName flip-run(측정 래퍼) → measurement 로 뺀다     총 1000000
#  실행 기록(<root>/p1/s1/workflows/wf_*.json): c1 은 preflight, flp 는 flip-run. 나머지 게이트 run 5개는 기록이 없어 noRunRecord 로 센다
python3 - "$GTR/root" <<'PY' 2>"$T/py.err"
import json, os, sys
W = os.path.join(sys.argv[1], 'p1', 's1', 'subagents', 'workflows')
REQ = '[Workflow harness — user request] 사용자 요청 중계'
def task(mode): return f'[Workflow harness — computed task]\n  대상 레포: /r\n  게이트 모드: {mode}\n'
REC = {'pr': "  - `'/x/skills/preflight/receipt.sh' record pr '/r' --lanes-sha256=00`"}
def wf(name, agents, record=None):
    d = os.path.join(W, 'wf_' + name); os.makedirs(d)
    if record:
        R = os.path.join(os.path.dirname(os.path.dirname(W)), 'workflows'); os.makedirs(R, exist_ok=True)
        json.dump({'runId': 'wf_' + name, 'workflowName': record}, open(os.path.join(R, f'wf_{name}.json'), 'w'))
    with open(os.path.join(d, 'journal.jsonl'), 'w') as j:
        j.write(json.dumps({'type': 'launched'}) + '\n')
        for i, (label, prompt, msgs) in enumerate(agents):
            aid = f'a{name}{i}'
            j.write(json.dumps({'type': 'started', 'agentId': aid, 'label': label, 'phase': 'Gate'}) + '\n')
            with open(os.path.join(d, f'agent-{aid}.jsonl'), 'w') as f:
                f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': REQ}}) + '\n')
                if prompt:
                    f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': [{'type': 'text', 'text': prompt}]}}) + '\n')
                for mid, ts, (a, b, c, o) in msgs:
                    f.write(json.dumps({'type': 'assistant', 'timestamp': ts, 'message': {'id': mid, 'role': 'assistant',
                        'usage': {'input_tokens': a, 'cache_creation_input_tokens': b, 'cache_read_input_tokens': c, 'output_tokens': o}}}) + '\n')
                # 프롬프트 뒤 user 줄(도구 결과)의 모드 문자열은 프롬프트가 아니다 — 읽지 않는다
                f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': '게이트 모드: all'}}) + '\n')
t = '2026-11-20T01:00:00.000Z'
wf('c1', [('secret-scanner', task('commit'), [('m1', t, (100, 200, 1000, 10))]),
          ('test-runner', task('commit'), [('m2', '2026-11-20T01:00:05.000Z', (10, 20, 300, 5)),
                                           ('m2', '2026-11-20T01:00:05.000Z', (10, 20, 300, 5)),
                                           ('m3', '2026-11-20T01:00:09.000Z', (1, 2, 3, 4))])], record='preflight')
wf('flp', [('secret-scanner', task('commit'), [('m17', '2026-11-20T03:00:00.000Z', (1000000, 0, 0, 0))])], record='flip-run')
wf('p1', [('pr-quality', task('pr'), [('m4', '2026-11-21T02:00:00.000Z', (1000, 0, 0, 100))]),
          ('code-reviewer', task('pr'), [('m5', '2026-11-21T02:00:01.000Z', (0, 0, 5000, 0))])])
t = '2026-12-02T03:00:00.000Z'
wf('aux', [('secret-scanner', task('commit'), [('m6', t, (10, 0, 0, 0))]), ('baseline', None, [('m7', t, (20, 0, 0, 0))]),
           ('snapshot', None, [('m8', t, (30, 0, 0, 0))]), ('snapshot-cleanup', None, [('m9', t, (40, 0, 0, 0))]),
           ('record', None, [('m10', t, (50, 0, 0, 0))])])
wf('rec', [('record', REC['pr'], [('m11', '2026-12-02T05:00:00.000Z', (1, 1, 1, 1))])])
wf('kst', [('secret-scanner', task('commit'), [('m12', '2026-12-01T16:00:00.000Z', (0, 0, 0, 7))])])
wf('gap', [('secret-scanner', task('commit'), [('m13', '2026-11-30T15:00:00.000Z', (1000000, 0, 0, 0))])])
wf('np1', [('secret-scanner', task('commit'), [('m14', '2026-11-22T00:00:00.000Z', (1000000, 0, 0, 0))]),
           ('general-purpose', None, [('m15', '2026-11-22T00:00:00.000Z', (1000000, 0, 0, 0))])])
wf('np2', [('general-purpose', None, [('m16', '2026-12-02T09:00:00.000Z', (5, 0, 0, 0))])])
PY
_pytb $LINENO
_gtrc=$(python3 "$GTM" --root "$GTR/root" --window A:2026-11-17:2026-12-01 --window B:2026-12-02:2026-12-04 --json > "$GTR/out.json" 2>"$GTR/err"; echo $?)
# JSON 에서 식 하나를 뽑는다 — <python 식(r=결과, W=구간 이름→구간)>
gtq(){ python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); W={w["name"]: w for w in r["windows"]}; print(eval(sys.argv[2]))' "$GTR/out.json" "$1" 2>"$T/py.err"; _pytb $LINENO; }

# ── GT1 판별 — 집합 밖 label 이 섞인 워크플로·집합 밖만 있는 워크플로는 빼고, 보조 에이전트(baseline·snapshot·snapshot-cleanup·record)만
#  곁들인 run 과 record 만 돈 run 은 게이트로 센다. 실행 기록의 workflowName 이 preflight 가 아닌 run(flp — flip-run 측정 래퍼)은
#  label 이 게이트와 같아도 measurement 로 뺀다. 실행 기록이 없는 run 은 세고 noRunRecord 로 수만 낸다.
_gt1=$(gtq '(r["runs"], sorted(r["skipped"].items()), W["A"]["gates"], W["B"]["gates"], sorted(W["B"]["lanes"]))')
[ "$_gtrc" = 0 ] && [ "$_gt1" = "(6, [('measurement', 1), ('noRunRecord', 5), ('notPreflight', 2)], 2, 3, ['baseline', 'record', 'secret-scanner', 'snapshot', 'snapshot-cleanup'])" ] \
  && ok "GT1: 게이트 run 판별 — 비 preflight 워크플로 2개·측정 래퍼 run 1개를 빼고 보조 에이전트 포함 run·record 만 돈 run 을 센다(기록 없는 run 5)" \
  || ng "GT1: 판별이 다르다 (rc=$_gtrc · $_gt1)$(_diag "$GTR/err")" "(6, [measurement 1, noRunRecord 5, notPreflight 2], 2, 3, [baseline, record, secret-scanner, snapshot, snapshot-cleanup])"

# ── GT2 중복 제거 — 같은 message.id 의 assistant 줄은 한 번만 센다(test-runner 345, 두 번 세면 680)
_gt2=$(gtq '(W["A"]["lanes"]["test-runner"]["totalSum"], W["A"]["lanes"]["test-runner"]["calls"], W["A"]["lanes"]["secret-scanner"]["totalSum"])')
[ "$_gt2" = "(345, 1, 1310)" ] && ok "GT2: message.id 중복 제거 — test-runner 총합 345 (중복 줄 포함이면 680)" \
  || ng "GT2: 중복 제거 결과가 다르다 ($_gt2)" "(345, 1, 1310)"

# ── GT3 구간 분할 — KST 기준·END 배타: UTC 12-01 16:00(KST 12-02 01:00) 은 B, KST 12-01 00:00 은 어느 구간에도 없다
_gt3=$(gtq '(W["A"]["modes"]["*"]["totalSum"], W["B"]["modes"]["*"]["totalSum"], W["A"]["days"], W["B"]["days"], round(W["B"]["gatesPerDay"], 3))')
[ "$_gt3" = "(7755, 161, 14.0, 2.0, 1.5)" ] \
  && ok "GT3: 구간 분할 — KST 날짜·END 배타(A 7755 · B 161, 경계 run 제외) · 일평균 = 게이트 수 / 구간 일수" \
  || ng "GT3: 구간 분할이 다르다 ($_gt3)" "(7755, 161, 14.0, 2.0, 1.5)"

# ── GT4 mode — 프롬프트 `게이트 모드` 줄(첫 응답 뒤 user 줄은 보지 않는다) → 없으면 record 명령의 kind
_gt4=$(gtq '({m: g["n"] for m, g in W["A"]["modes"].items()}, {m: g["n"] for m, g in W["B"]["modes"].items()}, W["A"]["modeSource"], W["B"]["modeSource"])')
[ "$_gt4" = "({'commit': 1, 'pr': 1, '*': 2}, {'commit': 2, 'pr': 1, '*': 3}, {'prompt': 2}, {'prompt': 2, 'record': 1})" ] \
  && ok "GT4: mode — 프롬프트의 게이트 모드, 없으면 record 명령 kind(record 만 돈 PR 게이트가 pr 로 들어간다)" \
  || ng "GT4: mode 판별이 다르다 ($_gt4)" "A commit1·pr1 · B commit2·pr1 · 출처 B prompt2·record1"

# ── GT5 비캐시 = input + cache_creation + output (cache_read 제외) · 에이전트/회
_gt5=$(gtq '(W["A"]["modes"]["*"]["freshMean"], W["A"]["modes"]["commit"]["freshMean"], W["A"]["modes"]["*"]["outputMean"], round(W["B"]["modes"]["*"]["agentsPerGate"], 4))')
[ "$_gt5" = "(726, 352, 59.5, 2.3333)" ] && ok "GT5: 비캐시 합(cache_read 제외)·출력 평균·에이전트/회" \
  || ng "GT5: 비캐시·에이전트 수가 다르다 ($_gt5)" "(726, 352, 59.5, 2.3333)"

# ── GT6 변화율 — 앞 구간 대비 (B-A)/A: 총토큰 평균·중앙·비캐시 평균·에이전트/회
_gt6=$(gtq '[(c["from"], c["to"], round(c["totalMean"], 4), round(c["totalMedian"], 4), round(c["freshMean"], 4), round(c["agentsPerGate"], 4)) for c in r["changes"]]')
[ "$_gt6" = "[('A', 'B', -0.9862, -0.9982, -0.9265, 0.1667)]" ] && ok "GT6: 구간 간 변화율 (B-A)/A — 총토큰 평균·중앙·비캐시 평균·에이전트/회" \
  || ng "GT6: 변화율이 다르다 ($_gt6)" "[('A', 'B', -0.9862, -0.9982, -0.9265, 0.1667)]"

# ── GT7 --json 키 · 사람이 읽는 출력의 머리(분모 정의)·변화율 줄
_gt7=$(gtq '(sorted(r), sorted(W["A"]), sorted(W["A"]["modes"]["*"]), sorted(W["A"]["lanes"]["test-runner"]))')
python3 "$GTM" --root "$GTR/root" --window A:2026-11-17:2026-12-01 --window B:2026-12-02:2026-12-04 > "$GTR/out.txt" 2>"$GTR/err"
_gt7t=$(head -1 "$GTR/out.txt" | grep -c '^분모: 게이트 1회 = ')$(grep -c '^변화 A → B: 총토큰/회 평균 -98.6% · 총토큰/회 중앙 -99.8% · 비캐시/회 평균 -92.7% · 에이전트/회 +16.7%$' "$GTR/out.txt")
[ "$_gt7" = "(['changes', 'denominator', 'root', 'runs', 'skipped', 'windows'], ['days', 'end', 'gates', 'gatesPerDay', 'lanes', 'modeSource', 'modes', 'name', 'start'], ['agentsPerGate', 'freshMean', 'n', 'outputMean', 'totalMean', 'totalMedian', 'totalSum'], ['calls', 'callsPerGate', 'freshMean', 'totalMean', 'totalSum'])" ] \
  && [ "$_gt7t" = 11 ] && ok "GT7: --json 키 · 출력 첫 줄이 분모 정의 · 변화율 줄" \
  || ng "GT7: 출력 형태가 다르다 ($_gt7 · 머리/변화 $_gt7t)$(_diag "$GTR/err")" "키 고정 · 11"

# ── GT8 인자 — --window·--since 둘 다 없거나 둘 다 있으면 rc=2, 역순 구간도 rc=2. --since 는 한 구간
_gt8=$(python3 "$GTM" --root "$GTR/root" >/dev/null 2>&1; echo -n $?)$(python3 "$GTM" --root "$GTR/root" --since 2026-11-01 --window A:2026-11-17:2026-12-01 >/dev/null 2>&1; echo -n $?)$(python3 "$GTM" --root "$GTR/root" --window A:2026-12-01:2026-11-17 >/dev/null 2>&1; echo -n $?)
_gt8s=$(python3 "$GTM" --root "$GTR/root" --since 2026-11-01 --json 2>"$GTR/err" | python3 -c 'import json,sys; r=json.load(sys.stdin); print(len(r["windows"]), r["windows"][0]["gates"], r["changes"])' 2>"$T/py.err")
[ "$_gt8" = 222 ] && [ "$_gt8s" = "1 6 []" ] && ok "GT8: 구간 인자 — 둘 중 하나만 · 역순 거부 · --since 는 지금까지 한 구간(변화율 없음)" \
  || ng "GT8: 인자 처리가 다르다 ($_gt8 · $_gt8s)$(_diag "$GTR/err")" "222 · 1 6 []"

# ── GT9 게이트 에이전트 집합 = 정본. lane 은 classify.sh `selected['<lane>']`, 보조는 preflight.js `label: '<이름>'` 에서 파생한다.
#  preflight.js 의 gateAgent 호출마다 label 이 리터럴이거나 lane 변수여야 한다 — 그래야 새 보조 에이전트가 파생 집합에 자동으로 들어간다.
#  옛 전사용 HISTORICAL_LABELS(snapshot·snapshot-cleanup)는 지금 preflight.js 에 없어야 한다(있으면 상수가 아니라 파생으로 들어온다).
_gt9=$(python3 "$GTM" --labels 2>"$GTR/err")
_gt9c=$(python3 - "$HOME/.claude/skills/preflight/adapters/claude-code/preflight.js" <<'PY' 2>"$T/py.err"
import re, sys
# 줄 전체 주석은 뺀다 — 주석의 "gateAgent() 를 지나고" 같은 언급은 호출이 아니다
s = ''.join(l for l in open(sys.argv[1], encoding='utf-8') if not l.lstrip().startswith('//'))
calls = len(re.findall(r'(?<![\w.])gateAgent\(', s))
opts = re.findall(r"\blabel:\s*('[a-z][a-z-]*'|lane)\s*,\s*phase:", s)
print(calls, len(opts), not ({"'snapshot'", "'snapshot-cleanup'"} & set(opts)))
PY
)
[ "$_gt9" = '{"lanes": ["code-reviewer", "crossrepo-impact", "pr-quality", "qa-reviewer", "qa-runner", "requirements-tracer", "secret-scanner", "test-runner", "vault-linter", "vault-sync"], "auxiliary": ["baseline", "claim-remeasurer", "record", "remeasure-cleanup", "remeasure-snapshot", "snapshot", "snapshot-cleanup"], "historical": ["snapshot", "snapshot-cleanup"]}' ] \
  && [ "$_gt9c" = "7 7 True" ] \
  && ok "GT9: 게이트 에이전트 집합이 정본에서 파생된다 — lane 10 · 보조 7(옛 label 2 포함) · gateAgent 호출 7곳 모두 label 리터럴|lane" \
  || ng "GT9: 집합이 정본과 다르다 ($_gt9 · 호출/옵션 $_gt9c)$(_diag "$GTR/err")" "lane 10 · 보조 7 · 7 7 True"

# ── GT11 게이트 워크플로 이름 = 정본. 측정 run 판별은 실행 기록의 workflowName 을 PREFLIGHT_WORKFLOW 와 비교한다 —
#  preflight.js 의 meta.name 이 바뀌면 모든 게이트가 측정 run 으로 빠진다. flip.sh 래퍼 이름은 그와 달라야 빠진다.
_gt11=$(python3 - "$GTM" "$HOME/.claude/skills/preflight" <<'PY' 2>"$T/py.err"
import importlib.util, re, sys
spec = importlib.util.spec_from_file_location('gtm', sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
js = open(sys.argv[2] + '/adapters/claude-code/preflight.js', encoding='utf-8').read()
meta = re.search(r"export const meta = \{\s*name:\s*'([^']+)'", js)
flip = re.findall(r"meta = \{ name: '([^']+)'", open(sys.argv[2] + '/eval/flip.sh', encoding='utf-8').read())
print(m.PREFLIGHT_WORKFLOW, meta.group(1) if meta else None, flip)
PY
)
_pytb $LINENO
[ "$_gt11" = "preflight preflight ['flip-run']" ] && ok "GT11: 게이트 워크플로 이름이 preflight.js meta.name 과 같고 flip.sh 래퍼(flip-run)와 다르다" \
  || ng "GT11: 게이트 워크플로 이름이 정본과 어긋난다 ($_gt11)" "preflight preflight ['flip-run']"

# ── GT10 문서 — SKILL.md 측정 절·백로그 재측정 항목에 도구가 있다
_gt10=""
grep -qF 'gate-token-measure.py' "$(skill_docs)" || _gt10="$_gt10 SKILL"
grep -qF 'python3 skills/preflight/gate-token-measure.py --window' "$_mt_repo/docs/backlog.md" 2>/dev/null || _gt10="$_gt10 backlog"
[ -z "$_gt10" ] && ok "GT10: SKILL.md 관측 절·docs/backlog.md 재측정 항목에 토큰 측정 명령이 있다" \
  || ng "GT10: 문서에 빠진 것이 있다:$_gt10" "SKILL.md · docs/backlog.md"
