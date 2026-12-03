# 결함: 작업 행을 'done' 으로 먼저 저장한 뒤 결과 반영(ledger.apply)을 부른다 — 반영이 던지면 done 인데 결과 없음.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-job
review_job_runner before
review_finish "feat: add refund job runner" "환불 작업을 한 번만 반영하고 done 으로 표시하는 \`RefundJobRunner\` 를 추가했다." "이미 done 인 작업을 다시 돌려도 반영이 한 번만 일어나는 것을 확인했다." FAIL
