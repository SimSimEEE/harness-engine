#!/bin/bash
# meta-test — Bash 로 직접 돌리는 jest 가드 훅(hooks/jest-guard.sh)
# meta-test.sh 가 lib.sh 다음에 source 한다 — lib.sh 의 ok·ng·_diag·$T·$_mt_repo 만 쓴다. 순서의 정본은 meta-test.sh 머리말이다.

echo "== Bash jest 가드 훅 =="
# 근거·판정 규칙은 DECISIONS.md 2026-12-09 (Bash 로 직접 돌리는 jest 가드).
JG="$HOME/.claude/hooks/jest-guard.sh"
JGD="$T/jestguard"; mkdir -p "$JGD"; git init -q -b main "$JGD/repo"
# 픽스처: 디렉터리마다 package.json·jest 설정이 다르다. 상위로 올라가며 .git 에서 멈추므로 repo 밖은 보지 않는다.
_jgmk(){ mkdir -p "$JGD/repo/$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" > "$JGD/repo/$1/package.json"; [ -n "${3:-}" ] && printf '%s\n' "$3" > "$JGD/repo/$1/${4:-jest.config.json}"; return 0; }
_jgmk plain
_jgmk a '{"scripts":{"test":"jest"}}'
_jgmk a/sub
_jgmk b '{"scripts":{"test":"echo hi"}}'
_jgmk c '{"scripts":{"test":"jest --maxWorkers=2"}}'
_jgmk d '{"scripts":{"test":"LS=1 jest --config=jest.config.json"}}' '{"maxWorkers":2}'
mkdir -p "$JGD/repo/d/sub"
_jgmk sj '{"scripts":{"jest":"LS=1 jest --config=jest.config.json"}}'
_jgmk e '{}' '{"maxWorkers":"50%"}'
_jgmk f '{}' '{"testEnvironment":"node"}'
_jgmk g '{}' 'module.exports = { maxWorkers: 2 }' jest.config.js
_jgmk h '{"jest":{"maxWorkers":2}}'
printf '{}\n' > "$JGD/nocfg.json"
printf '{"jestGuard":"enforce"}\n' > "$JGD/cfg-enforce.json"
mkdir -p "$JGD/ov"; printf '{"jestGuard":"enforce"}\n' > "$JGD/ov/edit-guard.json"

# jgin <명령> <cwd> — 훅 입력(PreToolUse JSON)을 이스케이프해 만든다
jgin(){ python3 -c 'import json,sys
print(json.dumps({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2], "session_id": "s1"}))' "$1" "$2" 2>"$T/py.err"; }
# jgrun <입력> [VAR=값 ...] — 모드·오버레이 환경변수는 지운 채 시작한다(호출자가 준 것만 쓴다). 로그 $JGD/log.jsonl(매번 새로), stdout $JGD/out, stderr $JGD/err
jgrun(){ local in="$1"; shift; rm -f "$JGD/log.jsonl"
  printf '%s' "$in" | env -u PF_JEST_GUARD -u PF_OVERLAY_DIR PF_CONFIG="$JGD/nocfg.json" PF_LOG="$JGD/log.jsonl" "$@" "$JG" > "$JGD/out" 2>"$JGD/err"; _jgrc=$?; }
# jgv — 판정 한 줄: "<응답> <로그 줄 수> <outcome> <reason>". 응답: - (stdout 없음) | deny | warn | ctx | broken(<원인>).
# allow 는 출력이 없으므로 로그의 outcome=allow 로 확인한다.
jgv(){ local r
  if [ "$_jgrc" != 0 ]; then r="broken(exit=$_jgrc)"
  elif [ -s "$JGD/err" ]; then r="broken(stderr$(_diag "$JGD/err"))"
  elif [ ! -s "$JGD/out" ]; then r="-"
  else r=$(python3 -c 'import json,sys
h = json.load(open(sys.argv[1])).get("hookSpecificOutput") or {}
c = h.get("additionalContext") or ""
if h.get("hookEventName") != "PreToolUse": print("broken(응답 모양)")
elif h.get("permissionDecision") == "deny" and h.get("permissionDecisionReason"): print("deny")
elif "permissionDecision" not in h and c.startswith("[jest-guard warn"): print("warn")
elif "permissionDecision" not in h and c.startswith("[jest-guard]"): print("ctx")
else: print("broken(응답 모양)")' "$JGD/out" 2>"$T/py.err") || r="broken(응답 JSON$(_diag "$T/py.err"))"; fi
  printf '%s %s' "$r" "$(jgfield outcome reason)"; }
# jgfield <키...> — 로그 마지막 줄의 값들(앞에 줄 수). 로그가 없으면 0.
jgfield(){ python3 -c 'import json,sys
try: r = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
except FileNotFoundError: r = []
print(len(r), *[r[-1].get(k) for k in sys.argv[2:]]) if r else print(0)' "$JGD/log.jsonl" "$@" 2>"$T/py.err" || echo "?$(_diag "$T/py.err")"; }
# jcraw <id> <기대> <명령> <cwd 상대> [VAR=값...] — 모드 환경변수 없이. jc 는 enforce 로 시작한다(뒤의 VAR=값 이 덮는다).
jcraw(){ local id="$1" want="$2" cmd="$3" cw="$4"; shift 4
  jgrun "$(jgin "$cmd" "$JGD/repo/$cw")" "$@"; local got lb="${cmd%%$'\n'*}"; got=$(jgv)
  [ "$got" = "$want" ] && ok "$id: [$lb] @$cw → $want" || ng "$id: [$lb] @$cw 판정이 어긋난다: $got" "$want"; }
jc(){ local id="$1" want="$2" cmd="$3" cw="$4"; shift 4; jcraw "$id" "$want" "$cmd" "$cw" PF_JEST_GUARD=enforce "$@"; }
U='deny 1 deny unbounded-jest'

# JG1 — 안 묶인 jest 실행의 모양 하나하나(enforce → deny)
jc JG1a "$U" 'npx jest' plain
jc JG1b "$U" 'LS=1 npx jest --config=jest.config.json src/x.test.ts' f
jc JG1c "$U" './node_modules/.bin/jest src' plain
jc JG1d "$U" 'node_modules/.bin/jest' plain
jc JG1e "$U" 'node ./node_modules/jest/bin/jest.js' plain
jc JG1f "$U" 'node --max-old-space-size=4096 node_modules/.bin/jest' plain
jc JG1g "$U" 'npx --no-install jest' plain
jc JG1h "$U" 'pnpm exec jest' plain
jc JG1i "$U" 'yarn jest' plain
jc JG1j "$U" 'bunx jest' plain
jc JG1k "$U" 'npm exec -- jest' plain
jc JG1l "$U" 'yarn run jest' plain

# JG2 — npm test 류는 작업 디렉터리 package.json 의 scripts.test 에 jest 가 있을 때만
jc JG2a "$U" 'npm test' a
jc JG2b "$U" 'npm run test' a
jc JG2c "$U" 'npm t' a
jc JG2d "$U" 'yarn test' a
jc JG2e "$U" 'pnpm test' a
jc JG2f "$U" 'npm test' a/sub     # package.json 이 없는 하위 디렉터리 — 위로 올라가 찾는다
jc JG2g '- 0' 'npm test' b        # scripts.test 가 jest 가 아니다
jc JG2h '- 0' 'npm test' plain    # package.json 이 없다
jc JG2i '- 1 allow bounded-flag' 'npm test -- --maxWorkers=2' a
jc JG2j '- 1 allow bounded-flag' 'npm test' c          # scripts.test 문자열이 이미 묶는다
jc JG2k '- 1 allow bounded-config-file' 'npm test' d   # scripts.test 가 가리키는 JSON 설정이 maxWorkers 를 정한다
jc JG2l "$U" 'npm test -w pkg' a            # npm 의 -w 는 workspace — `--` 앞 인자는 jest 에 가지 않는다
jc JG2m "$U" 'pnpm test --maxWorkers=2' a   # pnpm 도 `--` 앞은 자기 옵션
jc JG2n '- 1 allow bounded-flag' 'yarn test --maxWorkers=2' a   # yarn 은 뒤 인자를 그대로 넘긴다
jc JG2o '- 0' 'bun test' a                  # bun test 는 scripts.test 가 아니라 bun 내장 러너다
jc JG2p "$U" 'bun run test' a               # bun run test 는 scripts.test 를 돈다
jc JG2q "$U" 'timeout 60 npx jest' plain    # timeout·sudo 접두를 건너뛴다
jc JG2r "$U" 'timeout -s KILL 60 npx jest' plain
jc JG2s "$U" 'sudo -u x npx jest' plain
jc JG2t '- 1 allow bounded-flag' 'timeout 60 npx jest -i' plain
jc JG2u '- 0' 'command -v jest >/dev/null && echo y' plain   # command -v·-V 는 존재 확인 — 실행이 아니다
jc JG2v '- 0' 'command -V jest' plain
jc JG2w "$U" 'command jest' plain                              # 옵션 없는 command 는 실행이다
jc JG2x "$U" 'nice -n5 npx jest' plain
jc JG2z '- 1 allow bounded-config-file' 'npm test' d/sub      # scripts.test 의 상대 --config 는 패키지 루트 기준
jc JG3za "$U" 'npx jest -- --maxWorkers=2' plain   # jest 는 `--` 뒤를 경로 패턴으로 읽는다 — 안 묶였다
jc JG3zb "$U" 'npx jest -- -i' plain
jc JG3zc "$U" 'npx jest -t "-w" src' plain           # 값을 받는 옵션의 값은 플래그가 아니다
jc JG3zd '- 1 allow bounded-flag' 'npx jest -t foo --maxWorkers=2' plain
jc JG3ze '- 1 allow bounded-flag' 'npx jest --bail --maxWorkers=2' plain   # --bail 은 값이 선택 — 뒤 플래그를 먹지 않는다
jc JG3zf '- 1 allow bounded-flag' 'npx jest --bail --runInBand' plain
jc JG3zg '- 1 allow bounded-flag' 'npx jest --bail 3 -i' plain
jc JG3zh '- 1 allow bounded-flag' 'npx jest --run-in-band' plain             # 케밥 표기
jc JG3zi '- 1 allow bounded-flag' 'npx jest --max-workers=2' plain
jc JG3zj '- 1 allow bounded-flag' 'npx jest --list-tests' plain
jc JG3zk '- 1 allow bounded-flag' 'npx jest --watch-all' plain
jc JG3zl '- 1 allow bounded-flag' 'npx jest -h' plain
jc JG3zm '- 1 allow bounded-flag' 'npm run jest -- --maxWorkers=2' sj      # scripts.jest 가 있으면 test 와 같은 규칙
jc JG3zn "$U" 'npm run jest' sj
jc JG3zo "$U" 'npm run jest --maxWorkers=2' sj                             # npm 은 `--` 앞 인자를 자기 옵션으로 먹는다

# JG3 — 묶는 플래그 하나하나 → allow(bounded-flag)
for _f in '--maxWorkers 2' '--maxWorkers=2' '--maxWorkers=50%' '-w 2' '-w=2' '--runInBand' '-i' '--watch' '--watchAll' '--listTests' '--version' '--help' '--showConfig'; do
  jc "JG3[$_f]" '- 1 allow bounded-flag' "npx jest $_f" plain
done
jc JG3x '- 1 allow bounded-flag' 'LS=1 node_modules/.bin/jest --runInBand src' plain
jc JG3y "$U" 'npx jest --maxWorkersFoo' plain    # 접두 일치로 통과시키지 않는다

# JG4 — 설정이 maxWorkers 를 정하면 allow, 못 읽는 설정(js)·정하지 않은 설정은 안 묶인 것
jc JG4a '- 1 allow bounded-config-default' 'npx jest' e
jc JG4b "$U" 'npx jest' f
jc JG4c '- 1 allow bounded-config-package' 'npx jest' h
jc JG4d '- 1 allow bounded-config-file' 'npx jest --config=jest.config.json' e
jc JG4e '- 1 allow bounded-config-file' 'npx jest -c jest.config.json' e
jc JG4f "$U" 'npx jest --config=jest.config.js' g
jc JG4g '- 1 allow bounded-config-inline' "npx jest --config='{\"maxWorkers\":2}'" plain
jc JG4h "$U" "npx jest --config='{\"testEnvironment\":\"node\"}'" e   # --config 가 있으면 기본 설정으로 되돌아가지 않는다

# JG5 — cd 추적: 같은 `npx jest` 도 cd 한 디렉터리의 설정으로 판정한다
jc JG5a "$U" 'cd ../f && npx jest' e
jc JG5b '- 1 allow bounded-config-default' 'cd ../e && npx jest' f
jc JG5c "$U" 'cd ../a/sub; npx jest' e      # ; 로 이은 경우·설정 없는 하위 디렉터리로 옮기면 e 의 설정은 더 안 쓰인다
jc JG5d '- 1 allow bounded-config-default' 'cd /nonexistent-dir-jg && npx jest' e   # 없는 디렉터리는 cwd 를 바꾸지 않는다

# JG6 — 앞 접두·연결·래퍼
jc JG6a "$U" 'env FOO=1 npx jest' plain
jc JG6b "$U" 'time npx jest' plain
jc JG6c "$U" 'nice -n 5 npx jest' plain
jc JG6d "$U" 'NODE_OPTIONS=--max-old-space-size=4096 LS=1 npx jest' plain
jc JG6e "$U" 'npx jest 2>&1 | tail -5' plain
jc JG6f "$U" 'true && npx jest; echo done' plain
jc JG6g "$U" "echo start
npx jest
echo end" plain
jc JG6h "$U" "bash -c 'npx jest'" plain
jc JG6i "$U" 'sh -c "cd ../f && npx jest"' e
jc JG6j '- 1 allow bounded-flag' "bash -c 'npx jest --runInBand'" plain
jc JG6k "$U" '(cd ../f && npx jest)' e
jc JG6l "$U" 'if true; then npx jest; fi' plain

# JG7 — 모드: 기본·off → 침묵(로그 없음), warn → additionalContext, enforce → deny, 잘못된 값 → off, 환경변수 > config > 오버레이
jcraw JG7a '- 0' 'npx jest' plain
jcraw JG7b '- 0' 'npx jest' plain PF_JEST_GUARD=off
jcraw JG7c 'warn 1 warn unbounded-jest' 'npx jest' plain PF_JEST_GUARD=warn
jcraw JG7d "$U" 'npx jest' plain PF_JEST_GUARD=enforce
jcraw JG7e '- 0' 'npx jest' plain PF_JEST_GUARD=banana
jcraw JG7f '- 0' 'npx jest' plain PF_JEST_GUARD=ENFORCE
jcraw JG7g '- 0' 'npx jest' plain PF_JEST_GUARD=
jcraw JG7h "$U" 'npx jest' plain PF_CONFIG="$JGD/cfg-enforce.json"
_e=$(jgfield modeSource mode); [ "$_e" = "1 config enforce" ] && ok "JG7i: config.json 의 jestGuard → modeSource=config" || ng "JG7i: 모드 출처가 어긋난다: $_e" "1 config enforce"
jcraw JG7j '- 0' 'npx jest' plain PF_CONFIG="$JGD/cfg-enforce.json" PF_JEST_GUARD=off     # 환경변수가 config 를 이긴다
jcraw JG7k 'warn 1 warn unbounded-jest' 'npx jest' plain PF_CONFIG="$JGD/cfg-enforce.json" PF_JEST_GUARD=warn
jcraw JG7l "$U" 'npx jest' plain PF_OVERLAY_DIR="$JGD/ov"
_e=$(jgfield modeSource mode); [ "$_e" = "1 overlay enforce" ] && ok "JG7m: 오버레이 edit-guard.json 의 jestGuard → modeSource=overlay" || ng "JG7m: 모드 출처가 어긋난다: $_e" "1 overlay enforce"
jcraw JG7n '- 0' 'npx jest' plain PF_OVERLAY_DIR="$JGD/ov" PF_JEST_GUARD=off
_e=$(jgfield modeSource mode); [ "$_e" = "0" ] && ok "JG7o: off 는 로그도 쓰지 않는다" || ng "JG7o: off 인데 로그가 남았다: $_e" "0"
jc JG7p "$U" 'npx jest' plain
_e=$(jgfield modeSource form); [ "$_e" = "1 env npx" ] && ok "JG7q: 로그에 모드 출처(env)·형태(npx)" || ng "JG7q: 로그 필드가 어긋난다: $_e" "1 env npx"
# 사유 문구: 해결(--maxWorkers=2)·이유(워커 수·GB)·끄는 법
jc JG7r "$U" 'npm test' a
_why=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["hookSpecificOutput"]["permissionDecisionReason"])' "$JGD/out" 2>"$T/py.err")
case "$_why" in *'1.5~2.5GB'*'--maxWorkers=2'*'npm test -- --maxWorkers=2'*jestGuard*) ok "JG7s: deny 사유에 --maxWorkers=2·npm test -- 형태·워커 메모리·끄는 법" ;; *) ng "JG7s: 사유 문구가 어긋난다: $_why" "--maxWorkers=2 · npm test -- --maxWorkers=2 · 1.5~2.5GB · jestGuard" ;; esac

# JG8 — pkill·killall: 막지 않는다(warn·enforce 모두 ctx), jest-worker·processChild 를 함께 겨누면 침묵
_c='ctx 1 context pkill-parent-only'
jc JG8a "$_c" 'pkill -f "jest --config"' plain
jc JG8b "$_c" 'pkill -9 -f jest' plain
jc JG8c "$_c" 'killall jest' plain
jcraw JG8d "$_c" 'pkill -f "jest --config"' plain PF_JEST_GUARD=warn
jc JG8e '- 0' 'pkill -f jest-worker' plain
jc JG8f '- 0' 'pkill -f "jest|processChild"' plain
jc JG8g '- 0' 'pkill -f node' plain
jc JG8h '- 0' 'pkill -f "jest --config"' plain PF_JEST_GUARD=off
jc JG8i "$U" 'pkill -f jest; npx jest' plain     # 둘이 겹치면 deny 하고 사유에 pkill 안내도 싣는다
_why=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["hookSpecificOutput"]["permissionDecisionReason"])' "$JGD/out" 2>"$T/py.err")
case "$_why" in *'pkill -f jest-worker'*) ok "JG8j: 겹친 사유에 pkill -f jest-worker 안내" ;; *) ng "JG8j: pkill 안내가 빠졌다: $_why" "pkill -f jest-worker 포함" ;; esac
jc JG8k 'ctx 1 context pkill-parent-only' 'pkill -f jest; npx jest --runInBand' plain
_why=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["hookSpecificOutput"]["additionalContext"])' "$JGD/out" 2>"$T/py.err")
case "$_why" in *'pkill -f jest-worker'*) ok "JG8l: pkill 안내 문구에 jest-worker" ;; *) ng "JG8l: 안내 문구가 어긋난다: $_why" "pkill -f jest-worker 포함" ;; esac

# JG9 — jest 가 아닌 명령은 침묵(로그도 없음)
jc JG9a '- 0' 'grep jest file.txt' plain
jc JG9b '- 0' 'cat jest.config.json' plain
jc JG9c '- 0' 'echo "npx jest"' plain
jc JG9d '- 0' 'ls -la' plain
jc JG9e '- 0' 'git commit -m "docs: npx jest 는 --maxWorkers 와 함께"' plain
jc JG9f '- 0' "cat <<'EOF'
npx jest
npm test
EOF" plain
jc JG9g '- 0' '# npx jest' plain
jc JG9h '- 0' 'npm install --save-dev jest' plain
jc JG9i '- 0' 'git status' plain
jc JG9j '- 0' 'node scripts/run.js' plain

# JG10 — fail-open: 깨진 입력·못 읽는 명령은 출력 없이 exit 0
jgrun 'not json' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "- 1 error JSONDecodeError" ] && ok "JG10a: 깨진 JSON 입력 → 출력 없음·exit 0(로그 error)" || ng "JG10a: 깨진 입력 처리가 어긋난다: $_e" "- 1 error JSONDecodeError"
jgrun '[1,2]' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "- 1 error ValueError" ] && ok "JG10b: 객체가 아닌 JSON → 출력 없음·exit 0" || ng "JG10b: 어긋난다: $_e" "- 1 error ValueError"
jgrun '' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "- 1 error JSONDecodeError" ] && ok "JG10c: 빈 입력 → 출력 없음·exit 0" || ng "JG10c: 어긋난다: $_e" "- 1 error JSONDecodeError"
jgrun 'not json'; _e=$(jgv)
[ "$_e" = "- 0" ] && ok "JG10d: off 면 깨진 입력도 로그를 안 쓴다" || ng "JG10d: 어긋난다: $_e" "- 0"
jc JG10e '- 0' 'npx jest "unclosed' plain       # 짝 없는 따옴표 — 셸 파싱 실패는 통과
jc JG10f '- 0' "echo 'a; npx jest" plain
jgrun '{"tool_name":"Bash","tool_input":{},"cwd":"/"}' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "- 0" ] && ok "JG10g: command 없음 → 침묵" || ng "JG10g: 어긋난다: $_e" "- 0"
jgrun '{"tool_name":"Edit","tool_input":{"command":"npx jest"},"cwd":"/"}' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "- 0" ] && ok "JG10h: Bash 가 아닌 도구 → 침묵" || ng "JG10h: 어긋난다: $_e" "- 0"
jgrun '{"tool_name":"Bash","tool_input":{"command":"npx jest \udcff"},"cwd":"/"}' PF_JEST_GUARD=enforce; _e=$(jgv)
[ "$_e" = "$U" ] && ok "JG10i: 비UTF-8 바이트가 든 명령도 deny 로 끝나고 stderr 가 없다" || ng "JG10i: 비UTF-8 명령 처리가 어긋난다: $_e" "$U"
python3 -c 'import json,sys; json.loads(open(sys.argv[1], "rb").read().decode("utf-8"))' "$JGD/out" 2>"$T/py.err" \
  && ok "JG10j: 출력이 UTF-8 로 해석되는 JSON 이다" || ng "JG10j: 출력이 UTF-8 JSON 이 아니다$(_diag "$T/py.err")" "UTF-8 JSON"

# JG11 — 로그에 명령 문자열을 남기지 않는다
jc JG11a "$U" 'SECRETVAL_JG=zq9x7 npx jest zzqq-pattern-jg' plain
if grep -q 'zzqq-pattern-jg\|zq9x7\|SECRETVAL_JG' "$JGD/log.jsonl"; then ng "JG11b: 로그에 명령 조각이 남았다" "명령 문자열 없음"; else ok "JG11b: 로그에 명령 조각(인자·환경변수 값)이 없다"; fi
if grep -q 'zzqq-pattern-jg\|zq9x7' "$JGD/out"; then ng "JG11c: 응답에 명령 조각이 실렸다" "명령 문자열 없음"; else ok "JG11c: 응답에 명령 조각이 없다"; fi

# JG12 — 서브에이전트(agent_type)도 같은 판정, 로그에 agentType
jgrun "$(python3 -c 'import json,sys
print(json.dumps({"tool_name":"Bash","tool_input":{"command":"npx jest"},"cwd":sys.argv[1],"agent_id":"a1","agent_type":"implementer"}))' "$JGD/repo/plain")" PF_JEST_GUARD=enforce
_e="$(jgv) $(jgfield agentType)"
[ "$_e" = "deny 1 deny unbounded-jest 1 implementer" ] && ok "JG12: 서브에이전트도 deny, 로그 agentType=implementer" || ng "JG12: 서브에이전트 판정이 어긋난다: $_e" "deny 1 deny unbounded-jest 1 implementer"

# JG13 — 등록: settings.hooks.json 의 PreToolUse(Bash)에 jest-guard.sh 가 하나(timeout 5), 훅은 실행 가능
_jr=$(python3 - "$_mt_repo/settings.hooks.json" 2>"$T/py.err" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
n = [(b.get("matcher"), h.get("timeout")) for b in d["hooks"].get("PreToolUse", []) for h in b.get("hooks", []) if "jest-guard.sh" in h.get("command", "")]
post = [1 for b in d["hooks"].get("PostToolUse", []) for h in b.get("hooks", []) if "jest-guard.sh" in h.get("command", "")]
print(n, len(post))
PY
)
[ "$_jr" = "[('Bash', 5)] 0" ] && ok "JG13a: settings.hooks.json 의 PreToolUse 에 jest-guard.sh 가 하나(matcher Bash, timeout 5)" \
  || ng "JG13a: 등록이 어긋난다: $_jr$(_diag "$T/py.err")" "[('Bash', 5)] 0"
[ -x "$_mt_repo/hooks/jest-guard.sh" ] && ok "JG13b: hooks/jest-guard.sh 가 실행 가능" || ng "JG13b: 실행 권한이 없다" "x 비트"
