#!/bin/bash
# PreToolUse(Bash) — 세션이 직접 돌리는 jest 의 워커 수를 묶고, 부모만 죽이는 pkill 을 알린다.
#
# 결론: jest 는 `--maxWorkers` 가 없으면 워커를 CPU 수-1 개 띄운다(15코어 맥에서 14개). ts-jest 워커는 개당
# 1.5~2.5GB 라 한 번에 수십 GB 를 쥔다. 게이트 안의 jest 는 run-tests.py 가 묶었지만(DECISIONS.md 2026-12-09
# 「결정론 테스트 실행 — jest 메모리 상한」) 세션·서브에이전트가 Bash 로 `npx jest`·`npm test` 를 돌리는 것은
# 그 밖이다. 또 `pkill -f "jest --config"` 는 jest 부모만 죽여 워커(`jest-worker/build/workers/processChild.js`)가
# 고아로 남는다. 수치·결정은 DECISIONS.md 2026-12-09 「Bash 로 직접 돌리는 jest 가드」.
#
# 판정(명령을 따옴표·히어독을 지키며 `; & | ( ) 백틱 줄바꿈` 으로 단순 명령으로 쪼개 하나씩 본다):
#   1. 워커 수가 묶이지 않은 jest 실행 → deny(enforce) / additionalContext(warn). jest 실행의 모양:
#        jest · */node_modules/.bin/jest · npx|bunx|pnpx [옵션] jest · npm|pnpm|yarn|bun exec|dlx|run|<없음> jest ·
#        node […/node_modules/.bin/jest | …/jest/bin/jest.js] · npm|pnpm|yarn|bun test|t|tst|run test 이고
#        작업 디렉터리 package.json 의 scripts.test 에 jest 가 있을 때(scripts.test 문자열과 넘긴 인자를 함께 본다)
#      묶임(allow): 인자에 --maxWorkers[=…] · --max-workers[=…] · -w · -w=… · --runInBand · -i · --watch · --watchAll ·
#        --listTests · --version · --help · --showConfig 중 하나, 또는 쓰이는 jest 설정이 maxWorkers 를 정함
#        (`--config=<파일>`/`-c <파일>` 이 JSON 이면 그 파일, 인라인 `{…}` JSON 이면 그것, 없으면 가장 가까운 package.json 이 있는
#        디렉터리의 jest.config.json, 그다음 그 package.json 의 `jest.maxWorkers`. JSON 이 아닌 설정(js·ts)은 읽지 않고 안 묶인 것으로 본다).
#      앞의 `VAR=값`·`env`·`time`·`command`·`exec`·`nohup`·`nice`·`timeout`·`sudo` 는 건너뛴다. `bun test` 는 bun 내장 러너라 보지 않는다.
#      npm·pnpm 의 test 는 `--` 뒤 인자만 jest 에 간다고 본다(`npm test -w pkg` 의 `-w` 는 workspace). `bash|sh|zsh -c '<문자열>'` 은 두 겹까지 푼다.
#      작업 디렉터리는 훅 입력 `cwd` 에서 시작해 앞선 `cd <경로>` 로 바꾼다(최선 — 서브셸 범위·변수 경로는 못 따른다).
#   2. jest 를 가리키는 `pkill`·`killall` 인데 패턴에 jest-worker·processChild 가 없음 → 막지 않는다.
#      warn·enforce 둘 다 additionalContext 로 "워커가 남으니 `pkill -f jest-worker` 도 하라" 고 알린다.
#   그 밖: 출력 없음, exit 0. jest 실행으로 알아본 명령이 묶여 있을 때만 allow 를 기록한다(Bash 호출마다 쓰면 로그가 터진다).
#
# 모드(off|warn|enforce, 그 밖의 값은 off): 환경변수 `PF_JEST_GUARD`(설정돼 있으면) > 설치본 config.json 의
# `jestGuard`(머신 로컬 탈출구, 비었으면 다음) > 오버레이 루트의 `edit-guard.json` 의 `jestGuard` > 기본 off.
# 엔진은 공개라 기본은 끈다 — 켜는 것은 오버레이·머신 몫이다(main-edit-guard 와 같은 원칙·같은 해석).
# config.json 위치는 `PF_CONFIG`(테스트 주입점)가 있으면 그것, 아니면 ~/.claude/skills/preflight/config.json.
# 로그는 `PF_LOG`(없으면 ~/.claude/preflight-log.jsonl) 에 event=jest-guard 한 줄. **명령 문자열은 쓰지 않는다**(형태 `form` 만).
#
# fail-open: 입력 파싱 실패·셸 파싱 실패(짝 없는 따옴표 등)·예외는 출력 없이 통과한다. 이 훅이 고장 나 모든 Bash 가
# 막히면 고칠 수단(Bash)까지 막힌다.
#
# CONTRACT: hook-emits-bytes-not-str (정본 hooks/preflight-gate.sh) — 출력은 `print` 가 아니라 바이트로 쓴다.
# 사유 문구에 명령 문자열을 넣지 않으므로 비UTF-8 경로가 출력에 실리지 않지만, 같은 방식으로 쓴다.
#
# 한계: 스크립트·Makefile 이 내부에서 jest 를 부르는 경우, 서브셸 범위의 cd, 변수·명령 치환으로 만든 명령, 큰따옴표 안의 `$(…)`,
# 두 겹을 넘는 `bash -c`, 값을 받는 패키지 매니저 옵션(`npm --prefix`·`pnpm --filter`·`yarn --cwd`·`-C`)이 앞에 온 형태,
# `test` 가 아닌 이름의 스크립트(`npm run test:cov`), 셸에 히어독·here-string·파이프로 넘긴 명령(`bash <<EOF`·`bash <<< …`·`… | bash`),
# 산술 시프트 `$((1<<2))` 뒤의 줄(히어독 시작으로 읽힌다), `stdbuf` 같은 목록 밖 래퍼는 jest 실행으로 알아보지 못하고 그냥 지나간다. scripts.test 는 문자열 전체를 jest 인자로 본다(`tsc -w && jest` 의 `-w` 오인).
# JS·TS 로 된 jest 설정은 읽지 않으므로 그 설정이 maxWorkers 를 정해도 안 묶인 것으로 본다(거부되면 플래그를 붙여 푼다).
# 명령을 몰래 고쳐 쓰지 않는다 — PreToolUse 는 입력을 바꿀 수 있지만 모델이 쓴 명령이 조용히 달라지면 결과를 읽을 때 속는다.
input=$(cat 2>/dev/null) || exit 0

PF_HOOK_INPUT="$input" CC_HOOK="${BASH_SOURCE[0]}" python3 - 2>/dev/null <<'PY' || true
import json, os, re, shlex, sys, time

HOME = os.environ.get("HOME") or os.path.expanduser("~")
# 관측 로그 자리는 Claude Code 어댑터(<설치 루트>/skills/preflight/adapters/claude-code)가 정한다. 설치 루트는 이 훅의 부모다.
# 어댑터를 못 읽으면 LOG 가 None 이라 log() 의 open 이 실패하고 삼켜진다 — 판정은 그대로 간다.
def _log_path():
    try:
        sys.dont_write_bytecode = True
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(os.environ["CC_HOOK"]))), "skills", "preflight", "adapters", "claude-code"))
        import paths as _ccp
        return _ccp.log_path()
    except Exception:
        return None
LOG = _log_path()
CFG = os.environ.get("PF_CONFIG") or os.path.join(HOME, ".claude/skills/preflight/config.json")
MODES = ("off", "warn", "enforce")

def expand(p):
    p = str(p)
    if p.startswith("$HOME"):
        return HOME + p[len("$HOME"):]
    if p.startswith("~"):
        return HOME + p[1:]
    return p

def load(p):
    try:
        with open(p, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}

cfg = load(CFG)
# 오버레이 루트 — lib.sh pf_overlay_dir 와 같은 해석(main-edit-guard.sh 와 동일): PF_OVERLAY_DIR 가 설정돼 있으면 그 값
# (빈 값 = 없음), 아니면 config.json 의 overlayDir. 앞 $HOME·~ 전개.
ovroot = os.environ["PF_OVERLAY_DIR"] if "PF_OVERLAY_DIR" in os.environ else (cfg.get("overlayDir") or "")
ov = load(os.path.join(expand(ovroot), "edit-guard.json")) if ovroot else {}

def resolve_mode():
    if "PF_JEST_GUARD" in os.environ:
        v, src = os.environ["PF_JEST_GUARD"], "env"
    elif cfg.get("jestGuard"):
        v, src = cfg["jestGuard"], "config"
    elif ov.get("jestGuard"):
        v, src = ov["jestGuard"], "overlay"
    else:
        v, src = "off", "default"
    return (v if v in MODES else "off"), src

rec = {"ts": int(time.time()), "event": "jest-guard", "outcome": None, "reason": None,
       "mode": None, "modeSource": None, "tool": None, "agentType": None, "sessionId": None,
       "form": None, "pkill": False}

def jdump(o):
    # CONTRACT: json-out-is-one-function (정본은 skills/preflight/lib.sh) — 비UTF-8 은 ASCII 이스케이프로
    s = json.dumps(o, ensure_ascii=False)
    try:
        s.encode("utf-8")
    except UnicodeEncodeError:
        s = json.dumps(o, ensure_ascii=True)
    return s

def log():
    try:
        with open(LOG, "a") as f:
            f.write(jdump(rec) + "\n")
    except Exception:
        pass

# ---- 명령 쪼개기 ------------------------------------------------------------------------------------------------

HEREDOC = re.compile(r"<<(-?)\s*(?:'([^']*)'|\"([^\"]*)\"|\\?([A-Za-z0-9_]+))")

def split_commands(cmd):
    """따옴표·백슬래시·히어독·주석을 지키며 `; & | ( ) 백틱 줄바꿈` 에서 자른다. `2>&1`·`&>` 의 &는 자르지 않는다."""
    segs, cur, i, n, q, pending = [], [], 0, len(cmd), None, []
    def flush():
        s = "".join(cur).strip()
        cur.clear()
        if s:
            segs.append(s)
    while i < n:
        c = cmd[i]
        if q == "'":
            cur.append(c)
            if c == "'":
                q = None
            i += 1
            continue
        if q == '"':
            if c == "\\" and i + 1 < n:
                cur.append(cmd[i:i + 2]); i += 2
                continue
            cur.append(c)
            if c == '"':
                q = None
            i += 1
            continue
        if c == "\\" and i + 1 < n:
            if cmd[i + 1] == "\n":
                cur.append(" ")
            else:
                cur.append(cmd[i:i + 2])
            i += 2
            continue
        if c in "'\"":
            q = c; cur.append(c); i += 1
            continue
        if c == "#" and (not cur or cur[-1] in " \t"):
            while i < n and cmd[i] != "\n":
                i += 1
            continue
        if c == "<" and cmd.startswith("<<", i) and not cmd.startswith("<<<", i):
            m = HEREDOC.match(cmd, i)
            if m:
                pending.append((m.group(1) == "-", m.group(2) or m.group(3) or m.group(4) or ""))
                cur.append(cmd[i:m.end()]); i = m.end()
                continue
        if c == "\n":
            flush(); i += 1
            for dash, delim in pending:        # 히어독 본문은 명령이 아니다 — 끝 줄까지 건너뛴다
                while i < n:
                    eol = cmd.find("\n", i)
                    line = cmd[i:eol if eol >= 0 else n]
                    i = eol + 1 if eol >= 0 else n
                    if (line.lstrip("\t") if dash else line) == delim:
                        break
            pending = []
            continue
        if c == "&" and ((cur and cur[-1] in "<>") or cmd[i + 1:i + 2] == ">"):
            cur.append(c); i += 1
            continue
        if c in ";&|()`":
            flush(); i += 1
            continue
        cur.append(c); i += 1
    flush()
    return segs

# ---- 토큰 정리 --------------------------------------------------------------------------------------------------

ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
KEYWORDS = ("if", "then", "do", "else", "elif", "while", "until", "!", "{", "}")

def base(t):
    return os.path.basename(t.rstrip("/"))

def strip_prefix(tk):
    tk = list(tk)
    while tk:
        t, b = tk[0], base(tk[0])
        if ASSIGN.match(t) or b in KEYWORDS or b in ("time", "command", "exec", "nohup"):
            tk.pop(0)
            while b in ("time", "command") and tk and tk[0].startswith("-"):
                o = tk.pop(0)
                if b == "command" and re.fullmatch(r"-[pvV]*[vV][pvV]*", o):
                    return []             # command -v|-V — 실행이 아니라 존재 확인이다
        elif b == "env":
            tk.pop(0)
            while tk and (tk[0].startswith("-") or ASSIGN.match(tk[0])):
                o = tk.pop(0)
                if o in ("-u", "-C", "-S") and tk:
                    tk.pop(0)
        elif b == "timeout":
            # timeout [옵션] <시간> 명령 — -s/-k 는 값을 받는다
            tk.pop(0)
            while tk and tk[0].startswith("-"):
                o = tk.pop(0)
                if o in ("-s", "--signal", "-k", "--kill-after") and tk:
                    tk.pop(0)
            if tk:
                tk.pop(0)
        elif b == "sudo":
            tk.pop(0)
            while tk and tk[0].startswith("-"):
                o = tk.pop(0)
                if o in ("-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-U") and tk:
                    tk.pop(0)
        elif b == "nice":
            tk.pop(0)
            if tk and tk[0] == "-n" and len(tk) > 1:
                del tk[:2]
            elif tk and re.fullmatch(r"-\d+|-n-?\d+|--adjustment=-?\d+", tk[0]):
                tk.pop(0)
        else:
            break
    return tk

# ---- jest 실행 알아보기 -----------------------------------------------------------------------------------------

NODE_JEST = re.compile(r"(?:^|/)node_modules/\.bin/jest$|(?:^|/)jest(?:-cli)?/bin/jest\.js$")
PM = ("npm", "pnpm", "yarn", "bun")
SCRIPT_TEST = ("test", "t", "tst")

def positional(tk, i, skip_dashdash=True):
    """tk[i:] 에서 옵션(-로 시작)을 건너뛰고 첫 위치 인자의 위치를 돌려준다. 없으면 None."""
    while i < len(tk):
        t = tk[i]
        if t == "--" and skip_dashdash:
            i += 1
        elif t.startswith("-"):
            i += 1
        else:
            return i
    return None

def is_jest_word(t):
    return base(t) == "jest" or t.startswith("jest@")

def find_pkg_dir(cwd):
    """cwd 에서 위로 올라가며 package.json 이 있는 가장 가까운 디렉터리. .git 이 있는 디렉터리에서 멈춘다(최대 8단)."""
    d = cwd
    for _ in range(8):
        if os.path.isfile(os.path.join(d, "package.json")):
            return d
        if os.path.exists(os.path.join(d, ".git")):
            return None
        p = os.path.dirname(d)
        if p == d:
            return None
        d = p
    return None

def script_test(cwd, name="test"):
    d = find_pkg_dir(cwd)
    if not d:
        return None
    s = (load(os.path.join(d, "package.json")).get("scripts") or {}).get(name)
    return s if isinstance(s, str) else None

def detect(tk, cwd):
    """단순 명령(접두 제거 뒤)이 jest 를 부르면 (형태, 인자 목록) 을, 아니면 None."""
    if not tk:
        return None
    b = base(tk[0])
    if b == "jest":
        return "direct", tk[1:]
    if b in ("npx", "bunx", "pnpx"):
        i = 1
        while i < len(tk) and tk[i].startswith("-"):
            i += 2 if tk[i] in ("-p", "--package", "-c", "--call") else 1
        if i < len(tk) and is_jest_word(tk[i]):
            return "npx", tk[i + 1:]
        return None
    if b in ("node", "nodejs"):
        i = 1
        while i < len(tk) and tk[i].startswith("-"):
            i += 2 if tk[i] in ("-r", "--require", "--loader", "--import", "--experimental-loader") else 1
        if i < len(tk) and NODE_JEST.search(tk[i]):
            return "node", tk[i + 1:]
        return None
    if b in PM:
        i = positional(tk, 1, skip_dashdash=False)
        if i is None:
            return None
        sub = tk[i]
        if sub in ("exec", "dlx", "x"):
            j = positional(tk, i + 1)
            if j is not None and is_jest_word(tk[j]):
                return b + "-exec", tk[j + 1:]
            return None
        if sub == "jest" and b != "npm":
            return b + "-jest", tk[i + 1:]
        if sub in ("run", "run-script", "run-s"):
            j = positional(tk, i + 1)
            if j is None:
                return None
            if tk[j] == "jest":
                # `run jest` 는 package.json 의 jest 스크립트다(있으면 test 와 같은 규칙), 없으면 yarn 처럼 바이너리로 본다
                if script_test(cwd, "jest") is not None:
                    return script_args(tk, j, b, cwd, "jest")
                return b + "-jest", tk[j + 1:]
            if tk[j] in SCRIPT_TEST:
                return script_args(tk, j, b, cwd)
            return None
        if sub in SCRIPT_TEST and b != "bun":   # `bun test` 는 scripts.test 가 아니라 bun 내장 러너다
            return script_args(tk, i, b, cwd)
    return None

def script_args(tk, i, b, cwd, name="test"):
    s = script_test(cwd, name)
    if not s or not re.search(r"\bjest\b", s):
        return None
    try:
        st = shlex.split(s)
    except ValueError:
        st = s.split()
    rest = tk[i + 1:]
    if b in ("npm", "pnpm"):
        # npm·pnpm 은 `--` 앞의 인자를 자기 옵션으로 먹는다(`-w` 는 workspace) — jest 에 가는 것은 `--` 뒤뿐이다
        rest = rest[rest.index("--") + 1:] if "--" in rest else []
    return b + "-test", st + rest

# ---- 묶임 판정 --------------------------------------------------------------------------------------------------

FLAGS = {"--maxWorkers", "-w", "--runInBand", "-i", "--watch", "--watchAll", "--listTests",
         "--version", "-v", "--help", "-h", "--showConfig"}

# 값을 받는 jest 옵션. 패턴 옵션(-t 등)은 값이 `-` 로 시작해도 값이다(`-t "-w"`). 그 밖의 옵션은 다음 토큰이 `-` 로 시작하지 않을
# 때만 값으로 건너뛴다 — `--bail [n]` 처럼 값이 선택인 옵션 뒤의 플래그(`--bail --maxWorkers=2`)를 먹지 않게.
PATTERN_OPTS = {"-t", "--testNamePattern", "--testPathPattern", "--testPathIgnorePatterns"}
VALUE_OPTS = {"-c", "--config", "--outputFile", "--reporters", "--selectProjects", "--shard", "--testTimeout", "--rootDir",
              "--roots", "--testMatch", "--testRegex", "--coverageDirectory", "--cacheDirectory", "--setupFiles",
              "--setupFilesAfterEnv", "--testEnvironment", "--testRunner", "--seed", "--bail", "--filter", "--projects"}

def camel(a):
    """--run-in-band → --runInBand (jest 는 케밥 표기도 받는다). `=값` 은 그대로 둔다."""
    if not a.startswith("--"):
        return a
    k, eq, v = a[2:].partition("=")
    return "--" + re.sub(r"-([a-z])", lambda m: m.group(1).upper(), k) + eq + v

def flag_bound(args):
    """`--` 앞의 jest 플래그만 본다 — jest 는 `--` 뒤를 테스트 경로 패턴으로 읽는다(`npx jest -- --maxWorkers=2` 는 안 묶인다)."""
    k = 0
    while k < len(args):
        a = camel(args[k])
        if a == "--":
            break
        if a in PATTERN_OPTS:
            k += 2
            continue
        if a in VALUE_OPTS:
            k += 2 if k + 1 < len(args) and not args[k + 1].startswith("-") else 1
            continue
        if a in FLAGS or a.startswith(("--maxWorkers=", "-w=")) or re.fullmatch(r"-w\d+", a):
            return a
        k += 1
    return None

def config_arg(args):
    """--config=<값> · --config <값> · -c <값> · -c=<값> → 값. 없으면 None. 마지막 것이 이긴다."""
    v = None
    for k, a in enumerate(args):
        if a.startswith("--config=") or a.startswith("-c="):
            v = a.split("=", 1)[1]
        elif a in ("--config", "-c") and k + 1 < len(args):
            v = args[k + 1]
    return v

def has_workers(obj):
    return isinstance(obj, dict) and obj.get("maxWorkers") not in (None, "")

def config_bound(args, cwd):
    """쓰이는 jest 설정이 maxWorkers 를 정하면 그 출처 이름을, 아니면 None."""
    c = config_arg(args)
    if c:
        if c.lstrip().startswith("{"):
            try:
                return "config-inline" if has_workers(json.loads(c)) else None
            except ValueError:
                return None
        p = os.path.join(cwd, expand(c))
        if p.endswith(".json"):
            return "config-file" if has_workers(load(p)) else None
        return None                      # JSON 이 아닌 설정은 읽지 않는다 = 안 묶인 것
    d = find_pkg_dir(cwd) or cwd
    jc = os.path.join(d, "jest.config.json")
    if os.path.isfile(jc):
        return "config-default" if has_workers(load(jc)) else None
    if has_workers(load(os.path.join(d, "package.json")).get("jest")):
        return "config-package"
    return None

# ---- 한 번 훑기 -------------------------------------------------------------------------------------------------

def analyze(cmd, cwd, depth, found):
    for seg in split_commands(cmd):
        try:
            tk = shlex.split(seg)
        except ValueError:
            continue                      # 짝 없는 따옴표 등 — 이 조각은 fail-open
        tk = strip_prefix(tk)
        if not tk:
            continue
        b = base(tk[0])
        if b == "cd":
            if len(tk) >= 2 and "$" not in tk[1] and tk[1] != "-":
                np = os.path.normpath(os.path.join(cwd, expand(tk[1])))
                if os.path.isdir(np):
                    cwd = np
            continue
        if b in ("bash", "sh", "zsh") and depth < 2:
            for k, a in enumerate(tk[1:], 1):
                if re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", a) and k + 1 < len(tk):
                    analyze(tk[k + 1], cwd, depth + 1, found)
                    break
            continue
        if b in ("pkill", "killall"):
            pat = " ".join(t for t in tk[1:] if not t.startswith("-"))
            if re.search(r"jest", pat, re.I) and not re.search(r"jest-worker|processChild", " ".join(tk[1:])):
                found.append(("pkill", None))
            continue
        d = detect(tk, cwd)
        if d is None:
            continue
        form, args = d
        w = flag_bound(args)
        if w:
            found.append(("bounded", form, "flag"))
            continue
        # npm·yarn·pnpm·bun 의 test 는 패키지 루트에서 돈다 — scripts.test 의 상대 --config 는 그 자리 기준이다
        cb = config_bound(args, (find_pkg_dir(cwd) or cwd) if form.endswith("-test") else cwd)
        if cb:
            found.append(("bounded", form, cb))
            continue
        found.append(("unbounded", form, None))

mode = None
try:
    d = json.loads(os.environ.get("PF_HOOK_INPUT") or "")
    if not isinstance(d, dict):
        raise ValueError("input is not an object")
    mode, src = resolve_mode()
    if mode == "off":
        raise SystemExit(0)
    tool = d.get("tool_name")
    if tool not in (None, "", "Bash"):
        raise SystemExit(0)
    ti = d.get("tool_input") or {}
    cmd = ti.get("command") if isinstance(ti, dict) else None
    if not isinstance(cmd, str) or not cmd.strip():
        raise SystemExit(0)
    cwd = d.get("cwd") if isinstance(d.get("cwd"), str) and d.get("cwd") else os.getcwd()
    rec.update(mode=mode, modeSource=src, tool="Bash", agentType=d.get("agent_type") or None,
               sessionId=d.get("session_id") or None)

    found = []
    analyze(cmd, cwd, 0, found)
    unb = [f for f in found if f[0] == "unbounded"]
    pk = any(f[0] == "pkill" for f in found)
    bnd = [f for f in found if f[0] == "bounded"]

    notes = []
    if unb:
        notes.append("jest 를 워커 수 제한 없이 돌리려 한다 — `--maxWorkers` 가 없으면 워커가 CPU 수-1 개(15코어 맥에서 14개) 뜨고 "
                     "ts-jest 워커는 개당 1.5~2.5GB 라 메모리를 넘긴다(551개 테스트 실측: 기본 6,686MB, `--maxWorkers=2` 2,282MB). "
                     "`--maxWorkers=2` 를 붙여 다시 실행하라(npm·yarn·pnpm 의 test 는 `npm test -- --maxWorkers=2`). "
                     "`--runInBand`·`--watch`·`--listTests` 도 통과한다. 끄려면 jestGuard 를 off 로 둔다"
                     "(PF_JEST_GUARD 환경변수 > ~/.claude/skills/preflight/config.json > 오버레이 edit-guard.json).")
    if pk:
        notes.append("`pkill`·`killall` 로 jest 를 죽이면 부모만 죽고 워커(`jest-worker/build/workers/processChild.js`)가 고아로 남아 "
                     "수 GB 를 쥔 채 살아 있다. `pkill -f jest-worker` 도 함께 실행하라.")

    if not notes:
        if bnd:
            rec.update(outcome="allow", reason="bounded-" + bnd[0][2], form=bnd[0][1])
            log()
        raise SystemExit(0)

    msg = " ".join(notes)
    if unb:
        rec.update(reason="unbounded-jest", form=unb[0][1], pkill=pk)
        if mode == "enforce":
            out = {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                          "permissionDecisionReason": msg}}
            rec["outcome"] = "deny"
        else:
            out = {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                          "additionalContext": "[jest-guard warn — 차단하지 않았다] " + msg}}
            rec["outcome"] = "warn"
    else:
        rec.update(reason="pkill-parent-only", outcome="context", pkill=True)
        out = {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": "[jest-guard] " + msg}}
    s = jdump(out)
    log()
    sys.stdout.buffer.write((s + "\n").encode("utf-8", "backslashreplace"))
    sys.stdout.flush()
except SystemExit:
    pass
except Exception as e:
    # fail-open — 출력 없이 끝낸다. 모드를 아는 경우에만(off 가 아니면) 기록한다.
    try:
        if mode is None:
            mode, _ = resolve_mode()
        if mode != "off":
            rec.update(outcome="error", reason=type(e).__name__, mode=mode)
            log()
    except Exception:
        pass
PY
exit 0
