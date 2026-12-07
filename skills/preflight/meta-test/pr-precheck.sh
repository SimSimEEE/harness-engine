#!/bin/bash
# meta-test — PR 사전 검사: prepare 가 PR·all 모드에서 결정론으로 판정되는 blocking(형식 검사기 error · 계획 QA 기록 0건)을
#  워크플로·run-tests 앞에서 precheck-failed 로 낸다. 빠져나갈 길(--no-precheck · PF_PRECHECK=0) · commit 모드 제외 · 관측 로그.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·$T·$G 를 쓴다. 근거는 DECISIONS.md 2026-12-07 「PR 게이트 사전 검사」.

echo "== PR 사전 검사 (형식 검사기 blocking · 계획 QA 기록 누락 · 건너뛰기 · 관측 로그) =="
PC="$T/pc"; rm -rf "$PC"; mkdir -p "$PC/tmp"
PCR="$HOME/.claude/skills/preflight/preflight-run.sh"
PCL="$HOME/.claude/skills/preflight/plan.sh"
export PF_PLANS="$PC/plans"
export PF_PRECHECK=1   # lib.sh 가 스위트 전체에서 끈 것을 이 절에서만 켠다(끝에서 되돌린다)

# _pcrepo <이름> <브랜치> [QA 기록 planId|-] — 원격·main 과 PR 브랜치. 계획 pc-1(QA 항목 하나)을 승인·결속하고 커밋 하나를 둔다.
#  셋째 인자를 주면 그 커밋 트리에 R1/qa#1 PASS QA 기록을 그 planId 로 남긴다.
_pcrepo(){ local r="$PC/$1"; rm -rf "$r" "$r.git"; git init -q --bare -b main "$r.git"; git init -q -b main "$r"
  git -C "$r" config user.email t@t; git -C "$r" config user.name t; git -C "$r" remote add origin "$r.git"
  printf 'a\n' > "$r/a.txt"; git -C "$r" add -A; git -C "$r" "$G" -qm 'chore: init'; git -C "$r" push -q origin main 2>/dev/null
  git -C "$r" remote set-head origin main 2>/dev/null; git -C "$r" checkout -q -b "$2"
  python3 -c 'import json,sys; json.dump({"planId":"pc-1","requirements":[{"id":"R1","claim":"c1","verification":[{"how":"qa","what":"w1"}]}],"outOfScope":["x"]},open(sys.argv[1],"w"))' "$PC/$1-plan.json"
  bash "$PCL" approve "$r" "$PC/$1-plan.json" >/dev/null 2>&1; bash "$PCL" adopt "$r" "$PC/$1-plan.json" >/dev/null 2>&1
  printf 'b\n' > "$r/b.txt"; git -C "$r" add -A; git -C "$r" "$G" -qm "${PC_MSG:-feat: add b}"
  if [ "${3:--}" != - ]; then mkdir -p "$r/.git/claude-preflight.qa"; python3 -c '
import json, sys
json.dump({"schema":1,"indexTree":sys.argv[2],"verdict":"PASS","planId":sys.argv[3],"coverage":{"passed":["R1/qa#1"],"failed":[],"notRun":[]}}, open(sys.argv[1],"w"))' \
    "$r/.git/claude-preflight.qa/$(git -C "$r" rev-parse 'HEAD^{tree}').json" "$(git -C "$r" rev-parse 'HEAD^{tree}')" "$3"; fi; }
# _pcprep <이름> <mode> [env… --] [prepare 플래그…] → $PC/<이름>.json · 관측 로그 $PC/<이름>.log. stdout 은 rc
_pcprep(){ local n="$1" m="$2"; shift 2; local e=()
  while [ $# -gt 0 ] && [ "$1" != -- ] && [ "${1#--}" = "$1" ]; do e+=("$1"); shift; done; [ "${1:-}" = -- ] && shift
  rm -f "$PC/$n.log"
  env ${e[@]+"${e[@]}"} PF_LOG="$PC/$n.log" TMPDIR="$PC/tmp" VAULT_EXEMPT="pc/$n.git" bash "$PCR" prepare "$PC/$n" "$m" "$@" > "$PC/$n.json" 2>"$PC/$n.err"; echo $?; }
# _pcq <이름> <python 식(d=출력, L=precheck 로그 줄 목록)>
_pcq(){ python3 -c 'import json,sys,os
d=json.load(open(sys.argv[1]))
L=[json.loads(l) for l in open(sys.argv[2]) if l.strip()] if os.path.exists(sys.argv[2]) else []
L=[x for x in L if x.get("event")=="precheck"]
print('"$2"')' "$PC/$1.json" "$PC/$1.log" 2>"$T/py.err"; }

# ── PC1 형식 위반 브랜치명 → precheck-failed. 지적 id 는 워크플로의 pr-quality 와 같은 pr-quality:branch/name. 기록이 있어 QA 는 통과한다.
_pcrepo b1 Bad_Branch pc-1
_pc1rc=$(_pcprep b1 pr)
_pc1=$(_pcq b1 '(d["action"], d["findingIds"], [f["rule"] for f in d["failed"]], d["round"], "--round=2" in d["next"] and "--prior="+d["priorFile"] in d["next"], json.load(open(d["priorFile"])), "args" in d, [(x["outcome"], x["rules"], x["checks"]) for x in L])')
[ "$_pc1rc" = 0 ] && [ "$_pc1" = "('precheck-failed', ['pr-quality:branch/name'], ['branch/name'], 1, True, ['pr-quality:branch/name'], False, [('failed', ['pr-quality:branch/name'], ['format', 'plan-qa'])])" ] \
  && ok "PC1: 형식 위반 브랜치명 — precheck-failed · findingIds pr-quality:branch/name · next 는 --round=2 --prior=<priorFile> · 워크플로 args 없음 · 로그 event precheck failed" \
  || ng "PC1: 브랜치명 사전 검사가 다르다 (rc $_pc1rc · $_pc1)$(_diag "$PC/b1.err")" "precheck-failed · pr-quality:branch/name"

# ── PC2 QA 항목 있음·기록 0건 → precheck-failed (requirements-tracer:qa-records-missing). 형식은 통과한다.
_pcrepo q0 feat/pc-q0
_pc2rc=$(_pcprep q0 pr)
_pc2=$(_pcq q0 '(d["action"], d["findingIds"], [f["lane"] for f in d["failed"]], "--no-precheck=plan-qa" in d["next"])')
[ "$_pc2rc" = 0 ] && [ "$_pc2" = "('precheck-failed', ['requirements-tracer:qa-records-missing'], ['requirements-tracer'], True)" ] \
  && ok "PC2: 계획 QA 항목이 있는데 QA 기록이 0건이면 precheck-failed(requirements-tracer:qa-records-missing) — next 가 --no-precheck=plan-qa 길을 알린다" \
  || ng "PC2: QA 기록 0건 사전 검사가 다르다 (rc $_pc2rc · $_pc2)$(_diag "$PC/q0.err")" "precheck-failed · requirements-tracer:qa-records-missing"

# ── PC3 다른 계획의 기록만 있다(ignored other-plan) → 세지 않는다 → precheck-failed. 요약이 무시한 사유를 보인다.
_pcrepo qo feat/pc-qo old-plan
_pc3rc=$(_pcprep qo pr)
_pc3=$(_pcq qo '(d["action"], d["findingIds"], "other-plan" in d["failed"][0]["summary"])')
[ "$_pc3rc" = 0 ] && [ "$_pc3" = "('precheck-failed', ['requirements-tracer:qa-records-missing'], True)" ] \
  && ok "PC3: 다른 계획으로 쓴 QA 기록만 있으면(other-plan) 세지 않고 precheck-failed — 요약에 무시 사유" \
  || ng "PC3: 다른 계획 기록을 센다 (rc $_pc3rc · $_pc3)$(_diag "$PC/qo.err")" "precheck-failed · other-plan 사유"

# ── PC4 이 계획의 기록 1건 → 사전 검사 통과 → 지금처럼 workflow. 로그 outcome pass.
_pcrepo q1 feat/pc-q1 pc-1
_pc4rc=$(_pcprep q1 pr)
_pc4=$(_pcq q1 '(d["action"], "requirements-tracer" in d["selected"], [(x["outcome"], x["rules"], x["checks"]) for x in L])')
[ "$_pc4rc" = 0 ] && [ "$_pc4" = "('workflow', True, [('pass', [], ['format', 'plan-qa'])])" ] \
  && ok "PC4: 이 계획의 QA 기록이 1건이면 사전 검사 통과 — action=workflow, 로그 outcome pass" \
  || ng "PC4: 기록 1건인데 통과하지 않는다 (rc $_pc4rc · $_pc4)$(_diag "$PC/q1.err")" "workflow · pass"

# ── PC11 통과하면 출력 모양이 끈 것(PF_PRECHECK=0)과 같다 — 키 집합·args 키 집합·selected·summary 가 같다(runNonce 에 딸린 값만 다르다).
_pc11a=$(_pcq q1 'json.dumps([sorted(d), sorted(d["args"]), d["selected"], d["summary"]], ensure_ascii=False)')
_pcprep q1 pr PF_PRECHECK=0 >/dev/null
_pc11b=$(_pcq q1 'json.dumps([sorted(d), sorted(d["args"]), d["selected"], d["summary"]], ensure_ascii=False)')
[ -n "$_pc11a" ] && [ "$_pc11a" = "$_pc11b" ] \
  && ok "PC11: 사전 검사를 통과한 출력은 끈 출력과 키·args 키·selected·summary 가 같다 (지금 경로 그대로)" \
  || ng "PC11: 통과 출력이 끈 출력과 다르다 ($_pc11a / $_pc11b)$(_diag "$PC/q1.err")" "같은 모양"

# ── PC5 --no-precheck=plan-qa → 그 검사만 건너뛰고 workflow(tracer 가 지금처럼 판정). classify.sh 로 넘기지 않는다(모르는 플래그 거부 없음).
_pc5rc=$(_pcprep q0 pr -- --no-precheck=plan-qa)
_pc5=$(_pcq q0 '(d["action"], [(x["outcome"], x["checks"], x["skipped"]) for x in L])')
_pc5brc=$(_pcprep q0 pr -- --no-precheck=nope)
[ "$_pc5rc" = 0 ] && [ "$_pc5" = "('workflow', [('pass', ['format'], ['plan-qa'])])" ] && [ "$_pc5brc" = 2 ] \
  && ok "PC5: --no-precheck=plan-qa 면 QA 사전 검사를 건너뛰고 workflow · 모르는 값은 exit 2" \
  || ng "PC5: 건너뛰기 플래그가 다르다 (rc $_pc5rc · $_pc5 · 모르는 값 rc $_pc5brc)$(_diag "$PC/q0.err")" "workflow · skipped plan-qa · 모르는 값 2"

# ── PC6 PF_PRECHECK=0 → 사전 검사 전부 끄고 workflow. 로그 outcome skipped.
_pc6rc=$(_pcprep b1 pr PF_PRECHECK=0)
_pc6=$(_pcq b1 '(d["action"], [(x["outcome"], x.get("reason")) for x in L])')
[ "$_pc6rc" = 0 ] && [ "$_pc6" = "('workflow', [('skipped', 'PF_PRECHECK=0')])" ] \
  && ok "PC6: PF_PRECHECK=0 이면 형식 위반 브랜치도 사전 검사 없이 workflow — 로그 outcome skipped" \
  || ng "PC6: 끄는 스위치가 다르다 (rc $_pc6rc · $_pc6)$(_diag "$PC/b1.err")" "workflow · skipped"

# ── PC7 commit 모드 → 사전 검사 없음(로그 줄도 없음). 형식 위반 브랜치·QA 기록 0건이어도 사전 실패가 아니다.
_pcrepo c1 Bad_Commit
printf 'c\n' > "$PC/c1/c.txt"; git -C "$PC/c1" add -A
_pc7rc=$(_pcprep c1 commit)
_pc7=$(_pcq c1 '(d["action"] != "precheck-failed", len(L))')
[ "$_pc7rc" = 0 ] && [ "$_pc7" = "(True, 0)" ] \
  && ok "PC7: commit 모드는 사전 검사를 하지 않는다 — precheck-failed 없음 · 로그 event precheck 없음" \
  || ng "PC7: commit 모드에서 사전 검사가 돈다 (rc $_pc7rc · $_pc7)$(_diag "$PC/c1.err")" "precheck-failed 아님 · 로그 0줄"

# ── PC8 둘 다 걸리면 둘 다 싣는다 · 커밋 형식 지적의 id 는 sha 앞 7자(pr-quality:commit/format#<sha7>) ·
#  다음 라운드 --prior 로 재발을 센다(사전 검사가 본 지적은 recurred·resolved, 못 본 lane 의 직전 id 는 unchecked 로 priorFile 에 잇는다).
PC_MSG='add b without type' _pcrepo m1 feat/pc-m1
_pc8rc=$(_pcprep m1 pr)
_sha=$(git -C "$PC/m1" rev-parse --short=7 HEAD)
_pc8=$(_pcq m1 'sorted(d["findingIds"])')
printf '["pr-quality:commit/format#%s","pr-quality:branch/name","code-reviewer:contract@a.js"]' "$_sha" > "$PC/m1-prior.json"
_pc8b=$(_pcprep m1 pr -- --round=2 "--prior=$PC/m1-prior.json")
_pc8c=$(_pcq m1 '(d["round"], d["recurrence"], json.load(open(d["priorFile"])), "--round=3" in d["next"])')
[ "$_pc8rc" = 0 ] && [ "$_pc8" = "['pr-quality:commit/format#$_sha', 'requirements-tracer:qa-records-missing']" ] && [ "$_pc8b" = 0 ] \
  && [ "$_pc8c" = "(2, {'recurred': ['pr-quality:commit/format#$_sha'], 'resolved': ['pr-quality:branch/name'], 'unchecked': ['code-reviewer:contract@a.js'], 'new': ['requirements-tracer:qa-records-missing']}, ['pr-quality:commit/format#$_sha', 'requirements-tracer:qa-records-missing', 'code-reviewer:contract@a.js'], True)" ] \
  && ok "PC8: 형식·QA 가 함께 걸리면 둘 다 싣고 · 커밋 지적 id 는 commit/format#<sha7> · --prior 로 recurred·resolved·unchecked 를 세고 못 본 id 를 priorFile 에 잇는다" \
  || ng "PC8: 복합 사전 실패·재발 셈이 다르다 (rc $_pc8rc/$_pc8b · $_pc8 · $_pc8c)$(_diag "$PC/m1.err")" "두 지적 · recurrence 4칸 · priorFile 3개"

# ── PC10 run-tests 경로도 건너뛰기 플래그를 잇는다 — prepare 가 남긴 상태(clsArgs)가 after-tests 의 tests-failed next 명령에 실린다.
#  tests-wire.sh 의 twrepo(test-runner 를 고르는 shell-tool 꼴)를 PR 브랜치로 쓴다.
rm -rf "$PC/tw" "$PC/tw.git"; git init -q --bare -b main "$PC/tw.git"; twrepo "$PC/tw"; git -C "$PC/tw" "$G" -qm 'chore: init'
git -C "$PC/tw" remote add origin "$PC/tw.git"; git -C "$PC/tw" push -q origin main 2>/dev/null; git -C "$PC/tw" remote set-head origin main 2>/dev/null
git -C "$PC/tw" checkout -q -b feat/pc-tw; echo 'echo z' > "$PC/tw/skills/preflight/z.sh"; git -C "$PC/tw" add -A; git -C "$PC/tw" "$G" -qm 'feat: add z'
_pc10rc=$(_pcprep tw pr -- --no-precheck=plan-qa)
_pc10=$(_pcq tw 'd["action"]')
_pc10s=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["clsArgs"])' "$(_twcd "$PC/tw")/claude-preflight.tests/$(_pcq tw 'd.get("nonce")').prepare.json" 2>"$T/py.err")
[ "$_pc10rc" = 0 ] && [ "$_pc10" = run-tests ] && [ "$_pc10s" = "['--no-precheck=plan-qa']" ] \
  && ok "PC10: test-runner 를 고른 PR 분류는 사전 검사 통과 뒤 run-tests 로 가고, --no-precheck 플래그가 상태(clsArgs)에 남아 다음 라운드 명령에 실린다" \
  || ng "PC10: run-tests 경로가 건너뛰기 플래그를 잃는다 (rc $_pc10rc · $_pc10 · $_pc10s)$(_diag "$PC/tw.err")" "run-tests · ['--no-precheck=plan-qa']"

# ── PC9 문서 — SKILL.md 에 action 과 플래그, DECISIONS.md 에 결정 항목이 있다.
_pc9=""
grep -qF 'precheck-failed' "$HOME/.claude/skills/preflight/SKILL.md" || _pc9="$_pc9 SKILL(action)"
grep -qF -- '--no-precheck=' "$HOME/.claude/skills/preflight/SKILL.md" || _pc9="$_pc9 SKILL(flag)"
grep -qF 'PF_PRECHECK' "$HOME/.claude/skills/preflight/SKILL.md" || _pc9="$_pc9 SKILL(env)"
grep -qF 'PR 게이트 사전 검사' "$HOME/.claude/skills/preflight/DECISIONS.md" || _pc9="$_pc9 DECISIONS"
[ -z "$_pc9" ] && ok "PC9: SKILL.md 에 precheck-failed·--no-precheck·PF_PRECHECK, DECISIONS.md 에 결정 항목이 있다" \
  || ng "PC9: 문서에 빠진 것이 있다:$_pc9" "SKILL.md · DECISIONS.md"
unset PF_PLANS
export PF_PRECHECK=0
