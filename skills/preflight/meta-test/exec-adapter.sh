#!/bin/bash
# meta-test — 실행 어댑터(adapters/claude-code/preflight.js · cls-data-script.py)의 자리와 코어 경계.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_pytb·_nocode·_mt_repo·$T 를 쓴다.

echo "== 실행 어댑터 (adapters/claude-code/preflight.js · cls-data-script.py) =="
EXT="$T/exec-adapter"; rm -rf "$EXT"; mkdir -p "$EXT"

# ── EX1 자리 — 두 파일은 어댑터에만 있다. 옛 자리에 심링크·사본이 남으면 어느 쪽이 실행되는지 갈린다.
_ex1_bad=''
for _ex_f in preflight.js cls-data-script.py; do
    [ -f "$HOME/.claude/skills/preflight/adapters/claude-code/$_ex_f" ] || _ex1_bad="$_ex1_bad 어댑터에없음:$_ex_f"
    { [ -e "$HOME/.claude/skills/preflight/$_ex_f" ] || [ -L "$HOME/.claude/skills/preflight/$_ex_f" ]; } && _ex1_bad="$_ex1_bad 옛자리:$_ex_f"
done
[ -z "$_ex1_bad" ] \
  && ok "EX1: preflight.js·cls-data-script.py 는 adapters/claude-code/ 에만 있다 (옛 자리 심링크·사본 0)" \
  || ng "EX1: 실행 어댑터 자리가 어긋난다:$_ex1_bad" "adapters/claude-code/ 에만"

# ── EX2 경계 — 코어 코드 줄에 Claude Code 실행·전사·설치 루트 참조가 없다. 줄 전체 주석은 허용한다(lib.sh _nocode 기준).
#  대상: skills/preflight 와 hooks 의 추적 파일 중 *.sh·*.py·*.js 에서 아래 제외를 뺀 것.
#  제외(경로 glob, 사유) — 항목마다 실제로 걸리는 파일이 있어야 한다. 안 걸리는 제외는 남겨 두지 않는다.
#    skills/preflight/adapters/*       Claude Code 어댑터 자체 — 참조가 모이는 자리
#    skills/preflight/meta-test*       회귀 스위트 — 어댑터 계약을 픽스처로 재현한다
#    skills/preflight/categories/*/meta-test.sh  카테고리 회귀 스위트 — 같은 이유
#    skills/preflight/eval/*           Claude Code 헤드리스 실행(Workflow)으로 재는 측정 도구
#    *-measure.py                      Claude Code 전사를 읽는 관측 도구(docs/backlog.md 「측정 도구의 전사 루트 기본값이 어댑터와 다르다」)
#  패턴: \.claude(설치 루트) · agent-<…>.jsonl / wf_<…>.json(전사 형식) · Workflow(도구 이름) ·
#        agent( · parallel( · phase( · workflow((워크플로 런타임 호출). 영수증 이름 claude-preflight.json 은 앞에 점이 없어 걸리지 않는다.
#  훅(hooks/)도 대상이다 — 설치 루트·프로토콜 필드는 adapters/claude-code/paths.py·hookio.py 를 거친다.
#  패턴 밖: run-tests.py ENV_DROP 의 CLAUDE_CONFIG_DIR 등 환경변수 이름은 이 단언이 세지 않는다.
[ -n "${_mt_repo:-}" ] && git -C "$_mt_repo" ls-files -z -- skills/preflight hooks >"$EXT/files.z" 2>/dev/null || : >"$EXT/files.z"
python3 - "$EXT/files.z" >"$EXT/plan.tsv" 2>"$T/py.err" <<'PY'
import fnmatch, sys
EXCLUDE = [
    'skills/preflight/adapters/*',
    'skills/preflight/meta-test*',
    'skills/preflight/categories/*/meta-test.sh',
    'skills/preflight/eval/*',
    '*-measure.py',
]
for f in open(sys.argv[1], 'rb').read().decode().split('\0'):
    if not f.endswith(('.sh', '.py', '.js')):
        continue
    hit = [g for g in EXCLUDE if fnmatch.fnmatchcase(f, g)]
    print('%s\t%s' % (f, hit[0] if hit else '-'))
for g in EXCLUDE:
    print('%s\t%s' % ('#exclude', g))
PY
_pytb $LINENO
EX_PAT='\.claude|agent-[^/[:space:]]*\.jsonl|wf_[^/[:space:]]*\.json|Workflow|(^|[^A-Za-z0-9_.$])(agent|parallel|phase|workflow)\('
_ex2_n=0; _ex2_bad=''; _ex2_hooks=0; : >"$EXT/used.txt"
while IFS=$'\t' read -r _ex_f _ex_g; do
    [ "$_ex_f" = '#exclude' ] && continue
    _ex_c=$(_nocode "$_mt_repo/$_ex_f" | grep -cE -- "$EX_PAT")
    if [ "$_ex_g" = - ]; then
        _ex2_n=$((_ex2_n+1)); case "$_ex_f" in hooks/*) _ex2_hooks=$((_ex2_hooks+1)) ;; esac
        [ "$_ex_c" = 0 ] || _ex2_bad="$_ex2_bad $_ex_f:$_ex_c"
    else
        [ "$_ex_c" = 0 ] || echo "$_ex_g" >>"$EXT/used.txt"
    fi
done <"$EXT/plan.tsv"
_ex2_unused=''
while IFS=$'\t' read -r _ex_f _ex_g; do
    [ "$_ex_f" = '#exclude' ] || continue
    grep -qxF -- "$_ex_g" "$EXT/used.txt" || _ex2_unused="$_ex2_unused $_ex_g"
done <"$EXT/plan.tsv"
# 검사기 자기시험 — 코드 줄의 참조는 잡고, 주석 줄·영수증 이름·접두 붙은 호출(gateAgent()은 잡지 않는다.
printf '%s\n' '# ~/.claude/x 와 Workflow 는 주석' 'R="$gd/claude-preflight.json"' 'x = gateAgent(a)' \
              'P="$HOME/.claude/skills"' 'f"agent-{lane}.jsonl"' 'await agent(p)' 'echo Workflow' > "$EXT/self.sh"
_ex2_self=$(_nocode "$EXT/self.sh" | grep -cE -- "$EX_PAT")
[ "$_ex2_n" -ge 20 ] && [ "$_ex2_hooks" -ge 5 ] && [ -z "$_ex2_bad" ] && [ -z "$_ex2_unused" ] && [ "$_ex2_self" = 4 ] \
  && ok "EX2: 코어 코드 ${_ex2_n}개 파일(훅 ${_ex2_hooks})에 Claude Code 참조(.claude·전사 형식·Workflow·워크플로 런타임 호출)가 없다 · 제외 5개는 각각 실제로 걸린다" \
  || ng "EX2: 코어 경계가 깨졌다 — 대상 ${_ex2_n}(훅 ${_ex2_hooks}) · 참조:${_ex2_bad:- 없음} · 안 걸리는 제외:${_ex2_unused:- 없음} · 자기시험 $_ex2_self/4" \
        "대상 20개 이상·훅 5개 이상·참조 0·제외마다 걸리는 파일 있음 — 참조는 adapters/claude-code/ 로 옮긴다"
