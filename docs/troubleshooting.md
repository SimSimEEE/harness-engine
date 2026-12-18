# 문제 해결 — 증상 → 원인 → 조치

처음 쓰는 운영자용이다. 증상은 엔진이 실제로 내는 거부 사유·메시지이고, 따옴표 안 글자는 소스에서 옮긴 것이다.
경로는 이 레포 기준이다. 출처는 파일과 함수(함수 밖 최상위 코드면 그 분기·변수 이름)로 적고 줄 번호는 적지 않는다 — 줄은 소스가 바뀌면 낡는다.
조치는 이 문서에서 끝난다. 출처는 엔진을 고칠 사람을 위한 것이고, 정확한 자리는 따옴표 안 문자열로 찾는다(`grep -n '<문자열>' <파일>`).
설계 배경은 [`design.md`](design.md), 단계별 절차는 `skills/preflight/SKILL.md`.

**먼저 알아 둘 것**

- 게이트 흐름: `classify.sh`(lane 선택) → 워크플로 실행 → `receipt.sh record`(절차 검증·영수증) → 훅이 `git commit`·`gh pr create` 직전에 `receipt.sh verify` 로 재검증.
- 커밋 거부는 두 곳에서 나온다 — **훅**(명령 모양·영수증 없음, `hooks/preflight-gate.sh`)과 **record**(`게이트 기록 거부 — …`, `skills/preflight/receipt.sh`). 어느 쪽인지부터 가른다.
- 거부 사유 대부분의 조치는 같다: 인덱스·브랜치·커밋이 분류 때와 달라진 것이므로 **`classify.sh` 부터 게이트를 다시 돌린다.**
- 사유 없는 우회(`PREFLIGHT_SKIP`)는 사용자 승인 없이 쓰지 않는다. 우회 사유는 관측 로그에 남는다.
- 소요 시간: 첫 게이트는 테스트 대기(`run-tests.sh wait` 반복) 때문에 한 시간 넘게 걸릴 수 있다. wait 가 `pf-tests-pending` 을 여러 번 내는 것은 고장이 아니다.

## 1. 훅이 `git commit`·`gh pr create` 를 막는다

훅이 내는 문장은 `preflight commit 게이트 미통과: <사유>. <안내>` 꼴(`hooks/preflight-gate.sh` 본문 끝의 영수증 판정)이거나 아래 명령 모양 거부다.
훅의 판정은 함수가 아니라 본문(최상위 코드)에 있다 — 아래 출처는 그 안의 분기·변수 이름이다.

### 1.1 명령 모양 거부 (게이트 기록 확인 전)

- **"같은 명령 안에서 인덱스를 바꾼 뒤 commit 한다"** — `hooks/preflight-gate.sh` 본문 `kind=commit` 분기의 `split_reason`
  - 원인: 한 Bash 호출에 `git add`·`rm`·`mv`·`restore`·`reset`·`stash`·`apply` 와 `git commit` 이 같이 있다(예: `git add x && git commit -m y`). 훅은 명령 **실행 전** 인덱스를 검증하므로 add 된 내용은 검사되지 않는다.
  - 조치: `git add` 를 별도 Bash 호출로 분리하고, 게이트를 통과한 뒤 `git commit` 만 단독 호출한다. 메시지 앞에 `preflight 게이트를 우회할 수 있는 형태다:` 가 붙는다(같은 분기의 `REASON`).
- **"commit -a/--all 은 commit 시점에 스테이징한다"** — 같은 `split_reason`
  - 원인: `git commit -a`·`-am`·`--all`. commit 시점에 스테이징되어 검증한 인덱스와 달라진다.
  - 조치: 파일을 `git add <경로>` 로 먼저 스테이징(별도 호출)하고 `-a` 없이 커밋한다.
- **"명령이 지정한 대상 디렉터리를 해석하지 못했다: [<경로>]"** — 본문의 대상 디렉터리 해석(`dir` 이 디렉터리가 아닐 때, 로그 `unresolvable-dir`)
  - 원인: `git -C "$REPO" commit` 처럼 셸 변수가 든 경로. 훅은 변수를 확장하지 못한다. 그대로 두면 다른 레포의 영수증으로 판정될 수 있어 막는다.
  - 조치: `git -C <절대경로> commit …` 으로 쓰거나 그 디렉터리에서 직접 실행한다.
- **"대상 레포를 특정하지 못했다: 명령에 `git -C <경로>` 나 `cd` 가 없어 …"** — 본문의 홈 폴백 검사(`dir_explicit=0`, 로그 `cwd-fallback-to-home`)
  - 원인: 대상 경로 없이 실행했는데 현재 디렉터리가 홈이고 홈이 git 레포다.
  - 조치: `git -C <절대경로>` 로 대상을 명시한다.
- **"커밋 호출을 찾았지만 대상 레포를 읽을 수 있는 형태가 아니다"** — 본문 `kind=commit-unparsed` 분기 · **"`git` 과 `commit` 사이에 `-C <절대경로>` 말고 다른 전역 옵션이 있다"** — `kind=commit-global-option` 분기(`-c k=v`·`--git-dir`·`--work-tree`)
  - 조치: `git -C <절대경로> commit …` 형태로만 쓴다. 커밋 설정은 `git config` 로 미리 바꾼다.
- **"한 Bash 호출에 커밋은 하나만."** — `kind=commit-multiple` 분기 · **"셸 `-c` 인자(…)나 `eval` 안에 커밋 호출이 있다."** — `kind=commit-nested-shell` 분기
  - 원인: 호출에 `git commit` 이 둘 이상 있거나, 메시지 본문의 `git commit` 글자·셸 `-c` 안의 커밋이 잡혔다.
  - 조치: 커밋마다 별도 호출, 메시지는 `-F <파일>`(파일은 별도 호출이나 파일 쓰기 도구로 만든다), 셸로 감싸지 않는다.
- **"커밋 호출 앞에 `GIT_` 환경변수 할당이 있다"** — `kind=commit-git-env` 분기
  - 받는 것은 작성자·날짜 변수(`GIT_AUTHOR_NAME`·`GIT_AUTHOR_EMAIL`·`GIT_AUTHOR_DATE`·`GIT_COMMITTER_*`)뿐이다. 나머지 `GIT_*` 는 지우고 다시 실행한다.

### 1.2 `PREFLIGHT_SKIP` 가 거부된다

- **"우회에는 사유가 필요하다. `PREFLIGHT_SKIP=1` 은 더 이상 통하지 않는다 …"** — `hooks/preflight-gate.sh` 본문의 `PREFLIGHT_SKIP` 우회 판정(`skip_reason`, 로그 `bypass-without-reason`)
  - 원인: 값이 형식적이다. 거부되는 값: 빈 값 · `1` · `0` · `y` · `Y` · `yes` · `YES` · `true` · `TRUE` · `skip` · `SKIP`(같은 블록의 `case` 목록), 그리고 4자 미만.
  - 조치: 무엇 때문에 건너뛰는지 4자 이상으로 적는다 — `PREFLIGHT_SKIP="revert commit" git commit …`. 할당은 명령 맨 앞(`cd <경로> &&`·`env` 접두 허용)에 두고 바로 뒤가 `git commit`·`gh pr create` 여야 한다(같은 블록의 `CALL` 일치 검사). 사용자 승인 뒤에만 쓴다.

### 1.3 영수증이 없거나 맞지 않는다 (`skills/preflight/receipt.sh` 의 `verify` 분기, 거부는 그 안의 `_deny`)

- **"게이트 실행 기록 없음 — classify.sh 부터 게이트를 돌려라"** · **"이 브랜치의 commit 게이트 기록이 없다 (기록이 있는 다른 브랜치: …)"**
  - 원인: 게이트를 안 돌렸거나, 다른 브랜치·다른 모드에서 돌렸다.
  - 조치: 이 브랜치에서 `/preflight`(PR 이면 `/preflight pr`).
- **"게이트 기록이 오래됨 (N시간 전)"** — 시간이 지났다. 다시 돌린다.
- **"커밋될 내용이 게이트 통과 시점과 다르다 (인덱스 트리 불일치)"** — 게이트 뒤 `git add`·`stash` 로 인덱스가 바뀌었다. 다시 돌린다.
- **"PR 게이트 통과 후 커밋이 바뀌었다"** — PR 게이트 뒤 커밋이 늘었거나 `--amend` 했다. `classify.sh <repo> pr` 부터.
- **"lane[<이름>]=<상태> — 통과하지 못한 게이트"** · **"분류가 요구한 lane 이 기록에 없다: …"** — lane 하나가 통과하지 못했거나 기록에서 빠졌다. 해당 lane 을 고치고 다시 돌린다.
- **"기록의 분류가 다른 모드의 것이다 (…)"** (`mode-mismatch`) · **"…다른 커밋 위의 것이다"** (`stale-head`) · **"…다른 브랜치의 것이다"** (`branch-mismatch`) — 아래 3절과 같은 결속 검사다.
- 훅 자신이 고장 난 경우(`receipt.sh` 없음·실행 불가·exit 1 이 아닌 종료)는 **막지 않고** 관측 로그에 `hook-unavailable` 만 남긴다(`hooks/preflight-gate.sh` 의 `receipt-missing`·`receipt-not-executable`·`receipt-error`). 게이트가 조용히 꺼진 것이므로 로그를 확인한다(`skills/preflight/reference/observability.md`).

## 2. `classify.sh` 가 분류하지 않고 끝난다

종료코드: **2** 는 인자·환경 오류, **3** 은 카테고리·프로필 적재 실패. 둘 다 stderr 에 사유가 나온다.

### exit 2

- **"알 수 없는 플래그: '<플래그>' (쓸 수 있는 것: --qa, --qa-session=<역할>[:<사업지>], --review, --body-file=<경로>, --msg-file=<경로>)"** — `skills/preflight/classify.sh` 앞머리의 셸 인자 해석(`case "$_flag"`)
  - 조치: 오타·없는 플래그를 고친다. `--qa-session` 은 `--qa` 와 함께만 쓴다(같은 자리, "--qa-session 은 --qa 와 함께만 쓴다").
- **"mode 는 commit|pr|all|category 이다: <값>"** — 같은 셸 인자 해석
- **"분류 실패 — PF_TESTS='<값>' 는 없어진 스위치다. …"** — python 본문의 `PF_TESTS` 검사(최상위 코드)
  - 원인: 옛 환경변수 `PF_TESTS` 가 남아 있다. 조용히 무시하면 다른 실행 방식이라고 오해하므로 막는다.
  - 조치: `unset PF_TESTS` 후 다시 분류한다. test-runner 는 늘 `run-tests.sh` 로 돈다.

### exit 3

- **"카테고리 판정이 겹친다 — 대상 레포는 카테고리 하나에만 속해야 한다: <이름>, <이름>. 분류하지 않는다."** — 카테고리 판정 직후(`_hits` 가 둘 이상일 때, 최상위 코드) (이어서 카테고리별 근거 신호가 나온다)
  - 조치: 근거 신호를 보고 두 카테고리 중 하나의 `match` 를 좁힌다. 프로필(`category` 고정)은 겹침을 풀지 않는다.
- **"카테고리 적재 실패 — <사유>. 분류하지 않는다"** — `_cat_fail`. 사유 예: "선언되지 않은 카테고리 디렉터리가 있다: …"(`_load_decl`), "카테고리 이름이 엔진과 오버레이에서 겹친다: …"·"선언된 카테고리 <이름> 의 디렉터리가 없다"(`_load_categories`).
  - 조치: `categories/categories.json` 의 선언과 디렉터리를 맞춘다. 예제는 [`examples/overlay-minimal/`](../examples/overlay-minimal/).
- **"프로필과 신호 추론이 어긋난다 — <프로필 경로> 은 <카테고리>, 신호는 <카테고리|카테고리 없음> 이다. 분류하지 않는다."** — 프로필 대조(최상위 코드, `PROFILE['category'] != CAT_NAME`)
  - 조치: 신호가 맞으면 프로필을, 프로필이 맞으면 레포를 고친다.
- **"프로필 적재 실패 — <사유>. 분류하지 않는다"** — `_prof_fail`. **프로필 하나라도 틀리면 어느 레포도 분류되지 않는다.** 사유 예:
  - `engineVersion` 이 엔진보다 낮은 MAJOR: "…엔진 <pv> 로 만들어졌고 지금 엔진은 <ev> 다 — MAJOR 가 올라 프로필 계약이 바뀌었다 …"(`_prof_engine_check`) → `DECISIONS.md` 의 해당 MAJOR 변경을 보고 프로필을 고친 뒤 `engineVersion` 을 올린다.
  - `engineVersion` 이 엔진보다 높음: "…프로필이 이 엔진에 없는 계약을 기대한다 …"(`_prof_engine_check`) → 엔진을 올린다.
  - "…의 engineVersion … 는 MAJOR.MINOR 문자열이 아니다"(`_prof_engine_check`) · "…의 키는 repo·category·engineVersion(필수)·adjustments 뿐이다" · "…의 testsMode 는 없어진 키다 …"(키를 지운다) · "…이 엔진과 오버레이 양쪽에 있다 — 프로필은 한 곳에만 둔다"(셋 다 `_load_profile_root`).
  - 형식은 `skills/preflight/reference/categories-profiles.md`.
- 엔진 버전을 읽지 못하면 프로필 호환을 판정할 수 없어 같은 exit 3 이다: "엔진 버전(skills/preflight/ENGINE_VERSION)을 읽지 못해 …"(`_prof_engine_check`).

## 3. `receipt.sh record` 가 기록을 거부한다 (`게이트 기록 거부 — …`)

모두 exit 1, 영수증을 만들지 않는다. 관측 로그에는 `record refused` 와 `reason` 이 남는다. 표는 `skills/preflight/reference/record-checks.md`.

| reason | 출력 문장 (`receipt.sh` 의 `record` 분기) | 원인 → 조치 |
|---|---|---|
| `index-changed` | "분류 이후 커밋될 내용(인덱스)이 바뀌었다" | 분류 뒤 `git add`·`update-index`·인덱스를 치우는 `git stash`(다른 세션 포함). 스테이징을 확인하고 `classify.sh` 부터. 워킹트리만 바뀐 경우는 거부하지 않는다 |
| `branch-mismatch` | "분류가 다른 브랜치의 것이다: <분류> != <현재>" | 다른 브랜치에서 만든 분류. 이 브랜치에서 `classify.sh` 다시 |
| `mode-mismatch` | "분류가 다른 모드의 것이다: <분류 모드> != <기록 모드>" | commit 분류로 `record pr` 했다(`all` 도 PR 을 대신하지 못한다). `classify.sh <repo> pr` 부터 |
| `stale-head` | "분류 이후 커밋이 바뀌었다" | `--amend`·새 커밋으로 HEAD 가 달라졌다. `classify.sh` 부터 |
| `classify-schema-old` | "분류 artifact 가 온전하지 않다 (빈 필드: …)" · "…에 branch 가 없다" · "…에 head 가 없다" | 구 artifact 이거나 손으로 쓴 분류. 다시 분류한다 |
| `qa-worktree-differs` | "`--qa` 라운드인데 커밋될 경로의 워킹트리 내용이 인덱스와 다르다:" (차이를 구하지 못하면 "…인덱스·워킹트리 차이를 구하지 못했다", 같은 reason) | dev 배포는 워킹트리를 빌드하므로 QA 가 본 것과 커밋될 것이 갈렸다. `git add` 로 맞추거나 되돌린 뒤 배포·`--qa` 분류부터 다시 |
| `harness-view-stale` | "커밋될 README 의 하네스 뷰가 뒤처졌다" | 레포 루트에 `make-harness-view.sh` 가 있고 인덱스 README 의 마커 블록이 생성 결과와 다르다. `make-harness-view.sh --write-from-index` 로 재생성하고 **마커 블록만** `git add -p README.md`, 인자 없이 재생성하거나 README 를 통째로 add 하지 않는다. 인덱스가 바뀌므로 1번부터 |
| `tests-no-evidence` | "결정론 테스트 실행의 증거가 맞지 않는다 (tests-no-evidence)", detail 은 `skills/preflight/tests-evidence.py` 의 `verify` | 정본 `run-tests.sh` start·wait 의 완료 줄이 전사에 없다(자동 백그라운드·출력 대체·다른 세션 실행 등). detail 별 조치는 아래 |
| `tests-tampered` | 같은 문장, 사유 `tests-tampered` (`tests-evidence.py` 의 `scan`·`verify`) | 정본 start·wait·after 밖의 도구 호출이 그 실행의 nonce 를 언급했다("정본 start·wait 밖에서 nonce 를 언급한 도구 호출이 N건이다"). Bash 도 쓰기 도구로 센다 — `cd <경로> && <afterCmd>`·`PF_OVERLAY_DIR=… <afterCmd>` 처럼 **앞에** 무엇을 붙인 afterCmd, nonce 경로를 `cat`·`ls` 한 호출이 여기 걸린다(앞에 붙인 start·wait 는 아래 `non-canonical-cmd`). 메시지는 어느 호출인지 보여 주지 않는다. 결과 자리를 손댄 실행은 받지 않는다. `prepare` 부터 새로 돌리고 start·wait·after 를 글자 그대로 별도 호출로 실행한다(로그는 Read 로 본다) |
| `tests-marker-missing` | "test-runner 항목에 결정론 실행 표시(via run-tests)가 없다 (tests-marker-missing)" | test-runner 를 고른 분류인데 표시가 없다. `receiptLanes` 를 손으로 줄이지 말고 워크플로가 준 값 그대로 쓴다 |
| 그 밖 | "분류가 요구한 lane 이 기록되지 않았다: …" · "검사를 돌리지 않았다. lane 결과가 하나도 없다." · "실행 흔적이 없는 lane 이 있다: …" · "승인 흔적 없이 통과로 승격된 lane 이 있다:" · "순차 lane 의 실행 순서가 어긋났다:" · "분류기가 정한 회귀 명령이 실행되지 않았다: …" | `receiptLanes` 를 그대로 쓰고 lane 을 실제로 실행한 뒤 기록한다 |

**`tests-no-evidence` 의 detail** (`skills/preflight/tests-evidence.py` 의 `verify`)

- `non-canonical-cmd` — "정본과 글자가 다른 run-tests.sh 호출이 N건이다 — 정본 명령만 증거로 받는다 (엔진 경로·인자까지 같아야 한다)". 출력에 첫 호출·정본 start·정본 wait 가 나온다. 조치: `prepare` 부터 다시 돌리고 prepare 가 낸 명령을 **글자 그대로** 실행한다(경로 치환·인자 추가·`bash -c` 로 감싸기 금지).
- `no-transcript` — "메인 세션 전사를 찾지 못했고, 완료 줄이 든 최근 전사도 없다". 같은 세션에서 start·wait 를 실행해야 한다.
- `no-start` — "완료 줄은 있으나 정본 start 명령 실행이 없다".
- `no-result` — "결과 파일이 없거나 읽히지 않는다".
- `no-wait` 등 — "정본 wait 명령의 완료 줄이 든 tool_result 가 없다 (wait 결과 꼴: …)". wait 출력이 잘렸거나 persisted-output 으로 대체된 경우다. wait 를 다시 실행한다.

## 4. 워크플로 결과의 `recorded.status`

PASS 일 때 워크플로의 기록 에이전트가 `receipt.sh record` 를 돌리고 그 결과가 `recorded` 로 온다(`skills/preflight/adapters/claude-code/preflight.js` 의 `autoRecordStatus`). `RECORDED` 면 끝이다. 아니면 `recorded.output` 의 마지막 12줄을 먼저 읽는다(`SKILL.md` § 4).

- **`NOT_RUN`** — "기록 에이전트가 receipt.sh 를 실행하지 않았다 (실행 표식 없음 · 보고 종료코드 N)"
  - 원인: 출력에 `pf-record-ran=<표식>` 이 없다. **receipt.sh 의 거부가 아니다** — 에이전트가 명령을 돌리지 않았다(보고한 종료코드는 믿지 않는다).
  - 조치: 메인이 `receipt.sh record commit|pr <repo> @<lanes.json> "" <전사 디렉터리>` 를 직접 실행한다. `lanes.json` 은 워크플로의 `receiptLanes` 를 그대로 쓴다.
- **`REFUSED`** — "receipt.sh record 종료코드 N"
  - 원인: receipt.sh 가 실제로 거부했다. 사유는 `recorded.output` 의 `게이트 기록 거부 — …` 줄이므로 3절에서 찾는다.
- **`ERROR`** — "기록 에이전트가 결과를 내지 못했다 (사망·타임아웃·스키마 위반)" 또는 "종료코드 0 인데 `recorded: ` 줄이 없다". 메인이 직접 기록한다.
- `SKIPPED` — 워크플로가 기록 계획에서 기록을 건너뛰었다(`preflight.js` 워크플로 본문의 기록 계획 `recPlan.skip`, `reason` 에 사유). `SKILL.md` § 4 의 수동 절차를 따른다.

## 5. `action=precheck-failed` — 워크플로 앞 사전 검사에서 막힘

`preflight-run.sh prepare` 가 워크플로·결정론 테스트 실행보다 먼저 돌려 보고하는 JSON 이다(`skills/preflight/preflight-run.sh` 머리 주석의 `precheck-failed` 꼴, 판정은 `precheck_gate`). `failed[]` 의 `rule`·`summary`·`fix` 를 읽는다. 금지어·QA 세션 점검은 끌 수 없다.

- **format** — PR 형식 검사기(`pr-format-check.sh`)의 blocking(error) 지적. 규칙 예(`pr-format-check.sh` 의 `add('<규칙>', …)`): `branch/name` · `commit/format` · `commit/language` · `title/format` · `title/case` · `title/language` · `commits/empty`("`<base>..HEAD` 에 커밋이 없다 — base 가 틀렸거나 아직 커밋하지 않았다"). 각 규칙의 메시지가 고칠 점을 말한다. 조치: 브랜치명·커밋 제목·PR 제목을 고치고 다시 `prepare`. 일부러 건너뛰려면 `--no-precheck=format`(또는 `PF_PRECHECK=0`) — 건너뛴 판정은 워크플로 lane 이 낸다(`preflight-run.sh` 의 `precheck_gate` 앞 주석).
- **plan-qa** — rule `qa-records-missing`(`preflight-run.sh` 의 `precheck_gate`): "계획 <planId> 의 QA 항목 N개(…)를 닫을 QA 기록이 브랜치에 없다 — 기록 0건". 계획에 QA 항목이 있는데 이 계획으로 세는 QA 기록(`ignored`·`error` 아님)이 0건이다. 조치: dev 배포 뒤 커밋 게이트를 `--qa` 로 돌려 기록을 남긴다. QA 를 일부러 돌리지 않는 PR 이면 `--no-precheck=plan-qa` 로 다시 시작해 requirements-tracer 판정으로 넘긴다.
- **qa-session** — rule `qa-session/<missing|expired|error|unsupported>`(`precheck_gate`): "QA 세션 <역할[:사업지]> — 보관함에 없다 | 만료됐다 | 점검하지 못했다 | 이 카테고리에는 세션 점검 규칙이 없다". `--qa-session=<역할>[:<사업지>]` 로 선언한 세션이 보관함에 없거나 만료다. 조치: 세션을 넣은 뒤 다시 돌린다. 토큰 재발급·다른 역할 토큰으로 대신하지 않는다. 세션이 필요 없는 QA 면 `--qa-session` 을 뺀다. `unsupported` 는 카테고리에 `qa_session` 규칙이 없는 것이다.
- **deny-terms** — rule `deny-terms/hit`·`deny-terms/scan-error`(`precheck_gate`). 프로필의 금지어 조정이 변경에 걸렸다. 출력은 줄 번호뿐(금지어 내용은 싣지 않는다). 끌 수 없다.

## 6. `action=tests-failed` — 결정론 테스트 실행이 실패

`preflight-run.sh prepare` 가 분류기가 정한 테스트를 `run-tests.sh` 로 돌린 결과다(`preflight-run.sh` 머리 주석의 `tests-failed` 꼴, 판정은 `tests_gate` 의 `next_action`). `failed[]` 에 `rule`·`file`·`symbol`·`summary`·`tail` 이 있고 `resultsPath` 에 로그가 있다.

- 일반 실패 — `tail` 의 로그를 보고 고친 뒤 다시 `prepare`.
- **`plan-test-not-run`** (`next_action`) — "<ref>: 계획이 지목한 테스트가 실행되지 않았다 — <근거>". 테스트는 통과했지만 승인된 계획이 지목한 테스트가 실행 목록에 없다. `tail` 에 "그 파일에서 실행된 이름(일부)" 이 나온다. 조치: 테스트를 추가하거나 이름을 계획과 맞춘다. 계획의 test 를 고치면 재승인(`plan.sh approve`)이 필요하다.

## 7. 환경 — 게이트가 기대와 다르게 돈다

- **새로 더한 규칙이 게이트에 안 걸린다** (메시지 없음 — 오버레이 레포 자신을 커밋할 때)
  - 원인: 게이트는 체크아웃이 아니라 **설치된 오버레이**(`config.json` 의 `overlayDir`, 환경변수 `PF_OVERLAY_DIR` 가 설정돼 있으면 그 값)에서 `categories/` 를 읽는다(`skills/preflight/lib.sh` 의 `pf_overlay_dir`). 커밋하려는 체크아웃의 새 규칙은 설치본에 없으므로 그 규칙 없이 분류된다.
  - 조치: 분류·기록을 부르는 명령마다 같은 값을 준다 — `PF_OVERLAY_DIR=<오버레이 체크아웃 절대경로>` 를 `classify.sh`·`category.sh`·`preflight-fast.sh`·`preflight-run.sh prepare`(내부에서 `classify_once` 가 `classify.sh` 를 부른다)와 메인이 직접 하는 `receipt.sh record` 앞에 붙인다. record 도 `classify.sh <레포> category` 를 다시 돌리고 카테고리 루트를 `pf_category_roots` 로 읽는다(둘 다 `receipt.sh` 의 `record` 분기) — 분류 때와 다른 오버레이를 보면 `category-mismatch`·`category-unresolved` 로 거부될 수 있다.
  - 필요 없는 명령: `receipt.sh verify` 와 그것을 부르는 `hooks/preflight-gate.sh` 는 오버레이를 읽지 않는다(기록의 브랜치·HEAD·인덱스 트리만 대조 — `receipt.sh` 의 `verify` 분기). 커밋 명령 자체에는 환경변수를 붙이지 않는다.
  - **결정론 테스트의 `run-tests.sh` start·wait 와 `preflight-run.sh after-tests` 에도 붙이지 않는다.** 셋은 분류기를 다시 부르지 않고 prepare 가 저장한 분류(`<gitdir>/claude-preflight.classify.json`)와 상태 파일을 읽는다 — 오버레이 규칙은 prepare 때 이미 그 분류에 실렸다. 분류가 그 뒤 바뀌었으면 after-tests 가 "분류가 바뀌었다 … prepare 부터 다시 돌려라" 로 멈춘다. 붙이면 오히려 정본 명령과 글자가 달라져 기록이 거부된다 — start·wait 는 `tests-no-evidence`(`non-canonical-cmd`), after 는 `tests-tampered`(3절).
  - 확인: `PF_OVERLAY_DIR=<경로> skills/preflight/category.sh <레포>` 로 카테고리·`procedures` 가 기대대로 나오는지, 분류 JSON 의 `laneMeta` 에 새 규칙의 값이 실렸는지 본다. 값을 빈 문자열로 주면(`PF_OVERLAY_DIR=`) 오버레이 없음이다.
- **"데이터 스크립트 폴더가 없다: <경로>"** — `skills/preflight/adapters/claude-code/cls-data-script.py` 의 `main` (`cls-data-script: … — args 를 만들지 않는다`, exit 1)
  - 원인: `PF_CLS_DIR` 이 존재하지 않는 경로다. 엔진이 폴더를 만들어 주지 않는다(`os.path.isdir` 검사). `PF_CLS_DIR` 은 `preflight-run.sh` 의 `prepare` 본문과 `gate-args` 분기가 쓴다.
  - 조치: 폴더를 먼저 만든다(`mkdir -p`). 대상 레포 작업 트리 안이면 같은 스크립트가 "데이터 스크립트 폴더 … 가 대상 레포 작업 트리(…) 안이다"로 거부하므로 gitdir 이나 scratchpad 같은 작업 트리 밖을 준다. 안 주면 기본값은 대상 레포 gitdir 이다.

## 8. 로그로 확인

- 관측 로그: 기본 `~/.claude/preflight-log.jsonl`, `PF_LOG` 로 경로를 바꾼다(`skills/preflight/reference/observability.md`). `denied`·`bypassed`·`hook-unavailable`·`record refused` 가 이벤트 이름이다.
- 어느 카테고리로 분류되는지: `skills/preflight/category.sh <repo>`(읽기 전용, 파일을 쓰지 않는다).
