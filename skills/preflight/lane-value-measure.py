#!/usr/bin/env python3
"""lane 별 실적 측정 — 워크플로 실행 기록(wf_*.json)의 lane 결과를 기간별로 센다. 판정·게이트에 쓰지 않는다.
gate-token-measure.py(비용)의 짝이다 — 같은 창으로 두 도구를 돌려 "얼마나 쓰고 무엇을 잡았나" 를 나란히 본다.

usage: lane-value-measure.py --window NAME:START:END [--window …] [--root <dir>] [--json] [--tokens]
  --window  구간 하나. 날짜는 KST, END 배타(gate-token-measure.py 와 같은 규칙·같은 함수). 여러 번 주면 그 순서대로 낸다
  --root    기본 ~/.claude/projects. 그 아래 <프로젝트>/<세션>/workflows/wf_*.json 을 본다
  --tokens  같은 창으로 gate-token-measure.py --json 을 불러 lane 별 총토큰과 「blocking 1건당 토큰」을 붙인다

입력: wf_*.json 마다 runId · timestamp(UTC) · workflowName · args · result.
  result 는 dict 이거나 문자열이다. 문자열은 JSON 이 아니라 파이썬 리터럴 꼴(작은따옴표·None·True)일 수 있어
  json.loads 가 실패하면 ast.literal_eval 로 읽는다. args 도 같다.
  result['lanes'][<lane>] = {status, reason, findings:[{id, rule, blocking, …}]} (정본: preflight.js 집계부).
게이트 1회(분모): workflowName == 'preflight' 이고 result 가 lanes 를 가진 dict 이며 verdict 가 MEASUREMENT_ONLY 가 아닌 워크플로 run 하나
  (runId 로 중복 제거). 재라운드는 각자 1회다. 뺀 것 — 비 preflight 워크플로 · 결과 없음(실패·중단 run, 파싱 불가) · 측정 전용 run.
  비 preflight 중 result 에 lanes 가 있는 것은 preflight 를 감싸 돈 측정 래퍼(eval/flip.sh 의 flip-run 등)라 measurement 로 따로 센다.
  gate-token-measure.py 도 같은 규칙으로 측정 run 을 뺀다.
lane 이 돈 것: status 가 SKIPPED(분류기가 고르지 않음)가 아닌 것 — PASS · FAIL · WARNING · ERROR · NOT_APPLICABLE.
  WARNING 은 게이트 판정 NEEDS_CONFIRM 을 만드는 lane 상태다. 비율 = (FAIL + WARNING) / 돈 횟수.
  ERROR(에이전트 사망·열거 밖 verdict)와 NOT_APPLICABLE 은 돈 횟수에는 들지만 FAIL·WARNING 은 아니다.
압축 반환: result.compact 가 true 면 lanes 는 같은 wf json 의 logs 중 마지막 `pf-full-result: ` 줄(JSON, 앞에 `[preflight] ` 가 붙을 수 있다)에 있다 — 읽을 때 result 에 합친다(없거나 깨졌으면 lanes 없는 run).
blocking 지적: findings 의 blocking 이 true 인 것. 참고: 그 밖의 지적. rule 이 없는 blocking 은 「rule 없음」으로 따로 센다.
mode·round: args 의 값, 없으면 result 의 값. 모르는 것은 그 분모에서 뺀다.
"""
import argparse
import ast
import collections
import datetime as dt
import glob
import importlib.util
import json
import os
import re
import subprocess
import sys

SELF_DIR = os.path.dirname(os.path.realpath(__file__))
SKIP_STATUS = 'SKIPPED'
FLAG = ('FAIL', 'WARNING')
NO_RULE = '(rule 없음)'
TOP_RULES = 4
PF_FULL_RE = re.compile(r'(?:\[[^\]]*\] )?pf-full-result: ')


def _load_gtm():
    """gate-token-measure.py 의 KST·날짜·시각 함수를 재사용한다(구간 규칙을 한 곳에 둔다). 못 읽으면 None."""
    p = os.path.join(SELF_DIR, 'gate-token-measure.py')
    try:
        spec = importlib.util.spec_from_file_location('gate_token_measure', p)
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        return m
    except (OSError, ImportError, SyntaxError, AttributeError):
        return None


GTM = _load_gtm()


def parse_literal(v):
    """dict 이면 그대로, 문자열이면 JSON → 파이썬 리터럴 순으로 읽는다. 못 읽으면 None."""
    if isinstance(v, dict):
        return v
    if not isinstance(v, str):
        return None
    for fn in (json.loads, ast.literal_eval):
        try:
            x = fn(v)
        except (ValueError, SyntaxError, MemoryError, RecursionError):
            continue
        return x if isinstance(x, dict) else None
    return None


def merge_compact(res, d):
    """압축 반환(result.compact === true)이면 같은 wf json logs 의 마지막 `pf-full-result: ` 줄 JSON 을 result 에 합친다.
    줄이 없거나 파싱이 안 되면 합치지 않는다 — 그 run 은 lanes 없는 것(noResult)으로 센다."""
    if not isinstance(res, dict) or res.get('compact') is not True:
        return res
    # 런타임이 log() 줄 앞에 `[워크플로 이름] ` 을 붙인다(실측 wf json logs) — 있어도 없어도 찾는다
    for line in reversed(d.get('logs') or []):
        m = PF_FULL_RE.match(line) if isinstance(line, str) else None
        if m:
            try:
                full = json.loads(line[m.end():])
            except ValueError:
                return res
            return {**res, **full} if isinstance(full, dict) else res
    return res


def lane_status(v):
    s = v.get('status')
    return v.get('measuredStatus') if s == 'MEASUREMENT_ONLY' and v.get('measuredStatus') else s


def collect(root):
    """게이트 run 목록과 뺀 것의 수."""
    runs, skipped, seen = [], collections.Counter(), set()
    for p in sorted(glob.glob(os.path.join(root, '*', '*', 'workflows', 'wf_*.json'))):
        try:
            with open(p, encoding='utf-8') as f:
                d = json.load(f)
        except (OSError, ValueError):
            skipped['unreadable'] += 1
            continue
        if not isinstance(d, dict) or d.get('workflowName') != 'preflight':
            wrapped = merge_compact(parse_literal(d.get('result')), d) if isinstance(d, dict) else None
            skipped['measurement' if isinstance(wrapped, dict) and isinstance(wrapped.get('lanes'), dict) else 'notPreflight'] += 1
            continue
        rid = d.get('runId') or p
        if rid in seen:
            skipped['duplicate'] += 1
            continue
        seen.add(rid)
        res = merge_compact(parse_literal(d.get('result')), d)
        if not res or not isinstance(res.get('lanes'), dict):
            skipped['noResult'] += 1
            continue
        if res.get('verdict') == 'MEASUREMENT_ONLY':
            skipped['measurementOnly'] += 1
            continue
        ts = d.get('timestamp')
        if not isinstance(ts, str):
            skipped['noResult'] += 1
            continue
        args = parse_literal(d.get('args')) or {}
        mode = args.get('mode') or res.get('mode')
        rnd = args.get('round') if isinstance(args.get('round'), int) else res.get('round')
        lanes = {}
        for lane, v in res['lanes'].items():
            if not isinstance(v, dict):
                continue
            st = lane_status(v)
            if not st or st == SKIP_STATUS:
                continue
            fs = [x for x in (v.get('findings') or []) if isinstance(x, dict)]
            lanes[lane] = {'status': st, 'findings': fs}
        runs.append({'ts': ts, 'mode': mode if mode in ('commit', 'pr') else None,
                     'round': rnd if isinstance(rnd, int) else None, 'lanes': lanes})
    return runs, skipped


def summarize(runs, name, start, end):
    rs = [r for r in runs if start <= GTM.kst(r['ts']) < end]
    days = (end - start).total_seconds() / 86400
    modes = collections.Counter(r['mode'] or 'unknown' for r in rs)
    rounds = [r['round'] for r in rs if r['round'] is not None]
    re_n = sum(1 for x in rounds if x > 1)
    res = {'name': name, 'start': start.isoformat(), 'end': end.isoformat(), 'days': round(days, 3), 'gates': len(rs),
           'gatesPerDay': (len(rs) / days) if days > 0 else None,
           'modes': dict(modes), 'rerounds': {'n': re_n, 'of': len(rounds), 'ratio': (re_n / len(rounds)) if rounds else None},
           'lanes': {}}
    acc = {}
    for r in rs:
        for lane, v in r['lanes'].items():
            a = acc.setdefault(lane, {'ran': 0, 'status': collections.Counter(), 'blocking': 0, 'nonBlocking': 0,
                                      'rules': collections.Counter()})
            a['ran'] += 1
            a['status'][v['status']] += 1
            for f in v['findings']:
                if f.get('blocking') is True:
                    a['blocking'] += 1
                    rule = f.get('rule')
                    a['rules'][rule if isinstance(rule, str) and rule else NO_RULE] += 1
                else:
                    a['nonBlocking'] += 1
    for lane, a in sorted(acc.items(), key=lambda kv: (-kv[1]['ran'], kv[0])):
        c = a['status']
        flagged = sum(c[s] for s in FLAG)
        named = [(k, n) for k, n in a['rules'].most_common() if k != NO_RULE][:TOP_RULES]
        res['lanes'][lane] = {
            'ran': a['ran'], 'pass': c['PASS'], 'fail': c['FAIL'], 'warning': c['WARNING'], 'error': c['ERROR'],
            'notApplicable': c['NOT_APPLICABLE'], 'flagged': flagged, 'flaggedRatio': flagged / a['ran'],
            'blocking': a['blocking'], 'nonBlocking': a['nonBlocking'], 'noRuleBlocking': a['rules'][NO_RULE],
            'topRules': [{'rule': k, 'count': n} for k, n in named]}
    return res


def add_tokens(windows, tok):
    """gate-token-measure --json 의 windows[].lanes[label].totalSum 을 같은 이름 구간에 붙인다."""
    by = {w['name']: w for w in tok.get('windows', [])}
    for w in windows:
        tl = (by.get(w['name']) or {}).get('lanes', {})
        for lane, x in w['lanes'].items():
            t = tl.get(lane)
            x['tokens'] = None if t is None else {
                'totalSum': t['totalSum'], 'calls': t['calls'],
                'perBlocking': (t['totalSum'] / x['blocking']) if x['blocking'] else None}


def run_tokens(wins_args, root):
    cmd = [sys.executable, os.path.join(SELF_DIR, 'gate-token-measure.py'), '--root', root, '--json']
    for w in wins_args:
        cmd += ['--window', w]
    p = subprocess.run(cmd, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError(f'gate-token-measure.py rc={p.returncode}: {p.stderr.strip()[-200:]}')
    return json.loads(p.stdout)


DENOMINATOR = ('분모: 게이트 1회 = lanes 가 있는 preflight 워크플로 기록(wf_*.json) 하나(runId 중복 제거, 재라운드는 각자 1회) · '
               '뺀 것: 비 preflight(lanes 가 있으면 측정 래퍼 run) · 결과 없음(실패·중단·파싱 불가) · 측정 전용 run · '
               'lane 이 돈 것 = status 가 SKIPPED 가 아닌 것 · 비율 = (FAIL + WARNING) / 돈 횟수 · '
               '시각은 기록 timestamp(KST) · blocking = findings 의 blocking true')


def _k(v):
    return f'{v / 1e6:.1f}M' if v >= 1e6 else f'{v / 1e3:.0f}k' if v >= 1e4 else f'{v:.0f}'


def report(res):
    sk = res['skipped']
    out = [DENOMINATOR,
           f"워크플로 기록: 게이트 {res['runs']} · 뺀 것 비 preflight {sk.get('notPreflight', 0)} · 측정 래퍼 run {sk.get('measurement', 0)} · 결과 없음 {sk.get('noResult', 0)} · "
           f"측정 전용 {sk.get('measurementOnly', 0)} · 중복 {sk.get('duplicate', 0)} · 읽기 실패 {sk.get('unreadable', 0)}"]
    for w in res['windows']:
        m = ' · '.join(f'{k} {v}' for k, v in sorted(w['modes'].items())) or '-'
        rr = w['rerounds']
        rr_s = 'n/a' if rr['ratio'] is None else f"{rr['n']}/{rr['of']} ({rr['ratio'] * 100:.1f}%)"
        out.append(f"\n== {w['name']} ({w['start'][:10]} ~ {w['end'][:10]} 배타, KST)  게이트 {w['gates']}회 ({m}) · 재라운드(round>1) {rr_s}")
        if not w['lanes']:
            continue
        hdr = '  lane                 돈   FAIL  WARN  ERR/NA  비율   blocking 참고'
        if res['tokens']:
            hdr += '   총토큰 blocking당'
        hdr += '   blocking 상위 rule'
        out.append(hdr)
        for lane, x in w['lanes'].items():
            rules = ', '.join(f"{r['rule']}×{r['count']}" for r in x['topRules'])
            if x['noRuleBlocking']:
                rules = (rules + ', ' if rules else '') + f"{NO_RULE}×{x['noRuleBlocking']}"
            line = (f"  {lane:20} {x['ran']:4} {x['fail']:5} {x['warning']:5} {x['error'] + x['notApplicable']:6} "
                    f"{x['flaggedRatio'] * 100:5.1f}% {x['blocking']:8} {x['nonBlocking']:5}")
            if res['tokens']:
                t = x.get('tokens')
                line += f"   {'n/a':>6} {'n/a':>9}" if t is None else \
                    f"   {_k(t['totalSum']):>6} {'—' if t['perBlocking'] is None else _k(t['perBlocking']):>9}"
            out.append(line + f"   {rules or '—'}")
    if res['tokens']:
        out.append('\n토큰: gate-token-measure.py 의 lane 별 총토큰(전사 기준 분모라 위 게이트 수와 다를 수 있다). blocking 0 이면 「—」')
    return '\n'.join(out)


def _args(argv):
    ap = argparse.ArgumentParser(description='lane 별 실적 측정 (워크플로 실행 기록)')
    ap.add_argument('--window', action='append', default=[], metavar='NAME:START:END')
    ap.add_argument('--root', default=os.path.expanduser('~/.claude/projects'))
    ap.add_argument('--json', action='store_true')
    ap.add_argument('--tokens', action='store_true')
    return ap.parse_args(argv)


def main(argv=None):
    a = _args(argv)
    if GTM is None:
        print('gate-token-measure.py 를 못 읽었다 — 구간 규칙을 공용으로 쓴다', file=sys.stderr)
        return 2
    if not a.window:
        print('--window NAME:START:END 를 하나 이상 준다', file=sys.stderr)
        return 2
    try:
        wins = []
        for w in a.window:
            name, s, e = w.rsplit(':', 2)
            if not name or GTM._date(e) <= GTM._date(s):
                raise ValueError(w)
            wins.append((name, GTM._date(s), GTM._date(e)))
    except ValueError as e:
        print(f'구간 형식이 틀렸다 (NAME:YYYY-MM-DD:YYYY-MM-DD, START < END): {e}', file=sys.stderr)
        return 2
    runs, skipped = collect(a.root)
    windows = [summarize(runs, *w) for w in wins]
    if a.tokens:
        try:
            add_tokens(windows, run_tokens(a.window, a.root))
        except (RuntimeError, OSError, ValueError, KeyError) as e:
            print(f'토큰을 못 붙였다: {e}', file=sys.stderr)
            return 2
    res = {'denominator': DENOMINATOR, 'root': a.root, 'runs': len(runs), 'skipped': dict(skipped),
           'tokens': a.tokens, 'windows': windows}
    print(json.dumps(res, ensure_ascii=False, indent=2) if a.json else report(res))
    return 0


if __name__ == '__main__':
    sys.exit(main())
