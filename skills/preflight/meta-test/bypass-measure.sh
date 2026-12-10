#!/bin/bash
# meta-test — 게이트 우회 측정(bypass-measure.py): 통과·우회·거부 수와 우회율 · kind 별 분리 · 다른 event·깨진 줄 건너뜀 ·
#  월 경계(KST) · 워크트리 경로 묶음 · 사유 앞 단어 묶음 · --since/--until 경계 · --max-rate rc·마지막 줄 · 없는 로그 rc=2.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T 를 쓴다. 판정·게이트에는 개입하지 않는 관측 도구다.

echo "== 게이트 우회 측정 (bypass-measure.py) =="
BM="$HOME/.claude/skills/preflight/bypass-measure.py"
BMR="$T/bm"; rm -rf "$BMR"; mkdir -p "$BMR"

# 픽스처(합성 값만). 시각은 KST. 괄호는 기대하는 분류.
#  01-15·01-20 commit  verify allowed(repo-a)         01-21 pr verify allowed(repo-a)
#  01-22       commit  bypassed repo-a  "user-approved: plan only"
#  02-01 00:00:00 pr   bypassed repo-a.worktrees/feat "User-Approved bypass of x"  ← KST 2월·UTC 1월(31일 15시). --since 포함 · --until 제외 경계
#  02-10       commit  bypassed repo-b/.claude/worktrees/w1 "gate-unrelated doc"
#  02-11       commit  bypassed repo-b  ""           02-12 commit·pr verify allowed(repo-b)
#  거부: hook denied commit 2 · pr 1 / verify denied commit 1 · pr 2
#  건너뜀: 다른 event 2(lane·record) · 깨진 줄 3(JSON 아님 · kind 없음 · ts 없음)
# 기대: 통과 5 · 우회 4 · 우회율 44.4% (commit 3/6=50.0% · pr 1/3=33.3%) · 1월 3/1 25.0% · 2월 2/3 60.0%
python3 - "$BMR/log.jsonl" <<'PY' 2>"$T/py.err"
import datetime as dt, json, sys
KST = dt.timezone(dt.timedelta(hours=9))
def ts(s): return int(dt.datetime.strptime(s, '%Y-%m-%d %H:%M:%S').replace(tzinfo=KST).timestamp())
out = []
def ev(event, outcome, kind, when, repo='/tmp/x/repo-a', **kw):
    d = {'ts': ts(when), 'event': event, 'outcome': outcome, 'kind': kind, 'repo': repo, 'branch': 'b'}; d.update(kw); out.append(json.dumps(d))
A, B = '/tmp/x/repo-a', '/tmp/x/repo-b'
ev('verify', 'allowed', 'commit', '2026-01-15 12:00:00', A)
ev('verify', 'allowed', 'commit', '2026-01-20 12:00:00', A)
ev('verify', 'allowed', 'pr', '2026-01-21 12:00:00', A)
ev('hook', 'bypassed', 'commit', '2026-01-22 12:00:00', A, reason='user-approved: plan only' + ' pad' * 20)
ev('hook', 'bypassed', 'pr', '2026-02-01 00:00:00', '/tmp/x/repo-a.worktrees/feat', reason='User-Approved bypass of x')
ev('hook', 'bypassed', 'commit', '2026-02-10 12:00:00', B + '/.claude/worktrees/w1', reason='gate-unrelated doc')
ev('hook', 'bypassed', 'commit', '2026-02-11 12:00:00', B, reason='')
ev('verify', 'allowed', 'commit', '2026-02-12 12:00:00', B)
ev('verify', 'allowed', 'pr', '2026-02-12 13:00:00', B)
for k, n in (('commit', 2), ('pr', 1)):
    for _ in range(n): ev('hook', 'denied', k, '2026-02-05 12:00:00', B, reason='commit-unparsed')
for k, n in (('commit', 1), ('pr', 2)):
    for _ in range(n): ev('verify', 'denied', k, '2026-02-06 12:00:00', B)
ev('lane', 'x', 'commit', '2026-02-07 12:00:00', B)
out.append(json.dumps({'ts': ts('2026-02-07 12:00:00'), 'event': 'record', 'outcome': 'recorded', 'kind': 'commit'}))
out.append('not json {')
out.append(json.dumps({'ts': ts('2026-02-08 12:00:00'), 'event': 'verify', 'outcome': 'allowed', 'repo': A}))
out.append(json.dumps({'event': 'hook', 'outcome': 'bypassed', 'kind': 'pr', 'repo': A, 'reason': 'no ts'}))
out.append('')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
PY
_pytb $LINENO
BML="$BMR/log.jsonl"
bm()      { python3 "$BM" --log "$BML" "$@" >"$BMR/out.txt" 2>"$BMR/err"; echo $?; }
bmj()     { python3 "$BM" --log "$BML" --json "$@" >"$BMR/out.json" 2>"$BMR/err"; local rc=$?; echo $rc; }
bmq()     { python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$BMR/out.json" "$1" 2>"$T/py.err"; _pytb $LINENO; }

# BM1: 분모와 거부 — 통과 5 · 우회 4 · 우회율 44.4% · 거부(hook 3 · verify 3)는 분모에 들지 않는다 · kind 별 분리
_rc=$(bmj); _v=$(bmq "tuple([r['total'][k] for k in ('allowed','bypassed')] + [round(r['total']['rate'],4)] + [r['total'][k] for k in ('hookDenied','verifyDenied')] + [r['byKind']['commit'][k] for k in ('allowed','bypassed')] + [round(r['byKind']['commit']['rate'],4)] + [r['byKind']['pr'][k] for k in ('allowed','bypassed')] + [round(r['byKind']['pr']['rate'],4)] + [r['byKind']['pr'][k] for k in ('hookDenied','verifyDenied')])")
[ "$_rc" = 0 ] && [ "$_v" = "(5, 4, 0.4444, 3, 3, 3, 3, 0.5, 2, 1, 0.3333, 1, 2)" ] \
  && ok "BM1: 통과 5·우회 4·우회율 44.4%·거부 hook 3/verify 3(분모 밖) · kind 별 commit 3/3·pr 2/1" \
  || ng "BM1: 집계가 다르다 (rc=$_rc · $_v)$(_diag "$BMR/err")" "(5, 4, 0.4444, 3, 3, 3, 3, 0.5, 2, 1, 0.3333, 1, 2)"

# BM2: 다른 event·깨진 줄은 세지 않고 건너뜀 수에 든다 — 다른 event 2 · 깨진 줄 3(JSON 아님·kind 없음·ts 없음)
_v=$(bmq "(r['skipped']['otherEvent'], r['skipped']['malformed'], r['skipped']['outOfRange'])")
[ "$_v" = "(2, 3, 0)" ] && ok "BM2: 다른 event 2·깨진 줄 3 은 건너뜀 수에 들고 집계에 안 든다" \
  || ng "BM2: 건너뜀 수가 다르다 ($_v)" "(2, 3, 0)"

# BM3: 월 경계는 KST — 02-01 00:00 KST(= UTC 01-31 15:00)의 우회는 2월. UTC 로 자르면 1월 우회 2·2월 2 가 된다
_v=$(bmq "[(m['month'], m['allowed'], m['bypassed'], round(m['rate'], 4)) for m in r['byMonth']]")
[ "$_v" = "[('2026-01', 3, 1, 0.25), ('2026-02', 2, 3, 0.6)]" ] && ok "BM3: 월별(KST) — 1월 3/1 25.0% · 2월 2/3 60.0% (UTC 로 자르면 갈리는 ts 가 2월)" \
  || ng "BM3: 월별 집계가 다르다 ($_v)" "[('2026-01', 3, 1, 0.25), ('2026-02', 2, 3, 0.6)]"

# BM4: 워크트리 경로는 원 레포로 묶인다 — repo-a.worktrees/feat → repo-a, repo-b/.claude/worktrees/w1 → repo-b
_v=$(bmq "[(x['repo'], x['bypassed']) for x in r['topRepos']]")
[ "$_v" = "[('repo-a', 2), ('repo-b', 2)]" ] && ok "BM4: 워크트리 두 모양이 원 레포(repo-a·repo-b)로 묶인다" \
  || ng "BM4: 레포 묶음이 다르다 ($_v)" "[('repo-a', 2), ('repo-b', 2)]"

# BM5: 사유 앞 단어 — 콜론 앞·공백 앞·소문자화로 user-approved 2 건이 한 묶음, 예시는 처음 나온 원문, 빈 사유는 따로
_v=$(bmq "[(x['head'], x['bypassed'], x['example']) for x in r['topReasons']]")
[ "$_v" = "[('user-approved', 2, 'user-approved: plan only pad pad pad pad pad pad pad pad pad pad pad pad pad pad'), ('gate-unrelated', 1, 'gate-unrelated doc'), ('(빈 사유)', 1, '')]" ] \
  && ok "BM5: 사유 앞 단어 묶음 — user-approved 2(예시는 처음 원문의 앞 80자)·gate-unrelated 1·(빈 사유) 1" \
  || ng "BM5: 사유 묶음이 다르다 ($_v)" "[('user-approved', 2, …), ('gate-unrelated', 1, …), ('(빈 사유)', 1, '')]"
_rc=$(bmj --top 1); _v=$(bmq "(len(r['topRepos']), len(r['topReasons']))")
[ "$_v" = "(1, 1)" ] && ok "BM5b: --top 1 이 레포·사유 목록을 1개로 자른다" || ng "BM5b: --top 이 안 먹는다 ($_v)" "(1, 1)"

# BM6: --since 는 KST 0시 포함 · --until 은 배타 — 경계 ts(02-01 00:00:00 KST)는 --since 2026-02-01 에 들고 --until 2026-02-01 에서 빠진다
_rc=$(bmj --since 2026-02-01); _v=$(bmq "(r['total']['allowed'], r['total']['bypassed'], r['skipped']['outOfRange'])")
[ "$_v" = "(2, 3, 4)" ] && ok "BM6a: --since 2026-02-01 — 경계 ts 포함(통과 2·우회 3) · 기간 밖 4" || ng "BM6a: --since 경계가 다르다 ($_v)" "(2, 3, 4)"
_rc=$(bmj --until 2026-02-01); _v=$(bmq "(r['total']['allowed'], r['total']['bypassed'], r['skipped']['outOfRange'])")
[ "$_v" = "(3, 1, 11)" ] && ok "BM6b: --until 2026-02-01 — 경계 ts 제외(통과 3·우회 1) · 기간 밖 11" || ng "BM6b: --until 경계가 다르다 ($_v)" "(3, 1, 11)"
_rc=$(bm --since 2026-13-01); [ "$_rc" = 2 ] && ok "BM6c: 날짜 형식이 틀리면 rc=2" || ng "BM6c: 틀린 날짜의 rc 가 $_rc" "2"

# BM7: --max-rate — 초과면 rc=1 과 마지막 줄 · 이하(같음 포함)면 rc=0 · 주지 않으면 rc=0
_rc=$(bm --max-rate 0.4); _last=$(tail -1 "$BMR/out.txt")
[ "$_rc" = 1 ] && [ "$_last" = "우회율 초과: 44.4% > 40.0%" ] && ok "BM7a: 우회율 44.4% > 40.0% — rc=1 · 마지막 줄 '$_last'" \
  || ng "BM7a: 초과 처리가 다르다 (rc=$_rc · 마지막 줄 '$_last')" "rc=1 · 우회율 초과: 44.4% > 40.0%"
_rc=$(bm --max-rate 0.5); _n=$(grep -c '우회율 초과' "$BMR/out.txt")
[ "$_rc" = 0 ] && [ "$_n" = 0 ] && ok "BM7b: 우회율 44.4% <= 50.0% — rc=0 · 초과 줄 없음" || ng "BM7b: 미만인데 rc=$_rc · 초과 줄 $_n" "rc=0 · 초과 줄 0"
_rc=$(bm --until 2026-02-01 --max-rate 0.25); _n=$(grep -c '우회율 초과' "$BMR/out.txt")
[ "$_rc" = 0 ] && [ "$_n" = 0 ] && ok "BM7c: 우회율이 한도와 같으면(25.0% = 25.0%) 초과가 아니다 — rc=0" || ng "BM7c: 같은 값인데 rc=$_rc · 초과 줄 $_n" "rc=0"
_rc=$(bm); [ "$_rc" = 0 ] && ok "BM7d: --max-rate 를 주지 않으면 rc=0" || ng "BM7d: 한도 없는데 rc=$_rc" "0"
_rc=$(bm --max-rate 1.5); [ "$_rc" = 2 ] && ok "BM7e: --max-rate 가 0~1 밖이면 rc=2" || ng "BM7e: 범위 밖 한도의 rc 가 $_rc" "2"

# BM8: 로그를 못 읽으면 rc=2
_rc=$(python3 "$BM" --log "$BMR/없는-로그.jsonl" >/dev/null 2>&1; echo $?)
[ "$_rc" = 2 ] && ok "BM8: 없는 로그는 rc=2" || ng "BM8: 없는 로그의 rc 가 $_rc" "2"

# BM9: 출력 첫 줄이 분모 설명이다(판정 무개입 도구 — 분모는 숫자와 함께 나온다)
_bm=$(bm); _first=$(head -1 "$BMR/out.txt")
case "$_first" in "훅 결정 = verify allowed(기록 확인 통과) + hook bypassed(사유 붙은 우회). 거부"*"시도마다 센다") ok "BM9: 첫 줄이 분모 설명이다" ;;
  *) ng "BM9: 첫 줄이 분모 설명이 아니다 ($_first)" "훅 결정 = …" ;; esac

# BM10: 시각으로 못 바꾸는 ts(NaN·Infinity·범위 밖 큰 수)는 예외로 끝나지 않고 깨진 줄로 건너뛴다 — rc=1(우회율 초과)과 섞이지 않는다
printf '%s\n' '{"ts": NaN, "event": "hook", "outcome": "bypassed", "kind": "commit", "repo": "/tmp/x/repo-a", "reason": "nan case"}' \
  '{"ts": Infinity, "event": "hook", "outcome": "bypassed", "kind": "commit", "repo": "/tmp/x/repo-a", "reason": "inf case"}' \
  '{"ts": 1e30, "event": "hook", "outcome": "bypassed", "kind": "pr", "repo": "/tmp/x/repo-a", "reason": "big case"}' \
  '{"ts": 1767225600, "event": "verify", "outcome": "allowed", "kind": "commit", "repo": "/tmp/x/repo-a"}' > "$BMR/bad-ts.jsonl"
_rc=$(python3 "$BM" --log "$BMR/bad-ts.jsonl" --json --max-rate 0.5 >"$BMR/out.json" 2>"$BMR/err"; echo $?)
_v=$(bmq "(r['skipped']['malformed'], r['total']['allowed'], r['total']['bypassed'])")
[ "$_rc" = 0 ] && [ "$_v" = "(3, 1, 0)" ] \
  && ok "BM10: NaN·Infinity·1e30 ts 는 깨진 줄 3 으로 건너뛰고 rc=0(통과 1·우회 0)" \
  || ng "BM10: 잘못된 ts 처리가 다르다 (rc=$_rc · $_v)$(_diag "$BMR/err")" "rc=0 · (3, 1, 0)"
