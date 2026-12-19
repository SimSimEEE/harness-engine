---
name: preflight
description: 커밋·PR 전 품질 게이트. 결정론적 분류기가 lane 을 고르고 워크플로가 병렬 실행·집계하며, 통과 시 게이트 기록을 남긴다. git commit / gh pr create 는 PreToolUse 훅이 이 기록을 확인하므로, 커밋·PR 전에 반드시 실행한다.
---

# Preflight Gate

커밋·PR 전 단일 진입점.


## reference — 조건·내부 동작·근거 (필요할 때만 연다)

절차·규칙·명령은 이 파일에 있다. 아래는 글자 그대로 옮겨 둔 상세다 — `$P/reference/` 에서 읽는다.

| 파일 | 담은 것 |
|---|---|
| `reference/categories-profiles.md` | 카테고리·조회·표시 훅·프로필·처음 보는 레포 |
| `reference/reuse.md` | 결과·리뷰 재사용 조건과 사유 코드, `--review` 근거 |
| `reference/workflow-args.md` | 사전 검사, 데이터 스크립트·gate-args, claimCheck·재측정, 스냅숏, 계획 닫힘·변이 명세 |
| `reference/record-checks.md` | 기록 표시·재사용 검증, 거부 사유 표·결속, vault 대기 목록 |
| `reference/observability.md` | 관측 로그 이벤트·사유, 엔진 버전, 측정 도구 |
| `reference/design-notes.md` | lane 요약, 규칙을 넣을 때, 수치를 쓸 때, 알려진 한계, 근거 |

**절차를 눈으로 따라 하지 마라 — 하네스가 실행한다.** 네가 하는 일은 셋뿐이다:
분류기를 돌리고, 워크플로를 띄우고, 결과를 영수증에 기록한다.

**무엇을 검사할지 네가 고르지 않는다.** lane 선택은 `classify.sh` 가 결정한다.
같은 변경에 매번 같은 lane 이 도는 것이 이 구조의 전제다.

**기본 경로 — 분류 한 번.** 스테이징 뒤 `$P/preflight-run.sh prepare <repo> commit|pr|all [--round=N] [--prior=<findingIds 파일>] [--no-precheck=format|plan-qa] [classify.sh 플래그…]`
한 번 — 분류하고 다음 행동을 JSON 한 줄로 낸다. `action=recorded` 면 선택 lane 이 0개인 커밋이라 단축 경로 기록(`via: fast-path`)까지
끝났다 — 출력의 `next` 대로 커밋한다(별도 호출). `action=run-tests` 면 테스트를 결정론으로 먼저 돌린다(§ 2 「결정론 테스트 실행」) —
그 끝의 `after-tests` 가 `action=workflow` 또는 `action=tests-failed` 를 낸다. PR 게이트는 같은 트리의 커밋 게이트 결정론 실행이
재사용 조건을 만족하면 `run-tests` 없이 곧바로 `action=workflow`(또는 계획 테스트 사전 점검의 `tests-failed`)를 낸다(§ 2 「커밋 게이트 결과 재사용」) —
test-runner 를 고른 분류의 prepare 출력에는 늘 `testsReuse: {used, reason?}` 한 줄이 있다. code-reviewer 를 고른 분류의 출력에는
`reviewReuse: {used, fromNonce|reason}` 가 있다 — 커밋 게이트 리뷰 PASS 를 재사용하면 `args.reviewReuse` 가 실려 리뷰어를 부르지 않는다(§ 2 「커밋 게이트 리뷰 결과 재사용」). `action=workflow` 면 출력의 `scriptPath`·`args` 를 **그대로** Workflow 에 넣고(§ 2),
결과를 기록한다(§ 4). PR·all 게이트는 그 앞에 사전 검사를 돌린다 — 결정론으로 판정되는 blocking 이 있으면 워크플로도 테스트도 띄우지 않고
`action=precheck-failed` 를 낸다(§ 2 「PR 사전 검사」). 분류가 실패하면 stdout 이 비고 classify.sh 의 종료코드로 끝난다. 단축 경로 조건은 `preflight-fast.sh` 와
같다(commit 이고 `--msg-file` 말고 플래그가 없을 때). worktree 세션이면 `PF_CLS_DIR=<scratchpad>`(미리 만든 디렉터리 — 없으면 "데이터 스크립트 폴더가 없다" 로 멈춘다)를 준다 — `preflight.js` 사본도 거기 생긴다.
근거는 DECISIONS.md 「분류 한 번 — preflight-run.sh prepare」.

**단축 경로만(커밋).** `$P/preflight-fast.sh <repo> commit [--msg-file=<초안>]` 는 같은 판정을 하고, 선택이 있으면 기록하지 않고
exit 10 으로 끝난다. 근거는 DECISIONS.md 「빈 게이트 단축 경로」.

## 0. 순서 — QA 는 배포된 것을 검사한다

```
코드 작성 → dev 배포 → 커밋 게이트 `--qa` → 보고·검토·수정 → 커밋 → PR 게이트 → PR 생성
```

**QA 를 커밋 게이트에서 돌리는 것이 기본이다.** 배포는 커밋을 요구하지 않으므로
(`npm run deploy.<profile>` 는 워킹트리를 빌드해 패키징한다) 이 순서가 가능하고, 이렇게 하면:

→ 자세히: `reference/design-notes.md` § 0 근거 — QA 를 커밋 게이트에서 돌리는 이유


`--qa` 는 **선택**이다. 모든 커밋이 배포를 요구하면 과하다 — 배포 후 **마지막 커밋**에 쓴다.

**PR 게이트는 QA 를 강제하지 않는다.** 2026-09-04~09 실측에서 QA 가 걸린 PR 게이트 10건이
전부 면제됐고(면제율 100%), 면제가 번거로운 두 번은 게이트 전체 우회로 갔다 — `pr-quality`·
`vault-sync` 까지 함께 날아갔다. 강제가 QA 를 만들지 못하면서 우회 유인만 낳았으므로,
지금은 사유를 기록한다:

- 커밋 게이트에서 QA 가 통과했으면 → `qa-done-at-commit-gate`
- 아니면 → 카테고리의 PR 게이트 QA 안내(`QA_HINT` — 예: `not-deployed-at-pr-gate`, dev 배포가 있는 카테고리). 그 밖의 레포는 카테고리 비해당 사유

**강제를 뺀 대신 확인 지점은 머지로 옮긴다.** 강제하던 때는 면제할 때마다 사람이 승인했지만
이제는 조용히 넘어가므로, **code 변경 PR 의 머지 확인을 요청할 때 QA 상태를 반드시 함께 보고한다.**

> 이 PR 은 QA 가 실행되지 않았습니다 (`not-deployed-at-pr-gate`). 머지할까요?

**머지 확인 요청에는 `$P/receipt.sh report pr <repo>` 의 출력을 그대로 붙인다.** 계획이 결속된 PR 이면
"claim N개 중 M개 닫힘 · 열림: …" 이 함께 나온다 — 분모는 계획의 claim 목록이고 닫힘은 전사의 추적 결과로
코드가 센다(계획의 `test` 지목으로 결정론으로 닫힌 테스트 항목은 그 수와 함께 따로 표시된다 — § 2 「계획 닫힘 사전 점검」). 열린 claim 이 있으면 그 목록을 사용자에게 보이고, 그대로 머지할지는 사람이 정한다.
기본은 지금 체크아웃된 브랜치의 기록이다 — 머지 뒤 base 로 돌아왔으면 `report pr <repo> <branch>` 로 브랜치를 넘긴다.

QA 없이 머지할지는 사람이 정한다 — 다만 **모르는 채로 머지되게 두지는 않는다.**
`qa-done-at-commit-gate` 면 그 사실을 보고한다.

vault 등록 레포면 같은 출력에 **`vault 미반영 N건`** 이 함께 나온다 — 그 레포의 대기 목록 항목 수다
(아래 § vault 대기 목록). **머지·배포 뒤 vault 프로젝트 노트에 반영할 일은 대기 목록에 적재하고, 남은 일로 vault PR 을 적지 않는다.**
머지됨·운영 배포됨·마일스톤 완료처럼 게이트가 못 본 관측은 그 레포 카테고리의 `vault-queue.sh add <org/repo> @<항목.json>`
(`kind: "session"`, `observation: "merged"|"deployed"|"milestone"`)로 적재하고, 노트 반영은 `vault-batch-sync`
스킬이 여러 레포를 모아 vault 커밋 하나로 한다. 작업 메모리에도 "남은 것: vault 노트 갱신(wiki PR)" 을 적지 않는다.

vault 문서만 바뀐 PR 은 code 변경이 없으므로 애초에 QA 대상이 아니다.

**리뷰어 승인을 면제받은 vault PR 은 생성에서 끝나지 않는다.** 조직이 vault 레포의 리뷰어 승인 요건을 면제했으면
(그 사실은 vault 카테고리 절차 — 조회 출력의 `procedures` — 에 적힌다) 지정 리뷰어는 승인 게이트가 아니라 알림 대상이 된다.

**면제된 것은 리뷰어 승인이지 사용자 승인이 아니다.** 자체 리뷰 결과를 **사용자에게 보고하고**
확인받은 뒤 머지한다 — 머지는 되돌리기 어려운 외부 행위다.

**자체 리뷰를 PR 코멘트로 올리지 마라.** 리뷰는 사용자에게 하는 것이고, PR 에 쌓으면
리뷰어가 코멘트 체인을 따라가며 진실을 재구성해야 한다. 정정할 일이 생기면 코멘트를
덧붙이지 말고 **PR 본문과 커밋을 고쳐라.**

자체 리뷰는 형식이 아니라 실제 리뷰다: 게이트가 통과했어도 diff 를 직접 읽고, 판단 근거와
**검증하지 못한 것**을 사용자에게 말한다.
**코드 레포는 해당 없다** — 리뷰어 승인도 종전대로 필요하다.

**머지된 원격 브랜치는 지운다** — vault 와 코드 레포 모두 (사용자 정정,
2026-10-15). 머지됐는지 확인한 뒤에만 지운다:

```bash
git fetch origin
git merge-base --is-ancestor origin/<branch> origin/<base> && git push origin --delete <branch>
```

## 1. 분류 (결정론적)

순서는 **고친다 → `git add` → classify → lane → record → commit** 이다. 분류는 워킹트리가 아니라
**커밋될 인덱스**를 검사 대상으로 잡으므로 스테이징이 먼저다. 워킹트리에만 있는 수정과 미추적
파일은 대상이 아니다(미추적은 `untrackedCount` 로 개수만 보인다). PR 모드는 base..HEAD 의 커밋만 본다.
**분류 뒤 인덱스가 바뀌면 재분류한다** — `git add` 를 더 했거나 다른 세션이 스테이징했으면
`record` 가 `index-changed` 로 거부한다.

```bash
P=<이 스킬의 Base directory>   # 로컬 설치는 ~/.claude/skills/preflight, 플러그인이면 <plugin>/skills/preflight
git -C <repo> add <커밋할 파일들>
$P/preflight-run.sh prepare <repo> commit|pr|all [--qa] [--review] [--body-file=<PR 본문 초안>] [--msg-file=<커밋 메시지 초안>]
```

플래그는 `classify.sh` 의 것을 그대로 넘긴다. 분류를 따로 돌린 뒤 다시 돌리지 마라 — prepare 가 분류 결과로 다음 행동(기록 또는 Workflow 인자)까지 낸다.

- `selected` — 돌릴 lane 과 그 lane 이 볼 파일
- `notSelected` — **안 돌리는 lane 과 사유** (기록의 일부다)
- `category` — 대상 레포의 카테고리(`categories/<이름>`, 없으면 `null`). 카테고리에 속한 규칙만 걸린다

**카테고리·프로필.** 레포 성격별 규칙은 카테고리, 레포별 고정·승인된 조정은 프로필이다. **카테고리가 겹치거나 프로필·적재가 틀리면 분류하지 않고 exit 3** 이다 — stderr 원인을 보고 신호·프로필을 고친다. 미리 보기는 `$P/category.sh <repo>`(읽기 전용). 프로필 만들기는 `harness-profile` 스킬이다(훅은 프로필을 쓰지 않는다).

→ 자세히: `reference/categories-profiles.md` § 카테고리·조회·요청 시점 표시 훅 / 프로필 / 처음 보는 레포

`--qa` 는 dev 배포가 **실제로 끝난 뒤에만** 붙인다.

`--qa-session=<역할>[:<사업지>]` 는 QA 가 쓸 세션을 선언한다(`--qa` 와 함께만, 여럿 가능). 카테고리 규칙 `qa_session` 이 보관함에서
경로를 찾아 분류의 `laneMeta['qa-runner'].sessions` 에 싣고, 첫 OK 경로가 qa-runner 의 세션 파일이 된다(`args.qaSessionFile` 을 직접 넘기면 그쪽이 먼저).
없거나 만료면 prepare 가 워크플로·테스트를 띄우기 전에 `precheck-failed`(`qa-session/missing`·`expired`·`error`·`unsupported`)로 막는다 —
`fix` 대로 사용자에게 세션을 요청하고 다시 돌린다. 선언을 빼면 점검도 빠진다(`PF_PRECHECK` 와 무관).

`--review` 는 `code-reviewer` 를 부른다. **커밋마다 돌지 않는다** — 리뷰의 기본 자리는 PR
게이트이고, 거기서는 플래그 없이도 돈다. 커밋 게이트에서는 리뷰를 받고 싶은 커밋에만 붙인다.

- **붙인다**: PR 직전의 **유일한 커밋**(브랜치 첫 커밋) — PR 게이트가 이 리뷰를 재사용할 수 있는 경우가 이때뿐이다(리뷰 입력 d 가 같아야 한다)
- **붙이지 않는다**: 중간 커밋, 이미 커밋이 쌓인 브랜치의 마지막 커밋 — PR 게이트가 어차피 브랜치 전체를 다시 본다. PR 생성 **이후** 커밋은 자동으로 붙으므로 신경 쓸 필요 없다
- **예외로 붙여도 된다**: 설계가 바뀌거나 영속·재시도·부수효과를 건드린 커밋 — 이후 작업이 그 위에 쌓이기 전에 리뷰받는 가치가 있다

prepare 출력의 `reviewReuseOutlook.reusable` 이 `false` 이면(`branch-has-earlier-commits`·`plan-review`) PR 게이트가 이 리뷰를 재사용하지 못한다. 위 예외가 아니면
`--review` 없이 다시 prepare 해도 된다. 이 안내는 선택·판정·기록에 영향이 없다(`--review` 를 막지 않는다). 근거는 DECISIONS.md 2026-12-07.

모르는 플래그는 **거부한다**(exit 2). `--reveiw` 오타가 조용히 무시되면 리뷰를 붙였다고
믿는데 안 도는 것이 이 플래그의 최악의 실패 모드다.

→ 자세히: `reference/reuse.md` § `--review` 의 비용 근거와 PR 생성 이후 구간 (PR 기록이 있는 브랜치는 플래그 없이도 리뷰한다 — `forcedBy = pr-gate-recorded`)

## 2. 게이트 (워크플로)

이 스킬은 Workflow 호출을 지시한다 — 사용자 opt-in 으로 간주한다.

### PR 사전 검사 (`action=precheck-failed`)

PR·all 게이트 prepare 는 워크플로·테스트를 띄우기 전에 두 검사(`format`·`plan-qa`)를 돌린다. 둘 다 워크플로 lane 이 내는 것과 같은 판정이다.
→ 자세히: `reference/workflow-args.md` § PR 사전 검사의 두 검사

걸리면 `action=precheck-failed` 다 — 모양은 `tests-failed` 와 같다(`failed[]` 에 lane·rule·summary·fix, `findingIds` 는 워크플로와 같은 id —
`pr-quality:branch/name`·`pr-quality:commit/format#<sha7>`·`requirements-tracer:qa-records-missing`, `recurrence`, `priorFile`).
고친 뒤 스테이징하고 `next` 의 prepare 명령(`--round=N+1 --prior=<priorFile>`)으로 다시 시작한다. 둘 다 걸리면 둘 다 실린다.

- `--no-precheck=<format|plan-qa>[,…]` — 그 검사만 건너뛴다. prepare 가 소비하고 classify.sh 로 넘기지 않으며, `next` 명령에 그대로 실린다.
  **QA 를 일부러 돌리지 않는 PR** 은 `--no-precheck=plan-qa` 로 다시 시작한다 — tracer 가 지금처럼 돌아 WARNING → 사용자 승인으로 간다.
- `PF_PRECHECK=0` — 사전 검사를 전부 끈다(기본 켬). 끄면 지금 동작 그대로다.

**금지어 검사(`deny-terms`)는 모든 mode 에서 돈다.** 레포 프로필에 `deny-terms` 조정이 있으면 분류가 금지어 검사 결과(`denyTerms`)를 싣고,
`HITS`·`SCAN_ERROR` 면 prepare 가 commit 모드에서도 단축 경로 기록·run-tests·workflow 보다 먼저 `action=precheck-failed`
(lane `deny-terms`, rule `deny-terms/hit`·`deny-terms/scan-error`)를 낸다. `--no-precheck`·`PF_PRECHECK=0` 으로 끌 수 없다.
지적은 위치와 목록 파일의 줄 번호뿐이다 — 금지어를 지우거나 일반 명칭으로 바꾼 뒤 스테이징하고 `next` 로 다시 시작한다.
→ 자세히: `reference/categories-profiles.md` § 프로필

### 결정론 테스트 실행 (`action=run-tests`)

test-runner 가 선택된 분류는 언제나 테스트를 에이전트가 아니라 `run-tests.sh` 가 돌린다 — 실행 방식을 고르는 스위치는 없다.
prepare 출력의 세 명령을 **글자 그대로**, 각각 **별도 Bash 호출**로 실행한다:

1. `startCmd` — 한 번. 일꾼을 띄우고 바로 끝난다.
2. `waitCmd` — 마지막 줄이 `pf-tests-done …` 일 때까지 **같은 명령을 반복**한다(`pf-tests-pending` 이면 다시). `timeout` 을 주지 말고
   `run_in_background` 로 돌리지 마라 — wait 가 스스로 100초 안에 끝나고, 백그라운드·잘린 출력은 증거가 되지 않는다.
3. `afterCmd` — 완료 뒤 한 번(wait 완료 출력의 `next:` 줄과 같다). 다음 행동을 JSON 한 줄로 낸다:
   - `action=workflow` + `args.tests` — PASS. 그 `scriptPath`·`args` 를 그대로 Workflow 에 넣는다. test-runner 는 그 결과로 합성되고 에이전트는 돌지 않는다.
   - `action=workflow` + `args.testsFallback` — 러너를 정하지 못했다. 그대로 Workflow 에 넣는다 — test-runner 에이전트가 돈다.
   - `action=tests-failed` — FAIL. **워크플로를 띄우지 않는다.** `failed[]` 의 `log`·`tail` 을 보고 고친 뒤 `next` 의 prepare 명령
     (`--round=N+1 --prior=<priorFile>`)으로 다시 시작한다. `findingIds`·`recurrence` 는 워크플로 결과의 것과 같은 계산이다.
     `priorFile` 에는 `findingIds` 다음에 직전 라운드의 다른 lane id 가 중복 없이 이어진다 — 이번 라운드에 돌지 않은 lane 의 재발 셈이 끊기지 않는다.
     테스트가 PASS 여도 PR 게이트에 결속된 계획의 `how: test` 항목이 `test` 로 지목한 테스트가 실행 목록(inventory)에 없으면 같은
     `tests-failed` 다 — `failed[].rule` 이 `plan-test-not-run`, `planNotRun` 이 그 참조들이고 `tail` 에 그 파일에서 돈 이름이 있다.
     테스트를 추가하거나 이름을 계획과 맞춘다. 계획의 `test` 를 고치면 승인 대상이 바뀌므로 `/plan` 으로 재승인한다(아래 「계획 닫힘 사전 점검」).

명령을 고치거나 다른 경로로 부르지 마라. 결과 디렉터리(`<공통 gitdir>/claude-preflight.tests/<nonce>/`)를 셸·Write 로 만지지 마라 — 기록 단계가
메인 세션 전사에서 정본 명령과 그 출력을 대조해 `tests-no-evidence`(detail `non-canonical-cmd` 포함)·`tests-tampered` 로 거부한다. 로그는 Read 로 본다.
`afterCmd` 뒤의 출력 후처리(`| jq …`·`> 파일; …` 같은 파이프·리다이렉트·다음 명령)는 받지만, 그 꼬리가 nonce 나 결과 디렉터리(`claude-preflight.tests`)를 언급하면 `tests-tampered` 로 거부한다.
**세 명령의 앞에는 아무것도 붙이지 마라** — `cd <경로> &&`·`PF_OVERLAY_DIR=…`·`env …` 같은 접두를 붙이면 정본과 글자가 달라져 기록이 거부된다
(`afterCmd` 는 `tests-tampered`, start·wait 는 `tests-no-evidence` 의 `non-canonical-cmd`). 거부 메시지는 어느 호출이 문제인지 보여 주지 않으므로 처음부터 지킨다.
명령은 엔진·레포를 절대경로로 담고 있어 `cd` 가 필요 없고, 저장된 분류를 읽으므로 `PF_OVERLAY_DIR` 도 필요 없다(`docs/troubleshooting.md` 7절).
test-runner 에이전트가 도는 것은 after-tests 가 FALLBACK(`args.testsFallback` — 러너를 정하지 못했다)을 낼 때뿐이다.
옛 스위치 `PF_TESTS` 가 환경에 남아 있으면 분류가 exit 2 로 멈춘다(값과 상관없이 — `unset PF_TESTS` 뒤 다시 돌린다).

### 커밋 게이트 결과 재사용 (PR 게이트)

재사용 조건이 맞으면 prepare 가 `action=run-tests` 없이 곧바로 `action=workflow`(`args.tests.reusedFrom`)를 낸다 — 그대로 Workflow 에 넣는다. 아니면 `testsReuse.reason` 이 이유다. 끄는 스위치는 `PF_TESTS_REUSE=0`(기본 켬). 기록 단계가 조건을 다시 계산하므로 표시를 손으로 고치지 마라.

→ 자세히: `reference/reuse.md` § 커밋 게이트 결과 재사용 (조건 목록·사유 코드)

### 커밋 게이트 리뷰 결과 재사용 (PR 게이트)

재사용 조건이 맞으면 prepare 가 `args.reviewReuse` 를 싣고, 그대로 Workflow 에 넣으면 리뷰어를 부르지 않는다. 아니면 `reviewReuse.reason` 이 이유다. 끄는 스위치는 `PF_REVIEW_REUSE=0`(기본 켬). 기록 단계가 조건을 다시 계산한다.

→ 자세히: `reference/reuse.md` § 커밋 게이트 리뷰 결과 재사용 (조건 목록·사유 코드)

**`preflight-run.sh prepare` 의 출력(`action=workflow`)이 이 호출의 인자다** — `Workflow({ scriptPath: <출력의 scriptPath>, args: <출력의 args> })`.
`round`·`priorFindings`·`prBodyFile` 은 prepare 의 `--round=N`·`--prior=<파일>`·`--body-file=<초안>` 에서 채워진다. 아래는 그 인자의 뜻이다.

**scriptPath 는 세션이 읽을 수 있는 자리여야 한다.** Workflow 는 세션의 작업 폴더·추가된 폴더 밖의 scriptPath 를 "읽을 수 있는 파일이 아니다" 로
거부한다. 엔진 체크아웃·설치본이 작업 폴더 밖이면 기본 scriptPath(엔진의 `preflight.js`)가 그렇다 — 심링크 경로로 주거나 Read 로 먼저 읽어도 같다.
정해진 대처는 하나다: prepare 를 `PF_CLS_DIR=<세션이 읽을 수 있고 대상 작업 트리 밖인, 이미 있는 폴더>` 로 **다시** 돌린다(작업 폴더 안 대상 레포의 gitdir —
`git rev-parse --absolute-git-dir` — 또는 세션 scratchpad). prepare 가 `preflight.js` 의 같은 바이트 사본을 그 폴더에 만들어 scriptPath 로 내고,
`action=run-tests` 면 after-tests 가 같은 값을 낸다. 인라인 `script` 로 옮겨 적거나 손으로 복사하지 않는다 — 16만 바이트를 다시 쓰면 글자가 바뀔 수 있고,
손 사본은 엔진이 바이트가 같다고 보증하지 않는다(prepare 사본을 확인하려면 `cmp <엔진의 preflight.js> <scriptPath>`).

```
Workflow({ scriptPath: "$P/adapters/claude-code/preflight.js" 의 절대경로 (심링크면 원본 경로; 읽을 수 있는 파일이어야 한다),
           args: { repo, mode, round, classification: <1번의 JSON 그대로>,
                   snapshots: <prepare 가 만든 체크아웃 {role: {path, tree, runNonce}}>, snapshotError: <만들지 못한 사유>,
                   priorFindings: <직전 라운드 결과의 findingIds>,
                   prBodyFile: <PR 게이트: 본문 초안 파일의 절대경로>,
                   runId: <같은 분류·라운드를 겹쳐 돌릴 때만 — 실행마다 다른 문자열>,
                   tests | testsFallback: <after-tests(재사용이면 prepare)가 넣는다 — 고치지 마라>,
                   reviewReuse: <prepare 가 커밋 게이트 리뷰 재사용 때 넣는다 — 고치지 마라> } })
```

`runId`·분류 JSON 이 커서 인라인으로 못 넘길 때(`classificationScript`·`classificationSha256`)·데이터 스크립트 폴더(`PF_CLS_DIR`)·gate-args 블록은 prepare 가 args 에 채운다 — 손으로 만들 때만 상세를 본다.
→ 자세히: `reference/workflow-args.md` § 워크플로 args 부가 설명 (`runId` · 분류 JSON · 데이터 스크립트 · gate-args)

**PR 게이트에서는 본문 초안을 먼저 파일로 쓰고 `prBodyFile` 로 넘긴다** — 분류기에도 `--body-file=<같은 파일>` 로 준다(본문만 고친 라운드가 라운드로 세진다). 그리고 PR 은 **그 파일로**
만든다(`gh pr create --body-file <같은 파일>`) — 검사한 본문과 올라가는 본문이 같아진다.
안 넘기면 본문 섹션은 검사되지 않고 `pr-quality` 가 `body/not-provided` 참고 하나만 남긴다
(막지 않는다). 넘긴 파일을 못 읽거나 비어 있으면 `body/unreadable` 로 막는다.


사실 주장 검사(`claimCheck`)·재측정(③)은 판정에 영향이 없고 보고서의 "참고" 로만 나온다. 출처 없는 수치를 지적받으면 `$ 명령` 과 출력을 주장 바로 아래 코드 블록에 붙이거나, 명령을 적을 수 없으면 관찰로 고쳐 써라.
→ 자세히: `reference/workflow-args.md` § 사실 주장 검사(`claimCheck`)와 재측정(③)

**args 의 `snapshots`·`snapshotError` 는 prepare 출력 그대로 넘긴다 — 지우거나 고치지 마라.** **args 를 다시 쓰지 마라 — 라운드마다,
같은 내용을 다시 돌릴 때도 prepare 부터 다시 돌린다.** 기록 성공 뒤 스냅숏은 지워지고 변이 하네스는 변이 체크아웃을 건드린다 —
같은 args 를 재실행·resume 하면 워크플로는 그 경로가 남아 있는지 확인할 수 없다(셸이 없다).

→ 자세히: `reference/workflow-args.md` § 스냅숏

계획의 `how: test` 항목이 `test` 로 지목한 테스트가 실행 목록에 없으면 PR 게이트의 `after-tests` 가 `plan-test-not-run`(`tests-failed`)을 낸다 — 위 「결정론 테스트 실행」. "변이 확인" 항목은 `<planId>.mutations.json` 이 있어야 닫힌다(`plan.sh mutations <repo>` 가 경로·형식을 알려 준다).
→ 자세히: `reference/workflow-args.md` § lane 실행 순서 · 계획 닫힘 사전 점검 · 변이 명세

집계는 코드가 한다 — **결과를 받아 네가 판정을 다시 내리지 마라.**

## 3. 판정 처리

| verdict | 할 일 |
|---|---|
| `PASS` | **보고하고 승인받은 뒤** 4 로 간다 (아래 § 커밋 전 보고) |
| `FAIL` | blocking 을 고치고 **1번부터** 다시. 부분 재실행 금지 |
| `NEEDS_CONFIRM` | warning 을 사용자에게 보이고 승인받는다. **승인 없이 넘기지 마라** |

**다음 라운드에는 직전 결과의 `findingIds` 를 `priorFindings` 로, `round` 를 +1 해서 넘긴다.**
FAIL 이든 참고만 남은 PASS 든 같다. 그래야 결과의 `recurrence` 가 직전 지적 중 무엇이 다시
나왔고(재발) 무엇이 사라졌는지(해소) 코드로 센다 — 안 넘기면 `null` 이고 아무도 세지 않는다.
재발이 있으면 보고에 그 id 를 그대로 적는다. 한 브랜치에서 9라운드를 두 인자 없이 돌려
같은 부류가 라운드를 넘어 반복됐는데 아무도 몰랐던 적이 있다(2026-09-10).

### 참고(`blocking: false`)는 라운드를 열지 않는다

**blocking 이 0이면 참고가 몇 건이든 그것을 이유로 라운드를 다시 열지 마라.** 보고서의
"참고 (판정에 영향 없음)" 절은 다음 라운드의 할 일 목록이 아니다 — 고치면 새 코드가 생기고
새 코드는 새 검토 표면이라 또 참고가 나온다. 이 회귀의 실측 근거는 `docs/backlog.md` 첫머리에
있다(그쪽이 정본이다. 여기는 게이트를 돌리는 자리에서 그 자리를 가리킬 뿐이다).

참고를 **버리라는 말이 아니다.** `docs/backlog.md` 의 열림 항목으로 등록한다 — 재현 명령·
닫는 방법·**먼저 셀 지표**까지 함께 적어야 나중에 근거 없이 손대지 않는다. 쌓인 것은
따로 모아 한 커밋으로 처리한다.

**예외는 이번 변경이 만든 회귀다.** 비차단으로 보고됐어도 그건 이번 라운드에서 고친다 —
내가 넣은 결함을 백로그로 미루는 것은 남에게 넘기는 것이다. 2026-09-16 에 `--review` 를
넣으면서 `all` 모드의 리뷰 대상이 `logic` 에서 `changed` 로 넓어진 것이 참고로 올라왔고,
이번 변경이 만든 것이라 그 자리에서 고쳤다.

### `FAIL` 을 고치기 전에 — 집합을 먼저 세라

**지목된 사례를 고치지 마라. 그 통제가 걸리는 집합 전체를 열거하고, 열거한 것을 보인 뒤 고쳐라.**

→ 자세히: `reference/design-notes.md` § 3 근거 — 집합을 먼저 센다

열거하는 방법은 통제의 성격이 정한다 — 값의 집합이면 그 어휘의 **정본 한 곳**에서 파생시키고
(손으로 적으면 갈린다), 코드 위치의 집합이면 `grep` 으로 같은 판정을 하는 자리를 전부 찾는다.



### 커밋 전 보고 — `PASS` 도 예외가 아니다

**게이트 통과는 커밋 허가가 아니다.** `PASS` 는 "검사한 lane 이 결함을 못 찾았다" 이지
"이 변경을 담아도 된다" 가 아니다. 무엇을 담을지 보고하고 **사용자 승인을 받은 뒤** 커밋한다.

보고에 넣을 것:

- **동작이 무엇이 바뀌는가** — 파일 목록이 아니라 동작으로 쓴다
- 게이트가 이번에 **무엇을 잡았고 어떻게 고쳤는가**
- **검증하지 못한 것** — 라이브로 못 태운 경로, 스텁으로만 덮은 것, 외삽 불가 범위
- **계약·공개 표면이 바뀌면** 그 사실과 영향 범위

`NEEDS_CONFIRM` 의 warning 승인과는 **별개다** — 그건 waiver 이고 이건 커밋 자체의 승인이다.
`PASS` 인데 warning 이 없어도 보고는 한다.

근거: 같은 세션에서 게이트가 `PASS` 를 준 뒤에도 설계 방향을 통째로 뒤집은 적이 있고
(토큰 영속 → `orderNo` 재조회), `PASS` 상태의 커밋 메시지에 검증되지 않은 주장을 적은 적도 있다.
범위·설계 판단은 게이트가 아니라 사람이 한다.

승인받았으면 그 lane 만 이렇게 바꿔 기록한다 — 승인 사실이 기록에 남아야 한다:

```json
{"status":"PASS","waived":true,"originalStatus":"WARNING","reason":"<사용자가 승인한 내용>"}
```

## 4. 기록 (PASS 일 때만)

**워크플로 결과의 `recorded.status` 가 `RECORDED` 면 기록은 끝났다** — PASS 면 워크플로의 기록 에이전트가 아래와 같은
검사로 `receipt.sh record` 를 이미 돌렸다(로그·영수증 `via: workflow`). record 를 다시 부르지 말고 커밋 전 보고(§ 3)를 거쳐
커밋으로 간다(별도 Bash 호출). `REFUSED`·`ERROR`·`NOT_RUN`·`SKIPPED` 면 아래 절차대로 메인이 기록한다 — `recorded.output` 에 거부 사유가 있다.
`NOT_RUN` 은 기록 에이전트가 명령을 돌리지 않았다는 뜻이다(출력에 receipt.sh 의 실행 표식이 없다) — receipt.sh 의 거부가 아니다.
근거는 DECISIONS.md 「워크플로 안에서 기록」.
PASS 이고 `RECORDED` 면 결과는 압축된다(`compact: true`) — 판정·`report`·`next`·`blocking`·`findingIds` 는 그대로이고, 전체 결과가 필요하면 `args.fullResult: true`. record 가 성공하면 그 분류의 스냅숏은 지워진다.


```bash
$P/receipt.sh record commit|pr <repo> @<lanes.json> "" <워크플로 전사 디렉터리>
```

`lanes.json` 은 워크플로가 준 `receiptLanes` 를 **그대로** 쓴다. 손으로 줄이거나 채우지 마라.

**전사 디렉터리는 Workflow 결과의 `Transcript dir` 을 그대로 넘긴다.** 이걸 넘기면 기록이
lane 의 **보고**가 아니라 **실행 사실**을 본다 — 각 lane 이 실제로 도구를 실행했는지, 순차 lane 의
순서가 맞았는지, 승인 흔적 없이 통과로 승격되지 않았는지.

안 넘겨도 기록은 되지만 그만큼 검증이 약해진다. **넘겼는데 경로를 못 읽으면 거부한다** —
"안 넘긴 것"(약한 검증을 의도적으로 택함)과 "넘겼는데 못 읽은 것"(사고)은 다르기 때문이다.

**`--qa` 커밋 게이트는 QA 기록을 남긴다** — `<git-common-dir>/claude-preflight.qa/<indexTree>.json`.
시나리오는 전사의 QA 출력에서만 읽는다(전사를 안 넘기면 남지 않는다). 브랜치에 계획이 결속돼 있으면
계획의 `how: qa` 항목(`R2/qa#1`) 중 통과·실패·미실행·덮이지 않음을 코드가 세어 기록 출력에 보인다.
**덮이지 않은 항목이 있으면 커밋 전 보고에 넣는다** — 지금은 막지 않는다.

`record` 가 거부하면 출력의 사유 코드로 원인을 찾는다. 분류가 이 작업 상태·브랜치·모드·커밋의 것이 아니면(`index-changed`·`branch-mismatch`·`mode-mismatch`·`stale-head`) **1번부터 다시** 분류한다. `harness-view-stale` 이면 `make-harness-view.sh --write-from-index` 로 재생성하고 **마커 블록만** 스테이징한 뒤(`git add -p README.md`) 1번부터 다시 한다 — 인자 없이 재생성하지 마라. `qa-worktree-differs` 는 `git add` 로 맞추거나 되돌린 뒤 배포·`--qa` 분류부터 다시 한다.

분류 뒤 인덱스가 바뀌면 재분류한다 — 결속은 커밋될 인덱스(= lane 이 읽은 스냅숏) 하나에 걸려 있다.

대신 `record` 가 **인덱스와 워킹트리 내용이 다른 경로 목록**을 보여 준다 — 고친 뒤 `git add` 를 잊은 내 파일이
그 목록에 있으면 add 하고 1번부터 다시 한다. 영수증의 `seenTree`(lane 이 본 상태)는 분류의 스냅숏 트리다.

→ 자세히: `reference/record-checks.md` § 4 기록 — 절차 검사 표와 결속 / 표시와 재사용 검증

## 게이트는 내부 도구다 — 바깥 글에 이름을 쓰지 마라

`secret-scanner`·`vault-linter`·`pr-quality` 같은 lane 이름과 "게이트 통과" 같은 상태는
**이 머신에서만 쓰는 도구**다. **PR 본문·커밋 메시지·PR 코멘트에 쓰지 마라** — 팀은 그게
무엇인지 모르고, 판단에 아무것도 보태지 않으면서 공용 히스토리에 남는다.

- 게이트 실행 결과는 **사용자에게만** 보고한다 (기록은 영수증과 관측 로그에 남는다)
- 변경의 *대상*이 에이전트 정의여도, 바깥 글에는 도구 이름 대신 **무엇이 문제였는지**를 쓴다
  (예: "`code-reviewer.md` 에서 이관" → "규칙이 정본 없이 흩어져 있었다")

## 역할 분담 — 메인은 분해·승인·판정, 구현은 위임

게이트에서 메인이 분류·워크플로 실행·기록만 하고 검사는 lane 에 맡기듯, **구현도 메인이 쥐지 않는다.**
메인 컨텍스트에는 판정에 필요한 것만 남긴다.

| 메인이 한다 | 위임한다 (`agents/implementer.md` 또는 하위 세션) |
|---|---|
| 작업 분해·PR 단위 결정 | 코드·문서 편집 |
| 계획 claim 확정 (`/plan`) | 테스트 작성·변이 확인 |
| 사용자 승인 (커밋·머지·운영 배포) | rebase·충돌 해결 |
| 보고 판정 — diff·PR 상태·테스트 출력과 대조 | 회귀 실행 |

메인이 직접 편집하는 예외는 둘뿐이다.

- **한두 줄 수정** — 지시서를 쓰는 비용이 수정 비용보다 큰 경우
- **메인이 방금 진단한 결함** — 넘기면 받는 쪽이 같은 조사를 다시 한다

위임받은 쪽은 커밋·푸시·머지를 하지 않고 승인을 대신하지 않는다. 승인은 사용자가 메인에 준다.
`implementer` 에는 계획 claim·대상 파일·작업 위치(격리 워크트리)를 넘기고, 돌아온 diff 요약·검증 명령·
검증하지 못한 것을 `git diff --cached` 와 테스트 출력에 대조해 판정한다.

메인의 직접 편집은 `edit-observe.sh` 가 관측 로그에 `event: edit` 로 남긴다(아래 「관측 로그」).
세는 것은 이 관측이 생긴 뒤부터다 — 그 전 수치는 쓰지 않는다.

## 하드 규칙

- **`git add` 와 `git commit` 을 같은 Bash 호출에 넣지 마라.** 훅은 명령 실행 **전**에 인덱스를
  검증하므로 `git add x && git commit` 은 검사되지 않은 내용을 통과시킨다. 훅이 이 형태를 deny 한다.
- `git commit -a` / `-am` 도 같은 이유로 deny 된다. 스테이징은 언제나 별도 호출이다.
- **커밋·PR 대상 레포는 리터럴 절대경로로 적어라: `git -C /abs/repo commit …`.** 훅은 명령을
  실행하지 않고 읽으므로 `$repo`·`$W` 같은 셸 변수나 같은 줄의 `R=/x; cd $R` 대입을 풀지 못하고
  deny 한다. 훅 deny 93건 중 71건이 이 `unresolvable-dir` 였다 — 실수가 아니라 표기 습관이 막힌 것이다.
- FAIL 이거나 승인 없는 WARNING 상태에서는 **절대 record 하지 마라.**
- 우회에는 **사유가 필요하다**: `PREFLIGHT_SKIP="revert commit" git commit -m "..."`.
  `PREFLIGHT_SKIP=1` 같은 형식적 값(4자 미만, `1`/`y`/`true`/`skip`)은 **deny 된다.**
  사유는 관측 로그에 남는다 — 흔적만 남고 이유가 없으면 나중에 "왜 건너뛰었나"를 셀 수 없다.
- **사용자 확인 없이 우회하지 마라.** 정당한 경우: 게이트와 무관한 파일만 바뀐 경우
  (`.gitignore` 등), 충돌 해결 커밋, revert.

## lane 요약 (진실원은 `classify.sh`, 아래는 읽는 사람을 위한 요약이다)

→ 자세히: `reference/design-notes.md` § lane 요약

## 규칙을 넣을 때 — blocking 은 위반율만으로 정하지 않는다

규칙을 넣는 것과 막는 것은 다른 결정이다 — 위반율·영향도·복구 비용·자동 수정 가능성 네 축을 함께 본다(위반율은 강제 비용의 축이지 정당성의 축이 아니다).
→ 자세히: `reference/design-notes.md` § 규칙을 넣을 때

## 수치를 쓸 때 — 재현 가능한 명령의 출력만 수치다

**수치 주장은 재현 가능한 명령의 출력이어야 한다. 명령을 적을 수 없으면 수치를 쓰지 마라.**

→ 자세히: `reference/design-notes.md` § 수치를 쓸 때

## 알려진 한계 — 알고 쓰는 것과 모르고 당하는 것은 다르다

→ 자세히: `reference/design-notes.md` § 알려진 한계

## vault 대기 목록 — 드리프트는 모았다가 한 번에 반영한다

PR 시점에는 마일스톤 완료가 아직 참이 아니다. 그때 노트 갱신을 강제하면 기능 하나에 vault 커밋이 여러 개 생긴다.
그래서 PR 게이트는 드리프트를 막지 않고 **적재**하고, 반영은 머지 뒤 한 번에 한다.

- **적재 실패는 기록을 막지 않는다** — 대신 `record` 출력과 관측 로그(`vaultQueue`)에 미기록 건수·사유
  (`lock-timeout`·`io-error`·`no-transcripts` …)·레포가 남는다. 보고에 이 줄이 보이면 사용자에게 전한다.

→ 자세히: `reference/record-checks.md` § vault 대기 목록 (전문)

## 관측 로그 (`~/.claude/preflight-log.jsonl`)

`record` 와 `verify` 는 결과를 append-only 로 남긴다. **판정에는 개입하지 않는다** —
로그를 못 써도 게이트 동작은 조금도 달라지지 않는다 (메타테스트로 고정).

→ 자세히: `reference/observability.md` § 관측 로그 (이벤트·거부 사유 목록·집계 명령)

## 엔진 버전 (`ENGINE_VERSION`)

엔진 버전은 `$P/ENGINE_VERSION` 첫 줄(`MAJOR.MINOR`)이고 프로필의 `engineVersion` 과 결속된다 — 어긋나면 분류·조회가 exit 3(`프로필 적재 실패`)이다.
→ 자세히: `reference/observability.md` § 엔진 버전 (`ENGINE_VERSION`)

## 참고

- 게이트 자신에 대한 회귀 테스트: `$P/meta-test.sh`

- 각 lane 의 판정 기준: `agents/<lane>.md` (로컬 `~/.claude/agents/`, 플러그인 `<plugin>/agents/`)

→ 자세히: `reference/observability.md` § 참고 (측정 도구·eval)
