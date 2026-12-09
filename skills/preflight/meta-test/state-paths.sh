#!/bin/bash
# meta-test — 상태 경로 어댑터(adapters/claude-code/paths.py · paths.sh)의 값과 코어 경계.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_pytb·_nocode·$T 를 쓴다.
# 기대값은 어댑터로 옮기기 전 코어에 있던 식 그대로다(아래 SP2 의 ORIG_*). 어댑터가 그 식과 한 바이트라도 다르면 깨진다.

echo "== 상태 경로 어댑터 (adapters/claude-code/paths.py · paths.sh) =="
SPA="$HOME/.claude/skills/preflight/adapters/claude-code"
SPT="$T/state-paths"; rm -rf "$SPT"; mkdir -p "$SPT"

# ── SP1 경계 — 코어 코드에 Claude Code 홈 리터럴이 없다. 줄 전체 주석은 허용한다(lib.sh _nocode 기준).
#  예외는 없다 — 훅의 설치본 config.json 자리·안내 문구·메모리 허용 경로도 paths.py(installed_config·installed_config_label·
#  edit_allow_globs)로 옮겼다. 새 참조가 생기면 깨진다. 예외가 필요해지면 (파일, 고정 문자열, 이유) 목록을 되살리고 개수를 문구에 적는다.
_sp1_bad=''
for _sp_f in skills/preflight/lib.sh skills/preflight/classify.sh skills/preflight/preflight-run.sh skills/preflight/receipt.sh \
             skills/preflight/plan.sh hooks/preflight-gate.sh hooks/main-edit-guard.sh hooks/edit-observe.sh hooks/jest-guard.sh \
             hooks/category-context.sh; do
    _r=$(_nocode "$HOME/.claude/$_sp_f" | python3 -c '
import re, sys
hits = [l.strip() for l in sys.stdin.read().splitlines() if re.search(r"\.claude|CLAUDE_CONFIG_DIR", l)]
print("ok" if not hits else "stray=%r" % hits[:3])
' 2>"$T/py.err")
    _pytb $LINENO
    [ "$_r" = ok ] || _sp1_bad="$_sp1_bad [$_sp_f: $_r]"
done
# 검사기 자기시험 — 코드 줄의 홈 리터럴은 잡고 주석 줄은 잡지 않는다.
printf '%s\n' '# ~/.claude 주석' 'CFG = os.path.join(HOME, ".claude/x")' > "$SPT/sp1-self.sh"
_sp1_self=$(_nocode "$SPT/sp1-self.sh" | grep -cE '\.claude|CLAUDE_CONFIG_DIR')
[ -z "$_sp1_bad" ] && [ "$_sp1_self" = 1 ] \
  && ok "SP1: 코어 10개 파일 코드에 ~/.claude·\$HOME/.claude·CLAUDE_CONFIG_DIR 리터럴이 없다 (예외 0)" \
  || ng "SP1: 코어가 Claude Code 홈을 직접 적는다:$_sp1_bad (자기시험 $_sp1_self)" "0 — adapters/claude-code/paths.py·paths.sh 로 옮긴다"

# ── SP2 값 동일성 — 환경 조합마다 어댑터(파이썬·셸) = 옮기기 전 식.
#  조합: HOME 2(공백 든 것 포함) × PF_LOG 4 × PF_PLANS 4 × CLAUDE_CONFIG_DIR 5. U = 설정 안 함, E = 빈 값
#  (탭은 IFS 공백이라 빈 칸이 접힌다 — 빈 값을 표식으로 적는다).
python3 - "$SPT" >"$SPT/combos.tsv" <<'PY' 2>"$T/py.err"
import itertools, sys
t = sys.argv[1]
for c in itertools.product([t + '/h1', t + '/h 2'],
                           ['U', 'E', t + '/log.jsonl', '~/rel.jsonl'],
                           ['U', 'E', t + '/plans', '~/p'],
                           ['U', 'E', t + '/cfg', t + '/cfg/', '~/cfgtilde']):
    print('\t'.join(c))
PY
_pytb $LINENO
# 셸 — 조합마다 서브셸에서 (어댑터 값, 옮기기 전 식) 을 낸다.
while IFS=$'\t' read -r _h _l _p _c; do
    (
        export HOME="$_h"
        case "$_l" in U) unset PF_LOG ;; E) export PF_LOG= ;; *) export PF_LOG="$_l" ;; esac
        ORIG="${PF_LOG:-$HOME/.claude/preflight-log.jsonl}"
        # shellcheck disable=SC1091
        . "$SPA/paths.sh"; pf_cc_resolve_log
        printf '%s\t%s\n' "$PF_LOG" "$ORIG"
    )
done <"$SPT/combos.tsv" >"$SPT/shell.tsv"
python3 - "$SPA" "$SPT/combos.tsv" "$SPT/shell.tsv" >"$SPT/sp2.out" 2>"$T/py.err" <<'PY'
import os, sys
from pathlib import Path
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1]); import paths, transcript
combos = [l.rstrip('\n').split('\t') for l in open(sys.argv[2])]
shell = [l.rstrip('\n').split('\t') for l in open(sys.argv[3])]
# 옮기기 전 식 — classify.sh · preflight-run.sh · receipt.sh · plan.sh · 훅 · transcript.py 에 있던 그대로(아래 got 의 훅 식 포함).
ORIG_LOG = lambda: os.path.expanduser(os.environ.get('PF_LOG') or '~/.claude/preflight-log.jsonl')
ORIG_PLANS = lambda: os.path.expanduser(os.environ.get('PF_PLANS') or '~/.claude/plans')
ORIG_AGENTS = lambda: Path(os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude')) / 'agents'
ORIG_PROJECTS = lambda: os.path.join(os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude'), 'projects')
bad = []
assert len(combos) == len(shell) == 160, (len(combos), len(shell))
for (h, l, p, c), (sh_adapter, sh_orig) in zip(combos, shell):
    for k, v in (('HOME', h), ('PF_LOG', l), ('PF_PLANS', p), ('CLAUDE_CONFIG_DIR', c)):
        if v == 'U': os.environ.pop(k, None)
        else: os.environ[k] = '' if v == 'E' else v
    got = {
        'log': paths.log_path() == ORIG_LOG(),
        'plans': paths.plans_root() == ORIG_PLANS(),
        'agents': str(Path(paths.agents_dir())) == str(ORIG_AGENTS()),
        'projects': paths.projects_root() == ORIG_PROJECTS() and transcript.projects_root() == ORIG_PROJECTS(),
        'shell': sh_adapter == sh_orig,
        # 셸은 expanduser 하지 않고 PF_LOG 를 넘긴다 — 읽는 파이썬이 펼친 값이 파이썬 어댑터 값과 같아야 한다.
        'shell=py': os.path.expanduser(sh_adapter) == paths.log_path(),
        # 훅(main-edit-guard·jest-guard)에 있던 식 — HOME = os.environ.get("HOME") or expanduser("~")
        'config': paths.installed_config(os.environ.get('HOME') or os.path.expanduser('~'))
                  == os.path.join(os.environ.get('HOME') or os.path.expanduser('~'), '.claude/skills/preflight/config.json'),
        'label': paths.installed_config_label() == '~/.claude/skills/preflight/config.json',
        'allow': paths.edit_allow_globs() == ['~/.claude/projects/*/memory/**',
                                              '~/Library/Application Support/Claude/side-session-notes/**'],
    }
    if not all(got.values()):
        bad.append(((h, l, p, c), sorted(k for k, v in got.items() if not v)))
print('all' if not bad else repr(bad[:3]) + ' … %d' % len(bad))
PY
_pytb $LINENO
[ "$(cat "$SPT/sp2.out")" = all ] \
  && ok "SP2: 160개 환경 조합에서 log·plans·agents·projects·설치본 config·안내 표기·편집 허용 경로(파이썬)와 log(셸)가 옮기기 전 식과 같다" \
  || ng "SP2: 어댑터 값이 옮기기 전 식과 다르다 ($(cat "$SPT/sp2.out"))" "all"

# ── SP3 배선 — lib.sh 를 source 하면 PF_LOG 가 어댑터 값이고 CC_ADAPTER 는 paths.py 가 있는 디렉터리다. CC_ADAPTER 는 export 하지 않는다.
_sp3=$(env -u PF_LOG HOME="$SPT/h1" bash -c '. "$1/lib.sh"; printf "%s|%s|%s" "$PF_LOG" "$([ -f "$CC_ADAPTER/paths.py" ] && echo y)" "$(bash -c "printf %s \"\${CC_ADAPTER:-unset}\"")"' _ "$HOME/.claude/skills/preflight" 2>/dev/null)
[ "$_sp3" = "$SPT/h1/.claude/preflight-log.jsonl|y|unset" ] \
  && ok "SP3: lib.sh → PF_LOG 기본값 · CC_ADAPTER 는 어댑터 디렉터리(자식 프로세스에 export 안 됨)" \
  || ng "SP3: lib.sh 배선이 어긋난다: $_sp3" "$SPT/h1/.claude/preflight-log.jsonl|y|unset"

# ── SP4 훅 — PF_LOG 를 안 주면 <HOME>/.claude/preflight-log.jsonl, 주면 그 자리에 쓴다(훅 위치에서 어댑터를 찾는다).
SPH="$SPT/hh"; mkdir -p "$SPH/.claude" "$SPT/repo"; git init -q -b main "$SPT/repo"; printf 'a\n' > "$SPT/repo/f.txt"
_sp_in_eo="{\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$SPT/repo/f.txt\"},\"cwd\":\"$SPT/repo\",\"session_id\":\"s1\"}"
_sp_in_eg="{\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$SPT/repo/f.txt\",\"old_string\":\"a\",\"new_string\":\"b\"},\"cwd\":\"$SPT/repo\",\"session_id\":\"s1\"}"
_sp_in_pg="{\"tool_input\":{\"command\":\"git -C $SPT/repo commit -m x\"},\"cwd\":\"$SPT/repo\"}"
# sphook <훅> <입력> [env...] → "<기본 자리 줄 수>:<마지막 event>/<PF_LOG 자리 줄 수>:<마지막 event>"
sphook(){ local h="$1" in="$2"; shift 2; local a b
  rm -f "$SPH/.claude/preflight-log.jsonl" "$SPT/given.jsonl"
  printf '%s' "$in" | env -u PF_LOG HOME="$SPH" PF_CONFIG="$SPT/nocfg.json" "$@" "$HOME/.claude/hooks/$h" >/dev/null 2>&1
  printf '%s' "$in" | env HOME="$SPH" PF_LOG="$SPT/given.jsonl" PF_CONFIG="$SPT/nocfg.json" "$@" "$HOME/.claude/hooks/$h" >/dev/null 2>&1
  a=$(python3 -c 'import json,sys,os; p=sys.argv[1]; r=[json.loads(l) for l in open(p)] if os.path.exists(p) else []; print("%d:%s" % (len(r), r[-1].get("event") if r else "-"))' "$SPH/.claude/preflight-log.jsonl")
  b=$(python3 -c 'import json,sys,os; p=sys.argv[1]; r=[json.loads(l) for l in open(p)] if os.path.exists(p) else []; print("%d:%s" % (len(r), r[-1].get("event") if r else "-"))' "$SPT/given.jsonl")
  printf '%s/%s' "$a" "$b"; }
_sp4_bad=''
_e=$(sphook edit-observe.sh "$_sp_in_eo"); [ "$_e" = "1:edit/1:edit" ] || _sp4_bad="$_sp4_bad [edit-observe $_e]"
_e=$(sphook main-edit-guard.sh "$_sp_in_eg" PF_MAIN_EDIT_GUARD=warn); [ "$_e" = "1:edit-guard/1:edit-guard" ] || _sp4_bad="$_sp4_bad [main-edit-guard $_e]"
_e=$(sphook preflight-gate.sh "$_sp_in_pg" PF_ROOT=/nonexistent/.claude); [ "$_e" = "1:hook/1:hook" ] || _sp4_bad="$_sp4_bad [preflight-gate $_e]"
[ -z "$_sp4_bad" ] \
  && ok "SP4: 훅 3개가 PF_LOG 없으면 <HOME>/.claude/preflight-log.jsonl, 있으면 그 자리에 한 줄 쓴다 (preflight-gate 는 PF_ROOT 가 없는 자리여도)" \
  || ng "SP4: 훅 로그 자리가 어긋난다:$_sp4_bad" "기본 자리 1줄 · PF_LOG 자리 1줄"
