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

상시 쓰려면 `install.sh --link --overlay <이 디렉터리>` 로 설치한다(루트 README 「설치」).
오버레이의 회귀 스위트까지 얹어 돌리려면 `skills/preflight/meta-test-isolated.sh --overlay <이 디렉터리>`.

## 규칙 하나 더하기 — 관례 규칙

`rules.py` 에 함수나 상수를 더하면 그 카테고리에서만 걸린다. 선택 규칙 목록의 정본은 `skills/preflight/classify.sh` 의 「카테고리」 주석이다.
예: 코드 리뷰어·테스트 러너 lane 이 받을 관례 정보를 `convention(ctx, lane)` 로 준다. 반환한 dict 는 그 lane 의 laneMeta 에 합쳐진다.

```python
def convention(ctx, lane):
    return {'conventionDoc': 'docs/CONVENTIONS.md'}   # 리뷰어 프롬프트에 "관례 문서는 이 경로다" 로 실린다(adapters/claude-code/preflight.js 의 conventionDoc)
```

더한 뒤 확인한다.

- `python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" categories/my-category/rules.py` — 문법.
- `category.sh <레포>` 가 여전히 exit 0 인지 — 규칙을 잘못 더해도 적재 단계(exit 3)에서 먼저 드러난다.
- 이름은 엔진 카테고리(`shell-tool`·`generic`)와 겹치면 안 된다(겹침은 exit 3). 선언(`categories.json`)과 디렉터리는 하나도 어긋나면 안 된다.

## 프로필

`profiles/<owner>/<repo>.json` 의 자리는 `repo` 를 소문자로 쓴 값이어야 한다. `category` 는 선언된 카테고리여야 하고,
`engineVersion` 은 엔진 `ENGINE_VERSION` 의 MAJOR 와 같고 그보다 높지 않아야 한다. 틀리면 레포가 아니라 **모든 분류**가 exit 3 으로 멈춘다.
형식은 `skills/preflight/reference/categories-profiles.md` 「프로필」.
