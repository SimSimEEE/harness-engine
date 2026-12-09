# preflight 차단 지점 어댑터 — Claude Code 훅 프로토콜(입력 JSON 읽기 · 출력 JSON 만들기).
#
# hooks/ 의 훅 5개는 프로토콜 필드 이름을 직접 적지 않고 이 모듈만 거친다 — 훅 본문에는 판정만 남는다.
#  경계 단언(훅 코드에 필드 리터럴이 없다)·출력 바이트 고정값·어댑터 없을 때의 실패 방향은 meta-test/hook-adapter.sh 다.
#  훅은 자기 위치(<설치 루트>/hooks/)의 부모에서 skills/preflight/adapters/claude-code 를 찾는다(paths.py 와 같은 방식).
#  이미 파이썬을 띄우는 자리에서만 import 한다 — 훅은 도구 호출마다 돌므로 프로세스를 늘리지 않는다.
#
# 이 모듈은 값을 꺼내고 꼴을 만들 뿐이다. 빈 값 대체(`or ""`·`or None`)·형 검사·직렬화(json-out-is-one-function)·
#  바이트 쓰기(hook-emits-bytes-not-str)는 훅에 있다 — 훅마다 달라서 옮기면 출력 바이트가 바뀐다.
#  접근자는 원천 dict 의 .get 을 그대로 부른다: 객체가 아닌 값에서 부르면 옮기기 전과 같은 자리에서 같은 예외(AttributeError)가 난다.
#
# ── 원천과 근거 ──────────────────────────────────────────────────────
#   훅 프로토콜은 Claude Code 가 문서로 공개한 API 다. 다만 이 레포의 코드·DECISIONS 에 문서를 인용한 자리가 없어
#   아래 근거는 전부 「관찰」 이다(문서 대조는 하지 않았다). 실측 기록이 있는 것만 따로 적는다.
#
# ── 입력 (훅 stdin 의 JSON 객체 하나 = 이벤트) ─────────────────────────
#   필드              접근자              쓰는 훅                                      근거
#   tool_name         tool_name(ev)       main-edit-guard · jest-guard · edit-observe  관찰
#   tool_input        tool_input(ev)      위 셋 + preflight-gate                       관찰 — 없거나 거짓이면 {} 로 준다(옮기기 전 식)
#   cwd               cwd(ev)             다섯 모두                                    관찰
#   session_id        session_id(ev)      main-edit-guard · jest-guard · edit-observe  관찰
#   agent_id          agent_id(ev)        main-edit-guard · edit-observe               관찰 — 서브에이전트 호출에만 실린다
#                                                                                     (실측 2026-11-16, edit-observe.sh 머리 · DECISIONS.md 「메인 세션의 레포 직접 편집 차단」)
#   agent_type        agent_type(ev)      main-edit-guard · jest-guard · edit-observe  관찰 — agent_id 와 함께 실린다
#   hook_event_name   (읽지 않는다)        —                                            관찰 — 훅은 등록된 이벤트로 이미 갈려 있다. meta-test 입력에만 있다
#
#   tool_input 안(도구 인자) — 도구 스키마는 Claude Code 내장 도구의 것이다:
#   command           command(ti)         Bash                                         관찰
#   file_path         file_path(ti)       Edit · Write · MultiEdit                     관찰
#   notebook_path     notebook_path(ti)   NotebookEdit                                 관찰
#   old_string        old_string(x)       Edit · MultiEdit 의 edits[] 원소              관찰
#   new_string        new_string(x)       Edit · MultiEdit 의 edits[] 원소              관찰
#   replace_all       replace_all(x)      Edit · MultiEdit 의 edits[] 원소              관찰
#   edits             edits(ti)           MultiEdit — 없거나 거짓이면 [] 로 준다         관찰
#   content           content(ti)         Write                                        관찰
#
#   도구 이름(tool_name 의 값): BASH · EDIT · WRITE · MULTI_EDIT · NOTEBOOK_EDIT — 관찰. settings.hooks.json 의 matcher 와 같은 이름이다.
#
# ── 출력 ─────────────────────────────────────────────────────────────
#   PreToolUse 차단   deny(reason)    → {"hookSpecificOutput": {"hookEventName": "PreToolUse",
#                                         "permissionDecision": "deny", "permissionDecisionReason": reason}}   관찰
#   PreToolUse 알림   context(text)   → {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": text}}   관찰
#     키 순서가 출력 바이트를 정한다 — 바꾸지 않는다. 훅은 이 dict 를 직렬화해 stdout 에 한 줄로 쓰고 exit 0 한다.
#   UserPromptSubmit  JSON 이 아니라 stdout 평문 줄이 컨텍스트에 붙는다(category-context.sh) — 필드가 없어 함수를 두지 않는다. 관찰
#   PostToolUse       edit-observe.sh 는 아무것도 내지 않는다.
#   어댑터를 못 읽었을 때 preflight-gate.sh 는 JSON 을 만들 수 없어 exit 2 + stderr 로 막는다 — 그 갈래만 훅에 있다(훅 머리 참고).

BASH = 'Bash'
EDIT = 'Edit'
WRITE = 'Write'
MULTI_EDIT = 'MultiEdit'
NOTEBOOK_EDIT = 'NotebookEdit'
FILE_EDIT_TOOLS = (EDIT, WRITE, MULTI_EDIT)

_PRE = 'PreToolUse'


# ── 입력 ──
def tool_name(ev):
    return ev.get('tool_name')


def tool_input(ev):
    return ev.get('tool_input') or {}


def cwd(ev):
    return ev.get('cwd')


def session_id(ev):
    return ev.get('session_id')


def agent_id(ev):
    return ev.get('agent_id')


def agent_type(ev):
    return ev.get('agent_type')


def command(ti):
    return ti.get('command')


def file_path(ti):
    return ti.get('file_path')


def notebook_path(ti):
    return ti.get('notebook_path')


def old_string(x):
    return x.get('old_string')


def new_string(x):
    return x.get('new_string')


def replace_all(x):
    return x.get('replace_all')


def edits(ti):
    return ti.get('edits') or []


def content(ti):
    return ti.get('content')


# ── 출력 ──
def deny(reason):
    """PreToolUse 차단 — 도구 호출을 막고 reason 을 모델에 보인다."""
    return {'hookSpecificOutput': {'hookEventName': _PRE,
                                   'permissionDecision': 'deny',
                                   'permissionDecisionReason': reason}}


def context(text):
    """PreToolUse 알림 — 막지 않고 text 를 컨텍스트에 붙인다."""
    return {'hookSpecificOutput': {'hookEventName': _PRE,
                                   'additionalContext': text}}
