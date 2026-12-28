#!/usr/bin/env python3
# run-tests.sh 의 본체. usage·입출력·종료코드는 run-tests.sh 머리 주석이 정본이다 — 여기에 옮겨 적지 않는다.
#
# 판정 규칙은 agents/test-runner.md 와 같다(다르게 둔 자리는 DECISIONS.md 「결정론 테스트 실행 — start/wait」):
#   · eslint 는 변경 파일만, --fix 없이. error 는 blocking, warning 은 참고. 설정이 없으면(분류 eslintConfig) 건너뛴다.
#   · 관례 검사는 분류가 준 conventionCheck 경로만. conventionScope(비대상)이면 돌리지 않는다.
#   · tsc·테스트 러너·러너인 회귀 명령은 기준선 스냅숏 실행과 실패 집합의 차집합으로 「새로」 깨진 것만 FAIL 이다.
#     실패 이름을 못 뽑는 출력은 종료코드로만 보고, 기준선도 실패면 가를 수 없으니 not-verified 다.
#     종료코드가 0 이 아닌데 실패 이름이 0개인 출력(크래시·exit 127·134)도 「못 뽑은」 것이다 — 오류 0개로 읽지 않는다(러너·tsc·eslint 공통).
#   · 러너가 아닌 회귀 명령(meta-test·계약 검사 등)은 기준선 없이 실패하면 FAIL. meta-test 는 격리 줄과 요약 줄도 본다.
#   · cargo test 회귀 명령은 libtest 출력을 읽는다(parse_cargo) — 이름 목록을 내고, `test result` 줄이 없으면(컴파일 실패 등) not-verified.
#   · 환경 원인(모듈 없음)·0개 실행은 FAIL(not-verified) — 못 돌린 검사는 통과가 아니다.
#   · mutate.sh 는 exit 1 이 판정에 영향 없고, exit 2·못 돌림은 FAIL. MUTATION·REF 줄을 tested[] 로 옮긴다.
import errno
import fcntl
import hashlib
import json
import os
import posixpath
import re
import shlex
import signal
import subprocess
import sys
import threading
import time

TOKEN_DEFAULT = '<스냅숏>'
MUT_TOKEN = '<격리 worktree>'
SNAP_RE = re.compile(r'/pf-snap\.[A-Za-z0-9]+$')
NONCE_RE = re.compile(r'^[A-Za-z0-9]{1,64}$')
# 같은 입력이어도 실행마다 달라지는 필드 — 결정성 대조는 이것만 뺀다(meta-test 가 이 목록으로 비교한다).
VOLATILE = ('startedAt', 'finishedAt', 'durationMs', 'logSha256', 'lockWaitMs', 'baselineLockWaitMs')
# jest 워커 수 — 기본 2. 숫자(양의 정수) 또는 jest 의 퍼센트 꼴(1%~100%). 0·음수·소수·그 밖의 문자열은 거부한다.
JEST_WORKERS_DEFAULT = '2'
JEST_WORKERS_RE = re.compile(r'^(?:[1-9][0-9]*|(?:[1-9][0-9]?|100)%)$')
DIGEST_CAP = 2048
LINT_EXT = ('.js', '.jsx', '.ts', '.tsx', '.mjs', '.cjs')


def die(msg, code=2):
    print(f'run-tests: {msg}', file=sys.stderr)
    sys.exit(code)


def jest_lock_default():
    # TMPDIR 이 아니라 홈 기준이다 — 샌드박스 세션은 TMPDIR 을 세션마다 다르게 줘서, 임시 디렉터리 락은 세션끼리 공유되지 않는다.
    return os.path.join(os.path.expanduser('~'), '.cache', 'harness-engine', 'jest.lock')


def git(*a, cwd=None):
    p = subprocess.run(['git', *a], cwd=cwd, capture_output=True, text=True, errors='surrogateescape')
    return p.stdout.strip() if p.returncode == 0 else None


def now_iso():
    return time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())


def sha256_file(p):
    with open(p, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


# CONTRACT: json-out-is-one-function — 정본은 lib.sh. 경로가 실리므로 UTF-8 로 못 쓰면 ASCII 이스케이프로 떨어진다.
def json_bytes(obj, **kw):
    try:
        return json.dumps(obj, ensure_ascii=False, **kw).encode('utf-8')
    except UnicodeEncodeError:
        return json.dumps(obj, ensure_ascii=True, **kw).encode('ascii')


def write_once(path, data):
    """path 가 없을 때만 원자적으로 만든다 — 일꾼과 wait 의 대신 쓰기가 서로를 덮지 않는다. 만들었으면 True."""
    tmp = f'{path}.tmp.{os.getpid()}.{threading.get_ident()}'
    with open(tmp, 'wb') as f:
        f.write(data)
    try:
        os.link(tmp, path)
        return True
    except FileExistsError:
        return False
    finally:
        os.unlink(tmp)


# 결과를 만든 엔진 — PR 게이트가 커밋 게이트 결과를 재사용할 때 같은 엔진 코드인지 본다(tests-evidence.py reuse_check ⑤).
#  계산은 tests-evidence.py engine_code 하나다(CONTRACT: tests-reuse-is-one-function) — 못 구하면 None 이고 그 결과는 재사용되지 않는다.
def engine_stamp():
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location('pf_tests_evidence', os.path.join(os.path.dirname(os.path.realpath(__file__)), 'tests-evidence.py'))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod.engine_code()
    except Exception:
        return None


def results_root(repo):
    common = git('rev-parse', '--git-common-dir', cwd=repo)
    if not common:
        die(f'git 레포가 아니다: {repo}')
    return os.path.join(os.path.realpath(os.path.join(repo, common)), 'claude-preflight.tests')


# ── start ────────────────────────────────────────────────────────────────────────────────────────
def cmd_start(argv):
    if len(argv) < 2:
        die('usage: run-tests.sh start <repo> <nonce> --snapshots=<파일> [--classify=<파일>]')
    repo, nonce, opts = argv[0], argv[1], argv[2:]
    if not NONCE_RE.match(nonce):
        die(f'nonce 는 영숫자다: {nonce!r}')
    snapf = clsf = None
    for o in opts:
        if o.startswith('--snapshots=') and len(o) > 12:
            snapf = o[12:]
        elif o.startswith('--classify=') and len(o) > 11:
            clsf = o[11:]
        else:
            die(f'모르는 인자: {o}')
    if not snapf:
        die('--snapshots=<파일> 이 필요하다 — 스냅숏 없이 원본 체크아웃으로 대신 돌리지 않는다')
    if not os.path.isdir(repo):
        die(f'레포가 없다: {repo}')
    if not clsf:
        gd = git('rev-parse', '--absolute-git-dir', cwd=repo)
        if not gd:
            die(f'git 레포가 아니다: {repo}')
        clsf = os.path.join(gd, 'claude-preflight.classify.json')
    try:
        raw = open(clsf, 'rb').read()
        cls = json.loads(raw)
    except Exception as e:
        die(f'분류 파일을 읽지 못했다: {clsf} ({type(e).__name__})')
    if not isinstance(cls, dict) or cls.get('runNonce') != nonce:
        die(f'nonce 가 분류의 runNonce 와 다르다: {nonce} != {cls.get("runNonce") if isinstance(cls, dict) else None}')
    if 'test-runner' not in (cls.get('selected') or {}):
        die('test-runner 가 선택되지 않은 분류다 — 돌릴 것이 없다')
    try:
        snaps = json.load(open(snapf, encoding='utf-8', errors='surrogateescape'))
    except Exception as e:
        die(f'스냅숏 파일을 읽지 못했다: {snapf} ({type(e).__name__})')
    if not isinstance(snaps, dict):
        die(f'스냅숏 파일이 객체가 아니다: {snapf}')
    # 입력 검증은 전부 mkdir 앞이다 — 디렉터리가 생긴 뒤의 실패는 「이미 시작됨」으로 굳는다.
    try:
        deadline = int(os.environ.get('PF_TEST_DEADLINE') or 1800)
        if deadline <= 0:
            raise ValueError
    except ValueError:
        die(f'PF_TEST_DEADLINE 은 양의 정수(초)다: {os.environ.get("PF_TEST_DEADLINE")!r}')
    # jest 워커 수·머신 락 경로도 mkdir 앞에서 검증하고 meta.json 에 싣는다 — 일꾼은 start 때 잡은 값을 쓴다(호출자 PF_* 는 자식에게 안 넘긴다).
    max_workers = os.environ.get('PF_JEST_WORKERS') or JEST_WORKERS_DEFAULT
    if not JEST_WORKERS_RE.match(max_workers):
        die(f'PF_JEST_WORKERS 는 양의 정수 또는 1%~100% 다: {os.environ.get("PF_JEST_WORKERS")!r}')
    jest_lock = os.path.abspath(os.environ.get('PF_JEST_LOCK') or jest_lock_default())
    if not os.environ.get('PF_JEST_LOCK'):
        try:
            os.makedirs(os.path.dirname(jest_lock), exist_ok=True)   # 기본 자리만 만든다 — 준 경로의 디렉터리는 부르는 쪽 몫이다
        except OSError as e:
            die(f'기본 jest 락 디렉터리를 만들지 못했다 — PF_JEST_LOCK 으로 쓸 수 있는 경로를 준다: {jest_lock!r} ({type(e).__name__})')
    if not os.path.isdir(os.path.dirname(jest_lock)) or os.path.isdir(jest_lock):
        die(f'PF_JEST_LOCK 은 디렉터리가 있는 곳의 파일 경로다: {jest_lock!r}')
    root = results_root(repo)
    os.makedirs(root, exist_ok=True)
    d = os.path.join(root, nonce)
    try:
        os.mkdir(d)
    except FileExistsError:
        print(f'pf-tests-started nonce={nonce} dir={d} already=1')
        return 0
    # mkdir 뒤 일꾼을 띄우기 전에 실패하면 그 자리에서 FAIL 결과를 남긴다 — 결과도 worker.pid 도 없는 디렉터리는
    #  wait 를 pending 에, 다음 start 를 already=1 에 묶는다. 이 블록도 못 도는 중단(SIGKILL)은 wait 의 START_GRACE 가 거둔다.
    try:
        if os.environ.get('PF_RT_FAIL_AFTER_MKDIR'):   # meta-test 가 실패 경로를 주입하는 자리 — 판정 값을 바꾸지 않는다
            raise OSError('주입된 실패 (PF_RT_FAIL_AFTER_MKDIR)')
        with open(os.path.join(d, 'classification.json'), 'wb') as f:
            f.write(raw)
        with open(os.path.join(d, 'snapshots.json'), 'wb') as f:
            f.write(json_bytes(snaps))
        with open(os.path.join(d, 'meta.json'), 'wb') as f:
            f.write(json_bytes({'nonce': nonce, 'deadline': deadline, 'startedEpoch': int(time.time()),
                                'maxWorkers': max_workers, 'jestLock': jest_lock}))
        log = open(os.path.join(d, 'worker.log'), 'wb')
        p = subprocess.Popen([sys.executable, '-B', os.path.abspath(__file__), '_worker', d],
                             stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                             start_new_session=True, close_fds=True)
        with open(os.path.join(d, 'worker.pid'), 'w') as f:
            f.write(f'{p.pid}\n')
    except Exception as e:
        write_once(os.path.join(d, 'result.json'), worker_failed_result(d, f'일꾼을 띄우지 못했다: {type(e).__name__}: {e}', raw))
        print(f'run-tests: 일꾼을 띄우지 못했다 — FAIL 결과를 남겼다 ({type(e).__name__}: {e})', file=sys.stderr)
        return 1
    print(f'pf-tests-started nonce={nonce} dir={d}')
    return 0


# ── 출력 해석 ────────────────────────────────────────────────────────────────────────────────────
TAP_LINE = re.compile(r'^( *)(ok|not ok) \d+ - (.*?)(?: # (SKIP|TODO)\b.*)?$')
TAP_SUB = re.compile(r'^( *)# Subtest: (.*)$')


def _rel(path, root):
    try:
        rp, rr = os.path.realpath(path), os.path.realpath(root)
    except Exception:
        return path
    return os.path.relpath(rp, rr) if rp == rr or rp.startswith(rr + os.sep) else path


def parse_tap(text, root):
    """node --test 의 TAP. 실패 id 는 '<테스트 파일>::<이름 > 경로>'. suite 항목은 세지 않는다.
    YAML 블록에 location 이 없는 항목(옛 node·다른 TAP 생산자)은 file 이 빈 문자열이고 unlocated 로 센다 — 호출자가 그 실행을
    inventoryGaps 에 남겨, 그 파일을 지목한 계획 항목이 "실행 안 됨" 이 아니라 미정이 되게 한다(파일을 모르면 없다고 단정할 수 없다)."""
    lines = text.splitlines()
    stack, inv, fails = [], [], set()
    unlocated = 0
    counts = {}
    for i, ln in enumerate(lines):
        m = TAP_SUB.match(ln)
        if m:
            lv = len(m.group(1)) // 4
            stack = stack[:lv] + [m.group(2)]
            continue
        m = TAP_LINE.match(ln)
        if m:
            lv = len(m.group(1)) // 4
            name = m.group(3).replace('\\#', '#')
            full = ' > '.join(stack[:lv] + [name])
            stack = stack[:lv]
            kind, loc = 'test', ''
            for y in lines[i + 1:i + 40]:
                ys = y.strip()
                if ys == '...':
                    break
                if ys.startswith('type: '):
                    kind = ys[6:].strip("'\"")
                elif ys.startswith('location: '):
                    lm = re.match(r"location: '(.*?):\d+:\d+'", ys)
                    if lm:
                        loc = _rel(lm.group(1), root)
            if kind == 'suite' or m.group(4) in ('SKIP', 'TODO'):
                continue
            ok = m.group(2) == 'ok'
            unlocated += not loc
            inv.append({'file': loc, 'name': full, 'passed': ok})
            if not ok:
                fails.add(f'{loc}::{full}')
            continue
        m = re.match(r'^# (tests|pass|fail) (\d+)$', ln)
        if m:
            counts[m.group(1)] = int(m.group(2))
    if 'pass' not in counts and not inv:
        return None
    return {'fails': fails, 'inventory': inv, 'counts': {'pass': counts.get('pass', 0), 'fail': counts.get('fail', 0)},
            'zero': counts.get('tests') == 0, 'unlocated': unlocated,
            'summary': f"tests {counts.get('tests', '?')} · pass {counts.get('pass', '?')} · fail {counts.get('fail', '?')}"}


def parse_jest_json(path, root):
    try:
        j = json.load(open(path, encoding='utf-8', errors='surrogateescape'))
    except Exception:
        return None
    inv, fails = [], set()
    for tr in j.get('testResults') or []:
        f = _rel(tr.get('name') or '', root)
        ar = tr.get('assertionResults') or []
        for a in ar:
            if a.get('status') in ('pending', 'skipped', 'todo', 'disabled'):
                continue
            ok = a.get('status') == 'passed'
            nm = a.get('fullName') or ' > '.join((a.get('ancestorTitles') or []) + [a.get('title') or ''])
            inv.append({'file': f, 'name': nm, 'passed': ok})
            if not ok:
                fails.add(f'{f}::{nm}')
        if tr.get('status') == 'failed' and not any(a.get('status') == 'failed' for a in ar):
            fails.add(f'{f}::<load>')   # 테스트 파일이 로드·컴파일되지 않았다
    np, nf, nt = j.get('numPassedTests', 0), j.get('numFailedTests', 0), j.get('numTotalTests', 0)
    return {'fails': fails, 'inventory': inv, 'counts': {'pass': np, 'fail': nf}, 'zero': nt == 0 and not fails,
            'summary': f'tests {nt} · pass {np} · fail {nf} · suites failed {j.get("numFailedTestSuites", 0)}'}


def parse_jest_text(text, root):
    m = None
    for m in re.finditer(r'^Tests:\s+(.*?)(\d+) total$', text, re.M):
        pass
    if not m:
        return None
    seg = m.group(1)
    g = lambda k: int((re.search(rf'(\d+) {k}', seg) or [0, 0])[1])
    fails = {f'::{x}' for x in re.findall(r'✕ (.+?)(?: \(\d+ ms\))?$', text, re.M)}
    if g('failed') and not fails:
        return {'fails': None, 'inventory': [], 'counts': {'pass': g('passed'), 'fail': g('failed')},
                'zero': False, 'summary': m.group(0)}
    return {'fails': fails, 'inventory': [], 'counts': {'pass': g('passed'), 'fail': g('failed')},
            'zero': int(m.group(2)) == 0, 'summary': m.group(0)}


def parse_pytest(text, root):
    m = None
    for m in re.finditer(r'^=*\s*((?:\d+ \w+(?:, )?)+)(?: in [\d.]+s.*)?\s*=*$', text, re.M):
        pass
    if re.search(r'^\s*=*\s*no tests ran\b', text, re.M | re.I):
        return {'fails': set(), 'inventory': [], 'counts': {'pass': 0, 'fail': 0}, 'zero': True, 'summary': 'no tests ran'}
    if not m:
        return None
    seg = m.group(1)
    g = lambda k: int((re.search(rf'(\d+) {k}', seg) or [0, 0])[1])
    fails = set(re.findall(r'^(?:FAILED|ERROR) (\S+)', text, re.M))
    nf = g('failed') + g('errors?') if re.search(r'\d+ errors?', seg) else g('failed')
    if nf and not fails:
        fails = None
    return {'fails': fails, 'inventory': [], 'counts': {'pass': g('passed'), 'fail': nf},
            'zero': g('passed') + nf == 0, 'summary': seg}


def parse_unittest(text, root):
    m = None
    for m in re.finditer(r'^Ran (\d+) tests? in', text, re.M):
        pass
    if not m:
        return None
    ran = int(m.group(1))
    fails = set()
    for kind, name, where in re.findall(r'^(FAIL|ERROR): (\S+) \(([^)]*)\)', text, re.M):
        fails.add(where if where.endswith(name) else f'{where}.{name}')
    fm = None
    for fm in re.finditer(r'^FAILED \((.*)\)$', text, re.M):
        pass
    nf = sum(int(x) for x in re.findall(r'(?:failures|errors)=(\d+)', fm.group(1))) if fm else 0
    ok = re.search(r'^OK\b', text, re.M) is not None
    return {'fails': fails if (fails or not nf) else None, 'inventory': [], 'counts': {'pass': ran - nf, 'fail': nf},
            'zero': ran == 0, 'summary': f'Ran {ran} · ' + ('OK' if ok else fm.group(0) if fm else '?')}


CARGO_RUN = re.compile(r'^\s*Running (?:unittests )?(\S+) \(')
CARGO_DOC = re.compile(r'^\s*Doc-tests \S+')
CARGO_TEST = re.compile(r'^test (.+?) \.\.\. (ok|FAILED|ignored.*)$')
CARGO_RESULT = re.compile(r'^test result: .*?(\d+) passed; (\d+) failed;', re.M)


def parse_cargo(text, root, prefix='', located=True):
    """cargo test 의 libtest 출력(stdout+stderr). 실패 id 는 '<소스 파일>::<테스트 경로>' — 파일은 `Running` 줄의 경로
    (prefix 가 있으면 `<prefix>/<경로>` 로 레포 상대), Doc-tests 구간은 이름 앞 `<경로> - ` 가 파일이다.
    located=False(workspace 실행 — 경로가 크레이트 상대인지 루트 상대인지 확정할 수 없다)이거나 `Running` 줄 앞에 나온 test 줄은
    file 이 빈 문자열이고 unlocated 로 센다(parse_tap 규약). `test result` 줄이 하나도 없으면(컴파일 실패 등) None."""
    results = CARGO_RESULT.findall(text)
    if not results:
        return None
    npass, nfail = sum(int(a) for a, _ in results), sum(int(b) for _, b in results)
    cur, doc = None, False
    inv, fails, unlocated = [], set(), 0
    join = lambda p: posixpath.normpath(posixpath.join(prefix, p)) if prefix else p
    for ln in text.splitlines():
        m = CARGO_RUN.match(ln)
        if m:
            cur, doc = m.group(1), False
            continue
        if CARGO_DOC.match(ln):
            cur, doc = None, True
            continue
        m = CARGO_TEST.match(ln)
        if not m:
            continue
        name, res = re.sub(r' - should panic$', '', m.group(1)), m.group(2)
        if res.startswith('ignored'):
            continue
        path = cur
        if doc:
            dm = re.match(r'^(\S+) - (.+)$', name)
            path, name = (dm.group(1), dm.group(2)) if dm else (None, name)
        f = join(path) if (path and located) else ''
        unlocated += not f
        ok = res == 'ok'
        inv.append({'file': f, 'name': name, 'passed': ok})
        if not ok:
            fails.add(f'{f}::{name}')
    return {'fails': fails if (fails or not nfail) else None, 'inventory': inv, 'counts': {'pass': npass, 'fail': nfail},
            'zero': npass + nfail == 0, 'unlocated': unlocated, 'summary': f'passed {npass} · failed {nfail}'}


def parse_tsc(text, root):
    fails = set()
    n = 0
    for f, code in re.findall(r'^(.+?)\(\d+,\d+\): error (TS\d+):', text, re.M):
        fails.add(f'{f}:{code}')
        n += 1
    for code in re.findall(r'^error (TS\d+):', text, re.M):
        fails.add(f':{code}')
        n += 1
    return {'fails': fails, 'inventory': [], 'counts': {'errors': n}, 'zero': False, 'summary': f'errors {n}'}


ENV_RE = re.compile(r"(No module named [\w.'\"]+|ModuleNotFoundError: .*|ImportError: .*)")
ZERO_RE = re.compile(r'(Ran 0 tests|NO TESTS RAN|no tests ran|collected 0 items|No tests found)', re.I)


# 자식(검사·회귀 명령·러너)에게 넘기지 않는 호출자 환경 — 엔진 제어 변수(PF_*)와 설정·설치 루트. 호출 셸이 export 한 값이 회귀 명령의
#  판정을 바꾼다(엔진 레포 meta-test 가 PF_CLS_DIR 를 받아 RUN-b 가 실패한 실측). 일꾼이 쓰는 값(PF_TEST_DEADLINE 등)은 start 가 meta.json 에
#  옮긴 뒤 읽으므로 자식에게 줄 이유가 없다. 세션 표식(CLAUDECODE·CLAUDE_CODE_* 등)은 에이전트 경로의 테스트도 받는 값이라 두되,
#  이름에 TOKEN·SECRET 이 든 세션 변수는 분리 프로세스의 테스트 코드에 남기지 않는다.
ENV_DROP = ('CLAUDE_CONFIG_DIR', 'CLAUDE_HOME', 'CLAUDE_PLUGIN_ROOT')


def child_env_drop(name):
    return (name.startswith('PF_') or name in ENV_DROP
            or (name.startswith('CLAUDE') and re.search(r'TOKEN|SECRET', name) is not None))


# ── node 버전 ────────────────────────────────────────────────────────────────────────────────────
# 검사 대상 체크아웃이 요구하는 node(.nvmrc, 없거나 못 읽으면 package.json engines.node)를 nvm 설치본에서 찾아 그 bin 을 자식 PATH 앞에 둔다
#  (DECISIONS.md 2026-12-28). 정본 명령은 글자 그대로 실행돼야 해서 세션이 PATH 를 바꿔 줄 수 없다 — 셸 PATH 맨 앞의 node 가 레포 요구와
#  다르면(실측: v16 으로 node 22 레포의 jest 워커가 죽었다) 엔진이 맞춰야 한다. 못 맞추면 지금처럼 돌리고 불일치를 결과에 남긴다.
NODE_DIR_RE = re.compile(r'^v(\d+)\.(\d+)\.(\d+)$')


def _node_partial(s):
    """'22' · 'v22.15' · '22.x' · '22.15.1' → 정수 튜플(길이 0~3). 숫자 꼴이 아니면 None."""
    s = s.strip()
    if s[:1] in ('v', 'V'):
        s = s[1:]
    if s in ('', '*', 'x', 'X'):
        return ()
    out = []
    for part in s.split('.'):
        if part in ('x', 'X', '*'):
            break
        if not part.isdigit():
            return None
        out.append(int(part))
    return tuple(out) if len(out) <= 3 else None


def _node_pad(p):
    return tuple(p) + (0,) * (3 - len(p))


def _node_bump(p):
    """부분 버전 p 가 덮는 구간의 배타 상한. () 는 상한 없음(None)."""
    if not p:
        return None
    return _node_pad(p[:-1] + (p[-1] + 1,))


def node_range(spec):
    """engines.node 의 범위식 → 버전 튜플을 받는 판정 함수. 읽지 못하는 꼴(하이픈 범위·프리릴리스·태그)은 None — 지어내지 않는다."""
    if not isinstance(spec, str) or not spec.strip() or len(spec) > 200:
        return None
    sets = []
    for alt in spec.split('||'):
        alt = re.sub(r'(>=|<=|>|<|=|\^|~)\s+', r'\1', alt.strip())
        if ' - ' in alt:
            return None
        comps = []
        for tok in alt.split() or ['*']:
            m = re.match(r'^(>=|<=|>|<|=|\^|~)?(.*)$', tok)
            op, p = m.group(1) or '', _node_partial(m.group(2))
            if p is None:
                return None
            lo, hi = (0, 0, 0), None
            if op in ('', '='):
                lo, hi = _node_pad(p), _node_bump(p)
            elif op == '>=':
                lo = _node_pad(p)
            elif op == '>':
                lo = _node_bump(p) or (float('inf'),)
            elif op == '<':
                hi = _node_pad(p)
            elif op == '<=':
                hi = _node_bump(p)
            elif op == '~':
                lo, hi = _node_pad(p), _node_bump(p[:2])
            else:   # ^ — 가장 왼쪽의 0 아닌 자리까지 고정
                lo = _node_pad(p)
                k = next((i for i, x in enumerate(p) if x), len(p) - 1)
                hi = _node_bump(p[:k + 1])
            comps.append((lo, hi))
        sets.append(comps)
    return lambda v: any(all(lo <= v and (hi is None or v < hi) for lo, hi in comps) for comps in sets)


def node_requirement(root):
    """체크아웃의 요구 node → {'source', 'required', 'kind': 'nvmrc'|'engines', …} 또는 None(요구 없음).
    읽었지만 해석하지 못한 요구는 kind 'unparsed' 다."""
    unparsed = None
    try:
        lines = [l.strip() for l in open(os.path.join(root, '.nvmrc'), encoding='utf-8', errors='replace').read(4096).splitlines()]
        line = next((l for l in lines if l and not l.startswith('#')), '')
        if line:
            p = _node_partial(line)
            if p:
                return {'source': '.nvmrc', 'required': line[:40], 'kind': 'nvmrc', 'partial': p}
            unparsed = {'source': '.nvmrc', 'required': line[:40], 'kind': 'unparsed'}
    except OSError:
        pass
    try:
        pkg = json.load(open(os.path.join(root, 'package.json'), encoding='utf-8'))
        spec = ((pkg.get('engines') or {}) if isinstance(pkg, dict) else {}).get('node')
    except Exception:
        spec = None
    if isinstance(spec, str) and spec.strip():
        fn = node_range(spec)
        if fn:
            return {'source': 'package.json engines.node', 'required': spec.strip()[:40], 'kind': 'engines', 'range': fn}
        unparsed = unparsed or {'source': 'package.json engines.node', 'required': spec.strip()[:40], 'kind': 'unparsed'}
    return unparsed


def node_installs(env):
    """nvm 설치본 — {(major, minor, patch): bin 디렉터리}. $NVM_DIR 가 먼저, 그다음 ~/.nvm."""
    out = {}
    for base in (env.get('NVM_DIR'), os.path.join(os.path.expanduser('~'), '.nvm')):
        d = os.path.join(base, 'versions', 'node') if base else None
        try:
            names = os.listdir(d) if d else []
        except OSError:
            continue
        for n in names:
            m = NODE_DIR_RE.match(n)
            b = os.path.join(d, n, 'bin')
            if m and os.access(os.path.join(b, 'node'), os.X_OK):
                out.setdefault(tuple(int(x) for x in m.groups()), b)
    return out


def node_probe(env, bindir=None):
    """그 PATH 에서 잡히는 node 의 버전 튜플. 없거나 못 읽으면 None."""
    path = (bindir + os.pathsep if bindir else '') + env.get('PATH', '')
    try:
        p = subprocess.run(['node', '--version'], env={**env, 'PATH': path}, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return None
    m = NODE_DIR_RE.match((p.stdout or '').strip())
    return tuple(int(x) for x in m.groups()) if m and p.returncode == 0 else None


def node_select(root, env):
    """(기록, bin 디렉터리 또는 None). 기록은 이름만 싣는다 — 경로·환경 값은 싣지 않는다.
    basis: no-requirement · unparsed · path(셸 PATH 의 node 그대로) · nvm-exact · nvm-major(같은 major 의 최신) · nvm-range(engines 범위).
    satisfied: 실제 node 가 요구를 채우는가(nvmrc 는 major 일치, engines 는 범위). 요구를 모르면 None.
    셸 PATH 의 node 가 요구를 정확히 채우면 건드리지 않는다. 다음이 정확히 맞는 설치본, 다음이 major 만 맞는 PATH·설치본이다."""
    req = node_requirement(root)
    if not req:
        return {'basis': 'no-requirement'}, None
    rec = {'source': req['source'], 'required': req['required']}
    cur = node_probe(env)
    fmt = lambda v: 'v%d.%d.%d' % v if v else None
    if req['kind'] == 'unparsed':
        return {**rec, 'basis': 'unparsed', 'used': fmt(cur), 'satisfied': None}, None
    inst = node_installs(env)
    if req['kind'] == 'nvmrc':
        p = req['partial']
        exact = lambda v: v[:len(p)] == p
        major = lambda v: v[0] == p[0]
        steps = (('path', exact), ('nvm-exact', exact), ('path', major), ('nvm-major', major))
        ok = major
    else:
        ok = req['range']
        steps = (('path', ok), ('nvm-range', ok))
    for basis, fn in steps:
        if basis == 'path':
            if cur and fn(cur):
                return {**rec, 'basis': 'path', 'used': fmt(cur), 'satisfied': True}, None
            continue
        cands = [v for v in inst if fn(v)]
        if cands:
            # engines 범위는 채우는 가장 낮은 major 의 최신 — 선언된 하한에 가장 가까운 줄을 쓴다(>=22 에 홀수·최신 major 를 고르지 않는다)
            v = max(c for c in cands if c[0] == min(x[0] for x in cands)) if basis == 'nvm-range' else max(cands)
            got = node_probe(env, inst[v])
            if got == v:
                return {**rec, 'basis': basis, 'used': fmt(got), 'satisfied': True}, inst[v]
    return {**rec, 'basis': 'path', 'used': fmt(cur), 'satisfied': bool(cur and ok(cur))}, None


# scripts.test 앞의 환경 할당(`VAR=v jest …`·`cross-env VAR=v jest …`)을 러너 환경으로 옮긴다 — jest 를 직접 부르면 빠지는 값이다.
#  반환 (env, status). status: no-prefix · ok · unparsed:<사유>. 셸 연산자·치환이 든 꼴은 옮기지 않고 사유만 남긴다(지어내지 않는다).
ASSIGN_RE = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*)=(.*)$', re.S)


def scripts_test_env(test):
    if re.search(r'&&|\|\||;|\||\$\(|`', test):
        return {}, 'unparsed:shell-operator'
    try:
        toks = shlex.split(test)
    except ValueError:
        return {}, 'unparsed:quote'
    env, i = {}, 0
    while i < len(toks):
        t = toks[i]
        m = ASSIGN_RE.match(t)
        if m:
            if '$' in m.group(2):
                return {}, f'unparsed:expansion({m.group(1)})'
            env[m.group(1)] = m.group(2)
        elif t in ('cross-env', 'cross-env-shell') or (t == 'npx' and i + 1 < len(toks) and toks[i + 1] in ('cross-env', 'cross-env-shell')):
            i += 2 if t == 'npx' else 1
            continue
        else:
            break
        i += 1
    if not env:
        return {}, 'no-prefix'
    prog = toks[i] if i < len(toks) else ''
    if os.path.basename(prog) != 'jest' and not (prog == 'npx' and i + 1 < len(toks) and toks[i + 1] == 'jest'):
        return env, f'ok:program={os.path.basename(prog)[:40]}'
    return env, 'ok'


def runner_kind(cmd):
    if re.search(r'\bnode\b[^|;&]*\s--test\b', cmd):
        return 'tap'
    if re.search(r'-m pytest\b', cmd):
        return 'pytest'
    if re.search(r'-m unittest\b', cmd):
        return 'unittest'
    if re.search(r'\bcargo test\b', cmd):
        return 'cargo'
    if re.search(r'(^|[\s/])jest\b', cmd):
        return 'jest-text'
    return None


PARSERS = {'tap': parse_tap, 'pytest': parse_pytest, 'unittest': parse_unittest, 'cargo': parse_cargo, 'jest-text': parse_jest_text, 'tsc': parse_tsc}


# ── 일꾼 ─────────────────────────────────────────────────────────────────────────────────────────
class Worker:
    def __init__(self, d):
        self.d = d
        self.raw = open(os.path.join(d, 'classification.json'), 'rb').read()
        self.cls = json.loads(self.raw)
        sn = json.load(open(os.path.join(d, 'snapshots.json'), encoding='utf-8', errors='surrogateescape'))
        self.snaps_in = sn.get('snapshots') if isinstance(sn.get('snapshots'), dict) else sn
        self.snap_error = sn.get('snapshotError')
        meta = json.load(open(os.path.join(d, 'meta.json')))
        self.t0 = time.time()
        self.deadline = self.t0 + int(meta.get('deadline') or 1800)
        self.max_workers = str(meta.get('maxWorkers') or JEST_WORKERS_DEFAULT)
        self.jest_lock = str(meta.get('jestLock') or jest_lock_default())
        self.nonce = self.cls['runNonce']
        self.S = self.cls.get('snapshot') or {}
        self.token = self.S.get('token') or TOKEN_DEFAULT
        self.tm = (self.cls.get('laneMeta') or {}).get('test-runner') or {}
        self.findings = {}
        self.cur_log = None    # 지금 판정 중인 검사의 로그 파일 이름 — 지적에 붙어 tests-failed 가 꼬리를 보인다
        self.procs = set()
        self.lock = threading.Lock()
        self.node_bins = {}    # 체크아웃 경로 → 자식 PATH 앞에 둘 node bin (node_select)

    def add(self, rule, file, symbol, blocking, summary):
        # 같은 키(rule·file·symbol)의 두 번째 원인은 버리지 않고 summary 에 잇는다 — file 이 빈 not-verified 는 원인이
        #  여럿(eslint·러너·tsc)이어도 키가 하나라, 버리면 첫 원인만 남아 나머지를 고칠 단서가 사라진다.
        k = (rule, file or '', symbol or '')
        cur = self.findings.get(k)
        if cur is None:
            self.findings[k] = {'rule': rule, 'file': file or '', 'symbol': symbol or '', 'blocking': bool(blocking),
                                'summary': summary[:400], 'logs': [self.cur_log] if self.cur_log else []}
        else:
            cur['blocking'] = cur['blocking'] or bool(blocking)
            if summary[:400] not in cur['summary'].split(' / '):
                cur['summary'] = (cur['summary'] + ' / ' + summary[:400])[:1200]
            if self.cur_log and self.cur_log not in cur['logs']:
                cur['logs'].append(self.cur_log)

    def check_snap(self, role):
        s = (self.snaps_in or {}).get(role)
        if not isinstance(s, dict):
            return None, f'{role} 스냅숏 없음' + (f' ({self.snap_error})' if self.snap_error else '')
        p = s.get('path')
        if not isinstance(p, str) or not SNAP_RE.search(p):
            return None, f'{role} 스냅숏 경로가 pf-snap.* 가 아니다'
        if s.get('runNonce') != self.nonce:
            return None, f'{role} 스냅숏이 다른 분류의 것이다 (runNonce {s.get("runNonce")})'
        if not os.path.isdir(p):
            return None, f'{role} 스냅숏 경로가 없다'
        got = git('rev-parse', '--verify', '-q', 'HEAD^{tree}', cwd=p)
        if not got or got != s.get('tree'):
            return None, f'{role} 스냅숏 트리 대조 불일치: {got} != {s.get("tree")}'
        if role == 'baseline':
            want = git('rev-parse', '--verify', '-q', f'{self.S.get("baseline")}^{{tree}}', cwd=self.cls.get('repo'))
            if want and want != got:
                return None, f'baseline 스냅숏 트리가 기준 커밋의 트리가 아니다: {got} != {want}'
        elif got != self.S.get('tree'):
            return None, f'{role} 스냅숏 트리가 분류 트리가 아니다: {got} != {self.S.get("tree")}'
        return p, got

    def link_node_modules(self, snap):
        src = os.path.join(self.cls.get('repo') or '', 'node_modules')
        dst = os.path.join(snap, 'node_modules')
        if os.path.isfile(os.path.join(snap, 'package.json')) and os.path.isdir(src) and not os.path.lexists(dst):
            os.symlink(src, dst)   # 스냅숏 안에만 만든다 — 원본 쪽은 건드리지 않는다

    def run(self, key, role, cmd, cwd, env_extra=None):
        """bash -c 로 돌리고 출력 전체를 <key>.<role>.log 에 받는다. deadline 을 넘기면 프로세스 그룹째 끝낸다."""
        log = os.path.join(self.d, f'{key}.{role}.log')
        env = {k: v for k, v in os.environ.items() if not child_env_drop(k)}
        for k, v in (env_extra or {}).items():
            env[k] = (env.get(k, '') + ' ' + v).strip() if k == 'NODE_OPTIONS' else v
        nb = self.node_bins.get(cwd)
        if nb:
            env['PATH'] = nb + os.pathsep + env.get('PATH', '')
        t = time.time()
        with open(log, 'wb') as lf:
            p = subprocess.Popen(['/bin/bash', '-c', cmd], cwd=cwd, stdin=subprocess.DEVNULL, stdout=lf,
                                 stderr=subprocess.STDOUT, env=env, start_new_session=True)
            with self.lock:
                self.procs.add(p)
            try:
                code = p.wait(timeout=max(0.0, self.deadline - time.time()))
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
                p.wait()
                code = 'timeout'
            finally:
                with self.lock:
                    self.procs.discard(p)
        text = open(log, 'rb').read().decode('utf-8', 'replace')
        text = re.sub(r'\x1b\[[0-9;]*m', '', text)
        return {'exit': code, 'text': text, 'log': log, 'logSha256': sha256_file(log),
                'durationMs': int((time.time() - t) * 1000)}

    def run_locked(self, key, role, cmd, cwd, env_extra=None):
        """run 을 머신 전체 배타 락(flock) 안에서 돌린다 — 여러 세션의 게이트가 jest 를 겹쳐 띄워 메모리를 넘기지 않게.
        deadline 까지 못 얻으면 명령을 돌리지 않고 시간 초과(exit 'timeout')로 돌려준다. 일꾼이 죽으면 락은 커널이 푼다."""
        log = os.path.join(self.d, f'{key}.{role}.log')
        t = time.time()
        try:
            fd = os.open(self.jest_lock, os.O_RDWR | os.O_CREAT, 0o600)
        except OSError as e:
            msg = f'run-tests: 락 파일을 열지 못했다 ({type(e).__name__}: {e.strerror})\n'
            open(log, 'w').write(msg)
            return {'exit': 127, 'text': msg, 'log': log, 'logSha256': sha256_file(log), 'durationMs': 0, 'lockWaitMs': 0}
        try:
            while True:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except OSError as e:
                    if e.errno not in (errno.EAGAIN, errno.EACCES, errno.EWOULDBLOCK):
                        raise
                left = self.deadline - time.time()
                if left <= 0:
                    wait = int((time.time() - t) * 1000)
                    msg = f'run-tests: jest 락을 {wait}ms 기다렸으나 시간 한도(PF_TEST_DEADLINE) 안에 얻지 못해 돌리지 않았다\n'
                    open(log, 'w').write(msg)
                    return {'exit': 'timeout', 'text': msg, 'log': log, 'logSha256': sha256_file(log), 'durationMs': 0, 'lockWaitMs': wait}
                time.sleep(min(0.5, left))
            wait = int((time.time() - t) * 1000)
            r = self.run(key, role, cmd, cwd, env_extra)
            r['lockWaitMs'] = wait
            return r
        finally:
            os.close(fd)   # 닫으면 락이 풀린다. 자식은 close_fds 라 이 fd 를 물려받지 않는다

    # 러너 규칙 — 카테고리·프로필 testCommand 가 먼저, 그다음 package.json scripts.test·jest.config*.
    def determine_runner(self, target):
        tc = self.tm.get('testCommand')
        if isinstance(tc, str) and tc.strip():
            return {'kind': 'command', 'basis': 'testCommand', 'cmd': tc}
        if self.tm.get('tscOnly'):
            return {'kind': 'none', 'basis': 'tscOnly'}
        pj = os.path.join(target, 'package.json')
        if not os.path.isfile(pj):
            return {'kind': 'none', 'basis': 'no-package-json'}
        for s in self.tm.get('suites') or []:
            if s.get('name') != 'mutation' and runner_kind(s.get('cmd') or '') in ('tap', 'jest-text'):
                return {'kind': 'suite', 'basis': str(s.get('name'))}
        try:
            pkg = json.load(open(pj, encoding='utf-8'))
        except Exception:
            pkg = {}
        test = str(((pkg.get('scripts') or {}) if isinstance(pkg, dict) else {}).get('test') or '')
        cfgs = sorted(f for f in os.listdir(target) if re.match(r'^jest\.config\.(js|ts|mjs|cjs|json)$', f))
        if cfgs or re.search(r'(^|[\s/])jest\b', test) or (isinstance(pkg, dict) and 'jest' in pkg):
            m = re.search(r'--config[= ](\S+)', test)
            env, st = scripts_test_env(test) if re.search(r'(^|[\s/])jest\b', test) else ({}, 'no-jest-in-scripts-test')
            return {'kind': 'jest', 'basis': 'jest.config' if cfgs else 'scripts.test' if 'jest' in test else 'package.json jest',
                    'config': m.group(1).strip('\'"') if m else None, 'env': env, 'scriptsTestEnv': st}
        if re.search(r'\bnode\b[^|;&]*\s--test\b', test):
            return {'kind': 'node-test', 'basis': 'scripts.test', 'cmd': test}
        return {'kind': 'undetermined', 'basis': f'scripts.test={test[:80]!r}' if test else 'no-scripts-test'}

    def runner_cmd(self, r, role):
        if r['kind'] == 'jest':
            out = os.path.join(self.d, f'jest.{role}.json')
            return ('test -x node_modules/.bin/jest || { echo "run-tests: node_modules/.bin/jest 가 없다" >&2; exit 127; }; '
                    f'node_modules/.bin/jest --ci --no-coverage --json --outputFile={shlex.quote(out)}'
                    f' --maxWorkers={shlex.quote(self.max_workers)}'
                    + (f' --config={shlex.quote(r["config"])}' if r.get('config') else '')), dict(r.get('env') or {})
        if r['kind'] == 'node-test':
            return f'PATH="$PWD/node_modules/.bin:$PATH" {r["cmd"]}', {'NODE_OPTIONS': '--test-reporter=tap'}
        return r['cmd'], ({'NODE_OPTIONS': '--test-reporter=tap'} if runner_kind(r['cmd']) == 'tap' else {})

    def parse_runner(self, kind, res, root, role):
        if kind == 'jest':
            return parse_jest_json(os.path.join(self.d, f'jest.{role}.json'), root)
        fn = PARSERS.get(kind)
        return fn(res['text'], root) if fn else None

    # 기준선 차집합 판정. t·b 는 (실행 결과, 해석) 쌍 — b 가 None 이면 기준선이 없다(비교 대상 ∅).
    def judge_diff(self, label, rule, t, tp, b, bp, file_of, symbol_of, base_expected, cmd_file):
        out = {'new': [], 'preexisting': []}
        if t['exit'] == 'timeout':
            self.add('not-verified', cmd_file, '', True, f'{label}: 시간 한도(PF_TEST_DEADLINE) 안에 끝나지 않았다')
            return out
        if t['exit'] == 0 and (not tp or not tp['fails']):
            return out
        base_known = True
        if b is None:
            base = set()
            if base_expected:
                self.add('not-verified', cmd_file, '', False, f'{label}: 기준선 스냅숏이 없어 실패를 전부 새 것으로 본다'
                         + (f' ({self.berr})' if getattr(self, 'berr', None) else ''))
        elif b['exit'] == 'timeout' or (b['exit'] != 0 and not (bp and bp['fails'])):
            # 기준선이 실패했는데 실패 이름이 0개다(크래시·exit 127·134 등) — 오류 0개로 읽으면 대상의 기존 실패가 전부 새 것이 된다
            base, base_known = None, False
        else:
            base = set(bp['fails']) if bp and bp['fails'] is not None else set()
        if not tp or tp['fails'] is None or not tp['fails']:
            # 실패 이름을 못 뽑았다 — 종료코드로만 가른다
            if b is not None and b['exit'] != 0:
                self.add('not-verified', cmd_file, '', True, f'{label}: exit {t["exit"]}, 기준선도 실패(exit {b["exit"]}) — 새 실패인지 가를 수 없다')
            else:
                self.add(rule, cmd_file, '', True, f'{label}: exit {t["exit"]} (실패 이름을 읽지 못해 종료코드로 판정)')
            return out
        if not base_known:
            self.add('not-verified', cmd_file, '', True, f'{label}: 실패 {len(tp["fails"])}건, 기준선 실행을 해석하지 못해 새 실패인지 가를 수 없다')
            return out
        new, pre = sorted(tp['fails'] - base), sorted(tp['fails'] & base)
        out['new'], out['preexisting'] = new, pre
        for blocking, ids in ((True, new), (False, pre)):
            by = {}
            for i in ids:
                by.setdefault((file_of(i), symbol_of(i)), []).append(i)
            for (f, s), xs in sorted(by.items()):
                self.add(rule if blocking else 'preexisting-failure', f or cmd_file, s, blocking,
                         f'{label}: ' + ('새 실패' if blocking else '기준선에서도 실패') + f' {len(xs)}건 — ' + '; '.join(x.split('::', 1)[-1] for x in xs[:5]))
        if t['exit'] != 0 and not new and not pre:
            self.add(rule, cmd_file, '', True, f'{label}: exit {t["exit"]} 인데 실패 이름이 없다')
        return out

    def main(self):
        started = now_iso()
        target, terr = self.check_snap('target')
        base_expected = bool(self.S.get('baseline'))
        baseline, berr = self.check_snap('baseline') if base_expected else (None, None)
        need_mut = bool(self.S.get('mutation')) or any(s.get('name') == 'mutation' for s in self.tm.get('suites') or [])
        mut, merr = self.check_snap('mutation') if need_mut else (None, None)
        res = {'runNonce': self.nonce, 'classificationSha256': hashlib.sha256(self.raw).hexdigest(),
               'tree': self.S.get('tree'), 'baselineTree': None, 'startedAt': started,
               'suites': [], 'checks': {}, 'mutations': None, 'inventory': [], 'runner': None, 'engine': engine_stamp(),
               # 기준선·변이 체크아웃을 받지 못한 사유 — 기준선이 없으면 실패를 전부 새 것으로 보므로 왜 없었는지가 판정의 근거다
               # check_snap 은 성공이면 (경로, 트리)를 돌려준다 — 경로가 없을 때만 둘째 값이 사유다
               'snapshotErrors': {k: v for k, p, v in (('baseline', baseline, berr), ('mutation', mut, merr)) if v and not p}}
        self.berr = berr if not baseline else None
        inventory = []
        # 테스트 이름 목록(inventory)을 내지 못한 실행 — 여기 하나라도 있으면 "목록에 없음" 이 "실행되지 않음" 을 뜻하지 않는다.
        #  계획 테스트 사전 점검(tests-evidence.py plan_tests)이 이것으로 판단 가능 여부를 가른다. 목록을 내는 해석은 jest --json·
        #  node TAP·meta-test(✅/❌ 줄)뿐이다 — pytest·unittest·jest 텍스트·그 밖의 회귀 명령은 실패 이름만 읽는다.
        self.inv_gaps = []
        if not target:
            self.inv_gaps.append('no-target')
            self.add('not-verified', '', '', True, f'검사 대상 체크아웃이 없다 — {terr}')
            res['runner'] = {'kind': 'none', 'basis': 'no-target-snapshot'}
            return self.finish(res, inventory)
        if baseline:
            res['baselineTree'] = git('rev-parse', 'HEAD^{tree}', cwd=baseline)
        for p in (target, baseline, mut):
            if p:
                self.link_node_modules(p)
        # 체크아웃마다 요구 node 를 따로 정한다 — 대상과 기준선의 .nvmrc 가 다를 수 있다. 이름(버전·근거)만 결과에 싣는다.
        cenv = {k: v for k, v in os.environ.items() if not child_env_drop(k)}
        res['node'] = {}
        for role, p in (('target', target), ('baseline', baseline), ('mutation', mut)):
            if not p:
                continue
            rec, nb = node_select(p, cenv)
            res['node'][role] = rec
            if nb:
                self.node_bins[p] = nb
            if rec.get('satisfied') is False:
                self.cur_log = None
                self.add('not-verified', rec['source'].split()[0], f'node:{role}', False,
                         f'환경 원인 — {role} 체크아웃의 요구 node({rec["source"]} {rec["required"]})와 실제 node({rec.get("used") or "없음"})가 다르고 '
                         '맞는 nvm 설치본이 없다. 아래 실패가 있으면 이 node 로 돈 결과다 — 요구 버전을 설치한다(nvm install)')
        sub = lambda c, p: str(c).replace(self.token, shlex.quote(p))
        jobs = {}   # key → (role, cmd, cwd, env)
        files = [f for f in ((self.cls.get('selected') or {}).get('test-runner') or []) if isinstance(f, str)
                 and os.path.isfile(os.path.join(target, f))]

        # eslint — 변경 파일만, --fix 없이
        lint = [f for f in files if f.endswith(LINT_EXT)]
        if self.tm.get('eslintConfig') and lint:
            out = os.path.join(self.d, 'eslint.target.json')
            jobs['eslint'] = {'target': ('test -x node_modules/.bin/eslint || { echo "run-tests: node_modules/.bin/eslint 가 없다" >&2; exit 127; }; '
                                         f'node_modules/.bin/eslint --format json -o {shlex.quote(out)} ' + ' '.join(shlex.quote(f) for f in lint), target, {})}
        conv = self.tm.get('conventionCheck')
        if conv and not self.tm.get('conventionScope') and files:
            jobs['convention'] = {'target': (f'{shlex.quote(conv)} ' + ' '.join(shlex.quote(f) for f in files), target, {})}
        if os.path.isfile(os.path.join(target, 'tsconfig.json')):
            c = ('test -x node_modules/.bin/tsc || { echo "run-tests: node_modules/.bin/tsc 가 없다" >&2; exit 127; }; '
                 'node_modules/.bin/tsc --noEmit --pretty false -p tsconfig.json')
            jobs['tsc'] = {'target': (c, target, {})}
            if baseline:
                jobs['tsc']['baseline'] = (c, baseline, {})
        runner = self.determine_runner(target)
        res['runner'] = {k: v for k, v in runner.items() if k in ('kind', 'basis', 'config', 'scriptsTestEnv')}
        if runner['kind'] == 'jest':
            res['runner']['maxWorkers'] = self.max_workers   # 메모리 상한의 근거 — 2026-12-09 DECISIONS
        if runner.get('env'):
            res['runner']['envNames'] = sorted(runner['env'])   # 값은 싣지 않는다 — 이름만
        # 자식에게 넘기지 않은 호출자 변수 이름(값 없음)
        res['envDropped'] = sorted(k for k in os.environ if child_env_drop(k))
        if runner['kind'] in ('jest', 'node-test', 'command'):
            jobs['jest'] = {}
            for role, p in (('target', target), ('baseline', baseline)):
                if p:
                    c, e = self.runner_cmd(runner, role)
                    jobs['jest'][role] = (sub(c, p), p, e)
        suites = [s for s in self.tm.get('suites') or [] if isinstance(s, dict)]
        for i, s in enumerate(suites):
            key = f'suite{i}'
            cmd = str(s.get('cmd') or '')
            if s.get('name') == 'mutation':
                if mut:
                    jobs[key] = {'mutation': (cmd.replace(MUT_TOKEN, shlex.quote(mut)), mut, {})}
                continue
            rk = runner_kind(cmd)
            e = {'NODE_OPTIONS': '--test-reporter=tap'} if rk == 'tap' else {}
            jobs[key] = {'target': (sub(cmd, target), target, e)}
            if rk and baseline:
                jobs[key]['baseline'] = (sub(cmd, baseline), baseline, e)
        if not jobs and runner['kind'] == 'none':
            runner = {'kind': 'undetermined', 'basis': 'nothing-to-run'}
            res['runner'] = runner

        # 병렬 실행 — 무거운 jest 키(러너·회귀 명령)만 한 줄(target → baseline)로 직렬이고 머신 락을 잡는다.
        #  나머지 (검사, role) 은 그 줄과, 서로와 한꺼번에 띄운다. 2026-12-09: target·baseline 이 함께 돌아 메모리를 넘겼다.
        out = {}
        threads = []
        chains = []   # 한 스레드가 차례로 돌리는 (key, role, cmd, cwd, env) 묶음
        for key, roles in jobs.items():
            items = [(key, role, c, cwd, e) for role, (c, cwd, e) in roles.items()]
            chains.extend([items] if key == 'jest' else [[i] for i in items])

        def go(items):
            for key, role, c, cwd, e in items:
                out[(key, role)] = (self.run_locked if key == 'jest' else self.run)(key, role, c, cwd, e)
        for items in chains:
            th = threading.Thread(target=go, args=(items,))
            th.start()
            threads.append(th)
        for th in threads:
            th.join()

        def tr(key, role):
            return out.get((key, role))

        # eslint
        if 'eslint' in jobs:
            self.cur_log = 'eslint.target.log'
            r = tr('eslint', 'target')
            ck = {'ran': True, 'exit': r['exit'], 'errors': 0, 'warnings': 0, 'new': [], 'preexisting': [],
                  'durationMs': r['durationMs'], 'logSha256': r['logSha256']}
            try:
                ej = json.load(open(os.path.join(self.d, 'eslint.target.json'), encoding='utf-8'))
            except Exception:
                ej = None
            if r['exit'] not in (0, 1) or ej is None:
                self.add('not-verified', '', '', True, f'eslint 를 돌리지 못했다 (exit {r["exit"]}): {last_line(r["text"])}')
            else:
                for fr in ej:
                    f = _rel(fr.get('filePath') or '', target)
                    for msg in fr.get('messages') or []:
                        sev, rule = msg.get('severity'), msg.get('ruleId') or ''
                        if sev == 2:
                            ck['errors'] += 1
                            ck['new'].append(f'{f}:{rule}')
                            self.add('lint-error', f, rule, True, f'eslint error {rule}: {msg.get("message", "")[:160]}')
                        elif sev == 1:
                            ck['warnings'] += 1
                            self.add('lint-error', f, rule, False, f'eslint warning {rule} (참고): {msg.get("message", "")[:160]}')
                ck['new'] = sorted(set(ck['new']))
                if r['exit'] == 1 and not ck['errors']:   # 실패했는데 error 0개 — 0개로 읽으면 통과가 된다
                    self.add('not-verified', '', '', True, f'eslint exit 1 인데 error 를 읽지 못했다: {last_line(r["text"])}')
            res['checks']['eslint'] = ck
        else:
            res['checks']['eslint'] = {'ran': False, 'reason': 'no-eslint-config' if not self.tm.get('eslintConfig') else 'no-lintable-file'}
        # 관례 검사
        if 'convention' in jobs:
            self.cur_log = 'convention.target.log'
            r = tr('convention', 'target')
            ck = {'ran': True, 'exit': r['exit'], 'new': [], 'preexisting': [], 'durationMs': r['durationMs'], 'logSha256': r['logSha256']}
            if r['exit'] == 'timeout':
                self.add('not-verified', '', '', True, '관례 검사가 시간 한도 안에 끝나지 않았다')
            elif r['exit'] != 0:
                hit = sorted(f for f in files if f in r['text'])
                ck['new'] = hit
                for f in hit or ['']:
                    self.add('convention-check', f, '', True, f'관례 검사 exit {r["exit"]}: {last_line(r["text"])}')
            res['checks']['convention'] = ck
        else:
            res['checks']['convention'] = {'ran': False, 'reason': 'convention-scope' if self.tm.get('conventionScope') else 'no-convention-check'}
        # tsc
        if 'tsc' in jobs:
            self.cur_log = 'tsc.target.log'
            t, b = tr('tsc', 'target'), tr('tsc', 'baseline')
            tp, bp = parse_tsc(t['text'], target), (parse_tsc(b['text'], baseline) if b else None)
            if t['exit'] == 127:
                self.add('not-verified', 'tsconfig.json', '', True, f'tsc 를 돌리지 못했다(환경): {last_line(t["text"])}')
                d = {'new': [], 'preexisting': []}
            else:
                d = self.judge_diff('tsc', 'type-error', t, tp, b, bp, lambda i: i.rsplit(':', 1)[0], lambda i: i.rsplit(':', 1)[1],
                                    base_expected, 'tsconfig.json')
            res['checks']['tsc'] = {'ran': True, 'exit': t['exit'], 'errors': tp['counts']['errors'], 'baselineExit': b['exit'] if b else None,
                                    'new': d['new'], 'preexisting': d['preexisting'], 'durationMs': t['durationMs'], 'logSha256': t['logSha256']}
        else:
            res['checks']['tsc'] = {'ran': False, 'reason': 'no-tsconfig'}
        # 테스트 러너
        if 'jest' in jobs:
            self.cur_log = 'jest.target.log'
            kind = 'jest' if runner['kind'] == 'jest' else 'tap' if runner['kind'] == 'node-test' else runner_kind(runner['cmd'])
            t, b = tr('jest', 'target'), tr('jest', 'baseline')
            tp = self.parse_runner(kind, t, target, 'target')
            bp = self.parse_runner(kind, b, baseline, 'baseline') if b else None
            ck = {'ran': True, 'kind': runner['kind'], 'exit': t['exit'], 'baselineExit': b['exit'] if b else None,
                  'counts': tp['counts'] if tp else None, 'new': [], 'preexisting': [], 'durationMs': t['durationMs'], 'logSha256': t['logSha256'],
                  'lockWaitMs': t.get('lockWaitMs'), 'baselineLockWaitMs': b.get('lockWaitMs') if b else None}
            reason = self.env_or_zero(t, tp, kind)
            if reason:
                ck['reason'] = reason[0]
                self.add('not-verified', '', '', True, f'테스트 러너({runner["kind"]}): {reason[1]}')
            else:
                d = self.judge_diff(f'테스트 러너({runner["kind"]})', 'new-test-failure', t, tp, b, bp,
                                    lambda i: i.split('::', 1)[0], lambda i: '', base_expected, '')
                ck['new'], ck['preexisting'] = d['new'], d['preexisting']
            if tp:
                inventory += tp['inventory']
            if not tp or kind not in ('jest', 'tap') or t['exit'] == 'timeout':
                self.inv_gaps.append(f'runner:{runner["kind"]}')
            elif tp.get('unlocated'):
                self.inv_gaps.append(f'runner:{runner["kind"]}:no-location')   # 파일을 모르는 항목이 있다(parse_tap)
            res['checks']['jest'] = ck
        else:
            res['checks']['jest'] = {'ran': False, 'reason': runner['kind'] + ':' + runner['basis']}
        # 회귀 명령
        for i, s in enumerate(suites):
            key = f'suite{i}'
            name, cmd = str(s.get('name') or key), str(s.get('cmd') or '')
            row = {'name': name, 'marker': s.get('marker'), 'cmd': cmd}
            sfile = suite_file(cmd, self.token) or str(s.get('marker') or name)
            self.cur_log = f'{key}.mutation.log' if name == 'mutation' else f'{key}.target.log'
            if name == 'mutation':
                res['mutations'] = self.judge_mutation(tr(key, 'mutation'), mut, merr, sfile, row)
                res['suites'].append(row)
                continue
            t, b = tr(key, 'target'), tr(key, 'baseline')
            row.update(exit=t['exit'], durationMs=t['durationMs'], logSha256=t['logSha256'])
            rk = runner_kind(cmd)
            lists = rk in ('tap', 'cargo') or (not rk and name == 'meta-test')   # 테스트 이름 목록을 내는 회귀 명령
            if t['exit'] == 'timeout' or not lists:
                self.inv_gaps.append(f'suite:{name}')
            if t['exit'] == 'timeout':
                row['summary'] = 'timeout'
                self.add('not-verified', sfile, '', True, f'{name}: 시간 한도(PF_TEST_DEADLINE) 안에 끝나지 않았다')
            elif rk:
                parse = PARSERS[rk]
                if rk == 'cargo':
                    # 크레이트 디렉터리(`cd <스냅숏>/<dir> &&`)가 파일 경로의 접두다. workspace 실행은 위치를 확정하지 못한다.
                    cm = re.match(r'\s*cd ' + re.escape(self.token) + r'(?:/(\S+))?\s+&&', cmd)
                    cprefix = (shlex.split(cm.group(1))[0] if cm and cm.group(1) else '')
                    parse = lambda txt, root, _p=cprefix, _l='--workspace' not in cmd: parse_cargo(txt, root, _p, _l)
                tp = parse(t['text'], target)
                bp = parse(b['text'], baseline) if b else None
                row.update(summary=tp['summary'] if tp else last_line(t['text']), counts=tp['counts'] if tp else None)
                if b:
                    row['baseline'] = {'exit': b['exit'], 'counts': bp['counts'] if bp else None}
                reason = self.env_or_zero(t, tp, rk)
                if reason:
                    row['reason'] = reason[0]
                    self.add('not-verified', sfile, '', True, f'{name}: {reason[1]}')
                elif rk in ('pytest', 'unittest', 'cargo') and not tp:
                    self.add('not-verified', sfile, '', True, f'{name}: exit {t["exit"]}, 요약 줄이 없다 — {last_line(t["text"])}')
                else:
                    self.judge_diff(name, 'new-test-failure', t, tp, b, bp, lambda i: i.split('::', 1)[0] if '::' in i else '',
                                    lambda i: '', base_expected and rk in ('tap', 'jest-text'), sfile)
                if tp:
                    inventory += tp['inventory']
                    if tp.get('unlocated'):
                        self.inv_gaps.append(f'suite:{name}:no-location')   # 파일을 모르는 항목이 있다(parse_tap)
                else:
                    self.inv_gaps.append(f'suite:{name}')
            else:
                self.judge_plain(name, t, target, sfile, row, inventory)
            res['suites'].append(row)
        return self.finish(res, inventory)

    def env_or_zero(self, t, tp, kind):
        if t['exit'] == 'timeout':
            return None
        if kind in ('pytest', 'unittest') or t['exit'] == 127:
            m = ENV_RE.search(t['text'])
            if m and (t['exit'] != 0):
                return ('env', f'환경 원인 — {m.group(1)[:200]} (그 python3 에 설치하거나 가상환경을 활성화한 셸에서 실행)')
            if t['exit'] == 127:
                return ('env', f'환경 원인 — {last_line(t["text"])}')
        if (tp and tp.get('zero')) or (kind in ('pytest', 'unittest') and t['exit'] == 5) or (not tp and ZERO_RE.search(t['text'])):
            return ('zero-tests', '0개 실행 — 테스트를 찾지 못했다')
        return None

    def judge_plain(self, name, t, target, sfile, row, inventory):
        text = t['text']
        m = None
        for m in re.finditer(r'통과 (\d+) / 실패 (\d+)', text):
            pass
        row['summary'] = m.group(0) if m else last_line(text)
        row['counts'] = {'pass': int(m.group(1)), 'fail': int(m.group(2))} if m else None
        if name == 'meta-test':
            # 격리 줄 — 검사한 설치본(오버레이 레포면 오버레이)이 이 스냅숏인가. 심링크를 푼 실경로로 비교한다.
            im = re.search(r'^== 격리 실행: 설치본 = (.*?)(?: \+ 오버레이 (.*?))? \(임시 HOME ', text, re.M)
            seen = (im.group(2) or im.group(1)) if im else None
            row['isolation'] = im.group(0) if im else None
            if not im:
                self.add('not-verified', sfile, '', True, 'meta-test: 격리 줄(== 격리 실행: 설치본 = …)이 없다 — 무엇을 검사했는지 모른다')
            elif os.path.realpath(seen) != os.path.realpath(target):
                self.add('not-verified', sfile, '', True, f'meta-test: 검사한 설치본이 스냅숏이 아니다 ({seen})')
            if not m:
                self.inv_gaps.append(f'suite:{name}')
                self.add('not-verified', sfile, '', True, f'meta-test: 요약 줄(통과 N / 실패 M)이 없다 (exit {t["exit"]})')
            for x in re.findall(r'^\s*(✅|❌) (.+)$', text, re.M):
                inventory.append({'file': sfile, 'name': x[1].strip(), 'passed': x[0] == '✅'})
        failed = t['exit'] != 0 or (m and int(m.group(2)) > 0)
        if failed:
            bad = [x.strip() for x in re.findall(r'^\s*❌ (.+)$', text, re.M)]
            self.add('regression-suite', sfile, '', True,
                     f'{name}: exit {t["exit"]}' + (f', {row["summary"]}' if m else '') + (f' — ' + '; '.join(bad[:5]) if bad else f' — {last_line(text)}'))

    def judge_mutation(self, r, mut, merr, sfile, row):
        refs_want = list(((self.tm.get('mutations') or {}).get('refs')) or [])
        mu = {'exit': None, 'refs': {}, 'results': [], 'tested': []}
        if not r:
            row.update(exit=None, summary=f'변이 전용 체크아웃이 없어 돌리지 못했다 — {merr}')
            self.add('not-verified', sfile, '', True, f'mutation: 돌리지 못했다 — {merr}')
            mu['tested'] = [{'ref': x, 'test': '', 'ran': False, 'passed': False, 'evidence': f'변이 체크아웃 없음: {merr}'} for x in refs_want]
            return mu
        row.update(exit=r['exit'], durationMs=r['durationMs'], logSha256=r['logSha256'])
        lines = re.findall(r'^MUTATION (\S+) (\S+).*$', r['text'], re.M)
        full = re.findall(r'^(MUTATION (\S+) \S+.*)$', r['text'], re.M)
        refs = dict(re.findall(r'^REF (\S+) (\S+)$', r['text'], re.M))
        mu.update(exit=r['exit'], refs=refs, results=[{'name': n, 'status': s} for n, s in lines if n != '<baseline>'])
        row['summary'] = f'exit {r["exit"]} · refs ' + (', '.join(f'{k}={v}' for k, v in sorted(refs.items())) or '없음')
        if r['exit'] not in (0, 1):
            self.add('not-verified', sfile, '', True, f'mutation: exit {r["exit"]} — 사용법·안전 오류이거나 돌리지 못했다: {last_line(r["text"])}')
        by_ref = {}
        for ln, name in full:
            rm = re.search(r' refs=(\S+)', ln)
            for x in (rm.group(1).split(',') if rm else []):
                by_ref.setdefault(x, []).append((name, ln))
        for x in sorted(set(refs_want) | set(refs)):
            st = refs.get(x)
            ev = by_ref.get(x, [])
            mu['tested'].append({'ref': x, 'test': ', '.join(n for n, _ in ev),
                                 'ran': st in ('killed', 'survived', 'compile-error', 'timeout'),
                                 'passed': st == 'killed',
                                 'evidence': ' | '.join(l[:300] for _, l in ev) or (f'REF {x} {st}' if st else '실행 흔적 없음')})
        return mu

    def finish(self, res, inventory):
        res['inventory'] = sorted(inventory, key=lambda x: (x['file'], x['name'], x['passed']))
        res['inventoryGaps'] = sorted(set(getattr(self, 'inv_gaps', None) or []))
        res['findings'] = [self.findings[k] for k in sorted(self.findings)]
        blocking = any(f['blocking'] for f in res['findings'])
        # FAIL 이 FALLBACK 보다 앞이다 — 러너를 못 정했어도 이미 잡힌 blocking(tsc·eslint·회귀 명령)을 에이전트 재실행으로 넘기면
        #  같은 실패를 한 번 더 돌릴 뿐이고, 에이전트 판정이 그것을 덮을 길이 열린다.
        res['status'] = 'FAIL' if blocking else 'FALLBACK' if (res.get('runner') or {}).get('kind') == 'undetermined' else 'PASS'
        res['finishedAt'] = now_iso()
        write_once(os.path.join(self.d, 'result.json'), json_bytes(res, sort_keys=True, indent=1) + b'\n')


def suite_file(cmd, token):
    m = re.search(re.escape(token) + r'/(\S+?\.(?:sh|py|js|mjs|cjs))\b', cmd)
    return m.group(1) if m else None


def last_line(text):
    xs = [x.strip() for x in text.splitlines() if x.strip()]
    return xs[-1][:200] if xs else '(출력 없음)'


def worker_failed_result(d, why, raw=None):
    try:
        raw = raw if raw is not None else open(os.path.join(d, 'classification.json'), 'rb').read()
        cls = json.loads(raw)
    except Exception:
        raw, cls = b'', {}
    return json_bytes({'runNonce': cls.get('runNonce'), 'classificationSha256': hashlib.sha256(raw).hexdigest() if raw else None,
                       'tree': (cls.get('snapshot') or {}).get('tree'), 'baselineTree': None, 'startedAt': None,
                       'finishedAt': now_iso(), 'suites': [], 'checks': {}, 'mutations': None, 'inventory': [],
                       'runner': None, 'status': 'FAIL',
                       'findings': [{'rule': 'not-verified', 'file': '', 'symbol': '', 'blocking': True, 'summary': why[:400]}]},
                      sort_keys=True, indent=1) + b'\n'


def cmd_worker(argv):
    d = argv[0]
    try:
        Worker(d).main()
    except Exception as e:
        import traceback
        traceback.print_exc()
        write_once(os.path.join(d, 'result.json'), worker_failed_result(d, f'일꾼 오류: {type(e).__name__}: {e}'))
    return 0


# ── wait ─────────────────────────────────────────────────────────────────────────────────────────
def digest_text(d, nonce):
    rp = os.path.join(d, 'result.json')
    raw = open(rp, 'rb').read()
    sha = hashlib.sha256(raw).hexdigest()
    r = json.loads(raw)
    st = r.get('status') if r.get('status') in ('PASS', 'FAIL', 'FALLBACK') else 'FAIL'
    tail = f'pf-tests-done nonce={nonce} status={st} exit={0 if st == "PASS" else 1} sha256={sha}'
    head = [f'run-tests nonce={nonce} status={st} runner={(r.get("runner") or {}).get("kind")}'
            + (f'({(r.get("runner") or {}).get("basis")})' if r.get('runner') else '')]
    nd = [f'{k}={v.get("used")}({v.get("basis")}{"" if v.get("satisfied") is not False else ",MISMATCH " + str(v.get("required"))})'
          for k, v in sorted((r.get('node') or {}).items()) if isinstance(v, dict) and v.get('basis') != 'no-requirement']
    if nd:
        head.append(('node: ' + ' '.join(nd))[:200])
    for s in r.get('suites') or []:
        head.append(f'suite {s.get("name")}: exit={s.get("exit")} {s.get("summary") or ""}'.rstrip()[:200])
    for k in ('eslint', 'convention', 'tsc', 'jest'):
        c = (r.get('checks') or {}).get(k) or {}
        if c.get('ran'):
            head.append(f'check {k}: exit={c.get("exit")} new={len(c.get("new") or [])} preexisting={len(c.get("preexisting") or [])}')
    fs = r.get('findings') or []
    nb = sum(1 for f in fs if f.get('blocking'))
    head.append(f'findings: blocking={nb} non-blocking={len(fs) - nb}')
    flines = [f'- {"B" if f.get("blocking") else "-"} {f.get("rule")} {f.get("file") or "-"}{("#" + f["symbol"]) if f.get("symbol") else ""}: {f.get("summary")}'[:220]
              for f in sorted(fs, key=lambda f: not f.get('blocking'))]
    # 게이트(prepare)가 시작한 실행이면 다음 명령 한 줄 — prepare 가 남긴 상태 파일의 명령을 그대로 옮긴다(지어내지 않는다).
    nxt = []
    try:
        st_ = json.load(open(d + '.prepare.json', encoding='utf-8'))
        if isinstance(st_.get('afterCmd'), str) and st_['afterCmd']:
            nxt = [f'next: {st_["afterCmd"]}']
    except Exception:
        pass
    foot = nxt + [f'results: {d}', tail]
    keep = len(flines)
    while True:
        body = head + flines[:keep] + ([f'- … 외 {len(flines) - keep}건 (result.json)'] if keep < len(flines) else []) + foot
        txt = '\n'.join(body) + '\n'
        if len(txt.encode('utf-8', 'replace')) < DIGEST_CAP or keep == 0:
            break
        keep -= 1
    if len(txt.encode('utf-8', 'replace')) >= DIGEST_CAP:   # 그래도 넘치면 머리도 줄인다 — 다이제스트 줄은 지킨다
        txt = '\n'.join([head[0], *(x[:600] for x in foot[:-1]), tail]) + '\n'
    return txt


def cmd_wait(argv):
    if len(argv) != 2:
        die('usage: run-tests.sh wait <repo> <nonce>')
    repo, nonce = argv
    if not NONCE_RE.match(nonce):
        die(f'nonce 는 영숫자다: {nonce!r}')
    if not os.path.isdir(repo):
        die(f'레포가 없다: {repo}')
    d = os.path.join(results_root(repo), nonce)
    if not os.path.isdir(d):
        die(f'시작된 적 없는 nonce 다: {nonce} — 먼저 run-tests.sh start')
    try:
        lim = float(os.environ.get('PF_WAIT') or 100)
    except ValueError:
        lim = 100.0
    lim = max(0.0, min(lim, 100.0))
    end = time.time() + lim
    rp = os.path.join(d, 'result.json')
    while True:
        if os.path.isfile(rp):
            sys.stdout.write(digest_text(d, nonce))
            return 0
        dead = worker_dead(d)
        if dead:
            write_once(rp, worker_failed_result(d, f'일꾼이 결과 없이 끝났다 ({dead})'))
            continue
        if time.time() >= end:
            break
        time.sleep(min(1.0, max(0.05, end - time.time())))
    print(f'pf-tests-pending nonce={nonce}')
    return 0


def worker_dead(d):
    try:
        pid = int(open(os.path.join(d, 'worker.pid')).read().strip())
        meta = json.load(open(os.path.join(d, 'meta.json')))
    except Exception:
        # 시작 중이거나, start 가 mkdir 뒤 결과도 pid 도 남기지 못하고 죽었다(SIGKILL 등). start 는 수 초 안에 pid 를 쓰므로
        #  디렉터리가 START_GRACE 초 넘게 pid 없이 있으면 죽은 것으로 본다.
        try:
            grace = float(os.environ.get('PF_START_GRACE') or 60)
        except ValueError:
            grace = 60.0
        try:
            age = time.time() - os.stat(d).st_mtime
        except OSError:
            return None
        return f'worker.pid 없이 {int(age)}초 — start 가 일꾼을 띄우지 못했다' if age > grace else None
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return f'pid {pid} 없음'
    except PermissionError:
        pass
    if time.time() > int(meta.get('startedEpoch') or 0) + int(meta.get('deadline') or 1800) + 300:
        return '시간 한도 + 300초 경과'
    return None


def main():
    if len(sys.argv) < 2:
        die('usage: run-tests.sh start|wait …')
    sub, argv = sys.argv[1], sys.argv[2:]
    if sub == 'start':
        return cmd_start(argv)
    if sub == 'wait':
        return cmd_wait(argv)
    if sub == '_worker' and len(argv) == 1:
        return cmd_worker(argv)
    die(f'모르는 하위 명령: {sub}')


if __name__ == '__main__':
    sys.exit(main())
