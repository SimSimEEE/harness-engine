#!/bin/bash
# meta-test — PR 게이트가 커밋 게이트의 code-reviewer PASS 를 재사용한다: classify.sh laneInputs 사이드카 · 커밋 기록의 리뷰 키(review_stamp) ·
#  prepare 의 판정(tests-evidence.py review_reuse_check) · 합성 lane(via review-reuse) · 기록 단계의 재계산(review-reuse-invalid) ·
#  끄는 스위치(PF_REVIEW_REUSE=0) · 적중 집계 · 라운드 원장(커밋 게이트 리뷰 뒤 PR 라운드 — later-review-round · no-round-ledger).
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
# 라운드 원장(claude-preflight.review-rounds.jsonl)도 같이 되돌린다 — 앞 사례의 PR 라운드(재사용 안 함 = reused 표시 없음)가 뒤 사례에서
#  "커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 라운드"(later-review-round)로 세어지지 않게.
rrsave(){ cp "$(rrgd "$RR/r")/claude-preflight.json" "$RR/receipt.bak"; cp "$(rrgd "$RR/r")/claude-preflight.lane-inputs.json" "$RR/li.bak"
  cp "$(rrgd "$RR/r")/claude-preflight.review-rounds.jsonl" "$RR/rounds.bak"; }
rrrestore(){ cp "$RR/receipt.bak" "$(rrgd "$RR/r")/claude-preflight.json"; cp "$RR/li.bak" "$(rrgd "$RR/r")/claude-preflight.lane-inputs.json"
  cp "$RR/rounds.bak" "$(rrgd "$RR/r")/claude-preflight.review-rounds.jsonl"; }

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
# 라운드 원장 — 이번 분류(classify.json runNonce)의 reused 표시 줄 수. 표시는 기록 단계가 검증된 재사용 기록 뒤에만 쓴다(CONTRACT: review-mark-after-record)
RRL="$(rrgd "$RR/r")/claude-preflight.review-rounds.jsonl"
rrmark(){ python3 -c 'import json,os,sys; p,c=sys.argv[1:3]; n=json.load(open(c))["runNonce"]; L=[json.loads(l) for l in open(p) if l.strip()] if os.path.exists(p) else []
print(sum(1 for e in L if e.get("runNonce")==n and e.get("reused") is True))' "$RRL" "$(rrgd "$RR/r")/claude-preflight.classify.json" 2>"$T/py.err"; }
rrlanes(){ python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d["code-reviewer"]={"status":"PASS","via":"review-reuse","nonce":sys.argv[2]}; print(json.dumps(d))' "$_rr2l" "$1" 2>"$T/py.err"; }
_rr4l=$(rrlanes "$CRN")
_rr4=""
rrrcase(){ local want="$1" expr="$2" lanes="$3" tx="${4:-}"; shift 4 2>/dev/null || shift $#; rrrestore; rrpr "$RR/r" >/dev/null; [ -n "$expr" ] && rrmut "$expr"
  local got; got="$(rrrec "$RR/r" "$lanes" "$tx" "$@") $(rrmark)"; [ "$got" = "$want" ] || _rr4="$_rr4 [${want}≠$got]"; }
rrrcase "('recorded', None, None) 1" "" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'has-notes') 0" "e['procedure']['reviewReuse']['findings'] = 2" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'no-receipt') 0" "e = None" "$_rr4l"
rrrcase "('refused', 'review-reuse-invalid', 'nonce-differs') 0" "" "$(rrlanes ffffffffffff)"
rrrcase "('refused', 'review-reuse-invalid', 'disabled') 0" "" "$_rr4l" "" PF_REVIEW_REUSE=0
rrrcase "('refused', 'review-reuse-invalid', 'lane-status') 0" "" "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d["code-reviewer"]["waived"]=True; d["code-reviewer"]["originalStatus"]="WARNING"; d["code-reviewer"]["reason"]="x"; print(json.dumps(d))' "$_rr4l")"
# 전사에 리뷰어 실행이 있다 — 재사용 조건은 맞아도 거부한다(verify 는 ok 를 냈지만 전사 검사가 거부 — 표시도 없다)
rrtx "$RR/tx/wf_1" '[]'
rrrcase "('refused', 'review-reuse-invalid', 'agent-ran') 0" "" "$_rr4l" "$RR/tx/wf_1"
rrrestore
[ -z "$_rr4" ] \
  && ok "RR4: 리뷰 재사용 표시는 기록 단계가 조건을 다시 계산해 받는다 — 정상은 기록(원장 reused 표시 1줄) · 참고 지적 · 커밋 기록 없음 · nonce 위조 · PF_REVIEW_REUSE=0 · waived 표시 · 전사에 리뷰어 실행(agent-ran) 은 review-reuse-invalid 이고 표시 0줄" \
  || ng "RR4: 리뷰 재사용 표시의 기록 판정·원장 표시가 다르다:$_rr4$(_diag "$RR/rec.out")$(_diag "$T/py.err")" "recorded 1 · review-reuse-invalid ×6 (detail = 조건) 0"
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
for _w in reviewReuse PF_REVIEW_REUSE review-reuse review-reuse-invalid has-notes prior-findings later-review-round no-round-ledger review-rounds.jsonl; do grep -qF -- "$_w" "$HOME/.claude/skills/preflight/SKILL.md" || _rr6="$_rr6 SKILL:$_w"; done
for _w in '커밋 게이트 리뷰 결과를 PR 게이트가 재사용' review-reuse-is-one-function PF_REVIEW_REUSE '→ 뒤집힘' '기록 단계의 직전 라운드 출처' later-review-round review-mark-after-record; do
  grep -qF -- "$_w" "$HOME/.claude/skills/preflight/DECISIONS.md" || _rr6="$_rr6 DEC:$_w"; done
[ -z "$_rr6" ] && ok "RR6: 리뷰 재사용 흐름·스위치·사유(라운드 원장 포함)·결정 근거(뒤집은 결정 표시·직전 라운드 출처)가 SKILL.md·DECISIONS.md 에 있다" \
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

# ── RR8 라운드 원장 — 커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드(원장에 reused 표시 없는 pr 분류 줄)가 있으면 재사용하지 않는다
#  (later-review-round). 기록 단계가 같은 함수를 다시 돌리므로 prepare 를 거치지 않고(classify.sh pr 직접) 표시를 실어 기록해도 거부한다.
#  reused 표시는 prepare 가 아니라 기록 단계가 검증된 재사용 기록 뒤에만 쓴다(CONTRACT: review-mark-after-record).
#  원장이나 커밋 게이트 분류 줄이 없으면 재사용하지 않는다(no-round-ledger). 근거는 DECISIONS.md 2026-12-03 「기록 단계의 직전 라운드 출처」.
rrcls(){ PF_LOG="$RR/cls8.jsonl" "$CL" "$RR/r" pr > "$RR/c8.json" 2>"$RR/c8.err"; echo $?; }
rrrestore
# 대조 — 앞선 PR 라운드가 없으면 classify.sh pr 직접 + 표시 기록은 받는다(현재 라운드는 runNonce 로 빠진다)
_rr8c0=$(rrcls); _rr8r0=$(rrrec "$RR/r" "$_rr4l" "")
rrrestore
# (a) prepare 를 거치지 않은 PR 분류 — 리뷰어가 돌았을 수 있는 라운드(reused 표시 없음) → (b) 다시 직접 분류 + 표시를 실어 기록
_rr8a=$(rrcls); _rr8b=$(rrcls); _rr8r=$(rrrec "$RR/r" "$_rr4l" "")
# 같은 상황에서 prepare 경로도 재사용하지 않는다
rrpr "$RR/r" >/dev/null; _rr8p=$(rrreason)
[ "$_rr8c0" = 0 ] && [ "$_rr8r0" = "('recorded', None, None)" ] && [ "$_rr8a$_rr8b" = 00 ] \
  && [ "$_rr8r" = "('refused', 'review-reuse-invalid', 'later-review-round')" ] && [ "$_rr8p" = "False later-review-round False" ] \
  && ok "RR8: 커밋 게이트 리뷰 뒤 prepare 를 거치지 않은 PR 라운드가 있으면, classify.sh pr 직접 분류 + 재사용 표시 기록은 review-reuse-invalid(later-review-round) · prepare 도 later-review-round (대조: 앞선 라운드가 없으면 기록된다)" \
  || ng "RR8: 커밋 게이트 리뷰 뒤 PR 라운드를 덮었다 (대조 rc=$_rr8c0 $_rr8r0 · 분류 rc=$_rr8a$_rr8b · 기록 $_rr8r · prepare $_rr8p · $(tail -3 "$RR/rec.out" | tr '\n' ' '))$(_diag "$RR/c8.err")$(_diag "$RR/pr.err")" \
          "recorded · 00 · ('refused', 'review-reuse-invalid', 'later-review-round') · False later-review-round False"
# --prior 를 빠뜨린 경우 — 직전 라운드가 prior-findings 로 재사용하지 않았으면(reused 표시 없음) 다음 라운드가 --prior 없이 돌아도 재사용하지 않는다
rrrestore
_rr8f=$(rrprp "$RR/prior-cr.json" | tr '\n' '|'); rrpr "$RR/r" >/dev/null; _rr8f2=$(rrreason)
[ "$_rr8f" = "0|False prior-findings False|[('not-used', 'prior-findings')]|" ] && [ "$_rr8f2" = "False later-review-round False" ] \
  && ok "RR8: 직전 라운드가 prior-findings 로 리뷰어를 돌렸으면 다음 라운드가 --prior 를 빠뜨려도 later-review-round 로 재사용하지 않는다" \
  || ng "RR8: --prior 를 빠뜨린 라운드가 재사용했다 ($_rr8f · $_rr8f2)$(_diag "$RR/pr.err")" "prior-findings → later-review-round"
# 대조 — 앞선 PR 라운드가 재사용 표시로 **기록까지** 받아졌으면(기록 단계가 reused 표시를 쓴다) 다시 돈 PR 라운드(예: pr-quality 고치고
#  재실행)는 그대로 재사용하고 기록된다. 원장 마지막 줄은 둘째 기록의 표시 {ts, runNonce, reused} · 관측 로그 reviewMark written
rrrestore
rrpr "$RR/r" >/dev/null; _rr8u1=$(rrreason); _rr8ur1=$(rrrec "$RR/r" "$_rr4l" ""); _rr8m1=$(rrmark)
_rr8w1=$(python3 -c 'import json,sys; e=[json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]; print(e.get("reviewMark"))' "$RR/rec.jsonl" 2>"$T/py.err")
rrpr "$RR/r" >/dev/null; _rr8u2=$(rrreason); _rr8ur=$(rrrec "$RR/r" "$_rr4l" ""); _rr8m2=$(rrmark)
_rr8um=$(python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]; print(sum(1 for e in L if e.get("reused") is True), sorted(L[-1]))' "$RRL" 2>"$T/py.err")
[ "$_rr8u1" = "True None True" ] && [ "$_rr8ur1" = "('recorded', None, None)" ] && [ "$_rr8m1" = 1 ] && [ "$_rr8w1" = written ] \
  && [ "$_rr8u2" = "True None True" ] && [ "$_rr8ur" = "('recorded', None, None)" ] && [ "$_rr8m2" = 1 ] \
  && [ "$_rr8um" = "2 ['reused', 'runNonce', 'ts']" ] \
  && ok "RR8: 대조 — 앞선 PR 라운드가 재사용 표시로 기록되면 기록 단계가 그 runNonce 의 reused 표시 {ts, runNonce, reused} 를 쓰고(로그 reviewMark written) 다음 PR 라운드도 재사용·기록된다" \
  || ng "RR8: 재사용 기록 뒤 PR 라운드의 재사용이 다르다 ($_rr8u1 · $_rr8ur1 · 표시 $_rr8m1 · $_rr8w1 · $_rr8u2 · $_rr8ur · 표시 $_rr8m2 · $_rr8um)$(_diag "$RR/pr.err")$(_diag "$RR/rec.out")$(_diag "$T/py.err")" \
          "True None True · recorded · 1 · written · True None True · recorded · 1 · 2 ['reused', 'runNonce', 'ts']"
# 우회 재현 — prepare 가 used 를 냈지만 워크플로가 args.reviewReuse 를 버리고 리뷰어를 돌려 FAIL 했다(기록 없음). prepare 는 표시를 쓰지 않으므로
#  그 라운드는 표시가 없고, 다음 라운드가 --prior 를 빠뜨려도 prepare 는 later-review-round · 재사용 표시로 기록해도 later-review-round 로 거부한다.
rrrestore
rrpr "$RR/r" >/dev/null; _rr8b1=$(rrreason); _rr8bm=$(rrmark)
rrpr "$RR/r" >/dev/null; _rr8b2=$(rrreason); _rr8br=$(rrrec "$RR/r" "$_rr4l" ""); _rr8bm2=$(rrmark)
[ "$_rr8b1" = "True None True" ] && [ "$_rr8bm" = 0 ] && [ "$_rr8b2" = "False later-review-round False" ] \
  && [ "$_rr8br" = "('refused', 'review-reuse-invalid', 'later-review-round')" ] && [ "$_rr8bm2" = 0 ] \
  && ok "RR8: prepare 가 used 를 내도 원장에 표시를 쓰지 않는다 — 그 라운드를 기록하지 않으면(args.reviewReuse 를 버리고 리뷰어를 돌린 경우) 다음 라운드는 --prior 없이도 later-review-round · 재사용 표시 기록도 거부(표시 0줄)" \
  || ng "RR8: prepare used 뒤 기록 없는 라운드를 덮었다 (prepare $_rr8b1 · 표시 $_rr8bm · 다음 prepare $_rr8b2 · 기록 $_rr8br · 표시 $_rr8bm2)$(_diag "$RR/pr.err")$(_diag "$RR/rec.out")$(_diag "$T/py.err")" \
          "True None True · 0 · False later-review-round False · ('refused', 'review-reuse-invalid', 'later-review-round') · 0"
# 표시 쓰기 실패 — 기록은 recorded 그대로이고 stderr 한 줄 · 관측 로그 reviewMark failed · 표시 없음(닫힌 쪽: 다음 라운드에서 리뷰어가 돈다)
rrrestore
rrpr "$RR/r" >/dev/null; rm -f "$RRL.lock"; mkdir "$RRL.lock"   # 잠금 자리를 디렉터리로 막는다 — review_rounds_append 의 open 이 실패한다
_rr8x=$(rrrec "$RR/r" "$_rr4l" ""); rmdir "$RRL.lock"
_rr8xl="$(python3 -c 'import json,sys; e=[json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]; print(e.get("outcome"), e.get("reviewMark"), e.get("reviewVia"))' "$RR/rec.jsonl" 2>"$T/py.err") $(grep -c '리뷰 재사용 표시를 라운드 원장에 쓰지 못했다' "$RR/rec.out") $(rrmark)"
[ "$_rr8x" = "('recorded', None, None)" ] && [ "$_rr8xl" = "recorded failed review-reuse 1 0" ] \
  && ok "RR8: 재사용 표시 쓰기가 실패해도 기록은 recorded — stderr 한 줄 · 관측 로그 reviewMark failed · 원장 표시 0줄" \
  || ng "RR8: 표시 쓰기 실패 처리가 다르다 ($_rr8x · $_rr8xl)$(_diag "$RR/rec.out")$(_diag "$T/py.err")" "('recorded', None, None) · recorded failed review-reuse 1 0"
# 닫힌 쪽 — 원장에서 커밋 게이트 분류 줄을 지우거나 원장이 없으면 no-round-ledger (prepare · 기록 둘 다)
_rr8n=""
rrrestore; python3 -c 'import json,sys; p,n=sys.argv[1:3]; L=[l for l in open(p) if l.strip() and not (json.loads(l).get("runNonce")==n and "mode" in json.loads(l))]; open(p,"w").write("".join(L))' "$RRL" "$CRN" 2>"$T/py.err"
rrpr "$RR/r" >/dev/null; _g=$(rrreason); [ "$_g" = "False no-round-ledger False" ] || _rr8n="$_rr8n [줄 삭제 prepare≠$_g]"
_g=$(rrrec "$RR/r" "$_rr4l" ""); [ "$_g" = "('refused', 'review-reuse-invalid', 'no-round-ledger')" ] || _rr8n="$_rr8n [줄 삭제 기록≠$_g]"
rrrestore; rrpr "$RR/r" >/dev/null; rm -f "$RRL"
_g=$(rrrec "$RR/r" "$_rr4l" ""); [ "$_g" = "('refused', 'review-reuse-invalid', 'no-round-ledger')" ] || _rr8n="$_rr8n [원장 없음 기록≠$_g]"
rrrestore; printf 'not json\n' >> "$RRL"; rrpr "$RR/r" >/dev/null; _g=$(rrreason); [ "$_g" = "False no-round-ledger False" ] || _rr8n="$_rr8n [깨진 줄≠$_g]"
[ -z "$_rr8n" ] \
  && ok "RR8: 원장에 커밋 게이트 분류 줄이 없거나 원장이 없거나 못 읽는 줄이 있으면 no-round-ledger — prepare 는 재사용하지 않고 기록은 표시를 거부한다" \
  || ng "RR8: 원장이 없는데 재사용 판정이 다르다:$_rr8n$(_diag "$RR/pr.err")$(_diag "$RR/rec.out")$(_diag "$T/py.err")" "no-round-ledger ×4"
rrrestore
# 원장 줄 형식 — code-reviewer 를 고른 분류는 {ts, runNonce, classificationId, mode, branch} 한 줄(분류 출력과 같은 값) · 고르지 않은 분류는 쓰지 않는다
#  (RR7 의 r7 커밋 분류는 code-reviewer 를 고르지 않았다) · 원장을 못 쓰면 분류 실패(stdout·classify-sha256 없음, 0 아닌 종료)
_c=$(rrcls); _rr8fmt="$_c "$(python3 -c 'import json,sys; c=json.load(open(sys.argv[2])); r=[json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]; print(sorted(r), r["runNonce"]==c["runNonce"], r["classificationId"]==c["classificationId"], r["mode"], r["branch"], isinstance(r["ts"], int))' "$RRL" "$RR/c8.json" 2>"$T/py.err")
_rr8no=$([ -e "$(rrgd "$RR/r7")/claude-preflight.review-rounds.jsonl" ] && echo exists || echo none)
rm -f "$RRL.lock"; mkdir "$RRL.lock"   # 잠금 자리를 디렉터리로 막는다 — open 이 실패한다
"$CL" "$RR/r" pr > "$RR/c8f.json" 2>"$RR/c8f.err"; _rr8wf="$? $(wc -c < "$RR/c8f.json" | tr -d ' ') $(grep -c '^classify-sha256: ' "$RR/c8f.err") $(grep -c '라운드 원장 기록 실패' "$RR/c8f.err")"
rmdir "$RRL.lock"
[ "$_rr8fmt" = "0 ['branch', 'classificationId', 'mode', 'runNonce', 'ts'] True True pr feat/rr True" ] && [ "$_rr8no" = none ] && [ "$_rr8wf" = "1 0 0 1" ] \
  && ok "RR8: 원장 줄은 {ts, runNonce, classificationId, mode, branch} — 분류 출력과 같은 값 · code-reviewer 를 고르지 않은 분류는 쓰지 않는다 · 원장을 못 쓰면 분류 실패(rc 1 · stdout 0 바이트 · classify-sha256 없음)" \
  || ng "RR8: 원장 줄 형식·쓰기 조건이 다르다 ($_rr8fmt · r7 원장 $_rr8no · 쓰기 실패 rc·stdout·sha·메시지 $_rr8wf)$(_diag "$RR/c8f.err")$(_diag "$T/py.err")" \
          "0 [branch classificationId mode runNonce ts] True True pr feat/rr True · none · 1 0 0 1"
# 줄이기 — 1000 줄을 넘으면 같은 잠금 안에서 마지막 500 줄만 남긴다(새 줄이 마지막)
_rr8t=$(python3 - "$TEVW" "$RR/trim" <<'PY' 2>"$T/py.err"
import importlib.util, json, os, sys
sp = importlib.util.spec_from_file_location('tev', sys.argv[1]); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
d = sys.argv[2]; os.makedirs(d, exist_ok=True); p = os.path.join(d, m.REVIEW_ROUNDS_FILE)
open(p, 'w').write(''.join(json.dumps({'runNonce': f'n{i}'}) + '\n' for i in range(1000)))
m.review_rounds_append(d, {'runNonce': 'last'})
L = [json.loads(l) for l in open(p)]
m.review_rounds_append(d, {'runNonce': 'next'})
print(len(L), L[0]['runNonce'], L[-1]['runNonce'], sum(1 for _ in open(p)))
PY
)
[ "$_rr8t" = "500 n501 last 501" ] \
  && ok "RR8: 원장이 1000 줄을 넘으면 마지막 500 줄만 남긴다(새 줄 포함) — 그 아래에서는 append 만 한다" \
  || ng "RR8: 원장 줄이기가 다르다 ($_rr8t)$(_diag "$T/py.err")" "500 n501 last 501"
# 줄이기 실패는 append 를 되돌리지 않고 예외도 올리지 않는다 — 올리면 쓰는 쪽(classify.sh 분류 실패 · review-mark 표시 실패)이 '못 썼다' 로
#  처리하는데 줄은 이미 남아 원장과 쓰는 쪽 판단이 갈린다. os.replace 를 실패시켜 본다.
_rr8tf=$(python3 - "$TEVW" "$RR/trimfail" <<'PY' 2>"$T/py.err"
import importlib.util, json, os, sys
sp = importlib.util.spec_from_file_location('tev', sys.argv[1]); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
d = sys.argv[2]; os.makedirs(d, exist_ok=True); p = os.path.join(d, m.REVIEW_ROUNDS_FILE)
open(p, 'w').write(''.join(json.dumps({'runNonce': f'n{i}'}) + '\n' for i in range(1000)))
def boom(*a, **k): raise OSError('replace 실패(주입)')
m.os.replace = boom
try:
    m.review_rounds_append(d, {'runNonce': 'last', 'reused': True}); raised = False
except Exception:
    raised = True
L = [json.loads(l) for l in open(p)]
print(raised, len(L), L[-1]['runNonce'], sorted(x for x in os.listdir(d) if '.tmp.' in x), end=' ')
# 같은 부류 — flush 뒤 fsync 실패도 올리지 않는다(새 원장, 줄이기 없음)
d2 = d + '-fsync'; os.makedirs(d2, exist_ok=True)
m.os.fsync = boom
try:
    m.review_rounds_append(d2, {'runNonce': 'r1', 'reused': True}); raised = False
except Exception:
    raised = True
print(raised, [json.loads(l)['runNonce'] for l in open(os.path.join(d2, m.REVIEW_ROUNDS_FILE))])
PY
)
[ "$_rr8tf" = "False 1001 last [] False ['r1']" ] \
  && ok "RR8: append 뒤 줄이기·fsync 가 실패해도 그 줄은 남고 예외를 올리지 않는다(임시 파일도 지운다) — 원장과 쓰는 쪽 판단이 갈리지 않는다" \
  || ng "RR8: 원장 append 뒤 실패 처리가 다르다 ($_rr8tf)$(_diag "$T/py.err")" "False 1001 last [] False ['r1']"
rrrestore

# ── RR9 재사용 전망 안내 — 커밋 게이트가 --review 로 code-reviewer 를 골랐을 때 prepare 출력에 reviewReuseOutlook {reusable, reason, detail} 을 더한다.
#  안내일 뿐이라 선택·판정·기록에 쓰지 않는다(selected 는 그대로). 관측 로그 event review-outlook 에도 남는다. 근거는 DECISIONS.md 2026-12-07.
rrol(){ local d="$1"; shift; env PF_LOG="$RR/ol.jsonl" TMPDIR="$TW/tmp" bash "$PFR" prepare "$d" commit "$@" > "$RR/ol.json" 2>"$RR/ol.err"; echo $?; }
rrolq(){ _twq "$RR/ol.json" '(d.get("reviewReuseOutlook") or {}).get("reusable", "absent"), (d.get("reviewReuseOutlook") or {}).get("reason"), "code-reviewer" in d["selected"]'; }
rm -f "$RR/ol.jsonl"
# (a) 브랜치의 유일한 커밋 — 앞선 커밋이 없다
rrrepo "$RR/o1"; _rr9ar=$(rrol "$RR/o1" --review); _rr9a=$(rrolq)
# (b) 앞선 커밋이 리뷰 대상 파일을 바꿨다
rrrepo "$RR/o2"; git -C "$RR/o2" "$G" -qm early; echo 'echo z' >> "$RR/o2/skills/preflight/y.sh"; git -C "$RR/o2" add -A
_rr9br=$(rrol "$RR/o2" --review); _rr9b=$(rrolq)
cp "$RR/ol.json" "$RR/ol-b.json"
# (c) 앞선 커밋이 다른 파일만 바꿨다
rrrepo "$RR/o3"; git -C "$RR/o3" reset -q; echo n > "$RR/o3/notes.txt"; git -C "$RR/o3" add notes.txt; git -C "$RR/o3" "$G" -qm early
git -C "$RR/o3" add skills/preflight/y.sh; _rr9cr=$(rrol "$RR/o3" --review); _rr9c=$(rrolq)
# (d) --review 없음 — code-reviewer 가 선택되지 않으니 안내 없음
rrrepo "$RR/o4"; _rr9dr=$(rrol "$RR/o4"); _rr9d=$(rrolq)
# (e) 강제 선택(pr-gate-recorded) — 앞선 커밋이 있어도 안내 없음
rrrepo "$RR/o5"; git -C "$RR/o5" "$G" -qm early; echo 'echo z' >> "$RR/o5/skills/preflight/y.sh"; git -C "$RR/o5" add -A
printf '{"branches":{"feat/rr":{"pr":{"ts":1}}}}' > "$(rrgd "$RR/o5")/claude-preflight.json"
_rr9er=$(rrol "$RR/o5"); _rr9e=$(rrolq)
# (f) 결속된 계획에 how: review 항목 — 같은 판정 함수(_plan_review). 분류 JSON 에 항목을 실어 직접 부른다
python3 - "$RR/ol-b.json" "$RR/o2" "$TEVW" "$CL" "$G" <<'PY' > "$RR/ol-f.txt" 2>"$T/py.err"
import json, subprocess, sys
_, _, repo, tev, cl, g = sys.argv
cls = json.loads(subprocess.run([cl, repo, g, '--review'], capture_output=True, text=True).stdout)
def run(c):
    return json.loads(subprocess.run(['python3', '-B', tev, 'review-outlook', repo], input=json.dumps(c), capture_output=True, text=True).stdout)
a = run(cls)
cls['laneMeta'].setdefault('requirements-tracer', {})['planReview'] = {'items': ['x']}
b = run(cls)
cls['laneMeta']['code-reviewer'] = dict(cls['laneMeta'].get('code-reviewer') or {}, forcedBy='pr-gate-recorded')
c = run(cls)
print(a['reason'], b['reason'], b['reusable'], c)
PY
_rr9l=$(python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1]) if l.strip() and "review-outlook" in l]
print([(e["outcome"], e["reason"], e["kind"]) for e in L])' "$RR/ol.jsonl" 2>"$T/py.err")
# (g) 앞선 커밋이 이 커밋이 안 건드린 다른 code 파일을 바꿨다 — PR 범위 리뷰 대상이 늘어 d 가 달라진다(로그 셈 뒤에 둔다)
rrrepo "$RR/o6"; git -C "$RR/o6" reset -q; echo 'echo w' > "$RR/o6/skills/preflight/w.sh"; git -C "$RR/o6" add skills/preflight/w.sh; git -C "$RR/o6" "$G" -qm early
git -C "$RR/o6" add skills/preflight/y.sh; _rr9gr=$(rrol "$RR/o6" --review); _rr9g=$(rrolq)
[ "$_rr9ar$_rr9br$_rr9cr$_rr9dr$_rr9er" = 00000 ] \
  && [ "$_rr9a" = "True single-commit-scope True" ] \
  && ok "RR9: 브랜치의 유일한 커밋 + --review → reviewReuseOutlook.reusable true" \
  || ng "RR9: 단일 커밋 전망이 다르다 ($_rr9a rc=$_rr9ar)$(_diag "$RR/ol.err")$(_diag "$T/py.err")" "True single-commit-scope True"
[ "$_rr9b" = "False branch-has-earlier-commits True" ] \
  && ok "RR9: 앞선 커밋이 리뷰 대상 파일을 바꾼 브랜치 → reusable false · branch-has-earlier-commits (code-reviewer 선택은 그대로)" \
  || ng "RR9: 앞선 커밋이 있는 브랜치의 전망이 다르다 ($_rr9b)$(_diag "$T/py.err")" "False branch-has-earlier-commits True"
[ "$_rr9c" = "True single-commit-scope True" ] \
  && ok "RR9: 앞선 커밋이 다른 파일만 바꿨으면 reusable true" \
  || ng "RR9: 다른 파일만 바꾼 앞선 커밋의 전망이 다르다 ($_rr9c)" "True single-commit-scope True"
[ "$_rr9d" = "absent None False" ] && [ "$_rr9e" = "absent None True" ] \
  && ok "RR9: --review 없음(리뷰어 미선택)과 강제 선택(pr-gate-recorded)은 reviewReuseOutlook 키가 없다" \
  || ng "RR9: 안내가 없어야 하는 경우에 있다 (--review 없음 $_rr9d · 강제 $_rr9e)" "absent None False · absent None True"
[ "$(cat "$RR/ol-f.txt")" = "branch-has-earlier-commits plan-review False None" ] \
  && ok "RR9: 결속된 계획에 how: review 항목이 있으면 false · plan-review (review_reuse_check 와 같은 _plan_review) · forcedBy 가 있으면 None" \
  || ng "RR9: plan-review·forcedBy 처리가 다르다 ($(cat "$RR/ol-f.txt"))$(_diag "$T/py.err")" "branch-has-earlier-commits plan-review False None"
[ "$_rr9l" = "[('reusable', 'single-commit-scope', 'commit'), ('not-reusable', 'branch-has-earlier-commits', 'commit'), ('reusable', 'single-commit-scope', 'commit')]" ] \
  && ok "RR9: 관측 로그에 event review-outlook 이 안내가 있던 prepare 만큼(3건) 남는다" \
  || ng "RR9: review-outlook 로그가 다르다 ($_rr9l)$(_diag "$T/py.err")" "reusable · not-reusable · reusable"
[ "$_rr9gr" = 0 ] && [ "$_rr9g" = "False branch-has-earlier-commits True" ] \
  && ok "RR9: 앞선 커밋이 다른 code 파일만 바꿨어도 reusable false (PR 범위 리뷰 대상이 다르다)" \
  || ng "RR9: 다른 code 파일을 바꾼 앞선 커밋의 전망이 다르다 ($_rr9g rc=$_rr9gr)$(_diag "$RR/ol.err")" "False branch-has-earlier-commits True"
