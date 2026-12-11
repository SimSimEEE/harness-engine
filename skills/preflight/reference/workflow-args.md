# 워크플로 인자·데이터 스크립트·사실 주장 검사·스냅숏 — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

## PR 사전 검사의 두 검사


PR·all 게이트 prepare 는 run-tests·workflow 행동을 내기 전에 두 검사를 돌린다. 둘 다 워크플로 lane 이 내는 것과 같은 판정이다:

- `format` — `pr-format-check.sh` 를 pr-quality 와 같은 repo·base·`--body-file` 로 돌려 **blocking(error)만** 센다(브랜치명·커밋 형식·본문 lane 이름 등).
  advisory 와 의미 판단(섹션 성격·`gate-exposure`)은 워크플로의 pr-quality 가 지금처럼 본다.
- `plan-qa` — 결속된 계획에 QA 항목이 하나 이상인데 이 계획으로 세는 QA 기록이 0건(다른 계획·읽기 실패 기록은 세지 않고, 이월은 센다).
  기록이 있으면 항목 일부만 덮어도 requirements-tracer 가 판정한다.



- 모든 mode 에서 도는 검사가 둘 더 있다 — 금지어(프로필 deny-terms)와 QA 세션(`--qa-session` 선언이 있을 때). 둘 다 스위치로 끌 수 없다.
  QA 세션 지적 id 는 `qa-session:<status>#<역할>[:<사업지>]` 다.
- 검사기를 돌리지 못하면 막지 않는다(같은 검사를 워크플로 lane 이 한다). 결과는 관측 로그에 `event: precheck`(outcome pass·failed·skipped, rules)로 남는다.
- 금지어 검사(`deny-terms`, 프로필 조정)는 이 두 검사와 별개로 **모든 mode** 에서 먼저 본다 — 분류의 `denyTerms.status` 가 `HITS`·`SCAN_ERROR` 면
  `precheck-failed`(rule `deny-terms/hit`·`deny-terms/scan-error`, findingIds `deny-terms:hit#<where>:<파일|sha7>:<줄>:<목록 줄 번호>`·
  `deny-terms:scan-error`)다. `--no-precheck`·`PF_PRECHECK=0` 으로 끌 수 없고, 판정 불능(SCAN_ERROR)도 막는다. 로그 `rules` 에는 rule 이름만 남는다.
  commit 모드는 이 검사만 돌고, 조정이 없으면 로그 줄도 없다.

## 분류 파일과 gate-args


- 같은 내용이 `<repo>/.git/claude-preflight.classify.json` 에도 남는다 → 영수증이 자동으로 읽는다.
  쓰기를 마치면 stderr 에 `classify-sha256: <hex>` 한 줄이 나온다 — 그 파일 바이트의 sha256 이다(§ 2 파일 경로 입력)



`pf_gate_args`(gate-args)는 test-runner 를 고른 분류에 exit 2 다.

## 워크플로 args 부가 설명 (`runId` · 분류 JSON · 데이터 스크립트 · gate-args)


**`runId` 는 보통 넘기지 않는다.** 실행마다 갈라야 하는 값(재측정 스냅숏 폴더 이름의 꼬리)은 1번의 분류가
호출마다 뽑는 `classification.runNonce` 에서 온다 — 워크플로 스크립트는 `Math.random()`·`Date.now()` 를
쓸 수 없어서(resume 이 같은 값을 재현해야 한다) 난수를 분류기가 만든다. 그래서 **게이트마다 분류를 새로
돌린다.** 같은 분류 JSON 을 겹쳐 돌리는 실측(`eval/flip.sh`)만 실행마다 다른 `runId` 를 넣는다 — 넣으면
`runNonce` 보다 우선한다. 둘 다 없으면 꼬리는 `shared` 다.

**분류 JSON 이 커서 인라인으로 못 넘기면**(PR 모드 분류가 100KB 를 넘는 경우 등) `classification` 대신 데이터 스크립트 경로와
내용 해시를 넘긴다 — `classificationScript`(아래 블록이 쓰는 `claude-preflight.classify.wf.js` 의 절대경로)와
`classificationSha256`(그 classify.sh 실행이 stderr 에 낸 `classify-sha256:` 값). 데이터 스크립트는 classify.json 을 문자열
리터럴 하나로 담은 Workflow 스크립트이고, 워크플로가 `workflow({scriptPath})` 로 불러 바이트를 그대로 받는다 — 에이전트가
내용을 중계하지 않는다. 둘을 함께 주거나 인라인과 섞으면, 또는 옛 `classificationFile` 을 주면 워크플로가 오류로 끝난다.
워크플로는 받은 바이트의 sha256 을 이 값과 대조해 다르면 lane 을 하나도 돌리지 않는다 — 블록을 다시 돌려(같은 인덱스의
`--qa` 재분류 포함) 데이터 스크립트가 덮어써진 경우다.

**데이터 스크립트를 쓰는 폴더는 세션이 읽을 수 있어야 한다** — Workflow 는 작업 폴더와 추가된 폴더 밖의 scriptPath 를
거부한다. 기본값은 대상 레포의 gitdir 이다. worktree 세션처럼 gitdir 가 작업 폴더 밖이면 `PF_CLS_DIR=<세션 scratchpad>` 를
준다. 대상 레포 작업 트리 안(그 `.git` 아래는 제외)은 거부한다 — 작업 트리 파일이 되면 다음 분류에 섞인다.
**중첩은 한 단계다** — `preflight.js` 를 다른 워크플로의 자식으로 돌리면 `workflow()` 가 던져 데이터 스크립트 적재가
실패한다. 그때는 인라인 `classification` 만 쓸 수 있다.
classify.sh 가 0 이 아닌 코드로 끝나면 **args 를 만들지 않고 멈춘다** — 실패한 분류는 파일을 갱신하지 않아 낡은 분류가
남아 있다. 아래 블록이 그 절차다 (1번의 classify 호출을 이것으로 대신한다):

<!-- BEGIN gate-args -->
```bash
# usage: [PF_CLS_DIR=<폴더>] pf_gate_args <repo> <classify.sh 인자…>
#   → stdout: Workflow args 에 합칠 {classificationScript, classificationSha256, snapshots?, snapshotError?}
# 절차(분류 실패면 같은 rc·출력 없음, classify-sha256 필수, 데이터 스크립트 쓰기)는 preflight-run.sh 한 벌이다 — prepare 와 같다.
pf_gate_args() { "$P/preflight-run.sh" gate-args "$@"; }
```
<!-- END gate-args -->

`pf_gate_args <repo> pr --body-file=<초안>` 처럼 1번과 같은 인자로 부르고, 나온 키를 전부 args 에 넣는다(두 키는 `classification` 자리, 스냅숏 키는 그대로).
`selected`·`notSelected` 는 분류 파일에서 읽는다.


## 사실 주장 검사(`claimCheck`)와 재측정(③)


**사실 주장 검사(`claimCheck`)** 는 lane 이 아니라 분류기가 직접 돈다 — 바뀐 `.md`, PR 모드의 커밋
메시지(merge-base..HEAD), `--body-file` 본문, 그리고 커밋 게이트에서 `--msg-file=<커밋 메시지 초안>` 을
주면 그 초안에서 비율·백분율·건수·부재 주장을 뽑고, 붙은 `$ 명령` 블록을 읽기 전용 허용 목록 안에서
다시 돌려 숫자를 대조한다(`claim-extract.sh` → `claim-verify.sh`). 재실행은 OS 샌드박스(macOS `sandbox-exec`: 쓰기·네트워크·허용 밖 실행 금지 / Linux `/usr/bin/bwrap` 최소 루트: 같은 성질, 단 레포 안 실행 파일은 막지 못한다 — DECISIONS.md 「Linux 샌드박스(bwrap)」) 안에서만 하고, 샌드박스가 없는 플랫폼에서는 실행하지 않는다. **판정에 영향이 없다** — 경고는
보고서의 "참고" 로만 나온다. 출처 없는 수치를 지적받으면 명령과 출력을 주장 바로 아래 코드 블록에
`$ 명령` 형태로 붙이거나, 명령을 적을 수 없으면 수치가 아니라 관찰로 고쳐 써라.

**재측정(③)** 은 ②가 못 잡는 경우 — 명령 자체가 틀려 다시 돌려도 같은 숫자가 나오는 경우 — 를 위한 층이다. 분류기가
`claim-remeasure.sh select` 로 대상을 고른다: 추적 중인 `.md` 의 **규칙 줄**(체크리스트 항목, 또는 `하지 마라`·`해야 한다`·
`금지`·`반드시`·`must` 같은 명령·금지 어미가 있는 줄)을 지우거나 바꾼 변경의 비율·백분율·부재 주장이다(`claimCheck.remeasure`).
대상이 있으면 워크플로가 `claim-remeasurer` 에이전트를 **한 번** 부르고(대상은 앞에서부터 상한 K=5 까지, 넘친 수는 보고서에
남는다), 대상이 없으면 부르지 않는다. 에이전트에는 수치를 자리표로 가린 주장 문장과 출처만 가고 원래 명령·출력·숫자는
가지 않는다. 에이전트는 다른 방법으로 다시 재서 모집단·with·without 과 자리 해석만 내고, 일치·불일치·모집단 다름은
워크플로 코드가 숫자로 정한다. 원래 출처 명령과 같은 grep 패턴으로 잰 측정은 `독립성 미확보` 다.
레포 밖 코퍼스는 **등록된 로컬 레포만** 읽는다 — 머신 로컬 `config.json` 의 `remeasureRepos`(`{이름: 경로}`) 또는
`PF_REMEASURE_REPOS=이름=경로,…`. 게이트는 등록 레포를 fetch 하지 않고, 이미 fetch 된 origin 기본 브랜치를 `git archive` 로
임시 폴더에 풀어 그 경로만 에이전트에 준다(마지막 fetch 가 7일을 넘었거나 FETCH_HEAD 가 없으면 사용 불가). 게이트가 끝나면
지운다. **판정에 영향이 없다** — ③은 lane 이 아니고 영수증에 들어가지 않으며, 불일치·모집단 다름·측정 불가·독립성 미확보·
재측정 실패·상한 초과가 전부 보고서의 "참고" 로만 나온다. 불일치를 지적받으면 보고된 측정 방법과 정의를 보고 원래 측정을
다시 확인해라. 근거·한계는 `DECISIONS.md` 2026-11-12.


## 스냅숏


**lane 은 스냅숏을 읽는다(#8).** 체크아웃이 필요한 lane(test-runner)이 있으면 `preflight-run.sh prepare` 가 워크플로 전에
`snapshot.sh` 로 분류가 본 트리(커밋 모드 인덱스, PR 모드 HEAD)를 격리 체크아웃으로 푼다(기준선·변이 체크아웃도 같이) —
경로·트리·만든 분류의 runNonce 는 `args.snapshots`(`{role: {path, tree, runNonce}}`)로, 만들지 못한 사유는 `args.snapshotError` 로 넘어간다. 워크플로는 받은 값을
다시 대조한다(경로 모양 `/pf-snap.<영숫자>`, target·mutation 트리 = 분류 트리, runNonce = 분류의 runNonce) — 통과한 경로만 lane 에 준다. 원본 워킹트리의
미스테이징·미추적 파일은 검사에 들어가지 않는다. 나머지 lane 은 트리 참조(`git show <트리>:<경로>`)로 읽는다.
없거나 대조에 실패하면 원본으로 대체하지 않고 그 lane 을 결과 없음(ERROR)으로 두고 사유를 lane reason 에 남긴다.
**args 의 `snapshots`·`snapshotError` 는 prepare 출력 그대로 넘긴다 — 지우거나 고치지 마라.** **args 를 다시 쓰지 마라 — 라운드마다,
같은 내용을 다시 돌릴 때도 prepare 부터 다시 돌린다.** 기록 성공 뒤 스냅숏은 지워지고 변이 하네스는 변이 체크아웃을 건드린다 —
같은 args 를 재실행·resume 하면 워크플로는 그 경로가 남아 있는지 확인할 수 없다(셸이 없다).
지우는 것은 기록 성공(`receipt.sh record` — 그 분류의 것만)과 다음 prepare 의 정리(등록 뒤 24시간, 또는 만든 워크트리가 사라진 것)다.
등록 파일은 공통 gitdir(`git rev-parse --git-common-dir`)의 `claude-preflight.snapshots` 다 — 작업 워크트리를 지워도 그 스냅숏은 다른 워크트리의 prepare 가 거둔다.


## lane 실행 순서 · 계획 닫힘 사전 점검 · 변이 명세


lane 은 병렬로 돌고, QA 체인(`qa-runner` → `qa-reviewer`)은 Gate lane 과 같은 시각에 시작하되 체인 안에서는 순차다. 결정론 실행이면 기준선 차집합은 run-tests 가 이미 냈고, FALLBACK(에이전트 경로)이면 merge-base 기준선을 먼저 잡는다.
계획에 `how: review` 항목이 있으면 `requirements-tracer` 는 `code-reviewer` 가 끝난 뒤 그 보고를 받아 돈다.
`how: test` 항목이 있으면 `test-runner` 도 같은 방식으로 앞에 선다 — 이때 tracer 는 기준선과 테스트 실행을
기다리므로 게이트가 그만큼 길어진다 (나머지 lane 과는 여전히 병렬이다).
`vault-sync` 는 다른 게이트 lane 이 모두 끝난 뒤, 그중 막는 결과(결과 없음·FAIL·blocking)가 없을 때만 돈다 — 막는 결과가 있으면 부르지 않고 SKIPPED(미룸)로 둔다 (DECISIONS.md 2026-12-04).

**계획 닫힘 사전 점검.** 계획의 `how: test` 항목은 선택 필드 `test`(`<파일>::<테스트 이름>` 또는 그 목록)로 닫을 테스트를
지목할 수 있다. PR 게이트(계획 `FOUND`)의 `after-tests` 가 이를 `result.json` 의 inventory 와 기계로 대조한다(`tests-evidence.py plan_tests` 하나):
대응 없음 → `plan-test-not-run`(위 `tests-failed`), 실패 → 이미 테스트 FAIL 이라 따로 지적하지 않는다, 통과 → 그 항목을 결정론으로 닫아
tracer 프롬프트에 싣는다(tracer 는 다시 판정하지 않는다). `test` 가 없는 항목·이름 목록이 불완전한 실행(pytest·unittest 등, TAP 에 `location` 이 없는 항목이 있는 실행 — `inventoryGaps`)에서
판단할 수 없는 항목은 전처럼 tracer 가 inventory 로 대응시킨다. 커밋 게이트는 점검하지 않는다. 이름 형식: jest 는 fullName(describe 와 제목을
공백 한 칸으로), node TAP 은 `suite > test`, meta-test 회귀 명령은 `✅` 줄 글자(또는 그 `<ID>: ` 앞부분)이고 파일은 레포 상대경로다.
머지 보고(`report pr`)는 verify 축 항목이 전부 결정론으로 닫힌 claim 을 tracer 판정과 무관하게 verify 닫힘으로 센다.

**"변이 확인" 테스트 항목은 변이 명세가 있어야 닫힌다.** 계획 본체 옆에 `<planId>.mutations.json` 을 둔다
(`plan.sh mutations <repo>` 가 경로를 알려 주고 형식을 검사한다):

```json
{"planId": "<계획과 같은 값>", "cmd": "<변이마다 돌릴 테스트 명령>",
 "mutations": [{"name": "M1", "refs": ["R15/test#3"], "patches": [{"file": "src/x.ts", "find": "<정확히 한 번 나오는 원문>", "replace": "<변이>"}]}]}
```

분류기가 명세를 찾으면 `mutate.sh` 를 test-runner 의 회귀 명령으로 확정하고, test-runner 가 격리 worktree 에서
돌린다(원본 경로면 하네스가 거부한다). 기준 실행이 먼저 통과해야 하고, 참조는 그 변이가 **전부** 테스트를 실패시켜야
닫힌다. 컴파일이 잡은 변이(`compile-error`)와 시간 초과(`timeout`)는 테스트가 잡은 것이 아니라 닫지 않는다. 명세를 계획 본문에 넣지 않는 것은 patch 가 코드와 함께 바뀌기 때문이다 — 본문에 넣으면 고칠 때마다 재승인이다.
집계는 코드가 한다 — **결과를 받아 네가 판정을 다시 내리지 마라.**
