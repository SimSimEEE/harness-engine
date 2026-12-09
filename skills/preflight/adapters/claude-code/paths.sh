# shellcheck shell=bash
# preflight 상태 경로 어댑터 — Claude Code 홈(셸 구현). source 해서 쓴다.
#
# 자리의 정의·홈 결정 규칙은 같은 디렉터리의 paths.py 머리에 있다. 셸이 필요한 것은 관측 로그 하나라 그것만 둔다.
# 파이썬을 띄우지 않는다 — lib.sh 가 source 하는 hot path 다. paths.py 와 같은 값을 내는지는 meta-test/state-paths.sh 가 단언한다.

# 관측 로그 — PF_LOG 가 비어 있으면 기본값으로 채운다. CLAUDE_CONFIG_DIR 는 보지 않는다(paths.py log_path 와 같다).
# 결과는 PF_LOG 에 둔다(서브셸 없음). expanduser 는 하지 않는다 — PF_LOG 를 읽는 파이썬이 한다.
pf_cc_resolve_log() { PF_LOG="${PF_LOG:-$HOME/.claude/preflight-log.jsonl}"; }
