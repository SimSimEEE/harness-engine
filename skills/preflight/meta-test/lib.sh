#!/bin/bash
# meta-test 공용 머리 — meta-test.sh 가 source 한다. 단독 실행하지 않는다.
# 설치본·워킹트리 대조값, 임시 디렉터리($T)와 로그 격리, 단언 헬퍼(ok·ng·_diag·_pytb·nocc), 공용 픽스처 레포($repo)를 만든다.
# MT_DIR(skills/preflight 의 실제 경로)과 MT_FILES(source 할 파일 목록)는 드라이버가 정하고, MT_ALL(그 파일들을 이은 사본)은 여기서 만든다.
: "${MT_DIR:?meta-test.sh 가 source 해야 한다}" "${MT_FILES:?meta-test.sh 가 source 해야 한다}"

# 이 스위트는 대부분 **설치본**($HOME/.claude)을 검사한다 — 훅과 스킬은 실제로 그것이 실행된다.
# lane 계약 검사만 레포 판($MT_DIR)이다. 둘이 갈리면 무엇을 검증했는지 알 수 없으므로 먼저 밝힌다.
# 경로 계산으로 레포를 추정하면 --copy 설치본에서 `$HOME/.claude` 를 레포로 착각해
# 자기 자신을 비교하고 늘 통과한다. git 이 답하게 한다.
_mt_repo="$(git -C "$MT_DIR" rev-parse --show-toplevel 2>/dev/null || echo '')"
_mt_drift=""
# **목록을 손으로 적지 않는다.** 이 가드 자체가 열거를 고치려고 쓴 것인데 5개만 적어
# preflight.js·lib.sh 를 빠뜨렸다. 대상은 git 이 답한다 — 파일이 늘어도 따라간다.
# config.json 과 .qa-endpoints.json 은 설치 시 생성되는 로컬 파일이라 제외한다.
if [ -n "$_mt_repo" ]; then
    # `-z` 로 받는다. 기본 출력은 비ASCII 경로를 따옴표+8진 이스케이프로 내놓고, 워드
    # 스플릿은 공백까지 가른다 — 둘 다 없는 파일로 읽혀 **가짜 drift** 를 만든다.
    # 오버레이(드라이버의 MT_OVERLAY)가 같은 경로를 가지면 설치본은 오버레이 것이다 — 그쪽과 비교한다.
    while IFS= read -r -d '' _f; do
        case "$_f" in *config.json|*.qa-endpoints.json) continue ;; esac
        _src="$_mt_repo/$_f"
        [ -n "${MT_OVERLAY:-}" ] && [ -e "$MT_OVERLAY/$_f" ] && _src="$MT_OVERLAY/$_f"
        [ -e "$HOME/.claude/$_f" ] || { _mt_drift="$_mt_drift $_f(없음)"; continue; }
        diff -q "$_src" "$HOME/.claude/$_f" >/dev/null 2>&1 || _mt_drift="$_mt_drift $_f"
    done < <(git -C "$_mt_repo" ls-files -z agents hooks skills 2>/dev/null)
    if [ -n "${MT_OVERLAY:-}" ] && git -C "$MT_OVERLAY" rev-parse --git-dir >/dev/null 2>&1; then
        while IFS= read -r -d '' _f; do
            [ -e "$HOME/.claude/$_f" ] || { _mt_drift="$_mt_drift $_f(없음)"; continue; }
            diff -q "$MT_OVERLAY/$_f" "$HOME/.claude/$_f" >/dev/null 2>&1 || _mt_drift="$_mt_drift $_f"
        done < <(git -C "$MT_OVERLAY" ls-files -z agents hooks skills 2>/dev/null)
    fi
fi
R="$HOME/.claude/skills/preflight/receipt.sh"
H="$HOME/.claude/hooks/preflight-gate.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# 파일 전체를 세는 형태 가드(출력 유무 판정·py.err 짝 등)는 이 사본을 센다 — 테스트가 여러 파일로 나뉘어도
# 한 파일만 세고 나머지를 놓치지 않게. 목록은 드라이버가 실제로 source 하는 파일 그대로다.
MT_ALL="$T/meta-test.all.sh"; cat "${MT_FILES[@]}" > "$MT_ALL"
# 스킬 문서 검사는 SKILL.md 한 파일이 아니라 SKILL.md + reference/*.md 를 본다 — 조건 목록·사유 코드·측정 도구 같은 상세는 reference/ 로 옮겨 있다
#  (SKILL.md 의 절차 줄은 그대로 SKILL.md 에 있어야 하는 검사 — 역할 분담 절·§ 3 — 는 SKILL.md 를 직접 본다).
#  skill_docs: 두 종류를 이은 임시 파일 경로를 낸다. 절을 잘라 보는 검사는 그 절이 있는 reference 파일을 직접 가리킨다
#  ($SKILL_REF/observability.md · workflow-args.md …).
SKILL_DIR="$HOME/.claude/skills/preflight"; SKILL_REF="$SKILL_DIR/reference"
SKILL_DOCS="$T/skill-docs.md"
{ cat "$SKILL_DIR/SKILL.md"; for _rf in "$SKILL_REF"/*.md; do [ -e "$_rf" ] && { echo; cat "$_rf"; }; done; } > "$SKILL_DOCS" 2>/dev/null
skill_docs() { printf '%s' "$SKILL_DOCS"; }
# CONTRACT: suite-log-isolated
# 스위트 **전체**를 실 로그에서 격리한다. 개별 단언이 자기 PF_LOG 를 지정하는 것은 그대로 동작한다.
# 줄마다 붙이는 방식은 절 안에서 절반만 적용돼 fixture 이벤트가 실 로그에 쌓였다 (실측 47/436).
export PF_LOG="$T/pf.jsonl"
# 옛 test-runner 스위치 PF_TESTS 는 없어졌고, 환경에 남아 있으면 분류가 exit 2 로 멈춘다(classify.sh CONTRACT no-tests-mode-switch).
#  호출 셸에 남은 값이 스위트 전체의 분류를 멈추지 않게 지운다 — 그 거부 자체는 tests-wire.sh TW1 이 따로 본다.
unset PF_TESTS
# PR 사전 검사(preflight-run.sh precheck_gate)는 스위트 전체에서 끈다 — 다른 절의 PR 픽스처는 커밋 제목·계획 QA 기록을 사전 검사에 맞춰 만들지 않았고,
#  그 절들이 보는 것은 사전 검사 뒤의 경로다. 끈 상태가 이전 동작 그대로라는 것과 켠 동작은 meta-test/pr-precheck.sh 가 본다(그 파일이 켠다).
export PF_PRECHECK=0
# vault 대기 목록도 같다 — PR 게이트 기록이 등록 레포의 드리프트를 ~/.claude/vault-queue 에 적재한다.
export PF_VAULT_QUEUE_DIR="$T/vault-queue"
pass=0; fail=0
ok(){ printf "  ✅ %s\n" "$1"; pass=$((pass+1)); }
ng(){ printf "  ❌ %s\n     기대: %s\n" "$1" "$2"; fail=$((fail+1)); }
# 진단 파일의 끝 두 줄을 ` — <내용>` 으로 낸다. 비었으면 아무것도 내지 않는다.
# 공백만 남는 경우까지 턴다 — `tr` 뒤에는 개행뿐인 stderr 가 공백 문자열이 되어 truthy 다.
_diag() { local e; e=$(tail -2 "$1" 2>/dev/null | tr -s '[:space:]' ' '); e=${e# }; e=${e% }
          printf '%s' "${e:+ — $e}"; }
# python 프로브의 stderr 는 버리지 않고 "$T/py.err" 로 받는다 (#4). 앞단 명령이 있으면 그 stderr 도
# 같은 파일이다 — 앞단이 `>` 로 비우고 python 은 `>>` 로 붙인다. 앞단이 죽어 python 이 빈 입력에
# JSONDecodeError 를 내도 원인이 같은 파일에 남는다. 판정 값에는 섞지 않는다.
#   · 참·거짓을 종료코드로 내는 자리는 거짓과 사망이 둘 다 exit 1 이라 실패 메시지에 `_diag` 를 싣는다.
#   · 값을 내는 자리는 뒤에 `_pytb $LINENO` 를 둔다 — 죽었을 때만(Traceback) 부른 파일(skills/preflight 기준)·줄 번호와 원인을
#     stderr 로 낸다. 종료코드는 그대로 돌려준다.
_pytb(){ local rc=$?; grep -q '^Traceback' "$T/py.err" 2>/dev/null \
  && printf '     ⚠️  python 프로브가 죽었다 (%s:%s)%s\n' "${BASH_SOURCE[1]#"$MT_DIR"/}" "$1" "$(_diag "$T/py.err")" >&2; return $rc; }

# CONTRACT: structural-guards-count-occurrences
# **소스 토큰을 세는 구조 가드는 출현 횟수를 센다.** `grep -c` 는 매칭된 **라인 수**라 한 줄에
# 둘이 오면 하나로 세고, 정확한 개수를 요구하는 가드는 그 순간 초록인 채 폴백·계약이 빠진
# 자리를 통과시킨다. 실패 메시지가 "N 곳" 이라고 적는 것도 라인 수면 거짓이다.
# 줄 전체 주석은 제외한다(`#` 와 `//` 둘 다). JS 계열(.js .cjs .mjs .jsx .ts .tsx)은 **줄 머리에서
# 열리는 블록 주석**(`/*` 로 시작하는 줄부터 `*/` 까지, JSDoc 포함)도 제외한다 — 확장자로만 정한다.
# 셸·md 는 줄 머리 `*` 가 실제 코드·목록일 수 있어(`*) …;;` case 패턴, `*.md` 글롭) 블록 주석을
# 따로 걸러내지 않는다. **행말 주석, 문자열 안의 언급, 줄 중간에서 열리는 `/* … */`, JS 아닌 파일의
# 블록 주석은 그대로 세어지고, 그 방향은 가드 형태마다 다르다** — 한쪽으로 뭉개 적지 마라:
#   · 정확한 개수·`0` 을 요구하는 자리 → 과다계수는 거짓 실패다 (fail-closed).
#   · `-ge N` 자리 → 과다계수가 **통과시킨다** (fail-open). 임계에 딱 걸려 있으면 진짜 호출부
#     하나가 빠진 것을 행말 주석 언급 하나가 되메운다. **실측값을 여기 적지 않는다** — 호출부가
#     늘면 낡는데 주석 문구를 검사하는 가드는 없어 조용히 어긋난다. 방향이 계약이고 수치는 아니다.
# **픽스처의 줄 수를 세는 자리는 이 계약 밖이다** — 보고서가 묶음마다 한 줄을 내는지,
# PEM 패턴이 몇 줄을 잡는지는 애초에 라인이 단위다.
# 대상 파일이 없으면 **개수를 내지 않는다.** `wc -l` 은 빈 입력에 `0` 을 내므로, 0 을 기대하는
# 가드와 두 개수를 비교하는 가드가 파일 부재만으로 조용히 통과한다. 패턴을 섞은 **비수치**
# 값을 내 어떤 비교도 맞지 않게 한다: 등식은 양쪽 패턴이 달라 어긋나고, 수치 비교는
# 피연산자가 정수가 아니어서 실패한다.
# JS 계열의 블록 주석은 상태를 들고 벗긴다: 줄 머리의 `/*` 를 떼고 `*/` 가 나올 때까지 버리며, `*/` 뒤에 남은
# 코드는 살린다. 줄 중간의 `/*`(문자열·템플릿 안의 `env/*.yml` 같은 글롭)는 열지 않는다 — 열면 그 뒤 파일 전체가 사라진다.
# 한계: 여러 줄 템플릿 리터럴 안에서 줄 머리에 온 `/*` 는 블록으로 열려 `*/` 까지 덜 센다 — 0 을 요구하는 가드에선 놓친다.
_nocode_block(){ awk '{ l=$0
  if (inb) { i=index(l,"*/"); if (!i) next; l=substr(l,i+2); inb=0 }
  while (l ~ /^[[:space:]]*\/\*/) { sub(/^[[:space:]]*\/\*/,"",l); i=index(l,"*/")
    if (!i) { inb=1; next }; l=substr(l,i+2) }
  print l }' "$1"; }
_nocode(){ case "$1" in
  *.js|*.cjs|*.mjs|*.jsx|*.ts|*.tsx) _nocode_block "$1" | grep -vE '^[[:space:]]*(#|//)';;
  *) grep -vE '^[[:space:]]*(#|//)' "$1";; esac; }
nocc(){  [ -f "$1" ] || { printf 'NOFILE(%s)\n' "$2"; return; }
         _nocode "$1" | grep -oF -- "$2" | wc -l | tr -d ' '; }   # 고정 문자열
noccE(){ [ -f "$1" ] || { printf 'NOFILE(%s)\n' "$2"; return; }
         _nocode "$1" | grep -oE -- "$2" | wc -l | tr -d ' '; }   # 확장 정규식

# `preflight.js` 는 `node --check` 로 그냥 검사할 수 없다. 워크플로 스크립트라 최상위
#  `return` 이 정상인데(런타임이 감싸 실행한다), `export` 가 있어 node 가 ESM 으로 읽고
#  `Illegal return statement` 를 낸다.
#
# CONTRACT: 오류 문구로 거르지 마라. `node --check` 는 **첫 오류만** 보고하므로, 그 문구를
#  허용하면 그 뒤의 진짜 구문 오류가 전부 가려진다(실측: 파일 끝에 `const = broken;` 를
#  넣어도 통과했다). 대신 async 함수로 감싼다 — CJS 는 최상위 `await` 를 거절하므로 둘 다
#  받는 자리는 async 함수 본문뿐이다. `export`(함수 안에서 불법)는 `default` 까지 함께 떼야
#  `default …` 가 남아 같은 오탐이 되돌아오지 않는다.
check_js_syntax(){
    # 빈 파일은 래퍼만 남아 `async function __check(){}` 라 유효한 JS 가 된다 — 먼저 거른다.
    # 빈 프로그램은 그 자체로 유효하므로 `node --check` 도 빈 파일은 통과시킨다(실측 rc=0,
    # 부재 파일만 rc=1). 이 가드가 없으면 '구문이 유효하다' 가 파일 없이도 초록불이 된다.
    [ -s "$1" ] || return 1
    # 스위트 임시 디렉터리 안에 둔다 — EXIT trap 이 치운다.
    # `$(mktemp -t x).cjs` 는 mktemp 이 만든 파일과 쓰는 파일이 갈려 원본이 남는다.
    _tmp="$T/pjcheck.$$.cjs"
    { printf 'async function __check(){\n'; sed -E 's/^export (default )?//' "$1"; printf '\n}\n'; } > "$_tmp"
    node --check "$_tmp" >/dev/null 2>&1
    _rc=$?
    rm -f "$_tmp"
    return $_rc
}

repo="$T/repo"; mkdir -p "$repo"; cd "$repo"
git init -q -b main; git config user.email t@t; git config user.name t
# 공용 픽스처는 어느 카테고리 신호도 없는 범용 레포다(기본 카테고리 generic). 카테고리 규칙(vault 등록 조회·dev 배포 안내 등)은
# 그 카테고리로 둔다(package.json name 이 @acme/*). 한 줄 JSON 이라 의존성 줄(DEP_KEY)에 걸리지 않는다.
printf '{"name":"@acme/thing"}\n' > package.json; git add package.json
echo one > a.txt; git add a.txt; git commit -qm init

G="com""mit"
CL="$HOME/.claude/skills/preflight/classify.sh"

# CONTRACT: suite-transcripts-isolated
# 전사 루트(CLAUDE_CONFIG_DIR/projects)도 스위트 안에 둔다 — 기록의 결정론 실행 증거 검증(tests-evidence.py)은 전사 디렉터리를
#  못 받으면 그 루트의 최근 전사를 찾는다. 실 ~/.claude/projects 를 읽거나(남의 세션) 거기에 쓰지 않게 한다. agents 는 설치본 그대로
#  보인다(분류의 lane 캐시 키가 정의 파일을 해시한다). 개별 단언이 자기 CLAUDE_CONFIG_DIR 를 주는 것은 그대로 동작한다.
export CLAUDE_CONFIG_DIR="$T/claude-config"; mkdir -p "$CLAUDE_CONFIG_DIR/projects"
ln -s "$HOME/.claude/agents" "$CLAUDE_CONFIG_DIR/agents"

# FALLBACK 증거 — 에이전트 경로(test-runner 를 에이전트가 돈) 기록의 전제를 만든다. test-runner 를 고른 분류의 표시 없는 기록은
#  그 nonce 의 결정론 실행이 FALLBACK(러너 미정)으로 끝난 증거가 있을 때만 받는다(receipt.sh CONTRACT tests-marker-required).
#  에이전트 전사로 재는 기록 단계 단언(순서·suite-not-run·QA·승격 등)이 그 경로를 보도록, 실행기를 돌리는 대신 결과 자리와
#  메인 세션 전사를 실제 실행과 같은 꼴로 만든다 — 실제 FALLBACK 실행의 끝-대-끝은 tests-wire.sh TW11 이 본다.
#  인자: <repo> [분류: 파일 경로(@ 허용)·JSON·빈 값=artifact] [전사 디렉터리]. test-runner 를 안 고른 분류·이미 결과가 있는 nonce 는 건드리지 않는다.
#  전사: 전사 디렉터리가 워크플로 꼴(<s>/subagents/workflows/wf_*)이면 <s>.jsonl 에 잇고, 아니면 $CLAUDE_CONFIG_DIR/projects/pf-fallback/<nonce>.jsonl.
fb_ev(){ python3 - "$1" "${2:-}" "${3:-}" "$HOME/.claude/skills/preflight/tests-evidence.py" <<'FBPY' 2>>"$T/fb.err"
import hashlib, json, os, subprocess, sys, time
repo, cin, tdir, tev = sys.argv[1:5]
if cin.strip().startswith('{'):
    raw = cin
else:
    p = cin[1:] if cin.startswith('@') else cin
    if not p:
        gd = subprocess.run(['git', '-C', repo, 'rev-parse', '--absolute-git-dir'], capture_output=True, text=True).stdout.strip()
        p = os.path.join(gd, 'claude-preflight.classify.json')
    raw = open(p).read()
cls = json.loads(raw)
if 'test-runner' not in (cls.get('selected') or {}):
    sys.exit(0)
n = cls['runNonce']
cm = json.loads(subprocess.run(['python3', tev, 'cmds', repo, n], capture_output=True, text=True, check=True).stdout)
rd = cm['resultDir']
if os.path.exists(os.path.join(rd, 'result.json')):
    sys.exit(0)
os.makedirs(rd, exist_ok=True)
craw = json.dumps(cls, ensure_ascii=False).encode()
open(os.path.join(rd, 'classification.json'), 'wb').write(craw)
suites = [{'name': s.get('name'), 'marker': s.get('marker'), 'exit': None}
          for s in (((cls.get('laneMeta') or {}).get('test-runner') or {}).get('suites') or []) if isinstance(s, dict)]
res = {'runNonce': n, 'tree': (cls.get('snapshot') or {}).get('tree'), 'classificationSha256': hashlib.sha256(craw).hexdigest(),
       'status': 'FALLBACK', 'runner': {'kind': 'undetermined'}, 'suites': suites, 'findings': []}
rb = json.dumps(res, ensure_ascii=False).encode()
open(os.path.join(rd, 'result.json'), 'wb').write(rb)
done = f'pf-tests-done nonce={n} status=FALLBACK exit=1 sha256={hashlib.sha256(rb).hexdigest()}'
wf = os.path.realpath(tdir) if tdir else ''
parts = wf.split(os.sep)
if tdir and len(parts) >= 4 and parts[-1].startswith('wf_') and parts[-2] == 'workflows' and parts[-3] == 'subagents':
    path = os.sep.join(parts[:-3]) + '.jsonl'
else:
    path = os.path.join(os.environ['CLAUDE_CONFIG_DIR'], 'projects', 'pf-fallback', n + '.jsonl')
os.makedirs(os.path.dirname(path), exist_ok=True)
iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - s)) + '.100Z'
use = lambda s, i, c: {'type': 'assistant', 'timestamp': iso(s), 'message': {'role': 'assistant', 'content': [
    {'type': 'tool_use', 'id': i, 'name': 'Bash', 'input': {'command': c, 'description': 'x'}}]}}
out = lambda s, i, t: {'type': 'user', 'timestamp': iso(s), 'toolUseResult': {'stdout': t, 'stderr': '', 'interrupted': False},
    'message': {'role': 'user', 'content': [{'type': 'tool_result', 'tool_use_id': i, 'content': t, 'is_error': False}]}}
with open(path, 'a') as f:
    for r in (use(30, f'fbs{n}', cm['start']), out(29, f'fbs{n}', f'pf-tests-started nonce={n}'),
              use(25, f'fbw{n}', cm['wait']), out(24, f'fbw{n}', done)):
        f.write(json.dumps(r, ensure_ascii=False) + '\n')
FBPY
}
reclassify(){ "$CL" "$repo" "$G" >/dev/null 2>&1; }
# 이 레포의 변경은 .txt 뿐이라 분류가 고르는 lane 은 secret-scanner 하나다.
LANE=secret-scanner
# 선택된 lane 전부를 PASS 로 만드는 헬퍼. 하드코딩하면 분류가 바뀔 때 테스트가 거짓 실패한다.
lanes_all_pass(){ python3 -c '
import json,sys
d=json.load(open(sys.argv[1]))
print(json.dumps({k:"PASS" for k in d["selected"]}))' "$repo/.git/claude-preflight.classify.json"; }
