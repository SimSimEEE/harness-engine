#!/bin/bash
# preflight deny-terms — 프로필의 금지어 목록이 변경에 들어갔는지 고정 문자열로 본다(결정론, LLM 호출 없음).
#
# 분류기(classify.sh)가 프로필의 deny-terms 조정이 있을 때 부르고, 기록 단계(receipt.sh record)가 같은 대상으로 다시 부른다.
# 검사 단계(lane)가 아니다 — 걸리면 prepare 가 precheck-failed 로, record 가 거부로 멈춘다. 근거는 DECISIONS.md
# 「프로필 조정 deny-terms — 공개 레포 금지어 검사」.
#
# usage: deny-terms.sh <dir> commit|pr --terms <목록 파일> [--from <rev>] [--body-file <파일>] [--msg-file <파일>]
#   commit : HEAD 대 인덱스의 추가 줄(HEAD 가 없으면 빈 트리 대 인덱스) + 추가된 경로 + --msg-file 내용.
#   pr     : <from>..HEAD 의 추가 줄 + 추가된 경로 + 범위의 커밋 메시지 전부 + --body-file 내용.
#            범위의 머지 아닌 커밋마다(첫 부모 대비) 추가 줄·추가 경로도 본다 — 중간 커밋에서 넣었다 지운 줄도 공개 이력에 남는다.
#            최종 차이에서 이미 걸린 (파일, 목록 줄)은 커밋별로 다시 싣지 않는다. 나머지는 커밋·줄마다 싣는다.
#            --from 이 없으면 secret-scan.sh 와 같은 규칙으로 base 를 해석한다(CONTRACT: pr-base-resolve-rule).
#   --body-file·--msg-file 은 모드와 무관하게 주면 본다.
#   경로는 --no-renames 기준 추가(A)된 것 — 이름이 바뀐 파일은 새 경로의 추가로 잡힌다.
#   내용은 .gitattributes(-diff·binary)와 무관하게 --text 로 본다. 추가 줄에 NUL 이 든 파일(바이너리·UTF-16 등 검사할 수 없는 내용)은
#   막는다 — hit {where:'binary', file, term:null} 하나를 싣고 그 파일의 줄 검사는 하지 않는다.
# usage: deny-terms.sh --terms-info <목록 파일>
#   목록 파일만 검증한다. stdout {termsSha256, termCount}, 틀리면 exit 3 과 stderr 사유(줄 번호만 — 금지어는 내지 않는다).
#   classify.sh 프로필 적재기가 부른다 — 목록 형식의 정본은 이 파일 하나다(CONTRACT: deny-terms-parse-is-one-function).
#
# 목록 형식: UTF-8 텍스트, 한 줄에 금지어 하나. 앞뒤 공백 제거, 빈 줄·`#` 로 시작하는 줄은 무시.
#   고정 문자열, NFC 정규화 뒤 대소문자 무시(casefold) 부분 일치 — 비교 양쪽이 같은 norm() 을 지난다. 금지어는 2자 이상, 유효 금지어 0개면 틀린 목록이다.
#
# stdout: {status: CLEAN|HITS|SCAN_ERROR, termsSha256, termCount, range, hits:[{where, file?, line?, commit?, term}], hitsTruncated?, reason?}
#   where: line(추가 줄) · path(추가된 경로) · binary(검사할 수 없는 내용, term null) ·
#          commit-line·commit-path·commit-binary(pr: 지금 트리에는 없고 범위의 커밋에만 있는 것, commit 에 sha7) · commit-msg(범위의 커밋 메시지) · body(--body-file) · msg(--msg-file)
#   term 은 목록 파일의 **줄 번호**다. **금지어 문자열·일치한 줄 내용은 어디에도 내지 않는다** — 이 출력은 분류 JSON·lane
#   프롬프트·로그로 가고 공개 레포 PR 본문으로 옮겨질 수 있다. 파일 경로에 금지어가 들어 있으면 그 자리를 ⟨줄 번호⟩ 로 가린다.
#   같은 입력이면 같은 출력이다(정렬, 시각·난수 없음). hits 상한 200.
# exit: 0 결과를 냈다(SCAN_ERROR 포함) · 2 사용법 오류 · 3 (--terms-info) 틀린 목록
set -uo pipefail

usage="usage: deny-terms.sh <dir> commit|pr --terms <목록 파일> [--from <rev>] [--body-file <파일>] [--msg-file <파일>] | deny-terms.sh --terms-info <목록 파일>"
info=''; dir=''; mode=''
if [ "${1:-}" = --terms-info ]; then
    [ $# -eq 2 ] && [ -n "$2" ] || { echo "$usage" >&2; exit 2; }
    info="$2"
else
    dir="${1:-}"; mode="${2:-}"
    [ -n "$dir" ] && [ -n "$mode" ] || { echo "$usage" >&2; exit 2; }
    case "$mode" in commit|pr) ;; *) echo "mode 는 commit|pr 이다: $mode" >&2; exit 2 ;; esac
    shift 2
fi
terms=''; from=''; body=''; msg=''
if [ -z "$info" ]; then
    while [ $# -gt 0 ]; do
        case "$1" in
            --terms) [ $# -ge 2 ] && [ -n "$2" ] || { echo "--terms 에 값이 없다" >&2; exit 2; }; terms="$2"; shift 2 ;;
            --from) [ $# -ge 2 ] && [ -n "$2" ] || { echo "--from 에 값이 없다" >&2; exit 2; }; from="$2"; shift 2 ;;
            --body-file) [ $# -ge 2 ] && [ -n "$2" ] || { echo "--body-file 에 값이 없다" >&2; exit 2; }; body="$2"; shift 2 ;;
            --msg-file) [ $# -ge 2 ] && [ -n "$2" ] || { echo "--msg-file 에 값이 없다" >&2; exit 2; }; msg="$2"; shift 2 ;;
            *) echo "알 수 없는 인자: $1 — $usage" >&2; exit 2 ;;
        esac
    done
    [ -n "$terms" ] || { echo "--terms 가 없다 — $usage" >&2; exit 2; }
fi

# -I: 대상 레포의 파일이 import 경로에 끼지 않게 한다. 인자는 환경으로 넘긴다.
DT_INFO="$info" DT_DIR="$dir" DT_MODE="$mode" DT_TERMS="$terms" DT_FROM="$from" DT_BODY="$body" DT_MSG="$msg" \
python3 -I - <<'PY'
import hashlib, json, os, re, subprocess, sys, unicodedata

EMPTY_TREE = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
HITS_CAP = 200
# pr 커밋별 검사 상한 — 넘으면 SCAN_ERROR(막는 쪽). 254커밋에 약 10초였고, 기록 단계는 120초에 끊는다.
#  DT_PER_COMMIT_CAP 은 시험용이다 — 올리면 느려질 뿐이고 내리면 더 일찍 막는다.
PER_COMMIT_CAP = int(os.environ.get('DT_PER_COMMIT_CAP') or 500)
_DEC = {'encoding': 'utf-8', 'errors': 'surrogateescape'}
WHERE_ORDER = {'path': 0, 'binary': 1, 'line': 2, 'commit-path': 3, 'commit-binary': 4, 'commit-line': 5, 'commit-msg': 6, 'msg': 7, 'body': 8}

def out(obj):
    # CONTRACT: json-out-is-one-function — 정본은 lib.sh.
    s = json.dumps(obj, ensure_ascii=False, sort_keys=True)
    try:
        s.encode('utf-8')
    except UnicodeEncodeError:
        s = json.dumps(obj, ensure_ascii=True, sort_keys=True)
    print(s)

# 비교 정규화는 이 함수 하나다 — NFC 뒤 casefold. 금지어 적재·줄·경로·커밋 메시지·body·msg 비교·경로 가림이 모두 지난다.
#  NFC 로 적은 한글 금지어가 NFD 한글(macOS 파일명·붙여넣기)과 일치하지 않던 것을 막는다.
def norm(s):
    return unicodedata.normalize('NFC', s).casefold()

# CONTRACT: deny-terms-parse-is-one-function — 목록 형식의 정본. classify.sh 적재기는 --terms-info 로 이 함수를 부른다.
def load_terms(path):
    """(sha256, [(줄 번호, casefold 금지어)]). 틀리면 ValueError — 사유에 금지어를 싣지 않는다(줄 번호만)."""
    with open(path, 'rb') as fh:
        raw = fh.read()
    try:
        text = raw.decode('utf-8-sig')
    except UnicodeDecodeError as e:
        raise ValueError(f'UTF-8 이 아니다 ({e.start} 바이트째)')
    terms = []
    for n, line in enumerate(text.splitlines(), 1):
        s = line.strip()
        if not s or s.startswith('#'):
            continue
        if len(s) < 2:
            raise ValueError(f'{n}번째 줄의 금지어가 2자 미만이다')
        terms.append((n, norm(s)))
    if not terms:
        raise ValueError('유효 금지어가 0개다(빈 줄·# 줄만 있다)')
    return hashlib.sha256(raw).hexdigest(), terms

if os.environ.get('DT_INFO'):
    try:
        sha, terms = load_terms(os.environ['DT_INFO'])
    except OSError as e:
        print(f'금지어 목록을 읽지 못했다 ({type(e).__name__})', file=sys.stderr)
        sys.exit(3)
    except ValueError as e:
        print(f'금지어 목록이 틀렸다 — {e}', file=sys.stderr)
        sys.exit(3)
    out({'termsSha256': sha, 'termCount': len(terms)})
    sys.exit(0)

DIR = os.environ['DT_DIR']; MODE = os.environ['DT_MODE']
TERMS_SHA, TERMS = None, []

def mask(s):
    """경로·사유에 금지어가 들어 있으면 그 자리를 ⟨줄 번호⟩ 로 가린다. 가린 뒤에도 남으면 통째로 가린다."""
    if not isinstance(s, str) or not TERMS:
        return s
    full = '⟨가림:' + hashlib.sha256(s.encode('utf-8', 'surrogateescape')).hexdigest()[:12] + '⟩'
    if not any(t in norm(s) for _, t in TERMS):
        return s
    # 원문 위치로 가린다 — NFC 가 원문을 바꾸면(NFD 등) 위치가 어긋나므로 통째로 가린다(안전한 쪽).
    if unicodedata.normalize('NFC', s) != s:
        return full
    m = s
    for n, t in sorted(TERMS, key=lambda x: (-len(x[1]), x[0])):
        m = re.sub(re.escape(t), f'⟨{n}⟩', m, flags=re.IGNORECASE)
    if any(t in norm(m) for _, t in TERMS):
        return full
    return m

RANGE = {'from': None, 'to': None}
def fail(reason):
    """검사를 끝내지 못했다 — 판정이 서지 않으면 막는 쪽이다(prepare·record 가 SCAN_ERROR 를 거부로 읽는다)."""
    out({'status': 'SCAN_ERROR', 'reason': mask(reason)[:200], 'termsSha256': TERMS_SHA, 'termCount': len(TERMS),
         'range': RANGE, 'hits': []})
    sys.exit(0)

def git(*a):
    # 경로를 넘기는 곳은 파일별 내용 diff 하나이고 `:(top,literal)` 매직으로 넘긴다 — 전역 --literal-pathspecs 는 매직을 끄므로 쓰지 않는다.
    p = subprocess.run(['git', '-C', DIR, *a], capture_output=True, **_DEC)
    return p.returncode, p.stdout, p.stderr.strip()

try:
    TERMS_SHA, TERMS = load_terms(os.environ['DT_TERMS'])
except OSError as e:
    TERMS_SHA, TERMS = None, []
    fail(f'금지어 목록을 읽지 못했다 ({type(e).__name__})')
except ValueError as e:
    TERMS_SHA, TERMS = None, []
    fail(f'금지어 목록이 틀렸다 — {e}')

# <dir> 이 하위 디렉터리여도 레포 루트에서 본다 — name-status 는 루트 기준 경로를 내는데 내용 diff 의 pathspec 은 cwd 기준이라
#  하위 디렉터리에서 부르면 내용이 비어 CLEAN 이 됐다. 루트를 못 구하면 SCAN_ERROR(막는 쪽)다.
_rc, _top, _se = git('rev-parse', '--show-toplevel')
if _rc != 0 or not _top.strip():
    fail(f'레포 루트를 구하지 못했다: {_se[:160]}')
DIR = _top.rstrip('\n')

def match(text):
    f = norm(text)
    return [n for n, t in TERMS if t in f]

hits = []
def hit(where, term, **kw):
    hits.append({'where': where, 'term': term, **{k: v for k, v in kw.items() if v is not None}})   # term 은 binary 만 None

# ── 범위. CONTRACT: pr-base-resolve-rule — classify.sh resolve_base · secret-scan.sh 와 같은 규칙이다
#  (origin/HEAD → origin/develop|master|main 의 merge-base, 못 구하면 빈 트리부터). 셋이 갈리면 기록 단계의 대조가 거부한다(막는 쪽).
rc, head, _ = git('rev-parse', '--verify', '-q', 'HEAD')
head = head.strip() if rc == 0 else ''
frm = ''
if MODE == 'commit':
    rng = ['--cached', head or EMPTY_TREE]
    RANGE = {'from': head or EMPTY_TREE, 'to': 'index'}
elif not head:
    rng = None
else:
    frm = os.environ.get('DT_FROM') or ''
    if not frm:
        _rc, ref, _ = git('symbolic-ref', '--quiet', 'refs/remotes/origin/HEAD')
        ref = ref.strip()
        base = ref[len('refs/remotes/'):] if _rc == 0 and ref.startswith('refs/remotes/') else ''
        if not base:
            for cand in ('origin/develop', 'origin/master', 'origin/main'):
                if git('rev-parse', '--verify', '--quiet', cand)[0] == 0:
                    base = cand; break
        if base:
            _rc, mb, _ = git('merge-base', base, 'HEAD')
            frm = mb.strip() if _rc == 0 else ''
        frm = frm or EMPTY_TREE
    rng = [frm, head]
    RANGE = {'from': frm, 'to': head}

# ── 변경 경로와 추가 줄
# scan(rng, commit) — rng 범위의 추가 경로·추가 줄을 본다. commit 이 있으면 그 커밋 하나의 변경이고 hit 에 commit(sha7)을 단다.
#  final 은 최종 차이에서 걸린 (where 종류, 파일, 목록 줄) — 그 파일·금지어는 지금 트리에서 고치면 되므로 커밋별로 다시 싣지 않는다.
#  지금 트리에 없는 자리는 커밋마다·줄마다 싣는다 — 이력을 다시 쓰기 전에 고칠 자리가 한 번에 보여야 한다.
final = set()
def scan(rng, commit=None):
    rc, so, se = git('diff', '--no-renames', '--name-status', '-z', *rng)
    if rc != 0:
        fail(f'변경 목록을 구하지 못했다: {se[:160]}')
    parts = [x for x in so.split('\0')]
    changed = []
    i = 0
    while i + 1 < len(parts) and parts[i]:
        changed.append((parts[i][:1], parts[i + 1])); i += 2
    pre = 'commit-' if commit else ''
    def put(kind, n, path, **kw):
        key = (kind, mask(path), n)
        if commit and key in final:
            return
        if not commit:
            final.add(key)
        hit(pre + kind, n, file=mask(path), commit=commit, **kw)
    for st, path in sorted(changed, key=lambda x: x[1]):
        if st == 'A':
            for n in match(path):
                put('path', n, path)
        if st == 'D':
            continue
        # 파일마다 diff 를 따로 받는다 — 헤더를 파싱하지 않고 경로를 그대로 쓴다. 첫 `@@` 앞은 헤더, 뒤의 `+` 줄이 추가 줄이다.
        # --text: `* -diff`·`binary` 속성이나 NUL 때문에 `Binary files … differ` 만 나와 내용이 빠지는 길을 닫는다.
        rc, so, se = git('diff', '--no-ext-diff', '--no-color', '--no-renames', '--no-textconv', '--text', '-U0', *rng, '--', f':(top,literal){path}')
        if rc != 0:
            fail(f'diff 를 구하지 못했다: {se[:160]}')
        nln = 0; in_hunk = False; added = []
        HUNK = re.compile(r'^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@')
        for line in so.split('\n'):
            m = HUNK.match(line)
            if m:
                nln = int(m.group(1)); in_hunk = True
                continue
            if not in_hunk:
                continue
            if line.startswith('+'):
                added.append((nln, line[1:]))
                nln += 1
        if any('\0' in t for _, t in added):
            # 검사할 수 없는 내용 — 금지어가 들어 있는지 모르므로 막는 쪽이다.
            put('binary', None, path)
            continue
        for ln, t in added:
            for n in match(t):
                put('line', n, path, line=ln)

if rng is not None:
    scan(rng)

# ── 범위의 커밋마다(pr). CONTRACT: deny-terms-pr-per-commit
#  최종 차이만 보면 한 커밋에서 넣고 다음 커밋에서 지운 줄이 빠진다 — 머지 커밋으로 합치면 그 줄은 공개 이력에 그대로 남는다.
#  머지 커밋은 건너뛴다(base 쪽에서 들어온 내용은 이미 base 에 있다). 각 커밋은 첫 부모(뿌리 커밋은 빈 트리)와 비교한다.
if MODE == 'pr' and head:
    rc, so, se = git('rev-list', '--no-merges', '--reverse', *([f'{frm}..HEAD'] if frm != EMPTY_TREE else ['HEAD']))
    if rc != 0:
        fail(f'범위의 커밋 목록을 구하지 못했다: {se[:160]}')
    shas = so.split()
    if len(shas) > PER_COMMIT_CAP:
        # 시간 초과로 기록 단계에서 막히는 것보다 지금 이유를 말하고 막는다. base 를 못 구해 빈 트리부터 훑는 경우가 대표다.
        fail(f'범위의 커밋이 {len(shas)}개로 커밋별 검사 상한({PER_COMMIT_CAP})을 넘는다 — --from 으로 범위를 좁히거나 base 브랜치를 가져와라')
    for sha in shas:
        _rc, par, _ = git('rev-parse', '--verify', '-q', f'{sha}^1')
        scan([par.strip() if _rc == 0 and par.strip() else EMPTY_TREE, sha], commit=sha[:7])

# ── 커밋 메시지(pr)
if MODE == 'pr' and head:
    rc, so, se = git('log', '-z', '--format=%H%n%B', *([f'{frm}..HEAD'] if frm != EMPTY_TREE else ['HEAD']))
    if rc != 0:
        fail(f'커밋 메시지를 읽지 못했다: {se[:160]}')
    for rec in so.split('\0'):
        if not rec.strip():
            continue
        sha, _, msgtext = rec.partition('\n')
        for ln, text in enumerate(msgtext.split('\n'), 1):
            for n in match(text):
                hit('commit-msg', n, commit=sha.strip()[:7], line=ln)

# ── 본문·메시지 초안
for where, env in (('body', 'DT_BODY'), ('msg', 'DT_MSG')):
    p = os.environ.get(env) or ''
    if not p:
        continue
    try:
        with open(p, 'rb') as fh:
            text = fh.read().decode('utf-8', 'surrogateescape')
    except OSError as e:
        fail(f'{"--body-file" if where == "body" else "--msg-file"} 을 읽지 못했다 ({type(e).__name__})')
    for ln, t in enumerate(text.split('\n'), 1):
        for n in match(t):
            hit(where, n, line=ln)

hits.sort(key=lambda h: (WHERE_ORDER[h['where']], h.get('file', ''), h.get('commit', ''), h.get('line', 0), -1 if h['term'] is None else h['term']))
res = {'status': 'HITS' if hits else 'CLEAN', 'termsSha256': TERMS_SHA, 'termCount': len(TERMS), 'range': RANGE,
       'hits': hits[:HITS_CAP]}
if len(hits) > HITS_CAP:
    res['hitsTruncated'] = len(hits) - HITS_CAP
out(res)
PY
