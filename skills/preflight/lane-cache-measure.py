#!/usr/bin/env python3
"""lane 캐시 적중률 측정 — 관측 로그의 round 이벤트 `laneInputs` 를 센다. 판정·게이트에 쓰지 않는다.

usage: lane-cache-measure.py [--log <경로>] [--since YYYY-MM-DD] [--include-fixtures] [--json]
  --log               기본 $PF_LOG, 없으면 ~/.claude/preflight-log.jsonl
  --since             그 날(로컬 시각 0시) 이후 이벤트만 센다. 그 전 이벤트는 앞선 라운드로도 쓰지 않는다
  --include-fixtures  repo 가 /private/var/folders·/var/folders 아래인 이벤트(회귀 스위트 픽스처)도 센다. 기본은 뺀다

라운드: round 이벤트를 (repo, branch, kind, roundDigest) 로 합친 것이다(classify.sh CONTRACT round-logged-at-classify 의
  dedupe 규칙 — 고친 것 없는 재분류는 같은 라운드다). 앞서 나온 키의 이벤트는 mergedEvents 로만 센다.
  kind 는 분류 모드 그대로다 — `all` 라운드와 같은 내용의 `commit` 라운드는 합치지 않는다. 고르는 lane 집합이
  달라(all 은 secret-scanner 가 늘 돈다) 한 라운드의 laneInputs 로 다른 라운드를 대신할 수 없다.
  roundDigest 가 없는 이벤트는 각자 한 라운드다. 라운드의 laneInputs 는 그 키에서 처음 laneInputs 를 가진 이벤트의 것이다.

대상: laneInputs 가 있는 라운드. lane·변형(t 대상만 / d 기준+대상)마다
  rounds     그 변형 키가 null 이 아닌 (라운드, lane) 수 — 분모. round 이벤트 수가 아니다
  hitAny     같은 lane·같은 키가 앞선 라운드에 있었다
  hitPass    같은 lane·같은 키의 앞선 라운드가 그 lane PASS 로 기록됐고, 그 기록이 지금 라운드보다 앞이다
             출처별로 나눈다: sameKind(같은 kind 의 재라운드) · commitToPr(commit 라운드 → pr 라운드 이월) · other.
             출처 판정에서 `all` 라운드는 commit 쪽으로 본다(all 분류는 commit 기록에만 쓰인다 — pf_ok_modes) —
             all↔commit 은 sameKind, all → pr 은 commitToPr 다
  hitWaived  hitPass 가 아니면서 같은 키의 앞선 라운드가 waived PASS(`laneDetail[lane].waived`)로만 기록됐다 —
             원래 판정이 WARNING 이라 캐시해도 되는 PASS 가 아니므로 hitPass 에 넣지 않는다
  추정 절감 = hitPass 합 / rounds 합 — 분모를 늘 같이 낸다.
  추정 절감 시간 = 결합된 라운드의 (라운드, lane) 중 record `evidence[lane].durSec` 가 있는 것만 모아
             hitPass 인 쌍의 durSec 합 / 전체 쌍의 durSec 합. durSec 는 에이전트 lane 이면 그 lane 전사들의
             첫~마지막 도구 호출(판정 출력 제외) 사이라 첫 호출 전과 마지막 호출 뒤의 모델 시간은 빠지고 재시도
             전사 사이 공백은 들어간다. 결정론 test-runner(run-tests)면 테스트 실행의 벽시계 시간이다.
             한 라운드에 기록이 여럿 결합되면 처음 것만 쓴다.
             durSec 가 있는 record 가 하나도 없으면(필드 전 로그) 0% 가 아니라 계산 불가라고 낸다.

실제 재사용(DECISIONS.md 2026-12-03 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」): 위 hitPass 는 "같은 키면 다시 쓸 수 있었다" 는
  추정이고, 아래는 엔진이 실제로 한 일이다.
  testsReuse          prepare 가 남긴 `event=tests-reuse` 를 분류 runNonce 로 한 번씩 센다 — kind 별 used / notUsed(사유별).
                      PR 게이트의 적중률 = pr.used / (pr.used + pr.notUsed 합)
  recordsTestsReused  기록된 record 중 `testsVia == "run-tests-reuse"`(재사용 증거로 기록) 수. testsVia 별 수는 recordsTestsVia
  reviewReuse         같은 셈을 `event=review-reuse`(code-reviewer 재사용 판정, DECISIONS.md 2026-12-03 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」)로 낸다.
  recordsReviewReused 기록된 record 중 `reviewVia == "review-reuse"` 수

PASS 결합 규칙 (record 이벤트에는 라운드를 가리키는 키가 없다):
  record 이벤트(`event=record, outcome=recorded`)의 `laneDetail[lane].status == "PASS"` 를 그 record 와 같은
  repo+branch 에서, record 의 kind 를 받는 분류 모드(lib.sh `pf_ok_modes` 출력 — commit 은 `all commit`,
  pr 은 `pr`) 중 어느 것이든 **record 직전의 마지막 round 이벤트가 속한 라운드**(laneInputs 유무와 무관)의
  PASS 로 본다. round 의 kind 는 분류 모드라 `all` 일 수 있고 receipt.sh 는 그 기록을 kind=commit 으로 남기므로,
  record 의 kind 하나로만 찾으면 `all` 라운드를 못 찾는다. 모드 집합은 이 스크립트에 적지 않고 같은 디렉터리의
  lib.sh 를 source 해 얻는다(못 얻으면 rc=2).
  합쳐진 재분류 이벤트가 직전이면 그 이벤트가 합쳐진 라운드다.
  record 의 `classificationId` 는 branch+contentDigest 라 한 라운드를 가리키지 못한다 — PR 모드에서 본문만 고친
  라운드들이 같은 값을 갖는다. 그래서 결합 키로 쓰지 않고 대조에만 쓴다: 직전 라운드와 값이 다르면 결합하지 않고
  joinMismatch 로 센다. 직전 라운드가 없으면 joinMissing 이다.
  "직전" 은 로그의 줄 순서다(append-only). ts 는 초 단위라 같은 초의 round·record 를 가르지 못한다.
"""
import argparse
import collections
import datetime
import json
import os
import subprocess
import sys

FIXTURE_PREFIXES = ('/private/var/folders/', '/var/folders/')
VARIANTS = ('t', 'd')


def _args(argv):
    ap = argparse.ArgumentParser(description='lane 캐시 적중률 측정 (관측 로그 round.laneInputs)')
    ap.add_argument('--log', default=os.environ.get('PF_LOG') or os.path.expanduser('~/.claude/preflight-log.jsonl'))
    ap.add_argument('--since', help='YYYY-MM-DD (로컬 시각 0시부터)')
    ap.add_argument('--include-fixtures', action='store_true')
    ap.add_argument('--json', action='store_true')
    return ap.parse_args(argv)


def _since_ts(s):
    if not s:
        return None
    try:
        d = datetime.datetime.strptime(s, '%Y-%m-%d')
    except ValueError:
        print(f'--since 는 YYYY-MM-DD 다: {s}', file=sys.stderr)
        sys.exit(2)
    return int(d.timestamp())


LIB_SH = os.path.join(os.path.dirname(os.path.realpath(__file__)), 'lib.sh')


def _ok_modes_from_lib(kind):
    """record kind 를 받는 분류 모드 집합 — 정본은 lib.sh `pf_ok_modes`. 여기 다시 적지 않는다."""
    p = subprocess.run(['bash', '-c', '. "$1" && pf_ok_modes "$2"', '_', LIB_SH, str(kind)],
                       capture_output=True, text=True)
    modes = tuple(p.stdout.split())
    if p.returncode != 0 or not modes:
        raise RuntimeError(f'pf_ok_modes {kind!r} 를 못 얻었다 ({LIB_SH}, rc={p.returncode}): {p.stderr.strip()[:200]}')
    return modes


def _side(kind):
    """hitPass 출처 판정용 — `all` 분류는 commit 기록에만 쓰이므로 commit 쪽으로 본다."""
    return 'commit' if kind == 'all' else kind


def _is_fixture(repo):
    return isinstance(repo, str) and repo.startswith(FIXTURE_PREFIXES)


# 재사용 판정 이벤트 → 셈 이름 접두사. tests-reuse 는 test-runner(#58), review-reuse 는 code-reviewer
REUSE_EVENTS = {'tests-reuse': 'testsReuse', 'review-reuse': 'reviewReuse'}


def measure(lines, since=None, include_fixtures=False, ok_modes=_ok_modes_from_lib):
    stats = collections.defaultdict(lambda: {v: {'rounds': 0, 'hitAny': 0, 'hitPass': 0, 'hitWaived': 0,
                                                 'hitPassBy': collections.Counter(),
                                                 'durPairs': 0, 'durSec': 0, 'hitPassSec': 0} for v in VARIANTS})
    errors = collections.Counter()
    seen = set()                                  # (lane, variant, key)
    passed = collections.defaultdict(set)         # (lane, variant, key) -> {round kind}
    waived = set()                                # (lane, variant, key) — waived PASS 로 기록된 키
    last_round = {}                               # (repo, branch, 분류 모드) -> (줄 순번, 라운드 대표 이벤트)
    modes_of = {}                                 # record kind -> 받는 분류 모드 (pf_ok_modes 캐시)
    canon = {}                                    # (repo, branch, kind, roundDigest) -> 라운드(대표 이벤트)
    counted = set()                               # laneInputs 를 이미 센 라운드 키
    pairs = collections.defaultdict(dict)         # 라운드 키 -> {(lane, variant): hitPass 여부} — 시간 가중용
    timed = set()                                 # durSec 를 이미 더한 라운드 키
    n = collections.Counter()
    # 재사용 판정 — 이벤트(tests-reuse · review-reuse)마다 kind -> {used, notUsed}. 같은 분류(runNonce)의 판정은 이벤트마다 한 번만 센다
    reuse = {x: collections.defaultdict(lambda: {'used': 0, 'notUsed': collections.Counter()}) for x in REUSE_EVENTS}
    reuse_seen = set()                            # (이벤트, 분류 runNonce)
    review_via = collections.Counter()            # record 의 reviewVia
    tests_via = collections.Counter()             # record 의 testsVia
    for raw in lines:
        if not raw.strip():
            continue
        try:
            e = json.loads(raw)
        except ValueError:
            n['badLines'] += 1
            continue
        if not isinstance(e, dict):
            n['badLines'] += 1
            continue
        if since is not None and (e.get('ts') or 0) < since:
            continue
        if not include_fixtures and _is_fixture(e.get('repo')):
            if e.get('event') in ('round', 'record'):
                n['fixtureSkipped'] += 1
            continue
        ev = e.get('event')
        if ev in REUSE_EVENTS:
            cname = REUSE_EVENTS[ev] + 'Events'
            rn = (ev, e.get('runNonce') or ('event', n[cname]))
            n[cname] += 1
            if rn in reuse_seen:
                continue
            reuse_seen.add(rn)
            r_ = reuse[ev][str(e.get('kind'))]
            if e.get('outcome') == 'used':
                r_['used'] += 1
            else:
                r_['notUsed'][str(e.get('reason'))] += 1
            continue
        if ev == 'round':
            n['roundEvents'] += 1
            rk = (e.get('repo'), e.get('branch'), e.get('kind'), e.get('roundDigest') or ('event', n['roundEvents']))
            if rk in canon:
                n['mergedEvents'] += 1
                if not isinstance(canon[rk].get('laneInputs'), dict) and isinstance(e.get('laneInputs'), dict):
                    canon[rk] = e
            else:
                n['rounds'] += 1
                canon[rk] = e
            r = canon[rk]
            last_round[rk[:3]] = (n['roundEvents'], r, rk)
            li = r.get('laneInputs')
            if not isinstance(li, dict) or rk in counted:
                continue
            counted.add(rk)
            n['roundsWithLaneInputs'] += 1
            for lane, rec in li.items():
                if not isinstance(rec, dict):
                    continue
                if rec.get('error'):
                    errors[lane] += 1
                    continue
                for v in VARIANTS:
                    k = rec.get(v)
                    if not k:
                        continue
                    s = stats[lane][v]
                    s['rounds'] += 1
                    key = (lane, v, k)
                    if key in seen:
                        s['hitAny'] += 1
                    kinds = passed.get(key)
                    pairs[rk][(lane, v)] = bool(kinds)
                    if kinds:
                        s['hitPass'] += 1
                        kind = _side(e.get('kind'))
                        src = ('sameKind' if kind in kinds
                               else 'commitToPr' if kind == 'pr' and 'commit' in kinds else 'other')
                        s['hitPassBy'][src] += 1
                    elif key in waived:
                        s['hitWaived'] += 1
                    seen.add(key)
        elif ev == 'record' and e.get('outcome') == 'recorded':
            n['records'] += 1
            if e.get('testsVia'):
                tests_via[str(e['testsVia'])] += 1
            if e.get('reviewVia'):
                review_via[str(e['reviewVia'])] += 1
            ev_ = e.get('evidence') if isinstance(e.get('evidence'), dict) else {}
            if any(_dur(x) is not None for x in ev_.values()):
                n['recordsWithDurSec'] += 1
            kind = e.get('kind')
            if kind not in modes_of:
                modes_of[kind] = ok_modes(kind)
            cands = [last_round[k] for k in ((e.get('repo'), e.get('branch'), m) for m in modes_of[kind])
                     if k in last_round]
            best = max(cands, key=lambda c: c[0]) if cands else None
            r, rk = (best[1], best[2]) if best else (None, None)
            if r is None:
                n['joinMissing'] += 1
                continue
            if e.get('classificationId') and r.get('classificationId') and e['classificationId'] != r['classificationId']:
                n['joinMismatch'] += 1
                continue
            li = r.get('laneInputs')
            if not isinstance(li, dict):
                continue
            n['recordsJoined'] += 1
            if rk not in timed:
                timed.add(rk)
                for (lane, v), hit in pairs.get(rk, {}).items():
                    d = _dur(ev_.get(lane))
                    if d is None:
                        continue
                    s = stats[lane][v]
                    s['durPairs'] += 1
                    s['durSec'] += d
                    if hit:
                        s['hitPassSec'] += d
            for lane, det in (e.get('laneDetail') or {}).items():
                if not (isinstance(det, dict) and det.get('status') == 'PASS'):
                    continue
                rec = li.get(lane)
                if not isinstance(rec, dict) or rec.get('error'):
                    continue
                for v in VARIANTS:
                    if rec.get(v):
                        if det.get('waived'):
                            waived.add((lane, v, rec[v]))
                        else:
                            passed[(lane, v, rec[v])].add(_side(r.get('kind')))
    lanes = {}
    tot = {v: {'rounds': 0, 'hitAny': 0, 'hitPass': 0, 'hitWaived': 0, 'hitPassBy': collections.Counter(),
               'durPairs': 0, 'durSec': 0, 'hitPassSec': 0} for v in VARIANTS}
    for lane in sorted(stats):
        lanes[lane] = {}
        for v in VARIANTS:
            s = stats[lane][v]
            lanes[lane][v] = {**s, 'hitPassBy': dict(s['hitPassBy'])}
            for f in ('rounds', 'hitAny', 'hitPass', 'hitWaived', 'durPairs', 'durSec', 'hitPassSec'):
                tot[v][f] += s[f]
            tot[v]['hitPassBy'].update(s['hitPassBy'])
    savings = {v: {'hitPass': tot[v]['hitPass'], 'denominator': tot[v]['rounds'],
                   'ratio': (tot[v]['hitPass'] / tot[v]['rounds']) if tot[v]['rounds'] else None} for v in VARIANTS}
    timed_ok = bool(n['recordsWithDurSec'])
    time_savings = {v: {'hitPassSec': tot[v]['hitPassSec'], 'denominatorSec': tot[v]['durSec'], 'pairs': tot[v]['durPairs'],
                        'ratio': (tot[v]['hitPassSec'] / tot[v]['durSec']) if tot[v]['durSec'] else None}
                    for v in VARIANTS} if timed_ok else None
    def _reuse_out(ev):
        return {k: {'used': v['used'], 'notUsed': dict(v['notUsed']), 'decisions': v['used'] + sum(v['notUsed'].values())}
                for k, v in sorted(reuse[ev].items())}
    return {'counts': dict(n), 'lanes': lanes, 'testsReuse': _reuse_out('tests-reuse'),
            'recordsTestsReused': tests_via.get('run-tests-reuse', 0), 'recordsTestsVia': dict(tests_via),
            'reviewReuse': _reuse_out('review-reuse'), 'recordsReviewReused': review_via.get('review-reuse', 0),
            'total': {v: {**tot[v], 'hitPassBy': dict(tot[v]['hitPassBy'])} for v in VARIANTS},
            'estimatedSavings': savings, 'estimatedTimeSavings': time_savings, 'laneErrors': dict(errors)}


def _dur(x):
    """record evidence[lane] 의 durSec — 정수(불린 제외)이고 0 이상일 때만."""
    d = x.get('durSec') if isinstance(x, dict) else None
    return d if isinstance(d, int) and not isinstance(d, bool) and d >= 0 else None


def _fmt_ratio(a, b):
    return f'{a}/{b}' + (f' ({100 * a / b:.1f}%)' if b else ' (-)')


def report(res):
    c = res['counts']
    out = [f"round 이벤트 {c.get('roundEvents', 0)} (재분류로 합침 {c.get('mergedEvents', 0)}) · 라운드 {c.get('rounds', 0)} · laneInputs 있는 라운드 {c.get('roundsWithLaneInputs', 0)} · "
           f"record {c.get('records', 0)} (durSec 있음 {c.get('recordsWithDurSec', 0)}, 결합 {c.get('recordsJoined', 0)}, 직전 라운드 없음 {c.get('joinMissing', 0)}, "
           f"classificationId 불일치 {c.get('joinMismatch', 0)}) · 픽스처 제외 {c.get('fixtureSkipped', 0)} · "
           f"깨진 줄 {c.get('badLines', 0)}"]
    for k, v in (res.get('testsReuse') or {}).items():
        out.append(f"test-runner 재사용({k}) = used {_fmt_ratio(v['used'], v['decisions'])} · 안 쓴 사유 "
                   + (', '.join(f'{r} {x}' for r, x in sorted(v['notUsed'].items())) or '없음'))
    if res.get('recordsTestsVia'):
        out.append(f"재사용 증거로 기록된 record {res['recordsTestsReused']} · testsVia 별 "
                   + ', '.join(f'{k} {v}' for k, v in sorted(res['recordsTestsVia'].items())))
    for k, v in (res.get('reviewReuse') or {}).items():
        out.append(f"code-reviewer 재사용({k}) = used {_fmt_ratio(v['used'], v['decisions'])} · 안 쓴 사유 "
                   + (', '.join(f'{r} {x}' for r, x in sorted(v['notUsed'].items())) or '없음'))
    if res.get('recordsReviewReused'):
        out.append(f"리뷰 재사용으로 기록된 record {res['recordsReviewReused']}")
    if not c.get('roundsWithLaneInputs'):
        out.append('laneInputs 있는 라운드 0 — 셀 것이 없다')
        return '\n'.join(out)
    out.append('lane                  변형  라운드  hitAny        hitPass       (sameKind/commitToPr/other)  hitWaived  hitPass초/durSec초')
    for lane, vs in res['lanes'].items():
        for v in VARIANTS:
            s = vs[v]
            b = s['hitPassBy']
            out.append(f"{lane:<21} {v:<4} {s['rounds']:>6}  {_fmt_ratio(s['hitAny'], s['rounds']):<13} "
                       f"{_fmt_ratio(s['hitPass'], s['rounds']):<13} "
                       f"({b.get('sameKind', 0)}/{b.get('commitToPr', 0)}/{b.get('other', 0)})  {s['hitWaived']:<9}  "
                       + (_fmt_ratio(s['hitPassSec'], s['durSec']) if res['estimatedTimeSavings'] is not None else '-'))
    for v in VARIANTS:
        sv = res['estimatedSavings'][v]
        out.append(f"추정 절감({v}) = hitPass (라운드, lane) / non-null (라운드, lane) = {_fmt_ratio(sv['hitPass'], sv['denominator'])}")
    ts = res['estimatedTimeSavings']
    if ts is None:
        out.append('추정 절감 시간 — 계산 불가: durSec 있는 record 0 (record evidence 에 durSec 가 생기기 전 로그)')
    else:
        for v in VARIANTS:
            sv = ts[v]
            out.append(f"추정 절감 시간({v}) = {_fmt_ratio(sv['hitPassSec'], sv['denominatorSec']).replace('/', ' / ', 1)} · durSec 있는 (라운드, lane) {sv['pairs']}")
    if res['laneErrors']:
        out.append('계산 실패 lane: ' + ', '.join(f'{k} {v}' for k, v in sorted(res['laneErrors'].items())))
    return '\n'.join(out)


def main(argv=None):
    a = _args(argv)
    try:
        f = open(os.path.expanduser(a.log), encoding='utf-8', errors='surrogateescape')
    except OSError as e:
        print(f'로그를 못 읽었다: {a.log} ({e})', file=sys.stderr)
        return 1
    with f:
        try:
            res = measure(f, _since_ts(a.since), a.include_fixtures)
        except RuntimeError as e:
            print(f'집계 실패: {e}', file=sys.stderr)
            return 2
    res['log'] = a.log
    res['since'] = a.since
    print(json.dumps(res, ensure_ascii=False, indent=2) if a.json else report(res))
    return 0


if __name__ == '__main__':
    sys.exit(main())
