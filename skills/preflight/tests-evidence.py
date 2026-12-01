#!/usr/bin/env python3
# preflight tests-evidence — 결정론 테스트 실행(run-tests.sh start|wait)의 증거를 메인 세션 전사에서 검증한다.
#
# receipt.sh record 는 lanes 의 test-runner 항목이 표시(아래 「표시」)를 달면 이 검증을 부른다. 분류가 결정론 모드
#  (laneMeta.test-runner.testsMode=deterministic)인데 표시가 없으면 expect=FALLBACK 으로 부른다 — 그 nonce 의 실행이 FALLBACK 으로
#  끝났다는 증거가 있을 때만 에이전트 경로 기록을 받는다. 표시는 preflight.js 가 args.tests 로 합성한 lane 에 단다.
#  근거는 DECISIONS.md 2026-12-01 「결정론 테스트 실행의 증거 — 메인 세션 전사」·「결정론 테스트 실행을 게이트에 잇는다」.
#
# usage:
#   tests-evidence.py cmds <repo> <nonce>
#       stdout JSON {"start","wait","after","snapshots","resultDir"} — 정본 start·wait·after(preflight-run.sh after-tests) 명령 문자열.
#       prepare 가 메인에 낼 명령과 기록 단계가 전사에서 찾는 명령이 이 함수 하나에서 나온다. 엔진 경로는 이 파일의 **실경로**
#       (심링크를 푼 디렉터리)다 — 설치 심링크로 부른 prepare 와 레포 경로로 부른 receipt.sh 가 같은 문자열을 얻는다.
#       --snapshots 파일 자리는 `<공통 gitdir>/claude-preflight.tests/<nonce>.snapshots.json` 로 고정한다 — prepare 가 그 자리에 쓴다.
#   tests-evidence.py verify <repo>     (receipt.sh record 가 부른다)
#       stdin JSON {"classify":{…}, "lane":<lanes 의 test-runner 항목>, "transcripts":<워크플로 전사 디렉터리|"">, "recordTs":<epoch 초>,
#                   "expect"?:"FALLBACK"}
#       expect=FALLBACK 은 표시 없는(에이전트 경로) 기록의 검증이다 — nonce 는 분류의 runNonce, 결과 status 가 FALLBACK 이어야 하고
#       승격 검사는 하지 않는다(판정은 에이전트 전사가 한다). 나머지 대조(정본 명령·sha·분류 결속·시각·suites)는 같다.
#       stdout JSON {"ok":true, "evidence":{…}} 또는 {"ok":false, "reason":<사유>, "detail":<원인 코드>, "lines":[사람용 줄], "log":{…}}
#       exit 0 (판정은 JSON 으로 전한다) · 입력 오류 2.
#
# 표시(lanes 의 test-runner 항목): {"status":"PASS","via":"run-tests","nonce":"<분류 runNonce>"}
#   waived 면제는 다른 lane 과 같은 꼴({"waived":true,"originalStatus":…,"reason":…})을 더한다.
#
# 거부 사유:
#   tests-no-evidence         정본 wait 의 완료 줄이 든 tool_result 가 후보 전사에 없다(echo 흉내·persisted-output·자동 백그라운드·
#                             is_error·완료 줄 0개 또는 여럿·정본 start 없음·결과 파일 없음 포함 — detail 로 가른다).
#                             nonce 를 언급한 `run-tests.sh start|wait` 꼴인데 정본과 글자가 다른 명령(엔진 경로·인자 차이)이 있으면
#                             detail non-canonical-cmd 다 — 결과 자리를 손댄 것이 아니라 다른 명령을 부른 것이라 정본 명령을 안내한다
#   tests-digest-mismatch     완료 줄의 sha256 이 지금 result.json 의 sha256 과 다르다(손으로 쓴 결과·결과 덮어쓰기)
#   tests-stale               표시의 nonce·result 의 runNonce·tree·분류 사본이 기록하는 분류와 다르다, 또는 시각 순서가 어긋났다
#   tests-not-fallback        expect=FALLBACK 인데 결과 status 가 FALLBACK 이 아니다(결정론 판정이 난 실행을 에이전트 결과로 바꿔 기록)
#   tests-tampered            후보 전사에서 정본 세 명령 밖의 Write·Edit·MultiEdit·NotebookEdit·Bash 입력이 nonce 를 언급했다
#                             (결과 경로·스냅숏 파일 이름에 nonce 가 들어 있다). lanes 표시 꼴 `"nonce":"<n>"` 은 언급으로 세지 않는다
#   tests-evidence-elsewhere  완료 줄이 후보 밖(다른 세션·워크플로 전사)에만 있다, 또는 대체 탐색에서 후보 파일이 여럿이다
#   suite-not-run             분류의 회귀 명령(이름·marker)이 result.suites 에 없다
#   concealed-promotion       result.status 가 PASS 가 아닌데 lanes 는 통과 상태이고 waived 가 없다
import calendar
import glob
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys

NONCE_RE = re.compile(r'^[A-Za-z0-9]{1,64}$')
DONE_RE = re.compile(r'^pf-tests-done nonce=(\S+) status=(\S+) exit=(\d+) sha256=([0-9a-f]{64})$')
TS_RE = re.compile(r'^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.(\d+))?Z$')
WRITE_TOOLS = ('Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'Bash')
OK_STATUS = ('PASS', 'SKIPPED', 'NOT_APPLICABLE')
RECENT = 6 * 3600


def _git(repo, *a):
    p = subprocess.run(['git', '-C', repo, *a], capture_output=True, text=True, errors='surrogateescape')
    return p.stdout.strip() if p.returncode == 0 else None


def engine_dir():
    return os.path.dirname(os.path.realpath(__file__))


# CONTRACT: run-tests-cmds-is-one-function
# 정본 명령은 여기 하나에서 만든다. prepare 가 메인에 낼 명령과 기록 단계가 전사에서 글자 그대로 찾는 명령이 갈리면
#  정상 실행이 tests-no-evidence 로 거부된다. 레포는 show-toplevel, 결과 자리는 run-tests.py results_root 와 같은 규칙
#  (공통 gitdir 의 realpath)이다.
def cmds(repo, nonce):
    top = _git(repo, 'rev-parse', '--show-toplevel')
    common = _git(top, 'rev-parse', '--git-common-dir') if top else None
    if not top or not common:
        return None
    root = os.path.join(os.path.realpath(os.path.join(top, common)), 'claude-preflight.tests')
    rt = os.path.join(engine_dir(), 'run-tests.sh')
    snaps = os.path.join(root, f'{nonce}.snapshots.json')
    q = lambda xs: ' '.join(shlex.quote(x) for x in xs)
    return {'start': q(['bash', rt, 'start', top, nonce, f'--snapshots={snaps}']),
            'wait': q(['bash', rt, 'wait', top, nonce]),
            'after': q(['bash', os.path.join(engine_dir(), 'preflight-run.sh'), 'after-tests', top, nonce]),
            'snapshots': snaps, 'resultDir': os.path.join(root, nonce)}


def _epoch(ts):
    m = TS_RE.match(ts or '')
    if not m:
        return None
    y, mo, d, h, mi, s, frac = m.groups()
    return calendar.timegm((int(y), int(mo), int(d), int(h), int(mi), int(s))) + (float('0.' + frac) if frac else 0.0)


def _text(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return '\n'.join(b.get('text', '') for b in content if isinstance(b, dict) and b.get('type') == 'text')
    return ''


def _projects_root():
    return os.path.join(os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude'), 'projects')


# 후보 전사 — 메인 세션 전사와 같은 세션의 서브에이전트 전사(워크플로 아래 제외).
#  워크플로 전사 디렉터리는 `<root>/<proj>/<session>/subagents/workflows/wf_*` 꼴이다(receipt.sh 표식 탐색과 같은 레이아웃).
#  둘 다 없으면 `<root>/*/*.jsonl` 최상위에서 최근 6시간 안에 바뀌었고 완료 줄이 든 파일이 정확히 하나일 때만 그것을 쓴다.
def candidates(tdir, nonce):
    if tdir:
        wf = os.path.realpath(tdir) if os.path.isdir(tdir) else os.path.abspath(tdir)
        wfs = os.path.dirname(wf)
        sub = os.path.dirname(wfs)
        sess = os.path.dirname(sub)
        if (os.path.basename(wf).startswith('wf_') and os.path.basename(wfs) == 'workflows'
                and os.path.basename(sub) == 'subagents'):
            found = ([sess + '.jsonl'] if os.path.isfile(sess + '.jsonl') else []) \
                + sorted(glob.glob(os.path.join(glob.escape(sub), 'agent-*.jsonl')))
            if found:
                return found, 'session', None
    pat = f'pf-tests-done nonce={nonce} '.encode()
    cut = __import__('time').time() - RECENT
    hits = []
    for f in glob.glob(os.path.join(glob.escape(_projects_root()), '*', '*.jsonl')):
        try:
            if os.path.getmtime(f) < cut:
                continue
            with open(f, 'rb') as fh:
                if pat in fh.read():
                    hits.append(f)
        except OSError:
            continue
    if len(hits) == 1:
        return hits, 'search', None
    return [], 'search', len(hits)


def _strings(x):
    if isinstance(x, str):
        yield x
    elif isinstance(x, dict):
        for v in x.values():
            yield from _strings(v)
    elif isinstance(x, list):
        for v in x:
            yield from _strings(v)


# 언급 = 입력의 문자열 값 어디든 nonce 가 낱말로 나온다. 단 lanes 표시 꼴(`"nonce":"<n>"`)은 뺀다 — 메인에서 기록할 때 lane 결과를
#  파일로 쓰거나(@파일) 인자로 넘기는 것은 결과 자리를 건드리는 일이 아니다.
def _mentions(inp, nonce):
    pair = re.compile(r'\\?"nonce\\?"\s*:\s*\\?"' + re.escape(nonce) + r'\\?"')
    word = re.compile(r'(?<![A-Za-z0-9])' + re.escape(nonce) + r'(?![A-Za-z0-9])')
    return any(word.search(pair.sub(' ', s)) for s in _strings(inp))


# 정본과 다른 run-tests 호출 — 명령 자리 어디든 `run-tests.sh` 뒤에 start|wait 가 오고 nonce 를 언급한다.
RT_CALL = re.compile(r'run-tests\.sh[\'"]?\s+(?:start|wait)\b')


def scan(files, nonce, start_cmd, wait_cmd, after_cmd=None):
    """후보 전사에서 정본 start·wait 실행과 nonce 언급을 모은다.
    tool_use 는 상위 type 이 assistant 인 행, tool_result 는 user 인 행만 본다 — 요청 사본(api-request-blob 등)은 같은 블록을 한 번 더 싣는다."""
    starts, waits, tampered, noncanon = [], [], [], []
    for f in files:
        uses = {}
        try:
            fh = open(f, encoding='utf-8', errors='replace')
        except OSError:
            continue
        with fh:
            for ln in fh:
                if nonce not in ln and not any(i in ln for i in uses):
                    continue
                try:
                    o = json.loads(ln)
                except Exception:
                    continue
                if not isinstance(o, dict):
                    continue
                m = o.get('message')
                c = m.get('content') if isinstance(m, dict) else None
                if not isinstance(c, list):
                    continue
                for b in c:
                    if not isinstance(b, dict):
                        continue
                    if b.get('type') == 'tool_use' and o.get('type') == 'assistant':
                        nm = str(b.get('name') or '').split('__')[-1]
                        inp = b.get('input') if isinstance(b.get('input'), dict) else {}
                        cmd = inp.get('command') if nm == 'Bash' else None
                        if cmd == start_cmd:
                            starts.append({'file': f, 'ts': o.get('timestamp')})
                        elif cmd == wait_cmd:
                            uses[b.get('id') or ''] = {'file': f, 'ts': o.get('timestamp'),
                                                       'background': bool(inp.get('run_in_background'))}
                        elif cmd is not None and after_cmd and cmd == after_cmd:
                            pass   # 정본 after-tests — 결과를 읽어 다음 행동을 낼 뿐 결과 자리를 쓰지 않는다
                        elif isinstance(cmd, str) and RT_CALL.search(cmd) and _mentions(inp, nonce):
                            noncanon.append({'file': f, 'ts': o.get('timestamp'), 'cmd': cmd[:300]})
                        elif nm in WRITE_TOOLS and _mentions(inp, nonce):
                            tampered.append({'file': f, 'tool': nm, 'ts': o.get('timestamp')})
                    elif b.get('type') == 'tool_result' and o.get('type') == 'user' and b.get('tool_use_id') in uses:
                        u = uses[b['tool_use_id']]
                        tur = o.get('toolUseResult') if isinstance(o.get('toolUseResult'), dict) else {}
                        txt = _text(b.get('content'))
                        lines = [x.strip() for x in txt.splitlines() if x.strip()]
                        done = [x for x in lines if x.startswith('pf-tests-done ')]
                        w = {'file': f, 'useTs': u['ts'], 'ts': o.get('timestamp'), 'kind': None, 'line': None}
                        if b.get('is_error'):
                            w['kind'] = 'is-error'
                        elif u['background'] or tur.get('backgroundTaskId'):
                            w['kind'] = 'background'
                        elif tur.get('persistedOutputPath') or txt.lstrip().startswith('<persisted-output>'):
                            w['kind'] = 'persisted-output'
                        elif not done:
                            w['kind'] = 'pending' if any(x.startswith('pf-tests-pending ') for x in lines) else 'no-digest-line'
                        elif len(done) > 1 or lines[-1] != done[0]:
                            w['kind'] = 'digest-line-not-single'
                        else:
                            mm = DONE_RE.match(done[0])
                            w['kind'] = 'done' if mm and mm.group(1) == nonce else 'digest-line-malformed'
                            w['line'] = done[0]
                            w['sha'] = mm.group(4) if mm else None
                        waits.append(w)
    return starts, waits, tampered, noncanon


def elsewhere(nonce, files):
    """후보 밖에서 완료 줄이 든 최근 전사 수 — 다른 세션·워크플로 전사(어디서든 하위 깊이 상관없이)."""
    pat = f'pf-tests-done nonce={nonce} '.encode()
    cut = __import__('time').time() - RECENT
    have = {os.path.realpath(f) for f in files}
    n = 0
    for f in glob.glob(os.path.join(glob.escape(_projects_root()), '**', '*.jsonl'), recursive=True):
        try:
            if os.path.realpath(f) in have or os.path.getmtime(f) < cut:
                continue
            with open(f, 'rb') as fh:
                if pat in fh.read():
                    n += 1
        except OSError:
            continue
    return n


def _st(v):
    return (v.get('status') if isinstance(v, dict) else v) or ''


def verify(repo, payload):
    cls = payload.get('classify') if isinstance(payload.get('classify'), dict) else {}
    lane = payload.get('lane') if isinstance(payload.get('lane'), dict) else {}
    tdir = payload.get('transcripts') or ''
    rts = float(payload.get('recordTs') or 0)
    expect = payload.get('expect')
    # 표시 없는 기록(에이전트 경로)은 분류의 runNonce 로 그 실행을 찾는다
    nonce = str((cls.get('runNonce') if expect == 'FALLBACK' else lane.get('nonce')) or '')

    def no(reason, detail, lines, **log):
        return {'ok': False, 'reason': reason, 'detail': detail, 'lines': lines, 'log': {'detail': detail, 'nonce': nonce or None, **log}}

    if not NONCE_RE.match(nonce):
        return no('tests-no-evidence', 'marker-nonce-invalid', [f"test-runner 표시(via run-tests)의 nonce 가 영숫자가 아니다: {nonce!r}"])
    if nonce != cls.get('runNonce'):
        return no('tests-stale', 'nonce-differs', [f"표시의 nonce {nonce} 가 기록하는 분류의 runNonce {cls.get('runNonce')} 와 다르다 — 앞 라운드의 실행이다"])
    cm = cmds(repo, nonce)
    if not cm:
        return no('tests-no-evidence', 'no-repo', [f"레포를 해석하지 못했다: {repo}"])
    rp = os.path.join(cm['resultDir'], 'result.json')
    try:
        raw = open(rp, 'rb').read()
        res = json.loads(raw)
        if not isinstance(res, dict):
            raise ValueError
    except Exception:
        return no('tests-no-evidence', 'no-result', [f"결과 파일이 없거나 읽히지 않는다: {rp}"])
    sha = hashlib.sha256(raw).hexdigest()

    files, how, nsearch = candidates(tdir, nonce)
    if not files:
        if nsearch:
            return no('tests-evidence-elsewhere', 'search-ambiguous',
                      [f"메인 세션 전사를 정하지 못했고, 완료 줄이 든 최근 전사가 {nsearch}개다 — 하나일 때만 쓴다"], matches=nsearch)
        return no('tests-no-evidence', 'no-transcript', ["메인 세션 전사를 찾지 못했고, 완료 줄이 든 최근 전사도 없다"])
    starts, waits, tampered, noncanon = scan(files, nonce, cm['start'], cm['wait'], cm['after'])
    if tampered:
        return no('tests-tampered', 'nonce-mentioned',
                  [f"정본 start·wait 밖에서 nonce 를 언급한 도구 호출이 {len(tampered)}건이다 (" +
                   ', '.join(sorted({t['tool'] for t in tampered})) + ") — 결과 자리를 손댄 실행은 증거로 받지 않는다"],
                  tools=sorted({t['tool'] for t in tampered}), count=len(tampered))
    if noncanon:
        return no('tests-no-evidence', 'non-canonical-cmd',
                  [f"정본과 글자가 다른 run-tests.sh 호출이 {len(noncanon)}건이다 — 정본 명령만 증거로 받는다 (엔진 경로·인자까지 같아야 한다)",
                   f"  첫 호출: {noncanon[0]['cmd'][:200]}", f"  정본 start: {cm['start']}", f"  정본 wait: {cm['wait']}",
                   "  prepare 부터 다시 돌리고 prepare 가 낸 명령을 글자 그대로 실행해라"], count=len(noncanon))
    done = [w for w in waits if w['kind'] == 'done']
    if not done:
        n_else = elsewhere(nonce, files)
        if n_else:
            return no('tests-evidence-elsewhere', 'outside-candidates',
                      [f"완료 줄이 이 세션 밖의 전사 {n_else}개에만 있다 (다른 세션 또는 워크플로 전사) — 메인 세션·그 서브에이전트의 실행만 받는다"],
                      matches=n_else)
        kinds = sorted({w['kind'] for w in waits})
        why = ('no-start' if not starts and not waits else 'no-wait' if not waits else kinds[-1] if len(kinds) == 1 else ','.join(kinds))
        return no('tests-no-evidence', why,
                  ["정본 wait 명령의 완료 줄이 든 tool_result 가 없다" + (f" (wait 결과 꼴: {', '.join(kinds)})" if kinds else "") +
                   (" — 정본 start 실행도 없다" if not starts else ""),
                   f"  정본 wait: {cm['wait']}"], waits=len(waits), starts=len(starts), source=how)
    if not starts:
        return no('tests-no-evidence', 'no-start', ["완료 줄은 있으나 정본 start 명령 실행이 없다", f"  정본 start: {cm['start']}"], source=how)
    bad = [w for w in done if w.get('sha') != sha]
    if bad:
        return no('tests-digest-mismatch', 'sha-differs',
                  [f"완료 줄의 sha256 {bad[0].get('sha', '')[:12]} 이 지금 result.json 의 {sha[:12]} 와 다르다 — 결과가 실행 뒤 바뀌었다"],
                  declared=(bad[0].get('sha') or '')[:12], current=sha[:12])
    # 결과가 이 분류의 것인가 — runNonce · tree · start 가 복사해 둔 분류 사본.
    snap_tree = (cls.get('snapshot') or {}).get('tree')
    try:
        craw = open(os.path.join(cm['resultDir'], 'classification.json'), 'rb').read()
        cobj = json.loads(craw)
    except Exception:
        craw, cobj = None, None
    stale = []
    if res.get('runNonce') != nonce:
        stale.append('runNonce')
    if not snap_tree or res.get('tree') != snap_tree:
        stale.append('tree')
    if craw is None or hashlib.sha256(craw).hexdigest() != res.get('classificationSha256') or cobj != cls:
        stale.append('classificationSha256')
    if stale:
        return no('tests-stale', 'binding:' + ','.join(stale),
                  [f"result.json 이 기록하는 분류의 것이 아니다 (다른 값: {', '.join(stale)}) — 분류부터 다시 돌려라"], fields=stale)
    # 시각 — 정본 start 실행 ≤ 완료 tool_result ≤ 기록. 분류에는 시각이 없다 — 분류 사본 대조(위)가 start 를 이 분류 뒤에 묶는다
    #  (runNonce 는 분류마다 새로 뽑는다).
    last = max(done, key=lambda w: w['ts'] or '')
    t_done = _epoch(last['ts'])
    t_start = min((x for x in (_epoch(s['ts']) for s in starts) if x is not None), default=None)
    if t_done is None or t_start is None or not (t_start <= t_done <= rts + 1):
        return no('tests-stale', 'timing',
                  [f"시각 순서가 어긋났다: start {starts[0]['ts']} · 완료 {last['ts']} · 기록 {int(rts)} (start ≤ 완료 ≤ 기록이어야 한다)"])
    # suites — 분류가 정한 회귀 명령(이름·marker)이 결과에 전부 있어야 한다.
    want = [s for s in (((cls.get('laneMeta') or {}).get('test-runner') or {}).get('suites') or []) if isinstance(s, dict)]
    have = {(s.get('name'), s.get('marker')) for s in (res.get('suites') or []) if isinstance(s, dict)}
    miss = [s.get('name') for s in want if (s.get('name'), s.get('marker')) not in have]
    if miss:
        return no('suite-not-run', 'result-suites', [f"분류기가 정한 회귀 명령이 결과에 없다: {', '.join(map(str, miss))}"], suites=miss)
    # 판정 승격 — 독립 기록은 result.json 의 status 다(sha 로 하네스 tool_result 에 묶였다).
    st = res.get('status')
    if expect == 'FALLBACK':
        if st != 'FALLBACK':
            return no('tests-not-fallback', 'result-status',
                      [f"결정론 모드 분류인데 test-runner 에 표시(via run-tests)가 없고, 그 실행(nonce {nonce})의 결과는 FALLBACK 이 아니라 {st} 다",
                       "  에이전트 경로 기록은 러너를 정하지 못해 FALLBACK 으로 끝난 실행에만 받는다"], status=st)
    elif st != 'PASS' and _st(lane) in OK_STATUS and not lane.get('waived'):
        return no('concealed-promotion', 'result-status',
                  [f"test-runner: 결과 status={st} 인데 waived 없이 {_st(lane)} 로 기록"], status=st)
    return {'ok': True, 'evidence': {'via': 'run-tests' if expect != 'FALLBACK' else 'run-tests-fallback', 'nonce': nonce,
                                     'resultSha256': sha, 'status': st,
                                     'source': how, 'files': len(files), 'startAt': starts[0]['ts'], 'doneAt': last['ts'],
                                     'calls': len(starts) + len(waits)}}


def main():
    if len(sys.argv) == 4 and sys.argv[1] == 'cmds':
        if not NONCE_RE.match(sys.argv[3]):
            print(f'tests-evidence: nonce 는 영숫자다: {sys.argv[3]!r}', file=sys.stderr)
            return 2
        c = cmds(sys.argv[2], sys.argv[3])
        if not c:
            print(f'tests-evidence: git 레포가 아니다: {sys.argv[2]}', file=sys.stderr)
            return 2
        print(json.dumps(c, ensure_ascii=False))
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == 'verify':
        try:
            payload = json.load(sys.stdin)
        except Exception as e:
            print(f'tests-evidence: 입력 JSON 을 읽지 못했다: {e}', file=sys.stderr)
            return 2
        print(json.dumps(verify(sys.argv[2], payload if isinstance(payload, dict) else {}), ensure_ascii=False))
        return 0
    print('usage: tests-evidence.py cmds <repo> <nonce> | verify <repo> < payload.json', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
