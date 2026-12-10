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
                for mid, ts, (a, b, c, o), *ex in msgs:
                    # ex = [model, cache_creation 5m/1h 분할] — 없으면 model 필드 없는 옛 응답(단가표에 없는 것으로 센다)
                    usage = {'input_tokens': a, 'cache_creation_input_tokens': b, 'cache_read_input_tokens': c, 'output_tokens': o}
                    msg = {'id': mid, 'role': 'assistant', 'usage': usage}
                    if ex: msg['model'] = ex[0]
                    if len(ex) > 1: usage['cache_creation'] = {'ephemeral_5m_input_tokens': ex[1][0], 'ephemeral_1h_input_tokens': ex[1][1]}
                    f.write(json.dumps({'type': 'assistant', 'timestamp': ts, 'message': msg}) + '\n')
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
# 비용 픽스처(root2) — 응답마다 모델·usage 를 손으로 계산한 USD. 단가는 아래 고정 단가표(p-fixed.json, USD/MTok)다.
#  창 C(12-02~12-04) 게이트 1회 r1:
#   secret-scanner  opus-5-5   in 1000 · cc 2000(5m 1000 + 1h 1000) · cr 100000 · out 500
#                     = 1000×4 + 1000×5 + 1000×8 + 100000×0.20 + 500×20 = 47000 µ$ → 0.047   (캐시 읽기 0.05x, 1h 는 1.6x)
#                  haiku-5-5  in 10000 · cr 40000 · out 1000 (프롬프트 50000 → 기본 단가)
#                     = 10000×0.10 + 40000×0.01 + 1000×0.50 = 1900 → 0.0019
#                  haiku-5-5  in 60000 · cc 20000(분할 없음 → 전부 5m) · cr 30000 · out 2000 (프롬프트 110000 > 100000 → longPrompt)
#                     = 60000×0.50 + 20000×0.625 + 30000×0.05 + 2000×2.50 = 49000 → 0.049
#                  haiku-5-5  in 100000 (프롬프트 정확히 100000 → 넘지 않음 → 기본 단가) = 100000×0.10 = 10000 → 0.01
#   test-runner    sonnet-5-5-20251001  in 1000 · cc 1000(분할 없음) · cr 10000 · out 100 (날짜 접미사 → claude-sonnet-5-5)
#                     = 1000×2 + 1000×2.5 + 10000×0.10 + 100×10 = 6500 → 0.0065
#                  claude-mystery-9  in 1000000 (단가표에 없음 → unpriced)  ·  model 필드 없는 응답 in 1000000 (unpriced)
#   r1 합 0.1144 (secret-scanner 0.1079 · test-runner 0.0065) · unpriced 2
#  창 D(12-04~12-06) 게이트 2회: r2 test-runner sonnet-5-5 in 1000000 = 2.0 · r3 vault-linter sonnet-5 in 500000 = 1.0 → 평균 1.5 · 합 3.0
python3 - "$GTR/root2" <<'PY' 2>"$T/py.err"
import json, os, sys
W = os.path.join(sys.argv[1], 'p1', 's1', 'subagents', 'workflows')
def task(mode): return f'[Workflow harness — computed task]\n  대상 레포: /r\n  게이트 모드: {mode}\n'
def wf(name, agents):
    d = os.path.join(W, 'wf_' + name); os.makedirs(d)
    with open(os.path.join(d, 'journal.jsonl'), 'w') as j:
        for i, (label, msgs) in enumerate(agents):
            aid = f'a{name}{i}'
            j.write(json.dumps({'type': 'started', 'agentId': aid, 'label': label}) + '\n')
            with open(os.path.join(d, f'agent-{aid}.jsonl'), 'w') as f:
                f.write(json.dumps({'type': 'user', 'message': {'role': 'user', 'content': [{'type': 'text', 'text': task('commit')}]}}) + '\n')
                for mid, ts, (a, b, c, o), *ex in msgs:
                    usage = {'input_tokens': a, 'cache_creation_input_tokens': b, 'cache_read_input_tokens': c, 'output_tokens': o}
                    msg = {'id': mid, 'role': 'assistant', 'usage': usage}
                    if ex: msg['model'] = ex[0]
                    if len(ex) > 1: usage['cache_creation'] = {'ephemeral_5m_input_tokens': ex[1][0], 'ephemeral_1h_input_tokens': ex[1][1]}
                    f.write(json.dumps({'type': 'assistant', 'timestamp': ts, 'message': msg}) + '\n')
t = '2026-12-03T01:00:00.000Z'
wf('r1', [('secret-scanner', [('c1', t, (1000, 2000, 100000, 500), 'claude-opus-5-5', (1000, 1000)),
                              ('c2', t, (10000, 0, 40000, 1000), 'claude-haiku-5-5'),
                              ('c3', t, (60000, 20000, 30000, 2000), 'claude-haiku-5-5'),
                              ('c4', t, (100000, 0, 0, 0), 'claude-haiku-5-5')]),
          ('test-runner', [('c5', t, (1000, 1000, 10000, 100), 'claude-sonnet-5-5-20251001'),
                           ('c6', t, (1000000, 0, 0, 0), 'claude-mystery-9'),
                           ('c7', t, (1000000, 0, 0, 0))])])
wf('r2', [('test-runner', [('c8', '2026-12-05T01:00:00.000Z', (1000000, 0, 0, 0), 'claude-sonnet-5-5')])])
wf('r3', [('vault-linter', [('c9', '2026-12-05T02:00:00.000Z', (500000, 0, 0, 0), 'claude-sonnet-5')])])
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
_gt7t=$(head -1 "$GTR/out.txt" | grep -c '^분모: 게이트 1회 = ')$(grep -c '^변화 A → B: 총토큰/회 평균 -98.6% · 총토큰/회 중앙 -99.8% · 비캐시/회 평균 -92.7% · 에이전트/회 +16.7% · 비용/회 평균 n/a$' "$GTR/out.txt")
[ "$_gt7" = "(['changes', 'denominator', 'prices', 'root', 'runs', 'skipped', 'windows'], ['days', 'end', 'gates', 'gatesPerDay', 'lanes', 'modeSource', 'models', 'modes', 'name', 'start', 'unpriced', 'unpricedModels'], ['agentsPerGate', 'costMean', 'costSum', 'freshMean', 'n', 'outputMean', 'totalMean', 'totalMedian', 'totalSum'], ['calls', 'callsPerGate', 'costMean', 'costSum', 'freshMean', 'totalMean', 'totalSum'])" ] \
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

# ── GT17 게이트 워크플로 이름 = 정본. 측정 run 판별은 실행 기록의 workflowName 을 PREFLIGHT_WORKFLOW 와 비교한다 —
#  preflight.js 의 meta.name 이 바뀌면 모든 게이트가 측정 run 으로 빠진다. flip.sh 래퍼 이름은 그와 달라야 빠진다.
_gt17=$(python3 - "$GTM" "$HOME/.claude/skills/preflight" <<'PY' 2>"$T/py.err"
import importlib.util, re, sys
spec = importlib.util.spec_from_file_location('gtm', sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
js = open(sys.argv[2] + '/adapters/claude-code/preflight.js', encoding='utf-8').read()
meta = re.search(r"export const meta = \{\s*name:\s*'([^']+)'", js)
flip = re.findall(r"meta = \{ name: '([^']+)'", open(sys.argv[2] + '/eval/flip.sh', encoding='utf-8').read())
print(m.PREFLIGHT_WORKFLOW, meta.group(1) if meta else None, flip)
PY
)
_pytb $LINENO
[ "$_gt17" = "preflight preflight ['flip-run']" ] && ok "GT17: 게이트 워크플로 이름이 preflight.js meta.name 과 같고 flip.sh 래퍼(flip-run)와 다르다" \
  || ng "GT17: 게이트 워크플로 이름이 정본과 어긋난다 ($_gt17)" "preflight preflight ['flip-run']"

# ── GT10 문서 — SKILL.md 측정 절·백로그 재측정 항목에 도구가 있다
_gt10=""
grep -qF 'gate-token-measure.py' "$(skill_docs)" || _gt10="$_gt10 SKILL"
grep -qF 'python3 skills/preflight/gate-token-measure.py --window' "$_mt_repo/docs/backlog.md" 2>/dev/null || _gt10="$_gt10 backlog"
[ -z "$_gt10" ] && ok "GT10: SKILL.md 관측 절·docs/backlog.md 재측정 항목에 토큰 측정 명령이 있다" \
  || ng "GT10: 문서에 빠진 것이 있다:$_gt10" "SKILL.md · docs/backlog.md"

# ── GT11 비용 — 응답마다 모델 단가로 계산(고정 단가표). 손으로 계산한 USD 와 같고, 모델마다 배수가 다르게 들어간다
# 고정 단가표 — 손계산 기대값은 이 파일의 단가로 계산했다. 실제 token-prices.json 의 가격이 바뀌어도 GT11·GT14·GT16 이 깨지지 않게
# 기본 단가표 대신 이것을 준다(인자에 --prices 가 또 있으면 argparse 가 뒤의 것을 쓴다). 기본 단가표 적재는 GT15 가 따로 본다
cat > "$GTR/p-fixed.json" <<'PJSON'
{"source": "fixture", "asOf": "fixture", "models": {
 "claude-opus-5-5":   {"input": 4,    "cacheWrite5m": 5,     "cacheWrite1h": 8,    "cacheRead": 0.20, "output": 20},
 "claude-sonnet-5-5": {"input": 2,    "cacheWrite5m": 2.5,   "cacheWrite1h": 4,    "cacheRead": 0.10, "output": 10},
 "claude-sonnet-5":   {"input": 2,    "cacheWrite5m": 2.5,   "cacheWrite1h": 4,    "cacheRead": 0.20, "output": 10},
 "claude-haiku-5-5":  {"input": 0.10, "cacheWrite5m": 0.125, "cacheWrite1h": 0.20, "cacheRead": 0.01, "output": 0.50,
                       "longPrompt": {"over": 100000, "input": 0.50, "cacheWrite5m": 0.625, "cacheWrite1h": 1, "cacheRead": 0.05, "output": 2.50}}}}
PJSON
# gtc <python 식> [gate-token-measure 인자…] — 비용 픽스처(root2)를 고정 단가표로 돌려 식 하나를 뽑는다. rc 는 $GTR/c.rc
gtc(){ python3 "$GTM" --root "$GTR/root2" --window C:2026-12-02:2026-12-04 --window D:2026-12-04:2026-12-06 --json --prices "$GTR/p-fixed.json" "${@:2}" > "$GTR/c.json" 2>"$GTR/err"; echo $? > "$GTR/c.rc"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); W={w["name"]: w for w in r["windows"]}; print(eval(sys.argv[2]))' "$GTR/c.json" "$1" 2>"$T/py.err"; _pytb $LINENO; }
_gt11=$(gtc '(round(W["C"]["modes"]["*"]["costSum"], 6), round(W["C"]["modes"]["*"]["costMean"], 6), round(W["C"]["lanes"]["secret-scanner"]["costSum"], 6), round(W["C"]["lanes"]["test-runner"]["costSum"], 6), round(W["D"]["modes"]["*"]["costMean"], 6), round(W["D"]["modes"]["*"]["costSum"], 6), round(W["D"]["lanes"]["vault-linter"]["costSum"], 6))')
[ "$(cat "$GTR/c.rc")" = 0 ] && [ "$_gt11" = "(0.1144, 0.1144, 0.1079, 0.0065, 1.5, 3.0, 1.0)" ] \
  && ok "GT11: 비용 — 응답별 모델 단가(opus 캐시 읽기 0.05x · sonnet 날짜 접미사 · 게이트 평균/합 · lane 합)가 손계산과 같다" \
  || ng "GT11: 비용이 손계산과 다르다 ($_gt11)$(_diag "$GTR/err")" "(0.1144, 0.1144, 0.1079, 0.0065, 1.5, 3.0, 1.0)"

# ── GT12 캐시 쓰기 TTL — 5m/1h 분할이 있는 응답은 1h 를 1h 단가로, 분할이 없으면 전부 5m 단가.
#  캐시 쓰기 단가만 있는 임시 가격표로 분리해 센다 — opus 분할 응답 1000×5 + 1000×8 = 0.013, 분할 없는 sonnet 응답 cc 1000 이 5m 단가(2.5)로 0.0025
cat > "$GTR/p-cc.json" <<'J'
{"source": "s", "asOf": "d", "models": {
 "claude-opus-5-5": {"input": 0, "cacheWrite5m": 5, "cacheWrite1h": 8, "cacheRead": 0, "output": 0},
 "claude-sonnet-5-5": {"input": 0, "cacheWrite5m": 2.5, "cacheWrite1h": 4, "cacheRead": 0, "output": 0},
 "claude-haiku-5-5": {"input": 0, "cacheWrite5m": 0, "cacheWrite1h": 0, "cacheRead": 0, "output": 0}}}
J
_gt12=$(gtc '(round(W["C"]["lanes"]["secret-scanner"]["costSum"], 6), round(W["C"]["lanes"]["test-runner"]["costSum"], 6))' --prices "$GTR/p-cc.json")
[ "$(cat "$GTR/c.rc")" = 0 ] && [ "$_gt12" = "(0.013, 0.0025)" ] \
  && ok "GT12: 캐시 쓰기 — 분할 응답은 5m 1000×5 + 1h 1000×8 = 0.013 (1h 단가), 분할 없는 응답은 전부 5m 단가(0.0025)" \
  || ng "GT12: 캐시 쓰기 단가가 다르다 ($_gt12)$(_diag "$GTR/err")" "(0.013, 0.0025)"

# ── GT13 Haiku 5.5 긴 프롬프트 — 프롬프트(input+cache_read+cache_creation) 100000 초과만 longPrompt 단가. 정확히 100000 은 기본 단가
#  haiku 만 있는 가격표: 기본 0.0019 + 긴 0.049 + 경계 0.01 = 0.0609 (긴 응답이 기본 단가로 계산되면 0.0019 + 0.0098 + 0.01 = 0.0217 이 된다). 가격표 밖 응답 4(opus·sonnet 날짜·mystery·model 없음)
cat > "$GTR/p-hk.json" <<'J'
{"source": "s", "asOf": "d", "models": {
 "claude-haiku-5-5": {"input": 0.10, "cacheWrite5m": 0.125, "cacheWrite1h": 0.20, "cacheRead": 0.01, "output": 0.50,
   "longPrompt": {"over": 100000, "input": 0.50, "cacheWrite5m": 0.625, "cacheWrite1h": 1, "cacheRead": 0.05, "output": 2.50}}}}
J
_gt13=$(gtc '(round(W["C"]["lanes"]["secret-scanner"]["costSum"], 6), W["C"]["unpriced"])' --prices "$GTR/p-hk.json")
[ "$(cat "$GTR/c.rc")" = 0 ] && [ "$_gt13" = "(0.0609, 4)" ] \
  && ok "GT13: Haiku 5.5 — 프롬프트 110000 은 longPrompt 단가(0.049), 정확히 100000 은 기본 단가(0.01)" \
  || ng "GT13: 긴 프롬프트 단가가 다르다 ($_gt13)$(_diag "$GTR/err")" "(0.0609, 4)"

# ── GT14 단가 없는 모델 — 비용에 0원으로 더하지 않고 unpriced 로 센다(모델 id 목록·model 없는 응답 포함). 창 C 는 2, 창 D 는 0 — JSON 단언(_gt14)은 고정 단가표, 보고 줄(_gt14t·_gt14r)은 기본 token-prices.json 으로 센다
_gt14=$(gtc '(W["C"]["unpriced"], W["C"]["unpricedModels"], W["D"]["unpriced"], W["D"]["unpricedModels"], W["C"]["models"])')
python3 "$GTM" --root "$GTR/root2" --window C:2026-12-02:2026-12-04 > "$GTR/c.txt" 2>"$GTR/err"
_gt14t=$(grep -c '^  단가 없는 응답 2 (모델: (model 없음), claude-mystery-9)$' "$GTR/c.txt")$(grep -c '단가 없는 응답' "$GTR/c.txt")
python3 "$GTM" --root "$GTR/root" --window A:2026-11-17:2026-12-01 --window B:2026-12-02:2026-12-04 --json > "$GTR/out.json" 2>"$GTR/err"
_gt14r=$(gtq '(W["A"]["unpriced"], W["B"]["unpriced"], W["A"]["modes"]["*"]["costSum"])')
[ "$_gt14" = "(2, ['(model 없음)', 'claude-mystery-9'], 0, [], {'claude-haiku-5-5': 3, 'claude-opus-5-5': 1, 'claude-sonnet-5-5-20251001': 1, 'claude-mystery-9': 1, '(model 없음)': 1})" ] \
  && [ "$_gt14t" = 11 ] && [ "$_gt14r" = "(5, 7, 0.0)" ] \
  && ok "GT14: 단가 없는 모델·model 없는 응답은 비용 0원으로 더하지 않고 unpriced 로 센다(JSON·보고 줄) — model 없는 옛 픽스처는 전부 unpriced" \
  || ng "GT14: unpriced 집계가 다르다 ($_gt14 · $_gt14t · $_gt14r)$(_diag "$GTR/err")" "2 · 11 · (5, 7, 0.0)"

# ── GT15 --prices — 깨진·형식 틀린·없는 파일은 rc=2 + stderr 사유 1줄, 올바른 파일이면 그 단가를 쓴다. prices 키에 출처·기준일
echo '{broken' > "$GTR/p-bad.json"; echo '{"source": "s", "asOf": "d", "models": {"claude-opus-5-5": {"input": 1}}}' > "$GTR/p-shape.json"
_gt15=$(for pf in "$GTR/p-bad.json" "$GTR/p-shape.json" "$GTR/none.json"; do python3 "$GTM" --root "$GTR/root2" --window C:2026-12-02:2026-12-04 --prices "$pf" >/dev/null 2>"$GTR/err.p"; echo -n "$?:$(grep -c . "$GTR/err.p")/"; done)
cat > "$GTR/p-ok.json" <<'J'
{"source": "test-src", "asOf": "2000-01-01", "models": {"claude-sonnet-5-5": {"input": 100, "cacheWrite5m": 0, "cacheWrite1h": 0, "cacheRead": 0, "output": 0}}}
J
_gt15o=$(gtc '(r["prices"], round(W["D"]["modes"]["*"]["costSum"], 6))' --prices "$GTR/p-ok.json")
_gt15d=$(python3 "$GTM" --root "$GTR/root2" --window C:2026-12-02:2026-12-04 --json 2>"$GTR/err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["prices"])')
_gt15e=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print({"source": d["source"], "asOf": d["asOf"]})' "$(dirname "$GTM")/token-prices.json")
[ "$_gt15" = "2:1/2:1/2:1/" ] && [ "$_gt15o" = "({'source': 'test-src', 'asOf': '2000-01-01'}, 100.0)" ] \
  && [ -n "$_gt15e" ] && [ "$_gt15d" = "$_gt15e" ] \
  && ok "GT15: --prices — 깨진·형식 틀린·없는 파일은 rc=2(사유 1줄), 올바른 파일이면 그 단가를 쓰고 prices 에 출처·기준일을 싣는다" \
  || ng "GT15: --prices 처리가 다르다 ($_gt15 · $_gt15o · $_gt15d · $_gt15e)" "2:1/2:1/2:1/ · 단가 100 · 기본 단가표(스크립트 옆 token-prices.json) 출처"

# ── GT16 변화율에 비용/회 평균 — (D-C)/C = (1.5-0.1144)/0.1144 · 보고 줄에 비용/회 평균·비용 합(창마다 commit·* 두 줄이라 C·D 비용 줄은 각 2)
python3 "$GTM" --root "$GTR/root2" --window C:2026-12-02:2026-12-04 --window D:2026-12-04:2026-12-06 --prices "$GTR/p-fixed.json" > "$GTR/c.txt" 2>"$GTR/err"
_gt16=$(gtc '[round(c["costMean"], 4) for c in r["changes"]]')
_gt16t=$(grep -c '^변화 C → D: .* · 비용/회 평균 +1211.2%$' "$GTR/c.txt")$(grep -c '비용/회 평균 \$0.11 · 비용 합 \$0.1$' "$GTR/c.txt")$(grep -c '비용/회 평균 \$1.50 · 비용 합 \$3.0$' "$GTR/c.txt")
[ "$_gt16" = "[12.1119]" ] && [ "$_gt16t" = 122 ] \
  && ok "GT16: 변화율에 비용/회 평균(+1211.2%) · 보고 줄에 비용/회 평균·비용 합" \
  || ng "GT16: 비용 변화율·보고 줄이 다르다 ($_gt16 · $_gt16t)$(_diag "$GTR/err")" "[12.1119] · 122"
