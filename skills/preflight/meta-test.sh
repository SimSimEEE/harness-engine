#!/bin/bash
# preflight meta-test — 게이트 자신을 검사한다.
#
# 대상은 **결정론적 코어**(receipt.sh, 훅)뿐이다. 에이전트 lane 은 LLM 이라 fixture 가
# flaky 하므로 회귀 게이트로 쓰지 않는다 — 그쪽은 스모크로만 본다.
# 여기 있는 케이스는 전부 2026-09-02 에 실제로 발생했거나 발생할 뻔한 것이다.
#
# 이 파일은 진입점이다. 단언은 아래 파일들에 있고, 한 셸에서 이 순서로 source 된다(상태를 이어 쓴다):
#   meta-test/lib.sh                          공용 머리 — 헬퍼·$T·공용 픽스처 레포
#   meta-test/engine.sh                       엔진 — receipt·훅·분류 공통·plan·QA 기록·스냅숏·사실 주장 검사
#   categories/<이름>/meta-test.sh            카테고리 규칙 — categories.json 의 선언 순서. 파일이 없는 카테고리는 건너뛴다
#   <오버레이>/categories/<이름>/meta-test.sh  오버레이 카테고리 규칙(lib.sh pf_overlay_dir) — 엔진 카테고리 다음, 그 선언 순서
#   meta-test/category-hook.sh                요청 시점 카테고리 표시 훅(#47)
#   meta-test/edit-observe.sh                 메인 편집 관측 훅·구현 위임 정의(#88)
#   meta-test/edit-guard.sh                   메인 세션 레포 편집 차단 훅
#   meta-test/jest-guard.sh                   Bash 로 직접 돌리는 jest 가드 훅 — 워커 수 미제한 실행·부모만 죽이는 pkill
#   meta-test/profile-init.sh                 처음 보는 레포 확인 절차(#47)
#   meta-test/profile-measure.sh              프로필 생성기 — 현황 점검·이력 실측·승인 조정 기록(#47)
#   meta-test/overlay.sh                      오버레이 루트·기본 카테고리(fallback)·루트 사이 겹침
#   meta-test/run-tests.sh                    결정론 테스트 실행(run-tests.sh start|wait) — 실행기 자신의 판정·입출력
#   meta-test/tests-evidence.sh               결정론 테스트 실행의 증거 검증(receipt.sh record · tests-evidence.py)
#   meta-test/evidence-adapter.sh             증거 어댑터(adapters/claude-code/transcript.py) 데이터 계약 · 코어가 전사 형식을 직접 읽지 않는 경계
#   meta-test/state-paths.sh                  상태 경로 어댑터(adapters/claude-code/paths.py·paths.sh) 값 동일성 · 코어가 Claude Code 홈을 직접 적지 않는 경계 · 훅 로그 자리
#   meta-test/hook-adapter.sh                 차단 지점 어댑터(adapters/claude-code/hookio.py) 데이터 계약 · 훅이 프로토콜 필드를 직접 적지 않는 경계 · 출력 꼴 · 어댑터 없을 때의 실패 방향
#   meta-test/exec-adapter.sh                 실행 어댑터(adapters/claude-code/preflight.js·cls-data-script.py) 자리 · 코어 코드에 Claude Code 참조가 없는 경계
#   meta-test/tests-wire.sh                   결정론 테스트 실행을 게이트에 잇기 — prepare run-tests · after-tests · preflight.js 합성 lane · 기록의 표시 요구
#   meta-test/plan-tests.sh                   계획 닫힘 사전 점검 — 계획 test 지목·inventory 대조·plan-test-not-run·tracer 입력·보고 닫힘 수(tests-wire.sh 다음)
#   meta-test/tests-reuse.sh                  커밋 게이트 결정론 실행 결과를 PR 게이트가 재사용 — 조건·기록 재계산·스위치·적중 집계(tests-wire.sh 다음)
#   meta-test/gate-token-measure.sh           게이트 1회당 하위 에이전트 토큰 측정(관측 도구) — 판별·중복 제거·구간·mode·정본 label 집합
#   meta-test/review-reuse.sh                 커밋 게이트 리뷰 결과를 PR 게이트가 재사용 — 사이드카·리뷰 키·조건·기록 재계산·스위치·적중 집계(tests-wire.sh 다음)
#   meta-test/lane-value-measure.sh           lane 별 실적 측정(관측 도구) — 판별·구간·result 두 형식·스킵 제외·blocking 집계·--tokens
#   meta-test/bypass-measure.sh               게이트 우회 측정(관측 도구) — 통과·우회·거부 분모·kind 별·월(KST)·워크트리 묶음·사유 앞 단어·기간 경계·--max-rate rc
#   meta-test/pr-precheck.sh                  PR 사전 검사 — 형식 검사기 blocking·계획 QA 기록 누락을 워크플로 앞에서 precheck-failed 로
#   meta-test/deny-terms.sh                   프로필 조정 deny-terms — 금지어 목록 적재·검사기·prepare(끌 수 없다)·기록 재검사(맨 끝)
#   <오버레이>/meta-test.d/*.sh                오버레이 레포의 추가 스위트 — 이름 순, 맨 마지막
# 새 단언은 그 규칙이 사는 파일에 넣는다. meta-test/ 에 위 목록 밖의 .sh 를 두면 아무것도 돌리기 전에 멈춘다.
set -uo pipefail

# 스크립트가 중간에 cd 하므로 **시작 시점에** 절대경로를 잡는다.
MT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
_mt_engine=(lib.sh engine.sh category-hook.sh edit-observe.sh edit-guard.sh jest-guard.sh profile-init.sh profile-measure.sh overlay.sh run-tests.sh tests-evidence.sh evidence-adapter.sh state-paths.sh hook-adapter.sh exec-adapter.sh tests-wire.sh plan-tests.sh tests-reuse.sh gate-token-measure.sh lane-value-measure.sh bypass-measure.sh review-reuse.sh pr-precheck.sh deny-terms.sh)
for _f in "$MT_DIR"/meta-test/*.sh; do
    case " ${_mt_engine[*]} " in *" ${_f##*/} "*) ;; *) echo "meta-test: 목록에 없는 파일 — 드라이버에 넣거나 지워라: $_f" >&2; exit 2 ;; esac
done
_mt_cats=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["categories"]))' "$MT_DIR/categories/categories.json") \
    || { echo "meta-test: categories.json 을 못 읽었다" >&2; exit 2; }
MT_FILES=("$MT_DIR/meta-test.sh" "$MT_DIR/meta-test/lib.sh" "$MT_DIR/meta-test/engine.sh")
while IFS= read -r _c; do
    [ -f "$MT_DIR/categories/$_c/meta-test.sh" ] && MT_FILES+=("$MT_DIR/categories/$_c/meta-test.sh")
done <<< "$_mt_cats"
# 오버레이 카테고리 — 분류기가 읽는 것과 같은 해석(lib.sh pf_overlay_dir)으로 찾는다.
MT_OVERLAY=$(bash -c '. "$1/lib.sh"; pf_overlay_dir' _ "$MT_DIR")
if [ -n "$MT_OVERLAY" ] && [ -f "$MT_OVERLAY/categories/categories.json" ]; then
    _mt_ocats=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["categories"]))' "$MT_OVERLAY/categories/categories.json") \
        || { echo "meta-test: 오버레이 categories.json 을 못 읽었다" >&2; exit 2; }
    while IFS= read -r _c; do
        [ -f "$MT_OVERLAY/categories/$_c/meta-test.sh" ] && MT_FILES+=("$MT_OVERLAY/categories/$_c/meta-test.sh")
    done <<< "$_mt_ocats"
fi
MT_FILES+=("$MT_DIR/meta-test/category-hook.sh" "$MT_DIR/meta-test/edit-observe.sh" "$MT_DIR/meta-test/edit-guard.sh" "$MT_DIR/meta-test/jest-guard.sh" "$MT_DIR/meta-test/profile-init.sh" "$MT_DIR/meta-test/profile-measure.sh" "$MT_DIR/meta-test/overlay.sh" "$MT_DIR/meta-test/run-tests.sh" "$MT_DIR/meta-test/tests-evidence.sh" "$MT_DIR/meta-test/evidence-adapter.sh" "$MT_DIR/meta-test/state-paths.sh" "$MT_DIR/meta-test/hook-adapter.sh" "$MT_DIR/meta-test/exec-adapter.sh" "$MT_DIR/meta-test/tests-wire.sh" "$MT_DIR/meta-test/plan-tests.sh" "$MT_DIR/meta-test/tests-reuse.sh" "$MT_DIR/meta-test/gate-token-measure.sh" "$MT_DIR/meta-test/lane-value-measure.sh" "$MT_DIR/meta-test/bypass-measure.sh" "$MT_DIR/meta-test/review-reuse.sh" "$MT_DIR/meta-test/pr-precheck.sh" "$MT_DIR/meta-test/deny-terms.sh")
if [ -n "$MT_OVERLAY" ] && [ -d "$MT_OVERLAY/meta-test.d" ]; then
    for _f in "$MT_OVERLAY"/meta-test.d/*.sh; do [ -f "$_f" ] && MT_FILES+=("$_f"); done
fi

for _f in "${MT_FILES[@]:1}"; do
    # shellcheck disable=SC1090
    . "$_f"
done

echo
echo "  통과 $pass / 실패 $fail"
[ "$fail" -eq 0 ]
