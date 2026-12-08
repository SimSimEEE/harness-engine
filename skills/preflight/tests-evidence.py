#!/usr/bin/env python3
# preflight tests-evidence — 결정론 테스트 실행(run-tests.sh start|wait)의 증거를 메인 세션 전사에서 검증한다.
#
# receipt.sh record 는 lanes 의 test-runner 항목이 표시(아래 「표시」)를 달면 이 검증을 부른다. 분류가 test-runner 를
#  골랐는데 표시가 없으면 expect=FALLBACK 으로 부른다 — 그 nonce 의 실행이 FALLBACK 으로
#  끝났다는 증거가 있을 때만 에이전트 경로 기록을 받는다. 표시는 preflight.js 가 args.tests 로 합성한 lane 에 단다.
#  근거는 DECISIONS.md 2026-12-01 「결정론 테스트 실행의 증거 — 메인 세션 전사」·「결정론 테스트 실행을 게이트에 잇는다」.
#
# usage:
#   tests-evidence.py cmds <repo> <nonce>
#       stdout JSON {"start","wait","after","snapshots","resultDir"} — 정본 start·wait·after(preflight-run.sh after-tests) 명령 문자열.
#       prepare 가 메인에 낼 명령과 기록 단계가 전사에서 찾는 명령이 이 함수 하나에서 나온다. 엔진 경로는 이 파일의 **실경로**
#       (심링크를 푼 디렉터리)다 — 설치 심링크로 부른 prepare 와 레포 경로로 부른 receipt.sh 가 같은 문자열을 얻는다.
#       --snapshots 파일 자리는 `<공통 gitdir>/claude-preflight.tests/<nonce>.snapshots.json` 로 고정한다 — prepare 가 그 자리에 쓴다.
#   tests-evidence.py plan-tests        (preflight-run.sh after-tests 가 부른다)
#       stdin JSON {"classify":{…}, "result":<result.json>} → stdout JSON — 계획 테스트 사전 점검(아래 plan_tests). exit 0 · 입력 오류 2.
#       verify 도 같은 함수로 evidence.planTests 를 낸다(머지 보고의 닫힘 수).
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
#                             detail non-canonical-cmd 다 — 결과 자리를 손댄 것이 아니라 다른 명령을 부른 것이라 정본 명령을 안내한다.
#                             같은 Bash 명령이 run-tests 호출 밖(`;`·`&&`·`|` 로 이은 다른 조각, 그 호출의 리디렉션 대상)에서도 nonce 를
#                             언급하면 결과 자리를 손댄 것이므로 아래 tests-tampered 다(두 진단이 다 남고 사유는 tampered 가 앞선다)
#   tests-digest-mismatch     완료 줄의 sha256 이 지금 result.json 의 sha256 과 다르다(손으로 쓴 결과·결과 덮어쓰기)
#   tests-stale               표시의 nonce·result 의 runNonce·tree·분류 사본이 기록하는 분류와 다르다, 또는 시각 순서가 어긋났다
#   tests-not-fallback        expect=FALLBACK 인데 결과 status 가 FALLBACK 이 아니다(결정론 판정이 난 실행을 에이전트 결과로 바꿔 기록)
#   tests-tampered            후보 전사에서 정본 세 명령 밖의 Write·Edit·MultiEdit·NotebookEdit·Bash 입력이 nonce 를 언급했다
#                             (결과 경로·스냅숏 파일 이름에 nonce 가 들어 있다). lanes 표시 꼴 `"nonce":"<n>"` 은 언급으로 세지 않는다.
#                             비정본 run-tests 호출에 이어 붙인 명령(`run-tests.sh wait <n>; rm …/<n>/result.json`)도 여기다
#   tests-evidence-elsewhere  완료 줄이 후보 밖(다른 세션·워크플로 전사)에만 있다, 또는 대체 탐색에서 후보 파일이 여럿이다
#   suite-not-run             분류의 회귀 명령(이름·marker)이 result.suites 에 없다
#   concealed-promotion       result.status 가 PASS 가 아닌데 lanes 는 통과 상태이고 waived 가 없다
#   tests-reuse-invalid       재사용 표시(via run-tests-reuse)를 달았는데 reuse_check 를 기록 단계에서 다시 돌린 결과가 재사용 불가다,
#                             또는 그 결과의 nonce·resultSha256 이 표시와 다르다 — detail 은 reuse_check 의 reason(아래 REUSE_REASONS)
#
#   tests-evidence.py reuse-check <repo>    (preflight-run.sh prepare 가 부른다)
#       stdin = 이번 분류 JSON(classify.sh 출력) → stdout JSON {"used":true, "nonce", "resultSha256", "resultDir", "receipt":{…}}
#       또는 {"used":false, "reason":<REUSE_REASONS 의 하나>, "detail":<사람용>}. exit 0 · 입력 오류 2.
#       PR 게이트가 커밋 게이트의 결정론 실행 결과를 다시 쓸 수 있는가(DECISIONS.md 2026-12-03 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」).
#       기록 단계(verify, 표시 via run-tests-reuse)가 **같은 함수**를 다시 돌린다 — args·lanes 의 주장을 믿지 않는다.
#   tests-evidence.py engine-code
#       stdout JSON {"version","codeSha256"} — 결과를 만드는 엔진 코드의 내용 해시(ENGINE_CODE_FILES). run-tests.py 가 result.json engine 에 싣는다.
#
#   tests-evidence.py review-reuse-check <repo>   (preflight-run.sh prepare 가 부른다)
#       stdin = 이번 분류 JSON → stdout JSON {"used":true, "nonce":<커밋 게이트 분류 runNonce>, "receipt":{…}} 또는
#       {"used":false, "reason":<REVIEW_REUSE_REASONS 의 하나>, "detail"}. PR 게이트가 커밋 게이트의 code-reviewer PASS 를 다시 쓸 수 있는가
#       (DECISIONS.md 2026-12-03 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」). 기록 단계(review-verify)가 **같은 함수**를 다시 돌린다.
#   tests-evidence.py review-verify <repo>        (receipt.sh record 가 code-reviewer 표시 via review-reuse 에 부른다)
#       stdin {"classify", "lane":<lanes 의 code-reviewer 항목>, "agentRan":<전사에 리뷰어 실행이 있나>} → {"ok":true,"evidence"} 또는
#       {"ok":false,"reason":"review-reuse-invalid","detail":<review_reuse_check 의 reason · lane-status · agent-ran · nonce-differs>,…}
#   tests-evidence.py review-mark <repo>          (receipt.sh record pr 가 리뷰 재사용 증거를 받은 기록의 영수증을 쓴 뒤 부른다)
#       stdin {"runNonce":<이번 PR 분류 runNonce>} → 라운드 원장(gitdir = --absolute-git-dir)에 {ts, runNonce, reused: true} 한 줄.
#       stdout {"ok":true} · exit 0. runNonce 가 없거나 원장을 못 쓰면 exit 1(stderr 한 줄) — 부르는 쪽은 기록을 실패로 만들지 않는다.
#   tests-evidence.py review-stamp <repo>         (receipt.sh record commit 이 전사로 검증한 code-reviewer PASS 에 부른다)
#       stdin {"classify", "output":<채택된 구조화 출력>} → {"nonce","findings","blocking","key"|"unavailable"} — 영수증 procedure.reviewReuse
import calendar
import glob
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import time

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


def _split_unquoted(s, seps):
    """따옴표·백슬래시 밖의 seps 글자에서 나눈다. 셸 문법을 다 읽지 않는다 — 더 잘게 나뉘어도 판정은 거부 쪽으로만 기운다."""
    out, cur, q, i = [], [], None, 0
    while i < len(s):
        ch = s[i]
        if q:
            cur.append(ch)
            if ch == '\\' and q == '"' and i + 1 < len(s):
                cur.append(s[i + 1]); i += 2; continue
            if ch == q:
                q = None
        elif ch in '\'"':
            q = ch; cur.append(ch)
        elif ch == '\\' and i + 1 < len(s):
            cur.append(s[i:i + 2]); i += 2; continue
        elif ch in seps:
            out.append(''.join(cur)); cur = []
        else:
            cur.append(ch)
        i += 1
    out.append(''.join(cur))
    return out


# 비정본 run-tests 호출과 같은 Bash 명령이 그 호출 밖에서 nonce 를 언급하는가 — 제어 연산자(; & | 줄바꿈)로 나눈 조각 중
#  run-tests 호출이 아닌 조각, 그리고 호출 조각의 첫 리디렉션(< >) 뒤가 "밖" 이다. 호출 자신의 인자(nonce·--snapshots 경로)는 밖이 아니다.
def _touches_outside_rt(cmd, nonce):
    word = re.compile(r'(?<![A-Za-z0-9])' + re.escape(nonce) + r'(?![A-Za-z0-9])')
    for seg in _split_unquoted(cmd, ';&|\n'):
        rest = '<>'.join(_split_unquoted(seg, '<>')[1:]) if RT_CALL.search(seg) else seg
        if word.search(rest):
            return True
    return False


# 정본 after-tests 뒤에 출력 후처리(파이프·리다이렉트·다음 명령)만 붙인 호출 — after-tests 는 결과 디렉터리를 읽기만 하므로 stdout 을
#  넘기거나 파일로 써도 결과가 바뀌지 않는다. 꼬리가 nonce 나 결과 디렉터리 이름을 언급하면 받지 않는다(2026-12-04~07 PASS 기록 거부 3건).
AFTER_TAIL_OPS = ('||', '|', '&&', ';', '\n', '>>', '>', '2>&1', '2>', '1>')


def _after_with_output_suffix(cmd, after_cmd, nonce):
    if not (isinstance(cmd, str) and after_cmd and cmd.startswith(after_cmd)):
        return False
    tail = cmd[len(after_cmd):]
    if not tail or tail[0] not in ' \t\n|;&>':
        return False                      # 공백 없이 글자가 이어지면 nonce 인자가 바뀐 것이다
    if not tail.lstrip(' \t').startswith(AFTER_TAIL_OPS):
        return False                      # 단독 `&`(백그라운드)·`<` 등은 받지 않는다
    word = re.compile(r'(?<![A-Za-z0-9])' + re.escape(nonce) + r'(?![A-Za-z0-9])')
    return not word.search(tail) and 'claude-preflight.tests' not in tail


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
                        elif cmd is not None and after_cmd and (cmd == after_cmd or _after_with_output_suffix(cmd, after_cmd, nonce)):
                            # 정본 after-tests — <resultDir>/ 의 result.json·로그는 읽기만 한다(기록이 대조하는 sha 를 바꾸지 않는다).
                            #  쓰는 것은 결과 디렉터리 밖이다: FAIL·PLAN-NOT-RUN 이면 <resultDir>.prior.json 과 그 nonce 의 스냅숏 정리
                            #  (snapshot.sh reap), PASS 면 clsDir 의 claude-preflight.tests.wf.js(데이터 스크립트). 엔진이 내는 명령이라 손댄 것으로 세지 않는다
                            pass
                        elif isinstance(cmd, str) and RT_CALL.search(cmd) and _mentions(inp, nonce):
                            noncanon.append({'file': f, 'ts': o.get('timestamp'), 'cmd': cmd[:300]})
                            if _touches_outside_rt(cmd, nonce):
                                # 비정본 호출에 이어 결과 자리를 손댔다 — 진단은 tampered 가 앞선다(헤더 tests-no-evidence 설명)
                                tampered.append({'file': f, 'tool': nm, 'ts': o.get('timestamp')})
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


# ── 계획 테스트 사전 점검 — 계획의 `how: test` 항목이 지목한 테스트(`test`)를 result.json 의 inventory 와 대조한다 ─────────────
# CONTRACT: plan-test-match-is-one-function
# after-tests(워크플로를 띄울지)와 receipt.sh record(머지 보고의 닫힘 수)가 **이 함수 하나로** 판정한다 — 두 자리가 각자 대조하면
#  "게이트는 닫혔다고 했는데 보고는 열렸다" 가 된다. 근거는 DECISIONS.md 2026-12-01 「계획 닫힘 사전 점검」.
#
# 적용: 분류가 requirements-tracer 를 골랐고(PR·all 게이트 + 계획 FOUND) laneMeta.test-runner.planTest 에 항목이 있을 때만.
#  커밋 게이트·계획 없음·DANGLING·UNREADABLE 은 tracer 가 선택되지 않으므로 점검하지 않는다.
# 대조 규칙(값 `<파일>::<이름>` 하나마다):
#  - 파일은 inventory 의 file 과 글자 그대로 같아야 한다(레포 상대경로). 이름은 공백 연속을 한 칸으로 접은 뒤
#    ① inventory name 과 같거나, ② 같은 것이 없으면 name 이 `<이름>: ` 로 시작하는 항목들(meta-test 의 `TW4: …` 줄)이 대응이다.
#    describe 경로는 생략하지 않는다 — 제목만으로 고르면 다른 describe 의 같은 제목이 대신 닫는다.
#  - inventory name 형식: jest --json 은 fullName(ancestorTitles 와 title 을 **공백 한 칸**으로 이은 것, 없으면 ' > ' 로 이음) ·
#    node TAP 은 `suite > sub > test` · meta-test 회귀 명령은 ✅/❌ 줄의 글자(file 은 회귀 명령 스크립트 경로).
#    pytest·unittest·jest 텍스트·그 밖의 회귀 명령은 이름 목록을 내지 않는다(result.inventoryGaps).
#    TAP 항목에 location 이 없으면 file 이 빈 문자열이라 파일로 대조할 수 없다 — 그 실행도 inventoryGaps(`…:no-location`)에 남는다.
# 항목 판정(값 여럿이면 가장 나쁜 것): not-run > failed > undecided > closed.
#  closed    모든 값에 대응이 있고 전부 통과 — tracer 가 다시 판정하지 않는다
#  failed    대응 중 실패가 있다 — blocking 실패면 이미 tests-failed 다(중복 지적 없음). 기준선 실패면 tracer 가 inventory 로 본다
#  not-run   대응이 없고, 그 파일이 inventory 에 있거나 이번 실행의 목록이 완전하다(inventoryGaps 가 빈 목록) → blocking plan-test-not-run
#  undecided 대응이 없지만 그 파일이 목록에 없고 목록이 불완전하다 — "안 돌았다" 고 단정할 수 없어 tracer 몫으로 둔다
#  mutation  변이 확인 항목 — 변이 하네스(tested[])가 닫는다. unbound — `test` 가 없다(tracer 몫, 이전과 같다)
_TREF = re.compile(r'^([^\s:][^:]*?)::(.*\S.*)$', re.S)


def _norm(x):
    return ' '.join(str(x).split())


def plan_tests(cls, res):
    cls = cls if isinstance(cls, dict) else {}
    res = res if isinstance(res, dict) else {}
    tm = ((cls.get('laneMeta') or {}).get('test-runner') or {})
    pt = tm.get('planTest') or {}
    if 'requirements-tracer' not in (cls.get('selected') or {}):
        return {'applies': False, 'reason': 'requirements-tracer 가 선택되지 않았다(커밋 게이트·계획 없음)'}
    if not pt.get('items'):
        return {'applies': False, 'reason': '계획에 테스트 항목이 없다'}
    inv = [x for x in (res.get('inventory') or []) if isinstance(x, dict)]
    gaps = res.get('inventoryGaps')
    complete = isinstance(gaps, list) and not gaps
    by_file = {}
    for x in inv:
        by_file.setdefault(str(x.get('file') or ''), []).append(x)
    mut = set(((tm.get('mutations') or {}).get('refs')) or [])
    rank = {'not-run': 3, 'failed': 2, 'undecided': 1, 'closed': 0}
    items = []
    for it in pt['items']:
        ref = it.get('ref')
        vs = it.get('test') if isinstance(it.get('test'), list) else []
        row = {'ref': ref, 'id': it.get('id'), 'test': vs}
        if ref in mut:
            row.update(status='mutation', evidence='변이 확인 항목 — 변이 하네스가 닫는다')
        elif not vs:
            row.update(status='unbound', evidence='계획에 test 지목이 없다 — tracer 가 inventory 로 대응시킨다')
        else:
            worst, ev, cand, miss = 'closed', [], [], []
            for v in vs:
                m = _TREF.match(v)
                f, nm = (m.group(1).strip(), _norm(m.group(2))) if m else ('', '')
                es = by_file.get(f, [])
                hit = [e for e in es if _norm(e.get('name')) == nm] or [e for e in es if _norm(e.get('name')).startswith(nm + ': ')]
                if hit:
                    bad = [e for e in hit if not e.get('passed')]
                    st = 'failed' if bad else 'closed'
                    ev.append(f"{v} → " + '; '.join(f"{'통과' if e.get('passed') else '실패'} {e.get('name')}" for e in hit[:3])
                              + (f' 외 {len(hit) - 3}건' if len(hit) > 3 else ''))
                elif es or complete:
                    st = 'not-run'
                    miss.append(f)
                    ev.append(f"{v} → 이번 실행 목록에 없다" + (f" (그 파일에서 실행된 {len(es)}건)" if es else
                                                          " (그 파일의 테스트가 하나도 실행되지 않았다)"))
                    cand += [str(e.get('name')) for e in es[:5]]
                else:
                    st = 'undecided'
                    ev.append(f"{v} → 목록에 그 파일이 없고 이번 실행의 목록이 불완전하다({', '.join(map(str, gaps or ['inventoryGaps 없음']))})")
                worst = st if rank[st] > rank[worst] else worst
            row.update(status=worst, evidence=' | '.join(ev)[:600])
            if worst == 'not-run':
                row['missingFiles'] = miss
                if cand:
                    row['candidates'] = cand[:5]
        items.append(row)
    pick = lambda st: [r['ref'] for r in items if r['status'] == st]
    return {'applies': True, 'planId': pt.get('planId'), 'inventoryComplete': complete, 'items': items,
            'closed': pick('closed'), 'notRun': pick('not-run'), 'failed': pick('failed'), 'undecided': pick('undecided')}


# ── 커밋 게이트 결과 재사용 ─────────────────────────────────────────────────────────────────────────
# CONTRACT: tests-reuse-is-one-function
# prepare(재사용할지)와 기록(재사용 표시를 받을지)이 **이 함수 하나로** 판정한다. 기록은 args·lanes 의 reusedFrom 을 읽지 않고
#  이 함수를 다시 돌려 같은 R 이 나오는지만 본다 — 표시를 지어 붙여도 조건이 안 맞으면 tests-reuse-invalid 다.
#  근거는 DECISIONS.md 2026-12-03 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」.
# 조건(하나라도 거짓이면 used=false — 판단이 서지 않는 입력도 거짓이다):
#   ① 스위치 PF_TESTS_REUSE 가 '0' 이 아니다 · 이번 분류가 pr 모드이고 test-runner 를 골랐다
#   ② 같은 체크아웃 gitdir 영수증(claude-preflight.json)의 branches[<분류 branch>].commit 이 결정론 실행으로 기록됐다
#      (lanes.test-runner = PASS·via run-tests·waived 아님, procedure.testsEvidence = via run-tests·같은 nonce·status PASS)
#      그 기록의 indexTree·분류 snapshot.tree = 이번 분류의 snapshot.tree(HEAD 트리)
#   ③ 결과 디렉터리가 남아 있고(24시간 정리 전) result.json sha256 = 영수증의 resultSha256
#   ④ result.json — status PASS · runNonce = 영수증 nonce · tree 같음 · findings 0개(blocking·참고·기준선 실패 전부) · mutations 없음 ·
#      돈 검사·회귀 명령 전부 exit 0 · new/preexisting 0개 · inventory 전부 통과. 실패가 0이면 기준선(커밋 게이트 HEAD 쪽·PR 게이트 merge-base)과
#      무관하게 같은 결론이다 — run-tests.py judge_diff 는 대상 실패가 없으면 기준선을 보지 않는다
#   ⑤ result.json engine = 지금 engine_code()(ENGINE_VERSION + 결과를 만드는 코드의 내용 해시)
#   ⑥ 결과 디렉터리의 분류 사본 = 영수증의 classification(sha 는 result.classificationSha256) — 기록된 그 분류의 실행이다
#   ⑦ run-tests.py 가 읽는 입력이 덮인다 — laneMeta.test-runner 의 REUSE_TM_KEYS 같음 · repo·snapshot.token 같음 · 이번 분류에 변이 없음 ·
#      이번 분류 suites(name·marker·cmd) ⊆ result.suites · eslint·관례 검사 대상 파일(REUSE 유효 파일) ⊆ R 의 것
REUSE_TM_KEYS = ('testCommand', 'tscOnly', 'eslintConfig', 'conventionCheck', 'conventionScope')
LINT_EXT = ('.js', '.jsx', '.ts', '.tsx', '.mjs', '.cjs')   # run-tests.py LINT_EXT 와 같은 값
# 결과(result.json)를 만드는 코드와 그 결과를 증거로 받는 코드. 하나라도 바뀌면 같은 트리여도 다시 돈다.
ENGINE_CODE_FILES = ('ENGINE_VERSION', 'run-tests.py', 'run-tests.sh', 'tests-evidence.py')
REUSE_REASONS = ('disabled', 'not-pr', 'not-selected', 'no-receipt', 'receipt-not-run-tests', 'tree-differs', 'reaped',
                 'result-sha-differs', 'result-not-clean', 'engine-differs', 'classification-unbound', 'mutation',
                 'inputs-differ', 'suites-missing')


def engine_code(files=ENGINE_CODE_FILES):
    """files 의 내용 해시 — test-runner 재사용은 ENGINE_CODE_FILES, 리뷰 재사용은 REVIEW_ENGINE_FILES 를 넘긴다(계산은 하나)."""
    d = engine_dir()
    h = hashlib.sha256()
    try:
        for n in files:
            b = open(os.path.join(d, n), 'rb').read()
            h.update(n.encode() + b'\0' + hashlib.sha256(b).hexdigest().encode() + b'\n')
        ver = open(os.path.join(d, 'ENGINE_VERSION'), encoding='utf-8').readline().strip()
    except OSError:
        return None
    return {'version': ver, 'codeSha256': h.hexdigest()}


def _tests_files(cls):
    """run-tests.py 가 분류의 selected.test-runner 를 쓰는 자리(eslint 대상·관례 검사 대상)만 남긴다."""
    tm = ((cls.get('laneMeta') or {}).get('test-runner') or {})
    fs = [f for f in ((cls.get('selected') or {}).get('test-runner') or []) if isinstance(f, str)]
    out = set()
    if tm.get('eslintConfig'):
        out |= {f for f in fs if f.endswith(LINT_EXT)}
    if tm.get('conventionCheck') and not tm.get('conventionScope'):
        out |= set(fs)
    return out


def _wants_mutation(cls):
    tm = ((cls.get('laneMeta') or {}).get('test-runner') or {})
    return bool((cls.get('snapshot') or {}).get('mutation') or tm.get('mutations')
                or any(isinstance(s, dict) and s.get('name') == 'mutation' for s in tm.get('suites') or []))


def _result_unclean(res):
    """실패가 하나라도 있으면 그 첫 사유, 깨끗하면 None."""
    if res.get('status') != 'PASS':
        return f"status {res.get('status')}"
    if res.get('findings'):
        return f"findings {len(res['findings'])}개"
    if res.get('mutations') is not None:
        return 'mutations 있음'
    for k, ck in sorted((res.get('checks') or {}).items()):
        if not isinstance(ck, dict) or not ck.get('ran'):
            continue
        if ck.get('exit') != 0 or ck.get('new') or ck.get('preexisting') or ck.get('reason'):
            return f"검사 {k}: exit {ck.get('exit')} · new {len(ck.get('new') or [])} · preexisting {len(ck.get('preexisting') or [])}"
        if ck.get('baselineExit') not in (None, 0):
            return f"검사 {k}: 기준선 exit {ck.get('baselineExit')}"
    for s in res.get('suites') or []:
        if not isinstance(s, dict) or s.get('exit') != 0 or s.get('reason') or ((s.get('counts') or {}).get('fail') or 0):
            return f"회귀 명령 {s.get('name') if isinstance(s, dict) else s}: exit {s.get('exit') if isinstance(s, dict) else None}"
        b = s.get('baseline') or {}
        if b and (b.get('exit') not in (None, 0) or ((b.get('counts') or {}).get('fail') or 0)):
            return f"회귀 명령 {s.get('name')}: 기준선 exit {b.get('exit')}"
    bad = [x for x in res.get('inventory') or [] if not (isinstance(x, dict) and x.get('passed'))]
    if bad:
        return f"inventory 실패 {len(bad)}건"
    return None


# 재사용 판정의 공통부 — test-runner(reuse_check)와 code-reviewer(review_reuse_check)가 같이 쓴다. 판정 함수는 lane 마다 하나고,
#  앞머리(스위치·모드·lane 선택)와 커밋 게이트 기록 찾기는 여기 하나다.
def _reuse_gate(cls, env, lane, switch):
    """스위치·모드·lane 선택 — 재사용할 수 없으면 (reason, detail), 아니면 None."""
    if (env.get(switch) or '').strip() == '0':
        return 'disabled', f'{switch}=0 — 재사용을 껐다'
    if cls.get('mode') != 'pr':
        return 'not-pr', f"분류 모드 {cls.get('mode')} — PR 게이트만 재사용한다"
    if lane not in (cls.get('selected') or {}):
        return 'not-selected', f'{lane} 를 고르지 않은 분류다'
    return None


def _commit_entry(repo, cls):
    """같은 체크아웃 gitdir 영수증(claude-preflight.json)의 branches[<분류 branch>].commit. 없거나 못 읽으면 None."""
    gd = _git(repo, 'rev-parse', '--absolute-git-dir')
    try:
        data = json.load(open(os.path.join(gd, 'claude-preflight.json'), encoding='utf-8')) if gd else None
    except Exception:
        data = None
    e = (((data or {}).get('branches') or {}).get(cls.get('branch')) or {}).get('commit') if isinstance(data, dict) else None
    return e if isinstance(e, dict) else None


def reuse_check(repo, cls, env=None):
    env = os.environ if env is None else env
    cls = cls if isinstance(cls, dict) else {}

    def no(reason, detail):
        return {'used': False, 'reason': reason, 'detail': detail}

    g = _reuse_gate(cls, env, 'test-runner', 'PF_TESTS_REUSE')
    if g:
        return no(*g)
    tree = (cls.get('snapshot') or {}).get('tree')
    e = _commit_entry(repo, cls)
    if e is None:
        return no('no-receipt', f"이 체크아웃에 브랜치 {cls.get('branch')} 의 커밋 게이트 기록이 없다")
    lane = (e.get('lanes') or {}).get('test-runner')
    te = (e.get('procedure') or {}).get('testsEvidence') or {}
    ecls = e.get('classification') if isinstance(e.get('classification'), dict) else {}
    nonce = str((lane or {}).get('nonce') or '') if isinstance(lane, dict) else ''
    rsha = te.get('resultSha256')
    if not (isinstance(lane, dict) and lane.get('via') == 'run-tests' and lane.get('status') == 'PASS' and not lane.get('waived')
            and NONCE_RE.match(nonce) and te.get('via') == 'run-tests' and te.get('nonce') == nonce and te.get('status') == 'PASS'
            and isinstance(rsha, str) and re.fullmatch(r'[0-9a-f]{64}', rsha) and ecls.get('runNonce') == nonce):
        return no('receipt-not-run-tests', '커밋 게이트 기록의 test-runner 가 결정론 실행 PASS(via run-tests·nonce·resultSha256)로 남지 않았다')
    if not tree or e.get('indexTree') != tree or (ecls.get('snapshot') or {}).get('tree') != tree:
        return no('tree-differs', f"커밋 게이트 기록의 트리 {str(e.get('indexTree'))[:12]} 가 이번 분류의 트리 {str(tree)[:12]} 와 다르다")
    cm = cmds(repo, nonce)
    if not cm or not os.path.isdir(cm['resultDir']):
        return no('reaped', f"결과 디렉터리가 없다(24시간 정리 등): nonce {nonce}")
    try:
        raw = open(os.path.join(cm['resultDir'], 'result.json'), 'rb').read()
        res = json.loads(raw)
        if not isinstance(res, dict):
            raise ValueError
    except Exception:
        return no('reaped', f"result.json 이 없거나 읽히지 않는다: nonce {nonce}")
    sha = hashlib.sha256(raw).hexdigest()
    if sha != rsha:
        return no('result-sha-differs', f"result.json sha256 {sha[:12]} 이 커밋 게이트 기록의 {rsha[:12]} 와 다르다 — 기록 뒤 바뀌었다")
    if res.get('runNonce') != nonce or res.get('tree') != tree:
        return no('result-not-clean', f"result.json 의 runNonce·tree 가 기록과 다르다 ({res.get('runNonce')} · {str(res.get('tree'))[:12]})")
    why = _result_unclean(res)
    if why:
        return no('result-not-clean', f"커밋 게이트 실행에 실패·변이가 있다 — {why}")
    cur = engine_code()
    if not cur or res.get('engine') != cur:
        return no('engine-differs', f"결과를 만든 엔진 {res.get('engine')} 이 지금 엔진 {cur} 과 다르다")
    try:
        craw = open(os.path.join(cm['resultDir'], 'classification.json'), 'rb').read()
        rcls = json.loads(craw)
    except Exception:
        craw, rcls = None, None
    if craw is None or hashlib.sha256(craw).hexdigest() != res.get('classificationSha256') or rcls != ecls:
        return no('classification-unbound', '결과 디렉터리의 분류 사본이 커밋 게이트 기록의 분류와 다르다')
    if _wants_mutation(cls) or _wants_mutation(rcls):
        return no('mutation', '변이 확인이 걸린 분류다 — 변이 결과는 재사용하지 않는다')
    tm, rtm = ((cls.get('laneMeta') or {}).get('test-runner') or {}), ((rcls.get('laneMeta') or {}).get('test-runner') or {})
    diff = [k for k in REUSE_TM_KEYS if tm.get(k) != rtm.get(k)]
    if cls.get('repo') != rcls.get('repo'):
        diff.append('repo')
    if (cls.get('snapshot') or {}).get('token') != (rcls.get('snapshot') or {}).get('token'):
        diff.append('snapshot.token')
    extra = sorted(_tests_files(cls) - _tests_files(rcls))
    if extra:
        diff.append('files:' + ','.join(extra[:5]))
    if diff:
        return no('inputs-differ', f"run-tests 입력이 커밋 게이트 실행과 다르다: {', '.join(diff)}")
    have = {(s.get('name'), s.get('marker'), s.get('cmd')) for s in res.get('suites') or [] if isinstance(s, dict)}
    miss = [s.get('name') for s in tm.get('suites') or [] if isinstance(s, dict) and (s.get('name'), s.get('marker'), s.get('cmd')) not in have]
    if miss:
        return no('suites-missing', f"이번 분류의 회귀 명령이 커밋 게이트 실행에 없다: {', '.join(map(str, miss))}")
    return {'used': True, 'nonce': nonce, 'resultSha256': sha, 'resultDir': cm['resultDir'],
            'receipt': {'kind': 'commit', 'branch': cls.get('branch'), 'ts': e.get('ts'), 'indexTree': e.get('indexTree'),
                        'classificationId': ecls.get('classificationId')},
            'startedAt': res.get('startedAt'), 'finishedAt': res.get('finishedAt')}


def verify_reuse(repo, cls, lane, rts):
    """재사용 표시(via run-tests-reuse)의 기록 검증 — reuse_check 를 다시 돌린다. 표시는 R 의 nonce 만 지목한다."""
    nonce = str(lane.get('nonce') or '')

    def no(detail, lines, **log):
        return {'ok': False, 'reason': 'tests-reuse-invalid', 'detail': detail, 'lines': lines,
                'log': {'detail': detail, 'nonce': nonce or None, **log}}

    if lane.get('status') != 'PASS' or lane.get('waived'):
        return no('lane-status', [f"재사용 표시는 PASS 로만 받는다 (status {lane.get('status')}{' · waived' if lane.get('waived') else ''})"])
    rc = reuse_check(repo, cls)
    if not rc.get('used'):
        return no(rc.get('reason'), [f"재사용 조건을 기록 단계에서 다시 계산했더니 맞지 않는다 ({rc.get('reason')}): {rc.get('detail')}",
                                     "  PR 게이트를 prepare 부터 다시 돌려라(재사용이 안 되면 run-tests 를 낸다)"])
    if rc['nonce'] != nonce:
        return no('nonce-differs', [f"표시의 nonce {nonce} 가 재사용할 수 있는 커밋 게이트 실행 {rc['nonce']} 과 다르다"])
    res = json.load(open(os.path.join(rc['resultDir'], 'result.json'), encoding='utf-8'))
    ev = {'via': 'run-tests-reuse', 'nonce': nonce, 'resultSha256': rc['resultSha256'], 'status': 'PASS',
          'reusedFrom': {'nonce': nonce, 'mode': 'commit', 'receipt': rc['receipt']},
          'source': 'receipt', 'files': 0, 'startAt': None, 'doneAt': None, 'calls': 1}
    pt = plan_tests(cls, res)
    if pt.get('applies'):
        ev['planTests'] = {k: pt.get(k) for k in ('planId', 'closed', 'notRun', 'failed', 'undecided')}
    return {'ok': True, 'evidence': ev}


# ── 커밋 게이트 리뷰 결과 재사용 ──────────────────────────────────────────────────────────────────────
# CONTRACT: review-reuse-is-one-function
# prepare(재사용할지)와 기록(재사용 표시 via review-reuse 를 받을지)이 **이 함수 하나로** 판정한다. 기록은 args·lanes 의 표시를 믿지 않고
#  이 함수를 다시 돌려 같은 커밋 게이트 기록이 나오는지만 본다. 근거는 DECISIONS.md 2026-12-03 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」.
# 조건(하나라도 거짓이면 used=false — 리뷰어를 지금처럼 부른다):
#   ① PF_REVIEW_REUSE 가 '0' 이 아니다 · pr 모드 · code-reviewer 선택                          (disabled · not-pr · not-selected)
#   ② 결속된 계획에 how: review 항목이 없다 — tracer 가 리뷰 보고(reviewed[])를 받는다              (plan-review)
#   ③ PR 범위의 기준(laneMeta.code-reviewer.diffRange = merge-base)이 해석됐다                    (no-base)
#   ④ 같은 체크아웃 gitdir 영수증 branches[<branch>].commit 이 있다                              (no-receipt)
#   ⑤ 그 기록의 code-reviewer 가 waived 아닌 PASS 다                                             (waived · receipt-not-pass)
#   ⑥ 그 PASS 가 전사 검증을 거쳤다 — fast-path 아님 · evidenceSource 있음 · evidence.code-reviewer 의 calls>0·reported PASS ·
#      기록 단계가 남긴 리뷰 키(procedure.reviewReuse, review_stamp)가 그 분류의 runNonce 로 있다    (receipt-unverified)
#   ⑦ 그 리뷰에 blocking 지적이 0, 참고 지적도 0 — 영수증은 참고 내용을 남기지 않으므로 참고가 있던 PASS 는 쓰지 않는다(blocking · has-notes)
#   ⑧ 리뷰 키가 같다 — d(classify.sh _lane_inputs 의 code-reviewer d: 기준+대상 blob · ENGINE_VERSION · lane 정의 파일)  (no-lane-inputs · inputs-differ)
#      · 리뷰 엔진 코드(REVIEW_ENGINE_FILES 내용 해시)                                            (engine-differs)
#      · 리뷰 지시 입력(review_inputs: repo · laneMeta.code-reviewer(REVIEW_META_SKIP 밖 전부) · 관례 문서 내용 해시) (review-inputs-differ)
#   ⑨ 커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드가 없다 — gitdir 라운드 원장(REVIEW_ROUNDS_FILE)에서 커밋 게이트 분류 runNonce 줄
#      **뒤**의 같은 branch · mode pr · 이번 분류가 아닌 · reused 표시 없는 라운드가 0개                (later-review-round)
#      원장을 못 읽거나 커밋 게이트 분류 줄이 없으면 재사용하지 않는다                                  (no-round-ledger)
#      commit·all 라운드는 세지 않는다 — 스테이징 diff(HEAD→인덱스)를 본 라운드이고, 그 라운드가 새 커밋 기록을 남기면 커밋 게이트 기록 자체가 바뀐다.
REVIEW_LANE = 'code-reviewer'
# 리뷰 프롬프트를 만드는 코드(preflight.js)와 리뷰 결과를 증거로 받는 코드(receipt.sh·이 파일). 하나라도 바뀌면 같은 d 여도 다시 리뷰한다.
REVIEW_ENGINE_FILES = ('ENGINE_VERSION', 'preflight.js', 'receipt.sh', 'tests-evidence.py')
# 리뷰 지시 입력에서 빼는 laneMeta 키 — 모드가 정하는 범위 표시(diffRange·reason: 커밋 게이트는 키가 없고 PR 은 merge-base 다. 범위 자체는 d 가
#  기준 blob 으로 덮는다)와 선택 경위(forcedBy: 프롬프트에 "강제 실행됐다" 한 줄만 싣고 무엇을 보라는 지시가 아니다).
REVIEW_META_SKIP = ('diffRange', 'reason', 'forcedBy')
# 경로만 실리고 리뷰어가 내용을 읽는 laneMeta 키 — 경로가 같아도 내용이 바뀌면 다른 지시다
REVIEW_DOC_KEYS = ('conventionDoc', 'repoNote')
LANE_INPUTS_FILE = 'claude-preflight.lane-inputs.json'   # classify.sh 가 그 분류의 laneInputs 를 runNonce 와 함께 쓰는 자리(gitdir)
REVIEW_REUSE_REASONS = ('disabled', 'not-pr', 'not-selected', 'plan-review', 'no-base', 'no-receipt', 'waived', 'receipt-not-pass',
                        'receipt-unverified', 'blocking', 'has-notes', 'no-lane-inputs', 'inputs-differ', 'engine-differs',
                        'review-inputs-differ', 'later-review-round', 'no-round-ledger')
# review_reuse_check 밖에서 prepare(preflight-run.sh review_gate)가 더하는 사유 — 직전 라운드 code-reviewer 지적, 검사기 실패
REVIEW_GATE_REASONS = ('prior-findings', 'checker-failed')

# 라운드 원장(gitdir) — classify.sh 가 code-reviewer 를 고른 분류마다 {ts, runNonce, classificationId, mode, branch} 를, 기록 단계(receipt.sh
#  record pr)가 검증된 재사용 기록(via review-reuse · verify_review_reuse ok · 영수증 쓰기 성공) 뒤에 {ts, runNonce, reused: true} 를 append 한다
#  (review-mark). prepare 는 표시를 쓰지 않는다 — prepare 의 used 는 의도일 뿐이고 워크플로가 args.reviewReuse 를 버리면 리뷰어가 돈다.
#  읽는 곳은 review_reuse_check ⑨ 하나다. 순서는 줄 순서다(ts 는 초 단위).
#  근거는 DECISIONS.md 2026-12-03 「기록 단계의 직전 라운드 출처」.
REVIEW_ROUNDS_FILE = 'claude-preflight.review-rounds.jsonl'
REVIEW_ROUNDS_MAX, REVIEW_ROUNDS_KEEP = 1000, 500   # 1000 줄을 넘으면 같은 잠금 안에서 마지막 500 줄만 남긴다


def review_rounds_append(gitdir, rec):
    """원장에 한 줄 append. 잠금은 옆 파일(.lock)에 건다 — 줄이기가 원장을 os.replace 로 바꾸므로 원장 자체에 걸면 잠금이 옛 inode 에 남는다.
    append 실패는 예외로 올린다 — 쓰는 쪽(classify.sh 는 분류 실패 · review-mark 는 exit 1 → 기록 단계가 표시 없이 넘어간다)이 각자 닫힌 쪽으로 처리한다. append 가 끝난 뒤(flush 뒤)의 fsync·줄이기 실패는 올리지 않는다
    (stderr 한 줄) — 줄은 이미 남았는데 예외를 올리면 쓰는 쪽이 '못 썼다' 로 기록·보고해 원장과 기록 로그가 갈린다."""
    import fcntl
    p = os.path.join(gitdir, REVIEW_ROUNDS_FILE)
    line = (json.dumps(rec, ensure_ascii=False) + '\n').encode('utf-8', 'surrogateescape')
    with open(p + '.lock', 'a') as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        with open(p, 'ab') as f:
            f.write(line)
            f.flush()
            # flush 가 끝나면 줄은 파일에 있다 — 그 뒤 fsync 실패는 줄이기 실패와 같이 올리지 않는다(아래와 같은 이유)
            try:
                os.fsync(f.fileno())
            except OSError as e:
                print(f'라운드 원장 fsync 실패(줄은 남았다): {type(e).__name__}: {e}', file=sys.stderr)
        tmp = f'{p}.tmp.{os.getpid()}'
        try:
            with open(p, 'rb') as f:
                rows = f.read().splitlines(keepends=True)
            if len(rows) > REVIEW_ROUNDS_MAX:
                with open(tmp, 'wb') as f:
                    f.write(b''.join(rows[-REVIEW_ROUNDS_KEEP:]))
                    f.flush()
                    os.fsync(f.fileno())
                os.replace(tmp, p)
        except Exception as e:
            print(f'라운드 원장 줄이기 실패(줄은 남았다): {type(e).__name__}: {e}', file=sys.stderr)
            try:
                os.unlink(tmp)
            except OSError:
                pass


def review_rounds(repo):
    """원장의 줄(dict) 목록. 파일이 없거나 한 줄이라도 못 읽으면 None — ⑨ 는 닫힌 쪽(no-round-ledger)으로 판정한다."""
    gd = _git(repo, 'rev-parse', '--absolute-git-dir')
    if not gd:
        return None
    try:
        with open(os.path.join(gd, REVIEW_ROUNDS_FILE), encoding='utf-8', errors='surrogateescape') as f:
            rows = [json.loads(l) for l in f if l.strip()]
    except (OSError, ValueError):
        return None
    return rows if all(isinstance(r, dict) for r in rows) else None


def later_review_rounds(rows, commit_nonce, cls):
    """커밋 게이트 분류 줄 뒤의 '리뷰어가 돌았을 수 있는 PR 라운드' runNonce 목록(줄 순서). 커밋 게이트 분류 줄이 없으면 None."""
    at = [i for i, r in enumerate(rows) if r.get('runNonce') == commit_nonce and 'mode' in r]
    if not at:
        return None
    reused = {r.get('runNonce') for r in rows if r.get('reused') is True}
    out = []
    for r in rows[at[-1] + 1:]:
        n = r.get('runNonce')
        if ('mode' in r and r.get('mode') == 'pr' and r.get('branch') == cls.get('branch') and n != cls.get('runNonce')
                and n not in reused and n not in out):
            out.append(n)
    return out


def lane_inputs(repo, cls, lane):
    """classify.sh _lane_inputs 가 이 분류에 낸 lane 의 {basis,t,d}. 사이드카가 이 분류(runNonce·classificationId)의 것이 아니면 None.
    다시 계산하지 않는다 — 키의 정의는 classify.sh 한 곳이다(CONTRACT: lane-inputs-log-only)."""
    gd = _git(repo, 'rev-parse', '--absolute-git-dir')
    try:
        d = json.load(open(os.path.join(gd, LANE_INPUTS_FILE), encoding='utf-8')) if gd else None
    except Exception:
        d = None
    if not (isinstance(d, dict) and cls.get('runNonce') and d.get('runNonce') == cls.get('runNonce')
            and d.get('classificationId') == cls.get('classificationId')):
        return None
    li = (d.get('laneInputs') or {}).get(lane) if isinstance(d.get('laneInputs'), dict) else None
    return li if isinstance(li, dict) and not li.get('error') and isinstance(li.get('d'), str) else None


def _file_sha(p):
    try:
        return hashlib.sha256(open(p, 'rb').read()).hexdigest()
    except OSError:
        return None


def review_inputs(cls):
    """리뷰 프롬프트에 들어가는 분류 입력 중 d 밖의 것. preflight.js 의 code-reviewer 프롬프트는 분류에서 selected(→ d)·laneMeta(→ 여기)·
    snapshot·head/base(범위 — d)·repo 를 읽는다. PR 본문은 code-reviewer 프롬프트에 planReview 항목이 있을 때만 들어간다(→ ② 가 막는다)."""
    m = ((cls.get('laneMeta') or {}).get(REVIEW_LANE) or {})
    m = m if isinstance(m, dict) else {}
    return {'repo': cls.get('repo'),
            'laneMeta': {k: v for k, v in m.items() if k not in REVIEW_META_SKIP},
            'docs': {k: _file_sha(m[k]) for k in REVIEW_DOC_KEYS if isinstance(m.get(k), str) and m.get(k)}}


def review_key(repo, cls):
    """(키, None) 또는 (None, 사유). 키 = {d, engine, inputs}. 커밋 게이트 기록(review_stamp)과 PR 게이트 판정이 같은 함수로 만든다."""
    li = lane_inputs(repo, cls, REVIEW_LANE)
    if li is None:
        return None, f'이 분류(runNonce {cls.get("runNonce")})의 laneInputs.{REVIEW_LANE} 가 없다 ({LANE_INPUTS_FILE})'
    eng = engine_code(REVIEW_ENGINE_FILES)
    if not eng:
        return None, '리뷰 엔진 코드를 읽지 못했다'
    return {'d': li['d'], 'engine': eng, 'inputs': review_inputs(cls)}, None


def review_stamp(repo, cls, output):
    """커밋 게이트 기록(receipt.sh record commit)이 code-reviewer PASS 에 남기는 리뷰 키와 지적 수. output 은 전사에서 채택된 구조화 출력이다.
    키를 만들지 못하면 unavailable 에 사유를 남긴다 — PR 게이트는 그 기록을 재사용하지 않는다(receipt-unverified)."""
    fs = [f for f in ((output or {}).get('findings') or []) if isinstance(f, dict)] if isinstance(output, dict) else []
    st = {'nonce': cls.get('runNonce'), 'findings': len(fs), 'blocking': sum(1 for f in fs if f.get('blocking'))}
    k, why = review_key(repo, cls)
    if k is None:
        st['unavailable'] = why
    else:
        st['key'] = k
    return st


def _plan_review(cls):
    """결속된 계획에 how: review 항목이 있는가 — review_reuse_check ② 와 review_outlook 이 같이 쓴다."""
    lm = cls.get('laneMeta') or {}
    return bool(((lm.get(REVIEW_LANE) or {}).get('planReview') or {}).get('items')
                or ((lm.get('requirements-tracer') or {}).get('planReview') or {}).get('items'))


def review_outlook(repo, cls):
    """commit 모드에서 --review 로 고른 code-reviewer 가 PR 게이트에 재사용될 수 있는가 — 안내만 한다(선택·판정·기록에 쓰지 않는다).
    None = 해당 없음(commit 아님 · 리뷰어 미선택 · 강제 선택 · --review 아님). 그 밖은 {reusable: true|false|null, reason, detail}.
    false: 계획에 how: review 항목(plan-review) · base..HEAD 의 앞선 커밋이 code 파일을 바꿨다(branch-has-earlier-commits, 분류의 reviewBase.earlierCode) — PR 범위 d 가 달라진다."""
    cls = cls if isinstance(cls, dict) else {}
    files = (cls.get('selected') or {}).get(REVIEW_LANE)
    meta = (cls.get('laneMeta') or {}).get(REVIEW_LANE) or {}
    if cls.get('mode') != 'commit' or not isinstance(files, list) or not files or meta.get('forcedBy'):
        return None

    def out(reusable, reason, detail):
        return {'reusable': reusable, 'reason': reason, 'detail': detail}

    if _plan_review(cls):
        return out(False, 'plan-review', '결속된 계획에 how: review 항목이 있다 — PR 게이트가 리뷰어를 다시 부른다')
    rb = cls.get('reviewBase') if isinstance(cls.get('reviewBase'), dict) else {}
    mb = rb.get('mergeBase')
    if not mb:
        return out(None, 'no-base', f"PR 범위의 기준을 해석하지 못했다 (ref {rb.get('ref') or '없음'})")
    early = rb.get('earlierCode')
    if not isinstance(early, list):
        return out(None, 'no-earlier-list', '분류가 앞선 커밋의 code 파일 목록(reviewBase.earlierCode)을 내지 않았다')
    if early:
        return out(False, 'branch-has-earlier-commits',
                   f"{rb.get('ref')} 와 HEAD 사이의 앞선 커밋이 code 파일 {len(early)}개({', '.join(early[:5])})를 바꿨다 — PR 범위 리뷰 대상이 이 커밋과 달라 재사용되지 않는다")
    return out(True, 'single-commit-scope', '앞선 커밋이 code 파일을 바꾸지 않았다 — PR 범위 리뷰 대상이 이 커밋과 같다')


def review_reuse_check(repo, cls, env=None):
    env = os.environ if env is None else env
    cls = cls if isinstance(cls, dict) else {}

    def no(reason, detail):
        return {'used': False, 'reason': reason, 'detail': detail}

    g = _reuse_gate(cls, env, REVIEW_LANE, 'PF_REVIEW_REUSE')
    if g:
        return no(*g)
    lm = cls.get('laneMeta') or {}
    m = lm.get(REVIEW_LANE) or {}
    if _plan_review(cls):
        return no('plan-review', '결속된 계획에 how: review 항목이 있다 — requirements-tracer 가 리뷰 보고(reviewed[])로 닫으므로 리뷰어를 부른다')
    if not m.get('diffRange'):
        return no('no-base', f"PR 범위의 기준을 해석하지 못했다 ({m.get('reason') or 'diffRange 없음'})")
    e = _commit_entry(repo, cls)
    if e is None:
        return no('no-receipt', f"이 체크아웃에 브랜치 {cls.get('branch')} 의 커밋 게이트 기록이 없다")
    lane = (e.get('lanes') or {}).get(REVIEW_LANE)
    st = lane.get('status') if isinstance(lane, dict) else lane
    if isinstance(lane, dict) and lane.get('waived'):
        return no('waived', f"커밋 게이트 기록의 {REVIEW_LANE} 가 사람 승인(waived)으로 통과했다")
    if st != 'PASS':
        return no('receipt-not-pass', f"커밋 게이트 기록의 {REVIEW_LANE} 가 PASS 가 아니다 ({st})")
    pr = e.get('procedure') if isinstance(e.get('procedure'), dict) else {}
    ecls = e.get('classification') if isinstance(e.get('classification'), dict) else {}
    ev = ((pr.get('evidence') or {}).get(REVIEW_LANE) or {}) if isinstance(pr.get('evidence'), dict) else {}
    stamp = pr.get('reviewReuse') if isinstance(pr.get('reviewReuse'), dict) else {}
    nonce = str(ecls.get('runNonce') or '')
    if not (e.get('via') != 'fast-path' and pr.get('evidenceSource') and isinstance(ev, dict) and (ev.get('calls') or 0) > 0
            and ev.get('reported') == 'PASS' and not ev.get('via') and NONCE_RE.match(nonce) and stamp.get('nonce') == nonce
            and REVIEW_LANE in (ecls.get('selected') or {})):
        return no('receipt-unverified', f"커밋 게이트 기록의 {REVIEW_LANE} PASS 가 전사 검증(evidence·리뷰 키)으로 남지 않았다")
    if stamp.get('blocking'):
        return no('blocking', f"커밋 게이트 리뷰에 blocking 지적이 {stamp.get('blocking')}건 있었다")
    if stamp.get('findings'):
        return no('has-notes', f"커밋 게이트 리뷰에 참고 지적이 {stamp.get('findings')}건 있었다 — 영수증은 참고 내용을 남기지 않아 다시 실을 수 없다")
    k = stamp.get('key')
    if not isinstance(k, dict):
        return no('receipt-unverified', f"커밋 게이트 기록에 리뷰 키가 없다 ({stamp.get('unavailable') or '필드 없음'})")
    cur, why = review_key(repo, cls)
    if cur is None:
        return no('no-lane-inputs', why)
    if k.get('d') != cur['d']:
        return no('inputs-differ', f"리뷰 입력 d 가 다르다 (커밋 게이트 {str(k.get('d'))[:12]} · 이번 {cur['d'][:12]}) — PR 범위 diff 가 커밋 게이트가 본 diff 와 다르다")
    if k.get('engine') != cur['engine']:
        return no('engine-differs', f"리뷰 엔진 코드가 다르다 ({k.get('engine')} · 지금 {cur['engine']})")
    if k.get('inputs') != cur['inputs']:
        ki, ci = k.get('inputs') if isinstance(k.get('inputs'), dict) else {}, cur['inputs']
        diff = (['repo'] if ki.get('repo') != ci['repo'] else []) + [
            f'{sec}.{x}' for sec in ('laneMeta', 'docs')
            for x in sorted(set((ki.get(sec) or {})) | set(ci[sec])) if (ki.get(sec) or {}).get(x) != ci[sec].get(x)]
        return no('review-inputs-differ', f"리뷰 지시 입력이 다르다: {', '.join(diff) or '형식'}")
    # ⑨ 마지막 조건 — 앞 사유의 우선순위를 바꾸지 않는다. 기록 단계(verify_review_reuse)도 이 함수를 다시 돌리므로 prepare 를 거치지 않은 기록도 본다.
    rows = review_rounds(repo)
    later = later_review_rounds(rows, nonce, cls) if rows is not None else None
    if later is None:
        return no('no-round-ledger', f"라운드 원장({REVIEW_ROUNDS_FILE})을 못 읽었거나 커밋 게이트 분류(runNonce {nonce}) 줄이 없다 — 리뷰어가 다시 본다")
    if later:
        return no('later-review-round', f"커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드 {len(later)}개 (runNonce {', '.join(later[:5])}) "
                                        "— 그 결과를 커밋 게이트 PASS 로 덮지 않는다")
    return {'used': True, 'nonce': nonce,
            'receipt': {'kind': 'commit', 'branch': cls.get('branch'), 'ts': e.get('ts'), 'indexTree': e.get('indexTree'),
                        'classificationId': ecls.get('classificationId')}}


def verify_review_reuse(repo, cls, lane, agent_ran=False):
    """재사용 표시(via review-reuse)의 기록 검증 — review_reuse_check 를 다시 돌린다. 표시는 커밋 게이트 분류의 runNonce 만 지목한다."""
    nonce = str(lane.get('nonce') or '')

    def no(detail, lines):
        return {'ok': False, 'reason': 'review-reuse-invalid', 'detail': detail, 'lines': lines,
                'log': {'detail': detail, 'nonce': nonce or None}}

    if lane.get('status') != 'PASS' or lane.get('waived'):
        return no('lane-status', [f"리뷰 재사용 표시는 PASS 로만 받는다 (status {lane.get('status')}{' · waived' if lane.get('waived') else ''})"])
    if agent_ran:
        return no('agent-ran', [f"이 워크플로 전사에 {REVIEW_LANE} 에이전트 실행이 있다 — 재사용했다면 리뷰어를 부르지 않는다",
                                "  리뷰어 결과를 재사용 표시로 바꿔 기록하지 마라. 그 결과(receiptLanes 그대로)로 기록해라"])
    rc = review_reuse_check(repo, cls)
    if not rc.get('used'):
        return no(rc.get('reason'), [f"리뷰 재사용 조건을 기록 단계에서 다시 계산했더니 맞지 않는다 ({rc.get('reason')}): {rc.get('detail')}",
                                     "  PR 게이트를 prepare 부터 다시 돌려라(재사용이 안 되면 리뷰어가 돈다)"])
    if rc['nonce'] != nonce:
        return no('nonce-differs', [f"표시의 nonce {nonce} 가 재사용할 수 있는 커밋 게이트 기록 {rc['nonce']} 과 다르다"])
    return {'ok': True, 'evidence': {'via': 'review-reuse', 'nonce': nonce,
                                     'reusedFrom': {'nonce': nonce, 'mode': 'commit', 'receipt': rc['receipt']}}}


def verify(repo, payload):
    cls = payload.get('classify') if isinstance(payload.get('classify'), dict) else {}
    lane = payload.get('lane') if isinstance(payload.get('lane'), dict) else {}
    tdir = payload.get('transcripts') or ''
    rts = float(payload.get('recordTs') or 0)
    expect = payload.get('expect')
    if lane.get('via') == 'run-tests-reuse' and expect != 'FALLBACK':
        return verify_reuse(repo, cls, lane, rts)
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
                      [f"test-runner 를 고른 분류인데 표시(via run-tests)가 없고, 그 실행(nonce {nonce})의 결과는 FALLBACK 이 아니라 {st} 다",
                       "  에이전트 경로 기록은 러너를 정하지 못해 FALLBACK 으로 끝난 실행에만 받는다"], status=st)
    elif st != 'PASS' and _st(lane) in OK_STATUS and not lane.get('waived'):
        return no('concealed-promotion', 'result-status',
                  [f"test-runner: 결과 status={st} 인데 waived 없이 {_st(lane)} 로 기록"], status=st)
    ev = {'via': 'run-tests' if expect != 'FALLBACK' else 'run-tests-fallback', 'nonce': nonce,
          'resultSha256': sha, 'status': st,
          'source': how, 'files': len(files), 'startAt': starts[0]['ts'], 'doneAt': last['ts'],
          'calls': len(starts) + len(waits)}
    # 계획 테스트 사전 점검 — 검증한(sha 대조한) 결과로 다시 계산한다. 머지 보고의 닫힘 수가 이것을 쓴다(after-tests 와 같은 함수).
    if expect != 'FALLBACK':
        pt = plan_tests(cls, res)
        if pt.get('applies'):
            ev['planTests'] = {k: pt.get(k) for k in ('planId', 'closed', 'notRun', 'failed', 'undecided')}
    return {'ok': True, 'evidence': ev}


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
    if len(sys.argv) == 2 and sys.argv[1] == 'plan-tests':
        try:
            payload = json.load(sys.stdin)
        except Exception as e:
            print(f'tests-evidence: 입력 JSON 을 읽지 못했다: {e}', file=sys.stderr)
            return 2
        payload = payload if isinstance(payload, dict) else {}
        print(json.dumps(plan_tests(payload.get('classify'), payload.get('result')), ensure_ascii=False))
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == 'reuse-check':
        try:
            payload = json.load(sys.stdin)
        except Exception as e:
            print(f'tests-evidence: 입력 JSON 을 읽지 못했다: {e}', file=sys.stderr)
            return 2
        print(json.dumps(reuse_check(sys.argv[2], payload if isinstance(payload, dict) else {}), ensure_ascii=False))
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == 'review-mark':
        try:
            payload = json.load(sys.stdin)
        except Exception as e:
            print(f'tests-evidence: 입력 JSON 을 읽지 못했다: {e}', file=sys.stderr)
            return 2
        n = payload.get('runNonce') if isinstance(payload, dict) else None
        gd = _git(sys.argv[2], 'rev-parse', '--absolute-git-dir')
        if not (isinstance(n, str) and n and gd):
            print(f'tests-evidence: 재사용 표시를 쓸 runNonce·gitdir 가 없다 (runNonce={n!r}, gitdir={gd!r})', file=sys.stderr)
            return 1
        try:
            review_rounds_append(gd, {'ts': int(time.time()), 'runNonce': n, 'reused': True})
        except Exception as e:
            print(f'tests-evidence: 라운드 원장에 재사용 표시를 쓰지 못했다: {type(e).__name__}: {e}', file=sys.stderr)
            return 1
        print(json.dumps({'ok': True}))
        return 0
    if len(sys.argv) == 2 and sys.argv[1] == 'engine-code':
        print(json.dumps(engine_code(), ensure_ascii=False))
        return 0
    if len(sys.argv) == 3 and sys.argv[1] in ('review-reuse-check', 'review-verify', 'review-stamp', 'review-outlook'):
        try:
            payload = json.load(sys.stdin)
        except Exception as e:
            print(f'tests-evidence: 입력 JSON 을 읽지 못했다: {e}', file=sys.stderr)
            return 2
        payload = payload if isinstance(payload, dict) else {}
        if sys.argv[1] == 'review-reuse-check':
            out = review_reuse_check(sys.argv[2], payload)
        elif sys.argv[1] == 'review-outlook':
            out = review_outlook(sys.argv[2], payload)
        else:
            cls = payload.get('classify') if isinstance(payload.get('classify'), dict) else {}
            out = (verify_review_reuse(sys.argv[2], cls, payload.get('lane') if isinstance(payload.get('lane'), dict) else {},
                                       bool(payload.get('agentRan')))
                   if sys.argv[1] == 'review-verify' else review_stamp(sys.argv[2], cls, payload.get('output')))
        print(json.dumps(out, ensure_ascii=False))
        return 0
    print('usage: tests-evidence.py cmds <repo> <nonce> | verify <repo> < payload.json | plan-tests < {classify,result}'
          ' | reuse-check <repo> < classify.json | engine-code'
          ' | review-reuse-check <repo> < classify.json | review-outlook <repo> < classify.json | review-verify <repo> < {classify,lane,agentRan} | review-stamp <repo> < {classify,output}'
          ' | review-mark <repo> < {runNonce}',
          file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
