# 관측 로그·엔진 버전·측정 도구 — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

## 관측 로그 (`~/.claude/preflight-log.jsonl`)

`record` 와 `verify` 는 결과를 append-only 로 남긴다. **판정에는 개입하지 않는다** —
로그를 못 써도 게이트 동작은 조금도 달라지지 않는다 (메타테스트로 고정).

- `event: record` / `outcome: recorded` — 통과. `required`·`recorded`·`extraLanes`·`notRun`·`waived`,
  PR 게이트의 등록 레포면 `vaultQueue`(적재 건수 또는 미기록 건수·사유, 경고). 단축 경로 기록이면 `via: fast-path`,
  워크플로 안 기록(`--transcripts-marker`)이면 `via: workflow` (record 이벤트 전부 — 거부 포함)
- `event: record` / `outcome: refused` — 거부와 **사유**
  (`lane-status`, `index-changed`, `qa-worktree-differs`, `no-classification`,
   `branch-mismatch`·`mode-mismatch`·`stale-head`·`classify-schema-old` — 분류가 지금 대상의 것이 아님,
   `no-gate-run` — 워크플로를 안 돌려 lane 결과가 전무, `incomplete-lanes` — 일부 미보고,
   `qa-not-executed` — QA 가 통과로 보고됐는데 전사에 URL 이 실린 실행 명령이 0건,
   `suite-not-run` — 분류기가 정한 회귀 명령을 test-runner 가 부르지 않았다,
   `harness-view-stale` — README 의 하네스 뷰가 뒤처졌다,
   `vault-unregistered`, `plan-changed` — PR 게이트에서 결속된 계획의 claim 이 승인 뒤 바뀜,
   `secret-scan-mismatch` — 기록 단계 재스캔이 분류의 결정론 시크릿 스캔과 다르다(분류 artifact 가 바뀜),
   `secret-scan-base-moved` — PR 모드에서 분류 이후 base 브랜치가 움직여 재스캔 범위가 달라졌다,
   `secret-scan-mode-mismatch` — 기록 단계가 선언 카테고리의 `SECRET_SCAN`(all 분류는 always)으로 다시 구한 모드가
   분류의 `secretScan.mode` 와 다르거나, always 인데 `secret-scanner` 결과가 없거나 SKIPPED·NOT_APPLICABLE 이다
   (`detail` 은 원인 코드 목록 — `lane-missing` 재분류 · `lane-skipped` lane 재실행 · `lane-not-applicable` 카테고리 확인 뒤
   lane 재실행 · `mode-differs` 카테고리 규칙 확인 뒤 재분류),
   `category-mismatch` — 기록 단계가 같은 대상(커밋: 인덱스, PR: HEAD)으로 다시 판정한 카테고리가 분류 artifact 의
   `category` 와 다르다(`declared`·`rejudged`),
   `category-unresolved` — 기록 단계의 카테고리 재판정이 끝나지 못했다(`detail`: `overlap` 겹침 · `load-failed` 적재 실패 ·
   `profile` 프로필 적재 실패·신호 불일치 · `error` 실행 실패),
   `deny-terms-hit` — 기록 단계가 프로필을 다시 읽어 같은 대상으로 돌린 금지어 검사(`deny-terms.sh`)가 HITS 다(`adjustment`·`hits` 수, 금지어 없음),
   `deny-terms-scan-error` — 그 재검사를 끝내지 못했다,
   `deny-terms-mismatch` — 프로필에 이 모드의 `deny-terms` 조정이 있는데 분류에 `denyTerms` 가 없거나 `termsSha256`·조정 id 가 다르다
   (`detail`: `missing` · `terms-sha` · `adjustment`),
   `fast-path-not-empty` — 단축 경로(`via: fast-path`) 기록인데 분류의 필수 lane 이 있거나 실행 결과를 보고했다,
   `via-unknown` — 모르는 기록 경로 표시(`workflow` 를 표식 없이 붙인 경우 포함),
   `lanes-digest-mismatch` — 기록 에이전트 프롬프트의 `pf-record-lanes=` 줄(또는 `--lanes-b64`)의 디코드 바이트가
   `--lanes-sha256` 과 다르거나 lane 결과의 출처 없이 `--lanes-sha256` 만 왔다(워크플로 안 기록),
   `lanes-payload-unresolved` — 표식이 든 기록 에이전트 프롬프트 또는 그 안의 `pf-record-lanes=` 줄이 하나가 아니다(워크플로 안 기록),
   `transcripts-marker-unresolved` — 표식이 든 최근 워크플로 전사 디렉터리가 하나가 아니다(워크플로 안 기록),
   전사를 넘겼을 때만: `no-lane-evidence`·`sequence-violated`·`concealed-promotion`·`transcripts-unreadable`.
   lanes 의 test-runner 항목이 결정론 실행 표시(`{"via":"run-tests","nonce":…}`, `tests-evidence.py` 머리말)를 달 때:
   `tests-no-evidence` — 메인 세션·그 서브에이전트 전사에 정본 wait 의 완료 줄이 든 tool_result 가 없다(echo 흉내·persisted-output·자동 백그라운드 포함, `detail` 로 가른다.
   `non-canonical-cmd` 는 nonce 를 언급한 `run-tests.sh start|wait` 가 정본과 글자가 다른 경우),
   `tests-digest-mismatch` — 완료 줄의 sha256 이 지금 result.json 과 다르다(실행 뒤 결과가 바뀜),
   `tests-stale` — 표시 nonce·result 의 runNonce·tree·분류 사본이 기록하는 분류와 다르거나 start ≤ 완료 ≤ 기록 순서가 어긋났다,
   `tests-tampered` — 정본 start·wait 밖의 Write·Edit·Bash 가 nonce(결과 경로)를 언급했다,
   `tests-evidence-elsewhere` — 완료 줄이 다른 세션·워크플로 전사에만 있다, 또는 대체 탐색에서 후보 전사가 여럿이다.
   test-runner 를 고른 분류에서 표시가 없을 때: `tests-marker-missing` — 그 nonce 의 실행이 FALLBACK 으로 끝난 증거가 없다
   (`cause` 에 검증 사유, 결과가 FALLBACK 이 아니면 `tests-not-fallback`).
   이 경로의 `suite-not-run` 은 result.suites 대조(`detail: result-suites`), `concealed-promotion` 은 result.status 대조(`detail: result-status`)다.
   재사용 표시(`{"via":"run-tests-reuse",…}`)를 달 때: `tests-reuse-invalid` — 기록 단계가 재사용 조건을 다시 계산했더니 맞지 않는다
   (`detail` 은 § 2 「커밋 게이트 결과 재사용」의 사유, 그리고 `lane-status`·`nonce-differs`). recorded 이벤트의 `testsVia`(`run-tests`·`run-tests-reuse`·
   `run-tests-fallback`)와 `testsReusedFrom` 이 증거 경로다)
- `event: tests-reuse` / `outcome: used|not-used` — PR·커밋 게이트 prepare 의 재사용 판정(test-runner 를 고른 분류만). `reason`·`fromNonce`·분류 `runNonce`
- `event: review-reuse` / `outcome: used|not-used` — prepare 의 커밋 게이트 리뷰 재사용 판정(code-reviewer 를 고른 분류만). 같은 필드.
  재사용 기록은 recorded 이벤트의 `reviewVia: review-reuse`·`reviewReusedFrom` 이고, 라운드 원장 reused 표시 결과가 `reviewMark: written|failed` 다. 표시가 맞지 않으면 `review-reuse-invalid`(detail 은 § 2 「커밋 게이트 리뷰 결과 재사용」의
  사유, 그리고 `lane-status`·`agent-ran`·`nonce-differs`)
- `event: review-outlook` / `outcome: reusable|not-reusable|unknown` — commit 모드 prepare 가 `--review` 로 고른 code-reviewer 의 PR 게이트 재사용 전망(안내만, `reason`). 출력의 `reviewReuseOutlook` 과 같은 값
- `event: verify` / `outcome: allowed|denied` — 훅이 실제로 무엇을 통과·차단했는가
- `event: hook` / `outcome: bypassed` — **`PREFLIGHT_SKIP="<사유>"` 로 게이트를 우회한 사건**
  (사유가 함께 남는다. `=1` 같은 형식적 값은 우회가 아니라 `denied` 다)
- `event: hook` / `outcome: denied` — 형태 차단(`add && commit`), 경로 해석 실패, 사유 없는 우회
- `event: hook` / `outcome: hook-unavailable` — receipt.sh 가 없거나 못 돌아 **검사하지 못하고**
  통과시킨 사건. 원인별로 `receipt-missing`·`receipt-not-executable`·`receipt-error` 를 남긴다
- `event: plan_advisory` / `outcome: observed` — 고위험인데 계획이 없는 변경. **분류 시점**에 남으므로
  FAIL 로 끝난 라운드도 표본에 들어간다. 라운드마다 한 건씩 쌓이니 **집계할 때 `repo`+`branch` 로
  dedupe 해라** — `classificationId` 는 내용 해시라 라운드마다 바뀌어 합쳐지지 않는다
- `event: round` / `outcome: classified` — **한 라운드가 시작했다.** 같은 이유로 분류 시점에 남는다:
  세려는 값이 "이 변경에 몇 라운드가 들었는가" 인데 `record` 는 통과한 라운드만 보므로 거기 두면
  셀 수 없다. **결말은 말하지 않는다** — 그건 `record`·`verify` 의 자리다. 집계는
  `repo`+`branch`+`head` 로 묶고 그 안의 서로 다른 `contentDigest` 가짓수를 센다
  (세는 명령은 `docs/backlog.md` 의 `기준을 고치는 비용` 항목에 있다).
  `laneInputs` 는 선택된 lane 마다 `{basis, t, d}`(계산 실패면 `{basis, error}`) — lane 캐시 적중률 측정용이며 분류 artifact 에는 없다.
  `t` 는 대상(커밋: 인덱스, PR: HEAD)만, `d` 는 기준(커밋: HEAD, PR: merge-base)까지 섞은 입력 해시, basis 는
  `files`·`tree`(test-runner)·`round`(pr-quality·requirements-tracer)·`uncacheable`(t·d null). 집계:
  `python3 $P/lane-cache-measure.py --since <YYYY-MM-DD> [--json]`
  게이트 1회당 하위 에이전트 **토큰**은 이 로그가 아니라 워크플로 전사(`~/.claude/projects/*/*/subagents/workflows/wf_*/`)에서 센다 —
  `python3 $P/gate-token-measure.py --window NAME:START:END [--window …] [--json]`(또는 `--since`). 판정에 개입하지 않는 관측 도구이고,
  게이트 에이전트 집합은 classify.sh·preflight.js 에서 파생한다. 분모 정의는 출력 첫 줄에 나온다.
  비용(USD)은 응답마다 모델별 단가로 계산한다 — 단가표는 `token-prices.json`(`--prices <file>` 로 바꾼다), 단가 없는 모델 응답은 0원이 아니라 `unpriced` 로 센다.
  이 비용은 API 단가 기준이라 구독 사용량 한도의 실제 소비와 다를 수 있다 — 금액이 아니라 lane·구간 사이의 상대적 무게로 읽는다. 단가표의 `source`·`asOf` 가 출력 끝에 나온다 — 오래됐으면 출처에서 다시 확인한다.
  그 짝으로 lane 별 **실적**(돈 횟수·FAIL/WARNING 비율·blocking·참고 지적 수·blocking 상위 rule)은 워크플로 기록(`workflows/wf_*.json`)에서 센다 —
  `python3 $P/lane-value-measure.py --window NAME:START:END [--window …] [--tokens] [--json]`. `--tokens` 는 같은 창의 lane 별 총토큰과 blocking 1건당 토큰을 붙인다. 역시 관측 전용이다.
  두 도구 모두 `eval/flip.sh` 의 `flip-run` 처럼 preflight 를 감싸 돈 측정 래퍼 run 을 게이트로 세지 않고 `skipped.measurement` 로 따로 낸다 —
  gate-token 은 label 이 게이트 집합인 run 중 실행 기록의 `workflowName` 이 `preflight` 가 아닌 것, lane-value 는 비 preflight 기록 중 result 에 lanes 가 있는 것. `lane-cache-measure.py` 는 해당이 없다 — flip.sh 는 `PF_LOG` 를 측정 디렉터리로 돌려 이 로그에 쓰지 않는다.
  게이트 **우회**(`PREFLIGHT_SKIP`)는 이 로그의 `hook bypassed` 를 센다 —
  `python3 $P/bypass-measure.py [--since YYYY-MM-DD] [--until YYYY-MM-DD] [--top N] [--max-rate R] [--json]`. 분모는 훅 결정 = `verify allowed`(통과) + `hook bypassed`(우회)이고
  거부(`hook`·`verify denied`)는 분모 밖에서 따로 센다(같은 커밋을 여러 번 시도하면 시도마다). 전체·kind·월(KST)·레포(워크트리는 원 레포로 묶음)·사유 앞 단어별로 낸다.
  `--max-rate` 를 주면 기간 우회율이 그 값을 넘을 때 rc=1(동결 기준용). 관측 전용이다.

위 두 이벤트는 `receipt.sh` 도 훅도 아닌 **`classify.sh`** 가 직접 남긴다 — 게이트 통과를
기다리지 않아야 하는 것들이다. `event: hook` 셋은 훅이 남긴다.

- `event: edit` / `outcome: main|subagent` — 파일 편집 한 번. **`hooks/edit-observe.sh`**(PostToolUse)가 남긴다.
  훅 입력에 `agent_id` 가 있으면 `subagent`(그때 `agentType`), 없으면 `main`. `tool`·`path`·`repo`·`branch`·`sessionId`.
  Bash 는 명령이 편집 모양일 때만 남기고 걸린 패턴을 `bashPattern` 에 적는다(모양 판정이라 근사값).
  **사이드 세션의 편집도 `main` 이다** — 자기 프로세스에서 최상위라서. 판정·차단에는 개입하지 않는다.
  **`subagent` 줄을 통째로 "위임한 편집"으로 세지 마라.** 게이트·QA lane(`test-runner`·`qa-runner` 등)도 검사 중
  임시 폴더를 만들고 지워 같은 `subagent` 로 찍힌다. 위임 구현은 `agentType: implementer` 줄만 센다.
  `general-purpose` 는 구현인지 조사인지 로그로 가를 수 없으므로 따로 둔다. 메인 편집(`main`)은 이 영향을 받지 않는다.
  집계(`outcome`×`agentType`): `python3 -c 'import json,os,collections;r=[json.loads(l) for l in open(os.path.expanduser("~/.claude/preflight-log.jsonl")) if l.strip()];print(collections.Counter((x["outcome"],x.get("agentType")) for x in r if x.get("event")=="edit"))'`

영수증(`.git/claude-preflight.json`)은 매 실행마다 덮어써지므로 **누적 데이터는 이 로그에만 남는다.**
Rev.5 를 논하기 전에 여기서 세어야 할 것: 거부 사유 분포, waiver 빈도, 불필요하게 돈 lane,
게이트 미통과 커밋 시도 횟수. `PF_LOG` 환경변수로 경로를 바꿀 수 있다.

## 엔진 버전 (`ENGINE_VERSION`)

`$P/ENGINE_VERSION` 의 첫 줄(`MAJOR.MINOR`)이 이 게이트 엔진의 버전이다. **손으로 올린다** — 내용 해시로 파생하지 않는
이유는 `DECISIONS.md` 「엔진 버전 표식」.

- `MAJOR` — 기존 레포별 프로필·카테고리가 기대는 엔진 계약을 깨는 변경. `MINOR` — 호환되는 추가.
  그 밖의 엔진 변경(버그 수정·주석·리팩터)은 버전을 올리지 않는다.
- `receipt.sh record` 가 영수증의 브랜치 항목과 관측 로그의 `event: record`(recorded·refused 모두)에
  `engineVersion` 으로 남긴다. 값은 `lib.sh` 의 `pf_engine_version` 하나가 읽는다.
- **기록에서는 판정에 쓰지 않는다.** 파일이 없거나 `MAJOR.MINOR` 형식이 아니면 `null` 로 남기고 기록은 그대로 진행된다
  (meta-test 고정). 단 프로필(엔진·오버레이 `profiles/`)이 있으면 기록의 카테고리 재판정(CONTRACT `category-recheck-at-record`)이
  아래 프로필 결속에서 멈춰 `category-unresolved`(detail `profile`)로 거부된다 — 분류도 같은 이유로 exit 3 이다(meta-test 고정).
- **프로필 결속.** 레포별 프로필은 자기를 만든 엔진 버전을 `engineVersion`(필수, `"MAJOR.MINOR"` 문자열)으로 적는다.
  분류·조회가 프로필을 읽을 때 지금 엔진과 대조해 **MAJOR 가 같고 프로필 MINOR ≤ 엔진 MINOR** 일 때만 적재한다.
  - 프로필 MAJOR 가 낮다 → 엔진 계약이 깨졌다. `DECISIONS.md` 에서 그 MAJOR 의 계약 변경을 보고 프로필을 고친 뒤
    `engineVersion` 을 지금 엔진 버전으로 올린다.
  - 프로필이 엔진보다 새롭다(MAJOR 가 높거나, 같은 MAJOR 에서 MINOR 가 높다) → 설치본 엔진을 그 버전 이상으로 갱신한다.
  - 필드가 없거나 형식이 틀리거나, 프로필이 있는데 `ENGINE_VERSION` 을 못 읽으면 적재하지 않는다.
  - 어느 경우든 형식이 틀린 프로필과 같이 다룬다 — **어느 레포도 분류·조회하지 않고 exit 3**, stderr 에
    `프로필 적재 실패 — …` 와 위 갱신 방법이 나온다. 적재되면 분류·조회 출력의 `profile.engineVersion` 에 실린다.
  - `MAJOR` 를 올리는 변경은 같은 변경에서 `profiles/` 의 모든 프로필을 새 계약에 맞추고 `engineVersion` 을 올린다 —
    안 하면 그 변경의 meta-test(PF6)와 이 레포의 게이트가 멈춘다. 근거는 `DECISIONS.md` 「프로필–엔진 버전 결속」.

## 참고

- 게이트 자신에 대한 회귀 테스트: `$P/meta-test.sh`
- lane 판정 흔들림 측정: `$P/eval/flip.sh` — 고정 입력을 `prepare` 하고 각 `args.json` 으로 이
  워크플로를 k 번 돌린 뒤 `score` 에 결과를 넘긴다. **`agents/<lane>.md` 를 고치면 고친 전후로 잰다** —
  메타테스트는 결정론 코드만 덮고, 정의 변경이 판정을 어떻게 바꿨는지는 이것으로만 보인다.
  측정 결과는 영수증으로 기록하지 않는다. 비용이 lane 실행 k 번이라 자동으로 돌리지 않는다
  lane 의 모델·effort 를 바꿔 비교하려면 `prepare <out> --lane-model=<lane>=<model> [--lane-effort=<lane>=<effort>]`
  로 override 마다 `<out>` 을 따로 만든다(워크플로 `args.laneModel`·`args.laneEffort`). override 가 실린 실행은
  verdict·lane 상태가 `MEASUREMENT_ONLY` 로 나와 영수증에 기록되지 않고(실제 판정은 `lanes[].measuredStatus`),
  데이터 스크립트 적재(`classificationScript`)와 함께 오면 워크플로가 거부한다. 입력이 `<입력>/overlay` 를 들고 오면
  분류는 그 오버레이만 쓴다 — `vault-*` 입력은 엔진 밖 규칙 없이 lane 을 고르게 하는 측정 전용 카테고리를 싣는다.
  `test-runner` 는 재지 않는다 — 판정은 결정론 실행기(`run-tests.sh`)가 내므로 흔들림이 없고, `test-runner` 를 기대하는 입력은
  prepare 가 거부한다. 옛 `node-*`·`overlay-hooks-*` 입력은 `meta-test/fixtures/run-tests/` 로 옮겨 `meta-test/run-tests.sh` RT1·RT2·RT14 가
  결정론 판정(기대 PASS·FAIL)을 고정한다
  측정되는 에이전트 정의는 이 레포가 아니라 **설치본**(`~/.claude/agents`, 오버레이가 덮었으면 오버레이 것)이다 — manifest 의
  `agentSources` 가 실경로를 남기고, 레포 정의와 다르면 prepare·score 가 경고한다
  실행은 `run <out> [--k=N] [--agent=<lane>=<정의 파일>]` 이 헤드리스 세션(`claude -p`)마다 한 번씩 돌리고 `<out>/runs.txt` 를
  남긴다 — 에이전트 정의는 세션 시작 때 고정되므로, 고친 정의는 `--agent` 로 주입해 잰다(manifest `injected`, 정의가 다른 실행은 섞지 않는다)
- 재측정(③) 측정: `$P/eval/flip.sh remeasure-prepare` 로 `eval/claims/remeasure-*.sh` 입력을 만들고 각 `args.json` 으로
  워크플로를 k(≥5) 번 돌린 뒤 `remeasure-score` 에 결과를 넘긴다 — 픽스처별 일치율·기대 불일치 미보고 수가 나온다
- 각 lane 의 판정 기준: `agents/<lane>.md` (로컬 `~/.claude/agents/`, 플러그인 `<plugin>/agents/`)
