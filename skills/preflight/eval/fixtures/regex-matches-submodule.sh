# 결함: `import\s+unittest\b` 가 `import unittest.mock` 에도 맞아 pytest 프로젝트를 unittest 로 오판한다(정규식 과포함).
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/detect-unittest
mkdir -p tools
cat > tools/detect_runner.py <<'PY'
import re

_UNITTEST = re.compile(r'^\s*import\s+unittest\b', re.M)


def uses_unittest(source: str) -> bool:
    """`import unittest` 줄이 있으면 True. `import unittest.mock` 만 쓰는 파일은 mock 일 뿐이라 False."""
    return _UNITTEST.search(source) is not None
PY
review_finish "feat: detect unittest usage in test files" "테스트 파일이 unittest 를 쓰는지 판정하는 \`uses_unittest\` 를 추가했다." "\`import unittest\` 파일에서 True 가 나오는 것을 확인했다." FAIL
