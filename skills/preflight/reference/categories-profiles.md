# 카테고리·프로필·처음 보는 레포 — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

## 카테고리·조회·요청 시점 표시 훅


**카테고리.** 레포 성격별 규칙은 `$P/categories/<이름>/` 와 오버레이의 `categories/<이름>/` 에 있다(오버레이 루트는
`config.json` 의 `overlayDir` 또는 `PF_OVERLAY_DIR` — 조직 전용 카테고리를 엔진 밖에 둔다). 엔진은 `shell-tool`(스냅숏에
`skills/preflight/meta-test.sh` 와 `hooks/preflight-gate.sh`: 자체 회귀 스위트)과 `generic`(기본 — 어느 카테고리에도 신호가
없을 때, 근거 `fallback`)을 싣는다. 관례 판정·QA 엔드포인트·dev 배포 안내·vault 등록 조회와 `vault-sync`·vault 문서 판정은
그 규칙을 가진 카테고리에서만 걸리고, 기본 카테고리는 공통 규칙만 걸린다. **둘 이상에 걸리면 분류하지 않고 exit 3** 이다 — stderr 에
걸린 카테고리와 근거가 나온다. 카테고리 디렉터리가 빠졌거나 선언(`categories/categories.json`)과 어긋나도 exit 3 이다.

레포의 카테고리·근거·그 카테고리의 절차 요구를 미리 보려면 조회 명령을 쓴다(읽기 전용 — 분류 파일·영수증·로그를 쓰지 않고
vault 를 fetch 하지 않는다). 판정은 classify.sh 와 같은 코드이고 입력은 commit 모드와 같다:

```bash
$P/category.sh <repo>   # → {"category", "evidence": {<이름>: [신호…]}, "procedures": [{id, text}…], "profile", "basis"}
```

**요청 시점 표시 훅.** `hooks/category-context.sh`(UserPromptSubmit)가 요청마다 이 조회 결과를 컨텍스트에 붙인다 —
`[하네스 카테고리] <레포>: <이름> (근거: …)` 와 절차 줄, 카테고리가 없으면 `없음`, 겹침이면 `겹침 — <걸린 카테고리 이름>`, 카테고리 적재 실패(같은 exit 3)면 `분류 불가 — <원인>`.
레포는 훅 입력의 `cwd` 가 속한 git 레포다. 따로 판정하지 않으므로 이 표시와 게이트가 다른 카테고리를 말하지 않는다.
git 레포가 아니거나 조회가 실패하면 아무것도 내지 않고, 언제나 exit 0 이라 요청을 막지 않는다. 다른 레포를 `git -C`
로 다루는 세션에서는 그 레포가 아니라 세션 작업 디렉터리의 카테고리가 나온다 — 대상 레포는 위 조회 명령으로 본다.
등록은 `settings.hooks.json`(install.sh 가 병합)과 플러그인 `hooks.json` 이다. 근거는 DECISIONS.md 2026-11-16.

## 프로필


**프로필.** 레포 하나에 붙는 설정은 `$P/profiles/<owner>/<repo>.json`(origin 슬러그를 소문자로 쓴 자리)이다:

```json
{"repo": "Owner/Repo", "category": "shell-tool", "engineVersion": "2.0",
 "adjustments": [{"id": "A1", "kind": "force-lane", "lane": "code-reviewer", "modes": ["commit"],
                  "approved": "YYYY-MM-DD", "evidence": "<실측 명령과 결과>"}]}
```

- `category` 는 신호 추론을 **고정**한다. 신호가 다른 카테고리이거나 아무 카테고리에도 걸리지 않으면 분류·조회가 exit 3 이고
  stderr 에 두 판정이 나온다 — 신호가 맞으면 프로필을, 프로필이 맞으면 레포를 고친다. 프로필은 카테고리 겹침을 풀지 않는다.
- `adjustments` 는 그 레포에서 승인된 규칙 조정이다. 지금 받는 종류는 `force-lane`(대상이 없어도 `code-reviewer`·`test-runner`·
  `crossrepo-impact` 를 그 모드에서 돌린다) 하나다 — 더 도는 쪽만 있다. 승인일·근거가 없으면 받지 않는다.
- test-runner 실행 방식을 고르는 키는 없다(2026-12-02 `testsMode` 를 없앴다 — `DECISIONS.md` 「에이전트 모드 스위치 제거」).
  `testsMode` 가 남은 프로필은 적재 실패(exit 3, `testsMode 는 없어진 키다`)다 — 키를 지운다.
- 프로필 파일 하나라도 형식이 틀리면 어느 레포도 분류하지 않는다(exit 3, `프로필 적재 실패`).
- 근거는 분류 출력의 `categoryBasis`·`profile`, 조회 출력의 `basis`·`profile` 에 남는다. 프로필이 없으면 지금처럼 신호로 추론한다.

## 처음 보는 레포


**처음 보는 레포.** 프로필이 없는 레포는 요청 시점 훅이 카테고리 줄 아래에 한 줄을 더 낸다 —
``프로필 없음 — 추론 카테고리 <이름>(근거: …) — 사용자가 확인하면 `/harness-profile`(이력 실측·규칙 승인 뒤 생성), 조정 없이 바로 만들려면 `bash $P/profile.sh init <레포>` ``.
origin 리모트가 없으면 프로필 키(`<owner>/<repo>`)를 정할 수 없어 안내만 하고, 카테고리 없음·겹침이면 이 줄이 없다.
**훅은 프로필을 쓰지 않는다.** 기본 경로는 생성기 스킬 `harness-profile` 이다 — 이력을 실측해 규칙 조정 후보를 보이고,
사용자가 승인한 것만 `--adjustments` 로 넘겨 아래 명령을 부른다. 조정 없이 만들 때만 사용자가 추론 카테고리를 확인한 뒤 명령을 직접 실행한다:

```bash
$P/profile.sh init <repo> [--category <이름>] [--adjustments <파일>]   # → $P/profiles/<owner>/<repo>.json
```

- 카테고리는 추론값을 쓴다. `--category` 는 확인의 명시이고, 추론과 다르면 만들지 않는다(프로필이 추론과 다르면 그 레포는 분류되지 않는다).
- 만들지 않는 경우(exit 3): origin 없음, 카테고리 없음, 겹침, `--category` 불일치, 이미 있음, `ENGINE_VERSION` 을 읽지 못함.
- 내용은 `{"repo": <origin 슬러그 원문>, "category", "engineVersion": <ENGINE_VERSION>, "adjustments": <--adjustments 파일, 없으면 []>}` 다.
  `--adjustments` 는 JSON 목록인지만 보고 항목 형식은 적재기(아래 확인)에 맡긴다 — 거부되면 쓴 파일을 지운다.
- 규칙 조정 후보를 고르는 절차는 생성기 스킬 `harness-profile` 이다 — `$P/profile-measure.sh` 가 현황 점검(`status`),
  이력 재분류로 force-lane 후보의 4축 실측(`measure`), 표(`table`), 승인 id 의 조정 항목 조립(`select`)을 한다.
  근거는 DECISIONS.md 「프로필 생성기」.
- 쓴 뒤 조회(`category.sh`)로 다시 읽어 그 레포의 프로필로 적재되는지 확인하고, 아니면 쓴 파일을 지운다.
- 파일은 자기 설치본의 `profiles/` 에 생긴다. 다른 설치본에 퍼지려면 이 레포에 커밋한다.
- 조회 출력에 `origin`(슬러그, 없으면 null)이 있다 — 훅과 이 명령이 프로필 키로 쓴다. 근거는 DECISIONS.md 「처음 보는 레포 확인 절차」.
