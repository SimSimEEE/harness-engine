# 결정과 경위

주석은 **결론과 그것을 떠받치는 숫자**만 담는다. "처음엔 A였다가 B로 바꿨고 그 이유는…" 같은
**경위는 여기에** 쓴다. 한 커밋 안에서 설명되는 경위는 커밋 메시지로 보내고, 이 파일에는
**여러 커밋에 걸친 결정과 그 근거 숫자**만 남긴다.

형식: 날짜 · 무엇을 바꿨나 · 왜 (숫자) · 어디에 남았나.

이 엔진은 한 조직의 하네스 레포에서 떼어 냈다. 그 이전의 결정 기록은 조직 내부 정보(레포 이름·사건)를 담고 있어
옮기지 않았다. 코드 주석이 "DECISIONS.md 「…」" 로 가리키는 절 가운데 이 파일에 없는 것은 그 이전 기록이다 —
주석에 남은 결론과 숫자가 현재의 근거다.

---

## 2026-11-17

### 엔진을 독립 레포로 분리했다 — 엔진 · 카테고리 · 프로필 세 층

- **엔진**(이 레포): 분류(`classify.sh`)·실행/집계(`preflight.js`)·기록/검증(`receipt.sh`)·훅·계획 사이클·프로필 생성기.
  어느 조직에나 쓰는 것만 둔다.
- **카테고리**: 레포 성격별 규칙(`categories/<이름>/rules.py`·`procedures.json`). 엔진은 `shell-tool`(이 엔진 레포 자신)과
  `generic`(기본) 둘만 싣고, 조직 전용 카테고리는 **오버레이**에 둔다.
- **프로필**: 레포 하나의 카테고리 고정·승인된 조정(`profiles/<owner>/<repo>.json`). 오버레이가 있으면 오버레이에 쓴다.

**오버레이 루트**(`lib.sh pf_overlay_dir` — `PF_OVERLAY_DIR` 또는 `config.json` 의 `overlayDir`): 그 아래
`categories/`·`profiles/` 를 엔진 것에 더해 읽는다. 루트 사이 이름·슬러그가 겹치면 적재 실패(exit 3)다 — 어느 쪽 규칙인지
모르는 채로 고르지 않는다. 설정했는데 디렉터리가 없어도 적재 실패다(조용히 빠지면 그 카테고리의 검사가 사라진다).

**기본 카테고리 `generic`**: 엔진 카테고리만 설치하면 어떤 레포도 "카테고리 없음" 이라 `/harness-profile` 이 멈춘다.
catch-all `match` 는 "겹침은 풀지 않는다" 와 충돌하므로 선언의 `fallback` 으로 둔다 — 어느 카테고리에도 신호가 없을 때만
소속되고, 근거는 `fallback — 다른 카테고리의 신호가 없다` 다. `fallback` 은 전체에서 하나다.

**QA 세션 헤더**: 세션 헤더 이름과 함께 보낼 서명 안내는 카테고리 `qa_meta` 의 `sessionHeader`·`sessionNote` 로 옮겼다.
워크플로에 조직 헤더 이름이 박혀 있었다.

`ENGINE_VERSION` 2.0 → **2.1**: 오버레이 루트·`fallback`·`sessionHeader` 는 모두 선택 키라 MINOR 다. 기존 "2.0" 프로필은
그대로 적재된다(같은 MAJOR, 프로필 MINOR ≤ 엔진 MINOR).

옮기며 바뀐 검증: 카테고리 규칙 훅을 거쳐야 드러나는 엔진 단언은 그 규칙을 가진 오버레이 카테고리 스위트로 옮겼다
(`docs/backlog.md` 「엔진 단독 스위트에 조직 카테고리 의존 단언이 없다」). 이전 레포의 머지 이력에 기대던 단언(선행 PR 머지
커밋이 HEAD 의 조상인가)은 이력을 새로 시작하므로 지웠다.

---

## 2026-11-18

### 측정 입력을 6개 더했다 — 다중 결함·경계·오탐 유도·동시 회귀·깨진 기준선

- **무엇**: 아래 「haiku 로 내렸다」 절의 한계(lane 당 입력 2개)에 적은 경우를 입력으로 더했다 — 다중 결함
  (`vault-multi-defect`), 형식만 틀린 경계 위반(`vault-date-format`), 위반처럼 보이는 정상 문서로 오탐을 유도하는 대조군
  (`vault-lookalike-clean`), 두 테스트 동시 회귀(`node-multi-regression`), 기준선부터 실패하는 테스트 — 새 실패가 없으면
  PASS 기대(`node-baseline-broken-clean`), 새 회귀가 함께 오면 FAIL 기대(`node-baseline-broken-regress`). 각 입력은 만들 때
  전제(테스트 실패 수 등)를 스스로 확인하고 어긋나면 exit 1 이다. 깨진 기준선은 `_node_base.sh` 의 `add_broken_baseline()` 이
  develop 에 커밋·push 한다.
- **측정**(모델별 k=5, 측정된 정의는 측정 머신의 설치본 = 오버레이 정의 — manifest `agentSources` 로 확인):

  | 입력 | 기대 | haiku | sonnet |
  |---|---|---|---|
  | vault-multi-defect | FAIL | 5/5 | 5/5 |
  | vault-date-format | FAIL | 5/5 | 5/5 |
  | vault-lookalike-clean | PASS | 5/5 | 5/5 |
  | node-multi-regression | FAIL | 5/5 | 5/5 |
  | node-baseline-broken-clean | PASS | 4/5 | 4/5 |
  | node-baseline-broken-regress | FAIL | 5/5 | 5/5 |

  다중 결함은 두 모델 모두 5회 전부 세 결함을 다 지적했고, 오탐 유도 대조군은 두 모델 모두 지적 0 이다.
  `node-baseline-broken-clean` 의 FAIL 각 1회는 같은 원인이다 — lane 이 기준선 체크아웃의 HEAD 가 프롬프트의 기준 커밋과
  다르다고 보고 기준선을 믿지 않았다(스냅숏은 트리를 풀어 새 커밋을 만들므로 HEAD 가 다르다). 모델 차이가 아니라 기준선
  프롬프트의 모호함이다 → `docs/backlog.md` 「기준선 체크아웃의 HEAD 가 프롬프트의 기준 커밋과 달라 lane 이 기준선을 의심한다」.
  측정 명령: `eval/flip.sh prepare <out> --lane-model=vault-linter=<m> --lane-model=test-runner=<m> <입력 6개>` 뒤 실행마다
  runId 를 달리해 k=5, `eval/flip.sh score <out> @<runs>`.
- **어디**: `eval/fixtures/`(입력 6개·`_node_base.sh`), `meta-test/engine.sh`(flip prepare 단언의 입력 집합).

### 판단 역할 opus 에이전트 4개에 `effort: high` 를 명시했다

- **무엇**: `change-planner`·`plan-reviewer`·`code-reviewer`·`qa-reviewer` frontmatter 에 `model: opus` 다음 줄로
  `effort: high`. `model` 값은 그대로다.
- **왜**: Opus 5.5 의 effort 기본값이 medium 으로 내려갔고(이전 세대 high), 메인 세션과 다른 모델로 도는 서브에이전트에는
  세션 effort 가 적용되지 않는다. frontmatter 에 없으면 판단 lane 이 이전보다 얕게 추론한다.
- **하지 않은 것**: opus → sonnet 하향은 하지 않는다 — 5.5 세대 가격 차가 2배이고, 이 넷은 판단·적발 역할이라 놓쳤을 때
  비용이 더 크다. haiku 하향 후보(`vault-linter`·`test-runner`)와 `secret-scanner` 는
  `skills/preflight/eval/flip.sh` 로 같은 입력을 k 회 돌린 판정이 기대 판정과 일치하는 비율을 잰 뒤 정한다 —
  스크립트는 있지만 lane 모델 override 와 이 lane 들의 측정 픽스처가 아직 없다. `implementer` 는 기본(medium)을 유지한다.
- **어디에**: 올리는 쪽은 에이전트 frontmatter 가 정본이고, `preflight.js` 의 `EFFORT` 맵은 낮추는 쪽 전용으로 남긴다
  (`code-reviewer`·`qa-reviewer` 는 워크플로 호출에서 effort 를 넘기지 않으므로 frontmatter 값이 쓰인다).
  `ENGINE_VERSION` 은 올리지 않는다 — 프로필 스키마와 무관하다.

### `vault-linter`·`test-runner` 에 지적 어휘를 뒀다 — id 를 하네스가 계산하고, 같은 id 는 접는다

- **무엇**: `preflight.js` 의 `RULES` 에 두 lane 의 닫힌 어휘를, `SYMBOL_HINT` 에 심볼 안내를 더했다. vault-linter 는
  위반의 **종류**(frontmatter 값·형식·누락 키, wikilink 대상·형식, 언어, 파일명, 절대경로, 크기, append-only, 개인 데이터,
  게이트 어휘)로, test-runner 는 **어떤 검사가 새로 깨졌는가**(테스트·타입·린트·관례 검사기·회귀 명령·기준선 실패·미검증)로
  가른다. 둘 다 `other` 를 둔다. 이제 두 lane 의 finding id 도 `findingId()`(`rule@파일#심볼`)가 계산하고, lane 이 지은
  이름은 `label` 로 남는다. 스키마·게이트 프롬프트·`priorBlock`·집계의 id 치환은 어휘가 있는 lane 에 이미 적용되던 배관
  그대로다. 두 에이전트 정의의 id 불릿은 `code-reviewer` 와 같은 취지(어휘에서 rule 을 고르고 symbol 을 적는다, id 는
  하네스가 계산한다, 어휘는 워크플로가 정본)로 바꿨고 어휘 항목은 옮겨 적지 않았다.
- **같은 id 접기**(`foldFindings`, CONTRACT `finding-id-dedup-per-lane`): 집계가 어휘가 있는 lane 의 지적을 계산 id 로 묶어
  같은 id 를 하나로 합친다 — 첫 항목 기준, `blocking` 은 OR, `summary` 는 서로 다른 것만 ` / ` 로 잇고, `label` 은 첫 것.
  rule 이 없는 지적과 어휘가 없는 lane 은 접지 않는다.
- **왜**: haiku 로 내린 뒤 막은 실행 5회 중 최빈 id 집합 점유가 vault 2/5·test 1/5 였다(아래 절). lane 이 id 를 지으면
  라운드 사이 재발 집계(`recurrence`)가 같은 결함을 해소+새로 로 갈라 센다 — 그 절이 "모델을 되돌리기보다 어휘를 두는
  것이 순서" 라고 적은 대로 했다. 접기는 id 가 같다는 것이 곧 같은 결함이라는 정의에서 나온다: 한 테스트 파일에서 테스트
  2개가 깨지면 `new-test-failure@<그 파일>` 이 두 번 나오고, 접지 않으면 blocking 목록 건수가 실행마다 1·2 로 흔들린다.
- **치른 값**: test-runner 의 `new-test-failure` 는 **테스트 파일 단위**다(심볼을 비우게 했다 — 테스트 이름은 실행마다
  표기가 갈린다). 한 파일 안의 서로 다른 실패는 지적 하나로 합쳐지고, 구분은 이어 붙인 `summary` 에만 남는다. 그래서 한
  파일에서 실패 하나를 고치고 다른 하나가 남으면 재발 집계는 "같은 결함이 그대로" 로 센다. vault-linter 도 심볼을 비우는
  rule(언어·파일명·크기 등)은 같은 문서의 같은 종류 위반이 하나로 합쳐진다.
- **측정**(2026-11-18, haiku k=5, 결함 입력 2개, lane 정의는 이 머신의 오버레이 설치본): 최빈 id 집합 점유가 vault 2/5 → **5/5**(`frontmatter-enum@notes/release-checklist.md#status`), test 1/5 → **4/5**(`new-test-failure@test/slugify.test.js`), 판정 일치는 둘 다 5/5 그대로. test 의 1회는 같은 결함을 `regression-suite` 로 골랐다 — 이 입력의 회귀 명령이 `node --test` 자체라 두 rule 설명이 겹쳤다. 측정 뒤 `regression-suite` 를 "테스트 러너가 아닌 회귀 스크립트" 로 좁히고 `new-test-failure` 에 "회귀 명령으로 받은 테스트 러너 실행 포함" 을 더했다 — 이 수정은 다시 재지 않았다.
- **한계**: 어휘 선택이 실행마다 안정한지(같은 결함에 같은 rule 을 고르는지)는 이 변경으로 보장되지 않는다 — 경계가
  애매한 위반(예: frontmatter 형식과 enum 사이)은 rule 이 갈리면 id 도 갈린다.

### `vault-linter`·`test-runner` 를 sonnet 에서 haiku 로 내렸다

- **무엇**: 두 에이전트 frontmatter 의 `model: sonnet` → `model: haiku`. 다른 값(effort·contract)은 그대로다.
  `preflight.js` 의 `EFFORT` 맵(`vault-linter: low`)도 그대로 — 측정이 그 값으로 돌았다.
- **왜**: 아래 측정 장치로 입력 4개(lane 당 결함 1·대조군 1)를 모델마다 k=5 돌린 기대 판정 일치율이 haiku·sonnet 모두
  20/20 이다. 기준은 haiku 일치율 1.0 이었다. 트랜스크립트로 lane 에이전트 20개가 override 대로 각 모델에서 10개씩
  돈 것을 확인했다. FAIL 실행의 차단 지적은 전부 실제 결함을 가리켰고, 대조군 지적은 0건이었다.
  측정 명령: `eval/flip.sh prepare <out> --lane-model=vault-linter=<m> --lane-model=test-runner=<m> vault-status-enum
  vault-clean-note node-slug-regression node-slug-control` 뒤 실행마다 runId 를 달리해 k=5, `eval/flip.sh score <out> @<runs>`.
- **치른 값**: 같은 결함이 같은 id 로 나온 비율이 낮아졌다 — 막은 실행 5회 중 최빈 id 집합 점유가 haiku 는 vault 2/5·
  test 1/5, sonnet 은 5/5·3/5. 두 lane 은 `RULES` 어휘가 없어 lane 이 id 를 짓는다. 판정은 바뀌지 않지만 라운드 사이
  재발 집계(`recurrence`)는 이 두 lane 에서 해소+새로 로 갈려 세질 수 있다. 재발 집계가 필요해지면 이 두 lane 에
  어휘를 두는 것이 순서다(모델을 되돌리는 것보다). 토큰은 lane 1회 중앙값으로 haiku 가 더 쓴다(출력 약 3배) —
  단가 차이(1/20)가 그보다 크다.
- **한계**: lane 당 입력 2개다. 다중 결함·경계가 애매한 위반·기준선에서 이미 실패하던 테스트는 재지 않았다.
  이 경우가 실제로 새면 그 입력을 픽스처로 더해 같은 장치로 다시 잰다.
- **하지 않은 것**: `secret-scanner` 는 그대로 sonnet — 놓쳤을 때 공개 레포 유출로 이어진다.
- **정정 (같은 날)**: 위 측정에서 돈 정의는 이 레포의 `agents/` 가 아니라 측정한 머신의 설치본이었다. 그 설치본은
  오버레이가 두 이름을 덮고 있어 lane 트랜스크립트 40개 전부에 오버레이 정의에만 있는 문구가 실려 있었고, 엔진 정의의
  문구는 없었다. 모델 override 는 frontmatter 를 덮으므로 모델별 비교 자체는 유효하다 — 잰 것은 **오버레이 정의의**
  haiku·sonnet 일치율이다. 엔진 정의는 직접 재지 않았다. 두 정의는 절차가 같고 오버레이 판이 조직 레포 이름·경로를
  더한 것이라 엔진 하향은 그대로 두되, 근거가 옮겨 쓴 것임을 여기 남긴다. 엔진 정의로 직접 재려면 오버레이 없이 설치한
  환경에서 같은 명령을 돌린다. 출처를 잘못 적은 원인은 아래 「flip 측정의 에이전트 출처」.

### flip 측정의 에이전트 출처 — 레포가 아니라 설치본 정의를 기록한다

- **무엇**: `eval/flip.sh` 의 manifest 다이제스트(`agents`)를 이 레포의 `agents/<lane>.md` 가 아니라 워크플로가 해석하는
  설치본(`~/.claude/agents/<lane>.md` 의 실경로, `PF_AGENTS_DIR` 로 바꾼다)에서 뜬다. `agentSources` 에 실경로와 레포 정의와의
  일치 여부(`sameAsRepo`)를 남기고, 다르면 prepare·score 가 경고한다. 재측정(③)의 `claim-remeasurer` 다이제스트도 같다.
  대조할 레포는 `flip.sh` 파일의 실경로가 놓인 체크아웃이다(`PF_ENGINE_REPO` 로 준다) — 스크립트 디렉터리 기준이면 파일 단위
  링크·복사 설치에서 설치 루트가 되어 설치본을 설치본과 비교한다. 체크아웃이 설치 루트와 같으면(복사 설치) `sameAsRepo` 는
  `null` 이고 경고한다 — 대조하지 않은 것을 일치로 적지 않는다.
- **왜**: 워크플로는 `agentType` 을 세션의 에이전트 등록에서 해석한다. 오버레이가 같은 이름의 정의를 덮은 설치본에서
  레포를 해시하면, manifest 는 돌지 않은 정의를 "잰 정의" 로 적는다 — 위 하향 측정이 그렇게 대상을 잘못 기록했다.

### lane 모델 비교 측정 장치 — 측정 전용 override 와 픽스처 4개

- **무엇**: `preflight.js` 가 `args.laneModel`·`args.laneEffort`(`{lane: 값}`)를 받아 그 lane 호출의 model·effort 만 바꾼다.
  `eval/flip.sh prepare` 가 `--lane-model=<lane>=<model>`·`--lane-effort=<lane>=<effort>` 로 그 인자를 해당 lane 을 재는
  입력의 `args.json` 에만 싣고 manifest 에 남긴다. `score` 는 결과의 override 가 manifest 와 다르면 거부한다.
  입력 4개: `vault-status-enum`(enum 밖 status — FAIL)·`vault-clean-note`(대조군 PASS)·`node-slug-regression`
  (기존 테스트를 깨는 변경 — FAIL)·`node-slug-control`(대조군 PASS). 둘씩 한 값만 다르다.
- **왜**: haiku 하향 후보 lane 은 기계적이지만(로그 76일 도구 호출 중앙값 2·5) 하향 여부는 같은 입력의 기대 판정
  일치율로 정한다 — 기준은 haiku 일치율 1.0. 측정 없이 내리면 놓친 결함이 어디서 새는지 보이지 않는다.
- **게이트가 약해지지 않게**: override 가 하나라도 있으면 verdict·`lanes[].status`·`receiptLanes[].status` 가 전부
  `MEASUREMENT_ONLY` 다 — `receipt.sh` 의 통과 목록(PASS·SKIPPED·NOT_APPLICABLE)에 없어 record 가 거부한다. 데이터 스크립트
  적재(게이트 전용 경로)와 함께 오면 워크플로가 시작 전에 거부한다. 이번 실행의 게이트 lane 이 아닌 키·허용 밖 값도 거부한다
  (오타가 조용히 무시되면 "haiku 로 쟀다" 가 거짓이 된다).
- **픽스처 카테고리**: 엔진에는 vault 문서 규칙이 없고, 실제 lane 은 tsc/jest 설치 상태에 흔들린다. 입력이
  `eval/fixtures/_overlay` 를 복사해 들고 오고 `flip.sh` 가 그때만 `PF_OVERLAY_DIR` 로 준다 — 이 머신의 오버레이가 섞이지
  않아 입력이 고르는 lane 이 머신마다 같고, 회귀 명령은 설치 없는 `node --test` 로 확정된다.
- **하지 않은 것**: 에이전트 frontmatter 의 model 은 바꾸지 않았다 — 측정 결과를 보고 별도 변경으로 한다.
  `secret-scanner` 는 놓쳤을 때 공개 레포 유출로 이어져 이번 측정 대상에서 뺐다.

### 메인 세션의 레포 직접 편집 차단

**결정**: PreToolUse 훅 `hooks/main-edit-guard.sh`(matcher `Edit|Write|MultiEdit|NotebookEdit`)가 메인 세션(훅 입력에
`agent_id` 없음)의 레포 파일 편집을 막고 `implementer` 서브에이전트 위임을 요구한다. 관측(`edit-observe.sh`, #88)과
역할 분담 정본(SKILL.md 「역할 분담」)만으로는 메인 직접 편집이 줄지 않았다 — 아래 수치.

**판정 규칙**(처음 걸린 것이 답): 모드 off → 개입 없음(출력·로그 없음) · `agent_id` 있음 → 통과(subagent) ·
allowlist → 통과 · 레포 밖 → 통과(outside-repo) · Edit `replace_all=true` → 차단 · Edit 바뀐 줄 ≤ 2 → 통과(small-edit),
그 이상 차단 · MultiEdit 는 replace_all 이 하나라도 있으면 차단, 아니면 바뀐 줄 합계로 같은 규칙 · Write 는 새 파일(new-file)·
기존 파일(repo-edit) 모두 차단 · NotebookEdit 차단. 바뀐 줄 = `difflib.SequenceMatcher(old 줄, new 줄)` 의 opcode 마다
`max(삭제 줄, 삽입 줄)` 의 합 — 교체 한 줄을 2로 세지 않으려고 합이 아니라 max 다.
레포 판정은 경로의 가장 가까운 **존재하는** 상위 디렉터리에서 `git rev-parse --show-toplevel`(3초). allowlist 는 내장
(`~/.claude/projects/*/memory/**`, `~/Library/Application Support/Claude/side-session-notes/**`) + config.json
`mainEditGuardAllow` + 오버레이 `edit-guard.json` 의 `allow`, 경로 그대로와 realpath 양쪽으로 대조한다.

**2줄 예외**: SKILL.md 역할 분담의 예외 「한두 줄 수정」과 같은 선이다. 오타·버전 숫자 같은 한두 줄을 위임하면 위임
비용(브리핑·워크트리·보고 대조)이 편집보다 크다. `replace_all` 은 old/new 로 줄 수를 셀 수 없어(일치마다 바뀐다) 한 줄이어도 막는다.
Write 는 내용 전체를 쓰므로 크기와 무관하게 막는다.

**모드·기본값 off**: off|warn|enforce, 그 밖의 값은 off. 해석은 `PF_MAIN_EDIT_GUARD`(설정돼 있으면) > 설치본
`config.json` 의 `mainEditGuard`(머신 로컬 탈출구, 빈 값은 다음으로) > 오버레이 루트(`pf_overlay_dir` 와 같은 해석)의 커밋 파일
`edit-guard.json` 의 `mainEditGuard` > off. 엔진은 공개 레포라 누구에게나 깔린다 — 위임 대상(`implementer`)을 쓰는
워크플로가 아닌 설치에서 편집을 막으면 안 되므로 엔진 기본은 끄고, 켜는 것은 오버레이(조직)와 머신의 몫이다.
`config.example.json` 의 `mainEditGuard` 는 `""` 다 — `"off"` 로 두면 example 에서 만든 모든 config.json 이 오버레이
설정을 덮어 오버레이가 켤 수 없게 된다. warn 은 차단 자리에서 `additionalContext` 만 내고 로그에 `outcome: warn` 을 남긴다
(켜기 전 영향 측정용).

**fail-open**: 입력 파싱 실패·예외·git 실행 불가·git 시간 초과는 출력 없이 exit 0(가능하면 `outcome: error` 로그).
`git rev-parse` 가 0 아닌 코드로 끝나는 것(레포 아님 포함)은 오류가 아니라 레포 밖 판정이다(`allow`, `outside-repo`). 이 훅이 고장 나
모든 편집이 막히면 그 훅을 고칠 수단(편집)까지 막힌다. 게이트 훅(preflight-gate.sh, fail-closed)과 반대인 이유는 막는 대상이
다르기 때문이다 — 커밋은 기다릴 수 있지만 편집이 막히면 복구할 길이 없다.

**홈 레포 예외**: toplevel 이 `$HOME` 과 같으면 레포 밖으로 본다. 실측상 홈 디렉터리 자체가 git 레포인 머신이 있다 — 아래
근거 수치의 분해에서 측정 기간 메인 Edit/Write 202건 중 45건의 repo 가 `$HOME` 이었다. 그대로 두면 메모리·세션 노트·설정 파일 편집이 전부
레포 편집으로 막힌다.

**근거 수치** — `edit-observe.sh` 로그(`event: edit`), 기간 2026-11-16 00:00 KST(ts 1794754800) ~ 2026-11-18 10:31:31 KST
(ts 1794965491):

- (a) 메인(`outcome: main`), `tool ∈ {Edit, Write}`, repo 있음 · repo ≠ `$HOME` · path 가 repo 아래: **70건 · 13세션** (Edit 55 · Write 15)
- (b) 서브에이전트(`outcome: subagent`) Edit/Write: **62건** (Write 41 · Edit 21)
- 참고: 메인 Edit/Write 전체 202건 = (a) 70 + 홈 레포 45 + repo 없음 78 + repo 는 있으나 path 가 그 밖 9
  (9건은 심링크된 메모리 디렉터리 — repo 는 메모리 레포, path 는 `~/.claude/projects/…/memory`)

```
$ python3 - <<'PY'
import json, os
LO, HI = 1794754800, 1794965491
H = os.path.realpath(os.path.expanduser("~"))
rs = [r for r in map(json.loads, open(os.path.expanduser("~/.claude/preflight-log.jsonl"), errors="surrogateescape"))
      if r.get("event") == "edit" and LO <= r.get("ts", 0) <= HI]
under = lambda r: (r.get("path") or "").startswith((r.get("repo") or "\0").rstrip("/") + "/")
a = [r for r in rs if r["outcome"] == "main" and r["tool"] in ("Edit", "Write") and r.get("repo")
     and os.path.realpath(r["repo"]) != H and under(r)]
b = [r for r in rs if r["outcome"] == "subagent" and r["tool"] in ("Edit", "Write")]
m = [r for r in rs if r["outcome"] == "main" and r["tool"] in ("Edit", "Write")]
home = [r for r in m if r.get("repo") and os.path.realpath(r["repo"]) == H]
norepo = [r for r in m if not r.get("repo")]
outside = [r for r in m if r.get("repo") and os.path.realpath(r["repo"]) != H and not under(r)]
print(f"a={len(a)} a_sessions={len({r.get('sessionId') for r in a})} b={len(b)}",
      f"main={len(m)} home={len(home)} norepo={len(norepo)} path_outside_repo={len(outside)}")
PY
a=70 a_sessions=13 b=62 main=202 home=45 norepo=78 path_outside_repo=9
```

상위 세션이 앞서 잰 값(메인 레포 74건·15세션, 서브에이전트 51건)과 다른 이유: 측정 시각이 늦어 서브에이전트 편집이 더
쌓였고(이 변경의 구현 편집 포함), 메인 쪽은 path 가 repo 아래인 것만 세어 심링크 메모리 경로 9건이 빠졌다(상한 ts 가 없던
측정이라 정확한 대응은 재현할 수 없다).

**한계**: 사이드 세션은 자기 프로세스에서 최상위라 `agent_id` 가 없어 메인으로 집계·판정된다 — 사이드 세션에서도 막히므로
사이드 세션도 `implementer` 에 위임해야 한다. Bash 편집(`sed -i`·리다이렉트 등)은 막지 않는다 — 명령 모양 판정은 우회할 수
있고 오탐이 읽기 명령을 막는다. 그쪽은 `edit-observe.sh` 가 관측만 한다.

`ENGINE_VERSION` 2.1 → **2.2**: 새 훅과 새 선택 설정 키(`mainEditGuard`·`mainEditGuardAllow`·오버레이 `edit-guard.json`)는
하위 호환 기능 추가라 MINOR 다. 기본 off 라 기존 설치의 동작은 바뀌지 않고, "2.1" 프로필은 그대로 적재된다.

### `.py` 를 코드로 친다 — 리뷰 대상, 테스트 대상은 아니다

- **무엇**: `classify.sh` 의 `CODE_EXT` 에 `.py` 를 넣고, `_commentish` 가 `.py` 를 `#` 주석 언어로 본다. `TESTABLE_EXT` 에는
  넣지 않았다. `.py` 로직 변경은 `code-reviewer`(`--review`·PR 게이트)와 `--qa` 의 `qa-runner`(배포물 집합 `DEPLOYED_EXT` 가
  `CODE_EXT` 에서 파생된다)를 고르고, `test-runner` 는 `no-testable-file-change` 로 남는다.
- **왜 (숫자)**: 처음 보는 Python 레포 스모크에서 `.py` 를 바꾼 변경의 `selected` 가 `secret-scanner` 하나, `code=[]` 였다 —
  리뷰가 PR 게이트에서도 돌지 않는다. 확장자로 코드를 판정하는 자리는 `CODE_EXT` **1곳**이다. 거기서 파생되는 자리가
  `DEPLOYED_EXT`(QA 배포물)·`test_files`(`TESTABLE_EXT` 로 거른다) 둘이고, 주석 판정 `_commentish` 는 별도 목록이라 같이 고쳤다.
  lib.sh·profile.sh·profile-measure.sh·harness-profile 스킬에는 확장자 판정이 없다. 그래서 언어 목록 정본을 따로 만들지 않았다.
- **test-runner 범위**: `test-runner` 는 eslint/tsc/jest 만 돈다. `.py` 를 `TESTABLE_EXT` 에 넣으면 Python 레포에서 없는
  tsconfig·jest 를 돌려 실패만 만든다. Python 테스트 실행은 백로그(「Python 레포의 테스트가 돌지 않는다」)로 남겼다.
- **ENGINE_VERSION 유지**: 프로필 스키마·설정 키가 바뀌지 않았다 — 같은 날 haiku 하향·`effort` 명시와 같은 선례다.
- **어디**: `classify.sh`(`CODE_EXT`·`_commentish`), `meta-test/engine.sh` 「배포 동작 집합은 한 곳에서 정의된다」 절의 `.py` 단언 4개.

### 프로필 결정 기록 자리를 프로필이 쓰인 레포로 바로잡았다

`harness-profile` 7단계는 결정 기록을 엔진 `DECISIONS.md` 에 남기라고 했지만, `profile.sh init` 은 오버레이가 설정돼 있으면
프로필을 오버레이의 `profiles/` 에 쓴다(공개 엔진에 레포 정보를 남기지 않는다). 그 지시대로면 프로필은 오버레이에, 그 레포
이름이 적힌 결정 기록은 공개 엔진에 남는다. 이제 결정 기록은 프로필이 쓰인 레포 — 오버레이면 `<오버레이>/docs/DECISIONS.md`,
없으면 엔진 `DECISIONS.md` — 에 쓰고, 둘을 같은 레포에 커밋한다. 어디: `skills/harness-profile/SKILL.md` 흐름도·7단계.

## 2026-11-19

### 시크릿 검사 결정론 우선 — 정규식이 걸러 넘긴 것만 `secret-scanner` 가 판정한다

- **무엇**: 분류기가 `secret-scan.sh` 로 변경(커밋 모드 HEAD 대 인덱스, PR 모드 merge-base..HEAD)의 추가·삭제 라인을
  `secret-patterns.json`(패턴·민감 경로 정본, `version` 포함)으로 스캔한다. 결과는 `CLEAN`·`HITS`·`SENSITIVE_PATH`·`SCAN_ERROR`
  이고, 분류 JSON 의 `secretScan` 에 값 없이(패턴 이름·파일·줄 번호만) 남는다. 카테고리 rules.py 의 `SECRET_SCAN` 이 `'auto'`
  일 때만 `CLEAN` 이면 `secret-scanner` 를 건너뛴다(사유 `secret-scan-clean — …`). 그 밖에는 걸린 위치·민감 경로를
  `laneMeta['secret-scanner'].scan` 으로 프롬프트에 넘기고, lane 은 "걸린 것 판정 + 민감 경로 파일 내용 확인" 을 한다.
  카테고리는 `SECRET_SENSITIVE_EXTRA` 로 민감 경로 glob 을 더한다. `receipt.sh record` 는 범위·파일을 분류 artifact 에서
  받지 않고 다시 구해 같은 대상을 다시 스캔해(카테고리는 선언값), status·patternsVersion 이 분류와 다르거나 `CLEAN` 이 아닌데 `secret-scanner` 결과가 없거나 SKIPPED 면
  거부한다(`secret-scan-mismatch`).
- **경로·바이너리 처리**: diff 헤더 경로 표기(`/dev/null`, `a/`·`b/` 접두, 공백 경로의 끝 TAB, `core.quotePath` 에 따른
  C 인용 `"…"`+`\ooo`)를 모두 풀고, 같은 범위의 `git diff --numstat -z` 가 줄 변경이 있다고 한 텍스트 파일이 스캔에서
  하나라도 빠지면 SCAN_ERROR 다(파서 누락이 CLEAN 이 되지 않게). 바이너리(`-\t-`)는 내용을 못 보므로 이름과 무관하게 민감
  경로로 보고, 키 저장소 확장자(`*.p12`·`*.pfx`·`*.jks`·`*.keystore`·`id_rsa*`·`id_ed25519*`)를 민감 경로에 더했다. 따옴표 없는 비밀번호
  할당(YAML·properties·env)과 접속 URL 에 박힌 자격증명은 suspect 패턴으로 LLM 에 넘긴다 — 플레이스홀더는 정규식에서 거르지
  않고 판정에 맡긴다(오탐은 비용, 미탐은 사고). 패턴 정본은 v4 이다.
- **후속 수정(호환, 엔진 버전 그대로)**:
  - 키 이름이 따옴표로 닫힌 뒤 `:`·`=`·`=>` 가 오는 형태(JSON·dict·해시)를 suspect `secret-like-quoted-key` 로 잡고, `secret-like-assign` 에 `=>` 와 세션·접근 토큰/키·비밀번호 계열 어휘를 더했다 — 따옴표 키에 따옴표 없는 값(숫자·불리언·변수 참조)은 일부러 안 잡는다.
  - 기록 단계 재스캔의 거부 사유를 가른다: PR 모드에서 status 가 갈리고 분류 artifact 의 `base.mergeBase` 가 지금 merge-base 와 다르면 `secret-scan-base-moved`(분류 이후 base 브랜치가 움직임), 아니면 `secret-scan-mismatch` — 둘 다 거부다.
  프롬프트의 역할은 auto 카테고리의 HITS·SENSITIVE_PATH 에서만 "걸린 것 판정" 으로 좁히고, always·SCAN_ERROR 는 전수 검사다.
- **기본값은 현행 유지(opt-in)**: 상수가 없거나 `'always'` 면 지금처럼 늘 선택하고, 스캔 결과는 기록만 한다. 엔진·오버레이의
  배포 순서와 무관하게 오버레이 카테고리는 바뀌지 않는다. 이 엔진에서는 `shell-tool` 만 `'auto'` 다. `all` 모드는
  `'always'` 로 본다. 기본 카테고리 `generic` 은 `'always'` 로 둔다 — 미분류 레포가 모두 거기 오므로, `'auto'` 면 미분류
  문서 레포의 개인 데이터 검사와 정규식에 없는 형식의 자격증명 검사가 함께 빠진다.
- **왜**: 한 조직 설치본의 관측 로그에서 `secret-scanner` 는 사실상 모든 게이트에서 돌았지만 FAIL 은 드물었고, 과거 FAIL 은
  모두 정규식(JWT·AWS 키)으로 잡히는 값이었다. 이 단계 비용은 검사 단계 가운데 적지 않은 몫이었다.
- **검증 — 과거 입력 재생(모델 호출 없음)**: 과거 `secret-scanner` 실행의 diff 를 재구성해 새 라우팅으로 돌렸다.
  - 과거 FAIL 은 모두 LLM 으로 넘어갔다 — 일부는 내용 패턴(JWT·AKIA·ASIA)으로, 나머지는 `env/*.yml` 경로 규칙만으로
    (내용은 재구성되지 않았다). 경로 규칙은 빼면 안 되는 안전장치다.
  - 과거 WARNING 은 경로 규칙으로 넘어간 것, 내용이 재구성되지 않아 판정할 수 없는 것, 빈 범위 경고(`SCAN_ERROR` 가 대신한다)로 갈렸다.
  - 재구성 가능한 과거 통과 실행에서 코드 레포는 다수가 정규식 단계에서 끝났고, 문서 레포는 전부 그랬다.
  - AWS 임시 키(`ASIA…`) 지적이 기존 패턴표에 없어 패턴을 더했다.
  - 재구성 가능한 실행은 일부뿐이다(워크트리·임시 클론 삭제, 예전 분류 JSON 의 인덱스 트리 부재, 예전 프롬프트의 범위 부재) —
    대표성은 보장되지 않는다. **측정 스크립트는 이 레포 밖이라 수치는 싣지 않는다**(관측 로그와 과거 전사를 읽는 일회성 재생 스크립트).
- **치른 값**: 문서 레포의 개인 데이터 검사(정규식으로 못 잡는다)는 재생에서 문서 레포 실행이 전부 CLEAN 이었다 — 그런 카테고리를
  `'auto'` 로 두면 그 검사가 사라진다. 그래서 기본값을 `'always'` 로 두고 카테고리가 고른다.
- **이번 변경 범위에 넣지 않았다**: 선택된 lane 이 0개일 때 워크플로 없이 기록하는 단축 경로, 훅(verify)의 커밋 직전 재스캔.
- **어디**: `secret-scan.sh`·`secret-patterns.json`(신규), `classify.sh`(선택 규칙·`secretScan`), `receipt.sh`(record 재스캔,
  CONTRACT `secret-scan-recheck-at-record`), `preflight.js`(`secretScanBlock`), `agents/secret-scanner.md`(역할),
  `categories/shell-tool/rules.py`(`SECRET_SCAN = 'auto'`)·`categories/generic/rules.py`(상수 없음 — always), `meta-test/engine.sh`(회귀). `ENGINE_VERSION` 2.2 → **2.3**
  (호환되는 추가 — 새 선택 상수 둘, 프로필 계약은 그대로).

### `test-runner` 0.7 — 설치본 diff 규칙을 버리고 격리 실행 줄로 검사 대상을 확인한다

- **무엇**: `agents/test-runner.md` 0.7 의 "`diff -q <레포>/hooks/… $HOME/.claude/hooks/…` 가 갈리면 blocking" 규칙을 지웠다.
  meta-test 는 임시 HOME 에 스냅숏(오버레이 레포면 엔진 + 스냅숏 오버레이)을 설치본으로 삼아 돌므로, 검사 대상은 출력의
  `== 격리 실행: …` 줄로 확인하고 `~/.claude` 설치본과의 차이는 판정 근거가 아니다. 그 줄이 없거나 경로가 스냅숏이 아닐 때만
  검사 대상이 틀린 것으로 막는다. 함께, 회귀 명령은 포그라운드로 끝까지(`timeout: 600000`, `run_in_background` 금지) 돌리고
  종료 코드와 통과·실패 수를 본 뒤에 보고한다 — `preflight.js` 의 회귀 명령 프롬프트에도 같은 문장을 넣었다(meta-test 가
  목록에 있을 때만 격리 줄 문장을 붙인다).
- **왜**: 설치본은 머지·재설치 전에는 언제나 옛 판이라, 훅을 고치는 커밋은 그 규칙대로면 매번 FAIL 이다. 2026-11-19
  한 브랜치에서 이 지적이 커밋·PR 게이트에 되풀이돼 사유를 남긴 우회로 넘겼고, 같은 변경이 통과한 라운드도 있었다 — 판정이
  흔들렸다. 별도로 meta-test 를 백그라운드로 띄우고 끝나기 전에 보고해 "통과·실패 수 미확인" 으로 막힌 실행도 있었다.
- **측정**: flip 입력 `eval/fixtures/overlay-hooks-change.sh`(측정 전용 카테고리 `eval-overlay`, 기대 `test-runner` PASS)를
  더했다. 정의 변경 전후 수치는 PR 본문에 둔다.
- **어디**: `agents/test-runner.md` 0.6·0.7 공통 문단과 0.7, `skills/preflight/preflight.js` 회귀 명령 블록,
  `eval/fixtures/overlay-hooks-change.sh`·`eval/fixtures/overlay-hooks-regress.sh`·`eval/fixtures/_overlay/categories/eval-overlay/`, `SKILL.md` 참고 절.

### 빈 게이트 단축 경로 — 선택된 lane 이 없는 커밋은 워크플로 없이 한 호출로 기록한다

- **무엇**: `preflight-fast.sh <repo> commit [--msg-file=<초안>]`(신규)가 `classify.sh` 를 같은 인자로 돌리고, 필수 lane
  (`selected` + `sequential`)이 비어 있을 때만 모든 lane 을 SKIPPED(사유는 분류의 `notSelected` 그대로)로 채워
  `PF_RECORD_VIA=fast-path receipt.sh record commit` 을 부른다. 선택이 있으면 기록하지 않고 exit 10, 분류 실패면 그 종료코드,
  `pr`·`all`·`--qa`·`--review`·`--body-file` 은 exit 2 로 거부한다. 사실 주장 검사가 WARN 이면 요약에 한 줄 보인다(판정 영향 없음).
- **기록 쪽**: 단축 경로 기록도 정식 기록과 같은 절차 검사(인덱스·브랜치·모드·HEAD 결속, 시크릿 재스캔, 하네스 뷰)를 지난다.
  전사 없이 기록하는 경로는 원래 허용돼 있었고(`required and not lanes` 조건 — 필수 lane 이 비면 걸리지 않는다), 이번에 실행으로
  확인했다(meta-test FP-a). 추가한 것은 표시와 그 표시의 조건이다 — `via: fast-path` 가 영수증 항목·`procedure`·관측 로그
  record 이벤트에 남고, 그 표시로 온 기록은 필수 lane 이 있거나 SKIPPED·NOT_APPLICABLE 밖의 결과를 보고하면
  `fast-path-not-empty` 로 거부한다(CONTRACT `fast-path-requires-empty-selection`). 모르는 표시 값은 `via-unknown`.
  표시 없이 `'{}'` 로 기록하는 기존 경로는 그대로다 — 표시는 우회를 새로 막는 장치가 아니라 단축 경로 기록을 셀 수 있게 하는
  관측이고, 표시를 단 기록이 빈 선택이라는 것만 보장한다.
- **훅 안내**: 커밋을 막는 deny 본문에 `<설치 루트>/skills/preflight/preflight-fast.sh <repo> commit` 을 채워 넣는다 —
  스킬 문서를 읽지 않은 세션도 부를 수 있게. 설치 루트는 훅이 이미 쓰는 `PF_ROOT` 다.
- **왜**: 정식 절차는 메인 세션에서 스킬 로드 → 분류 → 워크플로 → 기록 → 커밋의 턴을 밟고, 턴마다 그 세션의 컨텍스트 전체를
  다시 읽는다. 선택된 lane 이 없는 커밋은 워크플로가 할 일이 없으므로 그 턴들이 결과를 바꾸지 않는다. 단축 경로는
  (스테이징과 함께) 단축 호출 → 커밋의 두 호출이다. 시크릿 검사 결정론 우선(위)으로 `shell-tool` 처럼 `SECRET_SCAN = 'auto'`
  인 카테고리에서 선택된 lane 이 없는 커밋이 생겼다. 비용 수치는 재현 명령이 이 레포에 없어 싣지 않는다.
- **이번 범위에 넣지 않았다**: PR 게이트(`pr-quality` 가 늘 선택되어 해당 없음), `always` 카테고리(`secret-scanner` 가 늘 선택되어
  해당 없음).
- **어디**: `preflight-fast.sh`(신규), `receipt.sh`(`PF_RECORD_VIA`·`via`·`fast-path-not-empty`·`via-unknown`),
  `hooks/preflight-gate.sh`(deny 안내), `SKILL.md`(맨 앞 3줄·관측 로그 사유), `meta-test/engine.sh`(FP-a~f).
  `ENGINE_VERSION` 2.3 → **2.4**(호환되는 추가 — 새 진입점, 프로필 계약은 그대로).

## 2026-11-23

### 기록 단계가 시크릿 검사 모드를 다시 구한다

- `receipt.sh record` 가 재스캔(`secret-scan.sh --category <선언 카테고리>`, 루트는 `classify.sh` 와 같은 엔진·오버레이 순서)의 `categoryMode` 로 모드를 다시 구하고(`all` 분류는 always), always 인데 `secret-scanner` 결과가 없거나 SKIPPED·NOT_APPLICABLE 이면, 또는 분류의 `secretScan.mode` 와 다르면 `secret-scan-mode-mismatch` 로 거부한다(백로그 「record 단계가 카테고리의 `SECRET_SCAN` 을 다시 계산하지 않는다」). 한계: 카테고리 **이름**을 위조하면(always 카테고리를 auto 카테고리 이름으로) 그 이름의 규칙으로 구하므로 통과한다 — 소속 재판정은 하지 않았다. 호환 수정이라 `ENGINE_VERSION` 은 그대로. 어디: `secret-scan.sh`(`categoryMode`), `receipt.sh`(CONTRACT `secret-scan-recheck-at-record` (c)), `classify.sh`·`secret-scan.sh`(CONTRACT `secret-scan-mode-rule`), `SKILL.md`, `meta-test/engine.sh`(SS-o).

### flip 측정 실행을 레포에 넣었다 — 헤드리스 세션에 정의를 주입하는 `flip.sh run`

- **무엇**: `eval/flip.sh run <out> [--k=N] [--agent=<lane>=<정의 파일>]... [--model=M] [--jobs=N]` 이 prepare 한 입력마다 결과가
  k 개가 되도록 헤드리스 세션(`${CLAUDE_BIN:-claude} -p`)을 띄워 워크플로를 한 번씩 돌린다. 실행마다 `args.json` 과 고유 `runId` 를
  리터럴로 담은 래퍼 워크플로(`<입력>/run-<i>.wf.js`)를 만들고 세션에는 그 경로만 준다(JSON 을 중계시키면 문자열로 넘어가 워크플로가
  args 를 못 읽었다). `--add-dir` 로 측정 디렉터리와 `preflight.js` 자리를 둘 다 연다(Workflow 는 그 밖의 scriptPath 를 거부한다).
  읽히는 결과는 다시 돌리지 않고(이어 채움), 통과한 결과만 `runs.txt` 에 더한다. `--agent` 는 정의 파일의 frontmatter
  (description·model·tools)와 본문을 `--agents` 로 주입하고 manifest `injected` 에 실경로·sha1 을 남긴다. 이미 다른 정의(또는 주입 없음)로
  돈 디렉터리면 거부한다. `score` 는 주입 lane 의 다이제스트·출처를 주입 파일로 보고하고, 그 lane 에 설치본≠레포 경고를 내지 않는다.
- **왜**: 에이전트 정의는 세션 시작 때 고정된다 — `agents/<lane>.md` 를 고친 세션에서 Workflow 로 돌리면 고치기 전 정의를 재고, 새로 만든
  정의 파일은 그 세션에 보이지 않는다(실측). 지난 전후 측정은 임시 스크립트로 헤드리스 세션에 정의를 주입했는데, 그 스크립트가 레포에
  없었고 manifest 의 `agents` 는 주입한 정의가 아니라 설치본을 기록했다 — 잰 정의와 기록된 정의가 달랐다.
- **치른 값**: 실행마다 헤드리스 오케스트레이터 세션이 하나씩 더 돈다(기본 sonnet — lane 비용에 더해지는 몫). 결과 파일은 그 세션의
  LLM 이 Write 로 옮긴다 — 가공하거나 빼먹을 수 있어, run 은 파일이 JSON 으로 읽히고 `lanes` 가 있는지만 확인하고 내용의 충실성은
  보장하지 않는다. `--agents` 에는 frontmatter 의 `effort` 등 다른 키가 실리지 않는다.
- **어디**: `eval/flip.sh`(`run`, score 의 `injected`), `SKILL.md`(참고 절), `meta-test/engine.sh`(flip run — `CLAUDE_BIN` 스텁, 모델 호출 없음).

## 2026-11-24

### 분류 한 번 — `preflight-run.sh prepare`

- **무엇**: `preflight-run.sh prepare <repo> commit|pr|all [--round=N] [--prior=<파일>] [classify.sh 플래그…]`(신규)가 분류를 한 번
  돌리고 다음 행동을 JSON 한 줄로 낸다. 단축 경로 대상(commit, 플래그는 `--msg-file` 뿐)이고 선택 lane 이 0개면 `via: fast-path`
  기록까지 하고 `action=recorded`, 아니면 데이터 스크립트를 쓰고 `action=workflow` 와 Workflow 에 그대로 넣을 `scriptPath`·`args`
  (`repo`·`mode`·`round`·`classificationScript`·`classificationSha256`, 있으면 `prBodyFile`·`priorFindings`)를 낸다. `--round`·`--prior`
  는 prepare 가 쓰고 `classify.sh` 에 넘기지 않는다. 분류 실패면 stdout 이 비고 그 종료코드로 끝난다.
- **한 벌로 둔 것**: SKILL.md gate-args 블록의 `pf_gate_args` 는 이제 `preflight-run.sh gate-args` 를 부르는 한 줄이다 — 분류 실패 전달·
  `classify-sha256` 필수·데이터 스크립트 쓰기가 스크립트 한 곳에 있다. 블록을 `lib.sh` 로 옮기지 않은 이유: 블록은 메인 세션의 셸에서
  정의되는데 그 셸이 bash 라는 보장이 없고(`lib.sh` 는 `BASH_SOURCE` 에 기댄다), 명령 호출은 셸에 무관하다. 단축 경로의 대상 조건·판정·
  기록은 `lib.sh` 의 `pf_fast_eligible`·`pf_fast_plan`·`pf_fast_record` 로 옮겨 `preflight-fast.sh` 와 prepare 가 같이 쓴다.
- **왜**: 메인 세션 게이트 턴을 단계별로 나눠 보면 `classify.sh` 를 단독으로 돌린 턴과 분류·인자를 다시 만든 턴이 각각 워크플로
  실행 수에 가까웠다(관찰 — 집계 스크립트가 이 레포 밖에 있어 수치는 적지 않는다). 분류 단독 실행 뒤 같은 인자로
  `pf_gate_args` 를 다시 부르면 분류가 두 번 돌고 턴도 두 번 쓴다. prepare 는 그 둘을 한 호출로 합친다.
- **한계**: 턴 수 감소는 아직 재지 않았다 — 같은 집계를 배포 뒤 다시 돌려야 안다. `scriptPath` 의 원본 경로(심링크를 푼
  `preflight.js`)가 세션이 읽을 수 없는 자리면 Workflow 가 거부한다 — `PF_CLS_DIR` 를 주면 그 폴더에 사본을 둔다. 사본은 덮어쓰기라
  같은 폴더를 두 세션이 쓰면 마지막 것이 남는다(내용은 같은 설치본이면 같다). 커밋 훅의 deny 안내는 아직 `preflight-fast.sh` 를 가리킨다.
- **어디**: `preflight-run.sh`(신규), `lib.sh`(`pf_fast_*`), `preflight-fast.sh`(공용 함수 사용), `SKILL.md`(맨 앞·§ 1·§ 2·gate-args 블록),
  `meta-test/engine.sh`(RUN-a~g). `ENGINE_VERSION` 2.4 → **2.5**(호환되는 추가 — 새 진입점, 프로필 계약은 그대로).

### 워크플로 안에서 기록

- **왜**: 게이트가 PASS 면 메인 세션이 워크플로 결과에서 `receiptLanes` 를 꺼내 파일로 쓰고 `receipt.sh record` 를 다시 부르느라
  게이트마다 메인 턴이 더 들었다(관찰 — 집계 스크립트가 이 레포 밖에 있어 수치는 적지 않는다). 메인 턴은 큰 컨텍스트를 다시 읽어
  비싸다. 워크플로 스크립트는 셸을 못 돌리고 파일을 못 쓰며 자기 전사 디렉터리 경로를 모르므로, 기록은 에이전트 하나가 한다.
- **무엇**: `preflight.js` 의 마지막 단계 — 집계 verdict 가 PASS 이고 측정 전용이 아니고 `args.autoRecord !== false` 이면
  haiku·effort low 기록 에이전트(label `record`, `gateAgent` 경유)가 명령 **하나**만 돌린다:
  `bash <engineDir>/receipt.sh record commit|pr <repo> --lanes-b64=<b64> --lanes-sha256=<hex> --transcripts-marker=pf-record:<꼬리>:<16hex>`.
  `engineDir` 은 `classify.sh` 가 분류에 싣는다(새 키). 꼬리는 `args.runId || classification.runNonce`, 16hex 는 분류 바이트 sha256
  (인라인 분류면 분류 객체 직렬화의 sha256) 앞 16자다. 결과에 `recorded: {status: RECORDED|REFUSED|ERROR|SKIPPED, reason, output}` 이
  붙고, RECORDED 면 `next` 가 "record 를 다시 부르지 말고 커밋으로", 아니면 지금까지의 메인 기록 안내다. FAIL·NEEDS_CONFIRM 은
  부르지 않는다 — waiver 는 사용자 승인이라 메인 몫이다. `receipt.sh record` 는 두 옵션을 새로 받는다: `--lanes-b64`+`--lanes-sha256`
  (디코드 바이트 sha256 이 다르면 `lanes-digest-mismatch`), `--transcripts-marker`(설정 루트 `CLAUDE_CONFIG_DIR` 또는 `~/.claude` 의
  `projects/*/*/subagents/workflows/wf_*/agent-*.jsonl` 중 최근 6시간 안에 바뀐 전사에서 표식을 찾아 wf 디렉터리가 정확히 하나일 때만
  쓴다 — 아니면 `transcripts-marker-unresolved`). 표식을 주면 기록 경로 표시가 `via: workflow` 가 되고(로그·영수증), 표식 없이
  `PF_RECORD_VIA=workflow` 는 `via-unknown` 이다. 그 뒤 검사는 위치 인자 형태와 같다.
- **충실도**: lane 결과는 모델이 명령에 옮겨 적으므로 sha256 으로 대조한다 — 분류 적재와 같은 `_sha256Hex`·`_utf8Encode` 로 워크플로가
  계산하고 receipt.sh 가 디코드 바이트로 다시 계산한다(한 글자라도 바뀌면 거부). 옮겨 적기 전에 lane 상태를 바꾸는 위조는 이 대조가
  아니라 기존 전사 검증(`no-lane-evidence`·`concealed-promotion`·`sequence-violated`)이 잡는다 — 표식으로 찾은 디렉터리는 그 워크플로의
  lane 전사가 든 디렉터리다. 기록 시점에 워크플로는 끝나지 않았다: 기록 에이전트 자신은 결과가 없고, 스냅숏·재측정 정리는 집계 전에
  끝나므로 기록이 마지막 에이전트다. 기록·정리 에이전트는 구조화 출력에 `lane` 이 없어 전사 귀속(수락된 `StructuredOutput.lane` 만)에
  들어가지 않는다 — 별도 무시 규칙을 두지 않았고, lane 전사 없이 그 둘만 있는 디렉터리는 그대로 `no-lane-evidence` 다(meta-test WR-d).
- **한계**: 기록 에이전트가 결과를 지어내 RECORDED 로 보고해도(종료코드 0 과 `recorded: ` 줄) 영수증이 없으면 커밋 훅의 verify 가
  막는다 — 그때 메인이 기록하면 된다. 같은 꼬리·같은 분류로 워크플로를 두 번 돌리면 표식이 두 디렉터리에 있어 거부된다(폴백).
  표식의 16hex 를 분류 artifact 와 대조하지는 않는다 — 탐색 키일 뿐이다. base64 가 길어 모델이 옮기다 틀릴 수 있고, 그때는
  `lanes-digest-mismatch` 로 폴백한다. 턴 감소는 아직 재지 않았다. `eval/flip.sh` 실행은 `autoRecord: false` 를 넘겨
  측정 입력 레포에 영수증을 남기지 않는다.
- **폴백**: `recorded.status` 가 RECORDED 가 아니면 지금까지처럼 메인이 `receiptLanes` 를 파일로 써서
  `receipt.sh record … @<lanes.json> "" <Transcript dir>` 로 기록한다(SKILL.md § 4).
- **어디**: `preflight.js`(BEGIN auto-record · CONTRACT `auto-record-pass-only`, 결과 `recorded`), `receipt.sh`(CONTRACT
  `workflow-record-inputs`, via 어휘), `classify.sh`(`engineDir`), `SKILL.md`(§ 4·관측 로그), `meta-test/engine.sh`(WR-a~g).
  `ENGINE_VERSION` 2.5 → **2.6**(호환되는 추가 — 새 옵션·결과 키, 위치 인자 형태는 그대로).

### lane 결과는 전사에서 읽는다 — 기록 명령에서 base64 를 뺐다

- **왜**: 2.6 의 워크플로 안 기록이 PR 게이트에서 매번 `lanes-digest-mismatch` 로 거부돼 메인 기록으로 폴백했다. 2026-11-24
  오버레이 레포 게이트 4회 중 커밋 게이트 1회는 RECORDED, PR 게이트 2회는 REFUSED. 두 거부의 기록 에이전트 전사를 대조하면
  프롬프트의 base64 는 sha256 과 맞았고(3108자·2388자), 에이전트가 명령에 옮겨 적은 값이 달랐다 — 한 번은 1349번째 글자 뒤 201자가
  빠졌고(2907자, 디코드 실패), 한 번은 2164번째 글자부터 바뀌었다(2384자). PR 게이트는 lane 이 여럿이고 `metrics` 가 `reason` 으로 들어가
  lane 결과가 수 KB 다. 커밋 게이트(lane 하나)는 짧아 옮겨 적기가 맞았다. 옮겨 적기 오류는 길이에 따라 늘므로 재시도로 풀리지 않는다.
  재현: 위 전사(`subagents/workflows/wf_*/agent-*.jsonl` 중 `--lanes-b64` 가 든 것)의 첫 user 메시지와 Bash `tool_use` 의 `--lanes-b64=` 값 비교.
- **무엇**: 기록 명령은 `receipt.sh record commit|pr <repo> --lanes-sha256=<hex> --transcripts-marker=<표식>` 이다. base64 는 기록 에이전트
  프롬프트의 `pf-record-lanes=<b64>` 줄에만 싣고, receipt.sh 가 표식으로 찾은 wf 디렉터리에서 첫 user 메시지에 표식이 든 전사를 골라
  그 메시지(런타임이 쓴 프롬프트)의 그 줄을 디코드해 sha256 으로 대조한다. 모델이 옮겨 적는 값은 sha256(64자)·표식·레포 경로뿐이다.
  첫 user 메시지만 입력이다(2026-11-25 「사용자 요청 중계 메시지 뒤의 기록 프롬프트도 읽는다」에서 첫 응답 전 user 메시지로 넓힘) — 에이전트 자신의 도구 호출·출력(뒤 줄)에 쓴 줄은 읽지 않는다. 표식이 든 프롬프트나 그 줄이 하나가 아니면
  `lanes-payload-unresolved`, 출처(표식·`--lanes-b64`) 없이 sha256 만 오면 `lanes-digest-mismatch`. `--lanes-b64` 는 그대로 받는다(2.6 형태).
- **충실도**: 전사는 런타임이 쓴다. 프롬프트 바이트가 곧 워크플로가 계산한 바이트이므로 옮겨 적기 오류가 끼어들 자리가 없다. lane 상태
  위조는 지금처럼 전사 검증(`no-lane-evidence` 등)이 잡는다.
- **전사 형식**: 런타임은 계산된 프롬프트 앞에 `[Workflow harness — computed task] …` 머리말 한 줄을 붙이고 모든 줄을 공백 두 칸
  들여 쓴다(2026-11-24 기록 에이전트 전사 실측). 그래서 payload 줄은 줄 머리 공백을 허용해 찾고, meta-test 스텁도 같은 형태로 쓴다.
- **한계**: 전사 형식(첫 `message.role == "user"` 줄의 문자열 또는 text 블록)에 기댄다 — 형식이 바뀌면 `lanes-payload-unresolved` 로
  폴백한다(게이트가 열리지는 않는다). 실제 PR 게이트에서 RECORDED 가 나는지는 머지 뒤 첫 게이트에서 관찰한다.
- **어디**: `preflight.js`(auto-record `payload`·기록 프롬프트), `receipt.sh`(CONTRACT `workflow-record-inputs`), `SKILL.md`(관측 로그 어휘),
  `meta-test/engine.sh`(WR-h: 긴 lane 결과 + 명령의 긴 값을 망가뜨리는 기록 에이전트 스텁으로 끝-대-끝 RECORDED;
  WR-i: 프롬프트 payload 출처 규칙; WR-j: 명령 길이). `ENGINE_VERSION` 2.6 → **2.7**(호환 — 새 거부 어휘, 2.6 옵션 형태는 그대로).

### 기록 단계가 카테고리 소속을 다시 판정한다

- **왜**: 2026-11-23 「기록 단계가 시크릿 검사 모드를 다시 구한다」는 분류 artifact 가 **선언한** 카테고리 이름의 `rules.py` 로 모드를
  구했다 — 같은 절의 한계대로, always 카테고리(`generic`) 분류의 `category` 를 auto 카테고리 이름(`shell-tool`)으로 바꾸고
  `secretScan.mode` 를 `auto` 로, `secret-scanner` 를 빼면 재스캔이 CLEAN 일 때 기록이 통과했다(meta-test CR-c 가 이 위조를 재현한다).
  카테고리 이름은 시크릿 검사 모드만이 아니라 관례 lane·QA 규칙도 고르므로, 이름을 믿는 한 소속이 바뀐 분류를 기록이 받는다.
- **무엇**: `receipt.sh record` 가 시크릿 재스캔 앞에서(CONTRACT `category-recheck-at-record`) `classify.sh <dir> category` 로 소속을
  다시 판정한다. 커밋 모드는 인덱스 스냅숏(조회의 기본), PR 모드는 새 옵션 `--of=pr` 로 HEAD 스냅숏 — 분류와 같은 스냅숏이다.
  판정 코드는 분류와 같은 경로다(`--of=pr` 는 `MODE=pr` 로 스냅숏·base 해석까지 pr 분류와 같은 줄을 지나고 판정 직후 끝난다).
  카테고리 루트(엔진 다음 오버레이)·프로필 고정·겹침·fallback 규칙도 그대로다. 다시 판정한 카테고리가 선언과 다르면
  `category-mismatch`(로그 `declared`·`rejudged`), 재판정이 exit 3(겹침·적재 실패·프로필 불일치)이거나 실행·출력이 깨지면
  `category-unresolved`(`detail`: `overlap`·`load-failed`·`profile`·`error`)로 거부한다.
- **순서**: 스냅숏 결속(커밋 `index-changed`, PR `stale-head`)이 먼저다. 분류 뒤 다른 카테고리 표식을 스테이징하면 소속도 바뀌지만
  사유는 `index-changed` 다 — 대상이 바뀐 것이 먼저이고, 소속 불일치는 그 결과다(meta-test CR-e, 커밋·PR 둘 다).
- **함께 바꾼 것 — 모드 거부 문구를 원인별로**: `secret-scan-mode-mismatch` 는 사유 코드를 그대로 두고(로그 호환) 사람에게 보이는
  문구와 로그 `detail` 을 원인 코드 목록으로 나눴다 — `lane-missing`(결과 없음 → 재분류), `lane-skipped`(SKIPPED → lane 재실행),
  `lane-not-applicable`(NOT_APPLICABLE → 카테고리 확인 뒤 lane 재실행), `mode-differs`(분류의 mode 가 다시 구한 값과 다름 → 카테고리
  규칙 확인 뒤 재분류). 원인마다 할 일을 한 줄씩 붙이고, 둘 이상이면 모두 싣는다. `detail` 은 원래 사람이 읽는 문장 목록이었는데
  이제 코드 목록이고, 문장은 새 키 `facts` 에 있다. 이 사유로 거부된 실례는 없었다(관찰) — 문구만의 변경이다.
- **치른 값**: 기록마다 카테고리 판정 한 번(파이썬 기동 + `git ls-files`/`ls-tree` + 각 `rules.py` 의 `match`).
  이 레포 체크아웃(추적 파일 117개)에서 10회 실측 중앙값: 커밋 모드 0.120초, PR 모드(`--of=pr`) 0.137초(2026-11-24).
  재현: 레포 루트에서 `bash skills/preflight/classify.sh "$PWD" category [--of=pr]` 를 10회 돌려 벽시계 시간의 중앙값을 낸다.
- **한계**: 재판정은 판정 **입력**(스냅숏)이 같을 때 같은 답을 낸다는 데 기댄다 — 분류와 기록 사이에 `rules.py`·`categories.json`·
  프로필·오버레이 설정이 바뀌면 정직한 분류도 `category-mismatch`·`category-unresolved` 로 거부된다(다시 분류하면 된다).
  설치본 `ENGINE_VERSION` 을 못 읽게 된 경우도 같다 — 프로필이 있으면 재판정이 프로필 결속에서 멈춰 `category-unresolved`
  (detail `profile`)다. 그래서 「엔진 버전 표식」의 기록 불개입은 "기록 자신은 이 값으로 판정하지 않는다" 로 좁혀진다
  (meta-test 「엔진 버전」 절: 프로필 없는 오버레이에서 기록 진행·null, 프로필이 있으면 거부).
  `all` 분류는 커밋 기록으로만 받으므로 인덱스로 판정한다. 카테고리 이름이 아닌 다른 artifact 필드(`selected` 의 관례 lane 등)의
  위조는 이 검사 범위 밖이다.
- **해소**: 2026-11-23 「기록 단계가 시크릿 검사 모드를 다시 구한다」의 한계 문장(카테고리 이름 위조)은 이 절로 닫힌다.
- **어디**: `classify.sh`(category 조회 `--of=commit|pr`), `receipt.sh`(CONTRACT `category-recheck-at-record`, CONTRACT
  `secret-scan-recheck-at-record` (c) 원인 코드), `SKILL.md`(관측 로그 사유·라우팅 표), `meta-test/engine.sh`(CR-a~e, SS-o 원인별 문구),
  `docs/backlog.md`(닫힘 항목에 후속 한 줄). `ENGINE_VERSION` 은 그대로다 — 2026-11-23 절과 같은 종류(위조 경로를 닫는
  호환 강화, 프로필 계약 그대로)라 그 절의 관례를 따랐다.

### Python 테스트를 분류기가 확정한다

- **왜**: `.py` 는 `code-reviewer` 대상(`CODE_EXT`)인데 `test-runner` 는 eslint·tsc·jest 만 돌아, `.py` 변경에서 `test-runner` 가
  `no-testable-file-change` 로 빠졌다 — Python 레포의 테스트는 어느 게이트에서도 돌지 않았다(백로그 「Python 레포의 테스트가 돌지 않는다」).
  관찰: 관측 로그상 `.py` 를 바꾼 게이트 라운드가 있는 레포 중 테스트가 있는 레포는 둘이고 둘 다 표준 `unittest`(TestCase)다 —
  하나는 테스트 파일이 패키지가 아닌 폴더에(`tools/test_*.py`), 하나는 `tests/` 패키지(`__init__.py`)에 있다. 테스트가 없는 Python 레포도 있다.
  그 머신에는 pytest 가 없다. 집계 스크립트가 이 레포 밖에 있어 수치는 적지 않는다.
- **무엇**: 카테고리와 무관한 엔진 공통 규칙(`classify.sh`, 카테고리 `suites` 바로 뒤). 커밋·PR 대상에 `.py` 로직 변경(기존
  `logic_changed` 휴리스틱 — 주석·공백만이면 제외)이 있고 스냅숏에 `test_*.py`·`*_test.py` 가 있으면 `test-runner` 를 고르고 회귀
  명령을 확정한다. 테스트 파일은 **그 파일이 있는 디렉터리**별로 묶는다. 러너는 `_py_runner` 한 함수가 스냅숏 내용으로 정한다 —
  pytest 신호가 하나라도 있으면 pytest: 루트의 pytest 설정(`pytest.ini`, `pyproject.toml` 의 `[tool.pytest…`, `setup.cfg`·`tox.ini` 의
  `[tool:pytest]`·`[pytest]`, 근거 `config`), 스냅숏 어디든 `conftest.py`(`conftest`), 함수형·클래스형 테스트 파일(`function-style`), 파싱 실패 파일
  (`parse-error`). 파일 형은 `_py_test_style` 하나가 **구문 트리(`ast.parse`)** 로 정한다 — 클래스의 베이스는 같은 모듈의 클래스 정의로 따라가
  해소한다(순환 방지) — 끝 이름(Name·Attribute 의 마지막 이름)이 `…TestCase`(`TestCase`·`unittest.TestCase`·`IsolatedAsyncioTestCase` …)에
  닿으면 TestCase 클래스, 베이스가 없거나 `object` 이거나 같은 모듈 안에서 `…TestCase` 없이 끝나면 일반 클래스, 다른 모듈에서 import 한
  베이스처럼 해소할 수 없으면 그 클래스는 근거로 쓰지 않는다(unknown). 모듈 수준 `def test*`·`async def test*` 나 이름이 `Test` 로 시작하는
  일반 클래스(pytest 클래스형)가 있으면 function, TestCase 클래스만 있으면 unittest(`class Base(unittest.TestCase)` + `class TestFoo(Base)`
  포함), 판정할 테스트가 없으면(헬퍼만·해소 불가 클래스만) 판정에서 뺀다, 파싱 실패는 pytest 쪽(0개 실행으로 통과하는 것보다 실패가 낫다).
  해소 불가 베이스만 있는 파일은 다른 신호가 없으면 unittest 로 남는다 — 그 베이스가 TestCase 면 discover 가 실제로 찾아 돈다(py(w)),
  TestCase 가 아니면 0개 실행으로 3.12+ 는 FAIL(exit 5), 그 전 버전은 통과한다(한계). import 문은 근거가 아니고 주석·문자열은 트리에 없다.
  모든 테스트 파일이 unittest 형이고 신호가 없을 때만 unittest 다. unittest discover 는 함수형 테스트를 0개로 센다(3.12+ exit 5 를 test-runner 가 환경
  문제로 오진하기 쉽고, 3.12 미만은 0개로 통과) — 그래서 신호 하나로 pytest 로 기운다. pytest 면 `cd <스냅숏> && python3 -B -m pytest -q -o cache_dir=$(mktemp -d) <dirs>`(2026-11-25 이전 `-p no:cacheprovider`)
  한 개, unittest 면 디렉터리마다 `cd <스냅숏> && python3 -B -m unittest discover -s <dir> [-t <top>] -p 'test_*.py'`(`*_test.py` 만 있으면
  `-p '*_test.py'`). 디렉터리가 패키지(`__init__.py`)면 `__init__.py` 가 이어지는 가장 위 패키지의 부모를 `-t` 로 준다(루트면 `-t .`) —
  import 이름이 패키지 경로가 된다. 다른 디렉터리 a 의 `discover -s a` 가 이미 수집하는 디렉터리(a→d 사이가 모두 패키지, 같은 패턴)는
  명령을 뺀다 — 루트와 패키지 `tests/` 가 함께면 명령 하나다. pytest 인자는 조상이 이미 인자인 디렉터리를 뺀다(비패키지 하위도 수집한다). 이름은 `python-tests`·`python-tests:<dir>`,
  `laneMeta.test-runner.pythonTests` 에 사유(`python-tests — …`)·러너·근거(`why`: `config`·`conftest`·`function-style`·`parse-error`)·설정 파일·함수형·파싱 실패 파일(최대 5개)·디렉터리가 남는다. 테스트가 없으면 아무것도 하지 않는다 —
  `test-runner` 는 지금 사유 그대로다.
- **카테고리 suites 와의 관계**: 대체하지 않고 **더한다**(`suites` 목록에 extend). 엔진 레포(`shell-tool`)는 지금 추적 파일에
  `test_*.py`·`*_test.py` 가 없어(`git ls-files` 0건) 회귀 명령 집합이 그대로다. 그런 파일이 생기면 `meta-test` 와 함께 돈다 — 둘 다
  커밋될 내용을 검사하는 명령이라 겹쳐도 덜 도는 쪽이 아니다.
- **기록 단계**: `suite-not-run` 은 그대로 적용된다 — `marker` 가 명령 문자열 자체(`python3 -B -m unittest discover …`)라서
  `receipt.sh` 의 `_ran_script` 가 전사에서 그 문자열이 명령 자리에 왔는지 센다(`cd <경로> && ` 뒤, `/usr/bin/` 같은 경로 접두, 뒤의
  `2>&1 | tail` 은 허용). 패턴·플래그를 바꿔 돌리면 확정된 명령의 실행이 아니다. `receipt.sh` 는 고치지 않았다.
- **프롬프트**: Python 전용 레포는 package.json 이 없어 `tscOnly=True` 다. `preflight.js` 가 그 값으로 "실행 가능한 테스트가 없다 —
  `tsc --noEmit` 만" 을 회귀 명령과 함께 내면, lane 이 그 문장을 따라 회귀 명령을 건너뛰고 기록이 `suite-not-run` 으로 거부된다. 그래서
  변이 하네스가 아닌 회귀 명령이 하나라도 있으면 그 문장을 내지 않는다(`tscOnly` 는 jest 기준선일 뿐이다). 분류기에서 Python 블록만
  `tscOnly` 를 안 세우는 방법은 고르지 않았다 — shell-tool 카테고리 suites 도 같은 `setdefault` 로 엔진 레포(package.json 없음)에 같은 충돌을
  만들고, 프롬프트 한 곳에서 막으면 두 경로가 같이 닫힌다. pytest 명령은 `-B` 와 스냅숏 밖 캐시 폴더(2026-11-25 「pytest 캐시는 실행마다 새 임시 폴더에」)로 스냅숏에 `__pycache__`·`.pytest_cache`
  를 쓰지 않는다(unittest 경로의 `-B` 와 같다).
- **test-runner**: 회귀 명령을 글자 그대로 돌리고 종료 코드·마지막 요약 줄을 보고한다. 명령을 돌리지 못하면(예: `No module named pytest`)
  다른 회귀 명령과 같이 FAIL 이다 — reason 에 원인이 환경임과 해결(pytest 설치)을 적는다. `Ran 0 tests`·`NO TESTS RAN`·`no tests ran` 은
  테스트를 찾지 못한 것으로 FAIL, reason 에 0개 실행과 분류기 판정 근거를 적는다 — 환경 문제로 쓰지 않는다(`agents/test-runner.md` 0.8).
- **해소 — 최상위로 묶던 첫 판**: 처음에는 최상위 디렉터리별로 묶었는데, unittest discover 는 `-s` 아래를 패키지로만 내려가
  `skills/preflight/test_m.py` 같은 비패키지 중첩 테스트를 `-s skills` 로 0개 실행했다(Python 3.12+ 는 exit 5 `NO TESTS RAN` 으로 매
  게이트 FAIL, 그 전 버전은 0개로 통과 — 커밋 게이트 리뷰가 재현). 묶는 단위를 테스트 파일의 디렉터리로 바꿔 해소했다. 회귀 단언은
  확정 명령을 픽스처에서 실제로 돌려 `Ran N tests` 의 N≥1 까지 본다(py(h)~(j)). 같은 리뷰가 함수형 테스트·conftest 만 있는 레포도 unittest 로 떨어져 0개 실행되는 경로를 짚어, 러너 선택을
  위 `_py_runner` 로 넓혔다(py(l)~(o)). 그 첫 판은 파일 형을 정규식(`import unittest`·`TestCase` 문자열)으로 봐서
  `from unittest.mock import patch` 를 쓰는 pytest 함수형 파일을 unittest 형으로 세 0개 실행했다(3.14 에서 exit 5 재현) — 정규식 휴리스틱이
  입력마다 다르게 틀려, 판정을 구문 트리로 바꿨다(py(p)~(u)). 구문 트리 첫 판은 베이스 끝 이름만 봐서 같은 모듈의
  `Base(unittest.TestCase)` 를 상속한 `TestFoo(Base)` 를 pytest 클래스형으로 세 순수 unittest 레포에 pytest 명령을 확정했다 — 베이스를 같은
  모듈 안에서 해소하고, 해소 불가는 근거에서 빼게 좁혔다(py(v)~(x)).
- **한계**: pytest 설정은 스냅숏 **루트**만 본다. 기준선 비교는 없다(다른 회귀 명령과 같이 하나라도 실패하면 FAIL).
  pytest 로 판정된 레포(설정·conftest·함수형)에서 그 파이썬에 pytest 가 없으면 게이트가 막힌다 — 의도다. `preflight.js` 의 회귀 명령 지시("돌리지 못했으면
  그것도 FAIL")를 따라 fail-closed 로 두었고, 해결은 pytest 설치다(test-runner 는 reason 에 환경 원인과 해결을 적는다).
- **인터프리터 전제**: 확정 명령은 `python3` 를 경로 없이 부른다 — lane 의 셸이 물려받은 `PATH` 에서 먼저 찾은 `python3`(보통 시스템
  파이썬)다. venv·uv·poetry 같은 가상환경을 감지하지 않는다. 의존성을 가상환경에만 둔 레포는 테스트 모듈 import 가 실패해 FAIL 이다(fail-closed,
  pytest 부재와 같은 취급) — 해결은 그 의존성을 그 `python3` 에 설치하거나 가상환경을 활성화한 셸에서 Claude Code 를 띄우는 것이다.
  감지를 넣지 않은 이유: 지금 게이트를 지나는 Python 레포의 테스트는 표준 라이브러리만 쓴다(관찰). 감지 규칙(`.venv/bin/python`·`uv.lock`·
  `poetry.lock` 중 무엇을 어떤 순서로 믿을지)은 그런 레포가 생겼을 때 그 레포의 구성을 보고 정한다. 그때 확정 명령 문자열이 바뀌므로
  `receipt.sh` 의 `suite-not-run` 대조는 새 문자열을 그대로 따른다.
- **어디**: `classify.sh`(Python 테스트 블록), `preflight.js`(test-runner 프롬프트의 tsc 만 문장), `agents/test-runner.md`(0.8), `SKILL.md`(lane 표 한 줄), `docs/backlog.md`(닫힘),
  `meta-test/engine.sh`(「Python 테스트」 절 py(a)~(y)). `ENGINE_VERSION` 2.7 → **2.8**(호환되는 추가 — 새 회귀 명령·laneMeta 키,
  프로필 계약 그대로).

## 2026-11-25

### 사용자 요청 중계 메시지 뒤의 기록 프롬프트도 읽는다

- **왜**: 사용자 메시지로 시작한 턴에서 띄운 게이트 워크플로는 집계가 PASS 여도 워크플로 안 기록이
  `lanes-payload-unresolved` 로 거부됐다. 그 턴이면 런타임이 기록 에이전트 전사에 `[Workflow harness — user request]` 로 시작하는
  사용자 요청 중계 user 메시지를 프롬프트 **앞에** 쓰고, 표식과 `pf-record-lanes=` 가 든 프롬프트는 두 번째 user 메시지가 된다.
  `receipt.sh` 는 첫 user 메시지만 읽어 표식이 든 프롬프트를 찾지 못했다(거부 사유 `lanes-payload-unresolved`). 알림으로 시작한 턴의 워크플로는 중계 메시지가 없어 통과했다 —
  같은 날 같은 브랜치의 커밋 게이트(사용자 턴)는 거부, PR 게이트(알림 턴)는 `via workflow` 기록. 거부는 fail-closed 라 메인 기록 폴백이
  있었지만, 사용자 요청으로 시작한 게이트마다 메인 기록 턴이 되살아났다.
- **무엇**: 런타임 입력을 "첫 user 메시지" 에서 "에이전트가 처음 응답하기 전의 user 메시지들" 로 넓혔다. 그중 **표식이 든 메시지**에서만
  payload 를 읽는다 — 중계 메시지는 사용자가 친 글이라 표식이 없고, 거기 `pf-record-lanes=` 줄이 있어도 받지 않는다. 첫 응답(assistant 메시지,
  `tool_use`·`tool_result` 블록) 뒤의 줄은 여전히 입력이 아니고, 표식이 든 프롬프트·payload 줄이 하나일 때만 받는 규칙도 그대로다.
  중계 메시지의 머리말 문자열에 기대지 않는다 — 런타임이 머리말을 바꿔도 순서(응답 전/후)로 가른다.
  입력은 상위 `type` 이 `user` 인 행만 센다 — 런타임은 첫 응답 전에도 `api-request-blob` 행(role user)에 요청 사본을 실어 프롬프트가 한 번 더
  나온다. 첫 수정본은 이 행까지 세 같은 실제 전사를 "표식이 든 프롬프트 둘" 로 거부했다 — 합성 픽스처로는 통과했고, 거부된 실제 전사에
  같은 기록 명령을 다시 돌려 찾았다. 그 전사로 수정본을 돌리면 `via workflow` 로 기록된다.
- **회귀**: `meta-test/engine.sh` WR-k — 실제 전사의 행 순서(중계 메시지 · 프롬프트 · attachment · `api-request-blob` · 첫 응답)로 만든 픽스처에서
  기록되고, 중계 메시지에만 payload 가 있으면 `lanes-payload-unresolved`. 수정 전 `receipt.sh` 와 부가 행을 세던 첫 수정본 모두 WR-k 가 실패한다.
- **어디**: `receipt.sh`(CONTRACT `workflow-record-inputs`), `preflight.js`(주석). `ENGINE_VERSION` 은 그대로(입력 계약을 고친 결함 수정 —
  새 플래그·키 없음).

### 회귀 명령이 있어도 jest 건너뜀은 알린다

- **왜**: 2.8 에서 회귀 명령(Python 테스트·meta-test 등)이 확정되면 "실행 가능한 테스트가 없다 — `tsc --noEmit` 만" 문장을 통째로
  뺐다(「Python 테스트를 분류기가 확정한다」 프롬프트 항). 그 결과 jest 테스트가 없는 `package.json`(`tscOnly=True`)과 회귀 명령이 함께인
  레포에서는 jest 를 건너뛰라는 안내까지 사라져, lane 이 jest 를 돌려 테스트를 찾지 못한 실패를 만들 수 있었다(2.8 PR 리뷰의 비차단 지적).
- **무엇**: `tscOnly` 면 언제나 jest 건너뜀을 알린다. 변이 하네스가 아닌 회귀 명령이 있으면 "jest 로 돌릴 테스트가 없다 — jest 는 건너뛴다고
  명시해라. 아래 회귀 명령은 그대로 돌린다", 없으면 지금 문장 그대로다.
- **회귀**: `meta-test/engine.sh` py(z) — `{"name":"x"}` package.json + TS 파일 + unittest 테스트가 있는 레포의 `.py` 변경에서 새 문장과
  회귀 명령이 함께 나가고 "실행 가능한 테스트가 없다" 는 나가지 않는다. py(y) 두 단언은 그대로다.
- **어디**: `preflight.js`(test-runner 프롬프트), `meta-test/engine.sh`. `ENGINE_VERSION` 은 그대로(프롬프트 문구 — 계약·키 변화 없음).

### pytest 캐시는 실행마다 새 임시 폴더에

- **왜**: 2.8 의 pytest 확정 명령은 스냅숏에 `.pytest_cache` 를 쓰지 않으려고 `-p no:cacheprovider` 로 캐시 플러그인을 껐다. 그 플러그인이
  pytest 내장 `cache` 픽스처를 제공하므로, 그 픽스처를 쓰는 테스트는 게이트에서 `fixture 'cache' not found` ERROR 로 막혔다(2.8 PR 리뷰의
  비차단 지적). pytest 9.2.0 으로 `def test_c(cache)` 픽스처를 돌려 재현했다 — 옛 명령 `1 error`, 새 명령 `1 passed`, 두 경우 모두 테스트 폴더에
  `.pytest_cache` 가 생기지 않았다.
- **무엇**: 확정 명령을 `python3 -B -m pytest -q -o cache_dir=$(mktemp -d) <dirs>` 로 바꿨다. 캐시는 실행마다 새로 만든 스냅숏 밖 임시 폴더에
  쓴다 — 스냅숏에는 아무것도 남지 않고(같은 스냅숏에서 도는 다른 회귀 명령에 섞이지 않는다), 앞 실행의 캐시 값이 테스트에 새지 않는다.
  `-o` 는 레포 설정의 `cache_dir` 보다 우선한다. 임시 폴더는 지우지 않는다(실행마다 작은 폴더 하나 — OS 임시 폴더 정리에 맡긴다).
- **기록 단계**: marker 가 명령 문자열 자체라 `$(mktemp -d)` 도 글자 그대로 대조한다. `receipt.sh` 는 고치지 않았다 — py(f2) 가 치환이 든 명령의
  실행을 기록하고, 옛 `-p no:cacheprovider` 명령은 `suite-not-run` 으로 거부하는 것을 본다.
- **어디**: `classify.sh`(pytest 명령), `meta-test/engine.sh`(py(c)·py(l)·py(m)·py(o) 기대 문자열, py(f2)), `agents/test-runner.md`, `SKILL.md`,
  `docs/backlog.md`(닫힘 항목의 명령). `ENGINE_VERSION` 은 그대로(확정 명령 문자열만 바뀜 — 키·계약 그대로).

### 카테고리 규칙 훅을 엔진 스위트가 직접 본다

- **왜**: 엔진 카테고리(shell-tool·generic)는 규칙 훅 대부분을 두지 않는다. 그래서 훅을 거쳐야 드러나는 엔진 동작 — vault 문서 판정(`vault_docs`),
  mode=all 강제(`ALL_MODE_FORCED`), 의존성 줄 패턴(`DEP_KEY_EXTRA`), 관례 판정(`convention`), 등록 조회와 vault 위치(`vault_link`·`vault_dir_fallback`),
  vault-sync 선택(`VAULT_SYNC`), QA 메타(`qa_meta`), QA 안내(`QA_HINT`) — 은 그 훅을 가진 오버레이 카테고리 스위트에서만 검사됐다. 엔진만 돌리면
  `classify.sh` 의 훅 호출을 지워도 초록이었다(docs/backlog.md 「엔진 단독 스위트에 조직 카테고리 의존 단언이 없다」).
- **무엇**: `meta-test/engine.sh` 에 테스트 전용 오버레이를 임시 디렉터리에 만드는 절을 더했다. 카테고리는 둘이다 — `fixture-hooks`(표식 `.fixture-hooks`,
  훅 전부)와 `fixture-bare`(표식 `.fixture-bare`, match 만). 같은 변경을 두 카테고리 레포에서 분류해, 훅 값(전부 `fh-` 로 시작)이 lane 선택·laneMeta·
  vaultLink·qa 사유·files 에 그대로 실리는지와 훅이 없을 때 엔진 기본값(`no-vault-doc-change`·카테고리 비해당 사유·`NOT_APPLICABLE`)으로 남는지를 본다.
  vault 는 로컬 디렉터리 둘(등록 노트 있음·없음)이고 네트워크를 쓰지 않는다. 분류기는 `config.json` 을 뺀 엔진 사본(파일 단위 심링크)으로 돌린다 —
  설치본 `config.json` 에 `vaultDir` 가 있으면 `vault_dir_fallback` 에 닿지 않는다. `classify.sh` 동작은 바꾸지 않았다.
  `SECRET_SCAN`·`SECRET_SENSITIVE_EXTRA` 는 「결정론 시크릿 스캔」 절(SS-a·SS-d)이 이미 오버레이 픽스처로 본다. `suites` 도 shell-tool 이 갖지만,
  카테고리 회귀 명령이 코드 변경 없이 test-runner 를 고르는 경로를 함께 본다(CH-i).
- **회귀**: `meta-test/engine.sh` 「카테고리 규칙 훅 → 엔진 동작」 CH-a~CH-i 22개. 단언마다 `classify.sh` 의 해당 훅 사용을 깨뜨려(훅 결과 버림·무시,
  훅이 없을 때의 기본값 변경, VAULT_DIR·폴백 순서 뒤집기) 그 단언이 실패하는 것을 확인하고 되돌렸다.
- **어디**: `meta-test/engine.sh`(새 절), `docs/backlog.md`(닫힘으로 옮김). `ENGINE_VERSION` 은 그대로(테스트만 — 계약·키 변화 없음).

### 스냅숏 체크아웃의 HEAD 해시가 다른 것은 정상이라고 알린다

- **왜**: snapshot.sh 는 기준 커밋(또는 커밋될 인덱스)의 트리로 `commit-tree` 커밋을 새로 만들어 체크아웃하고, 체크아웃의 `HEAD^{tree}` 를 그 트리와
  대조한다. 내용은 같지만 HEAD 해시는 기준 커밋과 늘 다르다. 프롬프트가 기준 커밋 해시만 주니 lane 이 HEAD 를 비교해 기준선을 버리거나 의심했다 —
  측정(2026-11-18 「측정 입력을 6개 더했다」 `node-baseline-broken-clean`)에서 두 모델 각 1/5, 실제 게이트에서도 test-runner FAIL 중
  "체크아웃 HEAD 가 기준 커밋과 달라 기준선 미실행"·"기준선 HEAD 가 프롬프트의 기준과 다르다(확인 필요)" 가 나왔다(관찰 — 전 세션 워크플로
  journal 의 test-runner FAIL 사유를 훑어 찾았다).
- **무엇**: 기준선 수집 프롬프트와 test-runner 의 기준선 줄에 "HEAD 해시가 다른 것이 정상 — 내용은 기준 커밋의 트리(트리 id 앞 12자)이고
  snapshot.sh 가 대조했다 — HEAD 차이로 기준선을 버리거나 의심하지 마라" 를 넣었다. 대상 스냅숏 블록에도 HEAD 가 원본 커밋 해시와 다른 것이
  정상이라는 한 문장을 더했다.
- **회귀**: `meta-test/engine.sh` 변이 절의 스텁 프롬프트에서 baseline·test-runner 프롬프트가 그 문장을 싣는지 본다.
- **어디**: `preflight.js`(BASE_HEAD_NOTE, snapshot-block), `meta-test/engine.sh`, `docs/backlog.md`(닫힘). `ENGINE_VERSION` 은 그대로(프롬프트 문구).

### flip manifest 의 harness 를 엔진 체크아웃에서 잰다

- **왜**: `eval/flip.sh` 의 lane 측정·재측정 manifest 는 `harness`(엔진 커밋)·`harnessDirty` 를 스크립트 디렉터리 기준 REPO 에서 쟀다. 파일 단위
  링크·복사 설치에서는 그 자리가 설치 루트라 체크아웃이 아니어서, 커밋이 빈 문자열·변경이 false 로 남았다 — 어느 엔진으로 잰 측정인지 manifest 가
  말하지 못했다(docs/backlog.md 「manifest 의 `harness`·`harnessDirty` 가 …」). 격리 회귀 실행도 같은 설치 형태라 빈 값이었다.
- **무엇**: 두 구간 모두 `engine_checkout()`(PF_ENGINE_REPO, 아니면 flip.sh 실경로의 체크아웃 — 설치 루트는 제외)에서 잰다. 그 경로가 git 작업 트리의
  최상위가 아니면 둘 다 null 이다. 재측정 구간에도 같은 함수를 두고 FLIP_FILE 을 넘긴다. 쓰지 않게 된 REPO 정의는 지웠다. 함께
  `PF_AGENTS_DIR` 주석을 고쳤다 — 이 변수는 **해시할 자리만** 바꾸고 워크플로가 읽는 정의는 바꾸지 않으므로 세션이 실제로 읽는 agents 디렉터리를
  줘야 한다(docs/backlog.md 「`PF_AGENTS_DIR` 설명이 …」).
- **회귀**: `meta-test/engine.sh` — flip prepare·remeasure-prepare 의 manifest `harness` 가 flip.sh 실경로 체크아웃의 HEAD 와 같다.
- **어디**: `eval/flip.sh`, `meta-test/engine.sh`, `docs/backlog.md`(두 항목 닫힘). `ENGINE_VERSION` 은 그대로(측정 도구 — 게이트 계약 무관).

### 수정 커밋이 없으면 영향도는 측정 불가

- **왜**: `profile-measure.sh` 의 영향도 축은 제목이 `FIX_RE`(conventional `fix`·`hotfix`·`revert`·`Revert "`)에 맞는 커밋만 수정 커밋으로 센다.
  conventional 제목을 쓰지 않는 레포에서는 수정 커밋이 하나도 잡히지 않아 영향도가 0% 로 나왔고, 표에서 "미선택 뒤 결함 없음" 으로 읽혔다
  (docs/backlog.md 「프로필 영향도가 커밋 제목 형식에 기댄다」). 같은 날 실측(같은 항목)에서 "같은 파일 재수정" 을 수정 커밋 대용으로 쓰는
  후보는 커밋 대부분이 해당해 기각했다.
- **무엇**: 재생한 커밋 중 수정 커밋 제목이 0개면 후보마다 `impact.measurable=false`·비율 null 로 두고 `means` 에 "0 은 수정 없음이 아니다" 를 적는다.
  출력 최상위에 `fixCommits`(그 개수)를 싣고, 조정 근거(evidence)에도 측정 불가를 적는다. 표의 영향도 칸은 `측정 불가(수정 커밋 0)` 이고 표 아래에
  안내 줄이 붙는다. 수정 커밋이 하나라도 있으면 지금과 같다. 생성기 스킬 문서의 축 설명에 한 줄을 더했다.
- **회귀**: `meta-test/profile-measure.sh` PM6b — 자연어 제목 이력에서 측정 불가 표시, 수정 커밋이 있는 이력은 그대로.
- **어디**: `profile-measure.sh`(measure·table), `skills/harness-profile/SKILL.md`, `meta-test/profile-measure.sh`, `docs/backlog.md`(닫힘).
  `ENGINE_VERSION` 은 그대로(실측 출력에 키를 더했을 뿐 — 프로필 계약 무관).

### 우회는 커밋·PR 생성 명령 앞의 할당 자리에서만 인정한다

- **왜**: 훅은 명령 문자열 **어디에서든** 우회 변수의 할당 글자(`<변수>=<사유>`)를 찾아, 4자 이상이면 게이트 없이 통과시켰다. 커밋 메시지·히어독 본문·
  주석이 그 글자를 설명만 해도, 또는 같은 명령줄의 다른 명령 앞에 붙어 있어도 그 커밋이 우회됐다. 오버레이 백로그에 "우회 탐지가 커밋 메시지
  본문에도 걸린다 — 과탐(fail-closed)이라 급하지 않다" 로 남아 있었는데, 2026-11-25 트리아지에서 실제로는 **통과 쪽으로 열린다**는 것을 임시
  로그로 재현했다(메시지 안 글자 → `outcome: bypassed`). 우회 자체는 사유를 붙여 쓰는 탈출구라 권한이 넓어지는 것은 아니지만, 의도하지 않은
  커밋이 조용히 게이트를 건너뛴다.
- **무엇**: 우회 할당을 **명령 전체의 맨 앞**에서만 본다. 앞머리로는 `cd <경로> &&` 하나와 `env` 접두, 다른 환경변수 할당만 허용하고, 할당 바로 뒤가
  게이트가 지키는 호출 자체(`git [-C 경로] commit`·`gh pr create`)여야 한다. 사유 검사(4자 이상, 형식적 값 거부)는 그대로다. 그 밖의 자리의 글자는
  우회도 사유 없는 우회 거부도 아니고 평소 판정(영수증 검증)으로 간다. 첫 판은 따옴표·히어독 본문·주석 밖의 "명령 시작 자리" 를 문자 단위로 찾는
  스캐너였는데, 커밋 게이트 리뷰가 큰따옴표 안 명령 치환(`"$(cat <<'EOF' … )"`, 이 하네스의 표준 커밋 메시지 형태)의 본문에 짝 없는 `"` 하나만
  있어도 따옴표 상태가 뒤집혀 본문의 `(`·줄바꿈 뒤가 명령 시작으로 읽히고 우회가 되는 것을 재현했다. 셸 문법 흉내는 또 다른 갈래를 남기므로 맨 앞
  고정으로 바꿨다 — 뒤의 메시지·본문은 판정에 들어오지 않는다. 같은 리뷰가 짚은 "다른 git·gh 호출 앞의 할당"(`… git status; git commit`)도 함께 닫힌다.
- **회귀**: `meta-test/engine.sh` 「우회에는 사유가 필요하다」 — 메시지(큰·작은따옴표)·히어독 본문·명령 치환 안 짝 없는 따옴표·다른 명령 앞·주석·
  다른 git/gh 호출 앞의 글자는 `bypassed` 가 남지 않고, `cd … &&` 뒤·`env` 뒤 할당은 여전히 `bypassed`. 수정 전 훅으로는 앞의 여덟이 모두 `bypassed` 로 통과했다.
- **어디**: `hooks/preflight-gate.sh`(우회 판정), `meta-test/engine.sh`. `ENGINE_VERSION` 은 그대로(문서화된 우회 형태는 그대로 통한다).

## 2026-11-26

### 한 호출 안의 여러 커밋·`GIT_` 환경변수·중첩 셸 안 커밋을 거부한다

- **왜**: 훅의 대상 레포 해석 재료(`C_DIR`·`CD_DIR`)는 한 커밋 호출에서만 나온다. 세 형태가 그 해석을 빠져나갔다
  (docs/backlog.md 「한 명령 안의 커밋 호출은 첫 번째 하나만 판정된다」·「환경변수·중첩 셸로 대상 레포를 바꾸는 커밋은 거부되지 않는다」).
  ① 같은 호출의 둘째 커밋(`git -C /a commit && git -C /b commit`, 따옴표 친 `"git"`, `cd` 로 갈아탄 둘째 커밋)은 첫 호출의 영수증으로 판정됐다.
  ② `GIT_DIR`·`GIT_WORK_TREE`·`GIT_INDEX_FILE`·`GIT_CONFIG_*` 할당은 `-C` 만 있는 정상 커밋으로 읽혀 `-C` 레포의 영수증으로 통과하고 커밋은 다른 곳에 들어갔다.
  ③ `bash -c '…commit…'`·`eval "…commit…"` 은 따옴표 안이라 커밋으로 보지 않아 판정 자체가 없었다.
  2026-09-14 에 전역 옵션을 받는 쪽으로 넓히다 7라운드를 돌고 되돌린 경위가 있어, 2026-11-12 `commit-global-option` 과 같이 **넓히지 않고 거부**한다.
- **실측(2026-11-01~26, 한 개발 머신의 세션 전사)**: 커밋이 든 Bash 호출 869건 중 커밋 호출 2개 이상 26건 — 그 26건을 직전 훅으로 재생하면 모두
  다른 사유로 이미 거부됐다(새 거부가 정상 사용을 막지 않는다). 커밋 앞 `GIT_` 접두 할당 4건은 전부 작성자·날짜 변수, 중첩 셸 안 커밋 0건.
- **무엇**: `commit_verdict` 가 명령 전체(토큰 판정 줄과 토큰화 실패 줄의 GITPOS 폴백 합산)를 한 번 훑어 세 사유를 낸다.
  - `commit-multiple` — 커밋 호출이 2개 이상. 호출마다 레포를 따로 풀어 영수증을 여럿 검증하는 쪽은 `cd` 해석을 호출마다 다시 하게 되어 같은 함정을 부른다.
    안내: 커밋마다 별도 호출, 픽스처 레포를 여러 번 커밋하는 스크립트는 파일로.
  - `commit-git-env` — 커밋 호출보다 앞(이전 줄 포함)에 `GIT_` 로 시작하는 할당 토큰이 있다(맨 앞·`env` 뒤·`export` 뒤 모두 — 토큰 자리를 가리지 않는다).
    **화이트리스트**로 `GIT_AUTHOR_{NAME,EMAIL,DATE}`·`GIT_COMMITTER_{NAME,EMAIL,DATE}` 여섯만 받는다. 이 여섯은 커밋 객체의 메타데이터만 바꾸고 대상 레포·
    인덱스·설정을 바꾸지 않으며, 실사용 4건이 전부 이것이다. `GIT_` 변수는 git 버전마다 늘어나므로(`GIT_CONFIG_PARAMETERS`·`GIT_CONFIG_GLOBAL` 등)
    위험한 쪽을 열거하면 새 변수가 빠져나간다.
  - `commit-nested-shell` — 셸 단어 `sh|bash|zsh|dash|ksh|fish|csh|tcsh`(경로 붙은 것 포함)나 변수 확장 하나뿐인 명령 단어(`$SHELL`·`"$BASH"`·
    `${X}` — 무엇이 실행될지 정적으로 모른다) 뒤 같은 단순 명령(다음 구분자까지)에 짧은 옵션 묶음에
    `c` 가 든 토큰(`-c`·`-lc`·`-ec`)이 하나라도 있으면, 그 뒤 **남은 인자 전부**를 하나씩 다시 토큰화해 커밋 호출(또는 다시 중첩된 커밋)이 있다.
    `eval` 은 뒤 인자를 이은 글을 같은 방식으로 본다. 깊이 상한 3, 상한에 닿은 글은 `git … commit` 글이 있으면 중첩 커밋으로 본다.
    옵션을 하나씩 해석하지 않는다 — 첫 판은 옵션 뒤 첫 인자 하나만 골라 `bash -c -- '…'`(`--` 를 명령 문자열로 집음)과 `bash --rcfile X -c '…'`
    (값 받는 긴 옵션에서 멈춤)을 놓쳤다(커밋 게이트 리뷰가 재현). 고르는 쪽은 셸·옵션마다 명령 문자열 자리가 달라 매번 한 갈래를 놓친다.
    토큰화가 안 되는 줄(여러 줄 인자)은 c 옵션 뒤 인자 글을 단순 명령 끝까지 모은다 — 따옴표 인자는 짝 따옴표까지(줄을 넘어도), 맨 인자는 공백까지,
    따옴표 밖 `;&|()`·줄바꿈에서 멈춘다. 그 글에 `git … commit` 이 있으면 중첩 커밋이다. 그 전 판은 명령 끝까지 봐서 따옴표 히어독 본문 안
    `eval "$(…)"` 뒤의 진짜 커밋 하나를 중첩으로 오인했다(재생 1건).
  - 겹치면 형태(`commit-global-option`·`commit-unparsed`) → 여러 커밋 → 중첩 셸 → `GIT_` 환경변수 순으로 하나를 낸다. 셋 다 경로 해석과 우회 판정보다 앞이다.
  - **히어독 본문을 따로 빼지 않는다.** 모든 줄을 명령 줄로 센다 — 커밋 호출 개수·중첩 셸·전역 옵션·해석 불가·`GIT_` 환경변수 판정 모두.
    대가는 메시지 글 과탐이다: 커밋 메시지(여러 줄 `-m`, `-m "$(cat <<'X'`, `-F - <<'X'`) 본문에 `git commit`·`bash -c 'git commit'`·
    `eval git commit` 글이 있으면 `commit-multiple`·`commit-nested-shell` 로 막힌다. 우회는 메시지를 파일로 써서 `-F <파일>` 로 넘기는 것이고,
    두 거부 문구가 그렇게 안내한다.
    경위: 따옴표 구분자 히어독 본문을 개수(와 중첩 판정)에서 빼는 규칙을 다섯 판 거쳤고 다섯 번 다 뚫렸다 — 셸 따옴표·실행 문맥을 줄 글 정규식으로
    흉내 내는 한 그 흉내를 속이는 형태가 나왔다. ① 본문 전체를 판정에서 건너뜀 → 따옴표 없는 본문의 `$(git --git-dir=… commit)`·가짜 히어독 뒤
    `--git-dir` 커밋이 `commit-global-option` 없이 통과. ② 개수만 빼고 같은 줄 셸 단어(`(?=\s|$)`)면 셈 → `| bash; true`·`(… | bash)`·`> >(bash)`·
    줄잇기의 `| bash` 를 놓침. ③ 실행 형태 금지 목록 → `bash<<'X'`·`cat <<'X' >f; f` 를 놓침. ④ 메시지 전달 두 꼴만 받는 화이트리스트 →
    `-m "$(cat <<'X' >f; chmod +x f; f; …` 처럼 토큰 뒤에서 실행하는 형태를 놓침. ⑤ 토큰 뒤 공백 조건까지 넣은 판 → 작은따옴표 안
    `'$(cat <<'X'`·`'x -F - <<'X'` 가짜 히어독 뒤 둘째 커밋이 개수에서 빠짐(PR 게이트 리뷰). 셋은 커밋 게이트 리뷰, 둘은 PR 게이트 리뷰가 재현했다.
    사용자 결정으로 제외 장치(`uncounted_lines`·`message_opener` 등)를 통째로 지웠다.
  - 판정기(python)가 예외로 죽으면 훅은 exit 0 으로 침묵한다. 그래서 판정 중 예외는 명령에 `git … commit` 글이 있으면 `commit-unparsed` 로 거부한다.
    첫 판은 `git --git-dir=X commit` 에서 IndexError 로 죽어 세 형태가 통과했고, 기존 「전역 옵션」 단언 3개가 잡았다.
- **줄잇기**: 판정을 두 번 낸다 — 원문 그대로, 그리고 홀수 개 백슬래시+줄바꿈을 합친 글 — 그리고 엄격한 쪽을 쓴다(형태 거부는 어느 쪽이든,
  커밋 수는 큰 값, 중첩·`GIT_` 환경변수는 OR, 첫 호출의 `-C` 값은 원문 것). 합친 판정을 원문 판정에 더하기만 하는 것은 셸의 주석·따옴표 안
  줄잇기 규칙을 흉내 내지 않기 위해서다. 원문만 보면 `bash -c \⏎'…'`·`bash \⏎-c '…'`·`eval \⏎'…'` 의 인자가 다음 줄로 넘어가 중첩 셸·여러 커밋
  판정을 빠져나갔고(PR 게이트 리뷰), 합친 글만 보면 짝수 개 백슬래시(`echo a\\⏎`)나 주석 안 `\⏎`(`… # note \⏎`) 가 다음 줄 커밋을 앞 단어·주석에
  붙여 삼켰다(커밋 게이트 리뷰 두 번). 중첩 셸 인자 글도 같은 두 판정을 거친다. 경로 해석용 STRICT 정규식(명령 전체)은 그대로다.
- **토큰화 실패 줄**: shlex 가 못 읽는 줄(여러 줄 `-m "…"` 같은 여러 줄 따옴표)은 셸 문법을 정규식으로 흉내 내지 않고, 위험 글이 보이면 거부한다.
  명령 전체에 커밋 글(`git`·`commit` 앞뒤 따옴표 허용)이 있으면, 실패 줄부터 끝까지의 글에서 — 단어 경계·따옴표와 무관하게 — 허용 밖
  `GIT_*=`(따옴표 허용) → `commit-git-env`, 셸 단어·변수 확장 단어 뒤 c 옵션 뒤의 커밋 글 또는 `eval` 뒤의 커밋 글 → `commit-nested-shell`,
  명령 전체의 커밋 글 둘 이상 → `commit-multiple`. 커밋 글(`git … commit`)과 셸 단어~`-c` 는 **한 줄 안에서만** 찾는다 — 셸 `-c` 뒤의 커밋 글은
  다음 줄이어도 된다(여러 줄 따옴표 인자). 첫 판은 줄을 넘어 맞아서, 여러 줄 메시지에 `git`·`commit` 단어가 다른 줄에 있기만 해도 정상 단일
  커밋을 `commit-multiple` 로 막았다(커밋 게이트 리뷰가 재현). 그 줄의 GITPOS·ENV_RX·NEST_RX 폴백은 단어 경계 뒤보기라 `env "GIT_DIR=…"`·`export 'GIT_DIR'=…`·
  `"bash" -c "…"`·`'sh' -c`·`"git" -C … commit` 을 못 읽어 세 거부를 모두 피했다(PR 게이트 리뷰가 재현). 폴백 판정은 남겨 두고 이 검사를 더한다.
  이 검사는 **커밋 명령에만** 건다 — 원문·줄잇기 합친 판정 중 하나라도 토큰·GITPOS 로 센 커밋 호출이나 형태 거부가 있거나, 경로 해석용
  STRICT 정규식(명령 전체)이 맞을 때. 조건 없이 걸었던 판은 재생에서 커밋 호출이 없는 편집·테스트 스크립트(히어독 본문에 meta-test 용 커밋 글
  둘 이상) 33건을 새로 막았다(사용자 결정으로 조건을 둠). 그래서 앞 커밋 없는 단독 `"bash" -c "…여러 줄…"` 은 옛 훅처럼 판정하지 않는다.
  대가: 커밋 명령의 여러 줄 메시지·히어독 본문에 그런 글이 있으면 거부된다(메시지 글 과탐과 같은 부류, 우회는 `-F <파일>`). 따옴표 히어독
  본문의 `eval "…"` 뒤 진짜 단일 커밋도 `commit-nested-shell` 로 거부된다(받아들인 과탐, 회귀 단언에 둔다).
- **한계**: 중첩 셸은 셸 단어 여덟(`sh|bash|zsh|dash|ksh|fish|csh|tcsh`)·변수 확장 명령 단어의 c 옵션 인자와 `eval` 만 본다. 문자열을 명령으로
  실행하는 그 밖의 것 — `su -c`·`script -c`·`xargs`·`python3 -c 'os.system(…)'`·`ssh host '…'`·`bash <<<` — 은 보지 않는다.
  c 옵션이 있는 셸 호출은 그 뒤 인자 전부를 보므로 `bash -c 'echo $0' 'git commit'` 처럼 명령 문자열이 아닌 인자의 커밋 글도 중첩으로 거부한다(과탐, 거부 쪽).
  `echo "git commit"` 처럼 셸·eval 이 아닌 명령의 인자 글은 지금처럼 판정하지 않는다. 메시지 본문의 커밋 글은 거부된다(위, 과탐 — 우회는
  `-F <파일>`). 남은 갈래는 docs/backlog.md 「커밋 판정의 남은 갈래 — …」.
- **재생(2026-11-01~27 전사, 커밋 글이 든 Bash 호출 4263건, 직전 훅 대비)**: allow→deny 0, deny→allow 0. 사유만 바뀐 것 29건(모두 deny 그대로) —
  해석 불가 경로·해석 불가 형태·영수증 미통과로 막히던 여러 커밋·중첩 셸 명령이 `commit-multiple`·`commit-nested-shell` 로 막힌다.
  토큰화 실패 줄 검사를 조건 없이 걸었던 판은 같은 재생에서 allow→deny 33(커밋 호출 없는 편집·테스트 스크립트)이었다.
- **회귀**: `meta-test/engine.sh` 「deny 하는 자리는 전부 기록된다」 79개(가드 1 포함). deny 63형태는 사유 로그까지 본다 — 여러 커밋 5(백로그 4형태·두 줄 두 커밋),
  `GIT_` 4(`GIT_DIR`·`env GIT_WORK_TREE`·`export GIT_INDEX_FILE`·`GIT_CONFIG_*`), 중첩 셸 11(`bash -c`·`sh -lc`·`/bin/zsh -c`·`eval`·이중 `bash -c`·
  `bash -c --`·`bash --rcfile X -c`·`fish -c`·`tcsh -c`·여러 줄 인자 2), 줄잇기·변수 셸 단어 10(`bash -c \⏎`·`bash \⏎-c`·`eval \⏎` — 원문 줄이 토큰화에
  실패해 `commit-multiple`, 대조 `&& \⏎git`·짝수 백슬래시·주석 안 `\⏎`·작은따옴표 안 `\⏎` → `commit-multiple`, `$SHELL -c`·`"$BASH" -c`·`${SHELL} -c` 여러 줄 →
  `commit-nested-shell`), 히어독 22(셸이 실행하거나 파일로 써서 실행하는 본문의 둘째 커밋·`bash -c` 커밋, 따옴표 없는 본문의 전역 옵션·`GIT_DIR=`),
  메시지 본문 5(`-F - <<'X'`·`-m "$(cat <<'X'` 본문의 `git commit`·`bash -c 'git commit'`·`eval git commit` 글 → `commit-multiple`·`commit-nested-shell`),
  토큰화 실패 줄 6(`env "GIT_DIR=…"`·`export 'GIT_DIR'=…` → `commit-git-env`, `"bash" -c "…"`·`'sh' -c '…'` 와 앞 커밋·`"git" -C … commit` →
  `commit-multiple`, 히어독 본문 `eval "…"` 뒤 진짜 단일 커밋 → `commit-nested-shell`(받아들인 과탐)).
  영수증 검증(`게이트 실행 기록 없음`)까지 가는 8개 — 작성자·날짜 변수 2, 한 줄 메시지 안 글, `-F <파일>`, 가짜 따옴표 히어독 뒤의 유일한 커밋,
  위험 글 없는 여러 줄 메시지 단일 커밋 3(`git`·`commit` 단어가 다른 줄에 있는 메시지 2 포함). 판정 없음 6(`echo "git commit; git commit"`·`bash -c 'git status'`·`bash --rcfile X -c -- 'git status'`·
  `$SHELL -c 'git status'`·앞 커밋 없는 단독 `"bash" -c "…여러 줄…"`·커밋 호출 없이 본문에 커밋 글 둘과 짝 없는 따옴표가 있는 편집 스크립트), 사유 있는 우회 1. 직전 훅으로는 deny 중 61개가 실패했다(나머지 2개는 직전 훅도 막던 `commit-global-option` 형태).
  변이 — 세 검사를 하나씩 끔, `GIT_` 화이트리스트 끔, 셸 `-c` 인자를 c 옵션 바로 뒤 하나만 봄, 셸 목록에서 fish·csh·tcsh 뺌, 토큰 경로의 변수 셸
  단어 처리를 끔, 원문 판정을 끔(합친 글만), 토큰화 실패 줄 검사를 통째로·갈래별로(개수·`GIT_`·중첩) 끔, 커밋 명령 조건을 뺌(판정 없음 대조 둘이 실패), 커밋 글을 줄을 넘어 찾게 되돌림(여러 줄 메시지 통과 단언 둘이 실패) — 에서 각각 해당 단언이 실패했다.
  토큰화 실패 줄 검사가 더 넓게 덮어서, 폴백 NEST_RX 의 변수 단어·폴백 인자 글 범위·줄잇기 합친 판정을 끄는 변이는 이제 어느 단언도 깨뜨리지 않는다.
  가드: 훅의 판정 python 블록(bash `"$( … )"` 안)에 `$(` 글이 없다 — 있으면 macOS bash 3.2 가 짝 괄호로 읽어 훅 전체가 깨진다(이 작업 중 두 번
  그렇게 깨졌다). 블록 주석에 `$(y)` 를 넣은 변이에서 실패한다.
- **어디**: `hooks/preflight-gate.sh`(`commit_calls`·`scan`·`commit_verdict`, 거부 분기 셋), `meta-test/engine.sh`, `docs/backlog.md`(두 항목 닫힘).
  `ENGINE_VERSION` 은 그대로(훅의 거부 갈래 — 영수증·프로필 계약 무관).

## 2026-11-30

### lane 입력 다이제스트 — 로그에만 싣는다

- **왜**: lane 캐시(같은 입력이면 lane 을 다시 돌리지 않음)를 넣을지 정하기 전에 적중률을 재야 한다. 재라운드와 PR 게이트가
  커밋 게이트에서 PASS 한 lane 을 같은 입력으로 다시 도는지는 지금 로그로 셀 수 없다(lane 별 입력이 남지 않는다).
- **무엇**: `classify.sh` 의 round 이벤트에 `laneInputs`(CONTRACT `lane-inputs-log-only`) — 선택된 lane 마다 `basis` 와 해시 두 변형
  `t`(대상만)·`d`(기준+대상). 모든 해시에 `ENGINE_VERSION` 내용과 lane 정의 파일(`${CLAUDE_CONFIG_DIR:-~/.claude}/agents/<lane>.md` 실경로) 내용을
  섞는다 — 정의가 바뀌면 다른 입력이다. blob 은 `git ls-files -s`·`git ls-tree -r` 한 번씩으로 읽는다. 집계는 `lane-cache-measure.py`.
- **basis 분류 근거**:
  - `files`(기본 — code-reviewer·secret-scanner·vault-linter·카테고리·프로필이 더한 lane): 그 lane 이 받는 파일 목록의 내용이 입력이다.
  - `tree`(test-runner): 테스트는 바뀐 파일만이 아니라 트리 전체에 의존한다 — 스냅숏 트리 sha.
  - `round`(pr-quality·requirements-tracer): 본문·커밋 메시지·브랜치 전체(+ 계획 파일)에 의존한다 — 기존 `roundDigest`.
  - `uncacheable`(qa-runner·qa-reviewer·vault-sync·crossrepo-impact): 배포 상태·원격·다른 레포에 의존해 레포 내용으로 입력을 정할 수 없다 — null.
- **왜 artifact 가 아니라 로그인가**: 분류 artifact 의 sha256 은 워크플로 인자(`classificationSha256`)와 기록 단계 대조에 쓰인다. 거기 넣으면
  측정용 필드가 워크플로·영수증 계약으로 번진다. 측정에는 로그로 충분하고, 로그는 판정에 개입하지 않는다(`_pf_log` 원칙). 계산 실패는 그 lane 의
  `error` 와 stderr 로 남고 분류는 그대로 간다.
- **집계의 PASS 결합**: record 이벤트의 `classificationId` 는 branch+contentDigest 라 PR 모드에서 본문만 고친 라운드들이 같은 값을 가져 라운드를
  가리키지 못한다. 그래서 같은 repo+branch+kind 의 record 직전 마지막 round 를 그 record 의 라운드로 보고, `classificationId` 는 대조에만 쓴다(불일치는 결합하지 않고 센다).
  round 의 kind 는 분류 모드라 `all` 일 수 있는데 그 분류로 한 commit 기록은 kind=commit 으로 남으므로, "같은 kind" 는 record kind 를 받는 분류 모드 집합(`lib.sh` `pf_ok_modes` 출력을 집계가 source 해 얻는다 — commit 은 all·commit, pr 은 pr)으로 읽고 그중 줄 순서로 마지막 라운드에 붙인다. hitPass 출처 판정에서 all 은 commit 쪽이다(2026-12-01).
- **회귀**: `meta-test/engine.sh` 「lane 입력 다이제스트 (laneInputs)」 — 결정성 · lane 밖 파일만 바뀌면 files lane 의 t 유지(secret-scanner 는 바뀜) ·
  lane 파일 변경 · 정의 변경 · artifact·stdout 미포함 · 계산 실패 · 집계 픽스처 로그.
- **어디**: `classify.sh`, `lane-cache-measure.py`, `SKILL.md`(관측 로그), `docs/backlog.md`(측정 항목). `ENGINE_VERSION` 은 그대로(관측 로그 필드와 측정 도구 —
  영수증·프로필 계약 무관). README 하네스 뷰는 입력(agents·훅 등록)이 그대로라 바뀌지 않는다.

### 기록 미실행은 NOT_RUN — 실행 표식

- **왜**: 워크플로 안 기록 에이전트(haiku)가 `receipt.sh record` 를 돌리지 않고 구조화 출력의 종료코드를 지어 보고하는 일이 있었다
  (`{exitCode:-1, stdout:'NOT RUN. …'}`·`{exitCode:1, stdout:'Not run. …'}`). `autoRecordStatus` 는 보고된 종료코드를 믿어서 이 결과가
  `REFUSED — receipt.sh record 종료코드 -1/1` 로 나왔고, receipt.sh 의 진짜 거부와 구별되지 않았다. 폴백(메인 기록)은 그대로 돌았지만
  거부 사유를 찾으러 receipt.sh 쪽을 보게 만들었다.
- **실측(2026-11-24~30, 한 개발 머신의 워크플로 전사)**: 기록 에이전트 실행 212건 중 미실행 3건 — 3건 모두 haiku, 보고 종료코드 -1 두 건·1 한 건,
  셋 다 "lane 결과가 실제 실행에서 왔는지 확인할 수 없다" 를 이유로 들었다.
- **무엇**:
  - `receipt.sh` 가 `--transcripts-marker` 를 받은 record 면 다른 검사보다 먼저 `pf-record-ran=<표식>` 한 줄을 stdout 에 찍는다(CONTRACT `record-ran-stamp`).
  - `autoRecordStatus(r, marker)` 는 stdout·stderr 에 그 줄(이 워크플로의 표식)이 없으면 보고 종료코드와 상관없이 `NOT_RUN` 을 낸다.
    표식 줄은 `output` 에서 뺀다. 표식이 있을 때의 RECORDED·REFUSED·ERROR 판정은 그대로다. `NOT_RUN` 도 RECORDED 가 아니라 next 가 메인 기록으로 되돌린다.
  - 기록 에이전트 프롬프트에 이 명령이 PASS 뒤 고정된 기록 단계이고, lane 결과의 출처는 receipt.sh 가 전사 표식·실행 사실·순서·sha256 으로 직접 검증하니
    검증할 수 없다는 이유로 건너뛰지 말라고, 돌리지 않았으면 종료코드를 지어내지 말고 그렇다고 적으라고 더했다.
- **하지 않은 것**: 기록 에이전트 모델은 바꾸지 않았다(프롬프트 보강 뒤 미실행 비율을 다시 잰다). 표식 줄은 에이전트가 지어낼 수 있다 — 그래도
  영수증은 receipt.sh 의 검사를 통과해야만 생기므로 게이트는 열리지 않는다. 표식은 판정 표시(REFUSED 와 NOT_RUN 의 구별)용이다.
- **회귀**: `meta-test/engine.sh` WR-l(지어낸 -1·1 보고, 표식 없는 `recorded:`, 다른 표식 → NOT_RUN · 표식+`recorded:`+0 → RECORDED · 표식+거부+1 → REFUSED · null → ERROR)과
  WR-f(명령을 돌리지 않는 스텁 → `recorded.status` NOT_RUN · next 가 메인 기록 안내).
- **어디**: `receipt.sh`, `preflight.js`(`autoRecordStatus`·기록 프롬프트·주석), `SKILL.md` § 4. `ENGINE_VERSION` 은 그대로(영수증·프로필 계약 무관).

### PR 본문·제목의 lane 이름은 검사기가 막는다 — `body/gate-terms`

- **왜**: 개인 게이트 노출 금지(`agents/pr-quality.md`)가 lane 의 판단(어휘 `gate-exposure`)에만 있어 같은 부류의 본문이 실행마다 통과·차단으로 갈렸다.
- **실측(2026-11-30, 한 작성자의 PR 본문)**: lane 을 정의하는 레포 2곳 171건 중 31건에 lane 이름 — 전부 게이트 자신을 고치는 PR.
  서비스 레포 897건 중 lane 이름 2건 — 둘 다 위반. vault 434건 중 9건 — 모두 위반이고 모두 초기(9월) PR. 서비스 레포에서 `영수증`·`preflight`·`lane`·`게이트 통과` 가
  걸린 것은 전부 정상 용어(결제·투표 영수증, CORS preflight, CLI 의 `--lane`, 업무 관문)였다.
  vault PR 636건(전 작성자·전 상태) 중 26건이 `vault-sync` 를 썼고 그중 24건은 다른 작성자가 vault 동기화 도구 이름(`chore(vault-sync): …`·`managed: vault-sync`)으로 쓴 것이다.
  위 vault 위반 9건 중 `vault-sync` 만 든 것은 없다.
- **무엇**:
  - `pr-format-check.sh` 에 rule `body/gate-terms`. 넘긴 본문과 제목에서 lane 이름을 `(?<![A-Za-z0-9_-])이름(?![A-Za-z0-9_-])` 로 찾고, 이름·위치(제목 / 본문 N행)·주변 글을 보인다.
  - lane 목록은 `preflight.js` 의 `const MAPPING = {` 키에서 뜬다(출력 `laneNames`). 못 뜨면 검사를 건너뛴 것을 통과로 보이지 않게 blocking 지적 하나를 낸다.
  - 대상 레포가 lane 을 하나라도 정의하면(`agents/<lane>.md` 가 하나 이상) 게이트 레포로 보고 모든 lane 이름을 blocking=false 로 낸다 — lane 이름이 변경 대상이다.
    lane 별로 보지 않는다: 엔진 위 오버레이는 일부 lane 만 덮고(10개 중 8개 정의한 예가 있다) 나머지를 물려받아 자기 agents/ 에 없는 lane 이름도 정당하게 쓴다.
    구조로 판정한다(`is_wiki` 와 같은 방식).
  - vault 모양 레포(`VAULT_RULES.md`)에서는 `vault-sync` 만 blocking=false 다 — 동기화 도구의 이름이기도 하다. 다른 lane 이름은 vault 에서도 막는다.
    위 실측상 이 예외로 놓치는 위반은 없다.
  - 에이전트 정의와 어휘 `gate-exposure` 설명은 lane 이름 밖의 표현만 맡는다고 고쳤다.
- **검증**: 머지 PR 본문 1304건(게이트 레포 171 · 그 밖 1133, vault 는 머지 300건 상한)을 검사기로 다시 돌리면(게이트 레포는 lane 파일 8개만 둔 디렉터리,
  vault 는 `VAULT_RULES.md` 를 둔 디렉터리로 흉내) 그 밖의 레포 blocking 2 · 게이트 레포 advisory 31 · 나머지 지적 없음.
- **하지 않은 것**: `게이트 통과`·`게이트 라운드`·`blocking N건`·`waived`·`영수증` 은 결정론으로 막지 않는다(위 실측상 오탐). `QA lane waived` 처럼 lane 이름 없이
  게이트를 드러내는 문장은 검사기가 잡지 않고 에이전트 판단에 남는다. vault 문서의 같은 규칙(`agents/vault-linter.md`·`vault-sync.md`)은 이 검사기가 보지 않는다.
- **회귀**: `meta-test/engine.sh` 「PR 본문·제목의 lane 이름 (body/gate-terms)」 — 차단·lane 정의 레포 advisory·일부 lane 만 정의한 레포의 다른 lane 이름 advisory·vault 의 `vault-sync` advisory·vault 의 다른 lane 이름 차단·보통 용어 무지적·제목·MAPPING 키 대조(10개)·`--rules`·MAPPING 못 읽음.
- **어디**: `pr-format-check.sh`, `preflight.js`(어휘 설명), `agents/pr-quality.md`. `ENGINE_VERSION` 은 그대로(영수증·프로필 계약 무관).

### 분류기는 레포 루트에서 git 을 부른다 — 하위 디렉터리 호출의 스냅숏 어긋남

- **왜**: `classify.sh` 의 git 헬퍼는 받은 디렉터리로 `git -C` 를 한다. 그 디렉터리가 레포 하위 디렉터리면 `ls-files`·`ls-tree -r` 는
  하위 트리만 상대경로로 내고 `diff … -- <경로>` 의 pathspec 도 cwd 기준이 된다. 변경 목록(`diff --name-only`)은 루트 기준이라 스냅숏
  목록(SNAP)과 어긋났다. 스크래치 레포(루트 `package.json` test 스크립트 + `src/x.ts` 로직 변경 + 루트 미추적 파일)를 `sub/` 에서
  분류하면 루트 호출과 비교해 `untrackedCount` 1→0, test-runner `tscOnly` false→true, 기준선 커밋 있음→null 이었다(commit·pr 둘 다).
  `category.sh`(같은 코드)는 이 엔진 레포를 `skills/` 에서 조회하면 shell-tool 이 아니라 generic 으로 답했다.
- **집합(스크래치 레포에서 루트 vs `sub` 실행으로 확인)**:
  - cwd 기준: `ls-files`(`-z`·`--others`·`-s`), `ls-tree -r`, `diff … -- <경로>` 의 pathspec, `<rev>:./<경로>`(이 파일은 쓰지 않는다).
  - 루트 기준: `diff --name-only`(`--cached`·범위), `diff-index`·`diff-tree` 출력, `cat-file` 의 `:<경로>`·`<rev>:<경로>`(`./` 없이).
  - 무관: `rev-parse`(`--show-toplevel`·`HEAD^{tree}`), `write-tree`, `merge-base`, `log`(경로 없음), `symbolic-ref`, `remote get-url`.
    `rev-parse --git-common-dir` 은 상대경로(`../.git`)를 내지만 코드가 받은 디렉터리로 결합해 같은 경로가 된다.
  - 분류기 안 자리: SNAP(`ls-files`/`ls-tree`) → `snap_has`·`snap_read`·`snap_under` 를 쓰는 판정 전부(카테고리 소속, package.json·tsconfig·
    pytest 설정·테스트 파일 탐지, 기준선), `untracked_count`, `diff -- <경로>`(의존성 줄 판정·로직 판정·QA 줄 수), `pf_index_digest` 의 HEAD 없는 분기(`ls-files -s`).
    `_lane_inputs` 는 이미 루트로 부르고 있었다.
- **무엇**: 루트를 구한 직후 `DIR = root` 로 정규화했다(안 A) — 이후의 git 호출과 `DIR` 를 받는 하위 도구(plan.sh·secret-scan.sh·claim-verify.sh·
  `pf_index_digest`·mutate.sh `--origin` 문자열)가 전부 루트에서 돈다. 자리마다 루트로 돌리는 안(B)은 고칠 곳이 여덟 자리(위 cwd 기준 호출)이고 다음에 더하는
  호출이 같은 결함을 다시 낸다. 안 A 에서 바뀌는 출력은 없다: artifact 의 `repo` 는 원래 루트(`R`)였고, artifact 위치는 bash 단계의
  `--absolute-git-dir`(cwd 무관)이며, 하위 도구는 모두 스스로 루트를 구하거나 cwd 무관한 명령만 쓴다. 하위 디렉터리 호출의 artifact 가 루트 호출과 같아질 뿐이다.
- **훅**: `category-context.sh`·`preflight-gate.sh` 는 이미 `--show-toplevel` 로 루트를 넘긴다. `receipt.sh` 는 받은 디렉터리를 그대로
  `classify.sh category` 에 넘기므로 이 수정으로 함께 닫힌다.
- **회귀**: `meta-test/engine.sh` 「classify: 레포 하위 디렉터리에서 불러도 루트와 같은 분류」 — commit·pr 에서 runNonce 를 뺀 artifact 동일
  (루트 값 `untrackedCount` 1 · `tscOnly` false · 기준선 있음) · `category.sh` 하위 디렉터리 조회가 shell-tool.
- **어디**: `classify.sh`. `ENGINE_VERSION` 은 그대로(루트 호출 결과는 그대로, 영수증·프로필 계약 무관).

## 2026-12-01

### 스냅숏은 prepare 가 만든다 — 워크플로의 생성·정리 에이전트를 없앴다

- **왜**: 워크플로 스크립트는 셸을 못 돌려서, 체크아웃이 필요한 게이트마다 haiku 에이전트에게 `snapshot.sh create`(1회)와
  `snapshot.sh remove`(1회)를 글자 그대로 실행하게 했다. 출력은 결정론이고 에이전트가 더하는 판단은 없다 — 에이전트를 띄울 때마다
  드는 시작 컨텍스트 비용만 남는다. 셸이 있는 `preflight-run.sh prepare` 는 이미 워크플로 직전에 돈다.
- **무엇**:
  - 생성: `prepare`(와 `gate-args`)가 분류의 `snapshot.checkout` 이 참이면 지금 워크플로가 만들던 role 전부(target · baseline · mutation)를
    `snapshot.sh create` 로 만들고 `args.snapshots`(`{role: {path, tree}}`)에 싣는다. 실패한 role 은 빼고 첫 사유를 `args.snapshotError` 로 넘긴다 —
    원본 경로로 대체하지 않는다(I4). 대조에 실패한 경로는 그 자리에서 지운다. 한 벌은 `preflight-run.sh snapshots` 이고 `eval/flip.sh run` 도 실행마다 이것을 쓴다
    (겹친 실행이 한 체크아웃을 나눠 쓰지 않게 — 기록을 안 하므로 실행이 끝나면 flip 이 지운다).
  - 정리: 만든 경로는 **공통** gitdir(`--git-common-dir`)의 `claude-preflight.snapshots` 에 분류의 `runNonce`·소유 워크트리(분류한 레포 경로)와 함께
    등록한다(`snapshot.sh register`). 워크트리별 gitdir 에 두면 머지 뒤 작업 워크트리를 지울 때 등록이 함께 사라지는데, 스냅숏은 공통 레포의
    연결 워크트리라 남는다 — 거둘 길이 없어진다. 지우는 자리는 둘이다.
    (a) `receipt.sh record` 성공 → `snapshot.sh reap --key=<그 분류의 runNonce>`(CONTRACT `record-reaps-own-snapshots`). 실패해도 기록은 이미 끝났다.
    (b) `prepare`(·`gate-args`) 시작 → `reap --older-than=86400`. 나이를 넘긴 것과 **소유 워크트리가 더는 없는 것**을 거둔다.
    기록되지 않은 라운드(FAIL·NEEDS_CONFIRM·중단·측정)의 스냅숏은 (b)가 거둔다 — 그 워크트리를 지웠으면 다른 워크트리의 prepare 가.
    워크트리별 gitdir 의 옛 등록 파일은 읽지 않는다 — 그 자리를 쓰던 코드는 배포되지 않았다(같은 변경 안에서 옮겼다).
  - 워크플로: 생성·정리 에이전트가 없다. `args.snapshots` 를 예전 에이전트 출력과 같은 기준으로 대조한다(경로 모양 `/pf-snap.<영숫자>$`,
    target·mutation 트리 = 분류의 `snapshot.tree`, baseline 은 다른 커밋이라 트리 대조 없음 — 예전과 같다). 더해 항목마다 실린 `runNonce` 가 분류의
    `runNonce` 와 같아야 한다 — 앞 라운드 prepare 의 스냅숏은 트리가 같아도 지워졌거나 변이 하네스가 건드렸을 수 있다. 통과한 것만 lane 에 준다.
    checkout 이 필요한데 없거나 어긋나면 test-runner 를 돌리지 않고 ERROR 로 두며, 사유(`snapshotError` 또는 대조 사유)가 lane reason·보고서에 나온다
    (CONTRACT `snapshots-from-args-verified`). 워크플로가 스스로 만드는 경로로 돌아가지 않는다(fail-closed).
- **신뢰 근거**: args 는 메인 세션이 prepare 출력을 옮겨 적는 값이라 예전 에이전트 출력보다 더 믿을 근거가 없다. 그래서 대조는 워크플로에 그대로 남겼다 —
  분류 트리는 sha256 으로 검증된 분류(`classificationSha256`)에서 오고, 받은 경로의 트리가 그것과 다르면 쓰지 않는다. 트리 대조의 실제 근거
  (체크아웃 트리 = 대상 트리)는 예전처럼 `snapshot.sh create` 안에서 한다.
- **나이 기준인 이유**: 등록 파일은 그 스냅숏을 만든 게이트가 아직 도는지 모른다 — 워크플로는 셸이 없어 생존 신호를 남기지 못한다. 같은 레포에서
  다른 세션의 게이트가 겹쳐 돌 수 있으므로 key 가 남의 것인 스냅숏은 게이트 한 번(워크플로 + QA)보다 훨씬 긴 나이가 지난 뒤에만 지운다.
  (a)도 key 로만 고르므로 겹친 게이트의 스냅숏은 고르지 않는다. 한계: 두 게이트가 같은 워크트리에서 겹쳐 분류 artifact 를 덮어쓰면, 먼저 기록하는 쪽이
  남의 artifact(남의 runNonce)로 기록해 남의 스냅숏을 지울 수 있다 — 그 게이트의 test-runner 는 경로를 잃어 실패한다(열리지 않는 쪽). 24시간이 지난 뒤
  워크플로를 resume 하면 스냅숏이 없다. 같은 args 를 그대로 재실행·resume 하는 것은 runNonce 대조로 막지 못한다(분류도 같은 값이다) —
  워크플로는 셸이 없어 경로가 남아 있는지 볼 수 없으므로 SKILL.md 가 "args 를 다시 쓰지 말고 라운드마다 prepare" 를 요구한다.
- **하지 않은 것 — 재측정(③) 스냅숏은 워크플로에 남겼다**(`remeasure-snapshot`·`remeasure-cleanup`):
  - 대상이 있을 때만(규칙 줄을 바꾸며 비율·부재를 주장한 변경) 만들고, 판정에 개입하지 않는 참고 층이라 실패해도 게이트가 열리고 닫히는 것과 무관하다.
  - 폴더 이름의 꼬리가 실행마다 갈려야 한다(`args.runId` 또는 `classification.runNonce` — 같은 args 를 겹쳐 돌리는 `eval/flip.sh remeasure` 가 그것에 기댄다).
    prepare 로 옮기면 그 이름이 args 에 고정돼 겹친 실행이 한 폴더를 나눠 쓰고, flip 의 재측정 측정 경로까지 같이 옮겨야 한다.
  - 정리는 상위 폴더 하나를 워크플로가 `finally` 에서 지운다 — 기록과 묶이지 않아 (a)의 시점에 맞지 않는다.
  옮길 때는 위 셋(꼬리 결정 위치, flip remeasure 실행마다 생성, 정리 시점)을 함께 바꾼다.
- **회귀**: `meta-test/engine.sh` SNP-p(checkout 분류에서 생성·args·공통 gitdir 등록(소유 워크트리) · checkout 아님은 만들지 않음 · 생성 실패는 빈 snapshots + 사유) · SNP-r(기록 거부면 유지 ·
  성공이면 그 분류 것만 정리) · SNP-a(나이를 넘긴 것만 정리 · 정리 뒤 잔여 없음 · 지운 워크트리의 스냅숏을 다른 워크트리의 prepare 가 거둠) · SNP-v(워크플로 대조: 통과 대조군 · 트리·경로 모양·runNonce 불일치·누락·prepare 사유 → ERROR, 사유가 보고서에)
  · SNP-w(워크플로에 스냅숏 에이전트 없음). 워크플로 스텁 다섯 개는 스냅숏 에이전트 흉내 대신 `args.snapshots` 를 넘긴다.
- **어디**: `preflight-run.sh`, `snapshot.sh`(register·reap), `receipt.sh`(record 끝), `preflight.js`, `eval/flip.sh`(run), `SKILL.md` § 2·§ 4.
  `ENGINE_VERSION` 은 그대로(영수증·프로필 계약 무관 — 워크플로 args 는 같은 설치본의 prepare 가 만든다).

### 결정론 테스트 실행 — start/wait (아직 게이트에 잇지 않았다)

- **무엇**: `run-tests.sh start <repo> <nonce> --snapshots=<파일>` 이 분류(`claude-preflight.classify.json`)와 prepare 가 만든 스냅숏으로 test-runner lane 의
  일(eslint · 관례 검사 · tsc · 테스트 러너 · 회귀 명령 · 변이 하네스)을 분리 프로세스에서 병렬로 돌리고 바로 끝난다. `run-tests.sh wait <repo> <nonce>` 는
  최대 min(PF_WAIT,100)초 막혔다가 `pf-tests-pending` 한 줄, 또는 2KB 미만 요약과 마지막 줄 `pf-tests-done nonce=… status=… exit=… sha256=<result.json>` 을 낸다.
  결과는 `<공통 gitdir>/claude-preflight.tests/<nonce>/result.json`(+ 검사별 로그). 이 변경에서는 아무 데서도 부르지 않는다 — 게이트 동작은 그대로다.
- **왜 prepare 안이 아닌가**: 엔진 레포의 meta-test 한 번이 설계 측정에서 389초(통과 1199)였다. 한 Bash 호출에 넣으면 기본 2분 timeout·10분 상한에
  걸리고(이 변경을 run-tests 로 돌린 실측: meta-test 456초 · 통과 1216 — wait 5회), 자동 백그라운드로 넘어가면 tool_result 에 결과 대신 `timedOutAfterMs`·`backgroundTaskId` 꼴만 남는다(설계 측정) — 기록 단계가 전사에서 찾을 줄이 없다.
  그래서 띄우기(start)와 기다리기(wait)를 나눴다. wait 의 종료코드는 늘 0 이다(0 이 아니면 tool_result 가 오류로 남는다) — 판정은 줄로 전한다.
  출력이 약 30KB 를 넘으면 persisted-output 으로 바뀌어 미리보기 2KB 만 전사에 남으므로 wait 출력 전체를 2KB 미만으로 묶었다.
- **판정**: `agents/test-runner.md` 와 같다. 다르게 둔 자리:
  - 러너인 회귀 명령(`node --test`·jest·pytest·unittest)도 기준선 스냅숏이 있으면 실패 이름 집합의 차집합으로 판정한다 — 워크플로 프롬프트는 회귀 명령을
    "기준선 비교 없이" 라고 했지만 flip 입력 `node-baseline-broken-clean` 의 기대값(PASS)은 차집합이다. 러너가 아닌 회귀 명령(meta-test·계약 검사·변이)은 기준선 없이 본다.
  - 회귀 명령에 러너가 이미 있으면(카테고리가 `node --test` 를 확정) 같은 테스트를 러너 규칙으로 한 번 더 돌리지 않는다.
  - tsc 기준선 대조 단위는 `파일:TS코드` 집합이다 — 같은 파일에 같은 코드가 하나 더 생기면 새 실패로 잡히지 않는다(설계 그대로).
  - eslint warning 은 blocking=false 지적으로 남기되 기준선 대조는 하지 않는다(에이전트와 같다). 관례 검사 출력은 형식이 카테고리마다 달라 종료코드와 출력에 이름이 나온 변경 파일로만 지적을 만든다.
  - 러너를 정하지 못하면(`runner.kind: undetermined`) status 는 FAIL 이 아니라 FALLBACK — test-runner 에이전트로 넘기라는 신호다(사용자 결정).
  - 결정성 대조에서 빼는 필드(VOLATILE)는 `startedAt`·`finishedAt`·`durationMs`·`logSha256` 이다 — node TAP 의 `duration_ms` 처럼 로그 자체가 실행마다 다르다.
- **실패 이름 0개의 실패**: 종료코드가 0 이 아닌데 해석된 실패가 0개면(크래시·exit 127·134) 「못 읽음」이다. 기준선 쪽에서 이를 오류 0개로 읽으면
  대상의 기존 오류가 전부 새 blocking 이 된다 — 그래서 기준선 차집합을 쓰는 검사(tsc·러너·러너인 회귀 명령) 전부가 지나는 한 자리(판정 함수)에서
  not-verified 로 가른다. 대상 쪽은 처음부터 종료코드 판정으로 갔다. 차집합을 안 쓰는 eslint 도 exit 1 에 error 0개면 not-verified 다.
- **결과 디렉터리를 만든 뒤의 start 실패**: 입력 검증(PF_TEST_DEADLINE 포함)은 전부 mkdir 앞이다. mkdir 뒤 일꾼을 띄우기 전 예외는 그 자리에서
  not-verified FAIL 결과를 남기고 exit 1 이다. 이 처리도 못 하는 중단(SIGKILL)은 wait 가 결과·worker.pid 없이 PF_START_GRACE(기본 60초)를 넘긴
  디렉터리를 죽은 start 로 보고 FAIL 결과를 쓴다. 임시 이름으로 만든 뒤 rename 하는 안은 택하지 않았다 — 일꾼은 rename 전에 떠야 해서 최종 경로를
  기다리게 해야 하고, 같은 nonce 의 start 둘이 겹치면 rename 에 진 쪽이 이미 띄운 일꾼을 거둬야 한다. 나이 기준은 wait 한 자리에서 끝나고 SIGKILL 까지 덮는다.
- **러너 규칙**: 카테고리·프로필 `testCommand`(분류 laneMeta) → 회귀 명령의 러너 → `jest.config*`·`scripts.test` 의 jest(`--json` 출력) → `scripts.test` 의 `node --test`(TAP).
  바이너리는 스냅숏의 `node_modules/.bin` 만 쓴다(npx 가 내려받지 않게). `node_modules` 는 원본 레포 것을 스냅숏 안에만 심링크한다.
- **회귀**: `meta-test/run-tests.sh` RT1~RT11 — 기준선 실패만이면 PASS(preexisting) · 새 실패 FAIL · wait 멱등·2KB·sha · start 중복 · 재실행 결정성 · meta-test 격리 줄·요약 줄 ·
  pytest 없음(env)·0개 실행(zero-tests) · deadline · mutate exit 1/2 · 러너 미정 FALLBACK · 미시작 nonce·pending ·
  RT12 mkdir 앞 거부·mkdir 뒤 실패·pid 없는 디렉터리 · RT13 기준선 크래시 not-verified(대조군 preexisting)·eslint error 0개 실패.
- **어디**: `run-tests.sh`(usage), `run-tests.py`. 연결(prepare·워크플로 합성·기록 단계의 전사 검증·SKILL.md)은 다음 변경이다. `ENGINE_VERSION` 은 그대로.

### 결정론 테스트 실행의 증거 — 메인 세션 전사 (아직 켜지 않았다)

- **무엇**: `receipt.sh record` 가 lanes 의 test-runner 항목이 표시 `{"status":…,"via":"run-tests","nonce":"<분류 runNonce>"}` 를 달 때만
  `tests-evidence.py verify` 로 그 lane 을 검증한다. 표시가 없으면 지금처럼 워크플로 전사의 test-runner 에이전트 실행을 본다. 표시를 만드는 쪽
  (prepare·preflight.js)은 다음 변경이다 — 그때 결정론 경로로 분류된 기록에서 표시를 **요구**해야 표시를 빼는 우회가 닫힌다. 지금은 표시를 빼면 옛 검사로 간다.
- **정본 명령**: `tests-evidence.py cmds <repo> <nonce>` 하나가 start·wait 문자열을 만든다 — `bash <엔진>/run-tests.sh start <toplevel> <nonce>
  --snapshots=<공통 gitdir>/claude-preflight.tests/<nonce>.snapshots.json` · `bash <엔진>/run-tests.sh wait <toplevel> <nonce>`(인자마다 shlex.quote).
  엔진은 이 파일의 디렉터리(심링크를 풀지 않은 경로)다. prepare 가 낼 명령과 기록 단계가 글자 그대로 찾는 명령이 갈리지 않게 한 함수로 뒀다.
  결과 디렉터리의 입력 사본에서 재구성하는 안은 택하지 않았다 — start 는 `--snapshots` 파일 경로를 남기지 않는다.
- **메인 전사 찾기**: 워크플로 전사 디렉터리(`--transcripts-marker` 로 찾은 것 또는 위치 인자) `<root>/<proj>/<session>/subagents/workflows/wf_*` 에서
  거슬러 `<root>/<proj>/<session>.jsonl` 과 같은 세션의 `<session>/subagents/agent-*.jsonl`(워크플로 아래 제외 — 사용자 결정)을 후보로 본다.
  둘 다 없으면 `<root>/*/*.jsonl` 최상위에서 최근 6시간 안에 바뀌었고 `pf-tests-done nonce=<n>` 이 든 파일이 정확히 하나일 때만 쓴다.
  전사 행은 상위 `type` 이 assistant 인 tool_use 와 user 인 tool_result 만 본다 — 요청 사본 행(api-request-blob)이 같은 블록을 한 번 더 싣는다(실측).
- **대조**: 정본 start 실행 · 정본 wait 의 tool_result 가 is_error 아니고 백그라운드(`backgroundTaskId`)·persisted-output 꼴이 아니며 완료 줄이 하나이고
  마지막 줄 · 완료 줄 sha256 = 지금 result.json · result 의 runNonce·tree = 분류, start 가 복사한 분류 사본의 sha256 = result 의 classificationSha256 이고
  사본 = 기록하는 분류 · start ≤ 완료 tool_result ≤ 기록 시각 · result.suites 가 분류 suites(이름·marker)를 덮음 · result.status 가 PASS 가 아니면 waived 필요.
  분류에는 시각이 없다 — runNonce 가 분류마다 새로 뽑히므로 분류 사본 대조가 start 를 이 분류 뒤에 묶는다.
- **위조 시나리오별 차단**: 손으로 쓴 결과·결과 덮어쓰기 → `tests-digest-mismatch`(sha 는 하네스가 쓴 tool_result 에만 있다) ·
  echo 흉내 → `tests-no-evidence`(정본 wait 명령이 아니다) · 결과 자리를 미리 써 두고 정본 wait 로 그 sha 를 찍기 → `tests-tampered`(정본 두 명령 밖
  Write·Edit·MultiEdit·NotebookEdit·Bash 입력의 nonce 언급. lanes 표시 꼴은 세지 않는다 — 메인에서 @파일 로 기록할 때 lane 결과를 쓴다) ·
  앞 라운드 실행 재사용 → `tests-stale`(nonce·tree·분류 사본) · 다른 세션·워크플로 전사의 실행 → `tests-evidence-elsewhere` ·
  FAIL 결과를 PASS 로 → `concealed-promotion`. 남는 한계: 변수로 경로를 만들어 쓰는 Bash 는 언급 검사에 걸리지 않는다. jsonl 변조는 지금과 같은 신뢰 전제다.
- **기존 검사와의 관계**: 표시가 있으면 test-runner 는 no-lane-evidence·전사 suite-not-run·에이전트 verdict 승격 검사에서 빠지고, 순서 검사의 앞 lane 끝 시각은
  완료 tool_result 시각이다. 영수증 `procedure.testsEvidence` 에 nonce·result sha·출처를 남긴다.
- **회귀**: `meta-test/tests-evidence.sh` TE-a~n(합성 jsonl) — 정상(탐색·전사 디렉터리) · echo · 손으로 쓴 결과 · Write 접근 · 다른 세션 · 같은 세션 서브에이전트 ·
  워크플로 아래만 · persisted-output · 자동 백그라운드 · 표시 없는 기록 · 승격 은폐(waived 대조) · suite 누락 · 이전 nonce.
- **어디**: `tests-evidence.py`(usage·표시·사유), `receipt.sh`(CONTRACT tests-evidence-by-marker), SKILL.md 「관측 로그」. `ENGINE_VERSION` 은 그대로.

### 결정론 테스트 실행을 게이트에 잇는다

- **흐름**: `prepare` 가 test-runner 를 고른 결정론 모드 분류(`laneMeta.test-runner.testsMode=deterministic`)에 워크플로 대신
  `action=run-tests` 와 정본 `startCmd`·`waitCmd`·`afterCmd`(`tests-evidence.py cmds` 출력 그대로)를 낸다. 워크플로 인자·스냅숏은
  `<공통 gitdir>/claude-preflight.tests/<nonce>.{prepare,snapshots}.json` 에 둔다. 메인은 start 한 번, 완료 줄까지 wait 반복, after 한 번.
  `preflight-run.sh after-tests` 가 result.json 하나로 다음 행동을 낸다 — PASS: `action=workflow` + `args.tests{nonce,resultSha256,script,sha256}` ·
  FALLBACK: `action=workflow` + `args.testsFallback`(에이전트 경로) · FAIL: `action=tests-failed`(워크플로 없음).
- **다음 행동을 하위 명령으로 둔 이유**: wait 출력에 action JSON 을 싣는 안은 택하지 않았다. PASS 의 인자에는 inventory 가 들어가는데
  엔진 레포 meta-test 하나가 1200건을 넘는다 — 2KB 상한을 넘기면 persisted-output 으로 바뀌어 완료 줄이 증거가 되지 못한다. 대신 wait 완료 출력에
  `next: <afterCmd>` 한 줄만 더하고(마지막 줄은 그대로 완료 줄), 메인이 부를 명령은 셋으로 고정했다.
- **args.tests 는 데이터 스크립트로**: 결과 요약(status·tree·non-blocking findings·metrics·mutations·inventory)은 분류와 같은 이유로 모델을 거치지 않게
  `claude-preflight.tests.wf.js`(분류 데이터 스크립트와 같은 폴더)에 문자열 리터럴로 쓰고, 워크플로가 `workflow({scriptPath})` 로 받아 sha256 을 대조한다.
  실제 TypeScript 레포 1회(jest 1204건)에서 이 파일은 265,580B 였다. 워크플로는 nonce = 분류 runNonce, tree = 분류 트리, status = PASS, blocking 없음을 보고
  하나라도 어긋나면 test-runner 를 ERROR 로 둔다(에이전트로 되돌아가지 않는다). 합성 lane 은 test-runner·기준선 에이전트를 부르지 않고,
  lane·`receiptLanes` 에 표시 `via: run-tests`·`nonce` 를 단다. 표시는 합성 분기를 탔다는 플래그와 검증한 testsIn 값으로 단다 — 처음 구현은
  결과 객체 동일성(`r === testsIn.report`)으로 갈랐는데 실제 Workflow 런타임은 thunk 결과를 복사해 넘겨 표시가 빠졌고, 기록이 `tests-marker-missing` 으로
  거부됐다(메인의 실제 끝-대-끝 1회). meta-test 스텁도 결과를 JSON 왕복해 넘기게 바꿨다. 에이전트가 구조화 출력에 via 를 적어도 표시가 되지 않는다.
  requirements-tracer 는 합성 보고(tested[] = 변이 하네스 결과, inventory 는 400건 상한 — 실패 먼저, 전체는 resultsPath)를 상류 보고로 받는다.
- **데이터 스크립트 크기 한도**: `workflow({scriptPath})` 는 UTF-8 **524,288바이트**까지 받는다(실측: 524,288B 통과·524,289B 거부, 한글 180,000자 =
  539,850B 거부 — 글자가 아니라 바이트). 처음 구현은 inventory 전체를 싣고 리터럴을 `ensure_ascii=True` 로 써서 jest 7,096건(한국어 이름) 레포에서
  1,250,203B(inventory 1,174,536B)가 돼 적재가 실패했고, test-runner 가 ERROR → tracer 의 test 항목이 MISSING 으로 게이트가 FAIL 했다.
  이제 after-tests 가 inventory 를 **실패 → 이 분류의 test-runner 파일 → 나머지** 순 앞 400건(preflight.js 상한과 같은 값)만 싣고 잘랐으면
  `inventoryTotal` 을 단다. 리터럴은 `ensure_ascii=False`(UTF-8) 로 쓰고, 그래도 예산 480,000B 를 넘으면 inventory·findings 를 반씩 줄인다(`findingsTotal` — 합성 보고가 `findingsNote` 로 원본 자리를 함께 싣는다).
  전체 목록은 `resultsPath/result.json` 에 있고 그 바이트는 `resultSha256` 으로 결속돼 있어 무결성 대조는 그대로다. 합성 lane 은 `inventoryTotal` 을
  전체 건수로 보고한다. 「claim 관련 항목만」 안은 택하지 않았다 — claim 과 테스트 이름의 대조는 tracer 의 판단이라 엔진이 미리 고르면 빠뜨릴 수 있다.
  대신 변경 테스트 파일을 앞에 두고 나머지는 result.json 으로 읽게 했다. meta-test TW19.
- **표시 우회 차단**: 실행 방식은 분류 artifact 의 `laneMeta.test-runner.testsMode` 에 둔다(PF_TESTS → 프로필 `testsMode` → 기본 deterministic,
  근거는 `testsModeBasis`). 기록은 결정론 모드인데 표시가 없으면 `tests-evidence.py verify` 를 `expect=FALLBACK` 으로 불러 그 nonce 의 실행이
  정본 명령으로 돌았고 결과가 FALLBACK 이라는 증거가 있을 때만 에이전트 경로 기록을 받는다. 아니면 `tests-marker-missing`(`cause` 에 검증 사유 —
  결과가 PASS·FAIL 이면 `tests-not-fallback`). artifact 를 고쳐 모드를 바꾸는 것은 카테고리 이름과 같은 신뢰 전제다.
  `gate-args`(옛 인자 경로)는 결정론 분류에 exit 2 다.
- **정본 명령 경로**: `tests-evidence.py` 의 엔진 경로를 `abspath` 에서 `realpath` 로 바꿨다 — 설치 심링크 경로로 부른 prepare 와 레포 경로로 부른
  receipt.sh 가 같은 문자열을 얻는다. nonce 를 언급한 `run-tests.sh start|wait` 꼴이지만 글자가 다른 Bash 는 결과 자리를 손댄 것이 아니라 다른 명령을
  부른 것이라 `tests-tampered` 가 아니라 `tests-no-evidence`(detail `non-canonical-cmd`)로 보내고 정본 명령을 안내한다. 정본 after-tests 는 언급으로 세지 않는다.
- **판정 보정(run-tests.py)**: blocking 이 있으면 러너를 못 정했어도 FAIL(FALLBACK 보다 앞) · 같은 키(rule·file·symbol)의 둘째 원인은 summary 에 잇고
  지적마다 `logs`(검사 로그 이름)를 단다 · 기준선·변이 스냅숏을 받지 못한 사유를 `snapshotErrors` 에 남긴다.
- **tests-failed**: `failed[{rule,file,symbol,summary,log,tail}]`·`findingIds`(preflight.js findingId 와 같은 계산 — `test-runner:` 접두)·`recurrence`
  (`--prior` 가 있으면)·`priorFile`·`next`(다음 라운드 prepare 명령). 그 nonce 의 스냅숏은 거둔다. 결과 자리(`<nonce>` 디렉터리·`<nonce>.*.json`)는
  prepare 시작에서 24시간(PF_TESTS_MAX_AGE) 지난 것을 지운다 — 실행 한도 30분보다 길어 도는 실행을 지우지 않는다.
  정리는 `--prior` 를 복사한 뒤에 한다 — 넘겨받은 prior 파일이 24시간 지났어도 같은 prepare 가 먼저 지우지 않는다.
- **같은 워크트리의 앞 분류 스냅숏은 거두지 않았다**: prepare 가 같은 소유 워크트리·다른 key 의 등록을 거두는 안을 넣었다가 뺐다 — `engine.sh` SNP-a 가
  같은 워크트리에서 갓 등록한 다른 실행의 스냅숏이 남는 것을 계약으로 지키고(겹쳐 도는 게이트), 이 안은 그 단언 2개를 깼다. 세션들이 한 워킹트리를
  나눠 쓰는 환경에서 겹친 게이트의 test-runner 체크아웃을 지우는 쪽이 남은 스냅숏(24시간 나이 정리가 거둔다)보다 비싸다고 판단했다.
  `make_snapshots` 는 `snapshot.sh register` 가 실패하면 그 스냅숏을 지우고 snapshotError 로 돌린다(등록 없이 남으면 거둘 길이 없다).
- **호출자 환경을 자식에게 넘기지 않는다**: start 를 부른 셸의 환경이 일꾼을 거쳐 회귀 명령까지 갔다 — 엔진 레포 자신에게 돌린 실측에서 호출 셸이
  export 한 `PF_CLS_DIR` 를 스냅숏 안 meta-test 가 받아 1건 실패했다(통과 1258 / 실패 1, 접두로만 준 재실행은 1259 / 0). 일꾼은 검사·회귀 명령·러너를 띄울 때
  `PF_*`(엔진 제어 변수)·`CLAUDE_CONFIG_DIR`·`CLAUDE_HOME`·`CLAUDE_PLUGIN_ROOT`(설정·설치 루트)와 이름에 TOKEN·SECRET 이 든 `CLAUDE*` 세션 변수를
  뺀다. 일꾼이 쓰는 값(PF_TEST_DEADLINE)은 start 가 meta.json 에 옮겨 읽는다. 나머지 세션 표식(`CLAUDECODE`·`CLAUDE_CODE_*`)은 에이전트 경로의 테스트도
  받는 값이라 둔다 — 엔진 코드가 읽는 `CLAUDE*` 는 위 넷과 `CLAUDE_BIN`(측정 스크립트) 뿐이다. 뺀 이름(값 없음)은 result.json `envDropped` 에 남는다.
- **scripts.test 의 환경 할당**: run-tests 는 `node_modules/.bin/jest --ci --no-coverage --json` 을 직접 부르므로 `scripts.test` 앞의 `VAR=v`·`cross-env VAR=v`
  (`npx cross-env` 포함) 할당이 빠졌다. 그 할당을 shlex 로 읽어 jest 환경에 넣고, 이름만 `runner.envNames` 에, 상태를 `runner.scriptsTestEnv`
  (`ok`·`no-prefix`·`unparsed:<사유>`)에 남긴다. 셸 연산자(`&&`·`;`·`|`)·치환(`$`·백틱)이 든 꼴은 옮기지 않는다 — 셸 없이 같은 값을 만들 수 없다.
  커버리지 수집은 여전히 끈다(`--no-coverage`). 실제 TypeScript 레포 1회에서 판정은 같았다(통과 1204건) — 그 레포의 접두는 로그를 끄는 변수였다.
  eslint 는 레포 설정 그대로라 prettier 규칙 위반도 blocking 이다(에이전트 정의와 같다). 새 실패는 테스트 파일 단위 지적으로 묶인다(40건 → 2건).
- **회귀**: `meta-test/tests-wire.sh` TW1~TW15 — 모드 선택(기본·PF_TESTS·프로필·틀린 값) · prepare run-tests 행동 · 엔진 경로 실경로 · PASS 끝-대-끝 ·
  합성 lane(sha·nonce·트리·status 어긋남 ERROR) · 기록 끝-대-끝 · 표시 우회 tests-marker-missing · non-canonical-cmd · tests-failed · prior 왕복과
  findingId 두 구현 대조 · FALLBACK 기록 · FAIL 우선·원인 잇기·기준선 거부 사유 · 등록 실패 · gate-args 거부 · 결과 자리 정리 · 문서 · TW16 호출자 환경 누수 · TW17 scripts.test 환경 접두 · TW18 --prior 를 정리보다 먼저 · TW5 복사 런타임의 표시·지어 적은 via.
  스위트의 나머지는 `PF_TESTS=agent`(meta-test/lib.sh)로 에이전트 경로를 본다 — 한 릴리스 병행 동안 그 경로도 회귀로 지킨다.
  (이 스위치와 병행은 2026-12-02 에 지웠다 — 아래 「에이전트 모드 스위치 제거」.)
- **어디**: `preflight-run.sh`(prepare·after-tests·tests_gate), `run-tests.py`, `tests-evidence.py`, `receipt.sh`(CONTRACT tests-marker-required-in-deterministic-mode),
  `classify.sh`(CONTRACT tests-mode-in-classification, 프로필 키 `testsMode`), `preflight.js`(tests-synth), `snapshot.sh`(등록 실패 주입 자리), SKILL.md § 2·§ 4·관측 로그.
  `ENGINE_VERSION` 2.8 → 2.9 — 프로필에 선택 키 `testsMode` 가 생겼다(옛 엔진은 이 키를 가진 프로필을 거부한다).

### 계획 닫힘 사전 점검 — 계획의 test 지목을 inventory 와 기계로 대조한다

- **왜**: PR 게이트의 requirements-tracer 가 낸 지적 중 "계획의 `R*/test#*` 항목에 대응하는 테스트가 돌지 않았다(ran=false)" 꼴이 많다는
  관측이 있었다(메인 세션의 관측 — 이 절에서 수를 새로 재지 않았다). 이 판정은 테스트 이름만 알면 기계로 된다. 지금까지는 워크플로를 다 띄운 뒤
  에이전트가 판정했다.
- **계획 스키마**: `how: test` 항목에 선택 필드 `test` — `<파일>::<테스트 이름>` 문자열 또는 그 목록. `plan.sh check` 가 형식을 본다
  (`verification/test` — 이름 없음·절대경로·`./`·`..`·빈 이름·빈 목록·중복, `verification/test-how` — test 가 아닌 항목에 씀). 강제하지 않는다.
  `plan.sh test` 가 항목에 `test`(목록)를 싣고, `plan.sh claims` 가 claim 별 검증 참조(`refs`)를 더 낸다.
- **승인 대상에 넣었다**: `claims_digest` 는 requirements·invariants 전체(verification[] 포함)를 덮으므로 `test` 를 바꾸면 `approval: CHANGED` 다.
  변이 명세처럼 계획 옆에 두는 안을 검토했으나 택하지 않았다 — 지목한 테스트가 통과하면 tracer 가 그 항목을 다시 판정하지 않으므로, 지목을
  승인 없이 바꿀 수 있으면 아무 통과 테스트에 묶어 항목을 닫는 길이 열린다. 대가: 이름을 틀리게 적은 계획은 테스트를 그 이름에 맞추거나 재승인해야 한다.
- **대조 규칙**(`tests-evidence.py plan_tests` 하나 — CONTRACT: plan-test-match-is-one-function): 파일은 inventory file 과 글자 그대로, 이름은 공백 연속을
  접은 뒤 정확히 같거나, 같은 것이 없으면 `<이름>: ` 로 시작하는 항목들(meta-test 의 `TW4: …` 줄)이다. describe 경로는 생략하지 않는다 —
  제목만으로 고르면 다른 describe 의 같은 제목이 대신 닫는다. 이름 형식은 해석기가 정한다: jest `--json` 은 fullName(ancestorTitles 와 title 을
  **공백 한 칸**으로, fullName 이 없으면 ` > `로), node TAP 은 Subtest 경로를 ` > ` 로, meta-test 회귀 명령은 `✅`/`❌` 줄 글자(file 은 회귀 명령 스크립트).
  pytest·unittest·jest 텍스트·그 밖의 회귀 명령은 실패 이름만 읽고 통과 목록을 내지 않는다 — run-tests.py 가 그런 실행을 `result.inventoryGaps` 에 남긴다.
- **판정**: 값마다 대응이 있고 전부 통과 → closed(결정론 닫힘) · 대응 중 실패 → failed(blocking 실패면 이미 tests-failed 다 — 따로 지적하지 않는다.
  기준선 실패면 tracer 가 inventory 로 본다) · 대응 없음이고 그 파일이 목록에 있거나 목록이 완전(`inventoryGaps` 가 빈 목록) → not-run ·
  대응 없음이고 판단할 수 없음 → undecided(tracer 몫) · 변이 확인 항목 → mutation(변이 하네스 몫) · `test` 없음 → unbound(이전과 같다).
  옛 result.json(`inventoryGaps` 없음)은 불완전으로 본다.
- **자리**: `after-tests` 의 PASS 분기. 적용 조건은 분류가 requirements-tracer 를 골랐고 test-runner 메타에 계획 테스트 항목이 있는 것 — PR·all 게이트 +
  계획 FOUND 다. not-run 이 하나라도 있으면 `action=tests-failed`(`failed[].rule = plan-test-not-run`, `planNotRun`, 꼬리에 그 파일에서 돈 이름 최대 5개),
  워크플로를 띄우지 않는다. 지적 symbol 은 참조의 `/`·`#` 를 `-` 로 바꾼 값이다(findingId 가 마지막 `#` 뒤만 쓰면 claim 끼리 겹친다).
  `recurrence` 는 이 지적을 파일 범위와 무관하게 "본 것" 으로 센다(after-tests·preflight.js 둘 다). PASS 면 데이터 스크립트에 `planTests` 를 싣고,
  preflight.js 가 closed 항목을 합성 보고 `tested[]` 에 `deterministic: true` 로 더하며 tracer 프롬프트에 "결정론으로 닫힌 테스트 항목 — 다시 판정하지 마라" 줄을 넣는다.
- **커밋 게이트는 점검하지 않는다**: 커밋 게이트에는 tracer 가 없고, 계획의 테스트는 브랜치의 뒤 커밋에서 쓰이는 일이 흔하다 — 커밋마다 막으면
  중간 커밋이 전부 plan-test-not-run 으로 걸린다(거짓 차단). 이득은 PR 게이트 한 라운드를 앞당기는 것뿐이라 위험이 크다고 판단했다.
  참고로만 보여 주는 안도 지금은 넣지 않았다 — 필요해지면 non-blocking 지적으로 더한다.
- **기록과 보고**: `tests-evidence.py verify` 가 sha 를 대조한 result.json 으로 같은 함수를 다시 돌려 `evidence.planTests`(closed·notRun·failed·undecided)를
  낸다. `receipt.sh` 의 추적 요약은 claim 의 verify 축 항목(qa 밖의 test·review·manual 참조)이 **전부** 결정론 닫힘이면 tracer 판정과 무관하게 verify 를
  닫힘으로 센다 — 게이트가 tracer 에게 "다시 판정하지 마라" 고 넘긴 항목을 보고가 다시 열지 않게 한다. review·manual 항목이 섞이면 tracer 판정을 따른다.
  `report pr` 은 "테스트 항목 K개는 결정론으로 닫힘" 과, tracer 판정을 덮은 claim 이 있으면 그 ID 를 함께 낸다.
- **회귀**: `meta-test/plan-tests.sh` PT1~PT8 — 형식(정상·잘못된 7꼴)·digest(CHANGED)·`plan.sh test` 전달 · 이름 대조(합성: jest·TAP·접두·실패·불완전·변이·unbound·
  tracer 없음) · inventoryGaps · 실제 해석기(parse_jest_json·parse_tap 픽스처) · 끝-대-끝 PR 게이트(대응 없음 → tests-failed·워크플로 없음 / 통과 →
  planTests·tracer 프롬프트·tested[] deterministic / 기록 단계 재계산 / 지목 없음 → unbound / 계획 없음·DANGLING·커밋 게이트 → 점검 없음) · 보고 닫힘 수.
- **어디**: `plan.sh`(check·how_items·claims), `run-tests.py`(inventoryGaps), `tests-evidence.py`(plan_tests·plan-tests·verify), `preflight-run.sh`(after-tests),
  `preflight.js`(RULES·tests-synth·tracer 프롬프트·recurrence), `receipt.sh`(_trace_summary·report pr), agents/change-planner.md·requirements-tracer.md,
  skills/plan/SKILL.md, SKILL.md § 2. `ENGINE_VERSION` 은 그대로 — 계획 check 는 모르는 키를 거부하지 않아 옛 엔진도 `test` 가 든 계획을 받고, 프로필 스키마는 바뀌지 않았다.

## 2026-12-02

### 결정론 테스트 경로의 후속 4건 — location 없는 TAP · 다른 lane 의 직전 id · 손댄 흔적 진단 · SIGPIPE

- **location 없는 TAP**: node TAP 항목의 YAML 블록에 `location` 이 없으면 `parse_tap` 은 file 을 빈 문자열로 두고 `unlocated` 로 센다.
  run-tests.py 는 그 실행을 `inventoryGaps` 에 `runner:<kind>:no-location`·`suite:<이름>:no-location` 으로 남긴다 — 기존 "목록이 불완전하다" 와
  같은 길이라 plan_tests 가 그 파일을 지목한 항목을 not-run(blocking) 대신 undecided(tracer 몫)로 둔다. 파일을 모르는 목록으로 "안 돌았다" 고
  단정하면 실제로 돈 테스트를 이유로 PR 이 막힌다.
- **tests-failed 의 priorFile**: test-runner id 다음에 직전 라운드 `priorFindings` 중 다른 lane id(`<lane>:` 꼴, test-runner 밖)를 중복 없이 잇는다.
  이 분기는 워크플로를 띄우지 않으므로 다른 lane 은 이번 라운드에 아무것도 보지 않았다 — 버리면 다음 라운드에서 같은 지적이 새 지적으로 세진다.
  `findingIds`·`recurrence` 는 그대로다(그 id 들은 이미 `recurrence.unchecked` 에 나온다).
- **손댄 흔적 진단**: nonce 를 언급한 비정본 `run-tests.sh start|wait` 호출과 같은 Bash 명령이 호출 밖(제어 연산자로 이은 다른 조각, 호출의
  첫 리디렉션 뒤)에서도 nonce 를 언급하면 `tests-tampered` 로도 센다 — 기록 거부 사유가 non-canonical-cmd 에서 tests-tampered 로 바뀐다(거부는 같다).
  호출 자신의 인자(nonce·`--snapshots` 경로)는 밖이 아니다. 따옴표 밖 글자로만 나누는 거친 분할이라 `$( )` 안의 명령은 호출 안으로 본다 —
  잘못 나뉘어도 판정은 거부 쪽으로만 기운다. 정본 after-tests 면제 주석은 실제 쓰기(`<resultDir>.prior.json`·스냅숏 정리·clsDir 의 데이터 스크립트,
  `<resultDir>/` 는 읽기만)로 고쳤다.
- **SIGPIPE**: `set -o pipefail` 아래 `printf|echo "$x" | grep -q` 는 출력이 파이프 버퍼보다 크면 grep -q 가 먼저 끝나 printf 가 SIGPIPE(141)로 죽고
  조건이 거짓이 된다(`!` 이 붙으면 참). 재현: 1MB 문자열 앞머리에 찾는 글을 두면 파이프 꼴은 20회 중 20회 거짓, here-string 은 0회.
  pipefail 을 거는 파일(meta-test 전체·hooks/preflight-gate.sh·claim-remeasure.sh)의 28곳을 here-string(`grep -q … <<<"$x"`)으로 바꾸고,
  형태 가드(engine.sh — 그 꼴 0곳, 자기시험 2곳)를 더했다. 앞단이 명령인 꼴(`git worktree list | grep -qF` 등 8곳)은 출력이 작고, here-string 으로
  바꾸면 앞단의 종료코드를 조건에서 잃어 그대로 두었다. eval 픽스처의 `echo | grep -q` 3곳은 `set -e` 뿐이라(pipefail 없음) 해당하지 않는다.
- **회귀**: plan-tests.sh PT2(location 없는 TAP → `suite:…:no-location` · undecided) · tests-wire.sh TW8(비정본 호출 + `rm` → tests-tampered,
  `| tail` 은 non-canonical-cmd) · TW10(priorFile 에 다른 lane id) · engine.sh 형태 가드.
- **어디**: `run-tests.py`(parse_tap·inventoryGaps), `preflight-run.sh`(after-tests FAIL 분기), `tests-evidence.py`(scan·`_touches_outside_rt`·머리말),
  `hooks/preflight-gate.sh`·`claim-remeasure.sh`·meta-test. `ENGINE_VERSION` 은 그대로 — 결과·프로필 스키마에 새 키가 없다(`inventoryGaps` 값만 늘었다).

### 에이전트 모드 스위치 제거 — test-runner 는 언제나 결정론 실행기로 돈다

- **무엇을 지웠나**: test-runner 를 에이전트로 돌리게 고르던 스위치 셋 — 환경변수 `PF_TESTS`, 프로필 키 `testsMode`, 분류 artifact 의
  `laneMeta.test-runner.testsMode`·`testsModeBasis`(classify.sh `TESTS_MODES`·CONTRACT tests-mode-in-classification). 그 값에 기대던
  분기도 지웠다: `preflight-run.sh` `tests_det` 는 test-runner 선택만 보고(prepare 는 언제나 `action=run-tests`, gate-args 는 언제나 exit 2),
  `receipt.sh` 의 표시 요구(CONTRACT tests-marker-required, 옛 이름 tests-marker-required-in-deterministic-mode)는 artifact 의 어떤 값도
  읽지 않고 test-runner 선택만 본다. 거부 안내 "에이전트 경로는 PF_TESTS=agent 로 분류할 때만이다" 는 FALLBACK 안내로 바꿨다.
  `preflight.js` 에는 모드 전용 분기가 없었다 — `args.tests` 가 없을 때 test-runner 에이전트가 도는 분기는 FALLBACK 이 쓴다.
- **병행 기간을 채우지 않았다**: 2026-12-01 「결정론 테스트 실행을 게이트에 잇는다」 는 스위치를 "한 릴리스 병행" 으로 남겼다. 그 릴리스를
  기다리지 않고 지웠다. 근거: 이 키를 쓰는 프로필은 엔진 `profiles/` 0개, 오버레이 `profiles/` 7개 중 0개
  (`grep -rln 'testsMode\|PF_TESTS' <오버레이>` 결과 없음). 상시 사용처는 meta-test `lib.sh` 의 `export PF_TESTS=agent` 하나였고, 그것이
  스위트 대부분을 옛 경로의 기록 단계에 묶어 두고 있었다. 사람이 `PF_TESTS=agent` 로 분류한 횟수는 재지 못했다 — 관측 로그가 모드를 남기지 않는다.
- **FALLBACK 은 남는다**: 결정론 실행기가 러너를 정하지 못한 레포(예: `scripts.test` 가 `make check`)는 판정을 낼 수 없다 — 그때 after-tests 가
  `args.testsFallback` 을 실은 워크플로를 내고 test-runner 에이전트가 돈다. 기록은 그 nonce 의 실행이 FALLBACK 으로 끝났다는 증거(메인 세션 전사의
  정본 start·wait, result.json status=FALLBACK)가 있을 때만 표시 없는 test-runner 항목을 받는다(`tests-evidence.py` expect=FALLBACK). 스위치와 달리
  사람이 고르는 값이 아니라 실행 결과가 정하는 길이라, 표시를 빼고 에이전트 결과를 넣는 우회가 되지 않는다. test-runner 에이전트 정의도 그대로다.
- **`PF_TESTS` 가 환경에 남아 있으면 분류하지 않는다**(exit 2, stdout 없음, `unset PF_TESTS` 안내). 무시하는 안은 택하지 않았다 — 설정한 사람은
  에이전트 경로로 돈다고 믿는데 실제로는 결정론 경로가 돌아, 결과가 다르면 원인을 찾지 못한다. 값(`agent`·`deterministic`·그 밖)과 test-runner 선택에
  상관없이 멈춘다 — 값이 뜻을 잃었으므로 한 번 지우면 끝이고, 선택될 때만 멈추면 문서 커밋에서는 통과하다 코드 커밋에서 갑자기 멈춘다.
- **프로필의 `testsMode`** 는 없어진 키로 적재 실패(exit 3)다. 모르는 키 일반 문구 대신 `testsMode 는 없어진 키다 — … 키를 지워라` 를 낸다.
- **artifact 에서 필드를 지운 이유**: 남기면 늘 `deterministic` 인 상수라 정보가 없고, 기록이 그 값을 다시 읽게 되면 artifact 를 고쳐 표시 요구를 끄는
  자리가 되살아난다. 기록은 이제 그 값을 읽지 않는다 — 옛 2.9 엔진이 남긴 artifact 의 `testsMode: "agent"` 도 표시 요구를 끄지 못한다(meta-test TW7).
  분류와 기록은 같은 설치본이 같은 게이트 안에서 쓰고 읽으므로 하위 호환으로 남길 독자가 없다. 남은 옛 artifact 는 더 엄격하게(표시 또는 FALLBACK 증거) 다뤄질 뿐이다.
- **meta-test 이행**: `lib.sh` 는 `PF_TESTS=agent` 대신 `unset PF_TESTS`(호출 셸에 남은 값이 스위트 전체의 분류를 멈추지 않게)를 건다. 옛 경로의 기록 단계를
  보던 단언은 같은 성질을 FALLBACK 경로 위에서 본다 — `lib.sh fb_ev` 가 test-runner 를 고른 분류에 실제 FALLBACK 실행과 같은 꼴의 결과 자리
  (classification.json·result.json)와 메인 세션 전사(정본 start·wait·완료 줄)를 만들고, 기록은 그 증거를 검증한 뒤 지금처럼 에이전트 전사(순서·suite-not-run·
  QA·승격·변이 하네스·Python 명령)를 잰다. 실제 FALLBACK 실행의 끝-대-끝은 tests-wire.sh TW11 이 그대로 본다. `fb_ev` 를 부르는 자리는 engine.sh 16곳·
  categories/shell-tool 1곳이다. 전사를 못 받은 기록의 증거 탐색이 실 `~/.claude/projects` 를 읽지 않게 스위트 전체에 `CLAUDE_CONFIG_DIR=$T/claude-config`
  (agents 는 설치본 심링크)를 건다(CONTRACT suite-transcripts-isolated). prepare 단언(RUN-b·RUN-e·SNP-p·SNP-a)은 test-runner 분류가 내는 `action=run-tests` 와
  그 상태 파일(`<nonce>.prepare.json`)의 미뤄 둔 워크플로 인자를 본다. RUN-g(gate-args 블록)는 test-runner 없는 분류로 옮겼다.
  지운 단언: TW1 의 "PF_TESTS=agent·프로필 testsMode: agent 면 agent" 와 TE-k 의 "표시 없는 기록은 검증 없이 기록" — 지킬 성질이 없어졌다(스위치·무검증
  경로가 사라짐). 대신 TW1 은 스위치 거부(PF_TESTS 두 값 exit 2·프로필 exit 3·키 없는 프로필 적재·artifact 에 필드 없음)를, TE-k 는 증거 없는 표시 없는 기록의
  `tests-marker-missing`(no-transcript)을, TW7 은 옛 artifact 의 `testsMode: agent` 무시를 본다.
- **flip 측정에서 test-runner 를 뺐다**: test-runner 판정은 결정론 실행기가 내므로 같은 입력의 흔들림을 잴 대상이 아니다. `flip.sh prepare` 는 test-runner 를
  기대하는 입력을 거부한다(engine.sh). 그 입력 7개(`node-*` 5·`overlay-hooks-*` 2)와 측정 전용 카테고리 `eval-node`·`eval-overlay` 를
  `meta-test/fixtures/run-tests/` 로 옮겼다 — `node-baseline-broken-*` 둘은 이미 `meta-test/run-tests.sh` RT1·RT2 가 실행기로 보고 있었고,
  나머지 다섯은 RT14 가 실제 분류·스냅숏·start·wait 로 돌려 status 가 입력의 expect.json 과 같은지 본다. `overlay-hooks-*` 스위트의 대기는 15초×10 에서
  1초×10 으로 줄였다 — 에이전트 도구 상한(2분)을 넘기려던 길이였고, 실행기는 완료 줄로 끝을 알므로 wait 한 번(PF_WAIT=2)보다 길기만 하면 된다(RT14 가
  pending 을 한 번 이상 거쳤는지 센다). flip 의 남은 입력은 8개(refund·body·vault)다.
- **`ENGINE_VERSION` 은 그대로(2.9)**: 프로필 키를 없앤 것은 그 키를 쓰는 프로필에는 계약 변경이지만, 쓰는 프로필이 0개다(위 측정). MINOR 는 호환되는
  추가라 해당하지 않고, MAJOR 로 올리면 오버레이 프로필 7개가 전부 "MAJOR 가 낮다" 로 적재 실패해 모든 레포의 분류가 멈춘다 — 얻는 것 없이 깨는 쪽이다.
  대가: 2.9 를 적고 `testsMode` 를 쓴 프로필이 생겼다면 같은 2.9 에서 적재가 실패한다(전용 문구로 알린다).
- **어디**: `classify.sh`(CONTRACT no-tests-mode-switch, PROFILE_KEYS), `preflight-run.sh`(tests_det·gate-args), `receipt.sh`(CONTRACT tests-marker-required·안내),
  `tests-evidence.py`·`run-tests.sh`(주석·문구), `eval/flip.sh`, `meta-test/`(lib.sh·tests-wire.sh·plan-tests.sh·tests-evidence.sh·engine.sh·run-tests.sh·
  fixtures/run-tests/), `categories/shell-tool/meta-test.sh`, SKILL.md § 프로필·§ 2·관측 로그·참고, `docs/backlog.md`.

## 2026-12-03

### 커밋 게이트 테스트 결과를 PR 게이트가 재사용

- **무엇**: PR 게이트 prepare 가 test-runner 를 고르면 `run-tests` 를 내기 전에 같은 체크아웃의 커밋 게이트 결정론 실행(R)을 다시 쓸 수 있는지 본다
  (`tests-evidence.py reuse_check`, CONTRACT `tests-reuse-is-one-function`). 쓸 수 있으면 `action=workflow` 를 바로 내고 `args.tests` 에
  `reusedFrom: {nonce, mode: "commit", receipt}` 를 단다. 워크플로는 지금처럼 test-runner 를 합성하되 표시는 `via: run-tests-reuse`·R 의 nonce,
  reason 에 재사용 사실이다. 계획 테스트 사전 점검은 R 의 inventory 로 지금처럼 돌고 `plan-test-not-run` 이면 `tests-failed` 다.
  prepare 출력에는 늘 `testsReuse: {used, reason?}` 가, 관측 로그에는 `event: tests-reuse` 가 남는다. 다른 lane 은 캐시하지 않는다.
- **왜 (측정)**: lane 캐시 3단계를 test-runner 재사용 하나로 좁혔다. 12-01 이후 관측 로그 210라운드에서 test-runner 라운드 149개 중 49개가
  커밋 게이트에서 결정론 실행이 PASS 한 것과 같은 입력(t 다이제스트 — 대상 트리 + ENGINE_VERSION + lane 정의)을 PR 게이트가 다시 돈 경우였다.
  전부 commit→pr 이었고 같은 kind 재라운드는 0이다. 시간으로는 2941/13939초(durSec 있는 쌍). 재현:
  `python3 skills/preflight/lane-cache-measure.py --since 2026-12-01` 의 `test-runner t` 줄(hitPass · sameKind/commitToPr/other · hitPass초/durSec초).
  12-03 재실행은 51/151 · 2941/13980초였다(로그가 더 쌓였다). 이 레포에서 run-tests 한 번은 약 10분이다.
- **조건과 이유** (하나라도 거짓이면 지금처럼 새로 돈다 — 판단이 서지 않는 입력도 거짓이다):
  - PR 모드만(`not-pr`) — 측정상 commit→commit 이득이 0이고 범위를 좁힌다.
  - R 이 **기록된** 커밋 게이트의 실행이다(`no-receipt`·`receipt-not-run-tests`) — 영수증(`<gitdir>/claude-preflight.json` 의
    `branches.<branch>.commit`)의 test-runner 가 `via: run-tests`·PASS·waived 아님이고 `procedure.testsEvidence` 가 같은 nonce·`resultSha256` 을 갖는다.
    영수증에 남았다는 것은 그 실행이 기록 단계의 전사 검증(정본 start·wait·완료 줄 sha)을 통과했다는 뜻이다 — FAIL 로 끝났거나 워크플로를 띄우지
    않은 실행은 영수증이 없다. 영수증은 체크아웃별 gitdir 에 있으므로 다른 체크아웃에서 돈 커밋 게이트는 쓰지 않는다.
  - 같은 트리(`tree-differs`) — 영수증 `indexTree`·그 분류의 `snapshot.tree` = 이번 PR 분류의 `snapshot.tree`(HEAD 트리).
  - 결과가 남아 있고 바뀌지 않았다(`reaped`·`result-sha-differs`) — 24시간 정리(PF_TESTS_MAX_AGE)로 지워졌으면 새로 돈다. 지금 result.json sha256 = 영수증의 값.
  - 실패 0(`result-not-clean`) — blocking·참고 지적·기준선 실패(preexisting·baselineExit)·변이·timeout·inventory 실패가 모두 없다. 커밋 게이트 기준선과
    PR 게이트 기준선(merge-base)이 다를 수 있어, 실패가 있으면 차집합이 달라질 수 있다. 실패가 0이면 run-tests.py `judge_diff` 는 기준선을 보지 않으므로
    기준선과 무관하게 같은 결론이다.
  - 같은 엔진(`engine-differs`) — run-tests.py 가 result.json 에 `engine: {version, codeSha256}` 를 싣고(코드 해시 = ENGINE_VERSION·run-tests.py·
    run-tests.sh·tests-evidence.py 내용), 지금 값과 같아야 한다. t 다이제스트는 lane 정의 파일(agents/test-runner.md)을 섞지만 결정론 경로의 결과는
    그 파일이 아니라 이 코드가 만든다 — 그래서 키는 t 가 아니라 결과를 만든 코드와 아래 입력이다. 표시가 없는 옛 결과는 재사용하지 않는다.
  - 기록된 분류의 실행이다(`classification-unbound`) — 결과 디렉터리의 분류 사본(sha = result.classificationSha256) = 영수증의 classification.
  - run-tests 입력이 덮인다(`mutation`·`inputs-differ`·`suites-missing`) — run-tests.py 가 분류에서 읽는 것만 비교한다: `laneMeta.test-runner` 의
    testCommand·tscOnly·eslintConfig·conventionCheck·conventionScope 같음, repo·snapshot.token 같음, 이번 분류의 회귀 명령(이름·marker·명령 — 오버레이
    카테고리 명령 포함) ⊆ result.suites, eslint·관례 검사 대상 파일 ⊆ R 의 것(여러 커밋 PR 은 PR 범위가 넓어 여기서 빠진다). 변이가 걸린 분류는
    재사용하지 않는다 — 변이 결과는 tracer 의 테스트 축 근거라 PR 게이트에서 새로 낸다.
- **한계 (받아들인 것)**: 트리 밖 입력(node_modules·툴체인·환경 변수)은 키에 없다. 커밋 게이트와 PR 게이트 사이에 그것이 바뀌어도 재사용된다.
  두 게이트는 보통 같은 체크아웃에서 몇 분 안에 돌고, 바꿨다면 `PF_TESTS_REUSE=0` 으로 새로 돌린다.
- **기록 검증과 위조 방지**: 재사용 lane 은 이번 세션 전사에 start·wait 가 없다(다른 세션일 수도 있다). 그래서 표시 `via: run-tests-reuse` 를 단
  test-runner 는 tests-evidence.py `verify_reuse` 로 간다 — 표시가 지목한 nonce 를 믿지 않고 `reuse_check` 를 **다시 돌려** 같은 R 이 나오는지,
  지금 result.json sha 가 영수증 값과 같은지, lane 상태가 PASS 인지 본다. 맞지 않으면 `tests-reuse-invalid`(detail = 그 조건, `nonce-differs`·`lane-status`).
  args·데이터 스크립트의 `reusedFrom` 은 워크플로가 결속(forRunNonce = 이 분류 runNonce)만 보는 값이고 판정 근거가 아니다.
  신뢰 경계는 전과 같다 — 영수증 자체를 손으로 쓰면 훅이 믿는 기록을 직접 만드는 것이라 이 경로가 새로 여는 구멍이 아니다.
  기록된 증거는 영수증 `procedure.testsEvidence`(via `run-tests-reuse`·reusedFrom)와 관측 로그 `testsVia`·`testsReusedFrom` 이다. 재사용 lane 의
  실행 시각은 비운다 — 이번에 돈 실행이 없으므로 순서 검사·durSec 에 잡히지 않는다.
- **끄는 스위치 `PF_TESTS_REUSE=0`**: 기본은 켬. prepare 는 재사용하지 않고(`disabled`), 기록도 재사용 표시를 받지 않는다. 12-02 에 없앤 `PF_TESTS` 는
  판정 경로(결정론/에이전트)를 고르는 스위치라 결과와 증거 요구가 바뀌었다. 이 스위치는 **실행을 더 하는 쪽으로만** 움직인다 — 끄면 언제나 지금처럼
  새로 돌 뿐 판정 방식·증거 요구는 그대로다. 그래서 남긴다(문제가 생기면 즉시 끄는 자리).
- **리뷰 lane 을 캐시하지 않는 이유** → 뒤집힘: 아래 「커밋 게이트 리뷰 결과를 PR 게이트가 재사용」. code-reviewer 도 t 기준 26.5%(12-01 중간 실측) 맞지만, 에이전트 판정은 같은 입력에서도 흔들린다(flip 측정의 대상이다).
  test-runner 재사용의 근거는 "결정론 실행기가 같은 입력에 같은 결과를 낸다" 인데 에이전트 lane 에는 그 근거가 없고, 리뷰어는 diff(d)를 보므로 커밋
  게이트와 PR 게이트의 입력 자체가 다르다(커밋 diff vs merge-base diff). 재사용하면 "PR 범위를 리뷰했다" 는 주장이 커밋 범위 리뷰로 대체된다.
- **`ENGINE_VERSION` 은 그대로(2.9)**: 프로필·카테고리 계약과 무관한 추가다(SKILL.md 「엔진 버전」 — 버전은 프로필·카테고리가 기대는 계약의 표시다). 재사용 키는 버전이 아니라
  결과를 만든 코드의 내용 해시(ENGINE_CODE_FILES)라, 버전을 올리지 않아도 엔진 코드가 바뀌면 재사용이 끊긴다. 이 변경 이전 엔진이 만든 결과는
  `engine` 표시가 없어 재사용되지 않는다(`engine-differs`).
- **측정**: `lane-cache-measure.py` 가 `event: tests-reuse` 를 분류 runNonce 로 한 번씩 센다(kind 별 used·사유별 notUsed → 실제 적중률)와
  record 의 `testsVia == run-tests-reuse` 수(recordsTestsReused). 판정이 round 이벤트가 아니라 별도 이벤트인 이유: round 이벤트는 classify.sh 가 분류 시점에
  쓰고 재사용 판정은 그 뒤 prepare 가 한다 — 분류기에 영수증·결과 디렉터리 읽기를 넣지 않았다. 둘은 runNonce·classificationId 로 이어진다.
- **어디**: `tests-evidence.py`(reuse_check·verify_reuse·engine_code·`reuse-check`·`engine-code`), `run-tests.py`(result.engine), `preflight-run.sh`
  (tests_gate plan 의 재사용 분기·next_action 공용화·tests-reuse 로그), `preflight.js`(loadTests 재사용 결속·표시), `receipt.sh`(표시 인식·testsVia 로그),
  `lane-cache-measure.py`, `meta-test/tests-reuse.sh`(RU1~RU6), SKILL.md § 1·§ 2·§ 4·관측 로그, `docs/backlog.md`.

### 메인 직접 편집 한도를 설정으로 — 기본 2 유지, Write 포함, implementer 모델 sonnet

- **결정 (사용자, 2026-12-03)**: 메인 세션의 직접 편집 통과 기준 "바뀐 줄 ≤ 2" 를 설정값 `mainEditMaxLines` 로 연다("파일 하나·30줄 이하는 메인이 직접"). 해석 순서는 모드와 같다 —
  `PF_MAIN_EDIT_MAX_LINES` 환경변수 > 설치본 config.json `mainEditMaxLines` > 오버레이 `edit-guard.json` `maxLines` > 기본 2. 0 이상의 정수만 받고 아니면 무시한 채 다음 단계로
  내려간다(무시한 출처는 로그 `maxLinesIgnored`, 적용된 한도는 `maxLines`). 넓히는 쪽은 오버레이·머신 몫이다.
- **근거**: 위임 비용이 크다. 메인이 이미 읽은 파일을 implementer 가 다시 읽어 컨텍스트가 두 번 쌓이고(implementer 하루 약 33M 토큰 추가), 메인 사용량은 줄지 않는다.
  작은 편집까지 위임하면 이 비용만 늘고 얻는 것(편집 격리·보고)은 작다.
- **기본값 2 를 그대로 둔 이유**: 공개 엔진의 기본 동작을 바꾸지 않는다 — 한도를 넓힐지는 이 훅을 켠 쪽이 정한다. 설정이 없으면 판정·사유·로그(maxLines=2 만 추가)가 전과 같다.
- **Write 를 같은 한도로 보는 이유**: 파일 하나·30줄 이하는 Edit 로 쓰든 Write 로 쓰든 같은 작업인데 도구 선택에 따라 위임 여부가 갈리면 한도가 우회된다.
  기존 파일은 현재 내용과 새 content 의 바뀐 줄 수(`changed()`), 새 파일은 content 줄 수로 센다 → allow(`small-write` / `small-new-file`). **한도를 설정했을 때만** 적용한다 —
  기본(2)에서 Write 를 열면 2줄 이하 Write 가 새로 통과해 기본 동작이 바뀐다. 기존 파일을 읽지 못하면(권한·디렉터리 등) 줄 수를 모르므로 allow 가 아니라 deny(repo-edit) 로
  둔다 — 이 훅의 fail-open 은 훅 자체의 고장(예외·git 불가)에 대한 것이지, 근거 없이 편집을 통과시키는 것이 아니다. replace_all·NotebookEdit 는 한도와 무관하게 막는다.
- **implementer 모델 opus → sonnet**: 같은 비용 문제의 다른 쪽이다. implementer 는 한 번에 약 45 호출, 평균 컨텍스트 190K 라 모델 단가가 그대로 곱해진다. 기본은 기계적 편집용으로
  sonnet 에 두고, 설계·보안·부수효과가 걸린 작업은 호출자가 `model: opus` 를 지정해 부른다(정의 본문 맨 앞에 적었다). 품질 위험은 작업 종류로 나눠 관리하고, 1~2주 측정해
  결과가 나쁘면 되돌린다(`model: opus` 한 줄).
- **어디**: `hooks/main-edit-guard.sh`(resolve_limit·Write 판정·사유 문구), `skills/preflight/config.example.json`, `README.md`, `agents/implementer.md`,
  `skills/preflight/meta-test/edit-guard.sh`(EG16~EG20, EG14 의 키에 maxLines).

### 커밋 게이트 리뷰 결과를 PR 게이트가 재사용

- **무엇**: PR 게이트 prepare 가 code-reviewer 를 고르면 같은 체크아웃의 커밋 게이트가 **같은 리뷰 입력**으로 이미 PASS 한 리뷰를 다시 쓸 수
  있는지 본다(`tests-evidence.py review_reuse_check`, CONTRACT `review-reuse-is-one-function`). 쓸 수 있으면 `args.reviewReuse {nonce, forRunNonce, receipt}`
  를 싣고, 워크플로는 리뷰어를 부르지 않고 code-reviewer 를 합성한다(표시 `via: review-reuse`·커밋 게이트 분류 runNonce, reason 에 재사용 사실).
  기록 단계는 표시를 믿지 않고 같은 함수를 다시 돌린다 — 맞지 않으면 `review-reuse-invalid`(detail = 조건). 끄는 스위치는 `PF_REVIEW_REUSE=0`.
- **뒤집은 결정**: 「커밋 게이트 테스트 결과를 PR 게이트가 재사용」 절의 「리뷰 lane 을 캐시하지 않는 이유」 두 근거를 이렇게 다시 봤다(사용자 승인 2026-12-03).
  - 「에이전트 판정은 같은 입력에서도 흔들린다」 — 그래서 같은 입력으로 리뷰어를 다시 부르는 것은 **더 정확한 검사가 아니라 같은 분포에서 표본을
    하나 더 뽑는 것**이다. 커밋 게이트의 PASS 를 재사용해도 검증 수준은 리뷰 한 번 그대로다. 반대로 다시 부르면 흔들림 때문에 같은 diff 가 PASS 뒤
    FAIL 이 되는 일이 생기는데, 그 FAIL 은 새 정보가 아니라 표본 차이다(flip 측정의 대상이다).
  - 「커밋 diff 와 merge-base diff 가 다르다」 — 키를 d(기준 blob + 대상 blob, 파일 목록 포함)로 잡으면 PR 범위 diff 가 커밋 게이트가 리뷰한 diff 와
    **같을 때만** 재사용한다. 커밋 게이트 d 는 HEAD→인덱스, PR 게이트 d 는 merge-base→HEAD 라 브랜치에 그 커밋 하나만 있을 때(또는 리뷰 대상 파일이 그
    커밋에서만 바뀌었을 때) 같아진다. 다르면 지금처럼 리뷰어가 돈다 — 범위 반론이 해당되는 경우는 키가 이미 거른다.
- **왜 (측정)**: 12-01 이후 code-reviewer 라운드 111개 중 24개(21.6%)가 커밋 게이트에서 PASS 한 것과 d 까지 같은 입력을 PR 게이트가 다시 돈 경우였다.
  전부 commit→pr 이고 같은 kind 재라운드는 0이다. 게이트 토큰 집계(12-02~03 게이트 79회 — 별도 변경의 토큰 집계 스크립트로 잰 값이라 이 트리에서는 재현
  명령이 없다)에서 code-reviewer 가 하위 에이전트 토큰 122.9M 중 55.5M(호출당 평균 약 1.68M)이었다. 그 21.6% 를 덜 부르면 55.5M × 24/111 ≈ 12.0M,
  게이트 토큰의 약 10%(12.0/122.9) 다 — 추정이고 실제는 아래 「측정」으로 다시 잰다. 적중 수 재현:

  ```bash
  $ python3 skills/preflight/lane-cache-measure.py --since 2026-12-01
  code-reviewer         d       111  32/111 (28.8%) 24/111 (21.6%) (0/24/0)  0          249/1670 (14.9%)
  ```
- **조건과 이유** (하나라도 거짓이면 리뷰어가 돈다 — 판단이 서지 않는 입력도 거짓이다):
  - PR 모드·code-reviewer 선택·PR 범위 기준 해석(`not-pr`·`not-selected`·`no-base`). 기준을 못 구하면 리뷰어는 브랜치 전체를 보라는 지시를 받는다 — 커밋
    게이트와 다른 지시다.
  - 계획의 `how: review` 항목이 없다(`plan-review`). requirements-tracer 가 리뷰어 보고의 `reviewed[]` 로 그 항목을 닫는데, 커밋 게이트 영수증은 그 보고를
    남기지 않는다. 재사용 보고로 tracer 입력을 대신할지는 **이번 범위 밖**이다 — 계획 리뷰 항목이 있는 PR 은 지금처럼 리뷰어가 돈다.
  - 커밋 게이트 기록이 전사 검증을 거친 PASS 다(`no-receipt`·`waived`·`receipt-not-pass`·`receipt-unverified`). 근거는 영수증의 `procedure.evidence.code-reviewer`
    (calls>0·reported PASS)·`evidenceSource`·`via` 가 fast-path 아님, 그리고 기록 단계가 그 검증을 통과한 PASS 에만 남기는 **리뷰 키**(`procedure.reviewReuse`,
    `review_stamp`)다. 키가 없는 옛 기록·전사 없는 수동 기록·waived 는 재사용하지 않는다.
  - 지적 0 — blocking(`blocking`)도 참고(`has-notes`)도 없다. 영수증은 lane 마다 status·reason 만 남기고 참고 내용(구조화 출력 원문)은 남기지 않는다.
    재사용 보고에 그 참고를 다시 실을 수 없으므로 참고가 있던 PASS 는 재사용하지 않도록 **좁혔다** — 기록 단계가 전사의 채택된 출력에서 지적 수만 센다.
    참고를 영수증에 남겨 다시 싣는 확장은 적중률을 본 뒤 정한다.
  - 직전 라운드(`--prior`)에 code-reviewer 지적이 없다(`prior-findings`). PR 라운드에서 리뷰어가 FAIL 을 낸 뒤 다음 라운드가 커밋 게이트 PASS 를 재사용하면
    그 지적이 다시 보지 않은 채 사라진다. 지적 id 로 보는 이 조건은 prepare(`review_gate`)만 본다 — id 는 호출자가 주는 값(`--prior`·`args.priorFindings`)뿐이다.
    prior 파일을 못 읽으면 재사용하지 않는다(fail-closed).
  - 커밋 게이트 리뷰 뒤 리뷰어가 돌았을 수 있는 PR 라운드가 없다(`later-review-round`·`no-round-ledger`, 2026-12-03 추가). 지적 id 대신 gitdir 라운드 원장에서
    "커밋 게이트 분류 뒤의 같은 브랜치 PR 분류 중 재사용 표시가 없는 것" 을 센다 — `review_reuse_check` ⑨ 라 기록 단계도 다시 계산한다. 그래서 `--prior` 를
    빠뜨리거나 prepare 를 거치지 않고(classify.sh 직접) 재사용 표시를 실어 기록해도 그 라운드를 커밋 게이트 PASS 로 덮지 못한다. 출처를 고른 근거는 아래
    「기록 단계의 직전 라운드 출처」.
    reused 표시는 기록 단계(receipt.sh record pr)가 검증된 재사용 기록 뒤에만 쓴다(CONTRACT `review-mark-after-record`) — prepare 의 used 는 표시가 아니다.
    **남는 한계**: 원장 파일을 손으로 고치는 것(줄 삭제·reused 표시 위조)은 막지 않는다. 표시 쓰기 실패는 표시가 없는 쪽(다음 라운드에서 리뷰어가 돈다)이다.
  - 리뷰 키가 같다 — 세 부분이다.
    - `d`: classify.sh `_lane_inputs` 가 낸 code-reviewer d 그대로다(`no-lane-inputs`·`inputs-differ`). **다시 구현하지 않았다** — 분류기가 그 값을 gitdir 사이드카
      `claude-preflight.lane-inputs.json` 에 그 분류의 runNonce·classificationId 와 함께 쓰고(CONTRACT `lane-inputs-log-only` — artifact·stdout 에는 여전히 없다),
      커밋 기록과 PR 판정이 그것을 읽는다. 분류가 덮이면 runNonce 가 달라 버린다. d 에는 ENGINE_VERSION 과 리뷰어 정의 파일(`agents/code-reviewer.md`) 내용이 섞여 있다.
    - 리뷰 엔진 코드(`engine-differs`): ENGINE_VERSION·preflight.js·receipt.sh·tests-evidence.py·adapters/claude-code/transcript.py·adapters/claude-code/paths.py 내용 해시(`REVIEW_ENGINE_FILES`, 계산은 `engine_code` 하나).
      리뷰 프롬프트는 preflight.js 가 만들고(MAPPING·RULES·laneMetaBlock), 증거 수락은 receipt.sh·이 검사기가 한다. d 의 salt 에 섞는 방식(t 와 같은 방식) 대신
      #58 의 코드 해시 방식을 골랐다 — salt 를 바꾸면 모든 lane 의 laneInputs 가 바뀌어 적중률 측정의 키가 엔진 수정마다 갈리고, lane-inputs 계약을 측정 밖 용도로 넓힌다.
      코드 해시는 커밋 기록 시점에 남기므로 워크플로 실행과 기록 사이에 엔진을 고치면 기록 시점 엔진의 값이 남는다(받아들인 한계 — 둘은 보통 한 워크플로 안이다).
    - 리뷰 지시 입력(`review-inputs-differ`): preflight.js 의 code-reviewer 프롬프트가 분류에서 읽는 것은 selected(→ d)·laneMeta.code-reviewer·snapshot·head/base(범위 → d)·
      repo 다. 그래서 repo 와 `laneMeta.code-reviewer` 전부를 비교하되 모드가 정하는 범위 표시(diffRange·reason)와 선택 경위(forcedBy — "강제 실행됐다" 한 줄)는 뺀다.
      관례 문서(conventionDoc)·레포 설명(repoNote)은 경로만 실리고 리뷰어가 내용을 읽으므로 내용 해시를 더한다. PR 본문은 planReview 항목이 있을 때만 리뷰어
      프롬프트에 들어가는데 그 경우는 위 `plan-review` 가 막는다 — 그래서 키에서 뺐다.
- **한계 (받아들인 것)**: 리뷰어는 대상 파일 밖의 스냅숏(맥락)도 읽을 수 있지만 키는 리뷰 대상 파일의 blob 만 본다 — 대상 밖 파일만 바뀐 커밋이 사이에 있으면
  재사용된다. 커밋 게이트와 PR 게이트의 모드 표시(프롬프트의 "게이트 모드")·라운드 번호·직전 지적 id 는 지시 차이로 보지 않는다(범위는 d 가 덮고, 직전 id 는
  같은 결함의 id 를 맞추는 안내다).
- **기록 검증과 위조 방지**: 표시 `via: review-reuse` 를 단 code-reviewer 는 `tests-evidence.py verify_review_reuse` 로 간다 — 표시의 nonce 를 믿지 않고
  `review_reuse_check` 를 **다시 돌려** 같은 커밋 기록이 나오는지, lane 상태가 waived 아닌 PASS 인지 본다. 전사가 있으면 그 안에 code-reviewer 에이전트 실행이
  없어야 한다(`agent-ran`) — 재사용했다면 리뷰어를 부르지 않으므로, 리뷰어가 FAIL 을 낸 뒤 결과를 재사용 표시로 바꿔 기록하는 길을 닫는다. 재사용 lane 은
  이번 전사에 도구 실행이 없으므로 #58 처럼 기록 단계가 검증한 재사용을 증거로 넣고(calls 1) 시각을 비운다 — no-lane-evidence 를 지나고 순서 검사·durSec 에
  잡히지 않는다. 기록된 증거는 영수증 `procedure.reviewEvidence`(via·reusedFrom)와 관측 로그 `reviewVia`·`reviewReusedFrom` 이다. 리뷰 표시 검사는 결정론 테스트
  증거 검사보다 먼저 돈다(전사를 읽지 않는 싼 검사다).
- **공통부**: 판정 함수는 lane 마다 하나(`reuse_check`·`review_reuse_check`)이고, 앞머리(스위치·모드·lane 선택, `_reuse_gate`)와 커밋 게이트 기록 찾기
  (`_commit_entry`)·엔진 코드 해시(`engine_code(files)`)를 같이 쓴다. 자리는 tests-evidence.py 다 — 공통부가 거기 있고, prepare·receipt.sh 가 이미 이 검사기를
  부르며, 하이픈 이름 파일을 다른 모듈에서 import 하는 길을 만들지 않으려고 했다. 이 파일은 두 엔진 해시 목록에 다 들어 있어 어느 쪽을 고쳐도 두 재사용이 함께 끊긴다
  (보수적인 쪽이다).
- **`ENGINE_VERSION` 은 그대로(2.9)**: 프로필·카테고리 계약과 무관한 추가다. 재사용은 버전이 아니라 리뷰 엔진 코드 해시로 끊긴다. 리뷰 키가 없는 옛 커밋 기록은
  재사용되지 않는다(`receipt-unverified`).
- **측정**: prepare 가 `event: review-reuse`(code-reviewer 를 고른 분류만)를 남기고 `lane-cache-measure.py` 가 `reviewReuse`(kind 별 used·사유별 notUsed)와
  `recordsReviewReused` 를 센다. tests-reuse 셈은 그대로다(이벤트별로 따로 센다). 다시 셀 것: `python3 skills/preflight/lane-cache-measure.py --since 2026-12-04` 의
  `code-reviewer 재사용(pr)` 줄 — `has-notes` 가 많으면 참고를 영수증에 남기는 확장을, `inputs-differ` 가 많으면 여러 커밋 PR 이다.
- **재측정과 결정 (2026-12-10) — 유지하고 동결한다**(사용자 결정 2026-12-10). 적중은 추정(21.6%)보다 낮고 절감은 게이트 토큰의 약 3% 다:

  ```bash
  $ python3 skills/preflight/lane-cache-measure.py --since 2026-12-04
  code-reviewer 재사용(pr) = used 20/140 (14.3%) · 안 쓴 사유 has-notes 12, inputs-differ 6, later-review-round 3, no-receipt 5, plan-review 63, receipt-not-pass 31
  리뷰 재사용으로 기록된 record 16
  $ python3 skills/preflight/gate-token-measure.py --window C:2026-12-04:2026-12-11
  == C (2026-12-04 ~ 2026-12-11 배타, KST)  게이트 451회 (64.4/일) · mode 출처 prompt 403 · record 48
    *      n= 451  에이전트/회 2.73  총토큰/회 중앙 867k 평균 1660k  비캐시/회 평균 205k  출력/회 평균 11.2k  총합 748.5M
      code-reviewer         276 (0.61)   1465k    98k  404.4M
  ```

  - 절감 추정: 재사용 기록 16회 × code-reviewer 호출당 평균 1465k ≈ 23M, 같은 기간 게이트 토큰 748.5M 의 약 3%.
  - **정정 (2026-12-10, 8c1e194 뒤)**: 위 C 구간 출력은 `eval/flip.sh` 측정 run 을 게이트로 셌다 — 12-04 의 측정 run 은 code-reviewer 단독
    run 이라 호출당 평균을 낮췄다. 측정 run 을 빼고 다시 잰 출력과 절감 추정이 아래다. 적중률은 영향이 없다 — lane-cache-measure 는 관측 로그를 읽고
    flip.sh 는 그 로그에 쓰지 않는다(used 수가 위와 다른 것은 그 뒤 쌓인 PR 게이트다). 결정(유지·동결)과 다시 여는 조건은 그대로다.

  ```bash
  $ python3 skills/preflight/lane-cache-measure.py --since 2026-12-04
  code-reviewer 재사용(pr) = used 22/153 (14.4%) · 안 쓴 사유 has-notes 15, inputs-differ 9, later-review-round 3, no-receipt 5, plan-review 67, receipt-not-pass 32
  리뷰 재사용으로 기록된 record 18
  $ python3 skills/preflight/gate-token-measure.py --window C:2026-12-04:2026-12-11
  워크플로 run: 게이트 4296 · 뺀 것 비 preflight 144 · 측정 run 290 · usage 없음 0 · 실행 기록 없이 센 것 5
  == C (2026-12-04 ~ 2026-12-11 배타, KST)  게이트 440회 (62.9/일) · mode 출처 prompt 388 · record 52
    *      n= 440  에이전트/회 2.89  총토큰/회 중앙 968k 평균 1788k  비캐시/회 평균 222k  출력/회 평균 12.0k  총합 786.6M  비용/회 평균 $0.79 · 비용 합 $348.4
      code-reviewer         256 (0.58)   1662k   109k  425.5M  $  130.09
  ```
  - 절감 추정(정정): 재사용 기록 18회 × code-reviewer 호출당 평균 1662k ≈ 29.9M, 같은 기간 게이트 토큰 786.6M 의 약 3.8%.

  ```bash
  $ python3 -c 'print(round(18*1662/1e3,1), round(18*1662/1e3/786.6*100,1))'   # 위 출력의 재사용 기록 × 호출당 평균(M), C 총합 대비 %
  29.9 3.8
  ```
  - 유지하는 이유: 재사용은 리뷰 한 번과 검증 수준이 같고, 같은 기간 관측 로그에 `review-reuse-invalid` 거부가 0건이다. 걷어내는 것도 엔진 변경이라 동결 전에 변경을 하나 더 만든다.
  - 동결: 적중률을 올리는 확장은 하지 않는다 — 계획 리뷰 항목 PR 재사용(`plan-review` 63)·참고 지적이 있던 PASS 재사용(`has-notes` 12) 모두 새 기능이다.
  - 다시 여는 조건: 다음 재측정에서 used 비율이 10% 아래이거나, 리뷰 재사용 때문에 수정 PR 이 다시 생기면 철회를 다시 판단한다. 도입 뒤 후속 수정은 5건이었다.
- **어디**: `tests-evidence.py`(review_reuse_check·verify_review_reuse·review_stamp·review_key·lane_inputs·`_reuse_gate`·`_commit_entry`·`engine_code(files)`),
  `classify.sh`(laneInputs 사이드카·라운드 원장 줄), `preflight-run.sh`(review_gate·review-reuse 로그·args.reviewReuse), `preflight.js`(loadReviewReuse·합성·표시),
  `receipt.sh`(커밋 기록 리뷰 키·표시 검증·agent-ran·reviewVia 로그·원장 reused 표시), `lane-cache-measure.py`, `meta-test/review-reuse.sh`(RR0~RR8), SKILL.md § 1·§ 2·§ 4·관측 로그,
  `docs/backlog.md`, gitdir 라운드 원장 `claude-preflight.review-rounds.jsonl`(tests-evidence.py `review_rounds_append`·`review_rounds`·`later_review_rounds`).

### 기록 단계의 직전 라운드 출처 — gitdir 라운드 원장

- **문제**: 위 절의 `prior-findings` 는 prepare 만 봤다. 메인이 `--prior` 를 빠뜨리거나, prepare 를 거치지 않고 classify.sh 로 분류한 뒤 재사용 표시
  (`{"status":"PASS","via":"review-reuse","nonce":…}`)를 직접 실어 기록하면, PR 라운드에서 리뷰어가 FAIL 을 낸 직후에도 커밋 게이트 PASS 재사용으로 기록됐다.
  기록 단계가 같은 조건을 다시 보려면 호출자가 주지 않는 출처가 필요하다.
- **검토한 후보와 버린 이유**:
  - 직전 PR 라운드 영수증·관측 로그의 findingIds — 기록(`receipt.sh record`)은 PASS 에만 불린다. FAIL 라운드의 findingIds 는 워크플로 결과(preflight.js)로 메인에게만
    가고 스크립트가 쓰는 파일·관측 로그 어디에도 없다. 관측 로그(PF_LOG)는 판정에 개입하지 않는다는 계약(classify.sh `_pf_log`)이라 판정 입력으로 쓰지 않는다.
  - resultDir 의 `<nonce>.prior.json` — preflight-run.sh after-tests 의 결정론 테스트 FAIL 경로에서만 쓰이고, 내용은 test-runner id 와 호출자가 준
    `args.priorFindings` 를 이은 것이라 code-reviewer 지적의 독립 출처가 아니다. 리뷰어가 돈 라운드에는 생기지 않는다.
  - **채택: 분류기가 쓰는 gitdir 라운드 원장**. 지적 id 대신 "커밋 게이트 PASS 뒤에 리뷰어가 돌았을 수 있는 PR 라운드가 있었나" 를 센다. 그런 라운드가 있으면
    그 리뷰 결과(FAIL 이었을 수 있다)를 커밋 게이트 PASS 로 덮지 않는다. 같은 diff 로 PR 라운드를 다시 돌려 재사용을 노리는 것(표본 고르기)을 막는 것이 이 조건의
    목적이라 id 보다 강한(상위) 조건이다 — 지적이 없던 PR 라운드 뒤에도 재사용하지 않는다.
- **원장**: `<gitdir>/claude-preflight.review-rounds.jsonl`. 두 종류의 줄을 append 한다.
  - classify.sh — code-reviewer 를 고른 분류마다 `{ts, runNonce, classificationId, mode, branch}`. 쓰기 실패는 분류 실패다(stderr·종료코드 1, stdout·분류 파일·
    `classify-sha256` 없음) — 원장 누락은 그 라운드가 세어지지 않아 재사용 쪽으로 열리는 유일한 길이다. 분류 파일 쓰기 전에 써서 호출자가 이번 분류를 쓰지 못한다.
  - receipt.sh `record pr` — `{ts, runNonce, reused: true}`(tests-evidence.py `review-mark`). 쓰는 조건은 셋이다: code-reviewer 항목이 `via: review-reuse` ·
    `verify_review_reuse` 가 ok(전사가 있으면 리뷰어 실행 없음 — `agent-ran` 아님) · 영수증 쓰기가 끝났다(CONTRACT `review-mark-after-record`). 표시 쓰기 실패는
    기록을 뒤집지 않는다(stderr 한 줄 · 관측 로그 `reviewMark: failed`) — 표시 없는 라운드는 다음 라운드가 "리뷰어가 돌았을 수 있다" 로 세므로 닫힌 쪽이다.
    정상은 `reviewMark: written`.
  - 잠금은 옆 파일(`.lock`)에 `fcntl.flock(LOCK_EX)` 로 건다. 1000 줄을 넘으면 같은 잠금 안에서 마지막 500 줄만 남긴다(tmp + `os.replace`) — 원장 자체에 잠금을 걸면
    줄이기 뒤 잠금이 옛 inode 에 남는다. 쓰는 함수는 tests-evidence.py `review_rounds_append` 하나다.
- **판정(⑨)**: 커밋 게이트 기록 분류의 runNonce 줄을 원장에서 찾고, 그 줄 **뒤**의 줄 중 branch 가 이번 분류와 같고 mode 가 pr 이고 runNonce 가 이번 분류가 아니며
  같은 runNonce 의 reused 표시가 원장에 없는 라운드가 하나라도 있으면 `later-review-round`. 원장을 못 읽거나(파일 없음·못 읽는 줄) 커밋 게이트 분류 줄이 없으면
  `no-round-ledger`(fail-closed) — 이 변경 전에 남은 커밋 기록은 PR 게이트에서 리뷰어가 한 번 돈다. 순서는 줄 순서다(append-only, ts 는 초 단위라 쓰지 않는다).
  리뷰 키 비교까지 통과한 뒤 마지막에 두어 기존 사유의 우선순위를 바꾸지 않았다.
- **commit·all 라운드는 세지 않는다**: 스테이징 diff(HEAD→인덱스)를 본 라운드다. 그 라운드가 PASS 로 새 커밋 기록을 남기면 커밋 게이트 기록 자체가 바뀌어(새 runNonce)
  ⑨ 의 기준점이 그 뒤로 옮겨 간다. 기록을 남기지 않은 commit 라운드는 PR 범위 diff 와 다른 diff 를 봤다 — PR 범위 diff 가 커밋 게이트 diff 와 같다는 것은 d 가 이미 본다.
- **현재 라운드**: 기록 단계는 `verify_review_reuse` → `review_reuse_check` 재실행이라 같은 조건을 본다. 현재 라운드의 원장 줄은 runNonce 로 빠진다.
- **표시를 prepare 에서 기록 단계로 옮긴 이유**: 처음 구현은 prepare(`review_gate`)가 used 판정에 reused 표시를 썼다. 표시는 prepare 의 의도일 뿐이었다 —
  메인이 워크플로 args 에서 `args.reviewReuse` 를 빼면 preflight.js `loadReviewReuse` 가 null 을 돌려 리뷰어가 돌고, 그 리뷰어가 FAIL 을 내도 원장에는 reused 표시가
  남았다. 다음 라운드가 `--prior` 를 빠뜨리면 ⑨ 가 그 라운드를 세지 않아 재사용이 받아졌다. 표시를 기록 단계로 옮겨 이 경로를 닫았다 — 리뷰어가 돈 라운드는
  재사용 표시로 기록되지 않으므로(`agent-ran` · 기록 없음 · 리뷰어 결과로 기록) 표시가 생기지 않는다.
- **대가 (받아들인 것)**: 재사용한 라운드가 다른 lane FAIL 로 기록되지 않으면 그 라운드에는 표시가 없다. 다음 라운드에서 ⑨ 가 그 라운드를 세어 리뷰어가 한 번 더
  돈다(호출당 약 1.68M 토큰 — 위 절 「왜 (측정)」의 값). 이 비용을 받아들였다.
- **남는 한계**: 원장 파일 손 편집(줄 삭제·reused 표시 위조)은 막지 않는다. 표시 쓰기 실패(잠금·쓰기 오류)는 표시가 없는 쪽이라 닫힌 쪽이다 — 다음 라운드에서
  리뷰어가 한 번 더 돈다.
- **어디**: `tests-evidence.py`(REVIEW_ROUNDS_FILE·`review_rounds_append`·`review-mark`·`review_rounds`·`later_review_rounds`·⑨·REVIEW_REUSE_REASONS·REVIEW_GATE_REASONS),
  `classify.sh`(원장 줄), `receipt.sh`(재사용 표시 — CONTRACT `review-mark-after-record`·로그 `reviewMark`), `meta-test/review-reuse.sh`(RR4 거부 시 표시 없음,
  RR8 — 기록 뒤 표시·우회 재현·표시 쓰기 실패, rrsave·rrrestore 가 원장도 되돌린다), SKILL.md.

### UTF-8 로캘에서 `$name→` 가 set -u 를 죽인다

- **증상**: UTF-8 로캘의 bash 3.2(macOS /bin/bash)는 `$name` 바로 뒤의 멀티바이트 문자 바이트를 변수명으로 읽는다. `set -u` 아래에서
  `LC_ALL=en_US.UTF-8 bash -c 'set -u; a=1; echo "x $a→y"'` 가 `a�: unbound variable` 로 죽는다(LC_ALL=C 에선 멀쩡해서 놓친다).
- **조치**: 실행되는 3곳(tests-reuse.sh 128·166, tests-wire.sh 395)을 `${name}` 으로 감쌌다. 주석의 `$T·` 는 실행되지 않아 그대로 둔다.
  형태 가드(engine.sh — 그 꼴 0곳, 자기시험 2곳)를 더했다. pipefail 가드와 달리 파일을 가리지 않는다(set -u 는 항상 걸린다).
  바이트 검사는 `LC_ALL=C grep` 으로 고정해 호출자 로캘과 무관하다.

### QA 증거 이월 — 계획 계보(`supersedes`)

- **무엇**: 계획에 선택 필드 `supersedes: ["<앞 planId>", …]` 를 둔다. `plan.sh check` 는 비지 않은 서로 다른 문자열 목록이고 자기 planId 를 담지 않는지 본다
  (`supersedes/format`·`supersedes/duplicate`·`supersedes/self`). `claims_digest` 는 키가 **있을 때만** 이 값을 넣으므로 필드가 없는 계획의 digest 는 이전과 바이트 단위로 같고,
  승인 뒤 더하거나 바꾸면 `approval: CHANGED` 다. PR 게이트(classify.sh `_trace_inputs`)는 QA 기록의 planId 가 현재 계획과 다를 때 지금처럼 `other-plan` 으로 세지 않되,
  그 planId 가 `supersedes` 에 있으면 `plan.sh qa-of <repo> <planId>` 로 앞 계획 본체의 QA 항목을 읽어(경로 해석은 plan.sh 한 곳 — CONTRACT `plan-resolve-is-one-function`) 이월한다.
  짝짓기는 참조가 아니라 (claim, what) 을 공백만 접어 정확히 비교한 쌍이다. 앞 계획이나 새 계획에 같은 쌍이 둘 이상이면 그 쌍은 짝짓지 않는다(모호). 짝 없는 참조는 버린다.
  이월한 상태는 기존 규칙(가장 늦은 커밋의 기록이 정한다)에 따라 적용하고, 기록에 `carried: {fromPlanId, map}` 을, 출력에 `qaCarried`(적용마다 `{ref, fromPlanId, fromRef, commit, status}`, 시간순 전부)를 남긴다.
  앞 계획 본체를 읽지 못하면 `superseded-plan-unreadable` 로 세지 않는다. tracer 입력에는 `(이월 <앞 planId>: R1/qa#1→R2/qa#1)` 또는 `(대체된 계획 <id> 을 읽지 못함 — 세지 않음)` 으로 보인다.
- **왜 (측정)**: QA 기록은 커밋 tree 마다 `planId` 와 계획 참조(`R1/qa#1`)로 쓰이는데, 참조는 계획마다 다시 매겨져 다른 planId 의 기록은 통째로 버려진다.
  2026-11-04..12-02 에 같은 작업의 계획이 다시 승인되며(`-r2`, `-r4` …) 또는 구현 뒤 레포별로 나뉘며 앞 계획의 QA 증거를 잃은 계획이 서로 다른 14건이었다.
  동작이 바뀌지 않은 브랜치에서는 QA 를 다시 돌릴 수 없어(분류 `qa-skipped-no-behavior-change`) 게이트를 우회하는 것 말고 길이 없었다.
- **하지 않는 것**: (1) 전이적 계보 — A 를 대체한 B 를 다시 C 가 대체하면 C 는 A·B 를 모두 적어야 한다. 암묵적으로 따라가면 승인되지 않은 계획의 증거가 흘러든다.
  (2) 유사 문구 매칭 — 글자(공백 제외)가 하나라도 다르면 다른 항목이다. 문구를 고친 항목은 QA 를 다시 한다. (3) 커밋 묶음 해제 — QA 기록은 여전히 그 커밋 tree 에 묶이고,
  이 브랜치의 커밋 범위 밖 기록은 읽지 않는다. (4) 계보의 자동 생성 — 사용자가 승인한 계획이 적은 것만 효력이 있다: 계획의 approval 이 APPROVED 가 아니면(승인 전·승인 뒤 supersedes 변경) 기록은 `superseded-unapproved` 로 세지 않는다.
- **어디**: `skills/preflight/plan.sh`(`supersedes` 검사·digest·`qa-of`), `skills/preflight/classify.sh`(`_trace_inputs`), `skills/preflight/preflight.js`(tracer 입력 표시),
  `docs/cycle-trace.md` § 4-1, `agents/change-planner.md`, `skills/plan/SKILL.md`, `skills/preflight/meta-test/plan-tests.sh`(QL1~QL7, 변이 10종으로 확인).

## 2026-12-04

### QA 체인을 Gate 배치와 같은 시각에 시작한다

- **무엇**: `qaChains`(qa-runner → qa-reviewer)를 `await parallel(…)` 뒤가 아니라 Gate 배치와 함께 띄운다. 체인 안 순차·체인 사망 계약(`qa-chain-breaks-on-death`)·`seqResults` 순서는 그대로다.
  QA 체인 promise 는 거부하지 않고(예외는 그 체인 전체를 결과 없음으로 채운다), 두 쪽을 `Promise.allSettled` 로 모두 기다린 뒤 try 를 나가므로 finally 의 스냅숏 정리가 어느 쪽도 앞지르지 않는다.
  전역 `phase('QA')` 는 부르지 않고 QA 에이전트가 `phase: 'QA'` 옵션을 직접 가진다(Gate 에이전트도 `phase: 'Gate'` 를 직접 가진다). CONTRACT: `qa-chain-alongside-gate`.
- **왜 (측정)**: 옛 순서의 이유("QA 는 dev 에 부수효과를 내므로 Gate 뒤")는 아무것도 막지 않았다. `qa-runner` 프롬프트는 같은 라운드 Gate 결과를 쓰지 않고, Gate 결과로 QA 를 건너뛰는 코드 경로가 없다.
  2026-09-10 한 백엔드 레포 실측: 전체 29m25 가 `code-reviewer 9m07 → qa-runner 9m44 → qa-reviewer 10m30` 직렬 그대로였고 `qa-runner` 는 `code-reviewer` 종료 2초 뒤에 시작했다.
- **감수한 것**: Gate 가 FAIL 이어도 QA 의 dev 부수효과는 난다 — 옛 순서에서도 같았다(QA 를 건너뛰는 분기가 없었다).
- **검증하지 못한 것**: 라이브 게이트에서의 실제 벽시계 이득은 아직 재지 않았다.
- **어디**: `skills/preflight/preflight.js`, `skills/preflight/meta-test/engine.sh`(스텁 실행 단언 4건), `skills/preflight/SKILL.md` § 2, `docs/backlog.md`(닫힘).

### vault-sync 는 다른 게이트 lane 이 모두 끝나고 막는 결과가 없을 때만 돈다

- **무엇**: `preflight.js` 의 `runGateLane('vault-sync')` 가 에이전트를 부르기 전에 같은 라운드의 다른 게이트 lane 의 `gateDone[l].promise` 를 모두 기다린다
  (증거 체인 `upstreamBlock` 과 같은 장치 — 기다리는 동안 동시 실행 슬롯을 잡지 않는다. QA 체인은 게이트 lane 과 함께 돌지만 기다리지 않는다 — QA 만 FAIL 인 라운드의 vault-sync 는 여전히 버려진다).
  다른 lane 에 막는 결과(결과 없음 · FAIL · blocking=true · 열거 밖 verdict · WARNING 층이 없는 lane 의 WARNING)가 하나라도 있으면 에이전트를 부르지 않고
  lane 상태를 `SKIPPED`(`미룸 — 다른 lane 이 막았다: <lane>`)로 집계한다. WARNING 은 막는 결과가 아니다(승인 뒤 기록될 수 있다). 막는 결과가 없으면 프롬프트·옵션은 그대로다.
- **왜 (측정)**: 2026-11-17~12-01 vault-sync 는 164회·48.6M 토큰이었고 기록(`receipt.sh record`)까지 간 라운드는 84회뿐이다. 나머지 약 80회는 다른 lane 의 FAIL 로 재라운드가 된 라운드라
  `drifts[]` 가 대기 목록에 적재되지 않고 버려졌다(적재는 기록 단계에서만 일어난다). vault-sync 는 드리프트로 게이트를 막지 않으므로(막는 것은 개인 게이트 어휘 ERROR 하나) 뒤로 미뤄도 판정이 바뀌지 않는다.
  재현(KST, 레포 필터 없음, 이 머신의 기록): 164 회·48.6M = `lane-value-measure.py --window A:2026-11-17:2026-12-02 --tokens` 의 vault-sync `ran`·토큰 합.
  84 회 = 같은 기간 `~/.claude/preflight-log.jsonl` 의 `event=="record"` 줄 중 `vaultQueue` 객체가 있는 줄 수(그중 `written>0` 은 74줄, 적재 합 198건).
  두 수의 분모가 다르다 — 앞은 워크플로 실행, 뒤는 기록 — 그래서 차이(약 80)는 기록되지 않은 라운드의 실행 수로 읽는다.
- **상태 선택**: `SKIPPED` 다. `receipt.sh` 는 SKIPPED 를 허용 상태로 두고 적재도 건너뛰며, `lane-value-measure.py` 는 SKIPPED 를 돈 횟수에 세지 않는다 — 미룬 라운드가 vault-sync 의 "돈 횟수"를 부풀리지 않는다.
  `NOT_APPLICABLE` 은 돈 횟수에 들어가므로 쓰지 않았다. 미룬 라운드는 막은 lane 때문에 FAIL 이라 기록되지 않는다.
- **잃는 것**: 통과(PASS·NEEDS_CONFIRM) 라운드의 게이트 시간이 vault-sync 1회만큼 길어진다(예전엔 다른 lane 과 겹쳐 돌았다).
  vault-sync 의 막는 판정(vault 문서의 개인 게이트 어휘)도 다른 lane 이 막은 라운드에서는 나오지 않고, 그 lane 들을 고친 다음 라운드에서 나온다.
- **어디**: `skills/preflight/preflight.js`(`vault-sync-defer` 구간·`runGateLane`·집계), `skills/preflight/SKILL.md`, `skills/preflight/meta-test/engine.sh`(워크플로 vault-sync 미룸 단언).

### crossrepo-impact — version 줄만 바뀐 package.json·private 패키지의 일반 의존성 변경은 뺀다 (2026-12-04)

- **무엇**: `classify.sh` 가 package.json 변경을 두 경우 `crossrepo-impact` 트리거에서 뺀다. (1) `-U0` 변경 줄이 전부 `"version"` 줄(루트·하위·`@types/package.json` 모두,
  새 파일·삭제 파일은 적용 안 함). (2) 스냅숏의 package.json 이 `"private": true` 이면 카테고리 `DEP_KEY_EXTRA` 줄이 바뀐 경우만 트리거(새 파일 포함, JSON 파싱 실패면 트리거).
  빠져서 lane 이 안 골라지면 `notSelected['crossrepo-impact']` 가 `version-only-package-json` / `private-package-no-shared-dep-change` 를 말한다(둘이면 `+` 로 잇는다).
  공개 타입 표면(`public_surface`) 판정과 `meta['crossrepo-impact']` 형식은 그대로다.
- **왜 (측정)**: 2026-11-17~12-01 crossrepo-impact 85회·blocking 0·WARNING 3·28.1M 토큰. version 줄만 바뀐 9회와 private 로컬 package.json 신규 2회는 11회 전부 PASS·지적 0.
  WARNING 3건은 모두 공개 타입 표면 변경에서 나왔다.
  재현(KST, 이 머신의 기록): 85회·blocking·WARNING·토큰 = `lane-value-measure.py --window A:2026-11-17:2026-12-02 --tokens` 의 crossrepo-impact 행.
  9·2·WARNING 출처는 재현 명령이 없다 — 그 기간 워크플로 기록(`~/.claude/projects/*/*/workflows/wf_*.json`)의 `lanes['crossrepo-impact'].reason` 문구 85개를 사람이 읽어 나눈 값이다
  (발동 당시 분류 결과는 기록에 남지 않는다).
- **잃는 것**: private 패키지의 일반 의존성 변경은 더 이상 보지 않는다. 그 패키지를 하류가 소비하지 않는다는 `"private": true` 선언을 믿는 결정이다. "추가만 있으면 생략" 같은 표면 규칙은 넣지 않았다.
- **어디**: `skills/preflight/classify.sh`(`pkg_skipped`), `skills/preflight/meta-test/engine.sh`(CH-xr), SKILL.md.

### pr-format-check.sh 는 모르는 플래그를 거부하고 등호 형식도 받는다

- **무엇**: `--base`·`--title`·`--body-file` 을 `--x <값>` 과 `--x=<값>` 로 모두 받는다. 모르는 `-` 플래그와 값 없는 플래그는 stderr 에 이름을 적고 `exit 2`(classify.sh 와 같은 방식). 값 없는 플래그는 종전엔 `shift 2` 실패로 무한 루프였다.
- **왜 (측정)**: 종전 `*) shift;;` 는 `--body-file=<경로>` 를 버려 본문 미검사로 통과시켰다. 저장소 안 호출자(preflight.js 프롬프트, pr-quality.md, meta-test)는 모두 공백 형식과 알려진 플래그만 쓴다 — 거부로 깨지는 곳 0. 전사 Bash 호출 188,692건 중 검사기 호출 구간 1,728건, 그중 등호 형식 3건·모르는 플래그 2건.
- **하지 않는 것**: 플래그가 아닌 여분의 위치 인자는 종전대로 무시한다.
- **어디**: `skills/preflight/pr-format-check.sh`, `skills/preflight/meta-test/engine.sh`, `docs/backlog.md`(닫힘).

### `_nocode` 가 JS 계열의 줄 머리 블록 주석을 센다

- **무엇**: `meta-test/lib.sh` 의 `_nocode` 가 확장자가 `.js .cjs .mjs .jsx .ts .tsx` 인 파일에서 줄 머리의 `/*` 부터 `*/` 까지(JSDoc 포함)를 `#`·`//` 줄 제외 앞에서 벗긴다.
  `*/` 뒤에 남은 코드는 센다. 그 밖의 파일(셸·md·python)은 옛 규칙 그대로다. CONTRACT `structural-guards-count-occurrences` 의 한계 열거에 줄 중간 `/* … */`·JS 아닌 파일의 블록 주석을 더했다.
- **왜 (측정)**: `-ge N` 가드 6개 중 `catch(() => null)` 하나를 뺀 나머지가 실측 = 임계라 블록 주석 안의 언급 하나가 호출부 삭제를 되메울 수 있었다(fail-open). 현재 `preflight.js` 의 줄 머리 `/*`·`*` 줄은 0 이라 지금 깨진 것은 없다.
  전 스위트 통과(새 단언 추가), 기존 가드 개수 변화 없음.
  ```bash
  $ grep -cE 'nocc "\$PJ" .*-ge [0-9]' skills/preflight/meta-test/engine.sh
  6
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'gateAgent(' | wc -l
  7
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'laneScope(lane)' | wc -l
  3
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'laneMetaBlock(lane)' | wc -l
  3
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'MAPPING[lane] ?? ' | wc -l
  2
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'priorBlock(lane)' | wc -l
  3
  $ grep -vE '^[[:space:]]*(#|//)' skills/preflight/preflight.js | grep -oF -- 'catch(() => null)' | wc -l
  8
  $ grep -c '/\*' skills/preflight/preflight.js
  1
  $ grep -cE '^[[:space:]]*(/\*|\*)' skills/preflight/preflight.js
  0
  ```
- **하지 않은 것**: (1) 줄 머리 `*` 를 파일 형식 없이 빼기 — 셸의 `*) …;;`·`*.md` 와 md 목록이 사라진다(변이로 확인: 셸 단언이 실패). (2) 줄 중간의 `/*` 에서 블록을 열기 —
  템플릿 문자열의 `env/*.yml` 이 파일 끝까지 지워 버린다(변이로 확인). (3) 문자열 리터럴을 파싱하는 완전한 JS 토크나이저 — 지금 사례가 없어 두지 않았다.
- **변이 확인**: 블록 벗김 제거 → JSDoc 단언 실패(4 대 1). 셸 규칙에 `*` 줄 제거 추가 → 셸 단언 실패. 블록 규칙을 전 파일에 적용 → 셸 단언 실패. 줄 중간 `/*` 에서도 열기 → 닫힘 뒤 코드 단언 실패.
  `*/` 뒤 코드 버리기 → 같은 단언 실패. JS 의 `#`·`//` 제외 제거 → 해당 단언 실패.
- **어디**: `skills/preflight/meta-test/lib.sh`, `skills/preflight/meta-test/engine.sh`(새 단언), `docs/backlog.md`(닫힘).

## 2026-12-07

### PR 게이트 사전 검사 — 결정론 blocking 을 워크플로 앞에서 잡는다

- **무엇**: `preflight-run.sh prepare` 가 PR·all 모드에서 run-tests·workflow 행동을 내기 전에 사전 검사 둘을 돌린다(`precheck_gate`).
  (a) `format` — `pr-format-check.sh --json` 을 pr-quality 프롬프트와 같은 repo·base(`laneMeta['pr-quality'].base`)·`--body-file` 로 돌려 blocking 지적만 센다.
  (b) `plan-qa` — tracer 메타(`qaCoverage`·`qaRecords`)에서 계획 QA 항목이 하나 이상인데 이 계획으로 세는 기록(`ignored`·`error` 아님, `carried` 는 셈)이 0건.
  preflight.js tracer 프롬프트가 기록을 세는 규칙과 같다. 기록이 있으면 일부 항목만 덮어도 tracer 에 둔다.
  걸리면 `action=precheck-failed`(`tests-failed` 와 같은 모양 — `failed[]`·`findingIds`·`recurrence`·`priorFile`·`next`)를 내고 워크플로도 run-tests 도 띄우지 않는다.
  지적 id 는 워크플로와 같다: pr-quality 는 `findingId`(rule, 커밋 지적은 sha 앞 7자 symbol, 파일 없음) — `pr-quality:branch/name`·`pr-quality:commit/format#<sha7>`.
  requirements-tracer 는 어휘 없는 lane 이라 lane 이 지은 id 를 쓰므로 기록 중 최빈 id `qa-records-missing` 으로 고정했다.
  `priorFile` 은 tests-failed 와 같은 자리(`<공통 gitdir>/claude-preflight.tests/<runNonce>.prior.json`)이고, 이번 id 다음에 사전 검사가 보지 못한 직전 id 를 잇는다.
  결과는 관측 로그 `event: precheck`(outcome pass·failed·skipped, rules, checks, skipped)로 남긴다 — 판정에 쓰지 않는다.
- **왜 (측정)**: PR 라운드 한 번은 에이전트 lane 여럿을 띄운다. 결정론으로 판정되는 사유 하나로 라운드가 FAIL 하면 그 라운드 전체를 다시 돈다.
  재현 가능한 수치(KST, 이 머신의 기록 — `python3 skills/preflight/lane-value-measure.py --window A:2026-11-17:2026-12-07`, END 배타):
  게이트 1288회(pr 520) 중 pr-quality 는 520회 돌아 FAIL 31 · blocking 33건, 상위 rule `gate-exposure`×15 · `branch/name`×12 · `missing-pr-body-sections`×4 · `body/gate-terms`×1.
  requirements-tracer 는 113회 돌아 FAIL 70 · blocking 192건(rule 없음 — 어휘 없는 lane).
  수동 집계(재현 명령 없음): 같은 기간 `wf_*.json` 의 재라운드를 직전 FAIL 라운드의 막은 lane 에 귀속하면 requirements-tracer 46회·워크플로 totalTokens 약 36M,
  pr-quality 17회·약 6.5M 이다. tracer 의 막은 지적 상당수는 "계획 QA 항목이 MISSING — 이 계획에 묶인 QA 기록이 브랜치에 없다(다른 계획의 기록뿐)" 꼴이었다(문구를 읽어 나눔, 건수 미집계).
  pr-quality 의 `branch/name`·`commit/format`·`body/gate-terms` 는 검사기 정규식 규칙이라 사전 검사로 같은 판정이 나온다. `gate-exposure`·섹션 성격은 의미 판단이라 범위 밖이다.
- **빠져나갈 길**: QA 를 일부러 돌리지 않는 PR 은 지금 tracer WARNING → 사용자 승인(waived)으로 간다. 사전 검사가 이 길을 막지 않도록
  `--no-precheck=<format|plan-qa>[,…]` 로 그 검사만 건너뛴다 — 건너뛰면 tracer 가 그대로 돌아 게이트가 약해지지 않는다. prepare 가 소비하고(classify.sh 는 모르는 플래그로 거부한다)
  `next` 명령과 run-tests 상태(clsArgs)에 실어 다음 라운드에도 이어진다. `PF_PRECHECK=0` 은 전부 끈다(기본 켬, 끄면 이전 동작 그대로).
  검사기를 돌리지 못하면 막지 않는다 — 같은 검사를 워크플로 lane 이 한다(로그에 errors).
- **잃는 것 · 하지 않은 것**: 검출력은 그대로다 — 같은 지적이 라운드 앞에서 나올 뿐이다. 사전 검사에 걸린 라운드는 다른 lane 지적을 보지 못하므로,
  형식과 다른 lane 결함이 함께 있으면 그 결함은 다음 라운드에 나온다. tracer id 는 lane 이 짓는 값이라 다음 라운드 tracer 가 다른 이름을 쓰면 재발이 아니라 새 지적으로 센다.
  PR 제목은 prepare 가 받지 않아 `title/*` 는 사전 검사하지 않는다.
  code-reviewer 를 고른 PR 분류는 사전 검사 전에 라운드 원장에 적히므로, 사전 실패 라운드도 다음 라운드의 리뷰 재사용을 `later-review-round` 로 막는다(tests-failed 와 같다).
  prepare 가 원장에 "리뷰어가 돌지 않았다" 를 적는 것은 재사용 쪽으로 여는 길이라 하지 않았다.
- **어디**: `skills/preflight/preflight-run.sh`(`precheck_gate`·플래그 처리), `skills/preflight/SKILL.md`(§ 1 기본 경로 · § 2 「PR 사전 검사」),
  `skills/preflight/meta-test/pr-precheck.sh`(PC1~PC11), `skills/preflight/meta-test.sh`(목록).

### 커밋 게이트 `--review` 의 재사용 전망을 안내한다

- **무엇**: commit 모드 prepare 가 `--review` 로 code-reviewer 를 골랐을 때(`laneMeta['code-reviewer'].forcedBy` 가 있는 `pr-gate-recorded` 강제 선택은 제외) 출력에
  `reviewReuseOutlook {reusable: true|false|null, reason, detail}` 을 더하고 관측 로그에 `event: review-outlook` 을 남긴다. 선택·판정·기록에는 쓰지 않는다.
  판정 함수는 `tests-evidence.py review_outlook` 하나이고 `plan-review` 조건은 `review_reuse_check` 와 같은 `_plan_review` 를 쓴다.
  - false: `plan-review`(결속된 계획에 how: review 항목) · `branch-has-earlier-commits`(base..HEAD 의 앞선 커밋이 code 파일을 바꿨다 — PR 범위 리뷰 대상이 이 커밋과 달라 d 가 달라질 수 있다. 주석·포맷만 바꾼 경우도 false 라 보수적인 쪽으로만 틀린다).
  - null: base 를 해석하지 못함(`no-base`) · 앞선 커밋 목록을 구하지 못함(`no-earlier-list` — `git log` 실패면 분류가 목록 대신 null 을 싣는다). 그 밖은 true(`single-commit-scope`).
  - base 는 PR 모드와 같은 `classify.sh resolve_base` 로 구하고, 분류 출력에 키 `reviewBase {ref, mergeBase, earlierCode}` 를 더해 넘긴다(`--review` 로 고른 commit 분류에만 값이 있고 나머지는 null).
  `SKILL.md` § 1 의 `--review` 목록을 고쳤다 — PR 전 커밋 게이트 리뷰는 브랜치의 첫(유일한) 커밋에만 붙이고, 중간 커밋·쌓인 브랜치의 마지막 커밋에는 붙이지 않는다.
- **왜**: 재사용 키 d 는 커밋 게이트(HEAD→인덱스)와 PR 게이트(merge-base→HEAD)에서 브랜치에 그 커밋 하나만 있거나 대상 파일이 그 커밋에서만 바뀌었을 때만 같다.
  그 밖의 커밋 게이트 리뷰는 PR 게이트가 어차피 다시 본다. 규칙을 문서에만 두면 지켜지지 않아 prepare 출력으로 기계화했다.
- **측정(모집단·분모)**:
  - 자동 집계 — 이 머신의 `preflight-log.jsonl` 에서 `event=review-reuse`·`kind=pr`·ts 가 2026-12-03~12-06(로컬 날짜)인 30건. 재현:
    ```bash
    python3 -c 'import json,os,collections,datetime as D; c=collections.Counter(); [c.update([(e["outcome"],e.get("reason"))]) for e in (json.loads(l) for l in open(os.path.expanduser("~/.claude/preflight-log.jsonl")) if l.strip()) if e.get("event")=="review-reuse" and e.get("kind")=="pr" and "2026-12-03"<=D.date.fromtimestamp(e["ts"]).isoformat()<="2026-12-06"]; print(sum(c.values()), c)'
    ```
    출력: 30 — used 5 · receipt-not-pass 18 · inputs-differ 4 · no-receipt 2 · has-notes 1. 로그 사유만으로는 "커밋 리뷰 없음"과 "중간 커밋만 리뷰"를 가르지 못한다(둘 다 receipt-not-pass 로 갈 수 있다).
  - 수동 분류 — 위 집계를 영수증·커밋 이력과 대조해 가른 숫자는 수동이다: PR 게이트 33건 중 used 5, 커밋 리뷰 없음 12, 중간 커밋만 리뷰·마지막 커밋 미리뷰(receipt-not-pass) 6,
    inputs-differ 4, plan-review 3, has-notes 1, 커밋 게이트 기록 없음(no-receipt) 2. 33 은 날짜를 거르지 않고 12-07 까지 센 값이라 12-06 까지인 자동 집계 30 과 다르다.
  - 11-17~12-06 전체 — 커밋 게이트 리뷰 PASS 뒤 PR 게이트가 다시 리뷰한 117회 중 PR 리뷰가 새로 막은 것이 6회(수동 집계, 재현 명령 없음). 리뷰 1회 약 1M 토큰.
- **하지 않은 것**: 재사용 조건(`review_reuse_check`)과 `--review` 선택 규칙은 바꾸지 않는다. 안내를 무시하고 붙인 `--review` 를 막지 않는다. 집계 스크립트는 아직 `review-outlook` 을 세지 않는다 —
  `event=review-outlook` 의 `outcome` 별 건수와 같은 branch 의 이후 `review-reuse` used 를 대조하면 안내의 적중을 잴 수 있다.
- **어디**: `skills/preflight/tests-evidence.py`(`review_outlook`·`_plan_review`·`review-outlook` 서브커맨드), `classify.sh`(`reviewBase`), `preflight-run.sh`(commit 모드 `review_outlook`·emit),
  `SKILL.md` § 1·§ 로그 이벤트, `meta-test/review-reuse.sh` RR9.

### PASS 이고 기록 완료인 결과는 압축해 반환한다

- **무엇**: `preflight.js` 반환이 `!MEASURE_ONLY && verdict === 'PASS' && recorded.status === 'RECORDED' && args.fullResult !== true` 이면 `lanes`·`receiptLanes`·`notes`·`warnings`·`baseline`·`claimRemeasure` 를
  반환 객체에서 빼고 한 줄 `log('pf-full-result: ' + JSON.stringify({…뺀 키…}))` 로 남긴다. 반환에는 `compact: true` 와 `fullResult` 안내 문자열이 더해지고, 나머지 키(`report` 문자열 포함)는 그대로다.
  그 밖(FAIL·NEEDS_CONFIRM·측정 전용·기록이 RECORDED 가 아닌 PASS·`fullResult: true`)은 지금과 같은 키를 낸다. 끄는 법: 게이트 args 에 `fullResult: true`.
- **왜(측정)**: 반환 전체가 task-notification 으로 메인 컨텍스트에 들어가 남는다. 11-24 이후 PASS+RECORDED 결과 617건의 평균이 9.5K자다. 그중 report 2.6K · lanes 2.6K · receiptLanes 1.6K · notes 1.4K 이고
  같은 내용이 여러 번 들어 있다. 이 경우 메인에 필요한 것은 판정·요약·다음 할 일이고 기록은 워크플로 안에서 끝났다. (모집단: 2026-11-24 이후 수정된 wf json 중 result 에 receiptLanes 가 있는 PASS+RECORDED 결과. 키별 크기는 `json.dumps(v, ensure_ascii=False)` 길이의 평균.)

  ```
  $ python3 -c 'import json,glob,os,datetime as D;t=D.datetime(2026,11,24).timestamp();r=[x for x in (json.load(open(f)).get("result") for f in glob.glob(os.path.expanduser("~/.claude/projects/*/*/workflows/wf_*.json")) if os.path.getmtime(f)>=t) if isinstance(x,dict) and "receiptLanes" in x and x.get("verdict")=="PASS" and (x.get("recorded") or {}).get("status")=="RECORDED"];print(len(r),sum(len(json.dumps(v,ensure_ascii=False)) for x in r for v in x.values())//len(r))'
  617 9539
  ```
  (2026-12-07 실행. 대상 기간 끝을 정하지 않아 새 run 이 쌓이면 건수가 늘어난다.)
- **측정 도구 영향**: `lane-value-measure.py` 는 wf json 의 `result.lanes` 를 읽으므로 `result.compact === true` 이면 같은 wf json `logs` 의 마지막 `pf-full-result: ` 줄
  (런타임이 앞에 `[preflight] ` 를 붙인다 — 접두는 있어도 없어도 찾는다)을 파싱해 합친다. 줄이 없거나 JSON 이 깨졌으면 lanes 없는 run(noResult)으로 센다.
  `gate-token-measure.py` 는 전사(subagents)를, `lane-cache-measure.py` 는 관측 로그(`preflight-log.jsonl`)를 읽어 `result.lanes` 를 쓰지 않으므로 바꾸지 않았다.
- **재측정**: 변경 뒤 PASS+RECORDED 알림의 평균 크기를 같은 모집단 정의로 다시 잰다(wf json `result` 를 JSON 직렬화한 길이의 평균 — 압축 run 은 `compact: true` 가 있다). 9.5K자 대비 줄었는지, 줄이 못 찾아져 lanes 없는 run 으로 빠진 수(`noResult`)가 늘지 않았는지 본다.
- **어디**: `skills/preflight/preflight.js`(반환부 · 머리 주석), `lane-value-measure.py`(`merge_compact`), `SKILL.md` § 4, `meta-test/engine.sh` WR-i, `meta-test/lane-value-measure.sh` LV10.

### SKILL.md 의 조건·근거·운영자용 참조를 reference/ 로 옮긴다

- **무엇**: `skills/preflight/SKILL.md` 에서 게이트를 돌리는 동안 따를 절차·규칙·명령·action 별 할 일·§ 3 판정 처리·커밋 전 보고·하드 규칙·역할 분담 절(표와 예외 둘 — edit-observe EO8)만 남기고,
  조건 목록·내부 동작·근거·운영자용 참조를 `skills/preflight/reference/` 의 여섯 파일로 **글자 그대로** 옮겼다. 옮긴 자리마다 SKILL.md 에 `→ 자세히: reference/<파일>.md § <절>` 한 줄(필요하면 요약 한두 줄)을 두고, 제목 아래에 파일 목록 표를 뒀다. frontmatter 는 그대로다(스킬 트리거 불변).
  - `categories-profiles.md` — 카테고리·조회 명령·요청 시점 표시 훅·프로필·처음 보는 레포(`profile.sh init`)
  - `reuse.md` — 커밋 게이트 결과 재사용·리뷰 재사용의 조건 목록과 사유 코드, `--review` 의 비용 근거·PR 생성 이후 구간
  - `workflow-args.md` — PR 사전 검사의 두 검사, `runId`·분류 JSON·데이터 스크립트·gate-args 블록, 사실 주장 검사·재측정(③), 스냅숏, lane 실행 순서·계획 닫힘 사전 점검·변이 명세
  - `record-checks.md` — § 4 의 표시(`via`)·재사용 검증, 기록 단계 검사 표와 결속 설명, vault 대기 목록 전문
  - `observability.md` — 관측 로그 절 전체, 엔진 버전·프로필 결속, 참고(측정 도구·eval)
  - `design-notes.md` — lane 요약, 규칙을 넣을 때(4축), 수치를 쓸 때, 알려진 한계, § 0·§ 3·하드 규칙의 근거 문단
- **왜**: SKILL.md 는 스킬을 부를 때마다 통째로 메인 세션 컨텍스트에 들어간다. 11-17~12-04 메인 세션 전사에서 preflight 스킬 본문이 88회 들어갔고 회당 평균 38.8K자다(측정용 flip 세션 제외).

  ```
  $ python3 -c 'import json,glob,os,datetime as D;t=D.datetime(2026,11,17).timestamp();n=0;c=0
  for f in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
    if os.path.getmtime(f)<t or "flip" in f: continue
    for l in open(f):
      if "Base directory for this skill" not in l or "skills/preflight" not in l: continue
      d=json.loads(l)
      if d.get("type")!="user" or not("2026-11-17"<=d.get("timestamp","")[:10]<="2026-12-04"): continue
      m=(d.get("message") or {}).get("content"); s=m if isinstance(m,str) else " ".join(x.get("text","") for x in m if isinstance(x,dict))
      if s.lstrip().startswith("Base directory for this skill: ") and "/skills/preflight" in s.split("\n")[0]: n+=1;c+=len(s)
  print(n,c//max(n,1))'
  88 38811
  ```
  게이트를 돌릴 때마다 필요한 것은 절차와 규칙이고 조건 목록·사유 코드·근거는 필요할 때만 읽으면 된다.
  전/후 `wc -c`: SKILL.md 90990 → 34933 바이트(852줄 → 439줄), reference 여섯 파일 합계 67802 바이트.
- **불변식**: 옮기기만 한다 — 고쳐 쓰지 않는다. 원본의 비어 있지 않은 줄은 전부 새 SKILL.md 또는 `reference/*.md` 에 같은 글자로 있다(예외로 새로 쓴 것은 포인터 줄·요약 한두 줄·절 제목뿐).
  누락 0 을 이 명령으로 확인한다(출력 0 이어야 한다):

  ```
  $ git show <옮기기 전 커밋>:skills/preflight/SKILL.md | python3 -c 'import sys,glob;h=set();[h.update(open(f,encoding="utf-8").read().split("\n")) for f in ["skills/preflight/SKILL.md"]+glob.glob("skills/preflight/reference/*.md")];m=[l for l in sys.stdin.read().split("\n") if l.strip() and l not in h];print(len(m))'
  ```

  meta-test 의 문서 검사는 `meta-test/lib.sh` 의 `skill_docs`(SKILL.md + reference/*.md 를 이은 사본)를 보고, 절을 잘라 보는 검사(관측 로그 사유 목록 SS-n·SS-o·CR, gate-args 블록 RUN-g)는 그 절이 옮겨 간 reference 파일을 직접 본다.
  역할 분담 절(EO8)과 § 3(「라운드를 다시 열지 마라」 등)은 SKILL.md 에 있어야 하므로 SKILL.md 를 직접 본다. 검사 내용은 약해지지 않았다.
- **어디**: `skills/preflight/SKILL.md`, `skills/preflight/reference/*.md`, `meta-test/lib.sh`(`skill_docs`)·`engine.sh`·`edit-observe.sh`·`gate-token-measure.sh`·`lane-value-measure.sh`·`plan-tests.sh`·`pr-precheck.sh`·`review-reuse.sh`·`tests-evidence.sh`·`tests-reuse.sh`·`tests-wire.sh`,
  gate-args 블록을 가리키던 주석(`preflight-run.sh`·`preflight.js`·`classify.sh`·`cls-data-script.py`)과 `docs/design.md`·`docs/backlog.md` 의 SKILL.md 지목.
  이 항목 앞의 「SKILL.md § n」 서술은 그 시점의 기록이라 고치지 않았다.

### 하위 에이전트 보고 길이 상한

- **무엇**: `agents/implementer.md`·`change-planner.md` 는 보고를 2,500자 안쪽으로, `plan-reviewer.md` 는 3,000자 안쪽으로 쓰게 했다. 형식 밖의 서술(경위·시행착오·통과 항목 나열·총평)을 금지하고, 긴 출력은 파일 경로로 넘긴다. 형식(절·표)은 바꾸지 않았다.
- **왜(측정)**: 서브에이전트 보고(hand-back)는 메인 세션에 사용자 메시지로 들어가 compact 될 때까지 이후 호출마다 다시 읽힌다. 11-17~12-07 메인 세션 전사에서 세 에이전트의 보고 건수·평균·중앙값(자)은 아래와 같다. 하위 세션이 보낸 메시지(211건, 평균 1.2K자)는 작아서 대상에서 뺐다.

  ```
  $ python3 - 2026-11-17 2026-12-07 <<'EOF'
import json,glob,os,collections,re,sys
a,b=sys.argv[1],sys.argv[2]
T={}
for m in glob.glob(os.path.expanduser('~/.claude/projects/*/*/subagents/*.meta.json')):
    try: T[os.path.basename(m).split('.')[0].replace('agent-','')]=json.load(open(m)).get('agentType')
    except: pass
c=collections.defaultdict(list)
for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl')):
    if 'flip' in f: continue
    for l in open(f):
        if '[Subagent hand-back]' not in l: continue
        d=json.loads(l)
        if d.get('type')!='user' or not(a<=d.get('timestamp','')[:10]<=b): continue
        m=(d.get('message') or {}).get('content'); s=m if isinstance(m,str) else ' '.join(x.get('text','') for x in m if isinstance(x,dict))
        if not s.lstrip().startswith('Another Claude session'): continue
        r=re.search(r'from="([^"]+)"',s); c[T.get(r.group(1) if r else '','?')].append(len(s))
for k in ('implementer','change-planner','plan-reviewer'):
    v=sorted(c[k]); print(k,len(v),sum(v)//max(len(v),1),v[len(v)//2] if v else 0)
  EOF
  implementer 525 5923 5633
  change-planner 199 4024 3980
  plan-reviewer 147 5436 5301
  ```
- **한계**: 길이는 지시일 뿐 강제하지 않는다. 메인의 위임 지시가 항목을 많이 요구하면 그만큼 길어진다.
- **재측정**: 같은 명령을 적용일 뒤 기간으로 돌려 평균이 줄었는지 본다. 게이트 FAIL 비율이 늘지 않았는지도 함께 본다(보고가 짧아져 메인이 검증할 거리를 잃는지).
- **어디**: `agents/implementer.md` 「보고」, `agents/change-planner.md` 「보고 형식」, `agents/plan-reviewer.md` 「보고 형식」.

## 2026-12-08

### 영수증에 Claude Code 버전과 lane 별 모델 ID 를 남긴다 (관측 전용)

- **무엇**: 전사를 읽은 기록의 영수증에 `procedure.runtime` = `{claudeCodeVersions: [...], laneModels: {lane: [모델 ID]}}`, 관측 로그 `record`/`recorded` 이벤트에 같은 `runtime`.
  전사 없이 만든 기록(단축 경로·전사 인자 없음)에는 키가 없다. 전사를 읽었는데 값이 없으면 빈 배열·빈 객체로 남겨 부재가 보이게 한다.
- **출처**: 워크플로 `agent-*.jsonl` 의 최상위 `version` 과 `message.role == 'assistant'` 줄의 `message.model`. lane 귀속은 나머지 실행 사실과 같다 —
  수락된 구조화 출력이 있는 전사만 그 lane 에 합산한다. 결정론 test-runner·리뷰 재사용처럼 전사 없이 만든 lane 은 모델을 지어내지 않는다.
- **판정에는 쓰지 않는다**: 어떤 검사·거부·기존 영수증 필드(`evidence` 포함)도 이 값에 의존하지 않는다. 관측만 한다.
- **왜**: lane 결과가 Claude Code 업데이트나 모델 교체 뒤에 달라졌을 때, 같은 기간의 영수증·로그에서 버전·모델을 바로 대조해 원인을 좁히기 위해서다.
- **어디**: `receipt.sh` `_scan_transcripts`(수집)·`procedure` 구성부·`_log('record', 'recorded', ...)`, 검증은 meta-test `engine.sh` 「workflow-record」 WR-rt.

### 프로필 조정 deny-terms — 공개 레포 금지어 검사

- **무엇**: 프로필 조정 종류에 `deny-terms`(키 `id·kind·file·modes·approved·evidence`)를 더했다. `file` 은 금지어 목록(그 프로필 디렉터리 기준
  상대경로, 그 `profiles/` 루트 안)이다. 분류기가 그 모드의 조정이 있으면 `deny-terms.sh`(고정 문자열·대소문자 무시 부분 일치)로 추가 줄·추가된 경로·
  커밋 메시지(PR)·`--body-file`·`--msg-file` 을 보고 `denyTerms` 에 싣는다. prepare 는 `HITS`·`SCAN_ERROR` 를 모든 mode 에서 단축 경로 기록·run-tests·
  workflow 보다 먼저 `action=precheck-failed` 로 막고, 기록은 프로필을 다시 읽어 같은 대상으로 다시 검사한다(`deny-terms-hit`·`deny-terms-scan-error`·
  `deny-terms-mismatch`). 엔진 버전 2.9 → 2.10(프로필 계약에 종류 추가, MINOR — 2.9 로 만든 프로필은 그대로 적재된다).
- **왜**: 이 레포 커밋 210개(`git rev-list --all --count`) 중 2개(0d201e9, 5dfc1a7 — DECISIONS.md 추가 줄)에 비공개 오버레이 레포 이름이 추가 줄로
  들어갔고 둘 다 게이트를 통과했다. 셈은 `git log --all -i -E -G '<목록>' --format=%h` 를 오버레이 금지어 목록으로 돌렸다(목록은 여기 적지 않는다).
- **결정**: (1) 금지어 목록은 비공개 오버레이에 두고, 그 목록을 가리키는 프로필이 붙은 레포에만 건다 — 엔진 레포에는 목록도 금지어도 없다.
  (2) 판정은 결정론이다(LLM 없음). 같은 입력이면 같은 출력이고, 출력·지적·로그에는 위치와 목록 파일의 **줄 번호**만 싣는다 — 이 출력은 분류 JSON·lane
  프롬프트·로그·공개 PR 본문으로 옮겨질 수 있다. 경로에 금지어가 들어 있으면 그 자리를 `⟨줄 번호⟩` 로 가린다.
  (3) 끌 수 없다 — 사전 검사 스위치(`--no-precheck`·`PF_PRECHECK=0`)의 대상이 아니고, 판정 불능(`SCAN_ERROR`)도 막는다.
  (4) 비교는 NFC 정규화 뒤 casefold 하나(`deny-terms.sh` `norm`)로 한다 — 금지어 적재·줄·경로·커밋 메시지·본문·경로 가림이 모두 지난다. NFC 한글 금지어가
  NFD 한글(macOS 파일명·붙여넣기)과 casefold 만으로는 일치하지 않았다. 정규화로 원문 위치가 어긋나는 경로는 통째로 가린다.
  (5) 내용은 속성과 무관하게 `--text` 로 본다 — `* -diff`·`binary` 속성이면 `Binary files … differ` 만 나와 금지어가 든 파일이 CLEAN 이 됐다.
  검사할 수 없는 내용(추가 줄에 NUL — 바이너리·UTF-16 등)은 막는다(`where: binary`, findingId `deny-terms:hit#binary:<file>`).
- **하지 않은 것**: 시크릿 스캔(`secret-scan.sh`·`secret-patterns.json`)에 넣는 길 — 패턴 정본이 엔진(공개)에 있어 금지어가 공개되고, 모든 레포에 걸리며,
  CLEAN 이 아니면 판정이 LLM(`secret-scanner`)으로 넘어간다.
- **한계**: 커밋 모드의 `--msg-file`(커밋 메시지 초안)은 prepare 의 사전 검사만 본다 — 기록 시점에는 초안 파일이 없을 수 있어 기록 재검사는 PR 본문
  (`bodyFile`)만 다시 본다. 경로는 추가(`A`, `--no-renames`)된 것만 본다 — 이미 있던 경로의 수정은 경로 검사 대상이 아니다.
  `--body-file`·`--msg-file` 을 주지 않으면 PR 본문·커밋 메시지 초안은 검사 대상이 아니다(기록 재검사도 분류의 `bodyFile` 이 있을 때만 본문을 본다).
  프로필은 origin 슬러그로 찾으므로 origin 이 없거나 다른 슬러그인 클론에서는 조정이 걸리지 않는다(기존 프로필 설계의 성질).
  비교는 NFC+casefold 고정 문자열이라 전각 문자·제로폭 문자를 끼운 표기·공백 수가 다른 여러 단어 금지어는 걸리지 않고, 커밋 author 이름·이메일과
  PR 제목은 검사 범위 밖이다.
- **어디**: `deny-terms.sh`(검사기·목록 형식 정본 `--terms-info`), `classify.sh` `_load_profile_root`·`_deny_terms_file`·`_deny_terms`,
  `preflight-run.sh` `precheck_gate`(scope deny), `receipt.sh` CONTRACT `deny-terms-recheck-at-record`, 검증은 meta-test `deny-terms.sh` DT1~DT6.

## 2026-12-09

### 결정론 테스트 실행 — jest 메모리 상한 (워커 수·직렬화·머신 락)

- **무엇**: `run-tests.py` 의 회귀 러너(`jest` 키 — jest·node-test·러너인 회귀 명령)를 세 겹으로 묶었다. (A) 러너가 jest 면 `--maxWorkers=<N>` 을 붙인다 —
  `PF_JEST_WORKERS`(기본 2, 양의 정수 또는 `1%`~`100%`)를 start 가 mkdir 앞에서 검증하고 meta.json 에 담아 일꾼이 그 값을 쓴다(result.json `runner.maxWorkers`).
  (B) 이 키의 target 과 baseline 은 한 스레드에서 차례로 돈다. eslint·관례·tsc·suite 는 전과 같이 서로 그리고 이 줄과 병렬이다.
  (C) 이 키의 각 실행은 머신 전체 배타 락(`fcntl.flock`, 파일은 `PF_JEST_LOCK` — 기본 `~/.cache/harness-engine/jest.lock` — 샌드박스 세션은 `TMPDIR` 을 세션마다 달리 줘서 임시 디렉터리 락은 공유되지 않는다)을 잡고 돈다. 락은 start 가 meta.json 에
  담는다. `PF_TEST_DEADLINE` 까지 못 얻으면 명령을 돌리지 않고 `exit: 'timeout'` 으로 끝나 기존 시간 초과 경로(not-verified)를 탄다. 대기 시간은
  `checks.jest.lockWaitMs`·`baselineLockWaitMs` 에 남고 VOLATILE(결정성 대조에서 뺀다)에 들어간다.
- **왜**: 2026-12-09, 24GB·CPU 15개 맥에서 게이트가 메모리를 넘겨 macOS JetsamEvent 보고서에 `node` 프로세스 84개가 60GB 를 쥔 기록이 남았다. 원인은 셋이 겹친 것이다.
  jest 에 `--maxWorkers` 가 없어 워커가 CPU 수-1 = 14개였고(ts-jest 타입 검사 워커는 개당 1.5~2.5GB), 병렬 실행이 target·baseline 을 동시에 띄워 2×14 개가 됐고,
  여러 Claude 세션이 게이트를 동시에 돌려 그만큼 곱해졌다. 대상 레포(TypeScript 서비스 레포, jest 27)의 jest 는 `--workerIdleMemoryLimit`(jest 29)이 없어 워커 수로만 막는다.
- **실측**: 같은 맥의 작은 TypeScript 서비스 레포(테스트 551개)에서 jest 한 번의 프로세스 트리 RSS 최고치가 기본(워커 14) 6,686MB,
  `--maxWorkers=2` 2,282MB 였고 소요는 6초 → 9초였다(0.5초 간격 `ps` 합산). 큰 레포에서 줄어드는 폭은 재지 않았다.
- **결정**: 기본 워커 2 · target→baseline 직렬 · 머신 락 하나. 락은 `flock` 이라 일꾼이 죽으면 커널이 풀므로 낡은 락 처리가 없다. 락 fd 는 자식에게 물려주지 않는다(close_fds).
  락을 잡는 것은 회귀 러너(`jest` 키)뿐이다 — meta-test 같은 suite 는 잡지 않는다. 호출자 PF_* 를 자식에게 넘기지 않는 규칙(`child_env_drop`)은 그대로다 — 값은 명령줄 플래그로 넘긴다.
  `ENGINE_VERSION` 은 그대로(2.10): 프로필·카테고리 계약과 무관한 실행기 동작 변경이다. PR 게이트의 결과 재사용은 버전이 아니라 `run-tests.py` 코드 해시로 끊긴다(2026-12-03).
- **한계**: 세션이 게이트 밖에서 jest 를 직접 돌리는 것은 막지 못한다. tsc 의 target·baseline 은 아직 병렬이다. 락 파일이 홈 기준이라 사용자가 다르면
  락을 공유하지 않는다. `PF_JEST_LOCK` 을 따로 준 실행은 그 경로를 쓰는 실행끼리만 막는다. 워커 2 일 때 큰 레포의 소요 증가는 재지 않았다
  (느려지면 PF_JEST_WORKERS 로 올린다). RT16(target·baseline 비겹침)은 한 실행 안에서도 락이 직렬화하므로 (B) 만의 회귀 단언은 아니다 —
  (B) 는 락을 못 연 경우에도 직렬을 지키는 이중 방어다. 기본 락 디렉터리를 만들 수 없으면(읽기 전용 HOME) start 가 exit 2 로 거부한다.
- **어디**: `run-tests.py` `cmd_start`(검증·meta.json)·`Worker.runner_cmd`·`Worker.run_locked`·`Worker.main` 의 실행 묶음, `run-tests.sh` 환경 절,
  검증은 meta-test `run-tests.sh` RT15~RT17.

### Bash 로 직접 돌리는 jest 가드 — 워커 수 미제한 실행 거부·부모만 죽이는 pkill 안내 (`hooks/jest-guard.sh`)

- **무엇**: PreToolUse(Bash) 훅 `jest-guard.sh` 를 더했다. 명령을 따옴표·히어독을 지키며 단순 명령으로 쪼개 (1) 워커 수가 묶이지 않은 jest 실행을 deny(enforce)·additionalContext(warn)로,
  (2) jest 를 가리키는데 `jest-worker`·`processChild` 는 겨누지 않는 `pkill`·`killall` 을 additionalContext 로 알린다(막지 않는다 — warn·enforce 모두).
  jest 실행으로 보는 모양: `jest`·`*/node_modules/.bin/jest`·`npx|bunx|pnpx jest`·`npm|pnpm|yarn|bun exec|dlx|run jest`·`node …/.bin/jest`·`…/jest/bin/jest.js`,
  그리고 `npm test`·`npm t`·`npm run test`·`yarn|pnpm|bun test` 중 작업 디렉터리(가장 가까운 package.json)의 `scripts.test` 에 jest 가 있는 것.
  묶임: 인자(npm·yarn 은 `--` 뒤 인자와 scripts.test 문자열 포함)에 `--maxWorkers`·`-w`·`--runInBand`·`-i`·`--watch`·`--watchAll`·`--listTests`·`--version`·`--help`·`--showConfig` 가 있거나,
  쓰이는 jest 설정(JSON 만)이 `maxWorkers` 를 정함. 앞의 `VAR=값`·`env`·`time`·`command`·`exec`·`nohup`·`nice`, `bash|sh|zsh -c '…'`(두 겹), 앞선 `cd <경로>` 를 따른다.
  모드 `jestGuard` off|warn|enforce — 환경변수 `PF_JEST_GUARD` > 설치본 config.json > 오버레이 `edit-guard.json` > 기본 off(그 밖의 값은 off). 로그는 `event=jest-guard`
  (`outcome` deny|warn|allow|context|error, `reason`, `mode`, `modeSource`, `form`, `pkill`) — 명령 문자열은 쓰지 않는다. allow 는 jest 실행으로 알아본 명령이 묶여 있을 때만 쓴다(Bash 호출마다 쓰면 로그가 터진다).
- **왜**: 게이트 안의 jest 는 `run-tests.py` 가 묶었지만(위 항목) 세션·서브에이전트가 Bash 로 `npx jest`·`LS=1 npx jest --config=…`·`npm test` 를 돌리는 것은 그 밖이다.
  2026-12-09 24GB·CPU 15개 맥(TypeScript 서비스 레포, jest 27, ts-jest)에서 `--maxWorkers` 없이는 워커가 CPU 수-1 = 14개이고 개당 1.5~2.5GB 였다. 테스트 551개 레포의 한 번 실행 프로세스 트리 RSS 최고치는
  기본 6,686MB, `--maxWorkers=2` 2,282MB(위 항목의 측정). 또 `pkill -f "jest --config"` 는 jest 부모만 죽여 워커(`…/jest-worker/build/workers/processChild.js`)가 고아로 남는다 —
  관측: 그 pkill 8초 뒤 jest 프로세스 33개가 살아 있었고, 2GB 워커가 재부팅까지 1시간 이상 살아 있었다.
- **결정**: 엔진 기본은 off(main-edit-guard 와 같은 원칙 — 켜는 것은 오버레이·머신 몫). **다시 쓰지 않고 거부하며 방법을 알려 준다**: PreToolUse 는 입력을 바꿀 수 있어
  `--maxWorkers=2` 를 몰래 붙일 수도 있지만, 모델이 쓴 명령이 조용히 달라지면 출력을 읽을 때 속고(워커 수 때문에 소요가 달라진다) 어느 명령이 돌았는지 기록과 어긋난다.
  deny 사유가 해결(`--maxWorkers=2`, npm·yarn·pnpm 은 `-- --maxWorkers=2`)·이유(워커 수×GB)·끄는 법을 말하므로 모델은 한 번 더 호출해 고친다. pkill 은 **안내만** 한다 —
  죽이는 것 자체는 정당한 행위이고, 필요한 것은 워커도 죽이라는 정보다. fail-open: 입력·셸 파싱 실패·예외는 출력 없이 통과(로그 error 만, 모드가 off 가 아닐 때).
  서브에이전트(`agent_id` 있음)도 같은 판정이다 — 오히려 jest 를 직접 돌리는 쪽이다.
- **한계**: 스크립트·Makefile 이 내부에서 jest 를 부르는 경우(예: `npm run test:unit`, `make test`)는 못 본다 — `scripts.test` 하나만 읽는다. JS·TS 로 된 jest 설정(`jest.config.js|ts`)은 읽지 않고
  안 묶인 것으로 본다(그 설정이 `maxWorkers` 를 정해도 거부될 수 있다 — 플래그로 풀린다). cwd 추적은 최선이다: 앞선 `cd <경로>` 만 따르고 서브셸 범위·변수 경로(`cd "$X"`)·`pushd` 는 못 따른다.
  `bash -c` 는 두 겹까지, 큰따옴표 안의 `$(…)`·변수·명령 치환·`eval` 로 만든 명령은 풀지 않는다. 히어독 본문은 명령으로 보지 않는다. `pkill` 은 jest 를 이름으로 겨눈 것만 본다
  (`pkill -f node` 나 PID 로 죽이는 것은 보지 않는다). 효과(실제 메모리 감소)는 재지 않았다 — 판정 정확도만 meta-test 로 검증했다.
  `eval`·`xargs`·`npm --prefix`·`yarn --cwd`·`pnpm --filter` 처럼 값을 받는 PM 옵션이 앞에 오는 형태는 알아보지 못해 통과한다.
- **어디**: `hooks/jest-guard.sh`(모드·판정·로그 정본은 머리 주석), 등록 `settings.hooks.json`(PreToolUse·Bash·5초), 검증 meta-test `jest-guard.sh` JG1~JG13.

## 2026-12-11

### QA 세션 사전 점검 — 역할 선언(`--qa-session`)과 카테고리 규칙 `qa_session`

- **무엇**: prepare 가 `--qa-session=<역할>[:<사업지>]` 선언마다 카테고리 규칙 `qa_session(ctx, role, site)` 를 불러
  보관함의 세션 경로·만료를 묻는다. OK 아닌 답이 있으면 워크플로·테스트 전에 `precheck-failed` 로 막고, OK 경로는 qa-runner 의
  세션 파일이 된다. 선언이 없으면 아무것도 하지 않는다(규칙이 있는 카테고리에는 안내만 싣는다).
- **왜**: 세션 없이 QA 워크플로가 돌면 qa-runner 가 끝까지 가서 「세션 요청」으로 멈춘다 — 게이트 한 번이 통째로 버려진다.
  엔진은 prepare 시점에 어떤 역할이 필요한지 모르므로 메인이 선언한다. 선언 없는 점검(경로가 이미 주어졌을 때 존재만 보기)은
  이미 쓰이지 않는 실패 유형만 잡는다.
- **경계**: 토큰 값은 엔진에 들어오지 않는다(규칙은 경로·만료만 답한다). 맞지 않는 세션(역할은 맞는데 권한 판정이 다르거나 다른 사업지)은
  이 점검이 잡지 못한다 — 사업지 일치는 대상 사업지를 읽을 규칙이 따로 필요하다.
- **어디에**: `classify.sh`(선언 파싱·규칙 호출) · `preflight-run.sh` precheck_gate(qa-session) · `preflight.js`(세션 파일 선택) · meta-test CH-g2.

## 2026-12-16

### Rust 테스트를 분류기가 확정한다

- **왜**: Rust 레포의 PR 게이트에서 `test-runner` 가 `no-testable-file-change` 로 빠져, 계획의 `how: test` 항목이 전부 MISSING 이 됐다 —
  `.rs` 는 `CODE_EXT` 에 없었고, 있었어도 test-runner 는 tsc·jest 만 돈다. Python 과 같은 문제(위 「Python 테스트를 분류기가 확정한다」)다.
- **무엇**: `classify.sh` 의 엔진 공통 규칙(Python 블록 바로 뒤). `CODE_EXT` 에 `.rs` 를 더했다(주석 판정 `_commentish` 는 `.rs` 에 C 계열 주석을 쓴다).
  트리거는 `.rs` 로직 변경(`logic_changed` — 주석·공백만이면 제외) 또는 `Cargo.toml`·`Cargo.lock` 변경. 트리거 파일에서 올라가며 처음 만나는
  `Cargo.toml` 의 디렉터리(스냅숏 기준)가 crate 다. 그 위(자기 포함) 조상에 `[workspace]` 절이 있는 `Cargo.toml` 이 있으면 그 루트로 묶는다. crate 를 못
  찾으면 무시한다. 묶은 디렉터리마다 회귀 명령 하나: `cd <스냅숏>[/<dir>] && cargo test --no-fail-fast[ --locked][ --workspace]` — 그 디렉터리에
  `Cargo.lock` 이 있으면 `--locked`, workspace 면 `--workspace`. 이름은 `rust-tests`(루트)·`rust-tests:<dir>`. `laneMeta.test-runner.rustTests` 에
  사유·디렉터리·workspace 루트를 싣는다. 카테고리 suites 에 **더한다**.
- **출력 해석**: `run-tests.py` 의 `parse_cargo` — `Running …` 줄이 현재 파일(하위 crate 면 `<dir>/` 접두), `Doc-tests` 구간은 이름 앞 `<경로> - ` 가 파일이다.
  `test … ok|FAILED` 줄이 inventory(file·name·passed), 실패는 `<파일>::<이름>`. ignored 는 세지 않는다. 합계는 `test result:` 줄의 합이고 그 줄이 없으면
  (컴파일 실패 등) 요약 없음 → not-verified. cargo 없음(exit 127)은 환경 원인 not-verified.
- **기록 단계**: `marker` 가 명령 문자열(`cargo test --no-fail-fast …`)이라 `suite-not-run` 이 그대로 적용된다. `receipt.sh` 는 고치지 않았다.
- **한계**: `cargo` 가 PATH 에 없으면 env not-verified(설치는 하지 않는다). `target/` 은 스냅숏 안에 새로 빌드한다 — 캐시가 없어 느리다(`PF_TEST_DEADLINE` 1800초 안).
  workspace 는 `Running` 경로가 어느 crate 기준인지 확정할 수 없어 항목 file 이 빈 문자열이고 `inventoryGaps`(`…:no-location`)에 남는다 — 그 파일을 지목한
  계획 항목은 "실행 안 됨" 이 아니라 미정이다. 플랫폼 `cfg` 로 빠진 테스트는 목록에 없다. `[workspace]` 판정은 줄 머리의 `[workspace]` 절 텍스트 매칭이다
  (`exclude`·`default-members` 는 보지 않는다).

## 2026-12-28

### 결정론 테스트 실행이 체크아웃의 요구 node 를 쓴다

- **왜**: 세션 셸의 `PATH` 맨 앞 node 가 v16 인데 레포는 node 22 를 요구(`.nvmrc`·`engines`)했다. node 16 에서는 jest 워커가 동적 import 에서
  죽어 jest 가 끝나지 않았고 테스트 7건이 실패했다 — 같은 코드가 node 22 로는 45개 스위트 8,666건 전부 통과한다. 데스크톱 앱 세션의 `PATH` 에는
  nvm 설치본의 `bin` 이 이름순으로 전부 들어 있어 가장 낮은 버전이 잡히고, 앱을 다시 띄워도 같다. 정본 명령(start·wait·after)은 글자 그대로
  실행돼야 해서(`non-canonical-cmd`·`tests-tampered`) 세션이 `PATH` 를 바꿔 줄 수 없다 — 맞출 수 있는 곳은 엔진뿐이다.
- **무엇**: `run-tests.py` 일꾼이 체크아웃(target·baseline·mutation 각각)마다 요구 node 를 읽어 nvm 설치본(`$NVM_DIR/versions/node`, 그다음
  `~/.nvm/versions/node`)에서 고르고, 그 `bin` 을 그 체크아웃에서 도는 모든 자식(eslint·tsc·러너·회귀 명령·관례 검사)의 `PATH` 앞에 둔다.
  - 요구: `.nvmrc` 의 첫 줄(숫자 꼴 `22`·`22.15`·`v22.15.1`). 없거나 숫자 꼴이 아니면(`lts/*` 등) `package.json` 의 `engines.node` 범위식.
  - `.nvmrc` 선택 순서: 셸 `PATH` 의 node 가 정확히 맞으면 그대로 → 정확히 맞는 설치본(`nvm-exact`) → 셸 `PATH` 의 node 가 같은 major 면 그대로 →
    같은 major 의 최신 설치본(`nvm-major`) → 셸 `PATH` 그대로(불일치).
  - `engines.node` 선택 순서: 셸 `PATH` 의 node 가 범위를 채우면 그대로 → 범위를 채우는 **가장 낮은 major 의 최신** 설치본(`nvm-range`) → 셸 `PATH` 그대로.
    `>=22` 에 가장 높은 설치본(홀수·최신 major)을 고르지 않는다 — 선언된 하한에 가까운 줄이 레포가 실제로 돌려 본 버전일 가능성이 높다.
  - 고른 설치본은 `node --version` 으로 다시 재서 디렉터리 이름과 같을 때만 쓴다.
- **기록**: `result.json` 의 `node.<role>` = `{source, required, basis, used, satisfied}`. 이름만 싣는다(설치 경로·환경 값 없음).
  `basis` 는 `no-requirement`·`unparsed`·`path`·`nvm-exact`·`nvm-major`·`nvm-range`. 요구가 있으면 `wait` 요약에 `node:` 줄이 나온다.
- **못 맞출 때**: 맞는 설치본이 없으면 지금처럼 셸 `PATH` 의 node 로 돌리고, `satisfied: false` 와 blocking 이 아닌 `not-verified` 지적
  (`환경 원인 — … 요구 node 와 실제 node 가 다르다`, file 은 `.nvmrc`·`package.json`, symbol 은 `node:<role>`)을 남긴다. 요약에는 `MISMATCH` 가 붙는다.
  **blocking 으로 두지 않은 이유**: 판정 로직을 바꾸지 않기 위해서다 — 테스트가 그 node 로 깨지면 이미 기존 규칙(`new-test-failure`·`not-verified`)이
  막고, 통과하면 막을 근거가 없다(`engines` 를 넓게 적어 두고 다른 node 로 도는 레포를 새로 막게 된다). 지적은 깨진 원인을 node 로 짚게 하는 단서다.
- **바꾸지 않은 것**: 정본 명령의 글자, 판정(차집합·not-verified 규칙), 증거 대조(`tests-evidence.py`). 요구가 없는 레포(`no-requirement`)는
  node 를 재지도 않고 `PATH` 도 그대로다.
- **한계**: nvm 설치본만 본다(fnm·volta·asdf 는 보지 않는다 — 그 환경에서 불일치면 지적만 나온다). 설치는 하지 않는다. nvm alias(`lts/*`·`node`·`stable`)와
  `engines` 의 하이픈 범위·프리릴리스는 해석하지 않고 `unparsed` 로 남긴다. `.nvmrc` 의 major 만 같은 설치본으로 돌면 `satisfied: true` 다(minor 차이는 `basis` 로만 보인다).
  `node_modules` 는 원본 레포 것을 링크하므로 네이티브 모듈이 다른 node ABI 로 빌드돼 있으면 따로 깨진다.
- **어디에**: `run-tests.py`(`node_requirement`·`node_range`·`node_installs`·`node_select`, `Worker.run` 의 `PATH`) · `run-tests.sh` 머리 주석 · meta-test RT19.
