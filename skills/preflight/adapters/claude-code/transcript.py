# preflight 증거 어댑터 — Claude Code 세션 전사.
#
# 엔진 코어(receipt.sh · tests-evidence.py)는 Claude Code 전사를 직접 읽지 않고 이 모듈이 내는 정규화된 기록만 쓴다.
# 이 모듈은 읽어서 정규화만 한다 — 판정(실행 사실·승격·귀속·시각 비교)은 코어에 있다.
#
# 원천 형식은 공개 계약이 아니다. Claude Code 가 로컬에 남기는 세션 전사 jsonl 의 꼴을 관찰해 따른 것이라
#  Claude Code 버전이 바뀌면 깨질 수 있다. 꼴이 바뀌면 이 파일만 고친다. 계약 단언은 meta-test/evidence-adapter.sh 다.
#
# ── 자리 ─────────────────────────────────────────────────────────────
#   전사 루트     <CLAUDE_CONFIG_DIR 또는 ~/.claude>/projects
#   메인 세션     <루트>/<프로젝트>/<세션>.jsonl
#   서브에이전트   <루트>/<프로젝트>/<세션>/subagents/agent-*.jsonl
#   워크플로      <루트>/<프로젝트>/<세션>/subagents/workflows/wf_*/agent-*.jsonl
#
# ── 행 → 이벤트 (events) ──────────────────────────────────────────────
#   전사 한 줄 = JSON 객체 한 행. 객체가 아닌 행·JSON 이 아닌 행은 건너뛴다. 한 행이 이벤트 여럿을 낸다 —
#   meta 하나(있을 때) 다음 message.content[] 블록 순서대로 call·result.
#
#   kind='meta'    version  행.version (비어 있지 않은 문자열일 때, 아니면 None) — Claude Code 버전
#                  model    행.message.model (message.role 이 assistant 이고 비어 있지 않은 문자열일 때, 아니면 None)
#                  둘 다 None 이면 내지 않는다.
#   kind='call'    id       블록.id (그대로 — 없으면 None)
#                  ts       행.timestamp (그대로 — ISO-8601 UTC 문자열)
#                  tool     str(블록.name or '') — MCP 도구는 `mcp__<서버>__<도구>`
#                  input    블록.input (그대로 — 보통 dict)
#                  primary  행.type == 'assistant'. 아니면 요청 사본 행(`api-request-blob` 등)이 같은 블록을 한 번 더 실은 것이다
#                  원천: message.content[] 의 type 'tool_use' 블록
#   kind='result'  id       블록.tool_use_id (그대로) — 짝인 call 의 id
#                  ts       행.timestamp
#                  isError  bool(블록.is_error)
#                  texts    블록.content 가 문자열이면 [그 문자열], 목록이면 type 'text' 블록의 text 값들(키가 없으면 ''), 그 밖이면 []
#                  structured  행.toolUseResult 가 dict 면 그것, 아니면 None — 도구가 낸 구조화 결과(backgroundTaskId·persistedOutputPath 등)
#                  primary  행.type == 'user'. 아니면 요청 사본 행
#                  원천: message.content[] 의 type 'tool_result' 블록
#
# ── 런타임 입력 (runtime_inputs) ──────────────────────────────────────
#   에이전트가 처음 응답하기 전의 user 메시지 본문들. 첫 응답 = message.role 이 assistant 이거나 행.type 이 assistant 이거나
#   tool_use·tool_result 블록이 든 첫 행 — 거기서 읽기를 멈춘다. 행.type 과 message.role 이 둘 다 user 인 행만 입력이다
#   (요청 사본 행도 role user 로 프롬프트를 싣는다). 본문은 content 가 문자열이면 그대로, 목록이면 text 블록을 '\n' 으로 잇는다.
#   사용자 메시지로 시작한 턴이면 런타임이 '사용자 요청 중계' 메시지를 프롬프트 앞에 하나 더 쓴다 — 그래서 목록이다.
#
# ── 줄 나누기 ────────────────────────────────────────────────────────
#   events(splitlines=False)·runtime_inputs: UTF-8(errors=replace)로 열어 파일 순회로 읽는다 — universal newlines 라 '\n'·'\r\n'·'\r' 이 모두 줄 끝이다.
#   events(splitlines=True): 로캘 인코딩(errors=ignore)으로 통째로 읽어 str.splitlines() 로 나눈다 — receipt.sh lane 증거 스캔이
#   써 온 읽기라 그대로 둔다(U+2028 같은 줄 구분자가 든 행은 둘로 갈려 건너뛰어진다).
import glob
import json
import os
import time


def projects_root():
    """전사 루트 — CLAUDE_CONFIG_DIR 가 있으면 그 아래, 없으면 ~/.claude 아래 projects."""
    return os.path.join(os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude'), 'projects')


def workflow_dirs_with(needle, max_age):
    """최근 max_age 초 안에 바뀐 워크플로 에이전트 전사 중 needle(bytes)이 든 것의 wf 디렉터리 — 정렬, 중복 없음."""
    root = projects_root()
    cut = time.time() - max_age
    hits = set()
    for f in glob.glob(os.path.join(glob.escape(root), '*', '*', 'subagents', 'workflows', 'wf_*', 'agent-*.jsonl')):
        try:
            if os.path.getmtime(f) < cut:
                continue
            with open(f, 'rb') as fh:
                if needle in fh.read():
                    hits.add(os.path.dirname(f))
        except OSError:
            continue
    return sorted(hits)


def agent_transcripts(d, escape=True):
    """디렉터리 d 바로 아래 에이전트 전사 경로 — glob 순서(정렬하지 않는다).
    escape=False 는 d 를 glob 패턴으로 그대로 쓴다 — receipt.sh lane 증거 스캔이 써 온 해석이라 그대로 둔다."""
    return glob.glob(os.path.join(glob.escape(d) if escape else d, 'agent-*.jsonl'))


def session_transcripts(wf_dir):
    """워크플로 디렉터리가 `<세션>/subagents/workflows/wf_*` 꼴이면 [메인 세션 전사(있으면)] + 정렬한 같은 세션 서브에이전트 전사
    (워크플로 아래 제외). 꼴이 아니면 []."""
    wf = os.path.realpath(wf_dir) if os.path.isdir(wf_dir) else os.path.abspath(wf_dir)
    wfs = os.path.dirname(wf)
    sub = os.path.dirname(wfs)
    sess = os.path.dirname(sub)
    if not (os.path.basename(wf).startswith('wf_') and os.path.basename(wfs) == 'workflows'
            and os.path.basename(sub) == 'subagents'):
        return []
    return ([sess + '.jsonl'] if os.path.isfile(sess + '.jsonl') else []) \
        + sorted(agent_transcripts(sub))


def recent_transcripts_with(needle, max_age, deep=False, exclude=()):
    """최근 max_age 초 안에 바뀌었고 needle(bytes)이 든 전사 경로 — glob 순서.
    deep=False 는 `<루트>/*/*.jsonl`(메인 세션 전사), True 는 루트 아래 모든 깊이. exclude 는 realpath 로 빼는 경로들."""
    cut = time.time() - max_age
    pat = os.path.join(glob.escape(projects_root()), '**', '*.jsonl') if deep \
        else os.path.join(glob.escape(projects_root()), '*', '*.jsonl')
    hits = []
    for f in glob.glob(pat, recursive=deep):
        try:
            if (exclude and os.path.realpath(f) in exclude) or os.path.getmtime(f) < cut:
                continue
            with open(f, 'rb') as fh:
                if needle in fh.read():
                    hits.append(f)
        except OSError:
            continue
    return hits


def _texts(content):
    if isinstance(content, str):
        return [content]
    if isinstance(content, list):
        return [b.get('text', '') for b in content if isinstance(b, dict) and b.get('type') == 'text']
    return []


def _row_events(o):
    if not isinstance(o, dict):
        return
    m = o.get('message')
    v = o.get('version')
    v = v if isinstance(v, str) and v else None
    mod = m.get('model') if isinstance(m, dict) and m.get('role') == 'assistant' else None
    mod = mod if isinstance(mod, str) and mod else None
    if v or mod:
        yield {'kind': 'meta', 'version': v, 'model': mod}
    c = m.get('content') if isinstance(m, dict) else None
    if not isinstance(c, list):
        return
    ts = o.get('timestamp')
    for b in c:
        if not isinstance(b, dict):
            continue
        t = b.get('type')
        if t == 'tool_use':
            yield {'kind': 'call', 'id': b.get('id'), 'ts': ts, 'tool': str(b.get('name') or ''),
                   'input': b.get('input'), 'primary': o.get('type') == 'assistant'}
        elif t == 'tool_result':
            tur = o.get('toolUseResult')
            yield {'kind': 'result', 'id': b.get('tool_use_id'), 'ts': ts, 'isError': bool(b.get('is_error')),
                   'texts': _texts(b.get('content')), 'structured': tur if isinstance(tur, dict) else None,
                   'primary': o.get('type') == 'user'}


def events(path, keep_line=None, splitlines=False):
    """전사 한 개 → 이벤트 열(위 「행 → 이벤트」). 파일 열기 실패는 이 호출에서 OSError 로 난다. 읽기 실패는 splitlines=True 면 이 호출에서, 아니면 순회 중에 난다.
    keep_line(원문 줄) 가 거짓이면 그 줄을 파싱하지 않는다(splitlines=False 에서만 — 큰 메인 세션 전사를 훑을 때)."""
    if splitlines:
        lines = open(path, errors='ignore').read().splitlines()

        def gen():
            for ln in lines:
                try:
                    o = json.loads(ln)
                except Exception:
                    continue
                yield from _row_events(o)
        return gen()
    fh = open(path, encoding='utf-8', errors='replace')

    def gen_stream():
        with fh:
            for ln in fh:
                if keep_line is not None and not keep_line(ln):
                    continue
                try:
                    o = json.loads(ln)
                except Exception:
                    continue
                yield from _row_events(o)
    return gen_stream()


def runtime_inputs(path):
    """전사 한 개의 런타임 입력 본문 목록(위 「런타임 입력」). 파일 열기·읽기 실패는 OSError 로 난다."""
    out = []
    with open(path, encoding='utf-8', errors='replace') as fh:
        for ln in fh:
            try:
                o = json.loads(ln)
            except Exception:
                continue
            m = o.get('message') if isinstance(o, dict) else None
            if not isinstance(m, dict):
                continue
            c = m.get('content')
            blocks = c if isinstance(c, list) else []
            if m.get('role') == 'assistant' or o.get('type') == 'assistant' or any(
                    isinstance(b, dict) and b.get('type') in ('tool_use', 'tool_result') for b in blocks):
                break
            if o.get('type') != 'user' or m.get('role') != 'user':
                continue
            out.append('\n'.join(_texts(c)))
    return out
