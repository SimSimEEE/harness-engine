#!/bin/bash
# preflight 분류 한 번 — 분류 → Workflow 인자 → (선택 0개 커밋이면) 단축 경로 기록을 한 호출로 끝낸다.
#
# 근거: 메인 세션이 게이트마다 classify.sh 를 단독으로 돌린 뒤 같은 인자로 다시 분류(pf_gate_args)하는 턴이 많았다
#   (DECISIONS.md 「분류 한 번 — preflight-run.sh prepare」). 분류를 한 번만 돌리고 그 결과로 다음 행동까지 정한다.
# 절차는 reference/workflow-args.md 의 gate-args 블록과 같다 — 그 블록의 pf_gate_args 는 이 스크립트의 gate-args 를 부른다(한 벌).
#   classify.sh 실패면 그 종료코드로 끝나고 stdout 은 비어 있다. classify-sha256 이 없으면 실패(1).
#   데이터 스크립트 폴더는 PF_CLS_DIR, 없으면 대상 레포 gitdir — 작업 트리 안 거부는 cls-data-script.py 가 한다.
# 단축 경로의 대상 조건·판정·기록은 lib.sh 의 pf_fast_* 다(preflight-fast.sh 와 같은 함수).
#
# usage: preflight-run.sh prepare <repo> commit|pr|all [--round=N] [--prior=<findingIds JSON 배열 파일>] [--no-precheck=format|plan-qa[,…]] [classify.sh 플래그…]
#   --round·--prior·--no-precheck 는 여기서 쓰고 classify.sh 에 넘기지 않는다. 나머지 플래그는 그대로 넘긴다(모르는 플래그 거부는 classify.sh).
#   stdout(JSON 한 줄):
#     {"action":"recorded","via":"fast-path","repo","mode":"commit","selected":[],"summary":[…],"next":<커밋 명령 안내>}
#     {"action":"precheck-failed","round","failed":[{lane,rule,summary,fix?,symbol?}],"findingIds","recurrence","priorFile","selected","summary","next"}
#       PR·all 사전 검사(precheck_gate — 형식 검사기 blocking · 계획 QA 기록 0건) 또는 모든 mode 의 금지어 검사(프로필 deny-terms,
#       끌 수 없다)·QA 세션 점검(--qa-session 선언이 보관함에 없거나 만료)에 걸렸다. 단축 경로 기록·워크플로·run-tests 를 내지 않는다.
#     {"action":"workflow","scriptPath":<preflight.js>,"args":{repo,mode,round,classificationScript,classificationSha256,
#       prBodyFile?,priorFindings?},"selected":[lane…],"summary":[…]}
#     PR 게이트가 커밋 게이트의 code-reviewer PASS 를 재사용하면 args.reviewReuse {nonce, forRunNonce, receipt} 가 더해진다(review_gate —
#       tests-evidence.py review_reuse_check). code-reviewer 를 고른 분류의 출력(workflow·run-tests)에는 reviewReuse {used, fromNonce|reason} 가 있다.
#   scriptPath 는 심링크를 푼 preflight.js 다. PF_CLS_DIR 가 있으면 그 폴더에 복사한 사본이다(Workflow 가 읽을 수 있는 자리).
#   분류의 snapshot.checkout 이 참이면 args 에 snapshots·snapshotError 가 더해진다(아래 snapshots 와 같은 값).
#     {"action":"run-tests","nonce","startCmd","waitCmd","afterCmd","selected","summary","next"}
#       test-runner 가 선택된 분류면 워크플로 대신 이것을 낸다(에이전트 경로로 바로 가는 스위치는 없다 — FALLBACK 은 after-tests 가 낸다).
#       세 명령은 tests-evidence.py cmds 의 정본 문자열 그대로다(기록 단계가 전사에서 글자 그대로 찾는다). 메인은 startCmd 를 한 번,
#       waitCmd 를 완료 줄(pf-tests-done)이 나올 때까지 반복하고, afterCmd 로 다음 행동을 받는다. 스냅숏·워크플로 인자는
#       <공통 gitdir>/claude-preflight.tests/<nonce>.{snapshots,prepare}.json 에 둔다(after-tests 가 읽는다).
# usage: preflight-run.sh after-tests <repo> <nonce>
#   결정론 실행이 끝난 뒤 다음 행동을 JSON 한 줄로 낸다(결과는 result.json 하나에서 읽는다):
#     PASS     → {"action":"workflow", scriptPath, args(+tests:{nonce,resultSha256,script,sha256}), selected, summary}
#                args.tests.script 는 워크플로가 workflow({scriptPath}) 로 읽는 데이터 스크립트다 — status·tree·non-blocking findings·
#                metrics·mutations·inventory 를 담는다(분류 데이터 스크립트와 같은 이유로 바이트가 모델을 거치지 않게 한다).
#                inventory 는 실패 → 이 분류의 test-runner 파일 → 나머지 순 앞 400건이고, 잘랐으면 inventoryTotal 을 단다 —
#                workflow({scriptPath}) 한도(UTF-8 524,288바이트) 안에 들게 한다.
#     FALLBACK → {"action":"workflow", …, args(+testsFallback:{nonce,resultSha256,runner})} — 러너를 정하지 못했다. test-runner 에이전트가 돈다.
#     FAIL     → {"action":"tests-failed", round, nonce, resultsPath, failed[{rule,file,symbol,summary,log,tail}], findingIds,
#                 recurrence, priorFile, next} — 워크플로를 띄우지 않는다. 그 nonce 의 스냅숏은 거둔다. priorFile 은 findingIds 다음에
#                 직전 라운드 priorFindings 의 다른 lane id 를 중복 없이 잇는다(워크플로가 안 돌아 다시 보지 못한 지적의 재발 셈을 잇는다).
#     PASS 라도 계획 테스트 사전 점검(tests-evidence.py plan_tests — PR·all 게이트 + 계획 FOUND 일 때만)에서 계획이 지목한 테스트가
#                실행 목록에 없으면 같은 tests-failed 다(failed[].rule = plan-test-not-run, planNotRun = 그 참조들).
#                통과한 지목 항목은 PASS 의 데이터 스크립트에 planTests 로 실린다 — tracer 가 다시 판정하지 않는다.
#   결과가 아직 없거나 prepare 가 시작한 nonce 가 아니거나 분류가 그 뒤 바뀌었으면 stdout 없이 exit 2.
# usage: preflight-run.sh gate-args <repo> <classify.sh 인자…>
#   stdout: {classificationScript, classificationSha256, snapshots?, snapshotError?} — reference/workflow-args.md 의 pf_gate_args 와 같은 출력.
#   test-runner 를 고른 분류면 exit 2 — 그 분류는 run-tests 를 거쳐야 하므로 prepare 로 돌린다.
# usage: preflight-run.sh snapshots <repo> <분류 JSON 파일>
#   분류의 snapshot 이 요구하는 체크아웃(target · baseline · mutation)을 snapshot.sh create 로 만들고 등록한다.
#   stdout: {"snapshots":{role:{path,tree,runNonce}}, "snapshotError"?:<첫 실패 사유>} — 대조를 통과한 것만 snapshots 에 싣는다.
#   checkout 이 거짓이면 {} 를 낸다. prepare 가 쓰고, 같은 분류로 여러 실행을 겹쳐 돌리는 eval/flip.sh 가 실행마다 쓴다.
# exit: 0 · 2 인자 거부 · 그 밖은 classify.sh / cls-data-script.py / receipt.sh 의 종료코드
set -uo pipefail
P="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$P/lib.sh"
usage="usage: preflight-run.sh prepare <repo> commit|pr|all [--round=N] [--prior=<파일>] [--no-precheck=format|plan-qa[,…]] [classify.sh 플래그…] | after-tests <repo> <nonce> | gate-args <repo> <classify.sh 인자…>"
sub="${1:-}"; repo="${2:-}"
[ -n "$sub" ] && [ -n "$repo" ] || { echo "$usage" >&2; exit 2; }
shift 2

tmp=$(mktemp -d "${TMPDIR:-/tmp}/pf-run.XXXXXX") || exit 2
trap 'rm -rf -- "$tmp"' EXIT

# 분류 한 번. stdout 은 $tmp/cls.json, sha 는 $sha. 실패면 그 코드를 돌려준다.
classify_once() {
    local target="$1" rc; shift
    "$P/classify.sh" "$target" "$@" >"$tmp/cls.json" 2>"$tmp/cls.err"; rc=$?
    sha=$(sed -n 's/^classify-sha256: //p' "$tmp/cls.err" | tail -1)
    grep -v '^classify-sha256: ' "$tmp/cls.err" >&2
    [ "$rc" = 0 ] || { echo "classify.sh 실패(rc=$rc) — args 를 만들지 않는다" >&2; return "$rc"; }
    [ -n "$sha" ] || { echo "classify.sh 가 classify-sha256 을 내지 않았다(분류 파일 쓰기 실패) — args 를 만들지 않는다" >&2; return 1; }
    return 0
}

# 스냅숏 — 워크플로는 셸이 없어 snapshot.sh 를 부르지 못한다. 결정론 단계라 셸이 있는 이 자리에서 만들고 경로·트리를 args 로
#  넘긴다(DECISIONS.md 2026-12-01 「스냅숏은 prepare 가 만든다」). 워크플로는 받은 값을 다시 대조한다(경로 모양·트리·runNonce).
# 만든 경로는 등록 파일(snapshot.sh register)에 분류의 runNonce 로 적는다 — 지우는 것은 기록 성공(receipt.sh record → reap --key)과
#  다음 prepare 의 나이 기준 정리(reap --older-than)다.
# 실패는 원본 경로로 대체하지 않는다(I4) — 그 role 을 빼고 첫 사유를 snapshotError 로 넘긴다. 대조에 실패한 경로는 바로 지운다.
make_snapshots() {
    SNT="$P/snapshot.sh" REPO="$1" python3 - "$2" <<'PY'
import json, os, re, subprocess, sys
tool, repo = os.environ['SNT'], os.environ['REPO']
cls = json.load(open(sys.argv[1]))
S = cls.get('snapshot') or {}
out = {}
if S.get('checkout') and S.get('tree'):
    key = str(cls.get('runNonce') or cls.get('classificationId') or 'unkeyed')
    want = [('target', S['tree'])] + ([('baseline', S['baseline'])] if S.get('baseline') else []) \
         + ([('mutation', S['tree'])] if S.get('mutation') else [])
    snaps, err = {}, None
    for role, ref in want:
        p = subprocess.run(['bash', tool, 'create', repo, ref], capture_output=True, text=True)
        try:
            got = json.loads(p.stdout) if p.returncode == 0 else None
        except ValueError:
            got = None
        path = got.get('path') if isinstance(got, dict) else None
        ok_path = isinstance(path, str) and re.search(r'/pf-snap\.[A-Za-z0-9]+$', path) is not None
        # 등록하지 못한 스냅숏은 쓰지 않는다 — 기록 성공·다음 prepare 가 거둘 길이 없어 남는다. 지우고 실패로 돌린다.
        reg = subprocess.run(['bash', tool, 'register', repo, key, path], capture_output=True, text=True) if ok_path else None
        reg_ok = reg is not None and reg.returncode == 0
        # 트리 대조 기준은 워크플로와 같다 — target·mutation 은 분류가 본 트리, baseline 은 다른 커밋의 트리라 대조하지 않는다
        if ok_path and reg_ok and (role == 'baseline' or got.get('tree') == S['tree']):
            # runNonce — 이 스냅숏을 만든 분류. 워크플로가 분류의 runNonce 와 대조해 다른 prepare 의 스냅숏(지워졌거나 변이로 더러워졌을 수 있다)을 거른다
            snaps[role] = {'path': path, 'tree': got.get('tree'), 'runNonce': cls.get('runNonce')}
            continue
        why = (p.stderr or p.stdout or f'exit {p.returncode}').strip() if not ok_path else \
              f"등록하지 못했다: {(reg.stderr or reg.stdout or f'exit {reg.returncode}').strip()}" if not reg_ok else \
              f"트리 대조 불일치: {got.get('tree')} != 분류 {S['tree']}"
        err = err or f'{role} 스냅숏 실패: {why[:200]}'
        if ok_path:
            subprocess.run(['bash', tool, 'remove', repo, path], capture_output=True, text=True)
    out['snapshots'] = snaps
    if err:
        out['snapshotError'] = err
sys.stdout.write(json.dumps(out, ensure_ascii=False) + '\n')
PY
}

# test-runner 를 골랐나 — 1 이면 run-tests 를 거친다(classify.sh CONTRACT: no-tests-mode-switch). 에이전트 경로는 FALLBACK 뿐이다.
tests_det() {
    python3 -c 'import json,sys
c=json.load(open(sys.argv[1]))
print(1 if "test-runner" in (c.get("selected") or {}) else 0)' "$1"
}

# 결과 자리 정리 — PF_TESTS_MAX_AGE 초(기본 24시간) 지난 <nonce> 디렉터리와 <nonce>.*.json. 실행 한도(PF_TEST_DEADLINE 기본 30분)보다
#  훨씬 길어 도는 실행을 지우지 않는다. 실패는 분류를 막지 않는다.
tests_reap() {
    python3 - "$1" "${PF_TESTS_MAX_AGE:-86400}" <<'PY' || true
import os, re, shutil, subprocess, sys, time
repo, lim = sys.argv[1], int(sys.argv[2])
p = subprocess.run(['git', '-C', repo, 'rev-parse', '--git-common-dir'], capture_output=True, text=True)
if p.returncode != 0:
    sys.exit(0)
root = os.path.join(os.path.realpath(os.path.join(repo, p.stdout.strip())), 'claude-preflight.tests')
if not os.path.isdir(root):
    sys.exit(0)
now, n = time.time(), 0
for e in os.listdir(root):
    if not re.fullmatch(r'[A-Za-z0-9]{1,64}(\.(snapshots|prepare|prior)\.json)?', e):
        continue
    f = os.path.join(root, e)
    try:
        if now - os.lstat(f).st_mtime < lim:
            continue
        shutil.rmtree(f) if os.path.isdir(f) and not os.path.islink(f) else os.unlink(f)
        n += 1
    except OSError:
        continue
if n:
    print(f'run-tests: 결과 정리 {n}개 (--older-than={lim})', file=sys.stderr)
PY
}

# 결정론 실행의 앞뒤 — plan(prepare 가 run-tests 행동을 낼 때) · after(after-tests). 근거는 DECISIONS.md 2026-12-01
#  「결정론 테스트 실행을 게이트에 잇는다」. 지적 id 는 preflight.js findingId 와 같은 계산이다 — meta-test 가 두 구현을 같은 지적으로 대조한다.
tests_gate() {
    TEV="$P/tests-evidence.py" PFRUN="$P/preflight-run.sh" SNT="$P/snapshot.sh" CC_ADAPTER="$CC_ADAPTER" ENGVER="$(pf_engine_version)" python3 - "$@" <<'PY'
import hashlib, json, os, re, shlex, subprocess, sys, tempfile, time

def out(obj):
    try:
        b = json.dumps(obj, ensure_ascii=False).encode('utf-8')
    except UnicodeEncodeError:
        b = json.dumps(obj, ensure_ascii=True).encode('ascii')
    sys.stdout.buffer.write(b + b'\n')

def die(msg, rc=2):
    print(f'preflight-run: {msg}', file=sys.stderr)
    sys.exit(rc)

def write_atomic(path, data):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix='.pf-tmp.')
    with os.fdopen(fd, 'wb') as f:
        f.write(data)
    os.replace(tmp, path)

def cmds(repo, nonce):
    p = subprocess.run(['python3', '-B', os.environ['TEV'], 'cmds', repo, nonce], capture_output=True, text=True)
    if p.returncode != 0:
        die(f'정본 명령을 만들지 못했다: {p.stderr.strip()[-200:]}', 1)
    return json.loads(p.stdout)

# CONTRACT: finding-id-is-one-function — preflight.js findingId 의 사본. test-runner 지적에 필요한 갈래만 둔다(pr-body 접기는 쓰지 않는다).
def finding_id(f, repo):
    file = str(f.get('file') or '').strip()
    r = repo.rstrip('/')
    if r and file.startswith(r + '/'):
        file = file[len(r) + 1:]
    file = re.sub(r'^.*/pf-snap\.[A-Za-z0-9]+/', '', file)
    file = re.sub(r'^\./', '', file)
    sym = re.sub(r'\(.*$', '', str(f.get('symbol') or '').strip())
    sym = re.sub(r'[^a-z0-9_$-]', '', re.split(r'::|[.#:]', sym)[-1].lower())
    return f"{f['rule']}" + (f'@{file}' if file else '') + (f'#{sym}' if sym else '')

# preflight.js recurrence 와 같은 규칙 — test-runner 가 이번에 본 파일 밖의 지적은 해소가 아니라 판단 불가다.
def recurrence(prior, current, files):
    pri = [k for k in dict.fromkeys(prior) if isinstance(k, str) and k.find(':') > 0]
    if not pri:
        return None
    cur = set(current)
    def seen(k):
        lane, i = k[:k.index(':')], k[k.index(':') + 1:]
        if lane != 'test-runner':
            return False
        if i.startswith('plan-test-not-run@'):
            return True    # 계획 테스트 사전 점검은 계획의 항목 전체를 매번 대조한다 — 파일 범위와 무관하게 본 것이다
        return '@' not in i or i[i.index('@') + 1:].split('#')[0] in files
    gone = [k for k in pri if k not in cur]
    return {'recurred': [k for k in pri if k in cur], 'resolved': [k for k in gone if seen(k)],
            'unchecked': [k for k in gone if not seen(k)], 'new': [k for k in current if k not in set(pri)]}

# 데이터 스크립트 크기 — workflow({scriptPath}) 는 UTF-8 524,288바이트까지 받는다(2026-12-01 실측: 524,288 통과·524,289 거부,
#  한글 180,000자 = 539,850바이트 거부 → 글자가 아니라 바이트). 예산은 여유를 둔 값이다.
TESTS_DATA_BUDGET = 480_000
TESTS_INVENTORY_CAP = 400   # preflight.js TESTS_INVENTORY_CAP 과 같은 값 — tracer 프롬프트에 싣는 상한

def tail(path, n=8, cap=800):
    try:
        t = open(path, 'rb').read()[-20000:].decode('utf-8', 'replace')
    except OSError:
        return ''
    t = re.sub(r'\x1b\[[0-9;]*m', '', t)
    xs = [x.rstrip() for x in t.splitlines() if x.strip()]
    return '\n'.join(xs[-n:])[-cap:]

def plan_symbol(ref):
    # findingId 는 symbol 의 마지막 구분자(:: . # :) 뒤만 쓴다 — R1/test#1 그대로면 '1' 만 남아 claim 끼리 겹친다
    return re.sub(r'[^A-Za-z0-9_-]', '-', str(ref or ''))

# 커밋 게이트 결과 재사용 판정 — tests-evidence.py reuse_check 하나다(CONTRACT: tests-reuse-is-one-function). 기록 단계가 같은 함수를 다시 돌린다.
#  근거는 DECISIONS.md 2026-12-03 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」. 검사기를 못 돌리면 재사용하지 않는다(새로 돈다).
def reuse_check(top, cls):
    p = subprocess.run(['python3', '-B', os.environ['TEV'], 'reuse-check', top], input=json.dumps(cls), capture_output=True, text=True)
    try:
        rc = json.loads(p.stdout) if p.returncode == 0 else None
    except ValueError:
        rc = None
    return rc if isinstance(rc, dict) else {'used': False, 'reason': 'checker-failed', 'detail': (p.stderr or '').strip()[-200:]}

# 재사용 판정을 관측 로그에 한 줄 남긴다(event tests-reuse) — 적중률을 실측으로 보려는 것이다(lane-cache-measure.py). 판정에 쓰지 않고, 못 써도 넘어간다.
def reuse_log(cls, rc):
    try:
        rec = {'ts': int(time.time()), 'event': 'tests-reuse', 'outcome': 'used' if rc.get('used') else 'not-used',
               'kind': cls.get('mode'), 'repo': cls.get('repo'), 'branch': cls.get('branch'),
               'engineVersion': os.environ.get('ENGVER') or None, 'classificationId': cls.get('classificationId'),
               'runNonce': cls.get('runNonce'), 'reason': rc.get('reason'), 'fromNonce': rc.get('nonce')}
        sys.dont_write_bytecode = True; sys.path.insert(0, os.environ['CC_ADAPTER']); import paths as _ccp  # 상태 경로 어댑터(lib.sh CC_ADAPTER)
        path = _ccp.log_path()
        with open(path, 'a') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    except Exception:
        pass

def reuse_line(rc):
    return {'used': True, 'fromNonce': rc['nonce']} if rc.get('used') else {'used': False, 'reason': rc.get('reason'), 'detail': rc.get('detail')}

# 결정론 실행 결과(result.json) 다음 행동 — after-tests 와 재사용(prepare)이 같이 쓴다.
#  nonce·c 는 결과를 낸 실행(재사용이면 커밋 게이트의 실행 R), cur 는 이번 분류다. reuse 가 있으면 데이터 스크립트·args.tests 에 재사용 표시를 싣는다.
#  prior 파일·스냅숏 정리는 이번 분류(cur.runNonce) 자리다 — 결정론 경로에서는 nonce 와 같다.
def next_action(nonce, c, raw, res, state, cur, reuse=None):
    top = state['repo']
    sha = hashlib.sha256(raw).hexdigest()
    wfo = state['workflow']
    st = res.get('status')
    extra = {'testsReuse': reuse_line(reuse)} if reuse else {}

    # 계획 테스트 사전 점검 — PASS 일 때만 본다(FAIL 은 이미 tests-failed 이고, 실패 항목을 다시 지적하지 않는다). 판정은
    #  tests-evidence.py plan_tests 하나다(CONTRACT: plan-test-match-is-one-function). 적용 조건(PR·all 게이트 + 계획 FOUND)도 그 함수가 본다.
    plan_tests = None
    if st == 'PASS':
        p = subprocess.run(['python3', '-B', os.environ['TEV'], 'plan-tests'], input=json.dumps({'classify': cur, 'result': res}),
                           capture_output=True, text=True)
        try:
            plan_tests = json.loads(p.stdout) if p.returncode == 0 else None
        except ValueError:
            plan_tests = None
        if not isinstance(plan_tests, dict):
            die(f'계획 테스트 사전 점검을 돌리지 못했다: {p.stderr.strip()[-200:]}', 1)
        if not plan_tests.get('applies'):
            plan_tests = None

    if plan_tests and plan_tests.get('notRun'):
        res = dict(res)
        res['findings'] = [{'rule': 'plan-test-not-run', 'blocking': True, 'logs': [],
                            'file': (r.get('missingFiles') or [''])[0],
                            'symbol': plan_symbol(r['ref']),
                            'summary': f"{r['ref']}: 계획이 지목한 테스트가 실행되지 않았다 — {r['evidence']}",
                            'tail': '\n'.join([r['evidence']] + ([f"그 파일에서 실행된 이름(일부): {'; '.join(r['candidates'])}"] if r.get('candidates') else [])
                                              + ['테스트를 추가하거나 이름을 계획과 맞춰라. 계획의 test 를 고치면 재승인(plan.sh approve)이 필요하다.'])}
                           for r in plan_tests['items'] if r['status'] == 'not-run'] + [f for f in res.get('findings') or [] if not f.get('blocking')]
        st = 'PLAN-NOT-RUN'

    if st == 'PASS':
        fs = [f for f in res.get('findings') or [] if not f.get('blocking')]
        ck = res.get('checks') or {}
        parts = []
        for k in ('tsc', 'jest', 'eslint'):
            x = ck.get(k) or {}
            if x.get('ran'):
                parts.append(f"{k} exit {x.get('exit')} " + (f"errors {x.get('errors', 0)} warnings {x.get('warnings', 0)}" if k == 'eslint'
                                                              else f"new {len(x.get('new') or [])} preexisting {len(x.get('preexisting') or [])}"))
        for su in res.get('suites') or []:
            parts.append(f"{su.get('name')}: exit {su.get('exit')} {su.get('summary') or ''}".strip())
        if reuse:
            parts.insert(0, f"재사용: 커밋 게이트 실행 nonce {nonce} (같은 트리 {str(res.get('tree'))[:12]}, 실패 0)")
        # 데이터 스크립트는 workflow({scriptPath}) 의 크기 한도(UTF-8 524,288바이트, 2026-12-01 실측) 안에 들어야 한다. inventory 는
        #  실패 → 이 분류의 test-runner 파일 → 나머지 순으로 앞 TESTS_INVENTORY_CAP 건만 싣고, 전체 건수를 inventoryTotal 로 단다
        #  (전체는 resultsPath/result.json — 그 바이트는 resultSha256 으로 결속돼 있다). 그래도 예산을 넘으면 inventory·findings 를 반씩 줄인다.
        inv = res.get('inventory') or []
        tfs = set(state.get('testFiles') or [])
        inv_sorted = ([x for x in inv if not x.get('passed')] + [x for x in inv if x.get('passed') and x.get('file') in tfs]
                      + [x for x in inv if x.get('passed') and x.get('file') not in tfs])
        keep_inv = min(len(inv), TESTS_INVENTORY_CAP)
        fl = [{k: f.get(k) for k in ('rule', 'file', 'symbol', 'summary')} for f in fs]
        keep_fs = len(fl)
        rfrom = {'nonce': nonce, 'mode': 'commit', 'receipt': reuse['receipt']} if reuse else None
        while True:
            payload = {'nonce': nonce, 'resultSha256': sha, 'status': st, 'tree': res.get('tree'), 'runner': res.get('runner'),
                       'findings': fl[:keep_fs], 'metrics': ' · '.join(parts)[:1500], 'mutations': res.get('mutations'),
                       'inventory': inv_sorted[:keep_inv], 'resultsPath': c['resultDir'],
                       # 결정론으로 닫힌 계획 테스트 항목 — preflight.js 가 tracer 의 상류 보고(tested[]·planTests)에 싣는다
                       **({'planTests': plan_tests} if plan_tests else {}),
                       # 재사용 — preflight.js 가 이번 분류(forRunNonce)의 것인지 대조하고 표시를 via run-tests-reuse 로 단다
                       **({'reusedFrom': rfrom, 'forRunNonce': cur.get('runNonce')} if rfrom else {})}
            if keep_inv < len(inv):
                payload['inventoryTotal'] = len(inv)
            if keep_fs < len(fl):
                payload['findingsTotal'] = len(fl)
            text = json.dumps(payload, ensure_ascii=False)
            # ensure_ascii=False — 한도는 바이트라 한글을 \uXXXX(6바이트)로 풀지 않고 UTF-8(3바이트)로 둔다
            body = ('export const meta = { name: "preflight-tests-data", '
                    'description: "run-tests result digest carried as one string literal (no agents)" };\n'
                    f'return {json.dumps(text, ensure_ascii=False)};\n').encode('utf-8')
            if len(body) <= TESTS_DATA_BUDGET:
                break
            if keep_inv > 0:
                keep_inv //= 2
            elif keep_fs > 0:
                keep_fs //= 2
            else:
                die(f'테스트 결과 데이터 스크립트가 inventory·findings 없이도 {len(body)}바이트다(예산 {TESTS_DATA_BUDGET}) — mutations 를 확인해라')
        dest = os.path.join(os.path.realpath(state['clsDir']), 'claude-preflight.tests.wf.js')
        write_atomic(dest, body)
        o = json.loads(json.dumps(wfo))
        o['args']['tests'] = {'nonce': nonce, 'resultSha256': sha, 'script': dest,
                              'sha256': hashlib.sha256(text.encode('utf-8')).hexdigest(), **({'reusedFrom': rfrom} if rfrom else {})}
        o.update(extra)
        out(o)
        sys.exit(0)

    if st == 'FALLBACK':
        o = json.loads(json.dumps(wfo))
        o['args']['testsFallback'] = {'nonce': nonce, 'resultSha256': sha, 'runner': res.get('runner')}
        o['note'] = ('러너를 정하지 못했다(' + str((res.get('runner') or {}).get('basis')) + ') — test-runner 에이전트가 돈다. '
                     '기록은 이 nonce 의 FALLBACK 결과를 증거로 에이전트 결과를 받는다.')
        out(o)
        sys.exit(0)

    # FAIL·PLAN-NOT-RUN — 워크플로를 띄우지 않는다. 지적 id 는 워크플로와 같은 계산이고 다음 라운드 --prior 의 입력이다.
    #  PLAN-NOT-RUN 은 테스트는 통과했지만 계획이 지목한 테스트가 실행 목록에 없는 경우다(blocking plan-test-not-run).
    fs = res.get('findings') or []
    ids = list(dict.fromkeys('test-runner:' + finding_id(f, top) for f in sorted(fs, key=lambda f: not f.get('blocking'))))
    own = cmds(top, str(cur.get('runNonce') or nonce))
    prior_file = own['resultDir'] + '.prior.json'
    args = wfo['args']
    # 다음 라운드의 --prior 는 test-runner id 먼저, 이어서 직전 라운드의 다른 lane id(이번에 워크플로가 안 돌아 다시 보지 못한 것)를
    #  중복 없이 그대로 넘긴다 — 버리면 다음 라운드에서 그 lane 이 같은 지적을 내도 재발이 아니라 새 지적으로 센다.
    carry = [k for k in (args.get('priorFindings') or [])
             if isinstance(k, str) and k.find(':') > 0 and not k.startswith('test-runner:')]
    os.makedirs(os.path.dirname(prior_file), exist_ok=True)
    write_atomic(prior_file, json.dumps(list(dict.fromkeys(ids + carry)), ensure_ascii=False).encode('utf-8'))
    rnd = int(args.get('round') or 1)
    failed = []
    for f in [f for f in fs if f.get('blocking')]:
        logs = [os.path.join(c['resultDir'], x) for x in (f.get('logs') or [])]
        failed.append({'rule': f.get('rule'), 'file': f.get('file'), 'symbol': f.get('symbol'), 'summary': f.get('summary'),
                       'log': logs[0] if logs else None, 'tail': tail(logs[0]) if logs else (f.get('tail') or '')})
    subprocess.run(['bash', os.environ['SNT'], 'reap', top, f"--key={cur.get('runNonce') or nonce}"], capture_output=True, text=True)
    nxt = ['bash', os.environ['PFRUN'], 'prepare', top, args.get('mode') or 'commit', f'--round={rnd + 1}', f'--prior={prior_file}',
           *(state.get('clsArgs') or [])]
    out({'action': 'tests-failed', 'round': rnd, 'nonce': nonce, 'resultsPath': c['resultDir'], 'failed': failed,
         'findingIds': ids, 'recurrence': recurrence(args.get('priorFindings') or [], ids, set(state.get('testFiles') or [])),
         'priorFile': prior_file,
         **({'planNotRun': plan_tests['notRun']} if st == 'PLAN-NOT-RUN' else {}), **extra,
         'next': '워크플로를 띄우지 않는다. failed 의 log·tail 을 보고 고친 뒤 스테이징하고 다음 명령으로 다시 시작해라: '
                 + ' '.join(shlex.quote(x) for x in nxt)})
    sys.exit(0)

sub = sys.argv[1]
if sub == 'plan':
    top, clsf, wfout, clsdir, cls_args = sys.argv[2:7]
    cls = json.load(open(clsf))
    nonce = cls['runNonce']
    wfo = json.load(open(wfout))
    state = {'nonce': nonce, 'repo': top, 'workflow': wfo, 'clsDir': clsdir, 'clsArgs': json.loads(cls_args),
             'testFiles': (cls.get('selected') or {}).get('test-runner') or []}
    rc = reuse_check(top, cls)
    if rc.get('used'):
        # 커밋 게이트 결과 재사용 — run-tests 를 내지 않고 그 결과로 다음 행동을 바로 낸다. 판정 사이에 결과가 바뀌었으면 새로 돈다.
        rc_c = cmds(top, rc['nonce'])
        try:
            raw = open(os.path.join(rc_c['resultDir'], 'result.json'), 'rb').read()
            res = json.loads(raw)
        except Exception:
            raw, res = b'', None
        if res is None or hashlib.sha256(raw).hexdigest() != rc['resultSha256']:
            rc = {'used': False, 'reason': 'result-sha-differs', 'detail': '재사용 판정 뒤 result.json 이 바뀌었다'}
        else:
            reuse_log(cls, rc)
            next_action(rc['nonce'], rc_c, raw, res, state, cls, reuse=rc)
    reuse_log(cls, rc)
    c = cmds(top, nonce)
    os.makedirs(os.path.dirname(c['snapshots']), exist_ok=True)
    snaps = {k: wfo['args'][k] for k in ('snapshots', 'snapshotError') if k in wfo['args']}
    write_atomic(c['snapshots'], json.dumps(snaps, ensure_ascii=False).encode('utf-8'))
    state['afterCmd'] = c['after']
    write_atomic(c['resultDir'] + '.prepare.json', json.dumps(state, ensure_ascii=False).encode('utf-8'))
    out({'action': 'run-tests', 'nonce': nonce, 'startCmd': c['start'], 'waitCmd': c['wait'], 'afterCmd': c['after'],
         'selected': wfo['selected'], 'summary': wfo['summary'], 'testsReuse': reuse_line(rc),
         **({'reviewReuse': wfo['reviewReuse']} if 'reviewReuse' in wfo else {}),
         **({'reviewReuseOutlook': wfo['reviewReuseOutlook']} if 'reviewReuseOutlook' in wfo else {}),
         'next': 'startCmd 를 한 번 실행하고, waitCmd 를 완료 줄(pf-tests-done)이 나올 때까지 같은 글자로 반복해라 — 호출마다 별도 Bash 호출로, '
                 'timeout·run_in_background 없이. 완료되면 afterCmd 를 실행해 다음 행동을 받는다. 세 명령을 고치지 말고(afterCmd 뒤 파이프·리다이렉트는 된다) 결과 디렉터리를 셸로 '
                 '만지지 마라(기록 단계가 전사에서 글자 그대로 대조한다).'})
    sys.exit(0)

if sub != 'after':
    die(f'모르는 하위 명령: {sub}')
repo, nonce = sys.argv[2:4]
if not re.fullmatch(r'[A-Za-z0-9]{1,64}', nonce):
    die(f'nonce 는 영숫자다: {nonce!r}')
c = cmds(repo, nonce)
try:
    state = json.load(open(c['resultDir'] + '.prepare.json', encoding='utf-8'))
except Exception:
    die(f'prepare 가 시작한 nonce 가 아니다(상태 파일 없음): {nonce} — prepare 부터 다시 돌려라')
rp = os.path.join(c['resultDir'], 'result.json')
try:
    raw = open(rp, 'rb').read()
    res = json.loads(raw)
except Exception:
    die(f'결과가 아직 없다: {rp} — waitCmd 를 완료 줄이 나올 때까지 반복한 뒤 다시 불러라')
top = state['repo']
gd = subprocess.run(['git', '-C', top, 'rev-parse', '--absolute-git-dir'], capture_output=True, text=True).stdout.strip()
try:
    cur = json.load(open(os.path.join(gd, 'claude-preflight.classify.json')))
except Exception:
    cur = {}
if res.get('runNonce') != nonce or cur.get('runNonce') != nonce:
    die(f'분류가 바뀌었다(지금 분류의 runNonce {cur.get("runNonce")}, 결과 {res.get("runNonce")}, 요청 {nonce}) — prepare 부터 다시 돌려라')
next_action(nonce, c, raw, res, state, cur)
PY
}

case "$sub" in
after-tests)
    [ -n "${1:-}" ] || { echo "usage: preflight-run.sh after-tests <repo> <nonce>" >&2; exit 2; }
    tests_gate after "$repo" "$1"
    exit $?
    ;;
snapshots)
    [ -n "${1:-}" ] && [ -f "$1" ] || { echo "usage: preflight-run.sh snapshots <repo> <분류 JSON 파일>" >&2; exit 2; }
    top=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || { echo "git 레포가 아니다: $repo" >&2; exit 2; }
    make_snapshots "$top" "$1"
    exit $?
    ;;
gate-args)
    gd=$(git -C "$repo" rev-parse --absolute-git-dir) || exit 1
    top=$(git -C "$repo" rev-parse --show-toplevel) || exit 1
    "$P/snapshot.sh" reap "$top" "--older-than=${PF_SNAP_MAX_AGE:-86400}" >&2   # prepare 와 같은 정리(아래 prepare 주석)
    classify_once "$repo" "$@" || exit $?
    [ "$(tests_det "$tmp/cls.json")" = 1 ] && { echo "test-runner 를 고른 분류다 — gate-args 가 아니라 prepare 로 돌려라(run-tests 를 거친다)" >&2; exit 2; }
    python3 "$P/adapters/claude-code/cls-data-script.py" "$repo" "$gd/claude-preflight.classify.json" "$sha" "${PF_CLS_DIR:-$gd}" > "$tmp/keys.json" || exit $?
    # 스냅숏도 prepare 와 같이 싣는다 — 이 경로로 만든 args 에 스냅숏이 없으면 체크아웃이 필요한 lane 이 ERROR 다.
    make_snapshots "$top" "$tmp/cls.json" > "$tmp/snaps.json" 2>"$tmp/snap.err" \
        || { echo "스냅숏 단계를 실행하지 못했다 — args 를 만들지 않는다: $(tail -2 "$tmp/snap.err")" >&2; exit 1; }
    python3 -c 'import json,sys
d = json.load(open(sys.argv[1])); d.update(json.load(open(sys.argv[2])))
sys.stdout.write(json.dumps(d, ensure_ascii=False) + "\n")' "$tmp/keys.json" "$tmp/snaps.json"
    exit $?
    ;;
prepare) ;;
*) echo "$usage" >&2; exit 2 ;;
esac

mode="${1:-}"
case "$mode" in commit|pr|all) shift ;; *) echo "mode 는 commit|pr|all 이다: '${mode}' — $usage" >&2; exit 2 ;; esac
round=1; prior=''; body=''; cls_args=(); no_pre=''; pre_args=()
for _f in "$@"; do
    case "$_f" in
        --round=*) round="${_f#--round=}"
            case "$round" in ''|0*|*[!0-9]*) echo "--round 는 1 이상의 정수다: '$round'" >&2; exit 2 ;; esac ;;
        --prior=?*) prior="${_f#--prior=}" ;;
        --prior=) echo "--prior 에 파일이 없다" >&2; exit 2 ;;
        # 사전 검사 끄기 — classify.sh 는 모르는 플래그라 여기서 소비한다. 다음 라운드 명령(next)에 그대로 싣는다.
        --no-precheck=?*)
            IFS=, read -ra _np <<< "${_f#--no-precheck=}"
            for _x in "${_np[@]}"; do
                case "$_x" in format|plan-qa) ;; *) echo "--no-precheck 값은 format·plan-qa(쉼표로 여럿)다: '$_x'" >&2; exit 2 ;; esac
            done
            no_pre="${no_pre:+$no_pre,}${_f#--no-precheck=}"; pre_args+=("$_f") ;;
        --no-precheck=) echo "--no-precheck 에 값이 없다 (format·plan-qa)" >&2; exit 2 ;;
        *) [ "${_f#--body-file=}" != "$_f" ] && body="${_f#--body-file=}"
           cls_args+=("$_f") ;;
    esac
done
top=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || { echo "git 레포가 아니다: $repo" >&2; exit 2; }
gd=$(git -C "$top" rev-parse --absolute-git-dir) || exit 1
# 오래된 스냅숏 정리 — 기록되지 않은 라운드(FAIL·중단·측정)의 스냅숏은 기록 성공 때의 정리를 받지 못한다.
#  나이로만 고른다: 등록 파일은 그 스냅숏을 만든 게이트가 아직 도는지 모른다(워크플로는 셸이 없어 생존 신호를 남기지 못한다).
#  같은 레포에서 다른 세션의 게이트가 겹쳐 돌 수 있으므로, 게이트 한 번(워크플로 + QA)보다 훨씬 긴 나이만 지운다 — 기본 24시간.
#  PF_SNAP_MAX_AGE(초)는 meta-test 가 나이 경계를 시험하는 자리다.
"$P/snapshot.sh" reap "$top" "--older-than=${PF_SNAP_MAX_AGE:-86400}" >&2
# --prior 는 분류 전에 읽는다 — 형식이 틀리면 분류를 돌리지 않는다.
if [ -n "$prior" ]; then
    python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
assert isinstance(d, list) and all(isinstance(x, str) for x in d), "문자열 배열이 아니다"
json.dump(d, open(sys.argv[2], "w"))' "$prior" "$tmp/prior.json" 2>"$tmp/py.err" \
      || { echo "--prior 파일이 findingIds JSON 배열이 아니다: $prior ($(tail -1 "$tmp/py.err"))" >&2; exit 2; }
fi
# 결과 자리 정리는 --prior 를 복사한 뒤다 — --prior 가 결과 자리의 오래된 <nonce>.prior.json 이어도 먼저 지우지 않는다.
tests_reap "$top"

classify_once "$top" "$mode" ${cls_args[@]+"${cls_args[@]}"} || exit $?
python3 -c 'import hashlib,sys; sys.exit(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest() != sys.argv[2])' "$tmp/cls.json" "$sha" \
    || { echo "분류 출력이 classify-sha256 과 다르다 — args 를 만들지 않는다" >&2; exit 1; }
pf_fast_plan "$tmp/cls.json" "$tmp/lanes.json" > "$tmp/plan.json" 2>"$tmp/py.err" \
    || { echo "분류 출력을 읽지 못했다 — args 를 만들지 않는다: $(tail -2 "$tmp/py.err")" >&2; exit 1; }

# JSON 한 줄을 낸다 — 경로가 실리므로 lib.sh json-out 규칙(UTF-8 로 못 쓰면 ASCII 이스케이프)을 따른다.
emit() {
    python3 - "$tmp/plan.json" "$@" <<'PY'
import json, os, sys
plan = json.load(open(sys.argv[1]))
kv = dict(a.split('=', 1) for a in sys.argv[2:])
out = {'action': kv['action']}
if kv['action'] == 'recorded':
    out.update(via='fast-path', repo=kv['repo'], mode='commit')
else:
    out['scriptPath'] = kv['scriptPath']
    args = {'repo': kv['repo'], 'mode': kv['mode'], 'round': int(kv['round'])}
    args.update(json.load(open(kv['keys'])))
    if kv.get('body'):
        args['prBodyFile'] = os.path.abspath(kv['body'])
    if kv.get('prior'):
        args['priorFindings'] = json.load(open(kv['prior']))
    if kv.get('snaps'):
        args.update(json.load(open(kv['snaps'])))
    # 커밋 게이트 리뷰 재사용(review_gate) — 쓰면 args.reviewReuse 로 워크플로에 넘긴다(preflight.js 가 code-reviewer 를 합성한다)
    rv = json.load(open(kv['review'])) if kv.get('review') else None
    if rv and rv.get('used'):
        args['reviewReuse'] = {'nonce': rv['nonce'], 'forRunNonce': rv['forRunNonce'], 'receipt': rv.get('receipt')}
    if rv and 'code-reviewer' in (plan.get('selected') or []):
        out['reviewReuse'] = ({'used': True, 'fromNonce': rv['nonce']} if rv.get('used')
                              else {'used': False, 'reason': rv.get('reason'), 'detail': rv.get('detail')})
    out['args'] = args
    _ol = os.environ.get('PF_OUTLOOK_FILE')
    if _ol and os.path.isfile(_ol):
        out['reviewReuseOutlook'] = json.load(open(_ol))
out['selected'] = plan['selected']
out['summary'] = plan['summary']
if kv['action'] == 'recorded':
    out['next'] = f"git -C '{kv['repo']}' commit 을 별도 Bash 호출로 실행해라 (스테이징과 같은 호출에 넣지 마라)"
# CONTRACT: json-out-is-one-function — 정본은 lib.sh.
try:
    b = json.dumps(out, ensure_ascii=False).encode('utf-8')
except UnicodeEncodeError:
    b = json.dumps(out, ensure_ascii=True).encode('ascii')
sys.stdout.buffer.write(b + b'\n')
PY
}


# PR 사전 검사 — 결정론으로 판정되는 blocking 을 워크플로·run-tests 앞에서 잡는다(PR·all 만). 근거는 DECISIONS.md 2026-12-07
#  「PR 게이트 사전 검사」. 검사는 둘이고 각각 워크플로 lane 과 같은 판정이다:
#   format  — pr-format-check.sh --json 을 pr-quality 프롬프트와 같은 repo·base·body-file 로 돌려 blocking(error)만 센다. advisory 는 lane 이 다시 본다.
#   plan-qa — 계획의 QA 항목(qaCoverage)이 하나 이상인데 이 계획으로 세는 QA 기록(ignored·error 아님 — carried 는 센다)이 0건. preflight.js
#             tracer 프롬프트가 기록을 세는 규칙과 같다. 기록이 있으면 항목 일부만 덮어도 tracer 에 둔다.
#  실패면 stdout 에 precheck-failed 한 줄을 쓴다(tests-failed 와 같은 모양). 통과·건너뜀은 stdout 이 비고 지금 경로 그대로다.
#  검사기를 돌리지 못하면 막지 않는다 — 같은 검사를 워크플로 lane 이 한다. 결과는 관측 로그 event precheck 로 남긴다(판정에 쓰지 않는다).
#  PF_PRECHECK=0 이면 둘 다 건너뛴다. --no-precheck=<format|plan-qa,…> 는 그 검사만 건너뛴다 — 건너뛴 판정은 워크플로 lane 이 지금처럼 낸다.
# 금지어 검사(deny-terms) — 분류의 denyTerms(프로필 deny-terms 조정의 결정론 검사)가 HITS·SCAN_ERROR 면 **모든 mode** 에서 precheck-failed 다.
#  사전 검사 스위치(PF_PRECHECK·--no-precheck)의 대상이 아니다 — 끌 수 없다. 아홉째 인자 scope 가 deny 면(commit 모드) 이 검사만 한다.
#  지적에는 위치(파일:줄·커밋 sha7·body·msg)와 목록 파일의 줄 번호만 싣는다 — 금지어도 줄 내용도 싣지 않는다. 로그에는 rule 이름만 남는다.
# QA 세션 점검(qa-session) — 분류의 laneMeta['qa-runner'].sessions(--qa-session 선언마다 카테고리 규칙 qa_session 의 답)에
#  OK 아닌 것이 있으면 **모든 mode** 에서 precheck-failed 다. 금지어처럼 스위치 대상이 아니다 — 선언이 켜고, 선언을 빼면 꺼진다.
precheck_gate() {
    CHK="$P/pr-format-check.sh" PFRUN="$P/preflight-run.sh" CC_ADAPTER="$CC_ADAPTER" ENGVER="$(pf_engine_version)" python3 - "$@" <<'PY'
import json, os, re, shlex, subprocess, sys, tempfile, time
top, clsf, mode, body, skip, rnd, priorf, pass_args, scope = sys.argv[1:10]
cls = json.load(open(clsf))
skip = set(x for x in skip.split(',') if x)
sel = cls.get('selected') or {}
lm = cls.get('laneMeta') or {}

def log(outcome, rules, ran, skipped, **kw):
    try:
        rec = {'ts': int(time.time()), 'event': 'precheck', 'outcome': outcome, 'rules': rules, 'checks': ran, 'skipped': skipped,
               'kind': cls.get('mode') or mode, 'repo': cls.get('repo'), 'branch': cls.get('branch'),
               'engineVersion': os.environ.get('ENGVER') or None, 'classificationId': cls.get('classificationId'),
               'runNonce': cls.get('runNonce'), **kw}
        sys.dont_write_bytecode = True; sys.path.insert(0, os.environ['CC_ADAPTER']); import paths as _ccp  # 상태 경로 어댑터(lib.sh CC_ADAPTER)
        with open(_ccp.log_path(), 'a') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    except Exception:
        pass

# (0) 금지어 — 스위치와 무관하게 먼저 본다.
dt = cls.get('denyTerms') if isinstance(cls.get('denyTerms'), dict) else None
dt_failed, dt_ids = [], []
if dt is not None and dt.get('status') != 'CLEAN':
    def _loc(h):
        w = h.get('where')
        if w == 'binary':
            return f"binary {h.get('file')} (검사할 수 없는 내용(NUL 포함) — 텍스트(UTF-8)로 바꾸거나 이 레포에 넣지 않는다)"
        if w == 'commit-binary':
            return f"commit-binary {h.get('commit')} {h.get('file')} (그 커밋에만 남은 검사할 수 없는 내용(NUL 포함) — 이력에서 없앤다)"
        at = (f"{h.get('file')}:{h.get('line')}" if w == 'line' else h.get('file') if w == 'path'
              else f"{h.get('commit')} {h.get('file')}:{h.get('line')}" if w == 'commit-line'
              else f"{h.get('commit')} {h.get('file')}" if w == 'commit-path'
              else f"{h.get('commit')}:{h.get('line')}" if w == 'commit-msg' else f"{w}:{h.get('line')}")
        return f"{w} {at} (목록 {h.get('term')}번째 줄)"
    hits = [h for h in (dt.get('hits') or []) if isinstance(h, dict)]
    if dt.get('status') == 'HITS' and hits:
        more = (dt.get('hitsTruncated') or 0) + max(0, len(hits) - 20)
        dt_failed.append({'lane': 'deny-terms', 'rule': 'deny-terms/hit', 'symbol': '',
                          'summary': f"프로필 {dt.get('file')}({dt.get('adjustment')})의 금지어가 변경에 들어갔다 — {len(hits) + (dt.get('hitsTruncated') or 0)}곳: "
                                     + '; '.join(_loc(h) for h in hits[:20]) + (f' 외 {more}곳' if more else ''),
                          'fix': '그 자리에서 금지어를 지우거나 일반 명칭으로 바꾼 뒤 스테이징해라(커밋 메시지·PR 본문이면 초안을 고친다). '
                                 'commit-line·commit-path·commit-binary 는 지금 트리에는 없고 그 커밋에만 남은 것이다 — 브랜치 이력을 다시 써서(그 커밋을 고치거나 합쳐) 없앤다. '
                                 '목록은 프로필이 가리키는 파일이고 이 검사는 끌 수 없다'})
        dt_ids = list(dict.fromkeys(
            f"deny-terms:hit#binary:{h.get('file')}" if h.get('where') == 'binary' else
            f"deny-terms:hit#{h.get('where')}:{h.get('commit') + '/' if h.get('file') and h.get('commit') else ''}{h.get('file') or h.get('commit') or ''}:{h.get('line') if h.get('line') is not None else ''}:{h.get('term')}"
            for h in hits))
    else:
        dt_failed.append({'lane': 'deny-terms', 'rule': 'deny-terms/scan-error', 'symbol': '',
                          'summary': f"프로필 {dt.get('file')}({dt.get('adjustment')})의 금지어 검사를 끝내지 못했다 — {dt.get('reason') or dt.get('status')}",
                          'fix': '사유(목록 파일·범위·--body-file/--msg-file 경로)를 고친 뒤 다시 돌려라. 판정이 서지 않으면 막는다'})
        dt_ids = ['deny-terms:scan-error']

# (0') QA 세션 — --qa-session 으로 선언한 세션이 보관함에 없거나 만료면 막는다. 선언이 없으면 돌지 않는다.
#  금지어처럼 스위치와 무관하다 — 선언 자체가 켜는 것이고, 끄려면 선언을 뺀다. 경로 외에 토큰 값은 여기 오지 않는다.
_qm = lm.get('qa-runner') if isinstance(lm.get('qa-runner'), dict) else {}
qs = [x for x in (_qm.get('sessions') or []) if isinstance(x, dict)]
qs_ids = []
_QS_SAY = {'MISSING': '보관함에 없다', 'EXPIRED': '만료됐다', 'ERROR': '점검하지 못했다',
           'UNSUPPORTED': '이 카테고리에는 세션 점검 규칙이 없다'}
for x in qs:
    st = x.get('status')
    if st == 'OK':
        continue
    who = f"{x.get('role')}" + (f":{x.get('site')}" if x.get('site') else '')
    dt_failed.append({'lane': 'qa-session', 'rule': f"qa-session/{str(st).lower()}", 'symbol': '',
                      'summary': f"QA 세션 {who} — {_QS_SAY.get(st, st)}" + (f" ({x.get('reason')})" if x.get('reason') else ''),
                      'fix': x.get('fix') or ('사용자에게 그 역할·사업지 세션을 넣어 달라고 요청한 뒤 다시 돌려라. '
                                             '재발급·다른 역할 토큰으로 대신하기는 하지 않는다. 세션이 필요 없는 QA 면 --qa-session 을 뺀다')})
    qs_ids.append(f"qa-session:{str(st).lower()}#{who}")
dt_ids = dt_ids + qs_ids

ran, skipped, failed, errors = (['deny-terms'] if dt is not None else []) + (['qa-session'] if qs else []), sorted(skip), list(dt_failed), []
adv_rules = set()

if scope == 'deny' or os.environ.get('PF_PRECHECK', '1') == '0':
    if not failed:
        if scope != 'deny':
            log('skipped', [], ran, ['format', 'plan-qa'], reason='PF_PRECHECK=0')
        elif ran:
            log('pass', [], ran, [])
        sys.exit(0)
    if scope != 'deny':
        skipped = ['format', 'plan-qa']
    skip = {'format', 'plan-qa'}

# (a) 형식 — 검사기 명령은 preflight.js 의 pr-quality 프롬프트와 같은 인자다(repo · laneMeta base · prBodyFile).
if 'format' not in skip and 'pr-quality' in sel:
    ran.append('format')
    pq = lm.get('pr-quality') or {}
    argv = [os.environ['CHK'], '--json', top] + (['--base', pq['base']] if pq.get('base') else []) \
         + (['--body-file', os.path.abspath(body)] if body else [])
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=60)
        d = json.loads(p.stdout) if p.returncode in (0, 1) else None
        why = f'rc={p.returncode} {(p.stderr or "").strip()[-160:]}'
    except (OSError, subprocess.SubprocessError, ValueError) as e:
        d, why = None, f'{type(e).__name__}: {e}'[:200]
    if not isinstance(d, dict):
        errors.append(f'format: 검사기 {why}')
    else:
        for f in d.get('findings') or []:
            if not f.get('blocking'):
                # advisory 는 막지 않지만 남아 있다 — 재발 셈에서 해소로 치지 않는다(seen)
                adv_rules.add(str(f.get('rule')))
                continue
            # 커밋 지적의 symbol 은 커밋 sha 앞 7자다(preflight.js SYMBOL_HINT pr-quality) — 검사기 메시지 머리의 `<sha>` 에서 뜬다
            m = re.match(r'^`([0-9a-f]{7,40})`', str(f.get('message') or '')) if str(f.get('rule', '')).startswith('commit') else None
            failed.append({'lane': 'pr-quality', 'rule': f.get('rule'), 'symbol': m.group(1)[:7] if m else '',
                           'summary': f.get('message'), **({'fix': f['fix']} if f.get('fix') else {})})

# (b) 계획 QA 기록 누락 — tracer 메타(classify.sh _trace_inputs)의 qaCoverage·qaRecords 로 본다.
if 'plan-qa' not in skip and 'requirements-tracer' in sel:
    ran.append('plan-qa')
    tm = lm.get('requirements-tracer') or {}
    cov = tm.get('qaCoverage') or {}
    recs = tm.get('qaRecords') or []
    counted = [r for r in recs if isinstance(r, dict) and not r.get('ignored') and not r.get('error')]
    if cov and not counted:
        why = '; '.join(f"{r.get('commit')}: {r.get('ignored') or ('읽기 실패' if r.get('error') else '?')}" + (f" ({r.get('planId')})" if r.get('planId') else '')
                        for r in recs if isinstance(r, dict))
        failed.append({'lane': 'requirements-tracer', 'rule': 'qa-records-missing', 'symbol': '',
                       'summary': f"계획 {(tm.get('plan') or {}).get('planId')} 의 QA 항목 {len(cov)}개({', '.join(cov)})를 닫을 QA 기록이 브랜치에 없다 — "
                                  + (f"기록 {len(recs)}건은 세지 않는다({why})" if recs else '기록 0건'),
                       'fix': 'dev 배포 뒤 커밋 게이트 --qa 로 QA 기록을 남긴다. QA 를 일부러 돌리지 않는 PR 이면 --no-precheck=plan-qa 로 다시 시작해 '
                              'requirements-tracer 판정(승인)으로 넘긴다'})

if not failed:
    log('pass' if ran else 'skipped', [], ran, skipped, **({'errors': errors} if errors else {}))
    sys.exit(0)

# 지적 id — 워크플로가 같은 지적에 쓰는 형식이다. pr-quality 는 preflight.js findingId(rule·symbol, 파일 없음),
#  requirements-tracer 는 어휘 없는 lane 이라 lane 이 지은 id 를 쓴다 — 실측 최빈 id(qa-records-missing)를 고정한다.
def fid(f):
    sym = re.sub(r'[^a-z0-9_$-]', '', f['symbol'].lower())
    return f"{f['lane']}:{f['rule']}" + (f'#{sym}' if sym else '')
ids = list(dict.fromkeys(dt_ids + [fid(f) for f in failed if f['lane'] not in ('deny-terms', 'qa-session')]))
try:
    prior = [k for k in json.load(open(priorf)) if isinstance(k, str) and k.find(':') > 0] if priorf else []
except (OSError, ValueError, TypeError):
    prior = []
prior = list(dict.fromkeys(prior))
fmt_rules = set()
if 'format' in ran:
    try:
        fmt_rules = set(json.loads(subprocess.run([os.environ['CHK'], '--rules'], capture_output=True, text=True, timeout=20).stdout))
    except (OSError, subprocess.SubprocessError, ValueError):
        fmt_rules = set()
# 해소는 이번 사전 검사가 실제로 본 지적만 말한다 — 검사기 rule 의 pr-quality 지적 · plan-qa 의 고정 id. 나머지는 unchecked 다.
def seen(k):
    lane, i = k.split(':', 1)
    if lane == 'pr-quality':
        r = i.split('#')[0].split('@')[0]
        return r in fmt_rules and r not in adv_rules
    if lane in ('deny-terms', 'qa-session'):
        return lane in ran
    return 'plan-qa' in ran and k == 'requirements-tracer:qa-records-missing'
cur = set(ids)
gone = [k for k in prior if k not in cur]
recur = {'recurred': [k for k in prior if k in cur], 'resolved': [k for k in gone if seen(k)],
         'unchecked': [k for k in gone if not seen(k)], 'new': [k for k in ids if k not in set(prior)]} if prior else None
# priorFile 은 tests-failed 와 같은 자리(<공통 gitdir>/claude-preflight.tests/<runNonce>.prior.json — 24시간 정리 대상)다.
#  이번 id 다음에 본 적 없는 직전 id 를 잇는다 — 워크플로가 안 돌아 다시 보지 못한 지적의 재발 셈을 잇는다.
cd = subprocess.run(['git', '-C', top, 'rev-parse', '--git-common-dir'], capture_output=True, text=True).stdout.strip()
root = os.path.join(os.path.realpath(os.path.join(top, cd)), 'claude-preflight.tests')
os.makedirs(root, exist_ok=True)
prior_file = os.path.join(root, f"{cls.get('runNonce') or 'precheck'}.prior.json")
fd, tmpf = tempfile.mkstemp(dir=root, prefix='.pf-tmp.')
with os.fdopen(fd, 'wb') as fh:
    fh.write(json.dumps(list(dict.fromkeys(ids + (recur['unchecked'] if recur else []))), ensure_ascii=False).encode('utf-8'))
os.replace(tmpf, prior_file)
nxt = ['bash', os.environ['PFRUN'], 'prepare', top, mode, f'--round={int(rnd) + 1}', f'--prior={prior_file}', *json.loads(pass_args)]
log('failed', [f"{f['lane']}:{f['rule']}" for f in failed], ran, skipped, **({'errors': errors} if errors else {}))
out = {'action': 'precheck-failed', 'round': int(rnd),
       'failed': [{k: v for k, v in f.items() if v != ''} for f in failed],
       'findingIds': ids, 'recurrence': recur, 'priorFile': prior_file,
       'next': '워크플로·테스트를 띄우지 않았다. failed 를 고친 뒤 스테이징하고 다음 명령으로 다시 시작해라: '
               + ' '.join(shlex.quote(x) for x in nxt)
               + (' — QA 를 일부러 돌리지 않는 PR 이면 --no-precheck=plan-qa 를 더해 tracer 판정(승인)으로 넘긴다'
                  if any(f['rule'] == 'qa-records-missing' for f in failed) and '--no-precheck' not in pass_args else '')}
# CONTRACT: json-out-is-one-function — 정본은 lib.sh.
try:
    b = json.dumps(out, ensure_ascii=False).encode('utf-8')
except UnicodeEncodeError:
    b = json.dumps(out, ensure_ascii=True).encode('ascii')
sys.stdout.buffer.write(b + b'\n')
PY
}
# 사전 검사는 단축 경로 기록·run-tests·workflow 보다 **먼저** 돈다. commit 모드는 금지어 검사(deny-terms)와 선언된 QA 세션(qa-session)만,
#  PR·all 은 넷 다다.
#  금지어 검사는 PF_PRECHECK=0·--no-precheck 로 끌 수 없다(DECISIONS.md 「프로필 조정 deny-terms — 공개 레포 금지어 검사」).
precheck_gate "$top" "$tmp/cls.json" "$mode" "$body" "$no_pre" "$round" "${prior:+$tmp/prior.json}" \
    "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' ${cls_args[@]+"${cls_args[@]}"} ${pre_args[@]+"${pre_args[@]}"})" \
    "$([ "$mode" = commit ] && echo deny || echo all)" \
    > "$tmp/precheck.json" || { echo "사전 검사를 실행하지 못했다 — args 를 만들지 않는다" >&2; exit 1; }
if [ -s "$tmp/precheck.json" ]; then
    python3 - "$tmp/precheck.json" "$tmp/plan.json" <<'PY'
import json, sys
o = json.load(open(sys.argv[1])); p = json.load(open(sys.argv[2]))
nxt = o.pop('next')
o.update(selected=p['selected'], summary=p['summary'], next=nxt)
try:
    b = json.dumps(o, ensure_ascii=False).encode('utf-8')
except UnicodeEncodeError:
    b = json.dumps(o, ensure_ascii=True).encode('ascii')
sys.stdout.buffer.write(b + b'\n')
PY
    exit $?
fi

if pf_fast_eligible "$mode" ${cls_args[@]+"${cls_args[@]}"} \
   && python3 -c 'import json,sys; sys.exit(bool(json.load(open(sys.argv[1]))["selected"]))' "$tmp/plan.json"; then
    pf_fast_record "$top" "$tmp/cls.json" "$tmp/lanes.json" >&2; rc=$?
    [ "$rc" = 0 ] || { echo "단축 경로 기록 거부(rc=$rc) — 위 사유를 보고 고친 뒤 다시 돌려라" >&2; exit "$rc"; }
    emit action=recorded "repo=$top"
    exit $?
fi

# 커밋 게이트 리뷰 결과 재사용 판정 — 조건은 tests-evidence.py review_reuse_check 하나이고(CONTRACT: review-reuse-is-one-function) 기록 단계가
#  같은 함수를 다시 돌린다. prepare 는 여기에 prior-findings 하나만 더한다(아래). 근거는 DECISIONS.md 2026-12-03 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」. 검사기를 못 돌리면 재사용하지 않는다(리뷰어가 돈다).
#  판정은 관측 로그 event review-reuse 로 남긴다(code-reviewer 를 고른 분류만 — lane-cache-measure.py 가 센다). 로그 실패는 넘어간다.
#  직전 라운드(--prior)에 code-reviewer 지적이 있으면 재사용하지 않는다(prior-findings) — PR 라운드에서 리뷰어가 낸 지적을 커밋 게이트 PASS 로
#  덮지 않는다. 지적 id 는 호출자가 주는 값(--prior·args.priorFindings)뿐이라 기록 단계는 이 조건을 다시 계산하지 않는다. 대신 기록 단계는 더 강한
#  조건을 같은 함수(review_reuse_check ⑨)로 다시 본다 — 커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드가 gitdir 라운드 원장에 있으면
#  재사용하지 않는다(later-review-round). 그래서 --prior 를 빠뜨리거나 재사용 표시를 직접 실어도 그 라운드는 덮이지 않는다(DECISIONS.md
#  2026-12-03 「기록 단계의 직전 라운드 출처」). prior 를 못 읽으면 재사용하지 않는다.
#  prepare 는 원장에 reused 표시를 쓰지 않는다 — used 는 의도일 뿐이고, 워크플로가 args.reviewReuse 를 버리면 리뷰어가 돈다. 표시는 기록 단계
#  (receipt.sh record pr)가 재사용 증거를 검증해 영수증을 쓴 뒤에만 남긴다. 그래서 원장의 표시가 있는 라운드는 기록 단계가 재사용 조건을
#  다시 계산해 받은 라운드다 — 리뷰어 실행이 없음(agent-ran)은 전사를 넘긴 기록에서만 확인된다(전사 없는 기록은 원래부터 lane 존재만 본다). 표시 없는 라운드(재사용했지만 다른 lane FAIL 로 기록되지 않은 라운드 포함)는 다음 라운드가 "리뷰어가 돌았을 수 있다" 로 센다.
review_gate() {
    TEV="$P/tests-evidence.py" CC_ADAPTER="$CC_ADAPTER" ENGVER="$(pf_engine_version)" python3 - "$1" "$2" "$3" "$4" <<'PY'
import json, os, subprocess, sys, time
top, clsf, outf, priorf = sys.argv[1:5]
cls = json.load(open(clsf))
p = subprocess.run(['python3', '-B', os.environ['TEV'], 'review-reuse-check', top], input=json.dumps(cls), capture_output=True, text=True)
try:
    rc = json.loads(p.stdout) if p.returncode == 0 else None
except ValueError:
    rc = None
if not isinstance(rc, dict):
    rc = {'used': False, 'reason': 'checker-failed', 'detail': (p.stderr or '').strip()[-200:]}
try:
    prior = [k for k in json.load(open(priorf)) if isinstance(k, str) and k.startswith('code-reviewer:')] if os.path.isfile(priorf) else []
except (OSError, ValueError, TypeError) as e:
    prior = [f'(읽기 실패: {e})']
if rc.get('used') and prior:
    rc = {'used': False, 'reason': 'prior-findings', 'detail': f'직전 라운드에 code-reviewer 지적 {len(prior)}건이 있다 — 리뷰어가 다시 본다'}
rc['forRunNonce'] = cls.get('runNonce')
if 'code-reviewer' in (cls.get('selected') or {}):
    try:
        rec = {'ts': int(time.time()), 'event': 'review-reuse', 'outcome': 'used' if rc.get('used') else 'not-used',
               'kind': cls.get('mode'), 'repo': cls.get('repo'), 'branch': cls.get('branch'),
               'engineVersion': os.environ.get('ENGVER') or None, 'classificationId': cls.get('classificationId'),
               'runNonce': cls.get('runNonce'), 'reason': rc.get('reason'), 'fromNonce': rc.get('nonce')}
        sys.dont_write_bytecode = True; sys.path.insert(0, os.environ['CC_ADAPTER']); import paths as _ccp  # 상태 경로 어댑터(lib.sh CC_ADAPTER)
        with open(_ccp.log_path(), 'a') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    except Exception:
        pass
json.dump(rc, open(outf, 'w'), ensure_ascii=False)
PY
}
review_gate "$top" "$tmp/cls.json" "$tmp/review.json" "$tmp/prior.json" \
    || echo '{"used":false,"reason":"checker-failed","detail":"review_gate 실패"}' > "$tmp/review.json"

# 커밋 게이트에서 --review 로 고른 code-reviewer 가 PR 게이트에 재사용될 수 있는가 — 안내만 한다(출력 reviewReuseOutlook · 로그 event review-outlook).
#  판정은 tests-evidence.py review_outlook 하나다. 선택·판정·기록에 쓰지 않고, 못 돌리거나 로그를 못 써도 넘어간다. 근거는 DECISIONS.md 2026-12-07.
review_outlook() {
    TEV="$P/tests-evidence.py" CC_ADAPTER="$CC_ADAPTER" ENGVER="$(pf_engine_version)" python3 - "$1" "$2" "$3" <<'PY'
import json, os, subprocess, sys, time
top, clsf, outf = sys.argv[1:4]
cls = json.load(open(clsf))
p = subprocess.run(['python3', '-B', os.environ['TEV'], 'review-outlook', top], input=json.dumps(cls), capture_output=True, text=True)
try:
    ol = json.loads(p.stdout) if p.returncode == 0 else None
except ValueError:
    ol = None
if isinstance(ol, dict):
    try:
        rec = {'ts': int(time.time()), 'event': 'review-outlook', 'outcome': {True: 'reusable', False: 'not-reusable'}.get(ol.get('reusable'), 'unknown'),
               'kind': cls.get('mode'), 'repo': cls.get('repo'), 'branch': cls.get('branch'),
               'engineVersion': os.environ.get('ENGVER') or None, 'classificationId': cls.get('classificationId'),
               'runNonce': cls.get('runNonce'), 'reason': ol.get('reason')}
        sys.dont_write_bytecode = True; sys.path.insert(0, os.environ['CC_ADAPTER']); import paths as _ccp  # 상태 경로 어댑터(lib.sh CC_ADAPTER)
        with open(_ccp.log_path(), 'a') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    except Exception:
        pass
    json.dump(ol, open(outf, 'w'), ensure_ascii=False)
PY
}
if [ "$mode" = commit ]; then
    review_outlook "$top" "$tmp/cls.json" "$tmp/outlook.json" 2>/dev/null && [ -s "$tmp/outlook.json" ] && export PF_OUTLOOK_FILE="$tmp/outlook.json"
fi

dir="${PF_CLS_DIR:-$gd}"
python3 "$P/adapters/claude-code/cls-data-script.py" "$top" "$gd/claude-preflight.classify.json" "$sha" "$dir" > "$tmp/keys.json" || exit $?
wf=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$P/adapters/claude-code/preflight.js") || exit 1
if [ -n "${PF_CLS_DIR:-}" ]; then
    # 데이터 스크립트와 같은 폴더 — 위 cls-data-script.py 가 이 폴더를 이미 검사했다(작업 트리 밖).
    _real=$(cd "$dir" && pwd -P) || exit 1
    cp "$wf" "$_real/.preflight.js.tmp.$$" && mv -f "$_real/.preflight.js.tmp.$$" "$_real/preflight.js" \
        || { rm -f "$_real/.preflight.js.tmp.$$"; echo "preflight.js 를 $dir 에 복사하지 못했다" >&2; exit 1; }
    wf="$_real/preflight.js"
fi
make_snapshots "$top" "$tmp/cls.json" > "$tmp/snaps.json" 2>"$tmp/snap.err" \
    || { echo "스냅숏 단계를 실행하지 못했다 — args 를 만들지 않는다: $(tail -2 "$tmp/snap.err")" >&2; exit 1; }
if [ "$(tests_det "$tmp/cls.json")" = 1 ]; then
    # test-runner 를 골랐다 — 워크플로 인자는 상태 파일에 두고 run-tests 행동을 낸다. 워크플로는 after-tests 가 낸다.
    emit action=workflow "repo=$top" "mode=$mode" "round=$round" "scriptPath=$wf" "keys=$tmp/keys.json" \
        "body=$body" "prior=${prior:+$tmp/prior.json}" "snaps=$tmp/snaps.json" "review=$tmp/review.json" > "$tmp/wf.json" || exit 1
    tests_gate plan "$top" "$tmp/cls.json" "$tmp/wf.json" "$dir" \
        "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' ${cls_args[@]+"${cls_args[@]}"} ${pre_args[@]+"${pre_args[@]}"})"
    exit $?
fi
emit action=workflow "repo=$top" "mode=$mode" "round=$round" "scriptPath=$wf" "keys=$tmp/keys.json" \
    "body=$body" "prior=${prior:+$tmp/prior.json}" "snaps=$tmp/snaps.json" "review=$tmp/review.json"
