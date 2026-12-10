#!/usr/bin/env python3
"""게이트 1회당 하위 에이전트 토큰 측정 — 워크플로 전사(subagents/workflows/wf_*)를 기간별로 센다. 판정·게이트에 쓰지 않는다.

usage: gate-token-measure.py (--window NAME:START:END ... | --since YYYY-MM-DD) [--root <dir>] [--prices <file>] [--json]
       gate-token-measure.py --labels      게이트 에이전트 label 집합(정본에서 파생한 것)을 JSON 으로 낸다
  --window  구간 하나. 날짜는 KST, END 배타. 여러 번 주면 그 순서대로 내고, 둘 이상이면 앞 구간 대비 변화율 줄을 낸다
  --since   그 날(KST 0시)부터 지금까지 한 구간. --window 와 함께 주지 않는다
  --root    기본 ~/.claude/projects. 그 아래 <프로젝트>/<세션>/subagents/workflows/wf_*/ 를 본다
  --prices  단가표(기본: 이 스크립트 옆 token-prices.json). 못 읽거나 형식이 틀리면 rc=2

입력: 워크플로 디렉터리마다
  journal.jsonl     `type: started` 줄의 agentId → label
  agent-<id>.jsonl  `type: assistant` 줄의 message.usage(input_tokens·cache_creation_input_tokens·cache_read_input_tokens·
                    output_tokens)를 message.id 로 중복 제거해 합한다(같은 응답이 여러 줄로 나뉘어 같은 usage 를 되싣는다).
                    message.id 가 없는 줄은 줄마다 따로 센다. 첫 assistant 줄 timestamp(모든 에이전트 중 가장 이른 것)가 그 run 의 시각이다
게이트 1회(분모): 모든 label 이 게이트 에이전트 집합 안에 있고 하나 이상 있는 워크플로 run 하나. 집합 밖 label 이 하나라도 있으면
  preflight 가 아닌 워크플로로 보고 뺀다. 에이전트 전사가 하나도 없거나 assistant 줄이 없어 시각을 못 정한 run 도 뺀다.
  재라운드는 각자 한 run 이다 — "변경 하나당" 이 아니라 "게이트 실행 하나당" 이다.
  측정 run 도 뺀다: 같은 세션의 실행 기록 <프로젝트>/<세션>/workflows/wf_*.json 의 workflowName 이 preflight 가 아니면
  preflight 를 감싸 돈 래퍼다(eval/flip.sh 의 flip-run 등). label 은 게이트와 같아도 영수증을 남기지 않는 측정이다 —
  lane-value-measure.py 도 이 run 들을 게이트로 세지 않는다(거기서는 비 preflight 기록 중 lanes 가 있는 것만 measurement 로
  따로 센다 — 여기서는 label 판별을 먼저 통과한 run 만 이 검사에 오므로 비 preflight 이면 모두 measurement 다). 실행 기록이 없는 run 은 가릴 수 없어 게이트로 세고 noRunRecord 로 수를 낸다.
게이트 에이전트 집합 = lane(classify.sh 의 `selected['<lane>']` 리터럴) ∪ 워크플로 보조 에이전트(preflight.js 의
  `label: '<이름>'` 리터럴 — record·baseline·claim-remeasurer·remeasure-snapshot·remeasure-cleanup) ∪ HISTORICAL_LABELS.
  같은 디렉터리의 두 파일에서 실행할 때마다 읽는다. 못 읽으면 rc=2.
mode: 신호 셋을 차례로 본다. 어느 것을 썼는지는 modeSource 로 낸다.
  prompt     에이전트 프롬프트(첫 assistant 응답 앞의 user 줄)의 `게이트 모드: <commit|pr|all>` 줄 — preflight.js 가 lane·claim-remeasurer 프롬프트에 싣는다
  record     그 줄이 없으면(에이전트 lane 없이 record 만 돈 run) record 프롬프트의 `receipt.sh record <commit|pr>` — all 분류도 commit 으로 기록된다
  heuristic  둘 다 없거나 값이 갈리면 근사 — label 에 pr-quality 가 있으면 pr, 아니면 commit(갈렸으면 heuristic-conflict).
             pr-quality 는 PR 게이트에서만 고르는 lane 이지만, 기록 단계 전에 끝난 PR 게이트에서 그 lane 이 없으면 commit 으로 잘못 들어간다
비캐시 = input + cache_creation + output (cache_read 제외). 총토큰 = 넷의 합.
비용(USD) = 응답(message.id 로 중복 제거한 단위) 하나마다 message.model 의 단가로 계산해 합한다. 캐시 쓰기는 usage.cache_creation 의
  ephemeral_5m·ephemeral_1h 가 있으면 나눠 각 TTL 단가로, 없으면 cache_creation_input_tokens 전부를 5m 단가로 센다. Haiku 5.5 는 그 응답의
  프롬프트(input + cache_read + cache_creation)가 longPrompt.over 를 넘으면 longPrompt 단가를 쓴다. 단가표에 없는 모델(model 필드가 없는
  응답 포함)은 0원으로 더하지 않고 unpriced 응답 수로 센다. 단가표는 코드가 아니라 token-prices.json 이다 — 가격이 바뀌면 그 파일만 고친다.
  비용은 API 단가 기준이라 구독 사용량 한도의 실제 소비와 다를 수 있다 — 금액이 아니라 lane·구간 사이의 상대적 무게로 읽는다(한도가 캐시 읽기·모델별 토큰을 API 단가와 같은 비율로 세는지는 알 수 없다). 단가표의 asOf 가 오래됐으면 출처에서 다시 확인한다.
"""
import argparse
import collections
import datetime as dt
import glob
import json
import os
import re
import statistics as st
import sys

KST = dt.timezone(dt.timedelta(hours=9))
USAGE_KEYS = ('input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens', 'output_tokens')
# 지금 preflight.js 에는 없지만 옛 전사에 남아 있는 보조 에이전트 label. 스냅숏 생성·정리를 에이전트가 하던 때의 것이다 —
# b00ba28 (feat(preflight): create gate snapshots in prepare instead of agents) 에서 prepare 로 옮겼다.
HISTORICAL_LABELS = ('snapshot', 'snapshot-cleanup')
NO_MODEL = '(model 없음)'
# 게이트 워크플로 이름(preflight.js 의 meta.name). 실행 기록의 workflowName 이 이것이 아니면 측정 래퍼 run 이다
PREFLIGHT_WORKFLOW = 'preflight'
MODE_RE = re.compile(r'게이트 모드: (commit|pr|all)\b')
# record 에이전트 프롬프트의 기록 명령(`receipt.sh' record <kind> …`). all 분류도 commit 으로 기록하므로 MODE_RE 다음 신호다
REC_RE = re.compile(r"receipt\.sh'?\s+record\s+(commit|pr)\b")
SELF_DIR = os.path.dirname(os.path.realpath(__file__))
PRICE_KEYS = ('input', 'cacheWrite5m', 'cacheWrite1h', 'cacheRead', 'output')
DATE_SUFFIX_RE = re.compile(r'-\d{8}$')


def gate_labels(src_dir=SELF_DIR):
    """(lanes, 보조 label) — 정본 두 파일에서 파생한다. 하나라도 비면 RuntimeError."""
    with open(os.path.join(src_dir, 'classify.sh'), encoding='utf-8') as f:
        lanes = set(re.findall(r"selected\['([a-z][a-z-]*)'\]\s*=", f.read()))
    with open(os.path.join(src_dir, 'adapters', 'claude-code', 'preflight.js'), encoding='utf-8') as f:
        aux = set(re.findall(r"\blabel:\s*'([a-z][a-z-]*)'", f.read()))
    if not lanes or not aux:
        raise RuntimeError(f'정본에서 label 을 못 뽑았다 (lanes {len(lanes)} · 보조 {len(aux)})')
    return lanes, aux | set(HISTORICAL_LABELS)


def _is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v >= 0


def load_prices(path):
    """단가표를 읽어 검증한다. 못 읽거나 형식이 틀리면 ValueError."""
    try:
        with open(path, encoding='utf-8') as f:
            d = json.load(f)
    except (OSError, ValueError) as e:
        raise ValueError(f'단가표를 못 읽었다 ({path}): {e}')
    if not isinstance(d, dict) or not isinstance(d.get('models'), dict) or not d['models']:
        raise ValueError(f'단가표 형식이 틀리다 ({path}): models 객체가 없다')
    for k in ('source', 'asOf'):
        if not isinstance(d.get(k), str) or not d[k]:
            raise ValueError(f'단가표 형식이 틀리다 ({path}): {k} 문자열이 없다')
    for name, p in d['models'].items():
        if not isinstance(p, dict) or not all(_is_num(p.get(k)) for k in PRICE_KEYS):
            raise ValueError(f'단가표 형식이 틀리다 ({path}): {name} 에 {"·".join(PRICE_KEYS)} 숫자(0 이상)가 다 있어야 한다')
        lp = p.get('longPrompt')
        if lp is not None and (not isinstance(lp, dict) or not _is_num(lp.get('over')) or not all(_is_num(lp.get(k)) for k in PRICE_KEYS)):
            raise ValueError(f'단가표 형식이 틀리다 ({path}): {name}.longPrompt 에 over·{"·".join(PRICE_KEYS)} 숫자가 다 있어야 한다')
    return d


def price_of(model, prices):
    """모델 id → 단가 dict. 정확 일치, 없으면 `-YYYYMMDD` 접미사를 떼고 한 번 더. 없으면 None."""
    if not isinstance(model, str):
        return None
    ms = prices['models']
    return ms.get(model) or ms.get(DATE_SUFFIX_RE.sub('', model))


def response_cost(u, p):
    """응답 하나의 usage → USD."""
    def n(k):
        v = u.get(k)
        return v if isinstance(v, int) and not isinstance(v, bool) else 0
    inp, cr, out, cc = n('input_tokens'), n('cache_read_input_tokens'), n('output_tokens'), n('cache_creation_input_tokens')
    lp = p.get('longPrompt')
    if lp and inp + cr + cc > lp['over']:
        p = lp
    split = u.get('cache_creation')
    w5 = split.get('ephemeral_5m_input_tokens') if isinstance(split, dict) else None
    w1 = split.get('ephemeral_1h_input_tokens') if isinstance(split, dict) else None
    if isinstance(w5, int) or isinstance(w1, int):
        w5, w1 = (w5 if isinstance(w5, int) else 0), (w1 if isinstance(w1, int) else 0)
    else:
        w5, w1 = cc, 0
    return (inp * p['input'] + w5 * p['cacheWrite5m'] + w1 * p['cacheWrite1h'] + cr * p['cacheRead'] + out * p['output']) / 1e6


def _loads(line):
    try:
        e = json.loads(line)
    except ValueError:
        return None
    return e if isinstance(e, dict) else None


def _user_text(e):
    m = e.get('message') or {}
    c = m.get('content')
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return '\n'.join(x.get('text', '') for x in c if isinstance(x, dict) and isinstance(x.get('text'), str))
    return ''


def read_agent(path):
    """(usage Counter, calls, 첫 assistant timestamp, (프롬프트의 게이트 모드|None, 기록 명령의 kind|None), [(message.model|None, usage)…])"""
    # 프롬프트는 첫 assistant 응답 **앞**의 user 줄들이다 — 하네스가 사용자 요청 중계를 먼저, 계산된 작업 텍스트를 그 다음 줄에 싣는다.
    # 앞 줄(사용자 요청)의 우연한 일치를 뒤 줄(작업 텍스트)이 덮도록 마지막 일치를 쓴다.
    msgs, ts0, mode, rec, prompt_done = {}, None, None, None, False
    with open(path, encoding='utf-8', errors='replace') as f:
        for i, line in enumerate(f):
            if not prompt_done and '"user"' in line:
                e = _loads(line)
                if e and e.get('type') == 'user':
                    txt = _user_text(e)
                    m, r = MODE_RE.findall(txt), REC_RE.findall(txt)
                    mode, rec = (m[-1] if m else mode), (r[-1] if r else rec)
                    continue
            if '"assistant"' not in line or '"usage"' not in line:
                continue
            e = _loads(line)
            if not e or e.get('type') != 'assistant':
                continue
            m = e.get('message') or {}
            u = m.get('usage')
            if not isinstance(u, dict):
                continue
            prompt_done = True
            msgs[m.get('id') or f'#line{i}'] = (m.get('model') if isinstance(m.get('model'), str) else None, u)
            t = e.get('timestamp')
            if isinstance(t, str) and (ts0 is None or t < ts0):
                ts0 = t
    tot = collections.Counter()
    for _, u in msgs.values():
        for k in USAGE_KEYS:
            v = u.get(k)
            tot[k] += v if isinstance(v, int) else 0
    return tot, len(msgs), ts0, (mode, rec), list(msgs.values())


def workflow_name(wf):
    """전사 디렉터리 <세션>/subagents/workflows/wf_X 와 짝인 실행 기록 <세션>/workflows/wf_X.json 의 workflowName. 없거나 못 읽으면 None."""
    p = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(wf))), 'workflows', os.path.basename(wf) + '.json')
    try:
        with open(p, encoding='utf-8') as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    return d.get('workflowName') if isinstance(d, dict) else None


def collect(root, labels, prices):
    """게이트 run 목록과 뺀 것의 수(skipped 의 noRunRecord 는 뺀 것이 아니라 실행 기록 없이 센 run 수)."""
    runs, skipped = [], collections.Counter()
    for wf in sorted(glob.glob(os.path.join(root, '*', '*', 'subagents', 'workflows', 'wf_*'))):
        j = os.path.join(wf, 'journal.jsonl')
        if not os.path.isfile(j):
            continue
        started = {}
        with open(j, encoding='utf-8', errors='replace') as f:
            for line in f:
                if '"started"' not in line:
                    continue
                e = _loads(line)
                if e and e.get('type') == 'started' and e.get('agentId'):
                    started[e['agentId']] = e.get('label')
        labs = set(started.values())
        if not labs or not labs <= labels:
            skipped['notPreflight'] += 1
            continue
        name = workflow_name(wf)
        if name is not None and name != PREFLIGHT_WORKFLOW:
            skipped['measurement'] += 1
            continue
        agents, ts0, modes, recs = [], None, set(), set()
        for aid, lab in started.items():
            p = os.path.join(wf, f'agent-{aid}.jsonl')
            if not os.path.isfile(p):
                continue
            u, calls, t, mode, resp = read_agent(p)
            cost, unpriced, models, unpriced_models = 0.0, 0, collections.Counter(), collections.Counter()
            for model, usage in resp:
                models[model or NO_MODEL] += 1
                pr = price_of(model, prices)
                if pr is None:
                    unpriced += 1
                    unpriced_models[model or NO_MODEL] += 1
                else:
                    cost += response_cost(usage, pr)
            agents.append({'label': lab, 'calls': calls, 'cost': cost, 'unpriced': unpriced, 'models': models,
                           'unpricedModels': unpriced_models, **{k: u[k] for k in USAGE_KEYS}})
            if t and (ts0 is None or t < ts0):
                ts0 = t
            if mode[0]:
                modes.add(mode[0])
            if mode[1]:
                recs.add(mode[1])
        if not agents or not ts0:
            skipped['noUsage'] += 1
            continue
        if name is None:
            skipped['noRunRecord'] += 1
        if len(modes) == 1:
            mode, src = modes.pop(), 'prompt'
        elif not modes and len(recs) == 1:
            mode, src = recs.pop(), 'record'
        else:
            # 두 신호가 다 없거나(옛 전사·기록 단계 전에 끝난 run) 갈리면 근사로 정한다
            mode, src = ('pr' if 'pr-quality' in labs else 'commit'), ('heuristic' if not (modes or recs) else 'heuristic-conflict')
        runs.append({'ts': ts0, 'mode': mode, 'modeSource': src, 'agents': agents})
    return runs, skipped


def tot(a):
    return sum(a[k] for k in USAGE_KEYS)


def fresh(a):
    return a['input_tokens'] + a['cache_creation_input_tokens'] + a['output_tokens']


def kst(ts):
    return dt.datetime.fromisoformat(ts.replace('Z', '+00:00')).astimezone(KST)


def _group(rs):
    T = [sum(tot(a) for a in r['agents']) for r in rs]
    F = [sum(fresh(a) for a in r['agents']) for r in rs]
    O = [sum(a['output_tokens'] for a in r['agents']) for r in rs]
    N = [len(r['agents']) for r in rs]
    C = [sum(a['cost'] for a in r['agents']) for r in rs]
    return {'n': len(rs), 'agentsPerGate': st.mean(N), 'totalMedian': st.median(T), 'totalMean': st.mean(T),
            'freshMean': st.mean(F), 'outputMean': st.mean(O), 'totalSum': sum(T),
            'costMean': st.mean(C), 'costSum': sum(C)}


def summarize(runs, name, start, end):
    rs = [r for r in runs if start <= kst(r['ts']) < end]
    days = (end - start).total_seconds() / 86400
    res = {'name': name, 'start': start.isoformat(), 'end': end.isoformat(), 'days': round(days, 3),
           'gates': len(rs), 'gatesPerDay': (len(rs) / days) if days > 0 else None,
           'modeSource': dict(collections.Counter(r['modeSource'] for r in rs)), 'modes': {}, 'lanes': {},
           'models': {}, 'unpriced': 0, 'unpricedModels': []}
    mc, um, up = collections.Counter(), collections.Counter(), 0
    for r in rs:
        for a in r['agents']:
            mc.update(a['models'])
            um.update(a['unpricedModels'])
            up += a['unpriced']
    res['models'] = dict(mc.most_common())
    res['unpriced'] = up
    res['unpricedModels'] = sorted(um)
    for mode in ('commit', 'pr', 'all', '*'):
        x = [r for r in rs if mode == '*' or r['mode'] == mode]
        if x:
            res['modes'][mode] = _group(x)
    lane = collections.defaultdict(list)
    for r in rs:
        for a in r['agents']:
            lane[a['label']].append(a)
    for lab, xs in sorted(lane.items(), key=lambda kv: -sum(tot(a) for a in kv[1])):
        res['lanes'][lab] = {'calls': len(xs), 'callsPerGate': len(xs) / len(rs), 'totalMean': st.mean(tot(a) for a in xs),
                             'freshMean': st.mean(fresh(a) for a in xs), 'totalSum': sum(tot(a) for a in xs),
                             'costMean': st.mean(a['cost'] for a in xs), 'costSum': sum(a['cost'] for a in xs)}
    return res


CHANGE_KEYS = (('totalMean', '총토큰/회 평균'), ('totalMedian', '총토큰/회 중앙'), ('freshMean', '비캐시/회 평균'),
               ('agentsPerGate', '에이전트/회'), ('costMean', '비용/회 평균'))


def changes(windows):
    out = []
    for a, b in zip(windows, windows[1:]):
        ga, gb = a['modes'].get('*'), b['modes'].get('*')
        d = {'from': a['name'], 'to': b['name']}
        for k, _ in CHANGE_KEYS:
            d[k] = ((gb[k] - ga[k]) / ga[k]) if ga and gb and ga[k] else None
        out.append(d)
    return out


DENOMINATOR = ('분모: 게이트 1회 = label 이 모두 게이트 에이전트 집합(lane ∪ 워크플로 보조 에이전트)인 워크플로 run 하나(재라운드는 각자 1회) · '
               '뺀 것: 집합 밖 label 이 섞인 워크플로, 실행 기록의 워크플로 이름이 preflight 가 아닌 측정 run(flip-run 등), 에이전트 usage 가 없는 run · 토큰은 message.id 로 중복 제거 · '
               '시각은 첫 assistant 응답(KST) · mode 는 프롬프트의 「게이트 모드」→ record 명령의 kind → pr-quality 유무 근사 순 · '
               '비용은 token-prices.json(asOf) 단가로 응답마다 계산')


def _k(v):
    return f'{v / 1e3:.0f}k'


def _pct(v):
    return 'n/a' if v is None else f'{v * 100:+.1f}%'


def report(res):
    out = [DENOMINATOR,
           f"워크플로 run: 게이트 {res['runs']} · 뺀 것 비 preflight {res['skipped'].get('notPreflight', 0)} · 측정 run {res['skipped'].get('measurement', 0)} · "
           f"usage 없음 {res['skipped'].get('noUsage', 0)} · 실행 기록 없이 센 것 {res['skipped'].get('noRunRecord', 0)}"]
    for w in res['windows']:
        gpd = 'n/a' if w['gatesPerDay'] is None else f"{w['gatesPerDay']:.1f}"
        ms = ' · '.join(f'{k} {v}' for k, v in sorted(w['modeSource'].items())) or '-'
        out.append(f"\n== {w['name']} ({w['start'][:10]} ~ {w['end'][:10]} 배타, KST)  게이트 {w['gates']}회 ({gpd}/일) · mode 출처 {ms}")
        for mode, g in w['modes'].items():
            out.append(f"  {mode:6} n={g['n']:4}  에이전트/회 {g['agentsPerGate']:.2f}  총토큰/회 중앙 {_k(g['totalMedian'])} "
                       f"평균 {_k(g['totalMean'])}  비캐시/회 평균 {_k(g['freshMean'])}  출력/회 평균 {g['outputMean'] / 1e3:.1f}k  "
                       f"총합 {g['totalSum'] / 1e6:.1f}M  비용/회 평균 ${g['costMean']:.2f} · 비용 합 ${g['costSum']:.1f}")
        if w['lanes']:
            out.append('  lane별: 호출수(회당) · 총토큰 평균 · 비캐시 평균 · 총합 · 비용 합(USD)')
            for lab, x in w['lanes'].items():
                out.append(f"    {lab:20} {x['calls']:4} ({x['callsPerGate']:.2f}) {_k(x['totalMean']):>7} {_k(x['freshMean']):>6}  "
                           f"{x['totalSum'] / 1e6:5.1f}M  ${x['costSum']:8.2f}")
        if w['unpriced']:
            out.append(f"  단가 없는 응답 {w['unpriced']} (모델: {', '.join(w['unpricedModels'])})")
    if res.get('prices'):
        out.append(f"\n단가표: {res['prices']['source']} (asOf {res['prices']['asOf']}) — 비용은 API 단가 기준이라 구독 사용량 한도의 실제 소비와 다를 수 있다 — 금액이 아니라 lane·구간 사이의 상대적 무게로 읽는다")
    for c in res['changes']:
        out.append(f"\n변화 {c['from']} → {c['to']}: " + ' · '.join(f'{lab} {_pct(c[k])}' for k, lab in CHANGE_KEYS))
    return '\n'.join(out)


def _date(s):
    return dt.datetime.strptime(s, '%Y-%m-%d').replace(tzinfo=KST)


def _args(argv):
    ap = argparse.ArgumentParser(description='게이트 1회당 하위 에이전트 토큰 측정 (워크플로 전사)')
    ap.add_argument('--window', action='append', default=[], metavar='NAME:START:END')
    ap.add_argument('--since', metavar='YYYY-MM-DD')
    ap.add_argument('--root', default=os.path.expanduser('~/.claude/projects'))
    ap.add_argument('--prices', default=os.path.join(SELF_DIR, 'token-prices.json'))
    ap.add_argument('--json', action='store_true')
    ap.add_argument('--labels', action='store_true')
    return ap.parse_args(argv)


def main(argv=None):
    a = _args(argv)
    try:
        lanes, aux = gate_labels()
    except (OSError, RuntimeError) as e:
        print(f'게이트 에이전트 집합을 못 정했다: {e}', file=sys.stderr)
        return 2
    if a.labels:
        print(json.dumps({'lanes': sorted(lanes), 'auxiliary': sorted(aux), 'historical': list(HISTORICAL_LABELS)}))
        return 0
    if bool(a.window) == bool(a.since):
        print('--window(반복 가능) 또는 --since 중 하나만 준다', file=sys.stderr)
        return 2
    try:
        if a.since:
            wins = [(f'since {a.since}', _date(a.since), dt.datetime.now(KST))]
        else:
            wins = []
            for w in a.window:
                name, s, e = w.rsplit(':', 2)
                if not name or _date(e) <= _date(s):
                    raise ValueError(w)
                wins.append((name, _date(s), _date(e)))
    except ValueError as e:
        print(f'구간 형식이 틀렸다 (NAME:YYYY-MM-DD:YYYY-MM-DD, START < END): {e}', file=sys.stderr)
        return 2
    try:
        prices = load_prices(a.prices)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    runs, skipped = collect(a.root, lanes | aux, prices)
    windows = [summarize(runs, *w) for w in wins]
    res = {'denominator': DENOMINATOR, 'root': a.root, 'runs': len(runs), 'skipped': dict(skipped),
           'windows': windows, 'changes': changes(windows),
           'prices': {'source': prices['source'], 'asOf': prices['asOf']}}
    print(json.dumps(res, ensure_ascii=False, indent=2) if a.json else report(res))
    return 0


if __name__ == '__main__':
    sys.exit(main())
