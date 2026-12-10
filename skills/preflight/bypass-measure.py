#!/usr/bin/env python3
"""게이트 우회 측정 — 관측 로그의 hook·verify 이벤트로 우회(PREFLIGHT_SKIP)가 얼마나 되는지 센다. 판정·게이트에 쓰지 않는다.

usage: bypass-measure.py [--log <경로>] [--since YYYY-MM-DD] [--until YYYY-MM-DD] [--top N] [--max-rate R] [--json]
  --log       기본 $PF_LOG, 없으면 ~/.claude/preflight-log.jsonl (lane-cache-measure.py 와 같다)
  --since     그 날(KST 0시)부터. 포함
  --until     그 날(KST 0시) 앞까지. 배타. 주지 않으면 끝까지
  --top       레포별·사유별 상위 개수(기본 10)
  --max-rate  0~1. 기간 우회율이 이보다 크면 마지막 줄에 `우회율 초과: x.x% > y.y%` 를 내고 rc=1. 같거나 작으면 rc=0.
              주지 않으면 늘 rc=0. 통과+우회가 0건이면 우회율이 없으므로 초과가 아니다
  rc          0 정상 · 1 우회율 초과 · 2 로그를 못 읽음·인자 오류

입력(이벤트 넷만 센다. 나머지 event 는 건너뜀 수에 든다):
  hook   bypassed  사유 붙은 우회            — hooks/preflight-gate.sh 의 pf_hook_log bypassed
  verify allowed   기록 확인 통과            — receipt.sh 의 _log
  hook   denied    훅 거부
  verify denied    기록 확인 거부
  ts(초 단위 epoch)·kind(commit|pr) 가 없는 줄, JSON 이 아닌 줄은 깨진 줄로 건너뛴다.

분모: 훅 결정 = verify allowed(기록 확인 통과) + hook bypassed(사유 붙은 우회). 거부는 통과가 아니므로 분모에 넣지 않고
  따로 센다. 같은 커밋을 여러 번 시도하면 시도마다 센다. 우회율 = 우회 / (통과 + 우회).

월: ts 를 KST(UTC+9, 서머타임 없음)로 바꾼 YYYY-MM. UTC 로 자르면 달 경계 9시간이 앞 달로 샌다.

레포 이름: 경로 마지막 요소. 워크트리 경로는 원 레포 이름으로 묶는다 —
  `<경로>/<repo>.worktrees/<x>[/…]`        → <repo>
  `<경로>/<repo>/.claude/worktrees/<x>[/…]` → <repo>
  그 밖의 경로는 끝의 `/` 를 떼고 마지막 요소. repo 가 문자열이 아니거나 비면 `(없음)`.

사유: 자유 문장이라 그대로 세지 않는다. 앞 단어 = 사유를 다듬고(앞뒤 공백 제거) 소문자로 바꾼 뒤 첫 콜론 또는 공백 앞 토큰.
  `user-approved: …` → `user-approved`. 사유가 비면 `(빈 사유)`. 예시는 그 묶음에서 처음 나온 사유 원문의 앞 80자.
"""
import argparse
import collections
import datetime as dt
import json
import os
import re
import sys

KST = dt.timezone(dt.timedelta(hours=9))
KINDS = ('commit', 'pr')
WORKTREE_SUFFIX = '.worktrees'


def parse_args(argv):
    ap = argparse.ArgumentParser(description='게이트 우회 측정 (관측 로그 hook·verify 이벤트)')
    ap.add_argument('--log', default=os.environ.get('PF_LOG') or os.path.expanduser('~/.claude/preflight-log.jsonl'))
    ap.add_argument('--since', help='YYYY-MM-DD (KST 0시부터)')
    ap.add_argument('--until', help='YYYY-MM-DD (KST 0시 앞까지, 배타)')
    ap.add_argument('--top', type=int, default=10)
    ap.add_argument('--max-rate', type=float, dest='max_rate')
    ap.add_argument('--json', action='store_true')
    return ap.parse_args(argv)


def _day_ts(s, flag):
    if not s:
        return None
    try:
        d = dt.datetime.strptime(s, '%Y-%m-%d').replace(tzinfo=KST)
    except ValueError:
        print(f'{flag} 는 YYYY-MM-DD 다: {s}', file=sys.stderr)
        sys.exit(2)
    return d.timestamp()


def repo_name(repo):
    """경로 → 레포 이름. 워크트리는 원 레포로 묶는다(모듈 docstring 의 규칙)."""
    if not isinstance(repo, str):
        return '(없음)'
    parts = [p for p in repo.split('/') if p]
    if not parts:
        return '(없음)'
    for i, p in enumerate(parts):
        if i < len(parts) - 1 and len(p) > len(WORKTREE_SUFFIX) and p.endswith(WORKTREE_SUFFIX):
            return p[:-len(WORKTREE_SUFFIX)]
        if p == 'worktrees' and i >= 2 and i < len(parts) - 1 and parts[i - 1] == '.claude':
            return parts[i - 2]
    return parts[-1]


def reason_head(reason):
    r = reason.strip().lower() if isinstance(reason, str) else ''
    if not r:
        return '(빈 사유)'
    return re.split(r'[:\s]', r, maxsplit=1)[0] or '(빈 사유)'


def month_of(ts):
    return dt.datetime.fromtimestamp(ts, KST).strftime('%Y-%m')


def _rate(byp, allowed):
    d = byp + allowed
    return byp / d if d else None


def _fmt_rate(r):
    return '-' if r is None else f'{r * 100:.1f}%'


def read_events(path, since, until):
    """(집계, 건너뜀) — 로그를 못 읽으면 OSError."""
    cnt = collections.Counter()      # (kind, 'allowed'|'bypassed'|'hook-denied'|'verify-denied')
    months = collections.defaultdict(collections.Counter)   # 월 → (allowed|bypassed)
    repos = collections.Counter()
    heads = collections.Counter()
    head_ex = {}
    skipped = collections.Counter()  # malformed · otherEvent · outOfRange
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                d = json.loads(line)
            except ValueError:
                skipped['malformed'] += 1
                continue
            if not isinstance(d, dict):
                skipped['malformed'] += 1
                continue
            key = (d.get('event'), d.get('outcome'))
            name = {('verify', 'allowed'): 'allowed', ('hook', 'bypassed'): 'bypassed',
                    ('hook', 'denied'): 'hook-denied', ('verify', 'denied'): 'verify-denied'}.get(key)
            if name is None:
                skipped['otherEvent'] += 1
                continue
            ts = d.get('ts')
            if isinstance(ts, bool) or not isinstance(ts, (int, float)) or d.get('kind') not in KINDS:
                skipped['malformed'] += 1
                continue
            try:  # NaN·Infinity·범위 밖 큰 수도 json 은 받는다 — 시각으로 못 바꾸면 깨진 줄이다(예외로 끝나 rc=1 과 섞이지 않게)
                month = month_of(ts)
            except (ValueError, OverflowError, OSError):
                skipped['malformed'] += 1
                continue
            if (since is not None and ts < since) or (until is not None and ts >= until):
                skipped['outOfRange'] += 1
                continue
            kind = d['kind']
            cnt[(kind, name)] += 1
            if name in ('allowed', 'bypassed'):
                months[month][name] += 1
            if name == 'bypassed':
                repos[repo_name(d.get('repo'))] += 1
                h = reason_head(d.get('reason'))
                heads[h] += 1
                if h not in head_ex:
                    head_ex[h] = (d.get('reason') if isinstance(d.get('reason'), str) else '')[:80]
    return cnt, months, repos, heads, head_ex, skipped


def build(cnt, months, repos, heads, head_ex, skipped, top):
    def row(kinds):
        a = sum(cnt[(k, 'allowed')] for k in kinds)
        b = sum(cnt[(k, 'bypassed')] for k in kinds)
        return {'allowed': a, 'bypassed': b, 'rate': _rate(b, a),
                'hookDenied': sum(cnt[(k, 'hook-denied')] for k in kinds),
                'verifyDenied': sum(cnt[(k, 'verify-denied')] for k in kinds)}
    top_n = lambda c: c.most_common(max(top, 0))
    return {
        'total': row(KINDS),
        'byKind': {k: row((k,)) for k in KINDS},
        'byMonth': [{'month': m, 'allowed': months[m]['allowed'], 'bypassed': months[m]['bypassed'],
                     'rate': _rate(months[m]['bypassed'], months[m]['allowed'])} for m in sorted(months)],
        'topRepos': [{'repo': r, 'bypassed': n} for r, n in top_n(repos)],
        'topReasons': [{'head': h, 'bypassed': n, 'example': head_ex[h]} for h, n in top_n(heads)],
        'skipped': {'malformed': skipped['malformed'], 'otherEvent': skipped['otherEvent'],
                    'outOfRange': skipped['outOfRange']},
    }


def render(r):
    L = ['훅 결정 = verify allowed(기록 확인 통과) + hook bypassed(사유 붙은 우회). 거부(hook·verify denied)는 통과가 아니라 '
         '분모에 넣지 않고 따로 센다. 같은 커밋을 여러 번 시도하면 시도마다 센다']
    L.append('')
    L.append('구분        통과  우회  우회율  hook거부  verify거부')
    for label, x in (('전체', r['total']), ('commit', r['byKind']['commit']), ('pr', r['byKind']['pr'])):
        L.append(f"{label:<8} {x['allowed']:>7} {x['bypassed']:>5} {_fmt_rate(x['rate']):>7} {x['hookDenied']:>8} {x['verifyDenied']:>10}")
    L.append('')
    L.append('월별(KST)   통과  우회  우회율')
    for m in r['byMonth']:
        L.append(f"{m['month']:<9} {m['allowed']:>6} {m['bypassed']:>5} {_fmt_rate(m['rate']):>7}")
    if not r['byMonth']:
        L.append('(없음)')
    L.append('')
    L.append('레포별 우회 상위')
    L.extend(f"  {x['bypassed']:>4}  {x['repo']}" for x in r['topRepos'])
    if not r['topRepos']:
        L.append('  (없음)')
    L.append('')
    L.append('우회 사유(앞 단어) 상위 — 예시는 앞 80자')
    L.extend(f"  {x['bypassed']:>4}  {x['head']}  예: {x['example']}" for x in r['topReasons'])
    if not r['topReasons']:
        L.append('  (없음)')
    s = r['skipped']
    L.append('')
    L.append(f"건너뜀: 깨진 줄 {s['malformed']} · 대상 아닌 event {s['otherEvent']} · 기간 밖 {s['outOfRange']}")
    return L


def main(argv=None):
    a = parse_args(argv)
    since = _day_ts(a.since, '--since')
    until = _day_ts(a.until, '--until')
    if a.max_rate is not None and not 0 <= a.max_rate <= 1:
        print(f'--max-rate 는 0~1 이다: {a.max_rate}', file=sys.stderr)
        return 2
    try:
        parts = read_events(a.log, since, until)
    except OSError as e:
        print(f'로그를 못 읽었다: {a.log} ({e})', file=sys.stderr)
        return 2
    res = build(*parts, a.top)
    rate = res['total']['rate']
    exceeded = a.max_rate is not None and rate is not None and rate > a.max_rate
    if a.json:
        res['maxRate'] = a.max_rate
        res['exceeded'] = exceeded
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        lines = render(res)
        if exceeded:
            lines.append(f'우회율 초과: {rate * 100:.1f}% > {a.max_rate * 100:.1f}%')
        print('\n'.join(lines))
    return 1 if exceeded else 0


if __name__ == '__main__':
    sys.exit(main())
