# lane 요약·규칙 근거·수치 규칙·알려진 한계 — preflight SKILL.md 참조

**SKILL.md 의 절차가 우선한다.** 이 파일은 SKILL.md 에서 글자 그대로 옮겨 온 조건·내부 동작·근거·운영자용 참조다 — 게이트를 돌리는 동안 따를 행동 지시는 SKILL.md 에 있다.

## lane 요약 (진실원은 `classify.sh`, 아래는 읽는 사람을 위한 요약이다)

| 변경 | lane |
|---|---|
| `src` 아래 `.ts/.tsx/.js` 로직 (주석·포맷만이면 제외) | `test-runner` |
| 게이트 자신의 레포(`shell-tool` 카테고리)에서 `hooks/`·`skills/`·`agents/` 변경 | `test-runner` + 분류기가 확정한 회귀 명령(`meta-test`·`lane-contract-check`) — lane 이 고르지 않고, 기록이 전사에서 실행을 센다(`suite-not-run`) |
| `.py` 로직 변경 (주석·공백만이면 제외) + 스냅숏에 `test_*.py`·`*_test.py` (카테고리 무관) | `test-runner` + 분류기가 확정한 Python 회귀 명령(`python-tests…` — pytest 신호(설정·`conftest.py`·구문 트리로 본 함수형/클래스형 테스트·파싱 실패)가 있으면 `python3 -B -m pytest -q -o cache_dir=$(mktemp -d) <dirs>`, 없으면 테스트 파일이 있는 디렉터리마다 `python3 -B -m unittest discover -s <dir> [-t <가장 위 패키지의 부모>] -p <패턴>`, 상위 discover 가 이미 수집하는 디렉터리는 뺀다). 카테고리 회귀 명령에 더해지고, `suite-not-run` 으로 실행을 센다. 테스트가 없으면 지금처럼 빠진다 |
| **커밋 게이트 + `--review`** | `code-reviewer` — 플래그 없으면 `no-review-flag` 로 사유만 남는다 |
| **커밋 게이트 + PR 생성 이후** | `code-reviewer` (**플래그 없이도 돈다** — 영수증의 PR 기록으로 판정, 만료 없음) |
| **PR 게이트 + code 변경** | `code-reviewer` (**플래그 없이도 돈다** — PR 생성 시점까지를 합쳐서 본다) |
| `wiki/ projects/ outputs/ areas/` 의 `.md` (`vault` 카테고리) | `vault-linter` |
| `@types/**`, `package.json` 의 version·의존성 (version 줄만 바뀐 package.json, `"private": true` 패키지의 일반 의존성 변경은 제외 — 카테고리 `DEP_KEY_EXTRA` 줄 변경은 유지) | `crossrepo-impact` |
| `@types/tsconfig.build.json` 이 전이적으로 닿는 소스 | `crossrepo-impact` |
| 무엇이 바뀌든 | `secret-scanner` — 카테고리가 `SECRET_SCAN = 'auto'` 면 결정론 스캔(`secret-scan.sh`, 패턴 정본 `secret-patterns.json`)이 `HITS`·`SENSITIVE_PATH`·`SCAN_ERROR` 일 때만 돈다(`CLEAN` 이면 `secret-scan-clean` 사유). 상수가 없거나 `'always'`, 또는 `all` 모드면 **항상**. 기록이 같은 대상을 다시 스캔해 분류와 다르면 `secret-scan-mismatch` 로 거부한다(PR 모드에서 분류 뒤 base 가 움직였으면 `secret-scan-base-moved`). 기록은 선언 카테고리의 `rules.py` 로 모드를 다시 구해, always 인데 `secret-scanner` 결과가 없거나 선언 모드와 다르면 `secret-scan-mode-mismatch` 로 거부한다. 그 앞에서 같은 대상으로 카테고리 소속을 다시 판정해 선언과 다르면 `category-mismatch` 로 거부한다 |
| PR 게이트 | `pr-quality`, (등록 조회 규칙이 있는 카테고리이고 vault 등록 레포면) `vault-sync` — **미등록이면 lane 이 아니라 기록 자체가 거부된다** (다른 카테고리는 등록 조회를 하지 않는다 — `vaultLink.status = NOT_APPLICABLE`) |
| PR 게이트 + 계획 artifact 존재 | `requirements-tracer` (계획에 `how: review` 항목이 있으면 `code-reviewer` → `requirements-tracer`, `how: test` 항목이 있으면 `test-runner` → `requirements-tracer` 순차) |
| **커밋 게이트 + `--qa`** (배포 후) | `qa-runner` → `qa-reviewer` (순차, **prod 접근 금지**). QA 의 기본 자리다 |
| PR 게이트 + code 변경 | QA 는 **강제하지 않는다** — 사유만 기록 (`qa-done-at-commit-gate` / `not-deployed-at-pr-gate`). 위 § 0 |

## 규칙을 넣을 때 — blocking 은 위반율만으로 정하지 않는다

규칙을 **넣는 것**과 **막는 것**은 다른 결정이다. 넷을 함께 본다:

| 축 | 묻는 것 |
|---|---|
| **위반율** | 지금 작업 흐름을 얼마나 막는가 — **강제 비용**의 축이지 정당성의 축이 아니다 |
| **영향도** | 위반이 실제 사고·품질 저하로 이어지는 크기 |
| **복구 비용** | 나중에 고치기 얼마나 어려운가 |
| **자동 수정 가능성** | 게이트가 즉시 해결해줄 수 있는가 |

위반율만 쓰면 **"이미 다들 지키는 규칙만 강제한다"** 는 편향이 생긴다 — 아무도 안 지켰지만
지켜야 하는 규칙이 영원히 advisory 로 남는다. 실제로 이 게이트는 이미 4축을 쓰고 있었다:
`secret-scanner` 는 위반율과 무관하게 돈다(영향도가 재앙적이고 복구 비용이 크다) — 결정론 스캔이 깨끗하다고 판정한 변경만 LLM 단계를 건너뛰고, 그 판정은 기록 단계가 다시 확인한다.
명문화된 규칙이 실무보다 좁았던 것이다.

기존 판정의 근거는 각 검사기 주석에 있다 — 예: base 브랜치는 위반 7.4%지만 정당한 예외
(릴리즈 PR·스택 PR·신규 레포 초기화)라 advisory, 커밋 언어는 영향도가 낮고 문서 저장소
위반율이 34%라 그쪽만 advisory.

## 수치를 쓸 때 — 재현 가능한 명령의 출력만 수치다

**수치 주장은 재현 가능한 명령의 출력이어야 한다. 명령을 적을 수 없으면 수치를 쓰지 마라.**

일회용 스크립트로 센 값은 수치로 쓰지 말고 **관찰로 적는다.**

| 기록 | 허용 |
|---|---|
| `convention-check.sh` 가 출력한 `400/404` | 수치로 기록 가능 — 명령을 적는다 |
| 그 자리에서 쓴 파이썬으로 센 `400/404` | **금지** — "표본에서 다수가 준수" 로 적는다 |
| "정규식 검증 결과 84% 미준수" | **금지** — 검증 명령이 명시되지 않았다 |

2026-09-09 에 정본 문서의 규칙 하나를 "84% 미준수" 라며 제거하는 변경이 커밋 게이트·PR
게이트를 모두 통과해 머지됐다. 일회용 정규식이 표기 변형 하나를 놓쳐 나온 정반대 결론이었고
(실제 400/404 준수), 잡은 것은 사람이었다. **게이트는 사실 주장을 검사하지 않는다** —
그래서 수치를 쓰는 쪽에 규칙을 건다.

## 알려진 한계 — 알고 쓰는 것과 모르고 당하는 것은 다르다

- `codeLogicChange` 는 diff 라인이 전부 주석/공백인지로 보는 **휴리스틱**이다. 불확실하면 도는 쪽으로 기운다.
- **PR 모드는 `origin/HEAD` 로 해석한 base 와의 merge-base 부터 HEAD 까지의 커밋**을 변경 집합으로 본다
  (commit 모드는 HEAD 대 인덱스). 로컬 base 브랜치가 낡아도 `origin` 기준이라 영향받지 않지만,
  `origin` 을 fetch 하지 않았으면 merge-base 가 뒤처져 변경 집합이 과대해진다. `origin/HEAD` 가 없으면
  `origin/develop|master|main` 순으로 폴백하고, 그마저 없으면 첫 커밋부터 HEAD 까지 전부를 보며
  (덜 보는 쪽이 아니라 더 보는 쪽) 사유를 분류 JSON 의 `base.error` 에 남긴다.
- 공개 타입 표면은 **로컬 상대 import 폐포**다. `paths`/`baseUrl` alias 와 패키지 import 는 따라가지 않는다.
  정확한 표면이 필요해지면 `tsc --listFiles` 로 바꾼다.
- 훅의 커밋 경로는 `indexTree` 만 대조한다. **통과 후 같은 인덱스 트리로 하는 재커밋·`--amend` 는
  같은 영수증으로 다시 통과한다** (실측: record→verify→커밋→verify→amend→verify 전부 rc=0).
  `record` 의 `stale-head` 는 이 경로를 막지 못한다 — 훅이 `record` 를 다시 거치지 않기 때문이다.
- 훅은 명령 문자열 어디에든 `git commit` 리터럴이 있으면 잡는다(echo 안이라도). 과탐이지만 fail-closed 다.
- 커밋 메시지에 `-a` 가 들어가면 스테이징 플래그로 오인해 deny 한다.
- vault 연결 판정은 `projects/@<org>/<repo>/README.md` 의 **frontmatter `repo:` 값**으로 확정한다.
  폴더명이 달라도 `repo:` 가 맞으면 등록으로 본다. origin 리모트가 없으면 `UNKNOWN` 이라 막지 않는다 —
  등록할 대상을 특정할 수 없는 것을 미등록으로 취급하면 로컬 전용 레포가 영원히 막힌다.
- `vault-sync` 는 드리프트로 PR 을 **막지 않는다** — 종류(이번 변경 / 원래 있던 / 확인 필요)와 무관하게 참고이고
  verdict 는 PASS 다. 드리프트는 아래 § vault 대기 목록에 적재된다. 예전에는 기존 드리프트가 WARNING 이라
  승인을 받아야 했는데, 기록된 실행 187건 중 126건이 그 승인이었다 — 거의 매번 넘기는 승인은 진짜 경고도
  같이 넘기게 만든다. 그 뒤 이번 변경 드리프트만 막던 단계에서는 기능 하나에 브랜치·머지·배포마다 vault 커밋이 생겼다.
  재현(출력: 실행 수 · 승인 수): `python3 -c 'import json,os;r=[json.loads(l) for l in open(os.path.expanduser("~/.claude/preflight-log.jsonl")) if l.strip()];v=[(x.get("laneDetail") or {}).get("vault-sync") for x in r if x["event"]=="record" and x["outcome"]=="recorded"];v=[d for d in v if isinstance(d,dict) and d.get("status")!="SKIPPED"];print(len(v),sum(bool(d.get("waived")) for d in v))'` (2026-10-27, 이 변경 전 기준 — 이후 기록은 승인이 0 이어야 한다)


## § 0 근거 — QA 를 커밋 게이트에서 돌리는 이유


- QA 결과가 `indexTree` 로 **커밋될 내용에 묶인다.** PR 게이트에서 돌리면 이미 커밋된 뒤라
  그 사이 워킹트리 변경을 잡지 못한다
- 지적을 fix-up 커밋이 아니라 **커밋 전 수정**으로 처리하므로 커밋이 양산되지 않는다
- 게이트 보고가 커밋 **전에** 오므로 사용자가 무엇을 담을지 검토할 수 있다

## § 3 근거 — 집합을 먼저 센다


2026-09-10 하루에 같은 부류가 **네 번** 재발했다 — 매번 지적된 한 갈래만 고쳐서다:

| 고친 것 | 놓친 갈래 |
|---|---|
| 저작권 정규식의 한 표기 | JSDoc 태그형·어순 변형 |
| `concealed-promotion` 의 `dict`+`PASS` | 문자열 형태 · `SKIPPED` · `NOT_APPLICABLE` |
| `preflight.js` 의 열거 밖 verdict | `receipt.sh` 의 같은 입력 |
| 전사 **간** 병합의 tie-break | 전사 **내** 채택의 tie-break |




실제로 마지막 사례에서 열거가 리뷰어보다 **한 곳을 더** 찾았다 — 승격 트리거가 어휘를 손으로
적어 `_RANK` 와 갈려 있었다.

## 하드 규칙 근거 — `unresolvable-dir`


  재현: `python3 -c 'import json,os;r=[json.loads(l) for l in open(os.path.expanduser("~/.claude/preflight-log.jsonl")) if l.strip()];h=[x for x in r if x["event"]=="hook" and x["outcome"]=="denied"];print(len(h),sum((x.get("reason") or "").startswith("unresolvable-dir:") for x in h))'` (2026-10-21)
