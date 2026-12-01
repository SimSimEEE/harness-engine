#!/bin/bash
# preflight snapshot — 검사 대상(트리)을 격리 체크아웃으로 푼다 (#8 R8·R9).
#
# 생성·트리 대조·정리는 이 결정론 코드가 한다. lane(LLM)은 받은 경로를 쓰기만 한다 — lane 이
# git 명령을 조합해 체크아웃을 만들면 무엇을 검사했는지가 lane 의 성실성에 달린다.
#
# usage:
#   snapshot.sh create <repo> <tree-ish>   stdout: {"path":…,"tree":…,"commit":…}  · 실패 시 exit 1 + stderr 사유
#   snapshot.sh remove <repo> <path>       이 스크립트가 만든 경로(pf-snap.*)만 지운다
#   snapshot.sh register <repo> <key> <path>
#       등록 파일 <공통 gitdir>/claude-preflight.snapshots 에 {ts,key,owner,path} 한 줄을 더한다.
#       key 는 분류의 runNonce, owner 는 <repo> 의 워크트리 루트(분류한 레포 경로)다.
#   snapshot.sh reap <repo> --key=<key> | --older-than=<초>
#       등록된 것 중 key 가 같은 것, 또는 등록 뒤 <초> 이상 지난 것을 remove 로 지우고 등록에서 뺀다.
#       --older-than 은 소유 워크트리(owner)가 더는 없는 것도 나이와 무관하게 거둔다 — 그 워크트리의 기록·prepare 는 다시 오지 않는다.
#       못 지운 것은 등록에 남긴다(다음 reap 이 다시 시도한다). 조건 밖인데 경로가 이미 없는 줄은 등록에서만 뺀다.
#       exit: 0 · 1 레포가 아니거나 gitdir 를 못 구함 · 2 인자 오류. 개별 스냅숏을 못 지운 것은 0 이다(등록에 남는다).
#       부르는 쪽(기록·prepare)은 종료코드를 보지 않는다 — 정리 실패가 기록·분류를 막지 않는다.
#
# 원본 체크아웃은 바꾸지 않는다(I3): 워킹트리·인덱스·HEAD·ref 를 건드리지 않는다. 트리를 체크아웃하려면
# 커밋이 필요해 `commit-tree` 로 **객체만** 만든다 — ref 에 걸지 않으므로 gc 가 거둔다.
# 경로는 실행마다 고유하다(mktemp) — 같은 레포에서 동시에 도는 게이트가 서로의 스냅숏을 덮지 않는다.
# 대조가 다르거나 생성 도중 실패하면 **원본 경로로 대체하지 않고** 실패한다(I4). 만든 것은 지우고 나간다.
# 중단(kill)으로 남은 스냅숏은 create·remove 가 지우지 않는다 — 어느 실행의 것인지 판정할 근거가 없다.
#   그래서 `git worktree prune` 도 부르지 않는다(남의 잔여까지 지운다). 거두는 것은 reap 이고, 등록 파일에
#   적힌 것만 key(그 분류)·나이·소유 워크트리 부재로 고른다.
set -uo pipefail

cmd="${1:-}"; repo="${2:-}"; arg="${3:-}"
usage="usage: snapshot.sh create|remove <repo> <tree-ish|path> | register <repo> <key> <path> | reap <repo> --key=<key>|--older-than=<초>"
die() { echo "snapshot: $*" >&2; exit 1; }
[ -n "$cmd" ] && [ -n "$repo" ] && [ -n "$arg" ] || { echo "$usage" >&2; exit 2; }
git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || die "git 레포가 아니다: $repo"

case "$cmd" in
create)
    tree=$(git -C "$repo" rev-parse --verify -q "${arg}^{tree}") || die "트리를 해석하지 못했다: $arg"
    parent=()
    head=$(git -C "$repo" rev-parse --verify -q HEAD) && parent=(-p "$head")
    commit=$(GIT_AUTHOR_NAME=preflight GIT_AUTHOR_EMAIL=preflight@localhost \
             GIT_COMMITTER_NAME=preflight GIT_COMMITTER_EMAIL=preflight@localhost \
             git -C "$repo" commit-tree "$tree" ${parent[@]+"${parent[@]}"} -m 'preflight snapshot' 2>/dev/null) \
        || die "스냅숏 커밋 객체를 만들지 못했다: $tree"
    _tmp="${TMPDIR:-/tmp}"
    dir=$(mktemp -d "${_tmp%/}/pf-snap.XXXXXX") || die "임시 경로를 만들지 못했다"
    # 여기서부터 실패하면 만든 것을 지운다 — 같은 프로세스 안의 실패 경로는 자기 등록을 남기지 않는다(I3).
    fail() { git -C "$repo" worktree remove --force "$dir" >/dev/null 2>&1; rm -rf -- "$dir"; die "$*"; }
    git -C "$repo" worktree add --detach -q "$dir" "$commit" >/dev/null 2>&1 || fail "worktree 를 만들지 못했다: $dir"
    # 실패 경로를 meta-test 가 주입할 수 있게 둔다. 판정 값을 바꾸는 자리가 아니라 실패를 만드는 자리다.
    [ -z "${PF_SNAP_FAIL_AFTER_ADD:-}" ] || fail "주입된 실패 (PF_SNAP_FAIL_AFTER_ADD)"
    got=$(git -C "$dir" rev-parse --verify -q 'HEAD^{tree}')
    [ -z "${PF_SNAP_FAKE_TREE:-}" ] || got="$PF_SNAP_FAKE_TREE"
    [ "$got" = "$tree" ] || fail "트리 대조 불일치: 체크아웃 ${got:-없음} != 대상 $tree"
    DIR="$dir" TREE="$tree" COMMIT="$commit" python3 -c '
import json, os
print(json.dumps({"path": os.environ["DIR"], "tree": os.environ["TREE"], "commit": os.environ["COMMIT"]}))'
    ;;
remove)
    case "$(basename -- "$arg")" in pf-snap.*) ;; *) die "이 스크립트가 만든 경로가 아니다: $arg" ;; esac
    git -C "$repo" worktree remove --force "$arg" >/dev/null 2>&1
    [ -e "$arg" ] && rm -rf -- "$arg"
    [ ! -e "$arg" ] || die "지우지 못했다: $arg"
    ;;
register|reap)
    # 등록 파일 — 워크플로는 셸이 없어 스냅숏을 지우지 못한다. 지우는 쪽(receipt.sh record·preflight-run.sh prepare)이
    #  이 파일로 대상을 안다. 자리는 **공통** gitdir 이다 — 스냅숏은 공통 레포에 걸린 연결 워크트리라, 등록을 워크트리별
    #  gitdir 에 두면 그 워크트리를 지울 때(머지 뒤 정리) 등록이 함께 사라져 스냅숏을 거둘 길이 없어진다.
    #  줄마다 소유 워크트리를 남겨 그 워크트리가 사라진 스냅숏을 다른 워크트리의 reap 이 거둔다.
    #  같은 레포에서 게이트가 겹쳐 돌 수 있어 읽고 고쳐 쓰는 구간을 파일 잠금(fcntl)으로 감싼다.
    gd=$(cd "$repo" && cd "$(git rev-parse --git-common-dir)" && pwd -P) || die "공통 gitdir 를 구하지 못했다: $repo"
    owner=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || die "워크트리 루트를 구하지 못했다: $repo"
    if [ "$cmd" = register ]; then
        case "$(basename -- "${4:-}")" in pf-snap.*) ;; *) die "이 스크립트가 만든 경로가 아니다: ${4:-}" ;; esac
        # 실패 경로를 meta-test 가 주입하는 자리 — 등록 실패를 만들 뿐 판정 값을 바꾸지 않는다
        [ -z "${PF_SNAP_FAIL_REGISTER:-}" ] || die "주입된 실패 (PF_SNAP_FAIL_REGISTER)"
    else
        case "$arg" in --key=?*) ;; --older-than=*[!0-9]*|--older-than=) echo "$usage" >&2; exit 2 ;; --older-than=*) ;; *) echo "$usage" >&2; exit 2 ;; esac
    fi
    REG="$gd/claude-preflight.snapshots" CMD="$cmd" ARG="$arg" PTH="${4:-}" OWNER="$owner" SELF="${BASH_SOURCE[0]}" REPO="$repo" python3 -c '
import fcntl, json, os, subprocess, sys, time
reg, cmd, arg = os.environ["REG"], os.environ["CMD"], os.environ["ARG"]
with open(reg, "a+") as f:
    fcntl.flock(f, fcntl.LOCK_EX)
    if cmd == "register":
        f.write(json.dumps({"ts": int(time.time()), "key": arg, "owner": os.environ["OWNER"], "path": os.environ["PTH"]}) + "\n")
        sys.exit(0)
    f.seek(0)
    rows = []
    for line in f.read().splitlines():
        try:
            r = json.loads(line)
        except ValueError:
            continue   # 깨진 줄은 버린다 — 무엇을 지울지 알 수 없다
        if isinstance(r, dict) and isinstance(r.get("path"), str):
            rows.append(r)
    now = int(time.time())
    if arg.startswith("--key="):
        key = arg[len("--key="):]
        hit = lambda r: r.get("key") == key
    else:
        lim = int(arg[len("--older-than="):])
        # 소유 워크트리가 없어졌으면 나이와 무관하게 거둔다 — 그 워크트리의 기록(--key)·prepare 는 다시 오지 않는다.
        #  owner 가 없는 줄(형식 밖)은 나이로만 본다.
        gone_owner = lambda r: isinstance(r.get("owner"), str) and not os.path.isdir(r["owner"])
        hit = lambda r: not isinstance(r.get("ts"), int) or now - r["ts"] >= lim or gone_owner(r)
    keep, gone, failed = [], 0, 0
    for r in rows:
        if not hit(r):
            if os.path.lexists(r["path"]):
                keep.append(r)
            continue
        p = subprocess.run(["bash", os.environ["SELF"], "remove", os.environ["REPO"], r["path"]], capture_output=True, text=True)
        if p.returncode == 0:
            gone += 1
        else:
            failed += 1
            keep.append(r)
    f.seek(0)
    f.truncate()
    f.writelines(json.dumps(r) + "\n" for r in keep)
    if gone or failed:
        print(f"snapshot: 정리 {gone}개" + (f" · 못 지움 {failed}개(등록 유지)" if failed else "") + f" ({arg})", file=sys.stderr)
' || { [ "$cmd" = reap ] || die "등록하지 못했다: ${4:-}"; }
    exit 0
    ;;
*) echo "$usage" >&2; exit 2 ;;
esac
