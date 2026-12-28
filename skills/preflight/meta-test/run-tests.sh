#!/bin/bash
# meta-test — 결정론 테스트 실행(run-tests.sh start|wait). 아직 게이트에 잇지 않았다 — 실행기 자신의 판정·입출력만 본다.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·$T 를 쓴다. 순서의 정본은 meta-test.sh 머리말이다.
# 근거는 DECISIONS.md 2026-12-01 「결정론 테스트 실행 — start/wait」.

echo "== 결정론 테스트 실행 (run-tests.sh) =="
RT="$HOME/.claude/skills/preflight/run-tests.sh"
RTS="$HOME/.claude/skills/preflight/snapshot.sh"
RTW="$T/rtw"; rm -rf "$RTW"; mkdir -p "$RTW/tmp"
# 스냅숏(pf-snap.*)은 $T 아래에 만든다 — 스위트가 끝나면 함께 지워진다.
export RT_TMP="$RTW/tmp"

# 시작 → 끝 줄이 나올 때까지 wait. stdout: 마지막 wait 출력 전체. 인자: <repo> <분류> <스냅숏 파일> [env …]
_rt_run(){ local r="$1" c="$2" s="$3" n i o; shift 3
  n=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runNonce"])' "$c")
  env "$@" bash "$RT" start "$r" "$n" --snapshots="$s" --classify="$c" >"$RTW/start.out" 2>"$RTW/start.err" || { echo "start-rc=$?"; return; }
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    o=$(PF_WAIT=10 bash "$RT" wait "$r" "$n" 2>>"$RTW/wait.err")
    case "$o" in *pf-tests-done*) printf '%s\n' "$o"; return ;; esac
  done
  printf '%s\n' "$o"; }
_rt_tail(){ printf '%s\n' "$1" | tail -1; }
_rt_result(){ printf '%s/claude-preflight.tests/%s/result.json' "$(cd "$1" && cd "$(git rev-parse --git-common-dir)" && pwd -P)" \
  "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runNonce"])' "$2")"; }
_rt_q(){ python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print($2)" "$1" 2>"$T/py.err"; }

# 스냅숏 만들기: <repo> <트리-ish> → path\ttree
_rt_snap(){ TMPDIR="$RT_TMP" bash "$RTS" create "$1" "$2" 2>>"$RTW/snap.err" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["path"] + "\t" + d["tree"])'; }
# 합성 분류 + 스냅숏 파일. 인자: <dir> <repo> <laneMeta test-runner JSON> [mutation=1] [기준선 커밋]
# 분류 모양은 classify.sh 출력의 부분집합이다(runNonce·snapshot·selected·laneMeta·repo) — 실행기가 읽는 키만 둔다.
_rt_synth(){ local d="$1" r="$2" tm="$3" mu="${4:-}" bl="${5:-}" tp mp bp
  tp=$(_rt_snap "$r" HEAD); [ -z "$mu" ] || mp=$(_rt_snap "$r" HEAD); [ -z "$bl" ] || bp=$(_rt_snap "$r" "$bl")
  python3 - "$d" "$r" "$tm" "$tp" "${mp:-}" "$bl" "${bp:-}" <<'PY'
import json, os, sys
d, r, tm, tp, mp, bl, bp = sys.argv[1:8]
tm = json.loads(tm)
path, tree = tp.split('\t')
nonce = os.urandom(6).hex()
cls = {'runNonce': nonce, 'repo': r, 'mode': 'commit',
       'snapshot': {'tree': tree, 'checkout': True, 'baseline': bl or None, 'mutation': bool(mp), 'token': '<스냅숏>'},
       'selected': {'test-runner': tm.pop('_files', [])}, 'laneMeta': {'test-runner': tm}}
snaps = {'target': {'path': path, 'tree': tree, 'runNonce': nonce}}
if mp:
    p2, t2 = mp.split('\t')
    snaps['mutation'] = {'path': p2, 'tree': t2, 'runNonce': nonce}
if bp:
    p3, t3 = bp.split('\t')
    snaps['baseline'] = {'path': p3, 'tree': t3, 'runNonce': nonce}
json.dump(cls, open(os.path.join(d, 'cls.json'), 'w'), ensure_ascii=False)
json.dump({'snapshots': snaps}, open(os.path.join(d, 'snaps.json'), 'w'), ensure_ascii=False)
PY
}
# 합성 픽스처 레포 하나 — 파일 하나와 커밋 하나. 인자: <dir> [package.json 내용]
_rt_repo(){ mkdir -p "$1"; git -C "$1" init -q -b main; git -C "$1" config user.email t@t; git -C "$1" config user.name t
  echo alpha > "$1/m.txt"; [ -z "${2:-}" ] || printf '%s\n' "$2" > "$1/package.json"
  git -C "$1" add -A; git -C "$1" "$G" -qm init; }
_rt_repo "$RTW/s"

# ── 픽스처(meta-test/fixtures/run-tests — 옛 flip 측정 입력) — 실제 분류(classify.sh, pr)와 prepare 의 스냅숏 함수로 만든다.
#  기준선(develop)에 이미 실패하는 테스트가 하나 있다. clean 은 새로 깨는 것이 없고, regress 는 통과하던 둘을 깬다.
_rt_node(){ local n="$1" o="$RTW/$1"
  bash "$MT_DIR/meta-test/fixtures/run-tests/$n.sh" "$o" >"$RTW/$n.mk" 2>&1 || { echo "fixture-failed"; return; }
  PF_OVERLAY_DIR="$o/overlay" PF_LOG="$T/rt-pf.jsonl" VAULT_EXEMPT="$n/origin" "$CL" "$o/r" pr --body-file="$o/body.md" \
    >"$o/cls.json" 2>"$o/cls.err" || { echo "classify-failed"; return; }
  TMPDIR="$RT_TMP" bash "$HOME/.claude/skills/preflight/preflight-run.sh" snapshots "$o/r" "$o/cls.json" >"$o/snaps.json" 2>"$o/snaps.err" \
    || { echo "snapshots-failed"; return; }
  _rt_run "$o/r" "$o/cls.json" "$o/snaps.json"; }

# RT1 — 기준선에서 이미 깨진 테스트만 실패하면 PASS 이고, 그 실패는 preexisting-failure(blocking=false)로 남는다
_rt1=$(_rt_node node-baseline-broken-clean)
_rt1f=$(_rt_result "$RTW/node-baseline-broken-clean/r" "$RTW/node-baseline-broken-clean/cls.json")
_rt1q=$(_rt_q "$_rt1f" '[(f["rule"], f["file"], f["blocking"]) for f in d["findings"]], d["suites"][0]["baseline"]["exit"]')
case "$(_rt_tail "$_rt1")" in "pf-tests-done nonce="*" status=PASS exit=0 sha256="*) ok "RT1: 기준선에서만 깨진 테스트는 PASS 다 (preexisting 으로 남는다)";;
  *) ng "RT1: 기준선 실패를 새 실패로 본다 ($(_rt_tail "$_rt1"))$(_diag "$RTW/start.err")" "status=PASS";; esac
[ "$_rt1q" = "[('preexisting-failure', 'test/slugify.test.js', False)] 1" ] \
  && ok "RT1: 기준선 실패는 preexisting-failure · blocking=false 지적 하나로 남고, 기준선 실행 종료코드가 기록된다" \
  || ng "RT1: 기존 실패의 기록이 다르다 ($_rt1q)$(_diag "$T/py.err")" "[('preexisting-failure', 'test/slugify.test.js', False)] 1"

# RT2 — 통과하던 테스트가 새로 깨지면 FAIL(new-test-failure, 테스트 파일 하나에 지적 하나)
_rt2=$(_rt_node node-baseline-broken-regress)
RT2D="$RTW/node-baseline-broken-regress"
_rt2f=$(_rt_result "$RT2D/r" "$RT2D/cls.json")
_rt2q=$(_rt_q "$_rt2f" 'sorted((f["rule"], f["blocking"]) for f in d["findings"]), d["findings"][0]["file"] if d["findings"] else None')
case "$(_rt_tail "$_rt2")" in *" status=FAIL exit=1 "*) ok "RT2: 기준선에서 통과하던 테스트가 깨지면 FAIL";;
  *) ng "RT2: 새로 깨진 테스트를 통과시킨다 ($(_rt_tail "$_rt2"))$(_diag "$RTW/start.err")" "status=FAIL";; esac
[ "$_rt2q" = "[('new-test-failure', True), ('preexisting-failure', False)] test/slugify.test.js" ] \
  && ok "RT2: 새 실패는 new-test-failure(blocking), 기존 실패는 preexisting-failure 로 갈린다" \
  || ng "RT2: 차집합이 다르다 ($_rt2q)$(_diag "$T/py.err")" "new-test-failure·preexisting-failure, test/slugify.test.js"

# RT3 — wait 는 멱등이고 2KB 미만이며, 다이제스트 줄의 sha256 이 결과 파일의 sha256 이다
_rt3a=$(PF_WAIT=1 bash "$RT" wait "$RT2D/r" "$(_rt_q "$RT2D/cls.json" 'd["runNonce"]')"); _rt3rc=$?
_rt3b=$(PF_WAIT=1 bash "$RT" wait "$RT2D/r" "$(_rt_q "$RT2D/cls.json" 'd["runNonce"]')")
_rt3sha=$(shasum -a 256 "$_rt2f" | cut -d' ' -f1)
[ "$_rt3a" = "$_rt3b" ] && [ "$_rt3a" = "$_rt2" ] && [ "$_rt3rc" = 0 ] \
  && ok "RT3: wait 를 거듭 불러도 같은 출력이다 (종료코드 0)" || ng "RT3: wait 출력이 호출마다 다르다 (rc=$_rt3rc)" "같은 출력"
[ "$(printf '%s\n' "$_rt3a" | wc -c | tr -d ' ')" -lt 2048 ] && [ "$(_rt_tail "$_rt3a" | sed -n 's/.* sha256=//p')" = "$_rt3sha" ] \
  && [ "$(printf '%s\n' "$_rt3a" | grep -c '^pf-tests-done ')" = 1 ] \
  && ok "RT3: wait 출력은 2KB 미만, 다이제스트 줄 하나가 마지막이고 그 sha256 은 result.json 의 sha256 이다" \
  || ng "RT3: 다이제스트가 어긋난다 ($(printf '%s\n' "$_rt3a" | wc -c | tr -d ' ')B, $(_rt_tail "$_rt3a") vs $_rt3sha)" "<2048B · sha 일치"
# 지적이 많아 요약이 넘칠 때도 2KB 미만이고 다이제스트 줄이 남는다 — 테스트 파일 40개가 각각 새로 깨진다(파일마다 지적 하나)
_rt_repo "$RTW/many"; mkdir -p "$RTW/many/test"
for _i in $(seq -w 1 40); do
  printf "const test = require('node:test');\ntest('long failing case number %s with a deliberately verbose name to fill the summary line', () => { throw new Error('x'); });\n" "$_i" > "$RTW/many/test/t$_i.test.js"
done
git -C "$RTW/many" add -A; git -C "$RTW/many" "$G" -qm many
mkdir -p "$RTW/manyc"
_rt_synth "$RTW/manyc" "$RTW/many" '{"tscOnly": true, "eslintConfig": false, "_files": ["test/t01.test.js"], "suites": [{"name": "node-test", "marker": "node --test", "cmd": "cd <스냅숏> && node --test", "why": ["test/t01.test.js"]}]}'
_rt3c=$(_rt_run "$RTW/many" "$RTW/manyc/cls.json" "$RTW/manyc/snaps.json")
_rt3cf=$(_rt_result "$RTW/many" "$RTW/manyc/cls.json")
[ "$(printf '%s\n' "$_rt3c" | wc -c | tr -d ' ')" -lt 2048 ] && [ "$(_rt_q "$_rt3cf" 'len(d["findings"])')" = 40 ] \
  && case "$_rt3c" in *"- … 외 "*"건 (result.json)"*) true;; *) false;; esac \
  && [ "$(_rt_tail "$_rt3c" | sed -n 's/.* sha256=//p')" = "$(shasum -a 256 "$_rt3cf" | cut -d' ' -f1)" ] \
  && ok "RT3: 지적 40건이어도 wait 출력은 2KB 미만으로 줄이고(남은 수를 적는다) 다이제스트 줄이 마지막이다" \
  || ng "RT3: 넘치는 요약을 줄이지 못했다 ($(printf '%s\n' "$_rt3c" | wc -c | tr -d ' ')B, 지적 $(_rt_q "$_rt3cf" 'len(d["findings"])'))" "<2048B · 지적 40 · '외 N건' · sha 일치"

# RT4 — 같은 nonce 의 start 는 다시 띄우지 않는다
_rt4pid=$(cat "$(dirname "$_rt2f")/worker.pid")
_rt4=$(bash "$RT" start "$RT2D/r" "$(_rt_q "$RT2D/cls.json" 'd["runNonce"]')" --snapshots="$RT2D/snaps.json" --classify="$RT2D/cls.json"); _rt4rc=$?
case "$_rt4" in *" already=1") [ "$_rt4rc" = 0 ] && [ "$(cat "$(dirname "$_rt2f")/worker.pid")" = "$_rt4pid" ] && [ "$(shasum -a 256 "$_rt2f" | cut -d' ' -f1)" = "$_rt3sha" ] \
  && ok "RT4: 이미 시작된 nonce 는 다시 띄우지 않는다 (일꾼·결과 그대로)" || ng "RT4: 중복 start 가 일꾼이나 결과를 바꿨다" "pid·sha 그대로";;
  *) ng "RT4: 중복 start 를 알리지 않는다 ($_rt4, rc=$_rt4rc)" "already=1";; esac

# RT5 — 같은 스냅숏·분류를 다시 돌리면 같은 result.json 이다(VOLATILE 필드만 뺀다 — 시각·소요·로그 해시)
_rt5prev="$RTW/rt5-first.json"; cp "$_rt2f" "$_rt5prev"
rm -rf "$(dirname "$_rt2f")"
_rt5=$(_rt_run "$RT2D/r" "$RT2D/cls.json" "$RT2D/snaps.json")
_rt5eq=$(python3 - "$_rt5prev" "$_rt2f" <<'PY' 2>"$T/py.err"
import json, sys
V = ('startedAt', 'finishedAt', 'durationMs', 'logSha256', 'lockWaitMs', 'baselineLockWaitMs')
def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if k not in V}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x
a, b = (strip(json.load(open(p))) for p in sys.argv[1:3])
print(a == b and bool(a.get('findings')))
PY
)
[ "$_rt5eq" = True ] && ok "RT5: 같은 스냅숏·분류를 다시 돌린 result.json 이 시각 필드 밖에서 같다" \
  || ng "RT5: 다시 돌린 결과가 다르다 ($_rt5eq)$(_diag "$T/py.err")" "True"

# RT6 — meta-test 격리 줄: 스냅숏이면 통과, 다른 경로면 FAIL(not-verified), 요약 줄이 없으면 FAIL
_rt_mt(){ local d="$RTW/mt-$1"; mkdir -p "$d"
  _rt_synth "$d" "$RTW/s" "$(python3 -c 'import json,sys; print(json.dumps({"tscOnly": True, "eslintConfig": False, "_files": ["skills/x.sh"],
    "suites": [{"name": "meta-test", "marker": "meta-test-isolated.sh", "cmd": sys.argv[1], "why": ["skills/x.sh"]}]}))' "$2")"
  _rt_run "$RTW/s" "$d/cls.json" "$d/snaps.json"; }
_rt6ok=$(_rt_mt ok 'cd <스냅숏> && echo "== 격리 실행: 설치본 = $(pwd -P) (임시 HOME /x)" && echo "  ✅ 하나" && echo "  통과 1 / 실패 0"')
_rt6bad=$(_rt_mt bad 'cd <스냅숏> && echo "== 격리 실행: 설치본 = /elsewhere/engine (임시 HOME /x)" && echo "  ✅ 하나" && echo "  통과 1 / 실패 0"')
_rt6none=$(_rt_mt none 'cd <스냅숏> && echo "== 격리 실행: 설치본 = $(pwd -P) (임시 HOME /x)" && echo "  ✅ 하나"')
case "$(_rt_tail "$_rt6ok")|$(_rt_tail "$_rt6bad")|$(_rt_tail "$_rt6none")" in
  *status=PASS*"|"*status=FAIL*"|"*status=FAIL*) ok "RT6: meta-test 격리 줄이 스냅숏이면 PASS, 다른 설치본이면 FAIL, 요약 줄이 없으면 FAIL";;
  *) ng "RT6: 격리 줄·요약 줄 판정이 다르다 [$(_rt_tail "$_rt6ok") | $(_rt_tail "$_rt6bad") | $(_rt_tail "$_rt6none")]" "PASS | FAIL | FAIL";; esac
# 스크립트 경로가 없는 명령이라 지적의 file 은 marker 다
case "$_rt6bad|$_rt6none" in *"not-verified meta-test-isolated.sh"*"검사한 설치본이 스냅숏이 아니다"*"|"*"not-verified meta-test-isolated.sh"*"요약 줄"*)
  ok "RT6: 두 실패 모두 not-verified 이고 사유가 다르다";;
  *) ng "RT6: 격리·요약 실패의 지적이 다르다" "not-verified · 설치본 / 요약 줄";; esac

# RT7 — 환경 원인(pytest 없음)·0개 실행은 FAIL 이고 suite 의 reason 이 env · zero-tests 다
# python3 를 가로채 pytest 만 없는 것처럼 만든다 — 실행기 자신(python3)은 진짜로 돈다
mkdir -p "$RTW/shim"
printf '#!/bin/sh\ncase "$*" in *"-m pytest"*) echo "python3: No module named pytest" >&2; exit 1;; esac\nexec %s "$@"\n' "$(command -v python3)" > "$RTW/shim/python3"
chmod +x "$RTW/shim/python3"
_rt_py(){ local d="$RTW/py-$1"; mkdir -p "$d"
  _rt_synth "$d" "$RTW/s" "$(python3 -c 'import json,sys; print(json.dumps({"tscOnly": True, "eslintConfig": False, "_files": ["m.py"],
    "suites": [{"name": "python-tests", "marker": sys.argv[1], "cmd": "cd <스냅숏> && " + sys.argv[1], "why": ["m.py"]}]}))' "$2")"
  shift 2; _rt_run "$RTW/s" "$d/cls.json" "$d/snaps.json" "$@"; }
_rt7a=$(_rt_py env 'python3 -B -m pytest -q -o cache_dir=$(mktemp -d) .' PATH="$RTW/shim:$PATH")
_rt7b=$(_rt_py zero "python3 -B -m unittest discover -s . -p 'test_*.py'")
_rt7r=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/py-env/cls.json")" 'd["suites"][0].get("reason")')/$(_rt_q "$(_rt_result "$RTW/s" "$RTW/py-zero/cls.json")" 'd["suites"][0].get("reason")')
case "$(_rt_tail "$_rt7a")|$(_rt_tail "$_rt7b")|$_rt7r" in *status=FAIL*"|"*status=FAIL*"|env/zero-tests")
  ok "RT7: pytest 없음은 env, 0개 실행은 zero-tests 로 FAIL";;
  *) ng "RT7: 환경 원인·0개 실행 판정이 다르다 [$(_rt_tail "$_rt7a") | $(_rt_tail "$_rt7b") | $_rt7r]" "FAIL | FAIL | env/zero-tests";; esac

# RT8 — 시간 한도(PF_TEST_DEADLINE)를 넘기면 남은 실행을 끝내고 not-verified FAIL
mkdir -p "$RTW/dl"
_rt_synth "$RTW/dl" "$RTW/s" '{"tscOnly": true, "eslintConfig": false, "_files": ["x.sh"], "suites": [{"name": "slow", "marker": "sleep", "cmd": "cd <스냅숏> && sleep 30 && echo rt8-slow-done", "why": ["x.sh"]}]}'
_rt8t0=$(date +%s)
_rt8=$(_rt_run "$RTW/s" "$RTW/dl/cls.json" "$RTW/dl/snaps.json" PF_TEST_DEADLINE=2)
_rt8dt=$(( $(date +%s) - _rt8t0 ))
case "$(_rt_tail "$_rt8")" in *status=FAIL*) case "$_rt8" in *"not-verified sleep"*"시간 한도"*) [ "$_rt8dt" -lt 25 ] \
  && ok "RT8: 시간 한도를 넘긴 실행은 끝내고 not-verified FAIL (${_rt8dt}초)" || ng "RT8: 시간 한도 뒤에도 기다렸다 (${_rt8dt}초)" "<25초";;
  *) ng "RT8: 시간 초과 지적이 다르다" "not-verified · 시간 한도";; esac;;
  *) ng "RT8: 시간 한도를 넘긴 실행이 FAIL 이 아니다 ($(_rt_tail "$_rt8"))" "status=FAIL";; esac

# RT9 — mutate.sh: exit 1(닫히지 않은 참조)은 판정을 바꾸지 않고 tested[] 만 채운다, exit 2 는 FAIL
_rt_mu(){ local d="$RTW/mu-$1" man="$2"; mkdir -p "$d"
  _rt_synth "$d" "$RTW/s" "$(python3 -c 'import json,sys; print(json.dumps({"tscOnly": True, "eslintConfig": False, "_files": ["m.txt"],
    "mutations": {"path": sys.argv[2], "refs": ["R1/test#1"], "cmd": "x"},
    "suites": [{"name": "mutation", "marker": "mutate.sh", "why": ["R1/test#1"],
                "cmd": "bash " + sys.argv[1] + " --origin " + sys.argv[3] + " " + sys.argv[2] + " <격리 worktree>"}]}))' \
    "$HOME/.claude/skills/preflight/mutate.sh" "$man" "$RTW/s")" 1
  _rt_run "$RTW/s" "$d/cls.json" "$d/snaps.json"; }
printf '{"planId":"p","cmd":"true","mutations":[{"name":"m1","refs":["R1/test#1"],"patches":[{"file":"m.txt","find":"alpha","replace":"beta"}]}]}\n' > "$RTW/mu-survive.json"
_rt9a=$(_rt_mu survive "$RTW/mu-survive.json")
_rt9b=$(_rt_mu missing "$RTW/mu-no-such-manifest.json")
_rt9q=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/mu-survive/cls.json")" 'd["mutations"]["exit"], [(t["ref"], t["ran"], t["passed"]) for t in d["mutations"]["tested"]]')
case "$(_rt_tail "$_rt9a")|$(_rt_tail "$_rt9b")" in *status=PASS*"|"*status=FAIL*) ok "RT9: mutate.sh exit 1 은 판정에 영향이 없고 exit 2 는 FAIL";;
  *) ng "RT9: 변이 하네스 종료코드 처리가 다르다 [$(_rt_tail "$_rt9a") | $(_rt_tail "$_rt9b")]" "PASS | FAIL";; esac
[ "$_rt9q" = "1 [('R1/test#1', True, False)]" ] && ok "RT9: 살아남은 변이는 tested[] 에 ran=true·passed=false 로 옮겨진다" \
  || ng "RT9: tested[] 가 다르다 ($_rt9q)$(_diag "$T/py.err")" "1 [('R1/test#1', True, False)]"

# RT10 — 러너를 정하지 못하면 FALLBACK(에이전트 폴백 신호)이고 runner.kind 가 undetermined 다
_rt_repo "$RTW/fb" '{"name":"x","scripts":{"test":"mocha"}}'
mkdir -p "$RTW/fbc"
_rt_synth "$RTW/fbc" "$RTW/fb" '{"tscOnly": false, "eslintConfig": false, "_files": ["src/a.js"]}'
_rt10=$(_rt_run "$RTW/fb" "$RTW/fbc/cls.json" "$RTW/fbc/snaps.json")
case "$(_rt_tail "$_rt10")|$(_rt_q "$(_rt_result "$RTW/fb" "$RTW/fbc/cls.json")" 'd["runner"]["kind"]')" in
  *" status=FALLBACK exit=1 "*"|undetermined") ok "RT10: 러너를 정하지 못하면 FALLBACK 이다 (FAIL 이 아니다)";;
  *) ng "RT10: 러너 미정 판정이 다르다 ($(_rt_tail "$_rt10"))" "status=FALLBACK · undetermined";; esac

# RT11 — 시작하지 않은 nonce 의 wait 는 인자 오류(2), 시작했으면 끝나기 전엔 pending 한 줄(0)
PF_WAIT=0 bash "$RT" wait "$RTW/s" ffffffffffff >/dev/null 2>&1; _rt11a=$?
mkdir -p "$RTW/pd"
_rt_synth "$RTW/pd" "$RTW/s" '{"tscOnly": true, "eslintConfig": false, "_files": ["x.sh"], "suites": [{"name": "slow", "marker": "sleep", "cmd": "sleep 5", "why": ["x.sh"]}]}'
_rt11n=$(_rt_q "$RTW/pd/cls.json" 'd["runNonce"]')
bash "$RT" start "$RTW/s" "$_rt11n" --snapshots="$RTW/pd/snaps.json" --classify="$RTW/pd/cls.json" >/dev/null 2>&1
_rt11b=$(PF_WAIT=0 bash "$RT" wait "$RTW/s" "$_rt11n"); _rt11rc=$?
[ "$_rt11a" = 2 ] && [ "$_rt11b" = "pf-tests-pending nonce=$_rt11n" ] && [ "$_rt11rc" = 0 ] \
  && ok "RT11: 끝나기 전 wait 는 pending 한 줄·종료코드 0, 시작하지 않은 nonce 는 인자 오류(2)" \
  || ng "RT11: wait 의 미완·미시작 응답이 다르다 (미시작 rc=$_rt11a, '$_rt11b' rc=$_rt11rc)" "2 · pending · 0"

# RT12 — start 가 결과 디렉터리를 만든 뒤 일꾼을 못 띄우면 「이미 시작됨·pending」에 묶이지 않는다
mkdir -p "$RTW/st"
_rt_synth "$RTW/st" "$RTW/s" '{"tscOnly": true, "eslintConfig": false, "_files": ["x.sh"], "suites": [{"name": "quick", "marker": "true", "cmd": "true", "why": ["x.sh"]}]}'
_rt12n=$(_rt_q "$RTW/st/cls.json" 'd["runNonce"]'); _rt12d="$(dirname "$(_rt_result "$RTW/s" "$RTW/st/cls.json")")"
# (a) 형식이 틀린 PF_TEST_DEADLINE 은 mkdir 앞에서 거부한다(인자 오류 2, 디렉터리 없음) — 고친 값으로 다시 부르면 정상 시작이다
PF_TEST_DEADLINE=30m bash "$RT" start "$RTW/s" "$_rt12n" --snapshots="$RTW/st/snaps.json" --classify="$RTW/st/cls.json" >/dev/null 2>"$RTW/st.err"; _rt12a=$?
[ "$_rt12a" = 2 ] && [ ! -e "$_rt12d" ] && ok "RT12: 틀린 PF_TEST_DEADLINE 은 결과 디렉터리를 만들기 전에 거부한다 (exit 2)" \
  || ng "RT12: 틀린 PF_TEST_DEADLINE 이 디렉터리를 남긴다 (rc=$_rt12a, 디렉터리 $( [ -e "$_rt12d" ] && echo 있음 || echo 없음))$(_diag "$RTW/st.err")" "exit 2 · 디렉터리 없음"
_rt12b=$(_rt_run "$RTW/s" "$RTW/st/cls.json" "$RTW/st/snaps.json")
case "$(_rt_tail "$_rt12b")" in *" status=PASS "*) ok "RT12: 거부 뒤 같은 nonce 의 start 는 이미 시작됨이 아니라 정상 실행이다";;
  *) ng "RT12: 거부 뒤 start 가 정상 실행되지 않는다 ($(_rt_tail "$_rt12b"))" "status=PASS";; esac
# (b) mkdir 뒤 실패(주입) — start 는 1 로 끝나고 그 자리에 FAIL 결과를 남겨 wait 가 바로 끝난다
mkdir -p "$RTW/st2"
_rt_synth "$RTW/st2" "$RTW/s" '{"tscOnly": true, "eslintConfig": false, "_files": ["x.sh"], "suites": [{"name": "quick", "marker": "true", "cmd": "true", "why": ["x.sh"]}]}'
_rt12n2=$(_rt_q "$RTW/st2/cls.json" 'd["runNonce"]')
PF_RT_FAIL_AFTER_MKDIR=1 bash "$RT" start "$RTW/s" "$_rt12n2" --snapshots="$RTW/st2/snaps.json" --classify="$RTW/st2/cls.json" >/dev/null 2>&1; _rt12c=$?
_rt12w=$(PF_WAIT=2 bash "$RT" wait "$RTW/s" "$_rt12n2")
case "$_rt12c|$(_rt_tail "$_rt12w")" in "1|pf-tests-done nonce=$_rt12n2 status=FAIL exit=1 "*) ok "RT12: mkdir 뒤 일꾼을 못 띄우면 start 가 1 로 끝나고 wait 는 pending 이 아니라 FAIL 로 끝난다";;
  *) ng "RT12: mkdir 뒤 실패가 pending 에 묶인다 (rc=$_rt12c, $(_rt_tail "$_rt12w"))" "1 · status=FAIL";; esac
# (c) start 가 결과도 pid 도 못 남기고 죽은 디렉터리(SIGKILL 흉내) — START_GRACE 안에서는 pending, 지나면 FAIL 결과
_rt12o="$(dirname "$_rt12d")/abcdef012345"; mkdir -p "$_rt12o"
_rt12p=$(PF_WAIT=0 bash "$RT" wait "$RTW/s" abcdef012345)
sleep 2
_rt12q=$(PF_START_GRACE=1 PF_WAIT=1 bash "$RT" wait "$RTW/s" abcdef012345)
case "$_rt12p|$(_rt_tail "$_rt12q")" in "pf-tests-pending nonce=abcdef012345|pf-tests-done nonce=abcdef012345 status=FAIL exit=1 "*)
  ok "RT12: pid 없는 결과 디렉터리는 START_GRACE 동안 pending, 지나면 죽은 start 로 보고 FAIL 로 끝난다";;
  *) ng "RT12: 죽은 start 의 디렉터리 처리가 다르다 [$_rt12p | $(_rt_tail "$_rt12q")]" "pending | status=FAIL";; esac

# RT13 — 기준선이 실패 이름 없이 실패하면(크래시 exit 134) 대상의 오류를 새 blocking 으로 세지 않고 not-verified 로 둔다.
#  대조군: 기준선이 같은 오류를 파싱 가능하게 내면 preexisting 으로 PASS. tsc 바이너리는 원본 레포의 node_modules(미추적)에 둔 흉내다.
_rt_repo "$RTW/ts" '{"name":"x","scripts":{}}'
printf '{"compilerOptions":{}}\n' > "$RTW/ts/tsconfig.json"; mkdir -p "$RTW/ts/src"; echo 'export const a: number = 1;' > "$RTW/ts/src/a.ts"
git -C "$RTW/ts" add tsconfig.json src/a.ts; git -C "$RTW/ts" "$G" -qm base; _rt13b=$(git -C "$RTW/ts" rev-parse HEAD)
echo t > "$RTW/ts/target.marker"; git -C "$RTW/ts" add target.marker; git -C "$RTW/ts" "$G" -qm target
mkdir -p "$RTW/ts/node_modules/.bin"
cat > "$RTW/ts/node_modules/.bin/tsc" <<'SH'
#!/bin/sh
# 대상: 오류 하나. 기준선: 레포의 mode 파일이 crash 면 이름 없이 죽고, same 이면 같은 오류
mode=$(cat "$(dirname "$0")/../../mode" 2>/dev/null)
if [ -f target.marker ] || [ "$mode" = same ]; then echo "src/a.ts(1,1): error TS2322: Type mismatch."; exit 2; fi
echo "Abort trap: 6" >&2; exit 134
SH
cat > "$RTW/ts/node_modules/.bin/eslint" <<'SH'
#!/bin/sh
# exit 1 인데 error 0개 — 결과 파일은 빈 배열
while [ $# -gt 0 ]; do [ "$1" = -o ] && { echo '[]' > "$2"; shift; }; shift; done
exit 1
SH
chmod +x "$RTW/ts/node_modules/.bin/tsc" "$RTW/ts/node_modules/.bin/eslint"
_rt_ts(){ local d="$RTW/ts-$1"; mkdir -p "$d"; echo "$2" > "$RTW/ts/mode"
  _rt_synth "$d" "$RTW/ts" "$3" "" "$_rt13b"; _rt_run "$RTW/ts" "$d/cls.json" "$d/snaps.json" >/dev/null
  _rt_q "$(_rt_result "$RTW/ts" "$d/cls.json")" 'd["status"], sorted((f["rule"], f["blocking"]) for f in d["findings"])'; }
_rt13x=$(_rt_ts crash crash '{"tscOnly": true, "eslintConfig": false, "_files": ["src/a.ts"]}')
_rt13y=$(_rt_ts same same '{"tscOnly": true, "eslintConfig": false, "_files": ["src/a.ts"]}')
[ "$_rt13x" = "FAIL [('not-verified', True)]" ] && [ "$_rt13y" = "PASS [('preexisting-failure', False)]" ] \
  && ok "RT13: 기준선 tsc 가 이름 없이 죽으면 not-verified(새 type-error 아님), 같은 오류를 내면 preexisting 으로 PASS" \
  || ng "RT13: 기준선 크래시 판정이 다르다 [$_rt13x | $_rt13y]$(_diag "$T/py.err")" "FAIL not-verified | PASS preexisting"
_rt13z=$(_rt_ts lint same '{"tscOnly": true, "eslintConfig": true, "_files": ["src/a.ts"]}')
[ "$_rt13z" = "FAIL [('not-verified', True), ('preexisting-failure', False)]" ] \
  && ok "RT13: eslint 가 exit 1 인데 error 0개면 통과가 아니라 not-verified 다" \
  || ng "RT13: eslint 실패를 error 0개로 읽는다 ($_rt13z)$(_diag "$T/py.err")" "FAIL [not-verified, preexisting]"

# RT14 — 옛 flip 측정 입력(test-runner 에이전트 판정을 재던 node-*·overlay-hooks-*)을 결정론 실행기 판정으로 고정한다.
#  test-runner 는 run-tests.sh 가 판정하므로 흔들림을 잴 대상이 아니다 — 입력마다 expect.json 의 기대 판정과 같은 status 가 나와야 한다
#  (DECISIONS.md 2026-12-02 「에이전트 모드 스위치 제거」). baseline-broken 둘은 위 RT1·RT2 가 본다.
#  overlay-hooks-* 는 스위트가 wait 한 번(PF_WAIT=2)보다 오래 걸린다 — 끝나기 전 판정이 없도록 pending 을 거친 뒤 완료 줄로만 끝을 안다.
_rt14(){ local n="$1" o="$RTW/$1" nc i out pend=0
  bash "$MT_DIR/meta-test/fixtures/run-tests/$n.sh" "$o" >"$RTW/$n.mk" 2>&1 || { echo "fixture-failed"; return; }
  PF_OVERLAY_DIR="$o/overlay" PF_LOG="$T/rt-pf.jsonl" VAULT_EXEMPT="$n/origin" "$CL" "$o/r" pr --body-file="$o/body.md" \
    >"$o/cls.json" 2>"$o/cls.err" || { echo "classify-failed"; return; }
  TMPDIR="$RT_TMP" bash "$HOME/.claude/skills/preflight/preflight-run.sh" snapshots "$o/r" "$o/cls.json" >"$o/snaps.json" 2>"$o/snaps.err" \
    || { echo "snapshots-failed"; return; }
  nc=$(_rt_q "$o/cls.json" 'd["runNonce"]')
  bash "$RT" start "$o/r" "$nc" --snapshots="$o/snaps.json" --classify="$o/cls.json" >"$RTW/start.out" 2>"$RTW/start.err" || { echo "start-failed"; return; }
  for i in $(seq 1 40); do
    out=$(PF_WAIT=2 bash "$RT" wait "$o/r" "$nc" 2>>"$RTW/wait.err")
    case "$out" in *pf-tests-done*) break ;; *pf-tests-pending*) pend=$((pend+1)) ;; esac
  done
  printf '%s %s %s\n' "$(_rt_q "$(_rt_result "$o/r" "$o/cls.json")" 'd["status"]')" \
    "$(_rt_q "$o/expect.json" 'd["lanes"]["test-runner"]')" "$pend"; }
_rt14all=""
for _n in node-slug-control node-slug-regression node-multi-regression overlay-hooks-change overlay-hooks-regress; do
  _rt14r=$(_rt14 "$_n"); read -r _rt14s _rt14e _rt14n <<< "$_rt14r"
  case "$_n" in overlay-*) _rt14p=$([ "${_rt14n:-0}" -ge 1 ] 2>/dev/null && echo y || echo n) ;; *) _rt14p=y ;; esac
  [ -n "$_rt14s" ] && [ "$_rt14s" = "${_rt14e:-}" ] && [ "$_rt14p" = y ] || _rt14all="$_rt14all $_n($_rt14r)"
done
[ -z "$_rt14all" ] \
  && ok "RT14: 옛 flip 입력 다섯(node-slug-control·node-slug-regression·node-multi-regression·overlay-hooks-change·overlay-hooks-regress)의 결정론 판정이 expect.json 과 같다 (오버레이 스위트는 pending 을 거쳐 완료 줄로 끝난다)" \
  || ng "RT14: 결정론 판정이 기대와 다르다 —${_rt14all} (status 기대 pending수)$(_diag "$RTW/start.err")$(_diag "$T/py.err")" "입력마다 status == expect.json 의 test-runner"

# RT15~RT17 — jest 메모리 상한(DECISIONS.md 2026-12-09): 워커 수 · target/baseline 직렬 · 머신 락.
#  가짜 jest 는 인자와 시작·끝 시각을 $JEST_TRACE 에 남기고 JEST_SLEEP 초 뒤 통과 JSON 을 쓴다. 시각은 python3 로 찍는다(macOS date 에는 %N 이 없다).
_rt_repo "$RTW/jr" '{"name":"x","scripts":{"test":"jest"}}'
_rt15b=$(git -C "$RTW/jr" rev-parse HEAD)   # 기준선 = package.json 만 있는 첫 커밋
echo t > "$RTW/jr/target.marker"; git -C "$RTW/jr" add target.marker; git -C "$RTW/jr" "$G" -qm target
mkdir -p "$RTW/jr/node_modules/.bin"
cat > "$RTW/jr/node_modules/.bin/jest" <<'SH'
#!/bin/sh
ts(){ python3 -c 'import time; print("%.3f" % time.time())'; }
for a in "$@"; do case "$a" in --outputFile=*) out=${a#--outputFile=};; esac; done
printf 'start %s %s %s\n' "$(ts)" "$PWD" "$*" >> "$JEST_TRACE"
sleep "${JEST_SLEEP:-1}"
printf '{"numTotalTests":1,"numPassedTests":1,"numFailedTests":0,"numFailedTestSuites":0,"testResults":[{"name":"%s/a.test.js","status":"passed","assertionResults":[{"status":"passed","fullName":"a ok","title":"ok"}]}]}\n' "$PWD" > "$out"
printf 'end %s %s\n' "$(ts)" "$PWD" >> "$JEST_TRACE"
SH
chmod +x "$RTW/jr/node_modules/.bin/jest"
# 합성 분류(기준선 포함) — 인자: <이름>. 분류·스냅숏은 $RTW/jc-<이름>/ 에 만든다.
_rt_jsyn(){ local d="$RTW/jc-$1"; mkdir -p "$d"
  _rt_synth "$d" "$RTW/jr" '{"tscOnly": false, "eslintConfig": false, "_files": ["m.txt"]}' "" "$_rt15b"; }
# 시작만(기다리지 않는다): <이름> [env …] — 실행 결과 줄은 $RTW/jc-<이름>/start.line
_rt_jstart(){ local n="$1" d="$RTW/jc-$1"; shift
  env "$@" bash "$RT" start "$RTW/jr" "$(_rt_q "$d/cls.json" 'd["runNonce"]')" --snapshots="$d/snaps.json" --classify="$d/cls.json" >"$d/start.line" 2>"$d/start.err"; }
# 끝 줄이 나올 때까지 기다린다: <이름> [최대 초]
_rt_jwait(){ local n="$1" d="$RTW/jc-$1" i o; for i in $(seq 1 "${2:-60}"); do
  o=$(PF_WAIT=1 bash "$RT" wait "$RTW/jr" "$(_rt_q "$d/cls.json" 'd["runNonce"]')" 2>>"$RTW/wait.err"); case "$o" in *pf-tests-done*) printf '%s\n' "$o"; return;; esac; done; printf '%s\n' "$o"; }
# 추적 파일의 실행 구간 — "<구간 수> <겹침 없음 True|False>"
_rt_ivl(){ python3 - "$1" <<'PY' 2>"$T/py.err"
import sys
iv = {}
for l in open(sys.argv[1]):
    k, t, d = l.split()[:3]
    iv.setdefault(d, {})[k] = float(t)
xs = sorted((v['start'], v['end']) for v in iv.values() if 'start' in v and 'end' in v)
print(len(xs), all(xs[i][1] <= xs[i + 1][0] for i in range(len(xs) - 1)))
PY
}

# RT15 — jest 에 --maxWorkers 가 붙는다: 기본 2, PF_JEST_WORKERS=25% 면 25%. 틀린 값은 mkdir 앞에서 거부(exit 2, 결과 디렉터리 없음)
_rt_jsyn w2; _rt_jsyn w25
mkdir -p "$RTW/home-w2"; _rt_jstart w2 HOME="$RTW/home-w2" JEST_TRACE="$RTW/jt-w2" JEST_SLEEP=0; _rt15a=$(_rt_jwait w2)
_rt_jstart w25 JEST_TRACE="$RTW/jt-w25" JEST_SLEEP=0 PF_JEST_WORKERS=25% PF_JEST_LOCK="$RTW/jlock-w25"; _rt15c=$(_rt_jwait w25)
_rt15n2=$(grep -c -- ' --maxWorkers=2$' "$RTW/jt-w2" 2>"$T/py.err"); _rt15n25=$(grep -c -- ' --maxWorkers=25%$' "$RTW/jt-w25" 2>"$T/py.err")
_rt15r=$(_rt_q "$(_rt_result "$RTW/jr" "$RTW/jc-w2/cls.json")" 'd["runner"]["maxWorkers"]')/$(_rt_q "$(_rt_result "$RTW/jr" "$RTW/jc-w25/cls.json")" 'd["runner"]["maxWorkers"]')
case "$(_rt_tail "$_rt15a")|$(_rt_tail "$_rt15c")|$_rt15n2|$_rt15n25|$_rt15r" in *" status=PASS "*"|"*" status=PASS "*"|2|2|2/25%")
  ok "RT15: jest 명령에 기본 --maxWorkers=2, PF_JEST_WORKERS=25% 면 --maxWorkers=25% 가 붙고 result.json runner.maxWorkers 에 남는다 (target·baseline 둘 다)";;
  *) ng "RT15: 워커 수 플래그가 다르다 [$(_rt_tail "$_rt15a") | $(_rt_tail "$_rt15c") | 2:$_rt15n2 25%:$_rt15n25 | $_rt15r]" "PASS · PASS · 2 · 2 · 2/25%";; esac
# RT15 — 기본 락 경로는 TMPDIR 이 아니라 홈 기준이다(샌드박스 세션은 TMPDIR 을 세션마다 다르게 준다)
_rt15lk=$(_rt_q "$(dirname "$(_rt_result "$RTW/jr" "$RTW/jc-w2/cls.json")")/meta.json" 'd["jestLock"]')
[ "$_rt15lk" = "$(python3 -c 'import os,sys;print(os.path.abspath(sys.argv[1]))' "$RTW/home-w2/.cache/harness-engine/jest.lock")" ] && ok "RT15: PF_JEST_LOCK 이 없으면 락은 \$HOME/.cache/harness-engine/jest.lock 이다 (TMPDIR 무관, 격리 HOME 에서 잰다)" \
  || ng "RT15: 기본 락 경로가 다르다 [$_rt15lk]" "\$HOME/.cache/harness-engine/jest.lock"
_rt15bad=""
for _v in 0 abc 150% 0% 1.5; do
  _rt_jsyn bad; _rt15d="$(dirname "$(_rt_result "$RTW/jr" "$RTW/jc-bad/cls.json")")"
  PF_JEST_LOCK="$RTW/jlock-bad" PF_JEST_WORKERS="$_v" bash "$RT" start "$RTW/jr" "$(_rt_q "$RTW/jc-bad/cls.json" 'd["runNonce"]')" --snapshots="$RTW/jc-bad/snaps.json" --classify="$RTW/jc-bad/cls.json" >/dev/null 2>"$RTW/jc-bad/start.err"; _rt15rc=$?
  [ "$_rt15rc" = 2 ] && [ ! -e "$_rt15d" ] && grep -q PF_JEST_WORKERS "$RTW/jc-bad/start.err" || _rt15bad="$_rt15bad $_v(rc=$_rt15rc)"
done
[ -z "$_rt15bad" ] && ok "RT15: PF_JEST_WORKERS 가 0·abc·150%·0%·1.5 이면 start 가 exit 2 로 거부하고 결과 디렉터리를 만들지 않는다" \
  || ng "RT15: 틀린 PF_JEST_WORKERS 처리가 다르다 —$_rt15bad" "exit 2 · 디렉터리 없음"
# RT15 — 기본 락 디렉터리를 만들 수 없으면(읽기 전용 HOME) start 가 exit 2 로 거부하고 결과 디렉터리를 만들지 않는다
_rt_jsyn ro; _rt15rod="$(dirname "$(_rt_result "$RTW/jr" "$RTW/jc-ro/cls.json")")"; mkdir -p "$RTW/home-ro"; chmod 500 "$RTW/home-ro"
HOME="$RTW/home-ro" bash "$RT" start "$RTW/jr" "$(_rt_q "$RTW/jc-ro/cls.json" 'd["runNonce"]')" --snapshots="$RTW/jc-ro/snaps.json" --classify="$RTW/jc-ro/cls.json" >/dev/null 2>"$RTW/jc-ro/start.err"; _rt15roc=$?
chmod 700 "$RTW/home-ro"
[ "$_rt15roc" = 2 ] && [ ! -e "$_rt15rod" ] && grep -q PF_JEST_LOCK "$RTW/jc-ro/start.err" \
  && ok "RT15: 기본 락 디렉터리를 만들 수 없으면 start 가 exit 2 로 거부하고 결과 디렉터리를 만들지 않는다" \
  || ng "RT15: 읽기 전용 HOME 처리가 다르다 [rc=$_rt15roc $(head -c 160 "$RTW/jc-ro/start.err")]" "exit 2 · 디렉터리 없음 · PF_JEST_LOCK 안내"

# RT16 — 한 실행 안에서 jest target 과 baseline 은 겹치지 않는다(차례로 돈다)
_rt_jsyn ser; _rt_jstart ser JEST_TRACE="$RTW/jt-ser" JEST_SLEEP=1 PF_JEST_LOCK="$RTW/jlock-ser"; _rt16=$(_rt_jwait ser)
[ "$(_rt_ivl "$RTW/jt-ser")" = "2 True" ] && case "$(_rt_tail "$_rt16")" in *" status=PASS "*) true;; *) false;; esac \
  && ok "RT16: jest target 과 baseline 은 실행 구간이 겹치지 않는다 (구간 2, 겹침 없음)" \
  || ng "RT16: jest target·baseline 이 겹치거나 구간 수가 다르다 ($(_rt_ivl "$RTW/jt-ser"), $(_rt_tail "$_rt16"))$(_diag "$T/py.err")" "2 True · PASS"

# RT17 — 같은 PF_JEST_LOCK 을 쓰는 두 실행의 jest 는 겹치지 않고, 락을 못 얻은 쪽은 시간 한도에서 timeout(not-verified)이다
_rt_jsyn la; _rt_jsyn lb
_rt_jstart la JEST_TRACE="$RTW/jt-lock" JEST_SLEEP=2 PF_JEST_LOCK="$RTW/jlock"; _rt_jstart lb JEST_TRACE="$RTW/jt-lock" JEST_SLEEP=2 PF_JEST_LOCK="$RTW/jlock"
_rt17a=$(_rt_jwait la 90); _rt17b=$(_rt_jwait lb 90)
[ "$(_rt_ivl "$RTW/jt-lock")" = "4 True" ] && case "$(_rt_tail "$_rt17a")|$(_rt_tail "$_rt17b")" in *" status=PASS "*"|"*" status=PASS "*) true;; *) false;; esac \
  && ok "RT17: 같은 PF_JEST_LOCK 을 쓰는 두 실행의 jest 4구간(각각 target·baseline)이 서로 겹치지 않는다" \
  || ng "RT17: 락을 공유하는 두 실행의 jest 가 겹친다 ($(_rt_ivl "$RTW/jt-lock"), $(_rt_tail "$_rt17a") | $(_rt_tail "$_rt17b"))$(_diag "$T/py.err")" "4 True · PASS · PASS"
# 락을 쥔 실행(느린 jest)이 도는 동안 짧은 PF_TEST_DEADLINE 으로 시작한 쪽은 명령을 돌리지 않고 timeout → not-verified FAIL
_rt_jsyn ha; _rt_jsyn hb
_rt_jstart ha JEST_TRACE="$RTW/jt-hold" JEST_SLEEP=4 PF_JEST_LOCK="$RTW/jlock2"
for _i in $(seq 1 40); do [ -s "$RTW/jt-hold" ] && break; sleep 0.25; done
_rt_jstart hb JEST_TRACE="$RTW/jt-wait" JEST_SLEEP=0 PF_JEST_LOCK="$RTW/jlock2" PF_TEST_DEADLINE=2
_rt17w=$(_rt_jwait hb 30); _rt17h=$(_rt_jwait ha 90)
_rt17q=$(_rt_q "$(_rt_result "$RTW/jr" "$RTW/jc-hb/cls.json")" 'd["status"], d["checks"]["jest"]["exit"], d["checks"]["jest"]["lockWaitMs"] >= 1500, sorted((f["rule"], f["blocking"]) for f in d["findings"])')
[ ! -e "$RTW/jt-wait" ] && [ "$_rt17q" = "FAIL timeout True [('not-verified', True)]" ] && case "$(_rt_tail "$_rt17h")" in *" status=PASS "*) true;; *) false;; esac \
  && ok "RT17: 락을 못 얻은 실행은 jest 를 돌리지 않고 시간 한도에서 timeout 으로 끝나 not-verified FAIL 이다 (대기 시간이 lockWaitMs 에 남고, 락을 쥔 쪽은 PASS)" \
  || ng "RT17: 락 대기 시간 초과 처리가 다르다 ($_rt17q, jest 실행 흔적 $( [ -e "$RTW/jt-wait" ] && echo 있음 || echo 없음), $(_rt_tail "$_rt17h"))$(_diag "$T/py.err")" "FAIL timeout True [('not-verified', True)] · 흔적 없음"

# RT18 — cargo test 회귀 명령: libtest 출력을 읽어 inventory(파일·이름)와 판정을 낸다. cargo 는 PATH 의 가짜 셸 스크립트(RT7 의 python3 shim 처럼)다.
_rt_cargo_shim(){ local d="$RTW/cargo-$1"; mkdir -p "$d"
  printf '#!/bin/sh\ncat <<'"'"'EOT'"'"'\n%s\nEOT\nexit %s\n' "$2" "$3" > "$d/cargo"; chmod +x "$d/cargo"; }
_rt_cg(){ local d="$RTW/cg-$1"; mkdir -p "$d"
  _rt_synth "$d" "$RTW/s" '{"tscOnly": true, "eslintConfig": false, "_files": ["src/lib.rs"], "suites": [{"name": "rust-tests", "marker": "cargo test --no-fail-fast", "cmd": "cd <스냅숏> && cargo test --no-fail-fast", "why": ["src/lib.rs"]}]}'
  shift; _rt_run "$RTW/s" "$d/cls.json" "$d/snaps.json" PATH="$RTW/cargo-$1:$PATH"; }
_rt18_head='   Compiling demo v0.1.0 (/x/demo)
    Finished `test` profile [unoptimized + debuginfo] target(s) in 0.50s
     Running unittests src/lib.rs (target/debug/deps/demo-0123456789abcdef)

running 2 tests
test util::tests::adds ... ok
test util::tests::skipped ... ignored'
_rt_cargo_shim pass "$_rt18_head
test util::tests::panics - should panic ... ok

test result: ok. 2 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s

     Running tests/modes.rs (target/debug/deps/modes-fedcba9876543210)

running 1 test
test modes::both_ways ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

   Doc-tests demo

running 1 test
test src/lib.rs - f (line 3) ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.10s" 0
_rt_cargo_shim fail "$_rt18_head

test result: ok. 1 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s

     Running tests/modes.rs (target/debug/deps/modes-fedcba9876543210)

running 2 tests
test modes::both_ways ... ok
test modes::one_way ... FAILED

failures:

failures:
    modes::one_way

test result: FAILED. 1 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

error: test failed, to rerun pass \`--test modes\`" 101
_rt_cargo_shim nosummary 'error[E0432]: unresolved import `nope`
error: could not compile `demo` (lib test) due to 1 previous error' 101
_rt_cargo_shim missing 'cargo: command not found' 127
_rt18a=$(_rt_cg pass pass); _rt18b=$(_rt_cg fail fail); _rt18c=$(_rt_cg nosummary nosummary); _rt18d=$(_rt_cg missing missing)
_rt18qa=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/cg-pass/cls.json")" 'd["status"], sorted((i["file"], i["name"], i["passed"]) for i in d["inventory"]), d["suites"][0]["counts"]')
[ "$_rt18qa" = "PASS [('src/lib.rs', 'f (line 3)', True), ('src/lib.rs', 'util::tests::adds', True), ('src/lib.rs', 'util::tests::panics', True), ('tests/modes.rs', 'modes::both_ways', True)] {'fail': 0, 'pass': 4}" ] \
  && ok "RT18: cargo 통과 출력은 PASS 이고 inventory 에 tests/modes.rs·src/lib.rs 항목과 이름이 들어간다 (ignored 는 뺀다, should panic 꼬리는 이름에서 뺀다)" \
  || ng "RT18: cargo 통과 출력의 해석이 다르다 ($_rt18qa)$(_diag "$T/py.err")" "PASS · inventory 4건(tests/modes.rs, src/lib.rs)"
_rt18qb=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/cg-fail/cls.json")" 'd["status"], [(f["rule"], f["file"], f["blocking"]) for f in d["findings"]]')
case "$(_rt_tail "$_rt18b")|$_rt18qb" in *" status=FAIL "*"|FAIL [('new-test-failure', 'tests/modes.rs', True)]") ok "RT18: FAILED 한 건은 FAIL 이고 new-test-failure 지적의 file 이 그 테스트 파일이다";;
  *) ng "RT18: cargo 실패 판정이 다르다 ($(_rt_tail "$_rt18b") $_rt18qb)" "FAIL · new-test-failure · tests/modes.rs";; esac
_rt18qc=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/cg-nosummary/cls.json")" 'd["status"], [(f["rule"], f["blocking"]) for f in d["findings"]]')
case "$_rt18qc" in "FAIL [('not-verified', True)]") ok "RT18: test result 줄 없이 exit 101(컴파일 실패)이면 FAIL not-verified 다";;
  *) ng "RT18: 컴파일 실패 출력의 판정이 다르다 ($_rt18qc)" "FAIL not-verified";; esac
_rt18qd=$(_rt_q "$(_rt_result "$RTW/s" "$RTW/cg-missing/cls.json")" 'd["status"], d["suites"][0].get("reason"), [(f["rule"], f["blocking"]) for f in d["findings"]]')
case "$_rt18qd" in "FAIL env [('not-verified', True)]") ok "RT18: cargo 없음(exit 127)은 환경 원인 not-verified 다";;
  *) ng "RT18: cargo 없음 판정이 다르다 ($_rt18qd)" "FAIL env not-verified";; esac
# RT18 — 하위 crate(`cd <스냅숏>/sub &&`)의 inventory file 은 레포 상대(sub/ 접두)다
_rt_repo "$RTW/cs"; mkdir -p "$RTW/cs/sub/src"; printf '[package]\nname = "demo"\n' > "$RTW/cs/sub/Cargo.toml"; git -C "$RTW/cs" add -A; git -C "$RTW/cs" "$G" -qm sub
mkdir -p "$RTW/csc"
_rt_synth "$RTW/csc" "$RTW/cs" '{"tscOnly": true, "eslintConfig": false, "_files": ["sub/src/lib.rs"], "suites": [{"name": "rust-tests:sub", "marker": "cargo test --no-fail-fast", "cmd": "cd <스냅숏>/sub && cargo test --no-fail-fast", "why": ["sub/src/lib.rs"]}]}'
_rt_run "$RTW/cs" "$RTW/csc/cls.json" "$RTW/csc/snaps.json" PATH="$RTW/cargo-pass:$PATH" >/dev/null
_rt18qs=$(_rt_q "$(_rt_result "$RTW/cs" "$RTW/csc/cls.json")" 'd["status"], sorted({i["file"] for i in d["inventory"]})')
[ "$_rt18qs" = "PASS ['sub/src/lib.rs', 'sub/tests/modes.rs']" ] \
  && ok "RT18: 하위 crate 실행의 inventory file 은 레포 상대(sub/ 접두)다" || ng "RT18: 하위 crate 의 파일 경로가 다르다 ($_rt18qs)$(_diag "$T/py.err")" "PASS ['sub/src/lib.rs', 'sub/tests/modes.rs']"

# RT19 — 요구 node(DECISIONS.md 2026-12-28): 체크아웃의 .nvmrc(없으면 engines.node)에 맞는 nvm 설치본의 bin 이 자식 PATH 앞에 온다.
#  가짜 node 는 버전만 찍는 셸 스크립트이고, 가짜 jest 는 자기 PATH 에서 잡힌 `node --version` 과 $PWD 를 $NODE_TRACE 에 남긴다.
#  셸 PATH 의 node 는 v16.17.0 으로 고정하고 HOME 을 빈 디렉터리로 둔다(실제 ~/.nvm 을 읽지 않는다).
_rt_nvm(){ local d="$RTW/nvm-$1" v; shift; mkdir -p "$d/versions/node"
  for v in "$@"; do mkdir -p "$d/versions/node/v$v/bin"; printf '#!/bin/sh\necho v%s\n' "$v" > "$d/versions/node/v$v/bin/node"; chmod +x "$d/versions/node/v$v/bin/node"; done; }
mkdir -p "$RTW/n16" "$RTW/home-nv"; printf '#!/bin/sh\necho v16.17.0\n' > "$RTW/n16/node"; chmod +x "$RTW/n16/node"
# 레포: <이름> <기준선 .nvmrc> <대상 .nvmrc> [package.json] — 빈 값이면 .nvmrc 를 두지 않는다. 기준선 커밋은 _rt19b_<이름>.
_rt19pkg='{"name":"x","scripts":{"test":"jest"}}'
_rt_nrepo(){ local r="$RTW/nr-$1"; _rt_repo "$r" "${4:-$_rt19pkg}"
  [ -z "$2" ] || { echo "$2" > "$r/.nvmrc"; git -C "$r" add .nvmrc; git -C "$r" "$G" -qm base; }
  eval "_rt19b_$1=\$(git -C \"\$r\" rev-parse HEAD)"
  echo t > "$r/target.marker"; [ -z "$3" ] || echo "$3" > "$r/.nvmrc"; git -C "$r" add -A; git -C "$r" "$G" -qm target
  mkdir -p "$r/node_modules/.bin"
  cat > "$r/node_modules/.bin/jest" <<'SH'
#!/bin/sh
for a in "$@"; do case "$a" in --outputFile=*) out=${a#--outputFile=};; esac; done
printf '%s %s\n' "$(node --version)" "$PWD" >> "$NODE_TRACE"
printf '{"numTotalTests":1,"numPassedTests":1,"numFailedTests":0,"numFailedTestSuites":0,"testResults":[{"name":"%s/a.test.js","status":"passed","assertionResults":[{"status":"passed","fullName":"a ok","title":"ok"}]}]}\n' "$PWD" > "$out"
SH
  chmod +x "$r/node_modules/.bin/jest"; }
# 실행: <이름> <nvm 이름> → 완료 출력. 결과는 _rt_nres <이름> '<식>'. 추적은 $RTW/nt-<이름>
_rt_nrun(){ local r="$RTW/nr-$1" d="$RTW/nc-$1" b; mkdir -p "$d"; eval "b=\$_rt19b_$1"
  _rt_synth "$d" "$r" '{"tscOnly": false, "eslintConfig": false, "_files": ["m.txt"]}' "" "$b"
  _rt_run "$r" "$d/cls.json" "$d/snaps.json" HOME="$RTW/home-nv" NVM_DIR="$RTW/nvm-$2" PATH="$RTW/n16:$PATH" NODE_TRACE="$RTW/nt-$1" PF_JEST_LOCK="$RTW/jlock-nv"; }
_rt_nres(){ _rt_q "$(_rt_result "$RTW/nr-$1" "$RTW/nc-$1/cls.json")" "($2)"; }
_rt_nseen(){ cut -d' ' -f1 "$RTW/nt-$1" 2>/dev/null | tr '\n' ' '; }
_rt19nd='[(k, v.get("basis"), v.get("used"), v.get("satisfied")) for k, v in sorted(d["node"].items())]'

# 정확히 맞는 설치본 — 셸 PATH 는 v16 이지만 target·baseline 둘 다 v22.15.1 로 돈다. 결과에는 버전·근거 이름만 남고 경로는 없다.
_rt_nvm ex 16.17.0 22.15.1 22.20.0; _rt_nrepo ex 22.15.1 22.15.1; _rt19a=$(_rt_nrun ex ex)
_rt19q=$(_rt_nres ex "d['status'], $_rt19nd, [f for f in d['findings']], d['node']['target']['source'], d['node']['target']['required']")
_rt19want="('PASS', [('baseline', 'nvm-exact', 'v22.15.1', True), ('target', 'nvm-exact', 'v22.15.1', True)], [], '.nvmrc', '22.15.1')"
[ "$_rt19q" = "$_rt19want" ] && [ "$(_rt_nseen ex)" = "v22.15.1 v22.15.1 " ] \
  && ok "RT19: .nvmrc 22.15.1 이면 셸 PATH 의 node(v16)가 아니라 nvm 설치본 v22.15.1 로 target·baseline 러너가 돌고 result.json node 에 버전·근거(nvm-exact)가 남는다" \
  || ng "RT19: 요구 node 선택이 다르다 [$_rt19q | 러너가 본 node: $(_rt_nseen ex)]$(_diag "$T/py.err")" "$_rt19want · v22.15.1 v22.15.1"
_rt19p=$(python3 - "$(_rt_result "$RTW/nr-ex" "$RTW/nc-ex/cls.json")" "$RTW" <<'PY' 2>"$T/py.err"
import json, sys
print(sys.argv[2] in json.dumps(json.load(open(sys.argv[1]))['node'], ensure_ascii=False))
PY
)
case "$_rt19a" in *"node: baseline=v22.15.1(nvm-exact) target=v22.15.1(nvm-exact)"*) _rt19l=y;; *) _rt19l=n;; esac
[ "$_rt19p" = False ] && [ "$_rt19l" = y ] \
  && ok "RT19: result.json node 에는 설치 경로가 실리지 않고(이름만), wait 요약에 node 줄이 나온다" \
  || ng "RT19: node 기록·요약 줄이 다르다 [경로 포함=$_rt19p 요약 줄=$_rt19l]$(_diag "$T/py.err")" "False · y"

# 정확한 설치본이 없으면 같은 major 의 최신
_rt_nvm mj 16.17.0 22.9.0 22.20.0 24.1.0; _rt_nrepo mj 22.15.1 22.15.1; _rt_nrun mj mj >/dev/null
_rt19q=$(_rt_nres mj "d['status'], $_rt19nd"); _rt19want="('PASS', [('baseline', 'nvm-major', 'v22.20.0', True), ('target', 'nvm-major', 'v22.20.0', True)])"
[ "$_rt19q" = "$_rt19want" ] && [ "$(_rt_nseen mj)" = "v22.20.0 v22.20.0 " ] \
  && ok "RT19: 정확히 맞는 설치본이 없으면 같은 major 의 최신(v22.20.0)을 쓴다 (nvm-major)" \
  || ng "RT19: 같은 major 선택이 다르다 [$_rt19q | $(_rt_nseen mj)]$(_diag "$T/py.err")" "$_rt19want"

# 맞는 설치본이 없으면 지금처럼 셸 PATH 의 node 로 돌고, 불일치가 blocking 아닌 not-verified(환경 원인)로 드러난다 — 판정은 그대로 PASS
_rt_nvm no 16.17.0 18.20.0; _rt_nrepo no 22.15.1 22.15.1; _rt19a=$(_rt_nrun no no)
_rt19q=$(_rt_nres no "d['status'], $_rt19nd, [(f['rule'], f['file'], f['symbol'], f['blocking'], '환경 원인' in f['summary'] and 'v16.17.0' in f['summary']) for f in d['findings']]")
_rt19want="('PASS', [('baseline', 'path', 'v16.17.0', False), ('target', 'path', 'v16.17.0', False)], [('not-verified', '.nvmrc', 'node:baseline', False, True), ('not-verified', '.nvmrc', 'node:target', False, True)])"
case "$_rt19a" in *"MISMATCH 22.15.1"*) _rt19l=y;; *) _rt19l=n;; esac
[ "$_rt19q" = "$_rt19want" ] && [ "$(_rt_nseen no)" = "v16.17.0 v16.17.0 " ] && [ "$_rt19l" = y ] \
  && ok "RT19: 맞는 설치본이 없으면 셸 PATH 의 node 로 돌고(판정 불변), 요구와 다른 node 가 not-verified(환경 원인, blocking 아님)와 요약의 MISMATCH 로 드러난다" \
  || ng "RT19: 설치본 없음 처리가 다르다 [$_rt19q | $(_rt_nseen no) | 요약 MISMATCH=$_rt19l]$(_diag "$T/py.err")" "$_rt19want"

# 대상과 기준선의 .nvmrc 가 다르면 체크아웃마다 따로 고른다 — 기준선(16)은 셸 PATH 의 v16 그대로, 대상(22.15.1)은 설치본
_rt_nrepo df 16 22.15.1; _rt_nrun df ex >/dev/null
_rt19q=$(_rt_nres df "d['status'], $_rt19nd"); _rt19want="('PASS', [('baseline', 'path', 'v16.17.0', True), ('target', 'nvm-exact', 'v22.15.1', True)])"
[ "$_rt19q" = "$_rt19want" ] && [ "$(_rt_nseen df)" = "v22.15.1 v16.17.0 " ] \
  && ok "RT19: 대상과 기준선의 .nvmrc 가 다르면 체크아웃마다 따로 고른다 (대상 v22.15.1 · 기준선은 셸 PATH 의 v16 그대로)" \
  || ng "RT19: 체크아웃별 선택이 다르다 [$_rt19q | $(_rt_nseen df)]$(_diag "$T/py.err")" "$_rt19want"

# .nvmrc 가 없으면 package.json engines.node — 범위를 채우는 가장 낮은 major 의 최신. 못 읽는 .nvmrc(lts/*)는 engines 로 넘어간다
_rt_nvm rg 16.17.0 22.15.1 22.3.0 24.1.0
_rt_nrepo en "" "" '{"name":"x","scripts":{"test":"jest"},"engines":{"node":">=22"}}'; _rt_nrun en rg >/dev/null
_rt_nrepo lt 'lts/*' 'lts/*' '{"name":"x","scripts":{"test":"jest"},"engines":{"node":"^22.1.0 || 24"}}'; _rt_nrun lt rg >/dev/null
_rt19q="$(_rt_nres en "d['node']['target']")|$(_rt_nres lt "d['node']['target']")|$(_rt_nseen en)|$(_rt_nseen lt)"
_rt19t="{'basis': 'nvm-range', 'required': '%s', 'satisfied': True, 'source': 'package.json engines.node', 'used': 'v22.15.1'}"
_rt19want="$(printf "$_rt19t" '>=22')|$(printf "$_rt19t" '^22.1.0 || 24')|v22.15.1 v22.15.1 |v22.15.1 v22.15.1 "
[ "$_rt19q" = "$_rt19want" ] \
  && ok "RT19: .nvmrc 가 없거나 못 읽는 꼴(lts/*)이면 engines.node 범위를 채우는 가장 낮은 major 의 최신 설치본을 쓴다 (nvm-range)" \
  || ng "RT19: engines.node 선택이 다르다 [$_rt19q]$(_diag "$T/py.err")" "$_rt19want"

# 요구를 해석하지 못하면(.nvmrc lts/*, engines 없음) 지금처럼 돌고 unparsed 로만 남는다. 요구가 없으면 no-requirement 이고 node 를 재지 않는다
_rt_nrepo up 'lts/*' 'lts/*'; _rt_nrun up ex >/dev/null
_rt19q="$(_rt_nres up "d['status'], d['node']['target'], d['findings']")|$(_rt_nseen up)|$(_rt_q "$(_rt_result "$RTW/jr" "$RTW/jc-w2/cls.json")" 'd["node"]')"
_rt19want="('PASS', {'basis': 'unparsed', 'required': 'lts/*', 'satisfied': None, 'source': '.nvmrc', 'used': 'v16.17.0'}, [])|v16.17.0 v16.17.0 |{'baseline': {'basis': 'no-requirement'}, 'target': {'basis': 'no-requirement'}}"
[ "$_rt19q" = "$_rt19want" ] \
  && ok "RT19: 해석하지 못하는 요구(lts/*)는 셸 PATH 그대로 돌고 unparsed 로 남는다. 요구가 없는 레포는 no-requirement 다" \
  || ng "RT19: 해석 불가·요구 없음 처리가 다르다 [$_rt19q]$(_diag "$T/py.err")" "$_rt19want"

# 범위식 해석(node_range) — 읽는 꼴과 읽지 않는 꼴
_rt19q=$(python3 -B - "$(dirname "$RT")/run-tests.py" <<'PY' 2>"$T/py.err"
import importlib.util, sys
spec = importlib.util.spec_from_file_location('rt', sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
T = [('>=22', (22, 0, 0), 1), ('>=22', (16, 17, 0), 0), ('^22.1.0', (22, 15, 1), 1), ('^22.1.0', (22, 0, 9), 0), ('^22.1.0', (23, 0, 0), 0),
     ('18 || 20', (20, 1, 0), 1), ('18 || 20', (19, 0, 0), 0), ('>=18 <23', (22, 9, 9), 1), ('>=18 <23', (23, 0, 0), 0), ('22.x', (22, 3, 0), 1),
     ('~22.15', (22, 15, 9), 1), ('~22.15', (22, 16, 0), 0), ('>= 22', (25, 0, 0), 1), ('>22', (22, 9, 0), 0), ('>22', (23, 0, 0), 1),
     ('<=22', (22, 9, 0), 1), ('<=22', (23, 0, 0), 0), ('^0.2.3', (0, 2, 9), 1), ('^0.2.3', (0, 3, 0), 0), ('*', (1, 0, 0), 1), ('=22.15.1', (22, 15, 1), 1)]
bad = [(s, v) for s, v, w in T if bool(m.node_range(s)(v)) != bool(w)]
print(bad, [m.node_range(s) is None for s in ('18 - 20', 'lts/*', '>=22.0.0-rc.1', '')])
PY
)
[ "$_rt19q" = "[] [True, True, True, True]" ] \
  && ok "RT19: engines.node 범위식(>=·>·<·<=·^·~·x·||·공백 결합) 21건의 판정이 맞고, 하이픈 범위·태그·프리릴리스·빈 값은 해석하지 않는다" \
  || ng "RT19: 범위식 해석이 다르다 [$_rt19q]$(_diag "$T/py.err")" "[] [True, True, True, True]"
