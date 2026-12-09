# preflight 상태 경로 어댑터 — Claude Code 홈(파이썬 구현).
#
# 엔진 코어(lib.sh·classify.sh·preflight-run.sh·receipt.sh·plan.sh·훅)가 Claude Code 홈 아래에 두는 상태의 기본 자리를 정한다.
#  코어는 이 모듈(셸은 같은 디렉터리의 paths.sh)을 거쳐 경로를 얻는다. 경계 단언은 meta-test/state-paths.sh 다.
#  측정 도구(*-measure.py·eval/)와 편집 가드의 메모리 허용 경로는 이 모듈 밖에서 자기 기본값을 쓴다.
#
# ── 자리 ─────────────────────────────────────────────────────────────
#   log_path()       관측 로그     PF_LOG(비어 있지 않으면) 또는 ~/.claude/preflight-log.jsonl — 둘 다 expanduser
#   plans_root()     계획 저장소   PF_PLANS(비어 있지 않으면) 또는 ~/.claude/plans — 둘 다 expanduser
#   agents_dir()     에이전트 정의  <config_home()>/agents
#   projects_root()  세션 전사 루트 <config_home()>/projects (transcript.py 가 쓴다)
#   config_home()    CLAUDE_CONFIG_DIR(비어 있지 않으면, expanduser 하지 않음) 또는 ~/.claude
#
# ── 홈 결정이 둘로 갈린다 ─────────────────────────────────────────────
#   log_path·plans_root 의 기본값은 CLAUDE_CONFIG_DIR 를 **무시하고** ~/.claude 를 쓴다. agents_dir·projects_root 는
#   CLAUDE_CONFIG_DIR 를 **따른다**. 이 차이는 옮기기 전 식 그대로다 — 맞추면 CLAUDE_CONFIG_DIR 를 쓰는 머신에서
#   로그·계획 자리가 바뀐다. 값 동일성 단언은 meta-test/state-paths.sh 다.
#
# paths.sh 의 pf_cc_resolve_log 는 log_path 와 같은 기본값을 셸에서 정한다(expanduser 는 하지 않는다 — 읽는 파이썬 쪽이 한다).
import os

_HOME = '~/.claude'


def config_home():
    """CLAUDE_CONFIG_DIR 를 따르는 홈 — 에이전트 정의·세션 전사가 여기 산다."""
    return os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser(_HOME)


def log_path():
    """관측 로그 파일 — CLAUDE_CONFIG_DIR 를 무시한다."""
    return os.path.expanduser(os.environ.get('PF_LOG') or _HOME + '/preflight-log.jsonl')


def plans_root():
    """계획 저장소 루트 — CLAUDE_CONFIG_DIR 를 무시한다."""
    return os.path.expanduser(os.environ.get('PF_PLANS') or _HOME + '/plans')


def agents_dir():
    """에이전트 정의 디렉터리."""
    return os.path.join(config_home(), 'agents')


def projects_root():
    """세션 전사 루트."""
    return os.path.join(config_home(), 'projects')
