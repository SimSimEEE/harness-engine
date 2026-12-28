#!/bin/bash
# preflight run-tests — test-runner lane 의 일을 결정론 코드로 돌린다(DECISIONS.md 2026-12-01 「결정론 테스트 실행 — start/wait」).
#
# 게이트에서는 preflight-run.sh prepare 가 test-runner 를 고른 분류에 정본 start·wait 명령(tests-evidence.py cmds)을 내고, 메인 세션이 그것을
#  실행한 뒤 preflight-run.sh after-tests 로 다음 행동(워크플로·tests-failed)을 받는다(DECISIONS.md 2026-12-01 「결정론 테스트 실행을 게이트에 잇는다」).
#
# 왜 두 단계인가: 엔진 레포의 meta-test 한 번이 수 분 걸린다. 한 Bash 호출 안에서 끝까지 돌리면 도구 시간 상한에 걸리고,
#  자동 백그라운드로 넘어가면 tool_result 에 결과 줄이 남지 않는다. start 는 분리 프로세스를 띄우고 바로 끝나고,
#  wait 는 정해진 시간만 막혔다가 「아직」 또는 「끝」 한 줄을 낸다 — 끝 줄을 낸 wait 호출의 tool_result 가 증거가 된다.
#
# usage:
#   run-tests.sh start <repo> <nonce> --snapshots=<파일> [--classify=<파일>]
#       <nonce>      분류의 runNonce 와 같아야 한다(영숫자). 결과 자리와 스냅숏 등록 키가 이 값이다.
#       --snapshots  `preflight-run.sh snapshots` 의 출력 파일({"snapshots":{role:{path,tree,runNonce}}}). 등록 파일을 직접 읽지 않는다 —
#                    어느 스냅숏을 쓸지는 부르는 쪽이 정한다. role 은 target · baseline · mutation.
#       --classify   분류 파일. 없으면 <repo 의 gitdir>/claude-preflight.classify.json.
#       분류·스냅숏 입력을 결과 디렉터리에 복사해 두고 그 사본으로 돈다(시작 뒤 원본이 바뀌어도 같은 입력이다).
#       stdout 한 줄: `pf-tests-started nonce=<n> dir=<결과 디렉터리>` — 이미 시작된 nonce 면 다시 띄우지 않고 끝에 ` already=1` 을 붙인다.
#   run-tests.sh wait <repo> <nonce>
#       최대 min(PF_WAIT, 100)초(기본 100) 막힌다. 끝나지 않았으면 `pf-tests-pending nonce=<n>` 한 줄.
#       끝났으면 요약 몇 줄 뒤 마지막 줄 `pf-tests-done nonce=<n> status=<PASS|FAIL|FALLBACK> exit=<0|1> sha256=<result.json 의 sha256>`.
#       stdout 전체는 2KB 미만이다(넘치면 지적 줄을 줄인다). 같은 결과면 같은 출력이다(멱등). 일꾼이 결과 없이 죽었으면 wait 가
#       not-verified FAIL 결과를 대신 남긴다.
#       FALLBACK 은 러너를 정하지 못했다는 뜻이다 — 판정이 아니라 test-runner 에이전트로 넘기라는 신호다. exit 는 PASS 일 때만 0.
#       blocking 지적이 있으면 러너를 못 정했어도 FAIL 이다(FALLBACK 보다 앞).
#       prepare 가 시작한 실행(<nonce>.prepare.json 이 있다)이면 완료 출력에 `next: <after-tests 명령>` 줄이 더해진다 — 마지막 줄은 그대로 완료 줄이다.
#
# 결과: <공통 gitdir>/claude-preflight.tests/<nonce>/
#   result.json        판정 정본(필드는 DECISIONS.md 같은 절). 같은 분류·스냅숏이면 VOLATILE(시각·소요·로그 해시) 밖이 같다.
#   <검사>.<role>.log   suite·검사별 전체 출력. classification.json · snapshots.json 은 입력 사본, worker.pid · worker.log 는 일꾼 흔적.
#
# 환경: PF_TEST_DEADLINE(초, 양의 정수, 기본 1800) — 시작부터 이 시간이 지나면 남은 실행을 끝내고 not-verified FAIL. 형식이 틀리면 start 가 결과 디렉터리를 만들기 전에 거부한다.
#   일꾼은 검사·회귀 명령에 호출자의 PF_*·CLAUDE_CONFIG_DIR·CLAUDE_HOME·CLAUDE_PLUGIN_ROOT·TOKEN/SECRET 세션 변수를 넘기지 않는다(result.json envDropped).
#   node: 체크아웃(target·baseline·mutation 각각)의 `.nvmrc`(없거나 숫자 꼴이 아니면 `package.json` `engines.node`)가 요구하는 node 를 nvm 설치본
#     (`$NVM_DIR/versions/node`, 그다음 `~/.nvm/versions/node`)에서 찾아 그 `bin` 을 자식 `PATH` 앞에 둔다 — 셸 `PATH` 의 node 가 이미 맞으면 그대로 둔다.
#     맞는 설치본이 없으면 셸 `PATH` 그대로 돌리고 blocking 이 아닌 not-verified(환경 원인)와 요약의 `MISMATCH` 로 알린다. 설치는 하지 않는다.
#     result.json `node.<role>` 에 `source`·`required`·`basis`·`used`·`satisfied` 가 남는다(이름만). 규칙은 DECISIONS.md 2026-12-28.
#   PF_JEST_WORKERS(기본 2) — 회귀 러너가 jest 면 `--maxWorkers=<값>` 으로 넘긴다. 양의 정수 또는 `1%`~`100%`. 형식이 틀리면 start 가 결과 디렉터리를 만들기 전에 거부한다(exit 2).
#     값은 start 가 meta.json 에 담아 일꾼이 그대로 쓴다(result.json `runner.maxWorkers`). jest 는 기본이 CPU 수-1 개 워커라 ts-jest 레포에서 메모리를 넘겼다.
#   PF_JEST_LOCK(기본 ~/.cache/harness-engine/jest.lock — TMPDIR 과 무관해 세션끼리 공유된다) — 회귀 러너(target·baseline)는 이 파일에 flock 을 잡고 돈다. 같은 머신의 다른 게이트와 겹쳐 돌지 않는다.
#     PF_TEST_DEADLINE 까지 못 얻으면 명령을 돌리지 않고 시간 초과(not-verified)다. 대기 시간은 result.json checks.jest.lockWaitMs. 회귀 러너 target 과 baseline 은 이 락과 별개로 차례로 돈다.
#   PF_WAIT(초, wait 의 막힘 상한). PF_START_GRACE(초, 기본 60) — 결과도 worker.pid 도 없이 이 시간이 지난 결과 디렉터리는 start 가 죽은 것으로 보고 wait 가 FAIL 결과를 남긴다.
# exit: start 0 · start 가 결과 디렉터리를 만든 뒤 일꾼을 띄우지 못함 1(그 자리에 not-verified FAIL 결과를 남긴다) ·
#   wait 0(결과는 줄로 전한다 — 0 이 아니면 tool_result 가 오류로 남는다) · 인자·입력 오류 2.
set -uo pipefail
exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/run-tests.py" "$@"
