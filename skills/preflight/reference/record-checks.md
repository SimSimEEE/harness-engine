# 기록 단계의 검사·표시·vault 대기 목록 — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

## § 4 기록 — 압축된 결과


PASS 이고 워크플로 안 기록이 `RECORDED` 면 결과는 **압축된다**(`compact: true`) — `lanes`·`receiptLanes`·`notes`·`warnings`·`baseline`·`claimRemeasure` 는 반환에 없고
wf json `logs` 의 `pf-full-result: ` 줄에 있다. 판정·`report`·`next`·`blocking`·`findingIds` 는 그대로다. 전체 결과가 필요하면 `args.fullResult: true`. 근거는 DECISIONS.md 「PASS 이고 기록 완료인 결과는 압축해 반환한다」.
record 가 성공하면 그 분류의 스냅숏(prepare 가 만든 체크아웃)을 지운다 — 정리 줄은 stderr 에 나오고 기록 결과와 무관하다.

## § 4 기록 — 표시와 재사용 검증


결정론 실행으로 합성된 test-runner 항목은 표시 `{"via":"run-tests","nonce":…}` 를 단다 — 기록은 그 표시로 메인 세션 전사의 start·wait 실행과
result.json 을 검증한다. test-runner 를 고른 분류에서 표시가 없으면 그 nonce 의 실행이 FALLBACK 으로 끝났을 때만 받고, 아니면 `tests-marker-missing` 이다.
PR 게이트가 커밋 게이트 결과를 재사용했으면 표시는 `{"via":"run-tests-reuse","nonce":<커밋 게이트 실행 nonce>}` 다 — 기록은 표시를 믿지 않고
재사용 조건을 스스로 다시 계산해, 맞지 않으면 `tests-reuse-invalid`(detail 은 그 조건)로 거부한다.
커밋 게이트 리뷰를 재사용했으면 code-reviewer 표시는 `{"via":"review-reuse","nonce":<커밋 게이트 분류 runNonce>}` 다 — 기록은 같은 방식으로 재사용
조건을 다시 계산하고, 전사에 리뷰어 실행이 있으면(리뷰어 결과를 재사용 표시로 바꾼 것) 함께 `review-reuse-invalid` 로 거부한다. 커밋 게이트 기록은
전사로 검증한 code-reviewer PASS 에 리뷰 키(`procedure.reviewReuse` — 지적 수·d·엔진·리뷰 지시)를 남긴다 — PR 게이트 재사용의 근거다.



최소 증거는 **실행 명령 + 실행 시각 + 종료 상태 + 대상**까지다. 출력 내용이 옳은지는 보지
않는다 — 그건 별도 artifact 가 필요하고 최소 증거의 범위를 넘는다.

## § 4 기록 — 절차 검사 표와 결속


기록은 결과만 보지 않는다. **분류가 요구한 절차를 밟았는지**도 본다 — 아래 중 하나라도 어긋나면 거부된다:

| 검사 | 거부 사유 |
|---|---|
| 분류 근거가 있는가 | classify.sh 를 안 돌렸다 — 무엇을 검사해야 했는지 모르면 무엇을 안 했는지도 모른다 |
| 분류가 **이 작업 상태**에 대한 것인가 | `index-changed` — 분류 이후 커밋될 내용(인덱스)이 바뀌었다 → 1번부터 다시 |
| 분류가 **이 브랜치**의 것인가 | `branch-mismatch` — 다른 브랜치에서 만든 분류다 |
| 분류가 **이 모드**의 것인가 | `mode-mismatch` — commit 분류로 `record pr` 하면 PR 전용 lane 이 필수 집합에서 통째로 빠진다. `all` 도 PR 을 대신하지 못한다 |
| 분류가 **이 커밋** 위의 것인가 | `stale-head` — `--amend` 처럼 내용은 같고 커밋만 바뀐 경우 |
| 분류가 **진짜 분류 artifact 인가** | `classify-schema-old` — 위 세 결속은 필드의 **값**에 걸려 있어 값이 비면 조용히 꺼진다. `mode` 는 항상, `branch`·`head` 는 커밋이 있는 레포에서 값을 요구하고, `hasHead` 는 키 자체가 없으면 거부한다 |
| **(PR 게이트) vault 에 연결됐는가** | 미등록 레포다 — `github-project-link` 로 먼저 등록하거나, 추적 대상이 아니면 `config.json` 의 `vaultExempt` 에 슬러그를 넣어 **제외로 기록해라**(개인 도구 레포 등). 통과하는 상태는 `REGISTERED`·`SELF`·`EXEMPT`·`UNKNOWN`(등록 대상을 특정할 수 없음)·`NOT_APPLICABLE`(등록 조회는 그 규칙(`vault_link`)을 가진 카테고리만 하므로 그 밖의 레포는 조회하지 않음)이다. 추적 노트가 없으면 드리프트를 감지할 대상조차 없다. 커밋 게이트는 영향 없다 |
| **(PR 게이트) 계획이 승인된 그대로인가** | `plan-changed` — 승인 뒤 claim(requirements·invariants)이 바뀌었다. `/plan` 으로 새 planId 를 만들어 다시 승인받는다. 미승인(`NONE`)은 막지 않고 추적 보고에 표시만 한다 |
| `selected` lane 이 **전부** 기록됐는가 | 결과 없는 lane 은 통과가 아니라 미실행이다 |
| (전사를 넘겼을 때) lane 이 **실제로 도구를 실행**했는가 | `no-lane-evidence` — 보고는 있으나 검사는 없었다 |
| (전사를 넘겼을 때) 순차 lane 의 **순서**가 맞았는가 | `sequence-violated` — 뒤 lane 이 앞 결과 없이 판정했다 |
| (전사를 넘겼을 때) 승인 흔적 없이 **통과로 승격**되지 않았는가 | `concealed-promotion` — 전사 verdict 는 WARNING/FAIL 인데 `waived` 없이 통과로 기록 |
| 넘긴 전사 경로를 **읽을 수 있는가** | `transcripts-unreadable` — 넘겼는데 못 읽으면 위 검사 셋이 조용히 건너뛰어진다 |
| 커밋될 인덱스가 **분류 때와 같은가** | `index-changed` — 분류 뒤 `git add`·인덱스까지 치우는 `git stash` 로 인덱스가 바뀌었다(다른 세션 포함). 1번부터 다시 |
| 레포 루트에 `make-harness-view.sh` 가 있으면 **인덱스의** README 하네스 뷰가 최신인가 | `harness-view-stale` — `--stdout-from-index` 의 생성 블록이 인덱스 README 의 블록과 다르다. `make-harness-view.sh --write-from-index` 로 재생성하고 **마커 블록만** 스테이징한 뒤(`git add -p README.md`) 1번부터 다시(인덱스가 바뀐다). 통째로 `add` 하면 마커 밖에 있던 미스테이징 수정까지 커밋된다 — 재생성은 마커 밖 본문을 워킹트리에서 그대로 다시 쓴다. 어긋난 줄이 출력과 로그에 남는다. **인자 없이 재생성하면 안 된다** — 그 모드는 워킹트리 입력을 읽으므로 입력에 미스테이징 수정이 있으면 거부가 반복된다. **판정의 입력 셋이 모두 인덱스일 때만 판정한다** — 생성 입력(`agents`·`settings.hooks.json`), 대조 대상(README), 그리고 표를 만드는 **생성기 스크립트 자체**. 워킹트리를 보면 재생성 후 `git add` 를 잊은 커밋을 통과시키고, 남의 미스테이징 수정으로 거부한다. **판정하지 않는 경우**(레포 루트에 생성기가 아예 없는 경우만 조용히 넘기고, 나머지는 사유를 출력한다): `make-harness-view.sh` 가 추적되지 않거나 인덱스와 다른 경우, 인덱스에 README 가 없거나 마커가 없는 경우, 생성기가 0 이 아닌 코드로 끝난 경우(2 인자 오류 · 4 판단 불가)와 실행 실패 |
| (프로필에 이 모드의 `deny-terms` 조정이 있으면) 변경에 금지어가 없는가 | 기록이 프로필을 다시 읽어(분류와 같은 적재기) 같은 대상으로 `deny-terms.sh` 를 다시 돌린다 — 분류 artifact 의 `denyTerms` 는 믿지 않는다. `deny-terms-hit` — 재검사가 HITS(커밋: HEAD 대 인덱스, PR: base..HEAD 의 추가 줄·추가된 경로·커밋 메시지·분류에 남은 `bodyFile`). `deny-terms-scan-error` — 재검사를 끝내지 못했다. `deny-terms-mismatch` — 분류에 `denyTerms` 가 없거나 `termsSha256`·조정 id 가 다시 읽은 목록과 다르다. 단축 경로 기록도 같다. 끌 수 없다 |
| (`--qa` 커밋 게이트) 커밋될 경로의 워킹트리가 인덱스와 같은가 | `qa-worktree-differs` — dev 배포는 워킹트리를 빌드하므로 QA 가 본 것과 커밋될 것이 갈렸다. `git add` 로 맞추거나 되돌린 뒤 배포·`--qa` 분류부터 다시. `--qa` 여부는 분류 artifact 에서 읽는다 |




분류 뒤 인덱스가 바뀌면 재분류한다 — 결속은 커밋될 인덱스(= lane 이 읽은 스냅숏) 하나에 걸려 있다.
**워킹트리에만 있는 차이는 막지 않는다** — 다른 세션의 미스테이징 수정·미추적 파일, 내 파일의 부분 스테이징,
분류 뒤 남의 파일을 `git stash push -u -- <경로>`·`--keep-index` 로 치우는 것 모두 커밋될 내용을 바꾸지 않는다.
대신 `record` 가 **인덱스와 워킹트리 내용이 다른 경로 목록**을 보여 준다 — 고친 뒤 `git add` 를 잊은 내 파일이
그 목록에 있으면 add 하고 1번부터 다시 한다. 영수증의 `seenTree`(lane 이 본 상태)는 분류의 스냅숏 트리다.
대상 아닌 lane 을 더 돌린 것은 막지 않고 `extraLanes` 로 남긴다.

영수증은 **인덱스 트리**에 묶이고, 훅이 읽을 때 lane 완전성을 한 번 더 검사한다 —
`record` 를 거치지 않고 영수증 파일을 직접 써 넣어도 통과하지 않는다.

## vault 대기 목록 (전문)


## vault 대기 목록 — 드리프트는 모았다가 한 번에 반영한다

PR 시점에는 마일스톤 완료가 아직 참이 아니다. 그때 노트 갱신을 강제하면 기능 하나에 vault 커밋이 여러 개 생긴다.
그래서 PR 게이트는 드리프트를 막지 않고 **적재**하고, 반영은 머지 뒤 한 번에 한다.

- **적재** — `record pr` 이 전사의 `vault-sync` 출력(`drifts[]`)을 읽어 그 레포의 대기 목록에 쓴다. lane 이 아니라
  하네스가 쓴다(`vault-sync` 는 `writes: false` 그대로). 등록 레포(`REGISTERED`)만 대상이다 — 미등록·`EXEMPT`·
  `SELF`·`UNKNOWN` 은 파일을 만들지 않는다. 전사를 안 넘기면 드리프트를 읽을 수 없어 그 사실이 보고된다.
- **위치** — `~/.claude/vault-queue/<org>__<repo>.json`. 머신 로컬, origin 슬러그마다 파일 하나(클론·워크트리가 달라도
  같은 파일). 쓰기는 잠금으로 직렬화하고 최대 10초 기다린다. **vault 레포 안에 두지 않는다.**
  같은 레포·노트·필드의 대기 항목은 하나만 남는다(게이트를 다시 돌려도 늘지 않는다). `PF_VAULT_QUEUE_DIR` 로 바꾼다.
- **적재 실패는 기록을 막지 않는다** — 대신 `record` 출력과 관측 로그(`vaultQueue`)에 미기록 건수·사유
  (`lock-timeout`·`io-error`·`no-transcripts` …)·레포가 남는다. 보고에 이 줄이 보이면 사용자에게 전한다.
- **경고** — 그 레포의 가장 오래된 대기 항목 뒤 **머지된 PR 3건 이상** 또는 **7일 이상**이면 `record pr` 이
  `⚠️ vault 미반영 N건` 을 낸다. 막지도, 승인을 요구하지도 않는다. 머지 수는 **근사**다 — gh 를 부르지 않고 이
  체크아웃의 PR 게이트 기록(영수증)으로 센다. 게이트 없이 머지된 PR·다른 클론의 게이트는 빠지고, 게이트만 돌리고
  머지하지 않은 PR 은 들어간다. 7일 기준이 바닥을 받친다.
- **머지 보고** — `report pr` 에 `vault 미반영 N건` 줄(등록 레포만). N 은 반영 중인 항목도 센다 — 반영 vault PR 이
  머지돼야 빠진다.
- **반영** — `vault-batch-sync` 스킬. 대기 목록을 실행 시점의 원격 상태(대상 레포 추적 브랜치·vault `origin/master`)로
  다시 대조해 반영 대상·보류·폐기를 가르고, 사용자 승인 뒤 등록 레포 전체를 vault 커밋 하나·PR 하나로 반영한다.
  결정론 단계(적재·분류·정리·커밋 조립)는 그 카테고리의 `vault-queue.sh` 가 한다.
- `requirements-tracer` 는 이 브랜치에 계획이 결속돼 있을 때만 돈다(`plan.sh resolve` 가 `FOUND`).
  계획이 없거나(`NONE`) 포인터가 가리키는 본체가 없으면(`DANGLING`) 게이트를 막지 않고 사유를 남긴다.
- 절차 검증은 **lane 의 존재 여부**만 본다. 실행 순서(qa-runner → qa-reviewer)는 artifact 로
  관찰되지 않으므로 검증되지 않는다 — 순서가 실제로 문제가 된 적이 생기면 그때 실행 기록을 남긴다.
