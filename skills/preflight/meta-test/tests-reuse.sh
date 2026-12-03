#!/bin/bash
# meta-test — PR 게이트가 커밋 게이트의 결정론 테스트 실행 결과를 재사용한다: prepare 의 판정(tests-evidence.py reuse_check) ·
#  합성 lane 의 표시(via run-tests-reuse) · 기록 단계의 재계산(tests-reuse-invalid) · 끄는 스위치(PF_TESTS_REUSE=0) · 적중 집계.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$R·$G 와 tests-wire.sh 의 twprep·twrun·twtx·twjs·twrec·_twq·$PFR 를 쓴다.
# 근거는 DECISIONS.md 2026-12-03 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」.

echo "== 커밋 게이트 테스트 결과 재사용 (PR prepare · 합성 lane · 기록 재계산 · 스위치 · 집계) =="
TR="$T/tr"; rm -rf "$TR"; mkdir -p "$TR"
LCMR="$HOME/.claude/skills/preflight/lane-cache-measure.py"

# 픽스처: tests-wire 의 shell-tool 레포를 origin 이 있는 PR 브랜치로 만들고 변경 하나를 스테이징한다.
trrepo(){ local d="$1"; rm -rf "$d" "$d.git"; git init -q --bare -b main "$d.git"
  twrepo "$d"; git -C "$d" "$G" -qm feat0; git -C "$d" remote add origin "$d.git"; git -C "$d" push -q origin main 2>/dev/null
  git -C "$d" remote set-head origin main 2>/dev/null; git -C "$d" checkout -q -b feat/ru
  echo 'echo y' > "$d/skills/preflight/y.sh"; git -C "$d" add -A; }
# 커밋 게이트 한 번 — prepare → start·wait → after → 합성 lane → 전사 → 기록 → 커밋. 기록 결과를 낸다. 커밋 게이트 nonce 는 $TR/cnonce
trcommit(){ local d="$1" cfg="$2" l
  twprep "$d" >/dev/null; _twq "$TW/prep.json" 'd["nonce"]' > "$TR/cnonce"; cp "$TW/prep.json" "$TR/cprep.json"; twrun
  python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TW/after.json" "$TR/cargs.json" 2>"$T/py.err"
  twjs "$TR/cargs.json"; l=$(_twq "$TW/js.out" 'json.dumps(d["receiptLanes"])')
  twtx "$cfg/projects/p1/s1.jsonl"; mkdir -p "$cfg/projects/p1/s1/subagents/workflows/wf_1"
  twrec "$cfg" "$d" "$l" "$cfg/projects/p1/s1/subagents/workflows/wf_1"
  git -C "$d" "$G" -qm c1; }
# PR prepare — <repo> [env…] → $TR/pr.json · rc. 관측 로그는 $TR/log.jsonl
trpr(){ local d="$1"; shift; env "$@" PF_LOG="$TR/log.jsonl" TMPDIR="$TW/tmp" VAULT_EXEMPT="tr/$(basename "$d").git" \
  bash "$PFR" prepare "$d" pr > "$TR/pr.json" 2>"$TR/pr.err"; echo $?; }
# PR 기록 — <repo> <lanes JSON> [env…] → "(outcome, reason, detail)". 전사는 넘기지 않는다(재사용 경로는 전사를 보지 않는다).
trrec(){ local d="$1" l="$2"; shift 2; rm -f "$TR/rec.jsonl"
  env "$@" CLAUDE_CONFIG_DIR="$TR/empty" PF_LOG="$TR/rec.jsonl" "$R" record pr "$d" "$l" > "$TR/rec.out" 2>&1
  python3 -c 'import json,sys,os
L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()] if os.path.exists(sys.argv[1]) else []
r=[e for e in L if e.get("event")=="record"]
print((r[-1].get("outcome"), r[-1].get("reason"), r[-1].get("detail") if isinstance(r[-1].get("detail"), str) else None) if r else ("none", None, None))' "$TR/rec.jsonl" 2>"$T/py.err"; _pytb $LINENO; }
mkdir -p "$TR/empty/projects"
# 영수증·결과를 고쳐 쓴다 — <python 식(e=영수증 entry·r=result·k=결과 디렉터리의 분류 사본)> : result.json 을 바꾸면 영수증의 resultSha256 도 맞춘다(기록된 R 을 흉내).
trmut(){ python3 - "$TR/r" "$(cat "$TR/cnonce")" "$1" <<'PY' 2>"$T/py.err"
import hashlib, json, os, subprocess, sys
repo, n, expr = sys.argv[1:4]
gd = subprocess.run(['git', '-C', repo, 'rev-parse', '--absolute-git-dir'], capture_output=True, text=True).stdout.strip()
cd = subprocess.run(['git', '-C', repo, 'rev-parse', '--git-common-dir'], capture_output=True, text=True).stdout.strip()
rp = os.path.join(os.path.realpath(os.path.join(repo, cd)), 'claude-preflight.tests', n, 'result.json')
data = json.load(open(os.path.join(gd, 'claude-preflight.json'))); e = data['branches']['feat/ru']['commit']
r = json.load(open(rp))
kp = os.path.join(os.path.dirname(rp), 'classification.json'); k = json.load(open(kp)); k0 = json.dumps(k, sort_keys=True)
exec(expr)
if json.dumps(k, sort_keys=True) != k0:
    # R 의 분류 입력을 바꾼다 — 결과 디렉터리 사본·result.classificationSha256·영수증 classification 을 함께 맞춘다(결속은 그대로)
    kb = json.dumps(k, ensure_ascii=False, indent=2).encode('utf-8') + b'\n'
    open(kp, 'wb').write(kb); r['classificationSha256'] = hashlib.sha256(kb).hexdigest()
    if e is not None:
        e['classification'] = k
b = json.dumps(r, ensure_ascii=False, sort_keys=True, indent=1).encode('utf-8') + b'\n'
open(rp, 'wb').write(b)
if e is not None and 'testsEvidence' in (e.get('procedure') or {}):
    e['procedure']['testsEvidence']['resultSha256'] = hashlib.sha256(b).hexdigest()
if e is None:
    data['branches']['feat/ru'].pop('commit')
json.dump(data, open(os.path.join(gd, 'claude-preflight.json'), 'w'), ensure_ascii=False, indent=2)
PY
  _pytb $LINENO; }
trsave(){ local gd cd; gd=$(git -C "$TR/r" rev-parse --absolute-git-dir); cd=$(_twcd "$TR/r")
  cp "$gd/claude-preflight.json" "$TR/receipt.bak"; cp "$cd/claude-preflight.tests/$(cat "$TR/cnonce")/result.json" "$TR/result.bak"
  cp "$cd/claude-preflight.tests/$(cat "$TR/cnonce")/classification.json" "$TR/cls.bak"; }
trrestore(){ local gd cd; gd=$(git -C "$TR/r" rev-parse --absolute-git-dir); cd=$(_twcd "$TR/r")
  cp "$TR/receipt.bak" "$gd/claude-preflight.json"; cp "$TR/result.bak" "$cd/claude-preflight.tests/$(cat "$TR/cnonce")/result.json"
  cp "$TR/cls.bak" "$cd/claude-preflight.tests/$(cat "$TR/cnonce")/classification.json"; }
trreason(){ _twq "$TR/pr.json" 'd["action"], (d.get("testsReuse") or {}).get("used"), (d.get("testsReuse") or {}).get("reason")'; }

# ── RU1 끝-대-끝 — 커밋 게이트가 결정론 실행 PASS(실패 0)로 기록된 뒤 같은 트리의 PR prepare 는 run-tests 없이 workflow 를 낸다.
#  args.tests 는 커밋 게이트 실행(nonce·resultSha256)을 가리키고 reusedFrom 을 단다. 커밋 게이트 prepare 는 not-pr 로 재사용하지 않는다.
trrepo "$TR/r"
_ru1c=$(trcommit "$TR/r" "$TR/c1")
_ru1cr=$(_twq "$TR/cprep.json" 'd["action"], d["testsReuse"]["used"], d["testsReuse"]["reason"]' | tr -d "'")
trsave
_ru1rc=$(trpr "$TR/r")
CN=$(cat "$TR/cnonce")
_ru1=$(python3 - "$TR/pr.json" "$TEVW" "$TR/r" "$CN" <<'PY' 2>"$T/py.err"
import hashlib, json, os, subprocess, sys
p = json.load(open(sys.argv[1]))
c = json.loads(subprocess.run(['python3', sys.argv[2], 'cmds', sys.argv[3], sys.argv[4]], capture_output=True, text=True).stdout)
rsha = hashlib.sha256(open(os.path.join(c['resultDir'], 'result.json'), 'rb').read()).hexdigest()
t = (p.get('args') or {}).get('tests') or {}
print(p['action'], p.get('testsReuse'), t.get('nonce') == sys.argv[4], t.get('resultSha256') == rsha, (t.get('reusedFrom') or {}).get('nonce') == sys.argv[4],
      (t.get('reusedFrom') or {}).get('mode'), 'startCmd' in p)
PY
)
[ "$_ru1c" = "('recorded', None, None)" ] && [ "$_ru1cr" = "run-tests False not-pr" ] && [ "$_ru1rc" = 0 ] \
  && [ "$_ru1" = "workflow {'used': True, 'fromNonce': '$CN'} True True True commit False" ] \
  && ok "RU1: 커밋 게이트(결정론 PASS·실패 0) 기록 뒤 같은 트리의 PR prepare 는 run-tests 없이 workflow — args.tests 가 그 실행(nonce·resultSha256)과 reusedFrom(commit)을 싣는다 · 커밋 게이트 prepare 는 not-pr" \
  || ng "RU1: 재사용 prepare 가 다르다 (커밋 기록 $_ru1c · 커밋 prepare $_ru1cr · rc=$_ru1rc · $_ru1)$(_diag "$TR/pr.err")$(_diag "$T/py.err")" "recorded · run-tests False not-pr · workflow used True True True True commit False"

# RU1 합성 lane — 에이전트를 부르지 않고 via run-tests-reuse·커밋 게이트 nonce 표시, reason 에 재사용 사실
python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TR/pr.json" "$TR/pargs.json" 2>"$T/py.err"
twjs "$TR/pargs.json"; cp "$TW/js.out" "$TR/pjs.out"
_ru1j=$(_twq "$TR/pjs.out" '"test-runner" in d["calls"], d["lane"]["status"], d["receiptLane"].get("via"), d["receiptLane"].get("nonce") == sys.argv[2], "재사용" in (d["lane"].get("reason") or "")' "$CN")
[ "$_ru1j" = "False PASS run-tests-reuse True True" ] \
  && ok "RU1: 합성 lane — test-runner 에이전트 미호출 · receiptLanes 에 via run-tests-reuse·커밋 게이트 nonce · reason 에 재사용 사실" \
  || ng "RU1: 재사용 합성 lane 이 다르다 ($_ru1j)$(_diag "$TW/js.err")" "False PASS run-tests-reuse True True"
# 데이터 스크립트의 forRunNonce 가 이 분류의 것이 아니면(다른 라운드의 재사용 출력) 합성하지 않고 ERROR
python3 - "$TR/pargs.json" "$TR" <<'PY' 2>"$T/py.err"
import hashlib, json, re, sys
a = json.load(open(sys.argv[1])); t = a['tests']
pl = json.loads(json.loads(re.search(r'^return (".*");$', open(t['script']).read(), re.M).group(1)))
pl['forRunNonce'] = 'eeeeeeeeeeee'; txt = json.dumps(pl, ensure_ascii=False)
open(f'{sys.argv[2]}/fr.wf.js', 'w').write(f'return {json.dumps(txt)};\n')
t.update(script=f'{sys.argv[2]}/fr.wf.js', sha256=hashlib.sha256(txt.encode()).hexdigest()); json.dump(a, open(f'{sys.argv[2]}/fr.json', 'w'))
PY
twjs "$TR/fr.json"
_ru1f=$(_twq "$TW/js.out" '"test-runner" in d["calls"], d["lane"]["status"], d["receiptLane"].get("via")')
[ "$_ru1f" = "False ERROR None" ] \
  && ok "RU1: 재사용 데이터의 forRunNonce 가 이 분류의 runNonce 가 아니면 합성하지 않는다 (그 lane 만 ERROR · 표시 없음)" \
  || ng "RU1: 다른 분류의 재사용 출력을 받았다 ($_ru1f)$(_diag "$TW/js.err")" "False ERROR None"

# RU1 기록 — 전사 없이 재사용 증거로 기록되고, 영수증 procedure.testsEvidence 가 via run-tests-reuse·reusedFrom 이다
_ru1l=$(_twq "$TR/pjs.out" 'json.dumps(d["receiptLanes"])')
_ru1r=$(trrec "$TR/r" "$_ru1l")
_ru1e=$(_twq "$(git -C "$TR/r" rev-parse --absolute-git-dir)/claude-preflight.json" 'd["branches"]["feat/ru"]["pr"]["procedure"]["testsEvidence"]["via"], d["branches"]["feat/ru"]["pr"]["procedure"]["testsEvidence"]["reusedFrom"]["nonce"] == sys.argv[2]' "$CN")
_ru1g=$(python3 -c 'import json,sys; e=[json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]; print(e.get("testsVia"), e.get("testsReusedFrom")==sys.argv[2])' "$TR/rec.jsonl" "$CN" 2>"$T/py.err")
[ "$_ru1r" = "('recorded', None, None)" ] && [ "$_ru1e" = "run-tests-reuse True" ] && [ "$_ru1g" = "run-tests-reuse True" ] \
  && ok "RU1: 재사용 lane 은 전사 없이 기록된다 — 영수증 testsEvidence via run-tests-reuse·reusedFrom 커밋 게이트 nonce · 관측 로그 testsVia" \
  || ng "RU1: 재사용 기록이 다르다 ($_ru1r · $_ru1e · $_ru1g · $(tail -3 "$TR/rec.out" | tr '\n' ' '))$(_diag "$T/py.err")" "('recorded', None, None) · run-tests-reuse True · run-tests-reuse True"
trrestore

# ── RU2 재사용하지 않는 조건 — 하나라도 거짓이면 지금처럼 run-tests 를 내고 testsReuse.reason 에 사유를 단다.
#  기록된 R 을 흉내 내려고 result.json 을 바꿀 때는 영수증의 resultSha256 도 같이 맞춘다(그래야 그 조건 하나만 거짓이다).
_ru2=""
trcase(){ local want="$1" expr="$2"; shift 2; trrestore; [ -n "$expr" ] && trmut "$expr"; trpr "$TR/r" "$@" >/dev/null
  local got; got=$(trreason); [ "$got" = "run-tests False $want" ] || _ru2="$_ru2 [${want}≠$got]"; }
trcase result-not-clean "r['findings'] = [{'rule': 'preexisting-failure', 'file': 'a', 'symbol': '', 'blocking': False, 'summary': 's', 'logs': []}]"
trcase result-not-clean "r['suites'][0]['baseline'] = {'exit': 1, 'counts': {'pass': 0, 'fail': 1}}"
trcase engine-differs "r['engine'] = dict(r['engine'], codeSha256='0' * 64)"
trcase engine-differs "r.pop('engine')"
trcase suites-missing "r['suites'] = []"
trcase no-receipt "e = None"
trcase receipt-not-run-tests "e['lanes']['test-runner'] = {'status': 'PASS'}"
trcase receipt-not-run-tests "e['lanes']['test-runner']['waived'] = True"
trcase classification-unbound "e['classification']['contentDigest'] = 'x'"
trcase inputs-differ "k['laneMeta']['test-runner']['eslintConfig'] = not k['laneMeta']['test-runner'].get('eslintConfig')"
trcase inputs-differ "k['laneMeta']['test-runner']['testCommand'] = 'echo other'"
trcase mutation "k['snapshot']['mutation'] = True"
trcase disabled "" PF_TESTS_REUSE=0
trrestore
# result.json 만 바뀌고 영수증은 그대로 — 기록 뒤 결과가 바뀌었다
_cd2=$(_twcd "$TR/r"); printf ' ' >> "$_cd2/claude-preflight.tests/$CN/result.json"; trpr "$TR/r" >/dev/null
[ "$(trreason)" = "run-tests False result-sha-differs" ] || _ru2="$_ru2 [result-sha-differs≠$(trreason)]"
trrestore
# 트리가 다르다 — 커밋 하나를 더 쌓는다(그 커밋은 게이트를 거치지 않았다)
cp -R "$TR/r" "$TR/rt"; cp -R "$TR/r.git" "$TR/rt.git" 2>/dev/null; git -C "$TR/rt" remote set-url origin "$TR/rt.git"
echo 'echo w' > "$TR/rt/skills/preflight/w.sh"; git -C "$TR/rt" add -A; git -C "$TR/rt" "$G" -qm c2
trpr "$TR/rt" >/dev/null; [ "$(trreason)" = "run-tests False tree-differs" ] || _ru2="$_ru2 [tree-differs≠$(trreason)]"
# 24시간 정리로 지워졌다 — prepare 시작의 결과 정리(PF_TESTS_MAX_AGE)가 R 을 거둔 뒤 분류한다
cp -R "$TR/r" "$TR/ra"; cp -R "$TR/r.git" "$TR/ra.git" 2>/dev/null; git -C "$TR/ra" remote set-url origin "$TR/ra.git"
_cda=$(_twcd "$TR/ra")
trpr "$TR/ra" PF_TESTS_MAX_AGE=0 >/dev/null; [ "$(trreason)" = "run-tests False reaped" ] && [ ! -e "$_cda/claude-preflight.tests/$CN" ] || _ru2="$_ru2 [reaped≠$(trreason)]"
[ -z "$_ru2" ] \
  && ok "RU2: 재사용 안 함 — R 에 참고 지적·기준선 실패(result-not-clean) · 엔진 코드 다름·표시 없음(engine-differs) · suite 추가(suites-missing) · 커밋 게이트 기록 없음(no-receipt) · 결정론 PASS 로 기록되지 않음·waived(receipt-not-run-tests) · 분류 사본 결속 깨짐 · R 의 run-tests 입력 다름(inputs-differ: eslintConfig·testCommand) · 변이 걸린 R(mutation) · PF_TESTS_REUSE=0(disabled) · result.json 변조(result-sha-differs) · 트리 다름 · 정리됨(reaped) — 전부 run-tests 와 사유" \
  || ng "RU2: 재사용 조건 판정이 다르다:$_ru2$(_diag "$TR/pr.err")$(_diag "$T/py.err")" "각 사례 run-tests False <사유>"

# ── RU3 기록 단계 재계산 — 재사용 표시(via run-tests-reuse)를 단 lanes 는 기록이 reuse_check 를 다시 돌린다. 표시를 지어 붙이거나
#  prepare 뒤 조건이 깨지면 tests-reuse-invalid(detail = 그 조건). args·lanes 의 주장을 믿지 않는다.
# lanes — RU1 의 receiptLanes 에서 test-runner 만 바꾼다(다른 필수 lane 은 그대로 둔다)
trlanes(){ python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d["test-runner"]={"status":"PASS","via":"run-tests-reuse","nonce":sys.argv[2]}; print(json.dumps(d))' "$_ru1l" "$1" 2>"$T/py.err"; }
_ru3l=$(trlanes "$CN")
_ru3=""
trrcase(){ local want="$1" expr="$2" lanes="$3"; shift 3; trrestore; trpr "$TR/r" >/dev/null; [ -n "$expr" ] && trmut "$expr"
  local got; got=$(trrec "$TR/r" "$lanes" "$@"); [ "$got" = "$want" ] || _ru3="$_ru3 [${want}≠$got]"; }
trrcase "('recorded', None, None)" "" "$_ru3l"
# result.json 을 고치고 영수증은 그대로 — 결과 sha 불일치
trrestore; trpr "$TR/r" >/dev/null; printf ' ' >> "$_cd2/claude-preflight.tests/$CN/result.json"
_g=$(trrec "$TR/r" "$_ru3l"); [ "$_g" = "('refused', 'tests-reuse-invalid', 'result-sha-differs')" ] || _ru3="$_ru3 [변조≠$_g]"
trrcase "('refused', 'tests-reuse-invalid', 'no-receipt')" "e = None" "$_ru3l"
trrcase "('refused', 'tests-reuse-invalid', 'result-not-clean')" "r['findings'] = [{'rule': 'preexisting-failure', 'file': 'a', 'symbol': '', 'blocking': False, 'summary': 's', 'logs': []}]" "$_ru3l"
trrcase "('refused', 'tests-reuse-invalid', 'nonce-differs')" "" "$(trlanes ffffffffffff)"
trrcase "('refused', 'tests-reuse-invalid', 'disabled')" "" "$_ru3l" PF_TESTS_REUSE=0
trrestore
[ -z "$_ru3" ] \
  && ok "RU3: 재사용 표시는 기록 단계가 조건을 다시 계산해 받는다 — 정상은 기록 · result.json 변조(result-sha-differs) · 커밋 게이트 기록 없음 · R 에 실패 · nonce 위조 · PF_TESTS_REUSE=0 은 tests-reuse-invalid" \
  || ng "RU3: 재사용 표시의 기록 판정이 다르다:$_ru3$(_diag "$TR/rec.out")$(_diag "$T/py.err")" "recorded · tests-reuse-invalid ×5 (detail = 조건)"
# 재사용이 안 되는 트리에서 표시를 위조해도(커밋 하나 더 쌓은 rt) 기록이 거부한다
_ru3t=$(trrec "$TR/rt" "$_ru3l")
[ "$_ru3t" = "('refused', 'tests-reuse-invalid', 'tree-differs')" ] \
  && ok "RU3: 재사용 조건이 안 맞는 분류(트리 다름)에서 lanes 에 재사용 표시를 지어 붙이면 tests-reuse-invalid(tree-differs)" \
  || ng "RU3: 위조한 재사용 표시가 받아졌다 ($_ru3t · $(tail -3 "$TR/rec.out" | tr '\n' ' '))" "('refused', 'tests-reuse-invalid', 'tree-differs')"

# ── RU4 결과에 엔진 표시 — run-tests 결과의 engine 은 tests-evidence.py engine-code 와 같다(재사용 조건 ⑤의 비교 대상).
_ru4=$(python3 - "$TEVW" "$_cd2/claude-preflight.tests/$CN/result.json" <<'PY' 2>"$T/py.err"
import json, subprocess, sys
e = json.loads(subprocess.run(['python3', sys.argv[1], 'engine-code'], capture_output=True, text=True).stdout)
r = json.load(open(sys.argv[2]))
print(r.get('engine') == e, sorted(e), len(e['codeSha256']))
PY
)
[ "$_ru4" = "True ['codeSha256', 'version'] 64" ] \
  && ok "RU4: run-tests 결과에 엔진 표시(engine = tests-evidence.py engine-code: version·codeSha256)가 실린다" \
  || ng "RU4: 결과의 엔진 표시가 다르다 ($_ru4)$(_diag "$T/py.err")" "True ['codeSha256', 'version'] 64"

# ── RU5 적중 집계 — prepare 가 남긴 tests-reuse 이벤트(분류 runNonce 로 한 번)와 재사용 증거 기록(testsVia)을 lane-cache-measure.py 가 센다.
python3 - "$TR/lcm.jsonl" <<'PY' 2>"$T/py.err"
import json, sys
ev = [{'ts': 1, 'event': 'tests-reuse', 'outcome': 'used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a1'},
      {'ts': 1, 'event': 'tests-reuse', 'outcome': 'used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a1'},
      {'ts': 1, 'event': 'tests-reuse', 'outcome': 'not-used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a2', 'reason': 'tree-differs'},
      {'ts': 1, 'event': 'tests-reuse', 'outcome': 'not-used', 'kind': 'commit', 'repo': '/r', 'runNonce': 'a3', 'reason': 'not-pr'},
      {'ts': 1, 'event': 'record', 'outcome': 'recorded', 'kind': 'pr', 'repo': '/r', 'branch': 'b', 'testsVia': 'run-tests-reuse'},
      {'ts': 1, 'event': 'record', 'outcome': 'recorded', 'kind': 'commit', 'repo': '/r', 'branch': 'b', 'testsVia': 'run-tests'}]
open(sys.argv[1], 'w').write(''.join(json.dumps(e) + '\n' for e in ev))
PY
_ru5=$(python3 "$LCMR" --log "$TR/lcm.jsonl" --json 2>"$T/lcm.err" | python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["testsReuse"], r["recordsTestsReused"], r["recordsTestsVia"])' 2>"$T/py.err")
_ru5t=$(python3 "$LCMR" --log "$TR/lcm.jsonl" 2>"$T/lcm.err" | grep -c 'test-runner 재사용(pr) = used 1/2')
_ru5l=$(python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1])]; t=[e for e in L if e.get("event")=="tests-reuse"]; print(len(t)>0, sorted({e["outcome"] for e in t}), all(e.get("runNonce") for e in t))' "$TR/log.jsonl" 2>"$T/py.err")
[ "$_ru5" = "{'commit': {'used': 0, 'notUsed': {'not-pr': 1}, 'decisions': 1}, 'pr': {'used': 1, 'notUsed': {'tree-differs': 1}, 'decisions': 2}} 1 {'run-tests-reuse': 1, 'run-tests': 1}" ] \
  && [ "$_ru5t" = 1 ] && [ "$_ru5l" = "True ['not-used', 'used'] True" ] \
  && ok "RU5: 적중 집계 — tests-reuse 이벤트를 분류 runNonce 로 한 번씩(kind 별 used·사유별 notUsed) · 재사용 증거 기록 수(testsVia) · 보고 줄 · prepare 가 실제로 그 이벤트를 남긴다" \
  || ng "RU5: 재사용 집계가 다르다 ($_ru5 · $_ru5t · $_ru5l)$(_diag "$T/lcm.err")$(_diag "$T/py.err")" "pr used 1/2 · tree-differs 1 · commit not-pr 1 · 1 · {run-tests-reuse 1, run-tests 1}"

# ── RU6 문서 — 흐름(SKILL.md)·결정(DECISIONS.md)·백로그에 새 계약이 있다
_ru6=""
for _w in testsReuse PF_TESTS_REUSE run-tests-reuse tests-reuse-invalid; do grep -qF -- "$_w" "$HOME/.claude/skills/preflight/SKILL.md" || _ru6="$_ru6 SKILL:$_w"; done
for _w in '커밋 게이트 테스트 결과를 PR 게이트가 재사용' tests-reuse-is-one-function PF_TESTS_REUSE 'lane-cache-measure.py --since 2026-12-01'; do
  grep -qF -- "$_w" "$HOME/.claude/skills/preflight/DECISIONS.md" || _ru6="$_ru6 DEC:$_w"; done
[ -z "$_ru6" ] && ok "RU6: 재사용 흐름·스위치·사유·결정 근거가 SKILL.md·DECISIONS.md 에 있다" \
  || ng "RU6: 문서에 빠진 것이 있다:$_ru6" "SKILL.md·DECISIONS.md"
