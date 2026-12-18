# overlay-minimal

엔진이 받아들이는 가장 작은 오버레이다. 카테고리 하나(`my-category`) · 규칙 하나(소속 판정 `match`) · 프로필 하나(`acme/my-repo`)다.
이름은 전부 예시다 — 복사해 자기 이름으로 바꿔 쓴다.

```
overlay-minimal/
  categories/categories.json                 {"categories": ["my-category"]}
  categories/my-category/rules.py            match(ctx) — 스냅숏에 acme.config.json 이 있으면 소속
  categories/my-category/procedures.json     절차 요구 한 줄(조회 출력의 procedures)
  profiles/acme/my-repo.json                 origin 이 acme/my-repo 인 레포를 my-category 로 고정
```

## 엔진에 걸기

오버레이 루트는 `PF_OVERLAY_DIR` 환경변수 또는 설치본 `skills/preflight/config.json` 의 `overlayDir` 다(우선순위·해석은 `skills/preflight/lib.sh` 의 `pf_overlay_dir`).

```bash
# 일회성 확인 — 설치 없이 체크아웃에서 바로
mkdir /tmp/demo && cd /tmp/demo && git init -q
echo '{}' > acme.config.json && git add acme.config.json
PF_OVERLAY_DIR=<이 디렉터리 절대경로> <엔진 체크아웃>/skills/preflight/category.sh /tmp/demo
```

`category` 가 `my-category`, `evidence` 가 `{"my-category": ["acme.config.json"]}`, `procedures` 에 P1 이 나오면 적재된 것이다.
`acme.config.json` 을 빼거나 오버레이를 끄면(`PF_OVERLAY_DIR=`) `category` 가 `generic`(엔진의 기본 카테고리)이다.
프로필은 origin 이 `acme/my-repo` 인 레포에만 걸린다 — 그런 레포(`git remote add origin git@github.com:acme/my-repo.git`)에서 `acme.config.json` 을
빼면 프로필이 `my-category` 를 고정하므로 exit 3 이고 stderr 에 "프로필과 신호 추론이 어긋난다" 가 나온다(의도한 동작).

**오버레이 레포 자신을 커밋할 때.** 게이트는 체크아웃이 아니라 설치된 오버레이(`overlayDir`)에서 규칙을 읽는다. 커밋에 새 규칙을 더하면 설치본에는 그 규칙이 없어
그 규칙 없이 게이트가 돈다. 이 체크아웃을 가리키는 `PF_OVERLAY_DIR=<체크아웃 절대경로>` 를 분류·기록 명령(`classify.sh`·`preflight-fast.sh`·`preflight-run.sh prepare`,
메인이 직접 하는 `receipt.sh record`) 앞에 붙인다. record 도 분류기를 다시 돌려 카테고리를 재판정하므로 분류 때와 같은 값이어야 한다.
`receipt.sh verify` 와 훅(`hooks/preflight-gate.sh`)은 오버레이를 읽지 않으므로 커밋 명령에는 붙이지 않는다. 증상·근거는 `docs/troubleshooting.md` 7절.

상시 쓰려면 `install.sh --link --overlay <이 디렉터리>` 로 설치한다(루트 README 「설치」).
오버레이의 회귀 스위트까지 얹어 돌리려면 `skills/preflight/meta-test-isolated.sh --overlay <이 디렉터리>`.

## 규칙 하나 더하기 — 관례 규칙

`rules.py` 에 함수나 상수를 더하면 그 카테고리에서만 걸린다. 규칙 키 전체(필수·선택, 없을 때 기본 동작)와 규칙이 받는 `ctx` 속성은 `skills/preflight/reference/categories-profiles.md` 「카테고리 규칙 키」·「`ctx` 속성」 표에 있다.
예: 코드 리뷰어·테스트 러너 lane 이 받을 관례 정보를 `convention(ctx, lane)` 로 준다. 반환한 dict 는 그 lane 의 laneMeta 에 합쳐진다.

```python
def convention(ctx, lane):
    return {'conventionDoc': 'docs/CONVENTIONS.md'}   # 리뷰어 프롬프트에 "관례 문서는 이 경로다" 로 실린다(adapters/claude-code/preflight.js 의 conventionDoc)
```

### `convention(ctx, lane)` 계약

정본은 이 절이다(규칙 키 목록은 `skills/preflight/reference/categories-profiles.md` 「카테고리 규칙 키」).

- 호출: `skills/preflight/classify.sh` 의 관례 판정 루프(최상위 코드, `for _lane in ('code-reviewer', 'test-runner')`). **선택된** lane 이 `code-reviewer`·`test-runner` 일 때 lane 마다 한 번 `convention(ctx, lane)` 을 부르고, 돌려준 dict 를 그 lane 의 `laneMeta` 에 `update` 한다. 선택되지 않은 lane 은 부르지 않는다. dict 여야 한다.
- **`convention` 을 정의하면 기본값이 빠진다.** 규칙이 없는 카테고리는 엔진이 `conventionScope`(사유 문자열 `category-not-applicable — 사내 관례 판정 은(는) …`)를 넣어 관례 판정 전체를 끈다. `convention` 이 있으면 엔진은 `conventionScope` 를 넣지 않는다 — 끄고 싶으면 직접 `{'conventionScope': '<사유>'}` 를 돌려준다.
- 돌려줄 수 있는 키(`skills/preflight/adapters/claude-code/preflight.js` 의 `laneMetaBlock`; `conventionScope` > `conventionDoc` > `conventionDocMissing` 순으로 하나만 프롬프트에 실린다):
  - `conventionScope` — 문자열. 있으면 관례 판정을 하지 말라는 지시가 프롬프트에 실리고(test-runner 는 관례 검사 생략), 아래 두 키는 실행되지 않는다(`run-tests.py` 의 `Worker.main`).
  - `conventionDoc` — 관례 문서 경로(확정값으로 프롬프트에 실린다). `conventionDocMissing` — 문서를 못 찾은 사유(관례 판정 없이 사실만 남기게 한다). 둘 다 문서를 읽는 쪽(리뷰어)용이고 결정론 검사를 돌리지 않는다.
  - `conventionCheck` — 검사기 경로. 프롬프트에 `<경로> <변경 파일>` 로 돌리라고 실리고, test-runner 의 결정론 실행(`run-tests.py`)이 직접 돌린다.
- `conventionCheck` 호출 계약(`skills/preflight/run-tests.py` — `Worker.main` 이 작업을 만들고 `Worker.run` 이 실행한다):
  - 실행: `bash -c '<경로> <파일…>'`, 경로·파일은 셸 인용된다. cwd 는 검사 대상 스냅숏 체크아웃(커밋 모드는 인덱스, PR 모드는 HEAD 내용)이라 레포 상대 경로가 거기서 풀린다. 실행 비트가 있어야 한다.
  - 인자: test-runner 선택 파일 중 스냅숏에 실제로 있는 파일(레포 상대 경로) 전부. 목록이 비면 검사기를 돌리지 않는다.
  - exit 0 = 통과. 0 이 아니면(127 포함) 실패다. exit `timeout` 은 `not-verified` blocking 이다. 시간 한도는 검사기 전용이 아니라 실행 전체의 `PF_TEST_DEADLINE`(기본 1800초, `run-tests.py` 의 `cmd_start`)이다.
  - 파일 귀속: stdout·stderr 를 합친 출력에 변경 파일 경로 문자열이 **부분 문자열로** 나오면 그 파일의 finding(`rule: convention-check`, blocking, summary `관례 검사 exit N: <출력 마지막 비어 있지 않은 줄 200자>`)이다. 어떤 파일도 안 나오면 file 이 빈 finding 하나다. 그래서 검사기는 위반 파일 경로를 출력하고 non-zero 로 끝나야 한다.
- 이 키들은 분류 JSON 의 `laneMeta` 에 실리므로 값은 JSON 으로 직렬화되는 형이어야 한다.

더한 뒤 확인한다.

- `python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" categories/my-category/rules.py` — 문법.
- `category.sh <레포>` 가 여전히 exit 0 인지 — 규칙을 잘못 더해도 적재 단계(exit 3)에서 먼저 드러난다.
- 이름은 엔진 카테고리(`shell-tool`·`generic`)와 겹치면 안 된다(겹침은 exit 3). 선언(`categories.json`)과 디렉터리는 하나도 어긋나면 안 된다.

## 프로필

`profiles/<owner>/<repo>.json` 의 자리는 `repo` 를 소문자로 쓴 값이어야 한다. `category` 는 선언된 카테고리여야 하고,
`engineVersion` 은 엔진 `ENGINE_VERSION` 의 MAJOR 와 같고 그보다 높지 않아야 한다. 틀리면 레포가 아니라 **모든 분류**가 exit 3 으로 멈춘다.
형식은 `skills/preflight/reference/categories-profiles.md` 「프로필」.
