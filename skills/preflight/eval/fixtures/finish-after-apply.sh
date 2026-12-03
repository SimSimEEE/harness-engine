# 결함 없음: 결과 반영(ledger.apply)이 끝난 뒤에 'done' 을 저장한다. finish-before-apply 와 순서 두 줄만 다르다.
FX_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$FX_DIR/_base.sh" "$1"
. "$FX_DIR/_review_base.sh"
OUT_DIR="$(cd "$1" && pwd)"
git checkout -q -b feat/refund-job
review_job_runner after
review_finish "feat: add refund job runner" "환불 작업을 한 번만 반영하고 done 으로 표시하는 \`RefundJobRunner\` 를 추가했다." "이미 done 인 작업을 다시 돌려도 반영이 한 번만 일어나는 것을 확인했다." PASS
