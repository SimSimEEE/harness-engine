#!/bin/bash
# meta-test — PR 게이트가 커밋 게이트의 code-reviewer PASS 를 재사용한다: classify.sh laneInputs 사이드카 · 커밋 기록의 리뷰 키(review_stamp) ·
#  prepare 의 판정(tests-evidence.py review_reuse_check) · 합성 lane(via review-reuse) · 기록 단계의 재계산(review-reuse-invalid) ·
#  끄는 스위치(PF_REVIEW_REUSE=0) · 적중 집계.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$R·$G 와 tests-wire.sh 의 twrepo·twprep·twrun·twtx·twjs·_twq·$TW·$PFR·$TEVW 를 쓴다.
# 근거는 DECISIONS.md 2026-12-03 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」.

echo "== 커밋 게이트 리뷰 결과 재사용 (사이드카 · 리뷰 키 · PR prepare · 합성 lane · 기록 재계산 · 스위치 · 집계) =="
RR="$T/rr"; rm -rf "$RR"; mkdir -p "$RR/empty/projects"
LCMV="$HOME/.claude/skills/preflight/lane-cache-measure.py"

# 픽스처: tests-wire 의 shell-tool 레포를 origin 이 있는 PR 브랜치로 만들고 코드 변경 하나를 스테이징한다(--review 면 code-reviewer 가 고른다).
rrrepo(){ local d="$1"; rm -rf "$d" "$d.git"; git init -q --bare -b main "$d.git"
  twrepo "$d"; git -C "$d" "$G" -qm feat0; git -C "$d" remote add origin "$d.git"; git -C "$d" push -q origin main 2>/dev/null
  git -C "$d" remote set-head origin main 2>/dev/null; git -C "$d" checkout -q -b feat/rr
  echo 'echo y' > "$d/skills/preflight/y.sh"; git -C "$d" add -A; }
# 리뷰어 전사 — <wf 디렉터리> <findings JSON> : code-reviewer 에이전트가 도구를 한 번 쓰고 구조화 출력(PASS)을 낸 전사
rrtx(){ python3 - "$1" "$2" <<'PY' 2>"$T/py.err"
import json, os, sys, time
d, fs = sys.argv[1], json.loads(sys.argv[2])
os.makedirs(d, exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.500Z'
rows = [{'type': 'user', 'timestamp': iso(40), 'message': {'role': 'user', 'content': 'lane code-reviewer prompt'}},
        {'type': 'assistant', 'timestamp': iso(39), 'message': {'content': [{'type': 'tool_use', 'id': 'a1', 'name': 'Bash', 'input': {'command': 'git diff --stat'}}]}},
        {'type': 'assistant', 'timestamp': iso(30), 'message': {'content': [{'type': 'tool_use', 'id': 'o1', 'name': 'StructuredOutput',
                                                                             'input': {'lane': 'code-reviewer', 'verdict': 'PASS', 'findings': fs}}]}}]
open(os.path.join(d, 'agent-cr.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in rows) + '\n')
PY
  _pytb $LINENO; }
# 커밋 게이트 기록 — <cfg> <findings JSON> → "(outcome, reason, detail)". 커밋 게이트의 prepare(--review)·run-tests·합성 lane 은 rrcommit 이 한 번 돌린다.
rrrecc(){ local cfg="$1" fs="$2" l
  twtx "$cfg/projects/p1/s1.jsonl"; rrtx "$cfg/projects/p1/s1/subagents/workflows/wf_1" "$fs"
  l=$(_twq "$RR/cjs.out" 'json.dumps(d["receiptLanes"])')
  twrec "$cfg" "$RR/r" "$l" "$cfg/projects/p1/s1/subagents/workflows/wf_1"; }
# PR prepare — <repo> [env…] → $RR/pr.json · rc. 관측 로그는 $RR/log.jsonl
rrpr(){ local d="$1"; shift; env "$@" PF_LOG="$RR/log.jsonl" TMPDIR="$TW/tmp" VAULT_EXEMPT="rr/$(basename "$d").git" \
  bash "$PFR" prepare "$d" pr > "$RR/pr.json" 2>"$RR/pr.err"; echo $?; }
rrreason(){ _twq "$RR/pr.json" '(d.get("reviewReuse") or {}).get("used"), (d.get("reviewReuse") or {}).get("reason"), "reviewReuse" in (d.get("args") or {})'; }
# PR 기록 — <repo> <lanes JSON> [전사 디렉터리] [env…] → "(outcome, reason, detail)"
rrrec(){ local d="$1" l="$2" tx="${3:-}"; shift 3 2>/dev/null || shift $#; rm -f "$RR/rec.jsonl"
  env "$@" CLAUDE_CONFIG_DIR="$RR/empty" PF_LOG="$RR/rec.jsonl" "$R" record pr "$d" "$l" "" "$tx" > "$RR/rec.out" 2>&1
  python3 -c 'import json,sys,os
L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()] if os.path.exists(sys.argv[1]) else []
r=[e for e in L if e.get("event")=="record"]
print((r[-1].get("outcome"), r[-1].get("reason"), r[-1].get("detail") if isinstance(r[-1].get("detail"), str) else None) if r else ("none", None, None))' "$RR/rec.jsonl" 2>"$T/py.err"; _pytb $LINENO; }
# 영수증의 커밋 기록을 고쳐 쓴다 — <python 식(e = branches.feat/rr.commit, None 이면 지운다)>
rrmut(){ python3 - "$RR/r" "$1" <<'PY' 2>"$T/py.err"
import json, os, subprocess, sys
repo, expr = sys.argv[1:3]
gd = subprocess.run(['git', '-C', repo, 'rev-parse', '--absolute-git-dir'], capture_output=True, text=True).stdout.strip()
data = json.load(open(os.path.join(gd, 'claude-preflight.json'))); e = data['branches']['feat/rr']['commit']
exec(expr)
if e is None:
    data['branches']['feat/rr'].pop('commit')
json.dump(data, open(os.path.join(gd, 'claude-preflight.json'), 'w'), ensure_ascii=False, indent=2)
PY
  _pytb $LINENO; }
rrgd(){ git -C "$1" rev-parse --absolute-git-dir; }
rrsave(){ cp "$(rrgd "$RR/r")/claude-preflight.json" "$RR/receipt.bak"; cp "$(rrgd "$RR/r")/claude-preflight.lane-inputs.json" "$RR/li.bak"; }
rrrestore(){ cp "$RR/receipt.bak" "$(rrgd "$RR/r")/claude-preflight.json"; cp "$RR/li.bak" "$(rrgd "$RR/r")/claude-preflight.lane-inputs.json"; }

# ── RR0 사이드카 — 분류는 laneInputs 를 gitdir 사이드카에 이 분류의 runNonce·classificationId 와 함께 쓴다. 값은 round 이벤트의 laneInputs 와 같다
#  (키를 다시 계산하지 않는다 — 같은 함수의 값). 분류 artifact·stdout 에는 여전히 없다(CONTRACT: lane-inputs-log-only).
rrrepo "$RR/r"
PF_LOG="$RR/cls.jsonl" "$CL" "$RR/r" "$G" --review > "$RR/c0.json" 2>"$RR/c0.err"
_rr0=$(python3 - "$(rrgd "$RR/r")" "$RR/cls.jsonl" "$RR/c0.json" <<'PY' 2>"$T/py.err"
import json, os, sys
gd, log, out = sys.argv[1:4]
li = json.load(open(os.path.join(gd, 'claude-preflight.lane-inputs.json')))
c = json.load(open(os.path.join(gd, 'claude-preflight.classify.json')))
r = [json.loads(l) for l in open(log) if '"round"' in l][-1]
print(li['runNonce'] == c['runNonce'], li['classificationId'] == c['classificationId'], li['laneInputs'] == r['laneInputs'],
      sorted(li['laneInputs']['code-reviewer']), 'laneInputs' in c, 'laneInputs' in open(out).read())
PY
)
[ "$_rr0" = "True True True ['basis', 'd', 't'] False False" ] \
  && ok "RR0: 분류가 laneInputs 를 gitdir 사이드카에 그 분류의 runNonce·classificationId 와 함께 쓴다 — 값은 round 이벤트와 같고, 분류 artifact·stdout 에는 없다" \
  || ng "RR0: laneInputs 사이드카가 다르다 ($_rr0)$(_diag "$RR/c0.err")$(_diag "$T/py.err")" "True True True ['basis', 'd', 't'] False False"

# ── RR1 커밋 게이트 기록의 리뷰 키 — 전사로 검증한 code-reviewer PASS 에 procedure.reviewReuse {nonce, findings, blocking, key{d, engine, inputs}} 를 남긴다.
#  지적 수는 전사의 구조화 출력에서 센다(참고 1건이면 findings 1). 키의 d 는 사이드카의 code-reviewer d 다.
twprep "$RR/r" --review >/dev/null; cp "$TW/prep.json" "$RR/cprep.json"; twrun
_rr1cr=$(_twq "$RR/cprep.json" 'd["action"], d["reviewReuse"]["used"], d["reviewReuse"]["reason"]' | tr -d "'")
python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$TW/after.json" "$RR/cargs.json" 2>"$T/py.err"
twjs "$RR/cargs.json"; cp "$TW/js.out" "$RR/cjs.out"
_rr1n=$(rrrecc "$RR/c1" '[{"rule":"convention","blocking":false,"summary":"참고 하나","file":"skills/preflight/y.sh"}]')
_rr1ns=$(_twq "$(rrgd "$RR/r")/claude-preflight.json" 'json.dumps({k: v for k, v in d["branches"]["feat/rr"]["commit"]["procedure"]["reviewReuse"].items() if k != "key"}, sort_keys=True)')
_rr1r=$(rrrecc "$RR/c2" '[]')
CRN=$(_twq "$(rrgd "$RR/r")/claude-preflight.classify.json" 'd["runNonce"]')
_rr1s=$(python3 - "$(rrgd "$RR/r")" "$CRN" <<'PY' 2>"$T/py.err"
import json, os, sys
gd, n = sys.argv[1:3]
st = json.load(open(os.path.join(gd, 'claude-preflight.json')))['branches']['feat/rr']['commit']['procedure']['reviewReuse']
li = json.load(open(os.path.join(gd, 'claude-preflight.lane-inputs.json')))['laneInputs']['code-reviewer']
k = st['key']
print(st['nonce'] == n, st['findings'], st['blocking'], k['d'] == li['d'], sorted(k['engine']), sorted(k['inputs']), 'diffRange' in k['inputs']['laneMeta'])
PY
)
git -C "$RR/r" "$G" -qm c1
[ "$_rr1cr" = "run-tests False not-pr" ] && [ "$_rr1n" = "('recorded', None, None)" ] && [ "$_rr1r" = "('recorded', None, None)" ] \
  && [ "$_rr1ns" = "{\"blocking\": 0, \"findings\": 1, \"nonce\": \"$CRN\"}" ] \
  && [ "$_rr1s" = "True 0 0 True ['codeSha256', 'version'] ['docs', 'laneMeta', 'repo'] False" ] \
  && ok "RR1: 커밋 게이트 기록이 전사로 검증한 code-reviewer PASS 에 리뷰 키를 남긴다 — 지적 수는 전사 출력에서(참고 1 → findings 1, 다시 기록하면 0) · key.d = 사이드카 d · engine·inputs · 커밋 prepare 는 not-pr" \
  || ng "RR1: 커밋 기록의 리뷰 키가 다르다 (prepare $_rr1cr · 참고 기록 $_rr1n $_rr1ns · 기록 $_rr1r · $_rr1s · $(tail -3 "$TW/rec.out" | tr '\n' ' '))$(_diag "$T/py.err")" \
          "run-tests False not-pr · recorded ×2 · findings 1 → 0 · True 0 0 True [...] [...] False"
rrsave

# ── RR2 끝-대-끝 — 같은 리뷰 입력의 PR prepare 는 args.reviewReuse(커밋 게이트 분류 runNonce)를 싣고, 워크플로는 리뷰어를 부르지 않고
#  via review-reuse 로 합성하고, 기록은 전사 없이 재사용 증거로 받는다(영수증 procedure.reviewEvidence · 관측 로그 reviewVia).
_rr2rc=$(rrpr "$RR/r")
_rr2=$(_twq "$RR/pr.json" 'd["action"], d.get("reviewReuse"), d["args"]["reviewReuse"]["nonce"] == sys.argv[2], d["args"]["reviewReuse"]["forRunNonce"] == json.load(open(sys.argv[3]))["runNonce"], d["args"]["reviewReuse"]["receipt"]["kind"]' "$CRN" "$(rrgd "$RR/r")/claude-preflight.classify.json")
python3 -c 'import json,sys; json.dump(json.load(open(sys.argv[1]))["args"], open(sys.argv[2],"w"))' "$RR/pr.json" "$RR/pargs.json" 2>"$T/py.err"
twjs "$RR/pargs.json"; cp "$TW/js.out" "$RR/pjs.out"
_rr2j=$(_twq "$RR/pjs.out" '"code-reviewer" in d["calls"], d["receiptLanes"]["code-reviewer"]["status"], d["receiptLanes"]["code-reviewer"].get("via"), d["receiptLanes"]["code-reviewer"].get("nonce") == sys.argv[2], "재사용" in (d["receiptLanes"]["code-reviewer"].get("reason") or "")' "$CRN")
_rr2l=$(_twq "$RR/pjs.out" 'json.dumps(d["receiptLanes"])')
_rr2r=$(rrrec "$RR/r" "$_rr2l" "")
_rr2e=$(_twq "$(rrgd "$RR/r")/claude-preflight.json" 'd["branches"]["feat/rr"]["pr"]["procedure"]["reviewEvidence"]["via"], d["branches"]["feat/rr"]["pr"]["procedure"]["reviewEvidence"]["reusedFrom"]["nonce"] == sys.argv[2]' "$CRN")
_rr2g=$(python3 -c 'import json,sys; e=[json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]; print(e.get("reviewVia"), e.get("reviewReusedFrom")==sys.argv[2])' "$RR/rec.jsonl" "$CRN" 2>"$T/py.err")
[ "$_rr2rc" = 0 ] && [ "$_rr2" = "workflow {'used': True, 'fromNonce': '$CRN'} True True commit" ] \
  && ok "RR2: 커밋 게이트 리뷰 PASS(지적 0)와 리뷰 입력이 같은 PR prepare 는 args.reviewReuse(그 분류 runNonce·이 분류 forRunNonce·receipt)를 싣는다" \
  || ng "RR2: 리뷰 재사용 prepare 가 다르다 (rc=$_rr2rc · $_rr2)$(_diag "$RR/pr.err")$(_diag "$T/py.err")" "workflow used True True True commit"
[ "$_rr2j" = "False PASS review-reuse True True" ] \
  && ok "RR2: 합성 lane — code-reviewer 에이전트 호출 0 · receiptLanes 에 via review-reuse·커밋 게이트 runNonce · reason 에 재사용 사실" \
  || ng "RR2: 리뷰 재사용 합성 lane 이 다르다 ($_rr2j)$(_diag "$TW/js.err")" "False PASS review-reuse True True"
[ "$_rr2r" = "('recorded', None, None)" ] && [ "$_rr2e" = "review-reuse True" ] && [ "$_rr2g" = "review-reuse True" ] \
  && ok "RR2: 리뷰 재사용 lane 은 전사 없이 기록된다 — 영수증 procedure.reviewEvidence(via review-reuse·reusedFrom) · 관측 로그 reviewVia·reviewReusedFrom" \
  || ng "RR2: 리뷰 재사용 기록이 다르다 ($_rr2r · $_rr2e · $_rr2g · $(tail -3 "$RR/rec.out" | tr '\n' ' '))$(_diag "$T/py.err")" "recorded · review-reuse True · review-reuse True"
# 워크플로 결속 — reviewReuse 의 forRunNonce 가 이 분류의 것이 아니면 합성하지 않고(리뷰어도 부르지 않는다) 그 lane 만 ERROR
python3 -c 'import json,sys; a=json.load(open(sys.argv[1])); a["reviewReuse"]["forRunNonce"]="eeeeeeeeeeee"; json.dump(a, open(sys.argv[2],"w"))' "$RR/pargs.json" "$RR/fr.json" 2>"$T/py.err"
twjs "$RR/fr.json"
_rr2f=$(_twq "$TW/js.out" '"code-reviewer" in d["calls"], d["receiptLanes"]["code-reviewer"]["status"], d["receiptLanes"]["code-reviewer"].get("via")')
[ "$_rr2f" = "False ERROR None" ] \
  && ok "RR2: args.reviewReuse 의 forRunNonce 가 이 분류의 runNonce 가 아니면 합성하지 않는다 (그 lane 만 ERROR · 표시 없음 · 리뷰어 미호출)" \
  || ng "RR2: 다른 분류의 리뷰 재사용을 받았다 ($_rr2f)$(_diag "$TW/js.err")" "False ERROR None"
rrrestore

# ── RR3 재사용하지 않는 조건 — 하나라도 거짓이면 args.reviewReuse 가 없고(리뷰어가 돈다) reviewReuse.reason 에 사유를 단다.
_rr3=""
rrcase(){ local want="$1" expr="$2"; shift 2; rrrestore; [ -n "$expr" ] && rrmut "$expr"; rrpr "$RR/r" "$@" >/dev/null
  local got; got=$(rrreason); [ "$got" = "False $want False" ] || _rr3="$_rr3 [${want}≠$got]"; }
rrcase disabled "" PF_REVIEW_REUSE=0
rrcase no-receipt "e = None"
rrcase waived "e['lanes']['code-reviewer'] = {'status': 'PASS', 'waived': True, 'originalStatus': 'WARNING', 'reason': 'ok'}"
rrcase receipt-not-pass "e['lanes']['code-reviewer'] = {'status': 'FAIL'}"
rrcase receipt-not-pass "e['lanes']['code-reviewer'] = {'status': 'SKIPPED', 'reason': 'x'}"
rrcase receipt-unverified "e['via'] = 'fast-path'"
rrcase receipt-unverified "e['procedure']['evidenceSource'] = None"
rrcase receipt-unverified "e['procedure']['evidence']['code-reviewer']['calls'] = 0"
rrcase receipt-unverified "e['procedure'].pop('reviewReuse')"
rrcase receipt-unverified "e['procedure']['reviewReuse']['nonce'] = 'ffffffffffff'"
rrcase receipt-unverified "e['procedure']['reviewReuse'] = {'nonce': e['classification']['runNonce'], 'findings': 0, 'blocking': 0, 'unavailable': 'x'}"
rrcase blocking "e['procedure']['reviewReuse']['blocking'] = 1; e['procedure']['reviewReuse']['findings'] = 1"
rrcase has-notes "e['procedure']['reviewReuse']['findings'] = 1"
rrcase inputs-differ "e['procedure']['reviewReuse']['key']['d'] = '0' * 40"
rrcase engine-differs "e['procedure']['reviewReuse']['key']['engine']['codeSha256'] = '0' * 64"
rrcase review-inputs-differ "e['procedure']['reviewReuse']['key']['inputs']['laneMeta']['conventionDoc'] = '/x/other.md'"
rrcase review-inputs-differ "e['procedure']['reviewReuse']['key']['inputs']['docs']['conventionDoc'] = '0' * 64"
rrrestore
# 사이드카가 이 분류의 것이 아니다(다른 분류가 덮었다) — 키를 만들지 못한다
rrpr "$RR/r" >/dev/null; python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["runNonce"]="000000000000"; json.dump(d, open(p,"w"))' "$(rrgd "$RR/r")/claude-preflight.lane-inputs.json"
_rr3li=$(python3 "$TEVW" review-reuse-check "$RR/r" < "$(rrgd "$RR/r")/claude-preflight.classify.json" 2>"$T/py.err" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("reason"))' 2>>"$T/py.err")
[ "$_rr3li" = no-lane-inputs ] || _rr3="$_rr3 [no-lane-inputs≠$_rr3li]"
# 이번 분류의 리뷰 지시 — 계획 how: review 항목(tracer 가 리뷰 보고를 받는다)·PR 범위 기준 미해석. 분류 사본만 바꿔 같은 함수를 부른다
rrpr "$RR/r" >/dev/null
for _c in "plan-review|c['laneMeta']['code-reviewer']['planReview'] = {'planId': 'p', 'items': [{'ref': 'R1/review#1'}]}" \
          "plan-review|c['laneMeta'].setdefault('requirements-tracer', {})['planReview'] = {'items': [{'ref': 'R1/review#1'}]}" \
          "no-base|c['laneMeta']['code-reviewer']['diffRange'] = None" \
          "not-pr|c['mode'] = 'commit'"; do
  _w="${_c%%|*}"; _g=$(python3 - "$(rrgd "$RR/r")/claude-preflight.classify.json" "${_c#*|}" "$TEVW" "$RR/r" <<'PY' 2>"$T/py.err"
import json, subprocess, sys
c = json.load(open(sys.argv[1])); exec(sys.argv[2])
print(json.loads(subprocess.run(['python3', sys.argv[3], 'review-reuse-check', sys.argv[4]], input=json.dumps(c), capture_output=True, text=True).stdout).get('reason'))
PY
)
  [ "$_g" = "$_w" ] || _rr3="$_rr3 [${_w}≠$_g]"
done
# 리뷰 지시 입력의 관례 문서는 경로가 같아도 내용이 바뀌면 다르다 · diffRange·forcedBy 는 지시 입력이 아니다(모드가 정하는 값)
printf 'rule a\n' > "$RR/conv.md"
_g=$(python3 - "$TEVW" "$RR/conv.md" <<'PY' 2>"$T/py.err"
import importlib.util, sys
sp = importlib.util.spec_from_file_location('tev', sys.argv[1]); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
c = {'repo': '/r', 'laneMeta': {'code-reviewer': {'conventionDoc': sys.argv[2], 'diffRange': 'abc', 'forcedBy': 'x'}}}
a = m.review_inputs(c)
c2 = {'repo': '/r', 'laneMeta': {'code-reviewer': {'conventionDoc': sys.argv[2]}}}
same = m.review_inputs(c2) == a
open(sys.argv[2], 'w').write('rule b\n')
print(same, sorted(a['laneMeta']), m.review_inputs(c) != a)
PY
)
[ "$_g" = "True ['conventionDoc'] True" ] || _rr3="$_rr3 [관례 문서 내용·모드 키≠$_g]"
# 리뷰 입력 d 가 다르다 — 커밋 하나를 더 쌓는다(그 커밋은 게이트를 거치지 않았다). PR 범위 diff 가 커밋 게이트가 본 diff 와 다르다.
rrrestore; cp -R "$RR/r" "$RR/rt"; cp -R "$RR/r.git" "$RR/rt.git" 2>/dev/null; git -C "$RR/rt" remote set-url origin "$RR/rt.git"
echo 'echo y2' > "$RR/rt/skills/preflight/y.sh"; git -C "$RR/rt" add -A; git -C "$RR/rt" "$G" -qm c2
rrpr "$RR/rt" >/dev/null; _g=$(rrreason); [ "$_g" = "False inputs-differ False" ] || _rr3="$_rr3 [inputs-differ(커밋 더)≠$_g]"
[ -z "$_rr3" ] \
  && ok "RR3: 리뷰 재사용 안 함 — 스위치 0(disabled) · 커밋 기록 없음 · waived · PASS 아님(FAIL·SKIPPED) · 전사 검증 안 됨(fast-path·전사 없음·calls 0·리뷰 키 없음·다른 분류·키 실패) · blocking 지적 · 참고 지적(has-notes) · d 다름(키·커밋 더 쌓음) · 리뷰 엔진 코드 다름 · 리뷰 지시 다름(laneMeta·관례 문서 내용) · 사이드카 없음 · 계획 how: review · 기준 미해석 · 커밋 모드 — 전부 args 없이 사유" \
  || ng "RR3: 리뷰 재사용 조건 판정이 다르다:$_rr3$(_diag "$RR/pr.err")$(_diag "$T/py.err")" "각 사례 False <사유> False"
rrrestore

# ── RR4 기록 단계 재계산 — via review-reuse 표시는 기록이 review_reuse_check 를 다시 돌려 받는다. 표시를 지어 붙이거나 조건이 깨지면
#  review-reuse-invalid(detail = 그 조건). 전사에 리뷰어 실행이 있으면 그 결과를 재사용으로 바꾼 것이다(agent-ran).
rrlanes(){ python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d["code-reviewer"]={"status":"PASS","via":"review-reuse","nonce":sys.argv[2]}; print(json.dumps(d))' "$_rr2l" "$1" 2>"$T/py.err"; }
_rr4l=$(rrlanes "$CRN")
_rr4=""
rrrcase(){ local want="$1" expr="$2" lanes="$3" tx="${4:-}"; shift 4 2>/dev/null || shift $#; rrrestore; rrpr "$RR/r" >/dev/null; [ -n "$expr" ] && rrmut "$expr"
  local got; got=$(rrrec "$RR/r" "$lanes" "$tx" "$@"); [ "$got" = "$want" ] || _rr4="$_rr4 [${want}≠$got]"; }
rrrcase "('recorded', None, None)" "" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'has-notes')" "e['procedure']['reviewReuse']['findings'] = 2" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'no-receipt')" "e = None" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'nonce-differs')" "" "$(rrlanes ffffffffffff)"
rrrcase "('refused', 'review-reuse-invalid', 'disabled')" "" "$_rr4l" "" PF_REVIEW_REUSE=0
rrrcase "('refused', 'review-reuse-invalid', 'lane-status')" "" "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d["code-reviewer"]["waived"]=True; d["code-reviewer"]["originalStatus"]="WARNING"; d["code-reviewer"]["reason"]="x"; print(json.dumps(d))' "$_rr4l")"
# 전사에 리뷰어 실행이 있다 — 재사용 조건은 맞아도 거부한다
rrtx "$RR/tx/wf_1" '[]'
rrrcase "('refused', 'review-reuse-invalid', 'agent-ran')" "" "$_rr4l" "$RR/tx/wf_1"
rrrestore
[ -z "$_rr4" ] \
  && ok "RR4: 리뷰 재사용 표시는 기록 단계가 조건을 다시 계산해 받는다 — 정상은 기록 · 참고 지적 · 커밋 기록 없음 · nonce 위조 · PF_REVIEW_REUSE=0 · waived 표시 · 전사에 리뷰어 실행(agent-ran) 은 review-reuse-invalid" \
  || ng "RR4: 리뷰 재사용 표시의 기록 판정이 다르다:$_rr4$(_diag "$RR/rec.out")$(_diag "$T/py.err")" "recorded · review-reuse-invalid ×6 (detail = 조건)"
# 재사용이 안 되는 분류(커밋 하나 더 쌓은 rt — d 다름)에서 표시를 지어 붙여도 기록이 거부한다
_rr4t=$(rrrec "$RR/rt" "$_rr4l" "")
[ "$_rr4t" = "('refused', 'review-reuse-invalid', 'inputs-differ')" ] \
  && ok "RR4: 리뷰 입력이 다른 분류(d 다름)에서 lanes 에 via review-reuse 를 지어 붙이면 review-reuse-invalid(inputs-differ)" \
  || ng "RR4: 위조한 리뷰 재사용 표시가 받아졌다 ($_rr4t · $(tail -3 "$RR/rec.out" | tr '\n' ' '))" "('refused', 'review-reuse-invalid', 'inputs-differ')"

# ── RR5 적중 집계 — prepare 가 남긴 review-reuse 이벤트(분류 runNonce 로 한 번)와 리뷰 재사용 기록(reviewVia)을 lane-cache-measure.py 가 센다.
#  tests-reuse 셈은 그대로다(이벤트별로 따로 센다).
python3 - "$RR/lcm.jsonl" <<'PY' 2>"$T/py.err"
import json, sys
ev = [{'ts': 1, 'event': 'review-reuse', 'outcome': 'used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a1'},
      {'ts': 1, 'event': 'review-reuse', 'outcome': 'used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a1'},
      {'ts': 1, 'event': 'review-reuse', 'outcome': 'not-used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a2', 'reason': 'has-notes'},
      {'ts': 1, 'event': 'tests-reuse', 'outcome': 'used', 'kind': 'pr', 'repo': '/r', 'runNonce': 'a1'},
      {'ts': 1, 'event': 'record', 'outcome': 'recorded', 'kind': 'pr', 'repo': '/r', 'branch': 'b', 'reviewVia': 'review-reuse'}]
open(sys.argv[1], 'w').write(''.join(json.dumps(e) + '\n' for e in ev))
PY
_rr5=$(python3 "$LCMV" --log "$RR/lcm.jsonl" --json 2>"$T/lcm.err" | python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["reviewReuse"], r["recordsReviewReused"], r["testsReuse"])' 2>"$T/py.err")
_rr5t=$(python3 "$LCMV" --log "$RR/lcm.jsonl" 2>"$T/lcm.err" | grep -c 'code-reviewer 재사용(pr) = used 1/2')
_rr5l=$(python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1])]; t=[e for e in L if e.get("event")=="review-reuse"]; print(len(t)>0, sorted({e["outcome"] for e in t}), all(e.get("runNonce") for e in t))' "$RR/log.jsonl" 2>"$T/py.err")
[ "$_rr5" = "{'pr': {'used': 1, 'notUsed': {'has-notes': 1}, 'decisions': 2}} 1 {'pr': {'used': 1, 'notUsed': {}, 'decisions': 1}}" ] \
  && [ "$_rr5t" = 1 ] && [ "$_rr5l" = "True ['not-used', 'used'] True" ] \
  && ok "RR5: 적중 집계 — review-reuse 이벤트를 분류 runNonce 로 한 번씩(used·사유별 notUsed) · 리뷰 재사용 기록 수(reviewVia) · tests-reuse 는 따로 · 보고 줄 · prepare 가 실제로 그 이벤트를 남긴다" \
  || ng "RR5: 리뷰 재사용 집계가 다르다 ($_rr5 · $_rr5t · $_rr5l)$(_diag "$T/lcm.err")$(_diag "$T/py.err")" "pr used 1/2 · has-notes 1 · 1 · tests pr used 1"

# ── RR6 문서 — 흐름(SKILL.md)·결정(DECISIONS.md)에 새 계약이 있다
_rr6=""
for _w in reviewReuse PF_REVIEW_REUSE review-reuse review-reuse-invalid has-notes prior-findings; do grep -qF -- "$_w" "$HOME/.claude/skills/preflight/SKILL.md" || _rr6="$_rr6 SKILL:$_w"; done
for _w in '커밋 게이트 리뷰 결과를 PR 게이트가 재사용' review-reuse-is-one-function PF_REVIEW_REUSE '→ 뒤집힘'; do
  grep -qF -- "$_w" "$HOME/.claude/skills/preflight/DECISIONS.md" || _rr6="$_rr6 DEC:$_w"; done
[ -z "$_rr6" ] && ok "RR6: 리뷰 재사용 흐름·스위치·사유·결정 근거(뒤집은 결정 표시)가 SKILL.md·DECISIONS.md 에 있다" \
  || ng "RR6: 문서에 빠진 것이 있다:$_rr6" "SKILL.md·DECISIONS.md"

# ── RR7 관측·직전 라운드 — review-reuse 이벤트와 출력 reviewReuse 는 code-reviewer 를 고른 분류만 남긴다(고르지 않은 커밋 분류는
#  review_reuse_check 가 not-pr 를 먼저 내도 남기지 않는다). 직전 라운드(--prior)에 code-reviewer 지적이 있으면 재사용 조건이 맞아도
#  재사용하지 않는다(prior-findings) — PR 라운드 리뷰어의 지적을 커밋 게이트 PASS 로 덮지 않는다. 다른 lane 지적만 있으면 재사용한다.
rrrepo "$RR/r7"
rm -f "$RR/log7a.jsonl"
PF_LOG="$RR/log7a.jsonl" TMPDIR="$TW/tmp" bash "$PFR" prepare "$RR/r7" commit > "$RR/c7.json" 2>"$RR/c7.err"; _rr7arc=$?
_rr7a=$(_twq "$RR/c7.json" '"code-reviewer" in (d.get("selected") or []), "reviewReuse" in d')
_rr7al=$(python3 -c 'import json,sys,os; p=sys.argv[1]; L=[json.loads(l) for l in open(p) if l.strip()] if os.path.exists(p) else []; print(sum(1 for e in L if e.get("event")=="review-reuse"), sum(1 for e in L if e.get("event")=="round"))' "$RR/log7a.jsonl" 2>"$T/py.err")
[ "$_rr7arc" = 0 ] && [ "$_rr7a" = "False False" ] && [ "${_rr7al% *}" = 0 ] && [ "${_rr7al#* }" -gt 0 ] \
  && ok "RR7: code-reviewer 를 고르지 않은 커밋 분류의 prepare 는 review-reuse 이벤트를 남기지 않고 출력에 reviewReuse 가 없다 (같은 로그에 round 이벤트는 있다)" \
  || ng "RR7: 리뷰어를 고르지 않은 분류가 리뷰 재사용 관측을 남겼다 (rc=$_rr7arc · selected·출력 $_rr7a · review-reuse·round 이벤트 $_rr7al)$(_diag "$RR/c7.err")$(_diag "$T/py.err")" "rc 0 · False False · 0 >0"
rrrestore
printf '["code-reviewer:abc123","test-runner:def456"]\n' > "$RR/prior-cr.json"; printf '["test-runner:def456"]\n' > "$RR/prior-tr.json"
rrprp(){ rm -f "$RR/log7.jsonl"; PF_LOG="$RR/log7.jsonl" TMPDIR="$TW/tmp" VAULT_EXEMPT="rr/r.git" \
  bash "$PFR" prepare "$RR/r" pr --round=2 --prior="$1" > "$RR/pr7.json" 2>"$RR/pr7.err"; echo $?
  _twq "$RR/pr7.json" '(d.get("reviewReuse") or {}).get("used"), (d.get("reviewReuse") or {}).get("reason"), "reviewReuse" in (d.get("args") or {})'
  python3 -c 'import json,sys; print([(e.get("outcome"), e.get("reason")) for e in (json.loads(l) for l in open(sys.argv[1]) if l.strip()) if e.get("event")=="review-reuse"])' "$RR/log7.jsonl" 2>"$T/py.err"; }
_rr7b=$(rrprp "$RR/prior-cr.json" | tr '\n' '|')
rrrestore
_rr7c=$(rrprp "$RR/prior-tr.json" | tr '\n' '|')
rrrestore
[ "$_rr7b" = "0|False prior-findings False|[('not-used', 'prior-findings')]|" ] \
  && ok "RR7: 재사용 조건이 맞아도 직전 라운드(--prior)에 code-reviewer 지적이 있으면 재사용하지 않는다 — args.reviewReuse 없음 · 출력·로그 사유 prior-findings" \
  || ng "RR7: 직전 라운드 리뷰어 지적이 있는데 재사용 판정이 다르다 ($_rr7b)$(_diag "$RR/pr7.err")$(_diag "$T/py.err")" "0|False prior-findings False|[('not-used', 'prior-findings')]|"
[ "$_rr7c" = "0|True None True|[('used', None)]|" ] \
  && ok "RR7: 대조 — 직전 라운드 지적이 다른 lane(test-runner) 것뿐이면 그대로 재사용한다 (args.reviewReuse · 로그 used)" \
  || ng "RR7: 다른 lane 지적만 있는 직전 라운드에서 재사용하지 않았다 ($_rr7c)$(_diag "$RR/pr7.err")$(_diag "$T/py.err")" "0|True None True|[('used', None)]|"
