#!/bin/bash
# meta-test — 계획 닫힘 사전 점검: 계획 `how: test` 항목의 `test` 지목(plan.sh check·digest) · 이름 대조(tests-evidence.py plan_tests) ·
#  after-tests 의 plan-test-not-run(워크플로 없음) · 결정론 닫힘이 tracer 프롬프트에 실림 · 머지 보고의 닫힘 수.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$R·$CL·$G 와 tests-wire.sh 의 twprep·twrun·_twq·stub.cjs 를 쓴다
#  (그 파일 다음에 source 된다).
# 근거는 DECISIONS.md 2026-12-01 「계획 닫힘 사전 점검」.

echo "== 계획 닫힘 사전 점검 (test 지목 · inventory 대조 · plan-test-not-run · tracer 입력 · 보고 닫힘 수) =="
PT="$T/pt"; rm -rf "$PT"; mkdir -p "$PT/tmp"
PLT="$HOME/.claude/skills/preflight/plan.sh"
TEVP="$HOME/.claude/skills/preflight/tests-evidence.py"
export PF_PLANS="$PT/plans"

# ── PT1 형식 검사 — test 는 how: test 항목에만, `<파일>::<이름>` 문자열 또는 목록. 형식이 맞으면 READY 이고 plan.sh test 가 목록으로 싣는다.
_ptplan(){ python3 - "$1" "$2" <<'PY' 2>"$T/py.err"
import json, sys
vers = json.loads(sys.argv[2])
json.dump({"planId": "pt-1", "requirements": [{"id": "R1", "claim": "c1", "verification": vers}],
           "outOfScope": ["x"]}, open(sys.argv[1], 'w'), ensure_ascii=False)
PY
}
git init -q -b feat/pt "$PT/fmt"
_ptplan "$PT/ok.json" '[{"how":"test","what":"w","test":"src/a.test.ts::Refund retries once"},{"how":"test","what":"w2","test":["t/b.mjs::s > c","t/b.mjs::s > d"]},{"how":"test","what":"w3"}]'
_ptplan "$PT/bad.json" '[{"how":"test","what":"w","test":"src/a.test.ts"},{"how":"qa","what":"q","test":"a::b"},{"how":"test","what":"w3","test":"/abs/a.ts::x"},{"how":"test","what":"w4","test":["a::b","a::b"]},{"how":"test","what":"w5","test":"../a::x"},{"how":"test","what":"w6","test":["a::  "]},{"how":"test","what":"w7","test":[]}]'
_pt1=$(bash "$PLT" check "$PT/fmt" "$PT/ok.json" 2>"$T/py.err" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["verdict"], len(d["errors"]))' 2>>"$T/py.err")
_pt1b=$(bash "$PLT" check "$PT/fmt" "$PT/bad.json" 2>"$T/py.err" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["verdict"], [(e["code"], e["ref"].split("/")[-1]) for e in d["errors"]])' 2>>"$T/py.err")
[ "$_pt1" = "READY 0" ] \
  && [ "$_pt1b" = "REVISE [('verification/test', 'verification[0]'), ('verification/test-how', 'verification[1]'), ('verification/test', 'verification[2]'), ('verification/test', 'verification[3]'), ('verification/test', 'verification[4]'), ('verification/test', 'verification[5]'), ('verification/test', 'verification[6]')]" ] \
  && ok "PT1: test 지목 형식 — 문자열·목록 \`<파일>::<이름>\` 은 READY, 이름 없음·how≠test·절대경로·중복·..·빈 이름·빈 목록은 REVISE(항목마다 오류)" \
  || ng "PT1: test 지목 형식 검사가 다르다 ($_pt1 / $_pt1b)$(_diag "$T/py.err")" "READY 0 / REVISE 7건(test-how 는 qa 항목)"

# 승인 대상이다 — test 를 바꾸면 approval 이 CHANGED. plan.sh test 는 지목을 목록으로 싣고, 지목 없는 항목에는 키가 없다.
git -C "$PT/fmt" config user.email t@t; git -C "$PT/fmt" config user.name t; git -C "$PT/fmt" "$G" -q --allow-empty -m i
cp "$PT/ok.json" "$PT/ok-a.json"; bash "$PLT" approve "$PT/fmt" "$PT/ok-a.json" >/dev/null 2>&1; bash "$PLT" adopt "$PT/fmt" "$PT/ok-a.json" >/dev/null 2>&1
_pt1c=$(bash "$PLT" test "$PT/fmt" 2>"$T/py.err" | python3 -c 'import json,sys; d=json.load(sys.stdin); print([(i["ref"], i.get("test")) for i in d["items"]])' 2>>"$T/py.err")
_pt1a=$(bash "$PLT" resolve "$PT/fmt" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>"$T/py.err")
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["requirements"][0]["verification"][0]["test"]="src/a.test.ts::other"; json.dump(d,open(p,"w"))' "$PF_PLANS/_local/fmt/pt-1.json" 2>"$T/py.err"
_pt1d=$(bash "$PLT" resolve "$PT/fmt" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>"$T/py.err")
[ "$_pt1c" = "[('R1/test#1', ['src/a.test.ts::Refund retries once']), ('R1/test#2', ['t/b.mjs::s > c', 't/b.mjs::s > d']), ('R1/test#3', None)]" ] \
  && [ "$_pt1a" = APPROVED ] && [ "$_pt1d" = CHANGED ] \
  && ok "PT1: plan.sh test 가 지목을 목록으로 싣고(없으면 키 없음) · 승인 뒤 test 를 바꾸면 approval=CHANGED (재승인 대상)" \
  || ng "PT1: 지목 전달·승인 결속이 다르다 ($_pt1c · $_pt1a → $_pt1d)$(_diag "$T/py.err")" "목록·None · APPROVED → CHANGED"

# ── PT2 대조 규칙(tests-evidence.py plan-tests) — 합성 분류·결과로 판정만 본다.
#  jest(fullName = describe 와 제목을 공백으로) · node TAP(`a > b > c`) · meta-test 줄 접두(`TW4: …`) · 실패 · 목록 불완전 · 변이 · 지목 없음.
_ptm(){ python3 - "$TEVP" "$1" "$2" "$3" "${4:-1}" <<'PY' 2>"$T/py.err"
import json, subprocess, sys
tev, items, inv, gaps, tracer = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3]), json.loads(sys.argv[4]), sys.argv[5] == '1'
tm = {'planTest': {'planId': 'pt-1', 'items': items}, 'mutations': {'refs': ['R9/test#1']}}
cls = {'selected': {'test-runner': [], **({'requirements-tracer': ['p']} if tracer else {})}, 'laneMeta': {'test-runner': tm}}
res = {'status': 'PASS', 'inventory': inv, **({'inventoryGaps': gaps} if gaps is not None else {})}
p = subprocess.run(['python3', tev, 'plan-tests'], input=json.dumps({'classify': cls, 'result': res}), capture_output=True, text=True)
d = json.loads(p.stdout)
print(json.dumps({'applies': d['applies'], **({i['ref']: i['status'] for i in d.get('items') or []})}, ensure_ascii=False, sort_keys=True))
PY
}
_PTINV='[{"file":"src/a.test.ts","name":"Refund retries once","passed":true},{"file":"src/a.test.ts","name":"Refund fails twice","passed":false},
 {"file":"test/b.test.mjs","name":"suite > sub > case","passed":true},
 {"file":"skills/preflight/meta-test.sh","name":"TW4: PASS 면 워크플로","passed":true},{"file":"skills/preflight/meta-test.sh","name":"TW5: 합성","passed":true},{"file":"skills/preflight/meta-test.sh","name":"TW5: 표시","passed":false}]'
_PTITEMS='[{"ref":"R1/test#1","id":"R1","test":["src/a.test.ts::Refund retries once"]},
 {"ref":"R1/test#2","id":"R1","test":["src/a.test.ts::retries once"]},
 {"ref":"R1/test#3","id":"R1","test":["src/a.test.ts::Refund > retries once"]},
 {"ref":"R2/test#1","id":"R2","test":["test/b.test.mjs::suite >  sub > case"]},
 {"ref":"R2/test#2","id":"R2","test":["test/b.test.mjs::case"]},
 {"ref":"R3/test#1","id":"R3","test":["skills/preflight/meta-test.sh::TW4"]},
 {"ref":"R3/test#2","id":"R3","test":["skills/preflight/meta-test.sh::TW5"]},
 {"ref":"R4/test#1","id":"R4","test":["src/a.test.ts::Refund fails twice"]},
 {"ref":"R5/test#1","id":"R5","test":["src/gone.test.ts::x"]},
 {"ref":"R6/test#1","id":"R6","test":["src/a.test.ts::Refund retries once","src/gone.test.ts::x"]},
 {"ref":"R7/test#1","id":"R7"},
 {"ref":"R9/test#1","id":"R9","test":["src/gone.test.ts::x"]}]'
_pt2a=$(_ptm "$_PTITEMS" "$_PTINV" '[]')
_pt2b=$(_ptm "$_PTITEMS" "$_PTINV" '["suite:pytest"]')
_pt2c=$(_ptm "$_PTITEMS" "$_PTINV" 'null')
_pt2d=$(_ptm "$_PTITEMS" "$_PTINV" '[]' 0)
_w2a='{"R1/test#1": "closed", "R1/test#2": "not-run", "R1/test#3": "not-run", "R2/test#1": "closed", "R2/test#2": "not-run", "R3/test#1": "closed", "R3/test#2": "failed", "R4/test#1": "failed", "R5/test#1": "not-run", "R6/test#1": "not-run", "R7/test#1": "unbound", "R9/test#1": "mutation", "applies": true}'
_w2b='{"R1/test#1": "closed", "R1/test#2": "not-run", "R1/test#3": "not-run", "R2/test#1": "closed", "R2/test#2": "not-run", "R3/test#1": "closed", "R3/test#2": "failed", "R4/test#1": "failed", "R5/test#1": "undecided", "R6/test#1": "undecided", "R7/test#1": "unbound", "R9/test#1": "mutation", "applies": true}'
[ "$_pt2a" = "$_w2a" ] \
  && ok "PT2: 이름 대조 — jest fullName 정확 일치만(describe 생략·' > ' 표기 불일치는 not-run) · TAP 경로(공백 접기) · meta-test 줄 접두(TW4) · 대응 중 실패면 failed · 지목 없음 unbound · 변이 항목 mutation" \
  || ng "PT2: 이름 대조가 다르다 ($_pt2a)$(_diag "$T/py.err")" "$_w2a"
[ "$_pt2b" = "$_w2b" ] && [ "$_pt2c" = "$_w2b" ] \
  && ok "PT2: 목록이 불완전하면(inventoryGaps 비지 않음·키 없음) 목록에 없는 파일의 지목은 undecided — 같은 파일이 목록에 있으면 여전히 not-run" \
  || ng "PT2: 불완전한 목록의 판정이 다르다 ($_pt2b / $_pt2c)$(_diag "$T/py.err")" "R5·R6 undecided, 나머지 같음"
[ "$_pt2d" = '{"applies": false}' ] \
  && ok "PT2: requirements-tracer 가 선택되지 않은 분류(커밋 게이트·계획 없음)에는 적용하지 않는다" \
  || ng "PT2: tracer 없는 분류에 점검이 적용됐다 ($_pt2d)$(_diag "$T/py.err")" '{"applies": false}'

# run-tests.py 가 목록의 완전성을 남긴다 — 이름 목록을 내지 않는 회귀 명령(여기서는 `true` 한 줄)은 inventoryGaps 에 이름이 남는다
#  (tests-wire.sh 의 twsyn·twrt 픽스처 레포 $TW/u). 목록을 내는 meta-test 회귀 명령은 빈 목록이다(PT4).
_ptg=$(twsyn ptgap '{"tscOnly": false, "suites": [{"name": "plain", "marker": "x", "cmd": "true", "why": ["a.ts"]}]}')
_pt2e=$(_twq "$(twrt "$_ptg" ptgap)" '[x for x in d.get("inventoryGaps") or [] if x.startswith("suite:")]')
[ "$_pt2e" = "['suite:plain']" ] \
  && ok "PT2: 이름 목록을 내지 않는 회귀 명령은 result.inventoryGaps 에 남는다 (목록이 불완전하다는 근거)" \
  || ng "PT2: inventoryGaps 가 다르다 ($_pt2e)$(_diag "$TW/run.err")" "['suite:plain']"

# PT2 location 없는 TAP — 항목의 YAML 블록에 location 이 없으면 파일을 모른다(file ''). run-tests.py 는 그 실행을 inventoryGaps 에
#  `suite:<이름>:no-location` 으로 남기고, 그 결과로 대조하면 파일을 지목한 계획 항목은 not-run 이 아니라 undecided 다.
#  회귀 명령은 TAP 을 찍는 스크립트를 `node <파일> --test` 꼴로 불러 node TAP 해석기(runner_kind=tap)를 타게 한다.
cat > "$PT/notap.cjs" <<'EOF'
console.log(["TAP version 13", "# Subtest: suite", "    # Subtest: case", "    ok 1 - case", "      ---", "      duration_ms: 1",
  "      ...", "    1..1", "ok 1 - suite", "  ---", "  duration_ms: 2", "  type: 'suite'", "  ...", "1..1", "# tests 1", "# pass 1", "# fail 0"].join("\n"));
EOF
_ptl=$(twsyn ptloc "{\"tscOnly\": false, \"suites\": [{\"name\": \"tapnoloc\", \"marker\": \"x\", \"cmd\": \"node $PT/notap.cjs --test\", \"why\": [\"a.ts\"]}]}")
_ptlr=$(twrt "$_ptl" ptloc)
_pt2f=$(python3 - "$_ptlr" "$TEVP" <<'PY' 2>"$T/py.err"
import json, subprocess, sys
r = json.load(open(sys.argv[1]))
gaps = [x for x in r.get('inventoryGaps') or [] if x.startswith('suite:')]
items = [{'ref': 'R1/test#1', 'id': 'R1', 'test': ['test/b.test.mjs::suite > case']}]
cls = {'selected': {'requirements-tracer': ['p']}, 'laneMeta': {'test-runner': {'planTest': {'items': items}}}}
st = lambda g: json.loads(subprocess.run(['python3', sys.argv[2], 'plan-tests'], input=json.dumps({'classify': cls, 'result': {'inventory': r['inventory'], 'inventoryGaps': g}}),
                                         capture_output=True, text=True).stdout)['items'][0]['status']
print(r['status'], [(x['file'], x['name']) for x in r['inventory']], gaps, st(gaps))
PY
)
[ "$_pt2f" = "PASS [('', 'suite > case')] ['suite:tapnoloc:no-location'] undecided" ] \
  && ok "PT2: TAP 항목에 location 이 없으면 inventoryGaps 에 suite:<이름>:no-location 이 남고, 그 파일을 지목한 계획 항목은 not-run(blocking)이 아니라 undecided" \
  || ng "PT2: location 없는 TAP 처리가 다르다 ($_pt2f)$(_diag "$TW/run.err")$(_diag "$T/py.err")" "PASS [('', 'suite > case')] ['suite:tapnoloc:no-location'] undecided"

# ── PT3 실제 해석기의 이름 형식 — run-tests.py 의 parse_jest_json(jest --json 픽스처)·parse_tap(node --test TAP 픽스처)이 낸 inventory 로 대조한다.
#  jest fullName 은 describe 와 제목을 공백 한 칸으로 잇고(fullName 이 없으면 ' > '), TAP 은 Subtest 경로를 ' > ' 로 잇는다.
mkdir -p "$PT/fx/src" "$PT/fx/test"
cat > "$PT/fx/jest.json" <<EOF
{"numPassedTests":2,"numFailedTests":0,"numTotalTests":2,"testResults":[{"name":"$PT/fx/src/refund.test.ts","status":"passed","assertionResults":[
 {"status":"passed","title":"retries once","ancestorTitles":["Refund","retry"],"fullName":"Refund retry retries once"},
 {"status":"passed","title":"no full name","ancestorTitles":["Outer"]}]}]}
EOF
cat > "$PT/fx/tap.txt" <<EOF
TAP version 13
# Subtest: suite
    # Subtest: inner case
    ok 1 - inner case
      ---
      duration_ms: 1
      location: '$PT/fx/test/b.test.mjs:3:5'
      ...
    1..1
ok 1 - suite
  ---
  duration_ms: 2
  type: 'suite'
  location: '$PT/fx/test/b.test.mjs:1:1'
  ...
1..1
# tests 1
# pass 1
# fail 0
EOF
_pt3=$(python3 - "$HOME/.claude/skills/preflight/run-tests.py" "$TEVP" "$PT/fx" <<'PY' 2>"$T/py.err"
import importlib.util, json, subprocess, sys
def load(path, name):
    sp = importlib.util.spec_from_file_location(name, path); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m); return m
rt = load(sys.argv[1], 'rt'); fx = sys.argv[3]
inv = rt.parse_jest_json(f'{fx}/jest.json', fx)['inventory'] + rt.parse_tap(open(f'{fx}/tap.txt').read(), fx)['inventory']
items = [{'ref': 'R1/test#1', 'id': 'R1', 'test': ['src/refund.test.ts::Refund retry retries once']},
         {'ref': 'R1/test#2', 'id': 'R1', 'test': ['src/refund.test.ts::Refund > retry > retries once']},
         {'ref': 'R1/test#3', 'id': 'R1', 'test': ['src/refund.test.ts::retries once']},
         {'ref': 'R2/test#1', 'id': 'R2', 'test': ['src/refund.test.ts::Outer > no full name']},
         {'ref': 'R3/test#1', 'id': 'R3', 'test': ['test/b.test.mjs::suite > inner case']},
         {'ref': 'R3/test#2', 'id': 'R3', 'test': ['test/b.test.mjs::inner case']}]
cls = {'selected': {'requirements-tracer': ['p']}, 'laneMeta': {'test-runner': {'planTest': {'items': items}}}}
p = subprocess.run(['python3', sys.argv[2], 'plan-tests'], input=json.dumps({'classify': cls, 'result': {'inventory': inv, 'inventoryGaps': []}}), capture_output=True, text=True)
print(sorted((x['file'], x['name']) for x in inv), [i['status'] for i in json.loads(p.stdout)['items']])
PY
)
[ "$_pt3" = "[('src/refund.test.ts', 'Outer > no full name'), ('src/refund.test.ts', 'Refund retry retries once'), ('test/b.test.mjs', 'suite > inner case')] ['closed', 'not-run', 'not-run', 'closed', 'closed', 'not-run']" ] \
  && ok "PT3: 실제 해석기 형식 — jest fullName(공백 연결)·fullName 없으면 ' > ' 연결·TAP Subtest 경로(' > ')로 지목하면 닫히고, 표기가 다르거나 describe 를 빼면 not-run" \
  || ng "PT3: 해석기 형식 대조가 다르다 ($_pt3)$(_diag "$T/py.err")" "inventory 3건 · closed not-run not-run closed closed not-run"

# ── PT4~ 게이트 끝-대-끝 — tests-wire 픽스처(회귀 명령 meta-test.sh 가 `✅ wire case` 를 낸다)를 PR 브랜치로 만들고 계획을 결속한다.
ptrepo(){ local d="$1"; rm -rf "$d" "$d.git"; git init -q --bare -b main "$d.git"
  twrepo "$d"; git -C "$d" "$G" -qm feat0; git -C "$d" remote add origin "$d.git"; git -C "$d" push -q origin main 2>/dev/null
  git -C "$d" remote set-head origin main 2>/dev/null; git -C "$d" checkout -q -b feat/pt
  echo 'echo y' > "$d/skills/preflight/y.sh"; git -C "$d" add -A; git -C "$d" "$G" -qm c1; }
# 계획: <repo> <planId> <R1 의 test JSON(null 이면 지목 없음)> [R2 의 test JSON]
ptbind(){ python3 - "$PT/$2.json" "$2" "$3" "${4:-}" <<'PY' 2>"$T/py.err"
import json, sys
p, pid, t1 = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
t2 = json.loads(sys.argv[4]) if sys.argv[4] else None
v = lambda t: {"how": "test", "what": "w", **({"test": t} if t is not None else {})}
reqs = [{"id": "R1", "claim": "a", "verification": [v(t1)]}] + ([{"id": "R2", "claim": "b", "verification": [v(t2)]}] if sys.argv[4] else [])
json.dump({"planId": pid, "requirements": reqs, "outOfScope": ["x"]}, open(p, "w"))
PY
  bash "$PLT" approve "$1" "$PT/$2.json" >/dev/null 2>&1 && bash "$PLT" adopt "$1" "$PT/$2.json" >/dev/null 2>&1; }
ptgate(){ TMPDIR="$TW/tmp" VAULT_EXEMPT="pt/$(basename "$1").git" bash "$PFR" prepare "$1" "$2" > "$TW/prep.json" 2>"$TW/prep.err"; twrun; }
# 데이터 스크립트의 payload(planTests) — after.json 이 workflow 일 때만
ptpayload(){ python3 -c 'import json,re,sys
a=json.load(open(sys.argv[1])); t=(a.get("args") or {}).get("tests")
d=json.loads(json.loads(re.search(r"^return (\".*\");$", open(t["script"]).read(), re.M).group(1))) if t else {}
pt=d.get("planTests"); print(json.dumps(None if pt is None else {"closed": pt["closed"], "notRun": pt["notRun"], "items": {i["ref"]: i["status"] for i in pt["items"]}}, sort_keys=True))' "$TW/after.json" 2>"$T/py.err"; }
ptargs(){ python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TW/after.json" "$1" 2>"$T/py.err"; }

# PT4 대응 없음 — R1 은 실행된 `wire case`, R2 는 없는 `missing case`. 테스트 자체는 PASS 지만 tests-failed + plan-test-not-run, 워크플로 인자 없음.
ptrepo "$PT/r4"; ptbind "$PT/r4" pt-4 '"skills/preflight/meta-test.sh::wire case"' '"skills/preflight/meta-test.sh::missing case"'
ptgate "$PT/r4" pr
_pt4n=$(_twq "$TW/prep.json" 'd.get("nonce")')
_pt4=$(python3 - "$TW/after.json" "$TEVP" "$PT/r4" "$_pt4n" <<'PY' 2>"$T/py.err"
import json, subprocess, sys
a = json.load(open(sys.argv[1]))
c = json.loads(subprocess.run(['python3', sys.argv[2], 'cmds', sys.argv[3], sys.argv[4]], capture_output=True, text=True).stdout)
r = json.load(open(c['resultDir'] + '/result.json'))
f = a.get('failed') or [{}]
print(r['status'], r.get('inventoryGaps'), a['action'], 'args' in a, [x['rule'] for x in a.get('failed') or []], f[0].get('file'), a.get('planNotRun'),
      a.get('findingIds'), 'wire case' in (f[0].get('tail') or ''), '--round=2' in a.get('next', ''))
PY
)
[ "$_pt4" = "PASS [] tests-failed False ['plan-test-not-run'] skills/preflight/meta-test.sh ['R2/test#1'] ['test-runner:plan-test-not-run@skills/preflight/meta-test.sh#r2-test-1'] True True" ] \
  && ok "PT4: 계획이 지목한 테스트가 실행 목록에 없으면 테스트가 PASS 여도 tests-failed — plan-test-not-run(blocking, file=지목 파일, id 에 계획 참조), 워크플로 인자 없음, 그 파일에서 돈 이름을 꼬리로 안내" \
  || ng "PT4: 대응 없음 처리가 다르다 ($_pt4)$(_diag "$TW/after.err")$(_diag "$T/py.err")" "PASS [] tests-failed False ['plan-test-not-run'] … ['R2/test#1'] …#r2-test-1 True True"

# PT5 통과 — R1 만 지목(실행·통과). 워크플로로 가고 데이터 스크립트의 planTests 에 R1/test#1 이 closed 로 실린다.
#  합성 lane 의 tested[] 에 deterministic 항목이, tracer 프롬프트에 "결정론으로 닫힌 테스트 항목" 줄이 그 참조와 함께 있다.
ptrepo "$PT/r5"; ptbind "$PT/r5" pt-5 '["skills/preflight/meta-test.sh::wire case"]'
ptgate "$PT/r5" pr
_pt5=$(_twq "$TW/after.json" 'd["action"], "tests" in d["args"]'); _pt5p=$(ptpayload)
ptargs "$PT/args5.json"; twjs "$PT/args5.json"
_pt5j=$(_twq "$TW/js.out" '"requirements-tracer" in d["calls"], "결정론으로 닫힌 테스트 항목" in d["prompts"].get("requirements-tracer", ""), "R1/test#1" in d["prompts"].get("requirements-tracer", "").split("결정론으로 닫힌 테스트 항목")[-1][:300], "\"deterministic\": true" in d["prompts"].get("requirements-tracer", "")')
[ "$_pt5" = "workflow True" ] && [ "$_pt5p" = '{"closed": ["R1/test#1"], "items": {"R1/test#1": "closed"}, "notRun": []}' ] && [ "$_pt5j" = "True True True True" ] \
  && ok "PT5: 지목한 테스트가 통과하면 워크플로로 가고 planTests.closed 에 실린다 · tracer 프롬프트에 결정론 닫힘 줄(그 참조)과 상류 보고 tested[] 의 deterministic 항목이 있다" \
  || ng "PT5: 결정론 닫힘 전달이 다르다 ($_pt5 · $_pt5p · $_pt5j)$(_diag "$TW/js.err")$(_diag "$TW/after.err")" "workflow True · closed [R1/test#1] · True True True True"

# PT5 기록 단계 — tests-evidence.py verify 가 검증한(sha 대조) result.json 으로 같은 함수를 다시 돌려 evidence.planTests 를 낸다
#  (머지 보고의 닫힘 수가 이것을 쓴다). after-tests 가 낸 closed 와 같아야 한다.
twtx "$PT/c5/projects/p1/s1.jsonl"; mkdir -p "$PT/c5/projects/p1/s1/subagents/workflows/wf_1"
_pt5v=$(python3 - "$TEVP" "$PT/r5" "$(git -C "$PT/r5" rev-parse --absolute-git-dir)/claude-preflight.classify.json" "$(_twq "$TW/prep.json" 'd["nonce"]')" "$PT/c5/projects/p1/s1/subagents/workflows/wf_1" <<'PY' 2>"$T/py.err"
import json, subprocess, sys, time
tev, repo, clsf, n, wf = sys.argv[1:6]
pl = {'classify': json.load(open(clsf)), 'lane': {'status': 'PASS', 'via': 'run-tests', 'nonce': n}, 'transcripts': wf, 'recordTs': int(time.time())}
d = json.loads(subprocess.run(['python3', tev, 'verify', repo], input=json.dumps(pl), capture_output=True, text=True).stdout)
print(d.get('ok'), (d.get('evidence') or {}).get('planTests'), d.get('reason'))
PY
)
[ "$_pt5v" = "True {'planId': 'pt-5', 'closed': ['R1/test#1'], 'notRun': [], 'failed': [], 'undecided': []} None" ] \
  && ok "PT5: 기록 단계의 증거 검증이 검증한 result.json 으로 같은 판정(evidence.planTests.closed = R1/test#1)을 다시 낸다" \
  || ng "PT5: 기록 단계의 결정론 닫힘 재계산이 다르다 ($_pt5v)$(_diag "$T/py.err")" "True {planId pt-5, closed [R1/test#1] …} None"

# PT6 지목 없는 항목 — 이전처럼 tracer 몫(unbound). 막지 않고, 결정론 닫힘 줄도 없다(항목 참조는 이전처럼 tracer 에 간다).
ptrepo "$PT/r6"; ptbind "$PT/r6" pt-6 'null'
ptgate "$PT/r6" pr
_pt6=$(_twq "$TW/after.json" 'd["action"]'); _pt6p=$(ptpayload)
ptargs "$PT/args6.json"; twjs "$PT/args6.json"
_pt6j=$(_twq "$TW/js.out" '"결정론으로 닫힌 테스트 항목" in d["prompts"].get("requirements-tracer", ""), "R1/test#1" in d["prompts"].get("requirements-tracer", "")')
[ "$_pt6" = workflow ] && [ "$_pt6p" = '{"closed": [], "items": {"R1/test#1": "unbound"}, "notRun": []}' ] && [ "$_pt6j" = "False True" ] \
  && ok "PT6: test 지목이 없는 항목은 unbound 로 tracer 몫이다 (막지 않고 결정론 닫힘 줄 없음 · 항목 참조는 이전처럼 tracer 에 간다)" \
  || ng "PT6: 지목 없는 항목 처리가 다르다 ($_pt6 · $_pt6p · $_pt6j)$(_diag "$TW/js.err")" "workflow · unbound · False True"

# PT7 점검 없음 — 계획이 없거나(NONE) DANGLING 이면 tracer 가 선택되지 않아 planTests 가 없다. 커밋 게이트도 같다(계획이 있어도).
ptrepo "$PT/r7"; ptgate "$PT/r7" pr; _pt7a="$(_twq "$TW/after.json" 'd["action"]') $(ptpayload)"
ptbind "$PT/r7" pt-7 '"skills/preflight/meta-test.sh::missing case"'
echo 'echo z' > "$PT/r7/skills/preflight/z.sh"; git -C "$PT/r7" add -A
ptgate "$PT/r7" "$G"; _pt7c="$(_twq "$TW/after.json" 'd["action"]') $(ptpayload)"
_pt7body=$(bash "$PLT" resolve "$PT/r7" | python3 -c 'import json,sys; print(json.load(sys.stdin)["path"])' 2>"$T/py.err")
case "$_pt7body" in "$PF_PLANS"/*/pt-7.json) rm -f -- "$_pt7body" ;; esac
_pt7s=$(bash "$PLT" resolve "$PT/r7" | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])' 2>"$T/py.err")
ptgate "$PT/r7" pr; _pt7b="$(_twq "$TW/after.json" 'd["action"]') $(ptpayload)"
[ "$_pt7a" = "workflow null" ] && [ "$_pt7s" = DANGLING ] && [ "$_pt7b" = "workflow null" ] && [ "$_pt7c" = "workflow null" ] \
  && ok "PT7: 계획 없음·DANGLING PR 게이트와 계획이 있는 커밋 게이트는 점검하지 않는다 (지목한 테스트가 없어도 워크플로 · planTests 없음)" \
  || ng "PT7: 점검 적용 범위가 다르다 (none=$_pt7a · $_pt7s=$_pt7b · commit=$_pt7c)$(_diag "$TW/after.err")" "workflow null ×3 · DANGLING"

# ── PT8 머지 보고의 닫힘 수 — receipt.sh 의 _trace_summary 를 떼어 실행한다. 검증한 결과로 다시 계산한 planTests.closed 가
#  claim 의 verify 축 항목(qa 밖)을 전부 덮으면 tracer 판정과 무관하게 verify 는 닫힌 것이다. review 항목이 섞이면 tracer 판정을 따른다.
_pt8=$(python3 - "$R" <<'PY' 2>"$T/py.err"
import json, os, sys
src = open(sys.argv[1]).read()
body = src[src.index("_CLOSED = ('FOUND', 'NA')"):src.index("\ndata['branches'].setdefault(")]
os.environ['KIND'] = 'pr'
os.environ['PLANCLAIMS'] = json.dumps({'status': 'FOUND', 'planId': 'p', 'approval': 'APPROVED', 'ids': ['R1', 'R2', 'R3'],
                                       'refs': {'R1': ['R1/test#1', 'R1/qa#1'], 'R2': ['R2/test#1', 'R2/review#1'], 'R3': ['R3/test#1']}})
claims = [{'id': 'R1', 'impl': 'FOUND', 'verify': 'MISSING', 'validate': 'FOUND'},
          {'id': 'R2', 'impl': 'FOUND', 'verify': 'MISSING', 'validate': 'NA'},
          {'id': 'R3', 'impl': 'FOUND', 'verify': 'FOUND', 'validate': 'NA'}]
g = {'os': os, 'json': json, 'tdir': 'x', 'lane_outputs': {'requirements-tracer': {'claims': claims}},
     'tests_evidence': {'planTests': {'closed': ['R1/test#1', 'R2/test#1']}}}
exec(body, g)
o = g['_trace_summary']()
g['tests_evidence'] = None
o2 = g['_trace_summary']()
print(json.dumps([o['closed'], [x['id'] for x in o['open']], o.get('testsClosed'), o.get('verifyByTests'), o2['closed'], o2.get('testsClosed')]))
PY
)
# 보고 줄 — 기록된 trace 를 receipt.sh report pr 이 그대로 낸다
mkdir -p "$PT/r8"; git -C "$PT/r8" init -q -b feat/r8
python3 - "$PT/r8/.git/claude-preflight.json" <<'PY' 2>"$T/py.err"
import json, sys, time
json.dump({'schema': 2, 'branches': {'feat/r8': {'pr': {'ts': int(time.time()), 'lanes': {}, 'classification': {},
    'trace': {'plan': 'FOUND', 'planId': 'p', 'approval': 'APPROVED', 'total': 3, 'closed': 2, 'open': [{'id': 'R2', 'why': 'verify MISSING'}],
              'unknown': [], 'testsClosed': ['R1/test#1', 'R2/test#1'], 'verifyByTests': ['R1']}}}}}, open(sys.argv[1], 'w'))
PY
_pt8r=$("$R" report pr "$PT/r8" 2>&1 | grep -F 'claim 3개 중 2개 닫힘')
_pt8ok=0; case "$_pt8r" in *"테스트 항목 2개는 결정론으로 닫힘"*"(tracer 판정과 달라 결정론을 따름: R1)"*"열림: R2(verify MISSING)"*) _pt8ok=1 ;; esac
[ "$_pt8" = '[2, ["R2"], ["R1/test#1", "R2/test#1"], ["R1"], 1, null]' ] && [ "$_pt8ok" = 1 ] \
  && ok "PT8: 머지 보고 닫힘 수 — verify 축 항목(qa 밖)이 전부 결정론 닫힘이면 tracer 의 MISSING 을 덮어 닫힘(R1) · review 가 섞이면 tracer 를 따름(R2) · 증거가 없으면 tracer 그대로 · 보고 줄이 수와 근거를 낸다" \
  || ng "PT8: 닫힘 수가 결정론 닫힘과 어긋난다 ($_pt8 · $_pt8r)$(_diag "$T/py.err")" '[2, ["R2"], [..], ["R1"], 1, null] · 보고 줄'

# ── PT9 문서 — 지적 어휘(워크플로 RULES)·흐름(SKILL.md)·결정(DECISIONS.md)·계획 작성 안내(change-planner)·tracer 계약에 새 계약이 있다
_pt9=""
grep -qF "'plan-test-not-run':" "$HOME/.claude/skills/preflight/preflight.js" || _pt9="$_pt9 RULES"
for _w in plan-test-not-run planNotRun '계획 닫힘 사전 점검' inventoryGaps; do grep -qF -- "$_w" "$HOME/.claude/skills/preflight/SKILL.md" || _pt9="$_pt9 SKILL:$_w"; done
for _w in plan-test-not-run plan-test-match-is-one-function '커밋 게이트는 점검하지 않는다'; do grep -qF -- "$_w" "$HOME/.claude/skills/preflight/DECISIONS.md" || _pt9="$_pt9 DEC:$_w"; done
grep -qF '"test": "src/refund.spec.ts::' "$HOME/.claude/agents/change-planner.md" || _pt9="$_pt9 planner"
grep -qF 'deterministic: true' "$HOME/.claude/agents/requirements-tracer.md" || _pt9="$_pt9 tracer"
grep -qF '`test`' "$HOME/.claude/skills/plan/SKILL.md" || _pt9="$_pt9 plan-skill"
[ -z "$_pt9" ] && ok "PT9: 새 지적 어휘·흐름·결정·계획 작성 안내·tracer 계약이 문서에 있다" \
  || ng "PT9: 문서에 빠진 것이 있다:$_pt9" "RULES·SKILL.md·DECISIONS.md·change-planner·requirements-tracer·plan SKILL"

unset PF_PLANS

# ── QL 계획 계보(supersedes) — 다시 승인된 계획이 앞 계획의 QA 증거를 (claim, what) 본문이 같은 항목에 한해 이어받는다.
#  근거는 DECISIONS.md 2026-12-03 「QA 증거 이월」. 참조(R1/qa#1)는 계획마다 다시 매겨지므로 참조가 아니라 본문으로 맞춘다.
export PF_PLANS="$PT/qlplans"
QL="$PT/ql"; rm -rf "$QL"; mkdir -p "$QL"
# _qlplan <파일> <planId> <supersedes JSON 또는 -> <requirements JSON: [[claim, [what…]], …]>
_qlplan(){ python3 - "$@" <<'PY' 2>"$T/py.err"
import json, sys
path, pid, sup, reqs = sys.argv[1], sys.argv[2], sys.argv[3], json.loads(sys.argv[4])
d = {"planId": pid, "requirements": [{"id": f"R{i+1}", "claim": c, "verification": [{"how": "qa", "what": w} for w in ws]}
                                     for i, (c, ws) in enumerate(reqs)], "outOfScope": ["x"]}
if sup != '-':
    d["supersedes"] = json.loads(sup)
json.dump(d, open(path, 'w'), ensure_ascii=False)
PY
}
# _qlrepo <이름> — 원격·main·feat 브랜치가 있는 저장소. 앞 계획은 다른 브랜치에서 adopt 해 저장소에 넣는다.
_qlrepo(){ local r="$QL/$1"; git init -q --bare -b main "$r.git"; git init -q -b main "$r"
  git -C "$r" config user.email t@t; git -C "$r" config user.name t; git -C "$r" remote add origin "$r.git"
  printf 'a\n' > "$r/a.txt"; git -C "$r" add -A; git -C "$r" "$G" -qm init; git -C "$r" push -q origin main 2>/dev/null
  git -C "$r" remote set-head origin main 2>/dev/null; }
# _qlold <repo> <planId> <requirements JSON> — 앞 계획을 저장소에 넣는다(결속은 버려질 브랜치에).
_qlold(){ git -C "$QL/$1" checkout -q -b "old/$2"; _qlplan "$QL/$1-$2.json" "$2" - "$3"
  bash "$PLT" adopt "$QL/$1" "$QL/$1-$2.json" >/dev/null 2>&1; git -C "$QL/$1" checkout -q main; }
# _qlnew <repo> <planId> <supersedes|-> <requirements JSON> <기록 planId> <passed 쉼표목록> — 새 계획을 승인·결속하고 커밋 하나에 QA 기록을 남긴다.
_qlnew(){ local r="$QL/$1"; git -C "$r" checkout -q -b feat/ql
  _qlplan "$QL/$1-$2.json" "$2" "$3" "$4"; [ -n "${_QL_NOAPPROVE:-}" ] || bash "$PLT" approve "$r" "$QL/$1-$2.json" >/dev/null 2>&1; bash "$PLT" adopt "$r" "$QL/$1-$2.json" >/dev/null 2>&1
  printf 'b\n' > "$r/b.txt"; git -C "$r" add -A; git -C "$r" "$G" -qm c1
  mkdir -p "$r/.git/claude-preflight.qa"
  python3 -c '
import json, sys
t = sys.argv[2]
json.dump({"schema":1,"indexTree":t,"verdict":"PASS","planId":sys.argv[3],"coverage":{"passed":[x for x in sys.argv[4].split(",") if x],"failed":[],"notRun":[]}}, open(sys.argv[1],"w"))' \
    "$r/.git/claude-preflight.qa/$(git -C "$r" rev-parse 'HEAD^{tree}').json" "$(git -C "$r" rev-parse 'HEAD^{tree}')" "$5" "$6"
  "$CL" "$r" pr > "$r/c.json" 2>/dev/null; }
# _qlout <repo> — 상태·이월 요약 한 줄
_qlout(){ python3 - "$QL/$1/c.json" <<'PY' 2>"$T/py.err"
import json, sys
m = json.load(open(sys.argv[1]))["laneMeta"].get("requirements-tracer") or {}
rec = m.get("qaRecords") or []
print(json.dumps({"cov": m.get("qaCoverage"), "ign": [r.get("ignored") for r in rec],
                  "carried": [r["carried"]["map"] if r.get("carried") else None for r in rec],
                  "n": len(m.get("qaCarried") or [])}, sort_keys=True))
PY
}

_qlpath(){ bash "$PLT" resolve "$QL/e" | python3 -c 'import json,sys; print(json.load(sys.stdin)["path"])'; }

# QL1 이월 — 앞 계획의 기록이 본문이 같은 항목만 닫는다. 새 계획은 번호가 달라졌고(R2) 한 항목은 what 이 바뀌었다.
_qlrepo a; _qlold a old-1 '[["c1",["w1","w2"]]]'
_qlnew a new-1 '["old-1"]' '[["other",["x"]],["c1",["w1","w2-changed"]]]' old-1 'R1/qa#1,R1/qa#2'
_ql1=$(_qlout a)
[ "$_ql1" = '{"carried": [{"R1/qa#1": "R2/qa#1"}], "cov": {"R1/qa#1": "MISSING", "R2/qa#1": "PASS", "R2/qa#2": "MISSING"}, "ign": [null], "n": 1}' ] \
  && ok "QL1: supersedes 에 적은 앞 계획의 QA 기록이 (claim, what) 이 같은 항목만 닫는다 — 번호가 밀려도 본문으로 맞추고, what 이 바뀐 항목은 MISSING" \
  || ng "QL1: 이월 결과가 다르다 ($_ql1)$(_diag "$T/py.err")" 'R1/qa#1→R2/qa#1 만 PASS · R2/qa#2 MISSING'

# QL2 계보를 안 적으면 그대로 무시 — 같은 기록이 other-plan.
_qlrepo b; _qlold b old-1 '[["c1",["w1","w2"]]]'
_qlnew b new-1 - '[["c1",["w1","w2"]]]' old-1 'R1/qa#1,R1/qa#2'
_ql2=$(_qlout b)
[ "$_ql2" = '{"carried": [null], "cov": {"R1/qa#1": "MISSING", "R1/qa#2": "MISSING"}, "ign": ["other-plan"], "n": 0}' ] \
  && ok "QL2: supersedes 가 없으면 다른 계획의 기록은 여전히 세지 않는다 (other-plan)" \
  || ng "QL2: 계보 없이 이월된다 ($_ql2)$(_diag "$T/py.err")" 'ignored other-plan · 전부 MISSING'

# QL3 분할 — 앞 계획 하나(항목 둘)를 둘로 쪼갠 계획이 각자 자기 항목만 닫는다.
_qlrepo c1; _qlold c1 old-1 '[["c1",["w1"]],["c2",["w2"]]]'
_qlnew c1 new-a '["old-1"]' '[["c1",["w1"]],["c2",["w2-changed"]]]' old-1 'R1/qa#1,R2/qa#1'
_qlrepo c2; _qlold c2 old-1 '[["c1",["w1"]],["c2",["w2"]]]'
_qlnew c2 new-b '["old-1"]' '[["c1",["w1-changed"]],["c2",["w2"]]]' old-1 'R1/qa#1,R2/qa#1'
_ql3a=$(_qlout c1); _ql3b=$(_qlout c2)
[ "$_ql3a" = '{"carried": [{"R1/qa#1": "R1/qa#1"}], "cov": {"R1/qa#1": "PASS", "R2/qa#1": "MISSING"}, "ign": [null], "n": 1}' ] \
  && [ "$_ql3b" = '{"carried": [{"R2/qa#1": "R2/qa#1"}], "cov": {"R1/qa#1": "MISSING", "R2/qa#1": "PASS"}, "ign": [null], "n": 1}' ] \
  && ok "QL3: 분할 — 같은 앞 계획을 대체한 두 계획이 각자 본문이 같은 항목만 닫는다" \
  || ng "QL3: 분할 이월이 다르다 ($_ql3a / $_ql3b)$(_diag "$T/py.err")" '각자 한 항목만 PASS'

# QL4 모호함 — 같은 (claim, what) 이 앞 계획에 둘이거나 새 계획에 둘이면 짝을 짓지 않는다.
_qlrepo d1; _qlold d1 old-1 '[["c1",["w1","w1"]]]'
_qlnew d1 new-1 '["old-1"]' '[["c1",["w1"]]]' old-1 'R1/qa#1,R1/qa#2'
_qlrepo d2; _qlold d2 old-1 '[["c1",["w1"]]]'
_qlnew d2 new-1 '["old-1"]' '[["c1",["w1","w1"]]]' old-1 'R1/qa#1'
_ql4a=$(_qlout d1); _ql4b=$(_qlout d2)
[ "$_ql4a" = '{"carried": [{}], "cov": {"R1/qa#1": "MISSING"}, "ign": [null], "n": 0}' ] \
  && [ "$_ql4b" = '{"carried": [{}], "cov": {"R1/qa#1": "MISSING", "R1/qa#2": "MISSING"}, "ign": [null], "n": 0}' ] \
  && ok "QL4: 같은 (claim, what) 이 앞 계획이나 새 계획에 둘 이상이면 매핑하지 않는다" \
  || ng "QL4: 모호한 키가 매핑된다 ($_ql4a / $_ql4b)$(_diag "$T/py.err")" '둘 다 MISSING · 매핑 없음'

# QL5 앞 계획 본체가 저장소에 없다 — 세지 않고 사유를 남긴다.
_qlrepo e
_qlnew e new-1 '["gone-1"]' '[["c1",["w1"]]]' gone-1 'R1/qa#1'
_ql5=$(_qlout e)
[ "$_ql5" = '{"carried": [null], "cov": {"R1/qa#1": "MISSING"}, "ign": ["superseded-plan-unreadable"], "n": 0}' ] \
  && ok "QL5: 대체된 계획 본체를 읽지 못하면 그 기록은 세지 않고 superseded-plan-unreadable 로 보인다" \
  || ng "QL5: 앞 계획이 없을 때 처리가 다르다 ($_ql5)$(_diag "$T/py.err")" 'ignored superseded-plan-unreadable · MISSING'

# QL5b 계보도 승인 대상 — 승인되지 않았거나(NONE) 승인 뒤 supersedes 가 바뀌어(CHANGED) 있으면 이월하지 않는다.
_qlrepo f1; _qlold f1 old-1 '[["c1",["w1"]]]'
_qlnew f1 new-1 '["old-1"]' '[["c1",["w1"]]]' old-1 'R1/qa#1'
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["supersedes"]=["old-1","old-2"]; json.dump(d,open(p,"w"))' "$(PF_PLANS="$PF_PLANS" bash "$PLT" resolve "$QL/f1" | python3 -c 'import json,sys; print(json.load(sys.stdin)["path"])')" 2>"$T/py.err"
"$CL" "$QL/f1" pr > "$QL/f1/c.json" 2>/dev/null
_ql5c=$(_qlout f1)
_qlrepo f2; _qlold f2 old-1 '[["c1",["w1"]]]'
_QL_NOAPPROVE=1 _qlnew f2 new-1 '["old-1"]' '[["c1",["w1"]]]' old-1 'R1/qa#1'
_ql5n=$(_qlout f2)
[ "$_ql5c" = '{"carried": [null], "cov": {"R1/qa#1": "MISSING"}, "ign": ["superseded-unapproved"], "n": 0}' ] \
  && [ "$_ql5n" = "$_ql5c" ] \
  && ok "QL5b: 계보는 승인된 계획에서만 이월한다 — 승인 뒤 supersedes 가 바뀌었거나(CHANGED) 승인 전(NONE)이면 superseded-unapproved 로 세지 않는다" \
  || ng "QL5b: 미승인 계보가 이월된다 ($_ql5c / $_ql5n)$(_diag "$T/py.err")" 'ignored superseded-unapproved · MISSING'

# QL6 supersedes 형식 검사 — 목록 아님·빈 목록·빈 문자열·자기 id·중복은 REVISE, 올바른 값은 READY.
_ql6=""
for _c in '"x"|supersedes/format' '[]|supersedes/format' '[""]|supersedes/format' '["ql6"]|supersedes/self' '["a","a"]|supersedes/duplicate' '["a"]|READY'; do
  _qlplan "$QL/ql6.json" ql6 "${_c%%|*}" '[["c1",["w1"]]]'
  _v=$(bash "$PLT" check "$QL/e" "$QL/ql6.json" 2>"$T/py.err" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["verdict"] if d["verdict"]=="READY" else ",".join(e["code"] for e in d["errors"]))' 2>>"$T/py.err")
  [ "$_v" = "${_c#*|}" ] || _ql6="$_ql6 [${_c%%|*} → $_v]"
done
[ -z "$_ql6" ] && ok "QL6: plan.sh check — supersedes 가 목록 아님·빈 목록·빈 문자열·자기 id·중복이면 REVISE, 올바르면 READY" \
  || ng "QL6: supersedes 검사가 다르다:$_ql6$(_diag "$T/py.err")" '각 사례의 코드'

# QL7 승인 — supersedes 가 없는 계획의 digest 는 이 필드가 생기기 전 공식 그대로이고, 있으면 승인 대상이다.
_qlplan "$QL/ql7.json" ql7 - '[["c1",["w1"]]]'
_ql7d=$(bash "$PLT" approve "$QL/e" "$QL/ql7.json" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["digest"])' 2>>"$T/py.err")
_ql7e=$(python3 - "$QL/ql7.json" <<'PY' 2>"$T/py.err"
import hashlib, json, sys
d = json.load(open(sys.argv[1]))
b = {'requirements': d['requirements'], 'invariants': d.get('invariants')}
print(hashlib.sha1(json.dumps(b, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()).hexdigest())
PY
)
git -C "$QL/e" checkout -q -b feat/ql7; bash "$PLT" adopt "$QL/e" "$QL/ql7.json" >/dev/null 2>&1
_ql7a=$(bash "$PLT" resolve "$QL/e" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>>"$T/py.err")
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["supersedes"]=["old-1"]; json.dump(d,open(p,"w"))' "$(_qlpath)" 2>"$T/py.err"
_ql7b=$(bash "$PLT" resolve "$QL/e" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>>"$T/py.err")
# 승인된 계획의 supersedes 를 바꿔도 CHANGED — 승인 때 이미 있던 값이 달라지는 경우
_qlplan "$QL/ql7s.json" ql7s '["old-1"]' '[["c1",["w1"]]]'; bash "$PLT" approve "$QL/e" "$QL/ql7s.json" >/dev/null 2>&1
git -C "$QL/e" checkout -q -b feat/ql7s; bash "$PLT" adopt "$QL/e" "$QL/ql7s.json" >/dev/null 2>&1
_ql7c=$(bash "$PLT" resolve "$QL/e" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>>"$T/py.err")
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["supersedes"]=["old-1","old-2"]; json.dump(d,open(p,"w"))' "$(_qlpath)" 2>"$T/py.err"
_ql7f=$(bash "$PLT" resolve "$QL/e" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin)["approval"])' 2>>"$T/py.err")
[ -n "$_ql7d" ] && [ "$_ql7d" = "$_ql7e" ] && [ "$_ql7a" = APPROVED ] && [ "$_ql7b" = CHANGED ] && [ "$_ql7c" = APPROVED ] && [ "$_ql7f" = CHANGED ] \
  && ok "QL7: supersedes 가 없으면 digest 는 이전 공식과 같고, 승인 뒤 supersedes 를 더하거나 바꾸면 approval=CHANGED" \
  || ng "QL7: 승인 결속이 다르다 (digest $_ql7d vs $_ql7e · $_ql7a → $_ql7b · $_ql7c → $_ql7f)$(_diag "$T/py.err")" 'digest 일치 · APPROVED→CHANGED · APPROVED→CHANGED'
unset PF_PLANS
