# 커밋 게이트 결과·리뷰 재사용과 `--review` — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

### 커밋 게이트 결과 재사용 (PR 게이트)

PR 게이트 prepare 는 test-runner 를 고른 분류면 먼저 커밋 게이트의 결정론 실행 결과를 다시 쓸 수 있는지 본다(`tests-evidence.py reuse_check` 하나 —
기록 단계도 같은 함수를 다시 돌린다). 쓸 수 있으면 `action=run-tests` 대신 `action=workflow` 를 바로 내고 `args.tests` 에
`reusedFrom: {nonce, mode: "commit", receipt}` 가 붙는다 — 그대로 Workflow 에 넣으면 test-runner 는 그 결과로 합성되고(표시 `via: run-tests-reuse`,
reason 에 재사용 사실), 기록은 메인 세션 전사가 아니라 커밋 게이트 영수증·result.json sha·조건 재계산으로 검증한다. 계획 테스트 사전 점검은
그 결과의 inventory 로 지금처럼 돌고 `plan-test-not-run` 이면 `tests-failed` 다. 조건은 전부 참이어야 한다:

- PR 모드이고 test-runner 를 골랐다. 커밋 모드는 재사용하지 않는다(`not-pr`).
- 같은 체크아웃의 커밋 게이트 영수증(`<gitdir>/claude-preflight.json` 의 `branches.<branch>.commit`)이 test-runner 를 결정론 실행 PASS 로 남겼다
  (`via: run-tests`·nonce·`procedure.testsEvidence.resultSha256`, waived 아님) — 기록되지 않은 실행은 쓰지 않는다.
- 그 기록의 트리 = 이번 PR 분류의 대상 트리(HEAD 트리) · 결과 디렉터리가 남아 있다(24시간 정리 전) · 지금 result.json sha256 = 기록의 값.
- 그 실행에 실패가 하나도 없다 — blocking·참고 지적·기준선 실패·변이·timeout 모두 0. 실패가 0이면 기준선(커밋 게이트와 PR 게이트가 다를 수 있다)과 무관하게 결론이 같다.
- 결과를 만든 엔진(`result.engine` = ENGINE_VERSION + run-tests.py·run-tests.sh·tests-evidence.py 내용 해시)이 지금 엔진과 같다.
- run-tests 가 읽는 입력이 덮인다 — `laneMeta.test-runner` 의 실행 키(testCommand·tscOnly·eslintConfig·conventionCheck·conventionScope)가 같고,
  이번 분류의 회귀 명령(이름·marker·명령)이 그 실행의 `suites` 에 전부 있고, eslint·관례 검사 대상 파일이 그 실행의 것 안에 있다.

하나라도 거짓이면 지금처럼 `action=run-tests` 이고 `testsReuse.reason` 이 그 조건이다(`disabled` · `not-pr` · `no-receipt` · `receipt-not-run-tests` ·
`tree-differs` · `reaped` · `result-sha-differs` · `result-not-clean` · `engine-differs` · `classification-unbound` · `mutation` · `inputs-differ` · `suites-missing`).
판정은 관측 로그 `event: tests-reuse` 에도 남는다(적중률은 `lane-cache-measure.py` 의 `testsReuse`).
**끄는 스위치**: `PF_TESTS_REUSE=0` 이면 재사용하지 않는다(기본은 켬) — 문제가 생기면 즉시 끈다. 기록 단계도 이 값을 보고 재사용 표시를 받지 않는다.
없앤 `PF_TESTS` 와 달리 이 스위치는 **실행을 더 하는 쪽으로만** 움직인다 — 끄면 언제나 새로 돌 뿐, 판정 경로나 증거 요구를 바꾸지 않는다.


### 커밋 게이트 리뷰 결과 재사용 (PR 게이트)

PR 게이트 prepare 는 code-reviewer 를 고른 분류면 같은 체크아웃의 커밋 게이트가 **같은 리뷰 입력**으로 이미 PASS 한 리뷰를 다시 쓸 수 있는지
본다(`tests-evidence.py review_reuse_check` 하나 — 기록 단계도 같은 함수를 다시 돌린다). 쓸 수 있으면 출력 `args` 에
`reviewReuse: {nonce, forRunNonce, receipt}` 가 붙는다 — 그대로 Workflow 에 넣으면 code-reviewer 는 리뷰어를 부르지 않고 합성되고(표시
`via: review-reuse`·커밋 게이트 분류 runNonce, reason 에 재사용 사실), 기록은 전사 대신 커밋 게이트 영수증의 리뷰 키로 조건을 다시 계산해 받는다.
조건은 전부 참이어야 한다:

- PR 모드이고 code-reviewer 를 골랐다(`not-pr`). PR 범위의 기준(merge-base)이 해석됐다(`no-base`).
- 결속된 계획에 `how: review` 항목이 없다(`plan-review`) — 그 항목은 requirements-tracer 가 리뷰어 보고의 `reviewed[]` 로 닫는다.
- 같은 체크아웃의 커밋 게이트 영수증(`branches.<branch>.commit`)의 code-reviewer 가 waived 아닌 PASS 이고(`no-receipt`·`waived`·`receipt-not-pass`),
  그 PASS 가 전사 검증을 거쳐 기록 단계가 리뷰 키(`procedure.reviewReuse`)를 남겼다(`receipt-unverified` — 단축 경로·전사 없는 기록은 키가 없다).
- 그 리뷰의 지적이 0이다 — blocking(`blocking`)도 참고(`has-notes`)도 없다. 영수증은 참고 내용을 남기지 않아 재사용 보고에 다시 실을 수 없으므로
  참고가 있던 PASS 는 재사용하지 않는다.
- 리뷰 키가 같다 — `d`(분류기 laneInputs 의 code-reviewer d: 기준+대상 blob·ENGINE_VERSION·리뷰어 정의 파일 — PR 범위 diff 가 커밋 게이트가 본 diff 와
  같을 때만 같다)(`no-lane-inputs`·`inputs-differ`) · 리뷰 엔진 코드(ENGINE_VERSION·preflight.js·receipt.sh·tests-evidence.py 내용 해시)(`engine-differs`) ·
  리뷰 지시 입력(`laneMeta.code-reviewer` 의 diffRange·forcedBy 밖 전부와 관례 문서 내용 해시)(`review-inputs-differ`).
- 직전 라운드(`--prior`)에 code-reviewer 지적이 없다(`prior-findings`) — PR 라운드에서 리뷰어가 낸 지적을 커밋 게이트 PASS 로 덮지 않는다. 지적 id 로
  보는 이 조건은 prepare(`review_gate`)만 본다.
- 커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드가 없다(`later-review-round`) — gitdir 라운드 원장(`claude-preflight.review-rounds.jsonl`)에서 커밋 게이트
  분류 뒤의 같은 브랜치 PR 분류 중 재사용 표시(reused)가 없는 것을 센다. 기록 단계도 다시 계산하므로 `--prior` 를 빠뜨리거나 classify.sh 직접 분류에
  재사용 표시를 실어도 그 라운드는 덮이지 않는다. 원장이나 커밋 게이트 분류 줄이 없으면 재사용하지 않는다(`no-round-ledger`). 원장 줄은 code-reviewer 를
  고른 분류(classify.sh — 못 쓰면 분류 실패)와 재사용 표시로 기록이 받아진 PR 라운드(receipt.sh record pr — 영수증을 쓴 뒤 reused 표시, 못 쓰면
  기록은 그대로이고 로그 `reviewMark: failed`)가 쓴다. prepare 는 표시를 쓰지 않는다 — 재사용한 라운드가 다른 lane FAIL 로 기록되지 않으면 다음 라운드에서
  리뷰어가 한 번 더 돈다.

하나라도 거짓이면 지금처럼 리뷰어가 돌고 `reviewReuse.reason` 이 그 조건이다. 판정은 관측 로그 `event: review-reuse` 에도 남는다(code-reviewer 를 고른 분류만 — `lane-cache-measure.py` 의 `reviewReuse`).
**끄는 스위치**: `PF_REVIEW_REUSE=0` 이면 재사용하지 않는다(기본은 켬). 기록 단계도 이 값을 보고 재사용 표시를 받지 않는다 — 실행을 더 하는 쪽으로만 움직인다.

## `--review` 의 비용 근거와 PR 생성 이후 구간


옮긴 이유는 **비용**이다. 리뷰 lane 은 변경 파일과 참조 구현을 읽으므로 커밋 하나에 붙는
비용이 다른 lane 과 자릿수가 다르고, 그것이 커밋마다 반복됐다.



**PR 생성 이후 구간은 분류기가 알아서 덮는다.** 훅은 커밋과 PR 생성 두 자리에만 걸려 PR
게이트는 **생성 한 번뿐**이다 — 그 뒤 쌓는 커밋(리뷰 지적을 반영하는 커밋이 정확히 여기다)을
덮는 것은 커밋 게이트밖에 없다. 그래서 이 브랜치에 **PR 게이트 기록이 있으면 플래그 없이도
리뷰한다** (`laneMeta['code-reviewer'].forcedBy = pr-gate-recorded`).

그 기록에 **만료는 두지 않는다.** PR 은 며칠씩 열려 있고, 낡았다는 이유로 리뷰를 멈추면
오래된 PR 일수록 안 보게 된다 — 판단이 안 서면 더 도는 쪽으로 기우는 이 파일의 원칙 그대로다.
