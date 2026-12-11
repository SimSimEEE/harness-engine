#!/bin/bash
# meta-test — 프로필 조정 deny-terms(공개 레포 금지어 검사): 적재 규칙 · 검사기(deny-terms.sh) · 분류의 denyTerms ·
#  prepare 의 precheck-failed(끌 수 없다) · 기록 단계 재검사(deny-terms-hit · deny-terms-mismatch) · 조정이 없을 때 출력 불변.
# meta-test.sh 가 source 한다 — lib.sh 의 ok·ng·_diag·_pytb·$T·$G·$CL·$R 을 쓴다.
# 근거는 DECISIONS.md 2026-12-08 「프로필 조정 deny-terms — 공개 레포 금지어 검사」. 금지어는 지어낸 말(zebracorp·퀵실버)만 쓴다.

echo "== 프로필 조정 deny-terms (적재 · 검사기 · prepare · 기록 재검사 · 출력 불변) =="
DT="$T/dt"; rm -rf "$DT"; mkdir -p "$DT/tmp"
_dt_saved="${PF_OVERLAY_DIR-__unset__}"
_dtev=$(head -n 1 "$HOME/.claude/skills/preflight/ENGINE_VERSION" | tr -d '[:space:]')
DTX="$HOME/.claude/skills/preflight/deny-terms.sh"
DTR="$HOME/.claude/skills/preflight/preflight-run.sh"
DTC="$HOME/.claude/skills/preflight/category.sh"
# 목록 줄 번호: 1 주석 · 2 빈 줄 · 3 ZebraCorp · 4 퀵실버(앞뒤 공백)
_dtterms(){ printf '# 테스트 금지어 — 지어낸 말\n\nZebraCorp\n  퀵실버  \n' > "$1"; }
OVD="$DT/ov"; mkdir -p "$OVD/profiles/zebra"; _dtterms "$OVD/profiles/zebra/terms.txt"
DTADJ='[{"id":"D1","kind":"deny-terms","file":"terms.txt","modes":["commit","pr"],"approved":"2026-12-08","evidence":"fixture"}]'
# _dtprof <오버레이> <레포 이름(소문자)> <adjustments JSON>
_dtprof(){ mkdir -p "$1/profiles/zebra"
  printf '{"repo":"Zebra/%s","category":"shell-tool","engineVersion":"%s","adjustments":%s}\n' "$2" "$_dtev" "$3" > "$1/profiles/zebra/$2.json"; }
# _dtrepo <이름> — shell-tool 꼴(스위트·훅 자리 파일) 레포, origin 은 Zebra/<이름>. 커밋 하나.
_dtrepo(){ local r="$DT/$1"; rm -rf "$r"; mkdir -p "$r/skills/preflight" "$r/hooks"; git init -q -b main "$r"
  git -C "$r" config user.email t@t; git -C "$r" config user.name t
  printf 'base\n' > "$r/a.txt"; : > "$r/skills/preflight/meta-test.sh"; : > "$r/hooks/preflight-gate.sh"
  git -C "$r" add -A; git -C "$r" "$G" -qm 'chore: init'; git -C "$r" remote add origin "git@github.com:Zebra/$1.git"; }
# _dtj <파일> <python 식(d=JSON)>
_dtj(){ python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print($2)" "$1" 2>"$T/py.err"; _pytb "$3"; }
# 금지어가 문자열로 실린 횟수(대소문자 무시) — 출력·로그에 0 이어야 한다
#  NFC 로 정규화한 뒤 센다 — NFD 로 새어 나간 한글도 센다.
_dtleak(){ python3 -c 'import sys, unicodedata as u; s=u.normalize("NFC", open(sys.argv[1], encoding="utf-8", errors="replace").read()).casefold(); print(s.count("zebracorp") + s.count("퀵실버"))' "$1" 2>"$T/py.err"; }

_dtrepo app; _dtprof "$OVD" app "$DTADJ"

# ── DT1 적재 — 정상 deny-terms 는 경로·sha256·금지어 수만 싣는다(금지어 없음)
PF_OVERLAY_DIR="$OVD" "$DTC" "$DT/app" > "$DT/c1.json" 2>"$DT/c1.err"; _dt1rc=$?
_dt1=$(_dtj "$DT/c1.json" '(a:=d["profile"]["adjustments"][0])["termsFile"], a["termCount"], len(a["termsSha256"]), a["kind"], a["file"]' $LINENO)
[ "$_dt1rc" = 0 ] && [ "$_dt1" = "profiles/zebra/terms.txt 2 64 deny-terms terms.txt" ] && [ "$(_dtleak "$DT/c1.json")" = 0 ] \
  && ok "DT1: deny-terms 조정을 적재한다 — 조회 출력에 목록 경로·sha256·금지어 수(2), 금지어 문자열은 없다" \
  || ng "DT1: deny-terms 적재가 다르다 (rc $_dt1rc · $_dt1 · 누출 $(_dtleak "$DT/c1.json"))$(_diag "$DT/c1.err")" "exit 0 · profiles/zebra/terms.txt 2 64 · 누출 0"

# DT1 적재 실패 — 각 경우 조회가 exit 3 · 사유 · 분류 출력 없음. _dtfail <이름> <사유 문구> <adjustments JSON> [목록 내용 printf 형식|-]
_dt1f=''
_dtfail(){ local o="$DT/f-$1"; rm -rf "$o"; mkdir -p "$o/profiles/zebra"; _dtprof "$o" app "$3"
  if [ "${4:--}" = - ]; then _dtterms "$o/profiles/zebra/terms.txt"; else printf "$4" > "$o/profiles/zebra/terms.txt"; fi
  [ -z "${DT_EXTRA:-}" ] || eval "$DT_EXTRA"
  PF_OVERLAY_DIR="$o" "$DTC" "$DT/app" > "$DT/f.out" 2> "$DT/f.err"; local rc=$?
  { [ "$rc" = 3 ] && grep -qF -- "$2" "$DT/f.err" && ! grep -q '"category"' "$DT/f.out" && [ "$(_dtleak "$DT/f.err")" = 0 ]; } \
    || _dt1f="$_dt1f [$1 rc=$rc $(head -1 "$DT/f.err")]"; }
_dtadj(){ printf '[{"id":"D1","kind":"deny-terms",%s"modes":["commit"],"approved":"2026-12-08","evidence":"e"}]' "$1"; }
_dtfail nofile 'deny-terms 조정 항목 키는 approved, evidence, file, id, kind, modes' "$(_dtadj '')"
_dtfail missing "의 file '../x' 가 없다" "$(_dtadj '"file":"../x",')"
DT_EXTRA='printf "x1\n" > "$o/outside.txt"' _dtfail outside '프로필 루트(profiles/) 밖' "$(_dtadj '"file":"../../outside.txt",')"
_dtfail abs '상대경로' "$(_dtadj "\"file\":\"$DT/abs.txt\",")"
_dtfail empty '유효 금지어가 0개다' "$(_dtadj '"file":"terms.txt",')" '# only comments\n\n   \n'
_dtfail onechar '2번째 줄의 금지어가 2자 미만이다' "$(_dtadj '"file":"terms.txt",')" 'zebracorp\nQ\n'
_dtfail wrongkey 'deny-terms 조정 항목 키는' '[{"id":"D1","kind":"deny-terms","lane":"code-reviewer","modes":["commit"],"approved":"2026-12-08","evidence":"e"}]'
_dtfail two '둘 이상이다' '[{"id":"D1","kind":"deny-terms","file":"terms.txt","modes":["commit"],"approved":"2026-12-08","evidence":"e"},{"id":"D2","kind":"deny-terms","file":"terms.txt","modes":["pr"],"approved":"2026-12-08","evidence":"e"}]'
_dtfail kind '받는 종류는 force-lane·deny-terms 이다' '[{"id":"D1","kind":"deny-words","file":"terms.txt","modes":["commit"],"approved":"2026-12-08","evidence":"e"}]'
DT_EXTRA='printf "x\n" > "$o/profiles/zebra/notes.txt"' _dtfail stray '프로필 자리는 profiles/<owner>/<repo>.json 이다' "$DTADJ"
_dtfail forcelane '의 조정 항목 키는 approved, evidence, id, kind, lane, modes 이다' '[{"id":"F1","kind":"force-lane","file":"terms.txt","modes":["commit"],"approved":"2026-12-08","evidence":"e"}]'
[ -z "$_dt1f" ] && ok "DT1: file 누락·없는 파일(../x)·루트 밖(../../)·절대경로·빈 목록·1자 금지어·키 틀림·deny-terms 2개·모르는 kind·가리키지 않은 파일·force-lane 키 틀림(옛 문구) → exit 3, 사유에 금지어 없음" \
  || ng "DT1: 적재 실패 처리가 다르다:$_dt1f" "exit 3 · 사유 · 출력 없음"

# ── DT2 검사기 — 삭제 줄만이면 CLEAN · 추가 줄(대소문자 무시·한글)·추가 경로·--msg-file 일치 · 바이너리 내용은 건너뛴다
_dtrepo s; printf 'keep\nold ZebraCorp line\n' > "$DT/s/del.txt"; git -C "$DT/s" add -A; git -C "$DT/s" "$G" -qm 'chore: fixture'
_dtbase=$(git -C "$DT/s" rev-parse HEAD)
printf 'keep\n' > "$DT/s/del.txt"; git -C "$DT/s" add -A
"$DTX" "$DT/s" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/s0.json" 2>"$DT/s.err"
_dt2a=$(_dtj "$DT/s0.json" 'd["status"], d["hits"], d["termCount"]' $LINENO)
git -C "$DT/s" reset -q --hard
printf 'base\nHello ZEBRACORP world\n' > "$DT/s/a.txt"; printf '퀵실버 출시\n' > "$DT/s/k.txt"; mkdir -p "$DT/s/docs"
printf 'plain\n' > "$DT/s/docs/zebracorp-plan.md"; printf 'x\000zebracorp\000\n' > "$DT/s/bin.dat"; git -C "$DT/s" add -A
printf 'fix: 퀵실버 정리\n' > "$DT/msg.txt"
"$DTX" "$DT/s" commit --terms "$OVD/profiles/zebra/terms.txt" --msg-file "$DT/msg.txt" > "$DT/s1.json" 2>>"$DT/s.err"
"$DTX" "$DT/s" commit --terms "$OVD/profiles/zebra/terms.txt" --msg-file "$DT/msg.txt" > "$DT/s1b.json" 2>>"$DT/s.err"
_dt2b=$(_dtj "$DT/s1.json" 'd["status"], [(h["where"], h.get("file"), h.get("line"), h["term"]) for h in d["hits"]]' $LINENO)
[ "$_dt2a" = "CLEAN [] 2" ] \
  && [ "$_dt2b" = "HITS [('path', 'docs/⟨3⟩-plan.md', None, 3), ('binary', 'bin.dat', None, None), ('line', 'a.txt', 2, 3), ('line', 'k.txt', 1, 4), ('msg', None, 1, 4)]" ] \
  && cmp -s "$DT/s1.json" "$DT/s1b.json" \
  && ok "DT2: 삭제 줄만이면 CLEAN · 추가 줄(대문자 ZEBRACORP·한글)·추가 경로(금지어 자리는 ⟨줄 번호⟩)·--msg-file 이 HITS, NUL 든 파일은 binary 로 막는다 · 같은 입력이면 같은 출력" \
  || ng "DT2: commit 검사가 다르다 ($_dt2a · $_dt2b)$(_diag "$DT/s.err")" "CLEAN [] 2 · path·line·line·msg 네 곳"

# DT2 pr — 범위의 커밋 메시지와 --body-file 도 본다
git -C "$DT/s" "$G" -qm 'feat: add zebracorp bits'
_dtsha=$(git -C "$DT/s" rev-parse --short=7 HEAD)
printf '## 요약\n퀵실버 메모\n' > "$DT/body.md"
"$DTX" "$DT/s" pr --terms "$OVD/profiles/zebra/terms.txt" --from "$_dtbase" --body-file "$DT/body.md" > "$DT/s2.json" 2>>"$DT/s.err"
_dt2c=$(_dtj "$DT/s2.json" 'd["status"], [(h["where"], h.get("commit"), h.get("line"), h["term"]) for h in d["hits"] if h["where"] in ("commit-msg", "body")]' $LINENO)
[ "$_dt2c" = "HITS [('commit-msg', '$_dtsha', 1, 3), ('body', None, 2, 4)]" ] \
  && ok "DT2: pr 모드는 범위의 커밋 메시지(sha7·줄)와 --body-file 을 본다" \
  || ng "DT2: pr 검사가 다르다 ($_dt2c)$(_diag "$DT/s.err")" "commit-msg $_dtsha:1 · body:2"
cat "$DT/s0.json" "$DT/s1.json" "$DT/s2.json" > "$DT/s-all.json"
"$DTX" "$DT/s" commit --terms "$DT/none.txt" > "$DT/s3.json" 2>>"$DT/s.err"; _dt2rc=$?
"$DTX" "$DT/s" commit > /dev/null 2>>"$DT/s.err"; _dt2u=$?
[ "$(_dtleak "$DT/s-all.json")" = 0 ] && [ "$_dt2rc" = 0 ] && [ "$(_dtj "$DT/s3.json" 'd["status"]' $LINENO)" = SCAN_ERROR ] && [ "$_dt2u" = 2 ] \
  && ok "DT2: 검사기 출력에 금지어 문자열이 없다(대소문자 무시 0건) · 목록을 못 읽으면 SCAN_ERROR(exit 0) · --terms 없으면 exit 2" \
  || ng "DT2: 누출 $(_dtleak "$DT/s-all.json")건 · 목록 없음 rc $_dt2rc $(_dtj "$DT/s3.json" 'd["status"]' $LINENO) · 사용법 rc $_dt2u" "0 · SCAN_ERROR 0 · 2"

# DT2 pr 커밋별 — 한 커밋에서 넣고 다음 커밋에서 지운 줄·경로는 최종 차이에 없어도 commit-line·commit-path(sha7)로 걸린다.
#  최종 차이에 남은 자리는 line 하나로만 싣는다(커밋별로 다시 싣지 않는다). 병합된 곁가지의 커밋도 본다.
#  머지 커밋을 건너뛰는 것(--no-merges)은 이 단언으로 가려지지 않는다 — 같은 자리는 중복 제거로 접혀 결과가 같다.
#  CONTRACT: deny-terms-pr-per-commit
_dtrepo pc; _dtpcb=$(git -C "$DT/pc" rev-parse HEAD)
printf 'zebracorp mid\n' > "$DT/pc/m.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: mid'; _dtpc1=$(git -C "$DT/pc" rev-parse --short=7 HEAD)
printf 'clean\n' > "$DT/pc/m.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: tidy'
printf 'again zebracorp\n' > "$DT/pc/m.txt"; printf 'x\000y\n' > "$DT/pc/b.dat"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: again'; _dtpc3=$(git -C "$DT/pc" rev-parse --short=7 HEAD)
printf 'clean\n' > "$DT/pc/m.txt"; git -C "$DT/pc" rm -q "$DT/pc/b.dat"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: tidy again'
mkdir -p "$DT/pc/퀵실버"; printf 'x\n' > "$DT/pc/퀵실버/f.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: dir'; _dtpc2=$(git -C "$DT/pc" rev-parse --short=7 HEAD)
git -C "$DT/pc" rm -rq "$DT/pc/퀵실버"; git -C "$DT/pc" "$G" -qm 'chore: rm dir'
printf 'zebracorp keep\n' > "$DT/pc/k.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: keep'
git -C "$DT/pc" checkout -q -b side "$_dtpcb"; printf 'zebracorp side\n' > "$DT/pc/s.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: side'
printf 'clean\n' > "$DT/pc/s.txt"; git -C "$DT/pc" add -A; git -C "$DT/pc" "$G" -qm 'chore: side tidy'
git -C "$DT/pc" checkout -q main; git -C "$DT/pc" merge -q --no-edit side >/dev/null 2>&1
"$DTX" "$DT/pc" pr --terms "$OVD/profiles/zebra/terms.txt" --from "$_dtpcb" > "$DT/pc.json" 2>"$DT/pc.err"
#  커밋 sha 는 실행마다 달라 같은 파일 안 순서가 바뀐다 — 집합으로 비교한다(sorted). 출력 순서 자체는 같은 입력이면 같다.
_dtpc=$(_dtj "$DT/pc.json" 'd["status"], sorted([(h["where"], h.get("commit"), h.get("file"), h.get("line"), h["term"]) for h in d["hits"] if h["where"] != "commit-msg"], key=repr)' $LINENO)
_dtpcs=$(git -C "$DT/pc" rev-parse --short=7 side~1)
_dtpcw=$(python3 -c 'import sys; a=sys.argv[1:]; print("HITS", sorted([("line", None, "k.txt", 1, 3), ("commit-path", a[1], "⟨4⟩/f.txt", None, 4), ("commit-binary", a[2], "b.dat", None, None), ("commit-line", a[0], "m.txt", 1, 3), ("commit-line", a[2], "m.txt", 1, 3), ("commit-line", a[3], "s.txt", 1, 3)], key=repr))' "$_dtpc1" "$_dtpc2" "$_dtpc3" "$_dtpcs")
[ "$_dtpc" = "$_dtpcw" ] \
  && [ "$(_dtleak "$DT/pc.json")" = 0 ] \
  && ok "DT2: pr 는 범위의 커밋마다 본다 — 넣었다 지운 줄·경로·바이너리가 commit-line·commit-path·commit-binary(sha7)로 걸리고, 같은 파일·금지어가 두 커밋에 있으면 둘 다, 최종 차이에 남은 줄은 line 하나, 병합된 곁가지 커밋도 본다 · 출력에 금지어 없음" \
  || ng "DT2: pr 커밋별 검사가 다르다 ($_dtpc)$(_diag "$DT/pc.err")" "line k.txt · commit-path $_dtpc2 · commit-binary $_dtpc3 · commit-line ${_dtpc1}·${_dtpc3}·${_dtpcs}"

# DT2 pr 커밋별 상한 — 범위의 커밋이 상한을 넘으면 시간 초과를 기다리지 않고 SCAN_ERROR(막는 쪽)와 이유를 낸다
DT_PER_COMMIT_CAP=3 "$DTX" "$DT/pc" pr --terms "$OVD/profiles/zebra/terms.txt" --from "$_dtpcb" > "$DT/pccap.json" 2>"$DT/pccap.err"
_dtcap=$(_dtj "$DT/pccap.json" 'd["status"], "상한(3)" in d.get("reason", ""), d["hits"]' $LINENO)
[ "$_dtcap" = "SCAN_ERROR True []" ] && ok "DT2: pr 커밋별 검사는 범위의 커밋이 상한을 넘으면 SCAN_ERROR 와 상한 사유를 낸다" \
  || ng "DT2: 커밋 상한 처리가 다르다 ($_dtcap)$(_diag "$DT/pccap.err")" "SCAN_ERROR True []"

# DT2 속성·인코딩 — `* -diff`·`*.txt binary` 속성이어도 내용을 본다(--text) · UTF-16LE 금지어 파일과 NUL 든 바이너리는 binary 로 막는다.
# _dtattr <이름> <.gitattributes 내용|-> — 레포를 만들고 a.txt 에 금지어 줄을 스테이징해 검사한다. 출력은 $DT/<이름>.json
_dtattr(){ _dtrepo "$1"; [ "$2" = - ] || { printf '%s\n' "$2" > "$DT/$1/.gitattributes"; git -C "$DT/$1" add -A; git -C "$DT/$1" "$G" -qm 'chore: attrs'; }
  printf 'base\nhello zebracorp\n' > "$DT/$1/a.txt"; git -C "$DT/$1" add -A
  "$DTX" "$DT/$1" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/$1.json" 2>>"$DT/attr.err"; }
_dtattr nodiff '* -diff'; _dtattr bintxt '*.txt binary'
_dtrepo u16; python3 -c 'import sys; open(sys.argv[1], "wb").write("퀵실버 zebracorp\n".encode("utf-16-le"))' "$DT/u16/w.txt" 2>"$T/py.err"
printf 'x\000ZebraCorp\000\n' > "$DT/u16/b.bin"; git -C "$DT/u16" add -A
"$DTX" "$DT/u16" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/u16.json" 2>>"$DT/attr.err"
_dthits='d["status"], [(h["where"], h.get("file"), h.get("line"), h["term"]) for h in d["hits"]]'
_dt2t=$(printf '%s|%s|%s' "$(_dtj "$DT/nodiff.json" "$_dthits" $LINENO)" "$(_dtj "$DT/bintxt.json" "$_dthits" $LINENO)" "$(_dtj "$DT/u16.json" "$_dthits" $LINENO)")
cat "$DT/nodiff.json" "$DT/bintxt.json" "$DT/u16.json" > "$DT/attr-all.json"
[ "$_dt2t" = "HITS [('line', 'a.txt', 2, 3)]|HITS [('line', 'a.txt', 2, 3)]|HITS [('binary', 'b.bin', None, None), ('binary', 'w.txt', None, None)]" ] && [ "$(_dtleak "$DT/attr-all.json")" = 0 ] \
  && ok "DT2: \`* -diff\`·\`*.txt binary\` 속성이어도 추가 줄을 본다(HITS) · UTF-16LE 파일·NUL 든 바이너리는 binary 로 막는다 · 출력에 금지어 없음" \
  || ng "DT2: 속성·인코딩 우회가 열려 있다 ($_dt2t · 누출 $(_dtleak "$DT/attr-all.json"))$(_diag "$DT/attr.err")" "line a.txt:2 ×2 · binary b.bin·w.txt"

# DT2 하위 디렉터리 — <dir> 이 하위 디렉터리여도 루트와 같은 HITS(glob 문자가 든 경로도 그대로 본다)
_dtrepo sd; mkdir -p "$DT/sd/sub"; printf 'base\nzebracorp a\n' > "$DT/sd/a.txt"; printf 'zebracorp f\n' > "$DT/sd/sub/f.txt"
printf 'zebracorp g\n' > "$DT/sd/sub/[g]*.txt"; git -C "$DT/sd" add -A
"$DTX" "$DT/sd" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/sd-root.json" 2>"$DT/sd.err"
"$DTX" "$DT/sd/sub" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/sd-sub.json" 2>>"$DT/sd.err"
_dt2sd=$(_dtj "$DT/sd-root.json" '[(h["where"], h.get("file"), h.get("line")) for h in d["hits"]]' $LINENO)
[ "$_dt2sd" = "[('line', 'a.txt', 2), ('line', 'sub/[g]*.txt', 1), ('line', 'sub/f.txt', 1)]" ] && cmp -s "$DT/sd-root.json" "$DT/sd-sub.json" \
  && ok "DT2: <dir> 이 하위 디렉터리여도 루트와 같은 HITS — 하위 디렉터리 밖 파일·glob 문자가 든 경로도 본다" \
  || ng "DT2: 하위 디렉터리 호출이 루트와 다르다 ($_dt2sd · $(_dtj "$DT/sd-sub.json" 'd["status"], len(d["hits"])' $LINENO))$(_diag "$DT/sd.err")" "line 3곳 · 같은 출력"

# DT2 NFD — NFC 로 적은 한글 금지어가 NFD 한글(macOS 파일명·붙여넣기) 추가 줄·경로에도 걸린다. NFD 경로는 통째로 가린다.
_dtrepo n
python3 -c 'import sys, unicodedata as u, os
r=sys.argv[1]; w=u.normalize("NFD", "퀵실버")
open(os.path.join(r, "a.txt"), "w", encoding="utf-8").write("base\n" + w + " 출시\n")
open(os.path.join(r, w + "-notes.md"), "w", encoding="utf-8").write("plain\n")
print(len(w) != len("퀵실버"))' "$DT/n" > "$DT/n-nfd.txt" 2>"$T/py.err"; _pytb $LINENO
git -C "$DT/n" -c core.precomposeUnicode=false add -A
"$DTX" "$DT/n" commit --terms "$OVD/profiles/zebra/terms.txt" > "$DT/n1.json" 2>"$DT/n.err"
_dt2n=$(_dtj "$DT/n1.json" 'd["status"], sorted((h["where"], h.get("line"), h["term"], h.get("file", "").startswith("⟨가림:") or h.get("file") == "a.txt") for h in d["hits"])' $LINENO)
_dt2nl=$(python3 -c 'import sys, unicodedata as u; s=open(sys.argv[1], encoding="utf-8").read(); print(sum(s.count(u.normalize(f, "퀵실버")) for f in ("NFC", "NFD")))' "$DT/n1.json" 2>"$T/py.err")
[ "$(cat "$DT/n-nfd.txt")" = True ] && [ "$_dt2n" = "HITS [('line', 2, 4, True), ('path', None, 4, True)]" ] && [ "$_dt2nl" = 0 ] && [ "$(_dtleak "$DT/n1.json")" = 0 ] \
  && ok "DT2: NFD 한글 추가 줄·경로도 NFC 금지어에 걸린다(HITS) — NFD 경로는 통째로 가리고 출력에 금지어(NFC·NFD)가 없다" \
  || ng "DT2: NFD 한글이 걸리지 않는다 ($(cat "$DT/n-nfd.txt") · $_dt2n · 누출 $_dt2nl)$(_diag "$DT/n.err")" "HITS line·path · 누출 0"

# ── DT3 prepare — commit 모드에서 HITS 면 단축 경로보다 먼저 precheck-failed, 사전 검사 스위치로 끌 수 없다
# _dtprep <이름> <출력 이름> [env…] -- [prepare 플래그…]
_dtprep(){ local n="$1" o="$2"; shift 2; local e=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do e+=("$1"); shift; done; [ "${1:-}" = -- ] && shift
  rm -f "$DT/$o.log"
  env ${e[@]+"${e[@]}"} PF_OVERLAY_DIR="$OVD" PF_LOG="$DT/$o.log" TMPDIR="$DT/tmp" bash "$DTR" prepare "$DT/$n" commit "$@" > "$DT/$o.json" 2>"$DT/$o.err"; echo $?; }
_dtq(){ python3 -c 'import json,sys,os
d=json.load(open(sys.argv[1]))
L=[json.loads(l) for l in open(sys.argv[2]) if l.strip()] if os.path.exists(sys.argv[2]) else []
P=[x for x in L if x.get("event")=="precheck"]; R=[x for x in L if x.get("event")=="record"]
print('"$2"')' "$DT/$1.json" "$DT/$1.log" 2>"$T/py.err"; }
printf 'base\nHello ZebraCorp\n' > "$DT/app/a.txt"; git -C "$DT/app" add -A
_dtw='(d["action"], [(f["lane"], f["rule"]) for f in d["failed"]], d["findingIds"], [(x["outcome"], x["rules"]) for x in P], len(R))'
_dt3a=$(_dtprep app p1 PF_PRECHECK=1 --); _dt3aq=$(_dtq p1 "$_dtw")
_dt3b=$(_dtprep app p2 PF_PRECHECK=0 --); _dt3bq=$(_dtq p2 "$_dtw")
_dt3c=$(_dtprep app p3 PF_PRECHECK=1 -- --no-precheck=format,plan-qa); _dt3cq=$(_dtq p3 "$_dtw")
_dt3want="('precheck-failed', [('deny-terms', 'deny-terms/hit')], ['deny-terms:hit#line:a.txt:2:3'], [('failed', ['deny-terms:deny-terms/hit'])], 0)"
cat "$DT/p1.json" "$DT/p1.log" "$DT/p2.json" "$DT/p3.json" > "$DT/p-all.txt"
[ "$_dt3a" = 0 ] && [ "$_dt3aq" = "$_dt3want" ] && [ "$_dt3b" = 0 ] && [ "$_dt3bq" = "$_dt3want" ] && [ "$_dt3c" = 0 ] && [ "$_dt3cq" = "$_dt3want" ] \
  && [ "$(_dtleak "$DT/p-all.txt")" = 0 ] \
  && ok "DT3: commit 모드 HITS → 단축 경로 기록 전에 precheck-failed(deny-terms/hit · id deny-terms:hit#line:a.txt:2:3) — PF_PRECHECK=0·--no-precheck=format,plan-qa 로도 같다 · 로그는 rule 이름만, 출력·로그에 금지어 없음" \
  || ng "DT3: 금지어 사전 검사가 다르다 ($_dt3a $_dt3aq | $_dt3b $_dt3bq | $_dt3c $_dt3cq | 누출 $(_dtleak "$DT/p-all.txt"))$(_diag "$DT/p1.err")" "$_dt3want ×3"
printf 'base\n' > "$DT/app/a.txt"; printf 'x\000y\n' > "$DT/app/z.bin"; git -C "$DT/app" add -A
_dt3e=$(_dtprep app p5 --); _dt3eq=$(_dtq p5 '(d["action"], d["findingIds"], "NUL 포함" in d["failed"][0]["summary"])')
git -C "$DT/app" rm -q --cached z.bin; rm -f "$DT/app/z.bin"
[ "$_dt3e" = 0 ] && [ "$_dt3eq" = "('precheck-failed', ['deny-terms:hit#binary:z.bin'], True)" ] \
  && ok "DT3: 검사할 수 없는 내용(NUL)은 prepare 가 precheck-failed 로 막는다 — findingId deny-terms:hit#binary:<file>, 요약에 NUL 사유" \
  || ng "DT3: binary 지적이 prepare 에서 다르다 ($_dt3e $_dt3eq)$(_diag "$DT/p5.err")" "precheck-failed · deny-terms:hit#binary:z.bin"
printf 'base\nmore\n' > "$DT/app/a.txt"; git -C "$DT/app" add -A
_dt3d=$(_dtprep app p4 --); _dt3dq=$(_dtq p4 '(d["action"], d.get("via"), [(x["outcome"], x["checks"]) for x in P], [(x["outcome"], x.get("via")) for x in R])')
[ "$_dt3d" = 0 ] && [ "$_dt3dq" = "('recorded', 'fast-path', [('pass', ['deny-terms'])], [('recorded', 'fast-path')])" ] \
  && ok "DT3: CLEAN 이면 지금 경로 그대로 — 단축 경로 recorded (로그 precheck pass · checks deny-terms)" \
  || ng "DT3: CLEAN 인데 지금 경로가 아니다 ($_dt3d $_dt3dq)$(_diag "$DT/p4.err")" "recorded · fast-path"

# ── DT4 기록 — 분류 artifact 를 믿지 않는다(재검사). 단축 경로 기록(via fast-path)으로 본다.
_dtrepo rec; _dtprof "$OVD" rec "$DTADJ"
_dtcls(){ PF_OVERLAY_DIR="$OVD" "$CL" "$DT/rec" commit > /dev/null 2>"$DT/r.err"; }
_dtart(){ printf '%s/claude-preflight.classify.json' "$(git -C "$DT/rec" rev-parse --absolute-git-dir)"; }
# _dttamper <python 문(d=분류)> — artifact 를 고치고 notSelected 로 SKIPPED 기록 입력을 만든다
_dttamper(){ python3 -c 'import json,sys
p=sys.argv[1]; d=json.load(open(p))
'"$1"'
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
json.dump({l: {"status": "SKIPPED", "reason": str(r)} for l, r in d["notSelected"].items()}, open(sys.argv[2], "w"), ensure_ascii=False)' "$(_dtart)" "$DT/r-lanes.json" 2>"$T/py.err"; _pytb "$2"; }
_dtrec(){ rm -f "$DT/r.log"; PF_RECORD_VIA=fast-path PF_OVERLAY_DIR="$OVD" PF_LOG="$DT/r.log" "$R" record commit "${1:-$DT/rec}" "@$DT/r-lanes.json" > "$DT/r.out" 2>&1
  python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]; r=[e for e in L if e.get("event")=="record"]; print((r[-1].get("outcome"), r[-1].get("reason")) if r else ("none", None))' "$DT/r.log" 2>"$T/py.err"; }
printf 'base\nHello ZebraCorp\n' > "$DT/rec/a.txt"; git -C "$DT/rec" add -A; _dtcls
_dt4s=$(_dtj "$(_dtart)" 'd["denyTerms"]["status"], d["denyTerms"]["adjustment"], d["denyTerms"]["file"], sorted(d["selected"])' $LINENO)
_dttamper 'd["denyTerms"].update(status="CLEAN", hits=[])' $LINENO
_dt4a=$(_dtrec); cat "$DT/r.out" "$DT/r.log" > "$DT/r-all.txt"
# 하위 디렉터리에서 부른 기록도 레포 루트로 재검사한다 — 금지어를 하위 디렉터리 파일에도 둔다
printf 'zebracorp\n' > "$DT/rec/skills/notes.txt"; git -C "$DT/rec" add -A; _dtcls
_dttamper 'd["denyTerms"].update(status="CLEAN", hits=[])' $LINENO
_dt4sub=$(_dtrec "$DT/rec/skills")
git -C "$DT/rec" rm -q --cached skills/notes.txt; rm -f "$DT/rec/skills/notes.txt"
[ "$_dt4s" = "HITS D1 profiles/zebra/terms.txt []" ] && [ "$_dt4a" = "('refused', 'deny-terms-hit')" ] && [ "$(_dtleak "$DT/r-all.txt")" = 0 ] \
  && [ "$_dt4sub" = "('refused', 'deny-terms-hit')" ] \
  && ok "DT4: 분류 artifact 의 denyTerms 를 CLEAN 으로 고쳐도 단축 경로 기록이 재검사로 deny-terms-hit 거부 — 하위 디렉터리에서 불러도 같다 (출력·로그에 금지어 없음)" \
  || ng "DT4: 재검사가 고친 artifact 를 믿는다 ($_dt4s · $_dt4a · 하위 디렉터리 $_dt4sub)$(_diag "$DT/r.out")" "HITS D1 · refused deny-terms-hit ×2"
printf 'base\nmore\n' > "$DT/rec/a.txt"; git -C "$DT/rec" add -A; _dtcls
_dttamper 'd.pop("denyTerms")' $LINENO
_dt4b=$(_dtrec)
_dtcls; _dttamper 'd["denyTerms"]["termsSha256"] = "0" * 64' $LINENO
_dt4c=$(_dtrec)
_dtcls; _dttamper 'pass' $LINENO
_dt4d=$(_dtrec)
[ "$_dt4b" = "('refused', 'deny-terms-mismatch')" ] && [ "$_dt4c" = "('refused', 'deny-terms-mismatch')" ] && [ "$_dt4d" = "('recorded', None)" ] \
  && ok "DT4: 프로필에 조정이 있는데 분류의 denyTerms 를 지우거나 termsSha256 을 바꾸면 deny-terms-mismatch · 고치지 않은 CLEAN 분류는 기록된다" \
  || ng "DT4: 대조가 다르다 (지움 $_dt4b · sha $_dt4c · 그대로 $_dt4d)$(_diag "$DT/r.out")" "mismatch · mismatch · recorded"

# ── DT5 조정이 없으면 분류 출력에 denyTerms 키가 없다 — 프로필 없음 · 빈 조정 · 이번 모드가 아닌 조정. force-lane 은 그대로 돈다.
_dtrepo noprof
_dtrepo empty; _dtprof "$OVD" empty '[]'
_dtrepo prmode; _dtprof "$OVD" prmode '[{"id":"D1","kind":"deny-terms","file":"terms.txt","modes":["pr"],"approved":"2026-12-08","evidence":"e"}]'
_dtrepo both; _dtprof "$OVD" both '[{"id":"F1","kind":"force-lane","lane":"code-reviewer","modes":["commit"],"approved":"2026-12-08","evidence":"e"},{"id":"D1","kind":"deny-terms","file":"terms.txt","modes":["commit"],"approved":"2026-12-08","evidence":"e"}]'
_dt5=''
for _n in noprof empty prmode both; do
  printf 'base\nmore\n' > "$DT/$_n/a.txt"; git -C "$DT/$_n" add -A
  PF_OVERLAY_DIR="$OVD" "$CL" "$DT/$_n" commit > "$DT/c5-$_n.json" 2>"$DT/c5.err" || _dt5="$_dt5 [$_n rc=$? $(head -1 "$DT/c5.err")]"
done
_dt5r=$(python3 -c 'import json,sys
r=[]
for n in ("noprof", "empty", "prmode", "both"):
    d=json.load(open(sys.argv[1] + "/c5-" + n + ".json"))
    r.append(("denyTerms" in d, (d["laneMeta"].get("code-reviewer") or {}).get("forcedBy", "")[:7]))
print(r)' "$DT" 2>"$T/py.err"); _pytb $LINENO
[ -z "$_dt5" ] && [ "$_dt5r" = "[(False, ''), (False, ''), (False, ''), (True, 'profile')]" ] \
  && ok "DT5: 프로필 없음·빈 조정·pr 전용 조정의 commit 분류에는 denyTerms 키가 없다 · force-lane 과 deny-terms 가 함께 있어도 force-lane 이 돈다" \
  || ng "DT5: 조정 없는 분류 출력이 바뀌었다 ($_dt5 $_dt5r)$(_diag "$DT/c5.err")" "[(False,''),(False,''),(False,''),(True,'profile')]"

# ── DT6 문서 — 세 거부 사유가 관측 로그 사유 목록·기록 검사 표에, 결정 항목이 DECISIONS.md 에, 종류가 프로필 절에 있다
_dt6=""
python3 -c 'import sys; s=open(sys.argv[1], encoding="utf-8").read(); i=s.index("- `event: record` / `outcome: refused`"); seg=s[i:s.index("\n- `event:", i + 1)]; sys.exit(0 if all(r in seg for r in ("`deny-terms-hit`", "`deny-terms-scan-error`", "`deny-terms-mismatch`")) else 1)' "$SKILL_REF/observability.md" 2>"$T/py.err" || _dt6="$_dt6 observability"
for _r in deny-terms-hit deny-terms-scan-error deny-terms-mismatch; do grep -qF "\`$_r\`" "$SKILL_REF/record-checks.md" || _dt6="$_dt6 record-checks($_r)"; done
grep -qF '프로필 조정 deny-terms — 공개 레포 금지어 검사' "$HOME/.claude/skills/preflight/DECISIONS.md" || _dt6="$_dt6 DECISIONS"
grep -qF '`deny-terms`' "$SKILL_REF/categories-profiles.md" || _dt6="$_dt6 categories-profiles"
grep -qF 'CONTRACT: deny-terms-recheck-at-record' "$HOME/.claude/skills/preflight/receipt.sh" || _dt6="$_dt6 CONTRACT(receipt)"
grep -qF 'CONTRACT: deny-terms-parse-is-one-function' "$HOME/.claude/skills/preflight/classify.sh" || _dt6="$_dt6 CONTRACT(classify)"
[ -z "$_dt6" ] && ok "DT6: 거부 사유 셋이 observability.md·record-checks.md 에, 결정이 DECISIONS.md 에, 종류가 categories-profiles.md 에, 계약 주석이 receipt.sh·classify.sh 에 있다" \
  || ng "DT6: 빠진 것이 있다:$_dt6" "문서 4곳 · 계약 주석 2곳"

if [ "$_dt_saved" = __unset__ ]; then unset PF_OVERLAY_DIR; else export PF_OVERLAY_DIR="$_dt_saved"; fi
