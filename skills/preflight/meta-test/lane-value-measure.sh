#!/bin/bash
# meta-test — lane 별 실적 측정(lane-value-measure.py): 게이트 run 판별 · KST 구간 분할(END 배타) · result 두 형식(JSON·파이썬 리터럴) ·
#  스킵 lane 제외 · blocking·참고 집계 · 재라운드 · --tokens · --json 키 · 문서.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T 를 쓴다. 판정·게이트에는 개입하지 않는 관측 도구다.

echo "== lane 별 실적 측정 (lane-value-measure.py) =="
LVM="$HOME/.claude/skills/preflight/lane-value-measure.py"
LVR="$T/lvm"; rm -rf "$LVR"; mkdir -p "$LVR"

# 픽스처: <root>/p1/s1/workflows/wf_*.json (+ 토큰용 전사 <root>/p1/s1/subagents/workflows/wf_t1).
#  w1  commit r1 · UTC 11-20 · dict result: test-runner PASS · code-reviewer FAIL(blocking contract + rule 없는 blocking + 참고 1) ·
#      secret-scanner SKIPPED · vault-linter NOT_APPLICABLE
#  w2  pr r2 · args·result 가 파이썬 리터럴 문자열(작은따옴표·None·True): test-runner FAIL(blocking regression-suite) · code-reviewer WARNING(참고 2)
#  w3  commit r1 · result 가 JSON 문자열: test-runner PASS · code-reviewer FAIL(blocking contract 2)
#  w4  args 없음 → result 의 mode pr · round 3 · UTC 12-01 16:00 = KST 12-02 01:00 → B: test-runner ERROR
#  w5  UTC 11-30 15:00 = KST 12-01 00:00 → A(END 배타)에도 B 에도 없다: test-runner FAIL(blocking 1)
#  x1  비 preflight 워크플로(lanes 있음 — flip-run 같은 측정 래퍼) → measurement 로 뺀다 · x4 비 preflight(lanes 없음) → notPreflight · x2 result None(실패 run) → 뺀다 · x3 verdict MEASUREMENT_ONLY → 뺀다
python3 - "$LVR/root" <<'PY' 2>"$T/py.err"
import json, os, sys
root = sys.argv[1]
W = os.path.join(root, 'p1', 's1', 'workflows'); os.makedirs(W)
def fnd(rule, blocking, fid='f'):
    d = {'id': fid, 'blocking': blocking, 'summary': 's', 'file': 'a.js'}
    if rule: d['rule'] = rule
    return d
def lane(status, fs=None):
    d = {'status': status, 'reason': 'r'}
    if fs: d['findings'] = fs
    return d
def wf(name, ts, mode, rnd, lanes, fmt='dict', workflow='preflight', verdict='FAIL', args_fmt='dict'):
    res = {'repo': '/r', 'mode': mode, 'round': rnd, 'verdict': verdict, 'lanes': lanes}
    if fmt == 'literal': res = repr(res)
    elif fmt == 'json': res = json.dumps(res)
    elif fmt == 'none': res = None
    args = {'repo': '/r', 'mode': mode, 'round': rnd}
    if args_fmt == 'literal': args = repr(args)
    elif args_fmt == 'none': args = None
    d = {'runId': 'wf_' + name, 'timestamp': ts, 'workflowName': workflow, 'args': args, 'result': res}
    json.dump(d, open(os.path.join(W, f'wf_{name}.json'), 'w'))
wf('w1', '2026-11-20T01:00:00.000Z', 'commit', 1, {
    'test-runner': lane('PASS'),
    'code-reviewer': lane('FAIL', [fnd('contract', True, 'a'), fnd(None, True, 'b'), fnd('contract', False, 'c')]),
    'secret-scanner': lane('SKIPPED'), 'vault-linter': lane('NOT_APPLICABLE')})
wf('w2', '2026-11-21T02:00:00.000Z', 'pr', 2, {
    'test-runner': lane('FAIL', [fnd('regression-suite', True)]),
    'code-reviewer': lane('WARNING', [fnd('other', False, 'a'), fnd('other', False, 'b')]),
    'secret-scanner': lane('SKIPPED')}, fmt='literal', args_fmt='literal')
wf('w3', '2026-11-22T03:00:00.000Z', 'commit', 1, {
    'test-runner': lane('PASS'),
    'code-reviewer': lane('FAIL', [fnd('contract', True, 'a'), fnd('contract', True, 'b')])}, fmt='json')
wf('w4', '2026-12-01T16:00:00.000Z', 'pr', 3, {'test-runner': lane('ERROR')}, args_fmt='none')
wf('w5', '2026-11-30T15:00:00.000Z', 'commit', 1, {'test-runner': lane('FAIL', [fnd('regression-suite', True)])})
wf('x1', '2026-11-20T01:00:00.000Z', 'commit', 1, {'test-runner': lane('FAIL', [fnd('x', True)])}, workflow='flip-run')
wf('x2', '2026-11-20T01:00:00.000Z', 'commit', 1, None, fmt='none')
wf('x3', '2026-11-20T01:00:00.000Z', 'commit', 1, {'test-runner': lane('MEASUREMENT_ONLY')}, verdict='MEASUREMENT_ONLY')
wf('x4', '2026-11-20T01:00:00.000Z', 'commit', 1, None, fmt='none', workflow='review-changes')
# 토큰 전사 — gate-token-measure.py 가 읽는 모양. test-runner 1000 · code-reviewer 2000 · vault-linter 300 (A 구간)
T0 = os.path.join(root, 'p1', 's1', 'subagents', 'workflows', 'wf_t1'); os.makedirs(T0)
with open(os.path.join(T0, 'journal.jsonl'), 'w') as j:
    for aid, label, u in (('t1', 'test-runner', (600, 0, 0, 400)), ('t2', 'code-reviewer', (0, 0, 2000, 0)), ('t3', 'vault-linter', (0, 0, 0, 300))):
        j.write(json.dumps({'type': 'started', 'agentId': aid, 'label': label}) + '\n')
        with open(os.path.join(T0, f'agent-{aid}.jsonl'), 'w') as f:
            f.write(json.dumps({'type': 'assistant', 'timestamp': '2026-11-20T01:00:00.000Z', 'message': {'id': 'm' + aid, 'role': 'assistant',
                'usage': {'input_tokens': u[0], 'cache_creation_input_tokens': u[1], 'cache_read_input_tokens': u[2], 'output_tokens': u[3]}}}) + '\n')
PY
_pytb $LINENO
_lvrc=$(python3 "$LVM" --root "$LVR/root" --window A:2026-11-17:2026-12-01 --window B:2026-12-02:2026-12-04 --json > "$LVR/out.json" 2>"$LVR/err"; echo $?)
# JSON 에서 식 하나를 뽑는다 — <python 식(r=결과, W=구간 이름→구간)>
lvq(){ python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); W={w["name"]: w for w in r["windows"]}; print(eval(sys.argv[2]))' "${2:-$LVR/out.json}" "$1" 2>"$T/py.err"; _pytb $LINENO; }

# ── LV1 게이트 run 판별 — 비 preflight 워크플로·결과 없는 run·측정 전용 run 은 빼고 lanes 가 있는 preflight 기록만 센다.
#  비 preflight 중 lanes 가 있는 것(측정 래퍼)은 measurement, 없는 것은 notPreflight 로 나눠 센다
_lv1=$(lvq '(r["runs"], sorted(r["skipped"].items()), W["A"]["gates"], W["B"]["gates"])')
[ "$_lvrc" = 0 ] && [ "$_lv1" = "(5, [('measurement', 1), ('measurementOnly', 1), ('noResult', 1), ('notPreflight', 1)], 3, 1)" ] \
  && ok "LV1: 게이트 run 판별 — 측정 래퍼·비 preflight·결과 없음·측정 전용을 빼고 5회(A 3 · B 1)" \
  || ng "LV1: 판별이 다르다 (rc=$_lvrc · $_lv1)$(_diag "$LVR/err")" "(5, [measurement 1, measurementOnly 1, noResult 1, notPreflight 1], 3, 1)"

# ── LV2 구간 분할 — KST 날짜·END 배타: UTC 12-01 16:00(KST 12-02 01:00) 은 B, KST 12-01 00:00 은 어느 구간에도 없다
_lv2=$(lvq '(W["A"]["lanes"]["test-runner"]["ran"], W["B"]["lanes"]["test-runner"]["ran"], W["A"]["days"], W["B"]["days"])')
[ "$_lv2" = "(3, 1, 14.0, 2.0)" ] && ok "LV2: 구간 분할 — KST·END 배타(경계 run 은 A 에도 B 에도 안 든다: test-runner A 3 · B 1)" \
  || ng "LV2: 구간 분할이 다르다 ($_lv2)" "(3, 1, 14.0, 2.0)"

# ── LV3 result 두 형식 — 파이썬 리터럴 문자열(w2)과 JSON 문자열(w3)을 dict(w1)와 같이 읽는다. 리터럴 args 의 mode 도
_lv3=$(lvq '(W["A"]["lanes"]["code-reviewer"]["ran"], W["A"]["lanes"]["code-reviewer"]["fail"], W["A"]["lanes"]["code-reviewer"]["warning"], W["A"]["modes"])')
[ "$_lv3" = "(3, 2, 1, {'commit': 2, 'pr': 1})" ] \
  && ok "LV3: result dict·JSON 문자열·파이썬 리터럴 문자열을 모두 읽는다 — code-reviewer 3회(FAIL 2 · WARNING 1), mode commit 2·pr 1" \
  || ng "LV3: 형식별 파싱이 다르다 ($_lv3)" "(3, 2, 1, {'commit': 2, 'pr': 1})"

# ── LV4 스킵·대상 아님 — SKIPPED lane 은 돈 횟수에 안 든다(secret-scanner 는 구간에 없다). NOT_APPLICABLE 은 돈 것이지만 FAIL·WARNING 이 아니다
_lv4=$(lvq '(sorted(W["A"]["lanes"]), (lambda x: (x["ran"], x["notApplicable"], x["flagged"]))(W["A"]["lanes"]["vault-linter"]), W["B"]["lanes"]["test-runner"]["error"])')
[ "$_lv4" = "(['code-reviewer', 'test-runner', 'vault-linter'], (1, 1, 0), 1)" ] \
  && ok "LV4: SKIPPED lane 제외 · NOT_APPLICABLE 은 돈 것이나 비율 분자 아님 · ERROR 별도" \
  || ng "LV4: 스킵·상태 집계가 다르다 ($_lv4)" "(['code-reviewer', 'test-runner', 'vault-linter'], (1, 1, 0), 1)"

# ── LV5 blocking·참고 — code-reviewer blocking 4(rule 없음 1) 참고 3, 상위 rule contract×3 · test-runner blocking 1 · 비율 (FAIL+WARNING)/돈
_lv5=$(lvq '(lambda c, t: (c["blocking"], c["nonBlocking"], c["noRuleBlocking"], c["topRules"], c["flaggedRatio"], t["blocking"], t["topRules"], round(t["flaggedRatio"], 4)))(W["A"]["lanes"]["code-reviewer"], W["A"]["lanes"]["test-runner"])')
[ "$_lv5" = "(4, 3, 1, [{'rule': 'contract', 'count': 3}], 1.0, 1, [{'rule': 'regression-suite', 'count': 1}], 0.3333)" ] \
  && ok "LV5: blocking·참고·rule 없음·상위 rule·(FAIL+WARNING)/돈 비율 집계" \
  || ng "LV5: 지적 집계가 다르다 ($_lv5)" "(4, 3, 1, [contract×3], 1.0, 1, [regression-suite×1], 0.3333)"

# ── LV6 재라운드·mode 대체 — round>1 비율(A 1/3, B 는 args 없이 result 의 round 3 → 1/1 · mode 도 result 의 pr)
_lv6=$(lvq '(W["A"]["rerounds"]["n"], W["A"]["rerounds"]["of"], W["B"]["rerounds"]["ratio"], W["B"]["modes"])')
[ "$_lv6" = "(1, 3, 1.0, {'pr': 1})" ] && ok "LV6: 재라운드 비율 · args 가 없으면 result 의 mode·round 로 대신한다" \
  || ng "LV6: 재라운드·mode 가 다르다 ($_lv6)" "(1, 3, 1.0, {'pr': 1})"

# ── LV7 --tokens — gate-token-measure.py 의 lane 총토큰을 붙이고 blocking 1건당 토큰을 낸다. blocking 0 이면 None(출력 「—」), 전사가 없는 lane 은 None
python3 "$LVM" --root "$LVR/root" --window A:2026-11-17:2026-12-01 --window B:2026-12-02:2026-12-04 --tokens --json > "$LVR/tok.json" 2>"$LVR/err"; _lv7rc=$?
_lv7=$(lvq '(lambda a: (a["test-runner"]["tokens"], a["code-reviewer"]["tokens"]["perBlocking"], a["vault-linter"]["tokens"]["perBlocking"], W["B"]["lanes"]["test-runner"]["tokens"]))(W["A"]["lanes"])' "$LVR/tok.json")
python3 "$LVM" --root "$LVR/root" --window A:2026-11-17:2026-12-01 --tokens > "$LVR/tok.txt" 2>>"$LVR/err"
_lv7t=$(grep -cE '^  vault-linter +1 +0 +0 +1 +0\.0% +0 +0 +300 +— +—$' "$LVR/tok.txt")$(grep -cE '^  code-reviewer +3 .* 2000 +500 +contract×3, ' "$LVR/tok.txt")
[ "$_lv7rc" = 0 ] && [ "$_lv7" = "({'totalSum': 1000, 'calls': 1, 'perBlocking': 1000.0}, 500.0, None, None)" ] && [ "$_lv7t" = 11 ] \
  && ok "LV7: --tokens — lane 총토큰·blocking 1건당(1000/1·2000/4), blocking 0 은 —, 전사 없는 lane 은 None" \
  || ng "LV7: 토큰 결합이 다르다 (rc=$_lv7rc · $_lv7 · 출력 $_lv7t)$(_diag "$LVR/err")" "test-runner 1000/1 · code-reviewer 500 · vault-linter None · 11"

# ── LV8 --json 키 · 사람이 읽는 출력의 첫 줄(분모 정의) · 인자 오류 rc=2(구간 없음·역순)
_lv8=$(lvq '(sorted(r), sorted(W["A"]), sorted(W["A"]["lanes"]["test-runner"]), sorted(W["A"]["rerounds"]))')
python3 "$LVM" --root "$LVR/root" --window A:2026-11-17:2026-12-01 > "$LVR/out.txt" 2>"$LVR/err"
_lv8t=$(head -1 "$LVR/out.txt" | grep -c '^분모: 게이트 1회 = ')$(grep -c '^== A (2026-11-17 ~ 2026-12-01 배타, KST)  게이트 3회 (commit 2 · pr 1) · 재라운드(round>1) 1/3 (33.3%)$' "$LVR/out.txt")
_lv8a=$(python3 "$LVM" --root "$LVR/root" >/dev/null 2>&1; echo -n $?)$(python3 "$LVM" --root "$LVR/root" --window A:2026-12-01:2026-11-17 >/dev/null 2>&1; echo -n $?)
[ "$_lv8" = "(['denominator', 'root', 'runs', 'skipped', 'tokens', 'windows'], ['days', 'end', 'gates', 'gatesPerDay', 'lanes', 'modes', 'name', 'rerounds', 'start'], ['blocking', 'error', 'fail', 'flagged', 'flaggedRatio', 'noRuleBlocking', 'nonBlocking', 'notApplicable', 'pass', 'ran', 'topRules', 'warning'], ['n', 'of', 'ratio'])" ] \
  && [ "$_lv8t" = 11 ] && [ "$_lv8a" = 22 ] \
  && ok "LV8: --json 키 · 출력 첫 줄이 분모 정의 · 구간 머리 줄 · 인자 오류 rc=2" \
  || ng "LV8: 출력 형태가 다르다 ($_lv8 · 머리 $_lv8t · rc $_lv8a)$(_diag "$LVR/err")" "키 고정 · 11 · 22"

# ── LV9 문서 — SKILL.md 관측 절·백로그 기준선 항목에 도구가 있다
_lv9=""
grep -qF 'lane-value-measure.py' "$(skill_docs)" || _lv9="$_lv9 SKILL"
grep -qF 'python3 skills/preflight/lane-value-measure.py --window' "$_mt_repo/docs/backlog.md" 2>/dev/null || _lv9="$_lv9 backlog"
[ -z "$_lv9" ] && ok "LV9: SKILL.md 관측 절·docs/backlog.md 기준선 항목에 lane 실적 측정 명령이 있다" \
  || ng "LV9: 문서에 빠진 것이 있다:$_lv9" "SKILL.md · docs/backlog.md"

# ── LV10 압축 반환 — result.compact 가 true 면 같은 wf json 의 logs(마지막 `pf-full-result: ` 줄, 런타임이 `[preflight] ` 를 앞에 붙인다)에서
#  lanes 를 합쳐 읽는다. 압축 안 한 run 과 lane 수·blocking 이 같고, 줄이 없거나 JSON 이 깨졌으면 lanes 없는 run(noResult)이다.
python3 - "$LVR/rc" <<'PY' 2>"$T/py.err"
import json, os, sys
base = sys.argv[1]
LANES = {'test-runner': {'status': 'PASS', 'reason': 'r'},
         'code-reviewer': {'status': 'WARNING', 'reason': 'r', 'findings': [
             {'id': 'a', 'blocking': True, 'rule': 'contract', 'summary': 's', 'file': 'a.js'},
             {'id': 'b', 'blocking': False, 'summary': 's', 'file': 'a.js'}]},
         'secret-scanner': {'status': 'SKIPPED', 'reason': 'r'}}
def mk(name, result, logs):
    W = os.path.join(base, name, 'p1', 's1', 'workflows'); os.makedirs(W)
    d = {'runId': 'wf_' + name, 'timestamp': '2026-11-20T01:00:00.000Z', 'workflowName': 'preflight',
         'args': {'repo': '/r', 'mode': 'commit', 'round': 1}, 'result': result, 'logs': logs}
    json.dump(d, open(os.path.join(W, f'wf_{name}.json'), 'w'))
head = {'repo': '/r', 'mode': 'commit', 'round': 1, 'verdict': 'PASS', 'recorded': {'status': 'RECORDED'}}
comp = {**head, 'compact': True, 'fullResult': 'wf json logs 의 pf-full-result: 줄'}
line = 'pf-full-result: ' + json.dumps({'lanes': LANES, 'receiptLanes': {}, 'notes': [], 'warnings': [], 'baseline': None, 'claimRemeasure': None})
mk('full', {**head, 'lanes': LANES}, ['▸ running dynamic workflow preflight'])
mk('compact', comp, ['▸ running', '[preflight] pf-full-result: {"lanes": {}}', '[preflight] ' + line])
mk('nolog', comp, ['▸ running', '[preflight] 기록: RECORDED — ok'])
mk('badjson', comp, ['[preflight] pf-full-result: {"lanes": '])
PY
_pytb $LINENO
for _lvk in full compact nolog badjson; do
  python3 "$LVM" --root "$LVR/rc/$_lvk" --window A:2026-11-17:2026-12-01 --json > "$LVR/rc-$_lvk.json" 2>>"$LVR/err"
done
_lv10=$(python3 -c 'import json,sys
L=lambda k: json.load(open(sys.argv[1] % k))
f, c, n, b = (L(k) for k in ("full","compact","nolog","badjson"))
same = f["windows"][0]["lanes"] == c["windows"][0]["lanes"] and f["windows"][0]["gates"] == c["windows"][0]["gates"]
cr = c["windows"][0]["lanes"]["code-reviewer"]
print(same, f["windows"][0]["gates"], cr["ran"], cr["blocking"], cr["nonBlocking"], sorted(c["windows"][0]["lanes"]), n["skipped"].get("noResult"), b["skipped"].get("noResult"), n["windows"][0]["gates"], b["windows"][0]["gates"])' "$LVR/rc-%s.json" 2>"$T/py.err"); _pytb $LINENO
[ "$_lv10" = "True 1 1 1 1 ['code-reviewer', 'test-runner'] 1 1 0 0" ] \
  && ok "LV10: compact 결과는 logs 의 pf-full-result 줄(마지막 것, [preflight] 접두 포함)에서 lanes 를 합쳐 읽어 압축 안 한 run 과 같은 집계가 나온다 — 줄 없음·깨진 JSON 은 noResult" \
  || ng "LV10: 압축 반환 합치기가 다르다 ($_lv10)$(_diag "$LVR/err")" "True 1 1 1 1 [code-reviewer, test-runner] 1 1 0 0"
