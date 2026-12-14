# my-category — 가장 작은 오버레이 카테고리. 규칙은 소속 판정 match(ctx) 하나다.
# match 는 근거 신호 문자열의 목록을 낸다. 비면 이 카테고리 소속이 아니고, 차 있으면 그 목록이 조회 출력의 evidence 가 된다.
# 신호는 인덱스 스냅숏(ctx.snap_has·ctx.snap_read)에서 읽는다 — 워킹트리의 미추적 파일은 신호가 아니다.
def match(ctx):
    return ['acme.config.json'] if ctx.snap_has('acme.config.json') else []
