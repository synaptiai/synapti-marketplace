# shellcheck shell=bash
# The worker area and the per-job folders (phase 1c, #356, plan B3; AC1's
# clone location, P7's state folder). The area is
# <root>/<owner>_<repo>-<first 12 hex of sha256 of the main checkout's real
# path>, the root being flow.factory.worktreeRoot, else an absolute
# $XDG_STATE_HOME/flow-factory, else ~/.local/state/flow-factory. It is
# recorded once in probes.json as worker_area, with sessions_root beside it;
# a later different area is refused until the terminal-only
# `probe --environment --reset-worker-area`. The engine reads a file a worker
# can write only through read_worker_file, after real_dir_or_refuse has
# checked the folders it lies in. Module calls run through fe_py; the reset
# runs through the shipped wrapper.
#
# Ways it can be wrong, written down before the checks:
#   CL12a a root under ~/.claude is accepted
#   CL12b a root that is a link into ~/.claude is accepted (a check of the
#         path's text, not its real path, passes it: map-clones R10)
#   CL12c a root inside the main checkout is accepted; a relative root, or
#         one under $CLAUDE_CONFIG_DIR, is accepted
#   CL12d a relative XDG_STATE_HOME is used; the hash or the name is not the
#         one the contract gives; the job folders are made with a wider mode
#         or through a link
#   CL12e two checkouts of one origin share an area
#   CL12f a later, different area is used, or a folder is made under it
#         before the refusal, or the line does not name both areas and the
#         way back
#   CL12h the name is not read the way git_address reads the origin: the
#         three GitHub forms differ, or a local or other-host origin is
#         named after the URL
#   CL12i read_worker_file follows a link, waits on a FIFO, reads a device,
#         reads a file over the cap, or reads a folder; or reads the wrong
#         bytes from an offset
#   CL12j real_dir_or_refuse passes a link or a file, or removes the link
#         it found (as _real_dir does)
#   CL12k the reset runs without a terminal, or while a live job's clone is
#         under the recorded area, or leaves sessions_root behind
#   CL12l sessions_root is not recorded with worker_area, is rewritten by a
#         later call, or is read from the caller's environment
#   CL11a the view-B bootstrap reader takes the settings from the wrong
#         place: through jobs.setting (the project file skipped), from the
#         main checkout's own branch or the job branch instead of
#         refs/remotes/origin/<base>, or from the local settings file; joins
#         the arrays in another order or keeps duplicates; reads a project
#         file that is a symbolic link at the ref; or reads an unresolved
#         ref, a base that is not a branch name or a malformed value as
#         "no commands"
#   CL5b  a goal file at origin/<base> whose name has capitals crashes
#         prepare, or is skipped, so its scope.branch is not taken
#   CL5c  a git check-ref-format that fails every call makes branch_name
#         try names for ever
#   CL5d  a name check written ^...$ takes the name with a newline after it
#
# Slots and ports (plan B6; AC4). A job takes a slot when a stage of it
# launches and it holds none; the slot is the lowest index no other holder
# has; slot s gives PORT and FLOW_FACTORY_PORT_BASE base + step*s,
# FLOW_FACTORY_SLOT s and COMPOSE_PROJECT_NAME <repo>-issue-<N>, set after
# worker.extraEnv. Ways it can be wrong:
#   CL8   two jobs launched in one pass get one slot (the index read from the
#         pass's start-of-pass scan, not the rescan under the global lock), or
#         the event, job.json and the worker's env disagree
#   CL9   the slot is the count of holders, not the lowest free index
#         (map-clones R1): C gets slot 1, B's; or PORT is fixed when the slot
#         is first taken, not at each launch (R2)
#   CL10  a job leaving a park launches while another holds the only slot
#   CL13  rebuild loses the index (the slot event carries only taken: R3), or
#         a holder recorded with no index keeps none at its next launch
#   CL14  the person's PORT, FLOW_FACTORY_SLOT or COMPOSE_PROJECT_NAME named
#         in extraEnv wins over the engine's, or reaches a worker that has no
#         slot; out-of-bounds ports settings are used as written; the
#         compose name keeps characters Compose refuses
#   CL15  concurrency above 4 gives a fifth slot
#
# CL_ONLY=<id> or "<id> <id> ..." (CL1 ... CL15, CL11a ... CL11k, CL12a ... CL12m, CL6b, CL-CC1, CL-CC2)
# runs only those scenarios.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

_cl_ran=" "
cl_run() {
  [ -z "${CL_ONLY:-}" ] || case " $CL_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _cl_ran="$_cl_ran$1 "
}

# The statements every module call starts with: the main checkout's paths,
# and show(), which prints OK <value> or the refusal line the engine prints.
CL_PRE='import os, json, stat
import _flow_factory as ff
import _flow_factory_jobs as jobs
from _flow_factory import Refused
paths = jobs.resolve()
def show(what, f, *a):
    try:
        print(what, "OK", f(*a))
    except Refused as r:
        print(what, "FACTORY_REFUSED=%s" % r)
'

# cl_hash <dir> — the first 12 hex of sha256 of the folder's real path,
# computed here, not by the engine.
cl_hash() { printf '%s' "$(cd "$1" && pwd -P)" | shasum -a 256 | cut -c1-12; }
# cl_phys <dir> — the folder's real path.
cl_phys() { (cd "$1" && pwd -P); }
cl_rec() { jq -r "$1" "$(fe_factory_dir)/probes.json" 2>/dev/null; }
# cl_line <prefix> — the stdout line that starts with the prefix.
cl_line() { printf '%s\n' "$E2E_OUT" | grep -F -- "$1" | sed -n 1p; }

# cl_seed [origin URL] — the main checkout with a probe record and the
# HOME masked in the artifact. With a URL, origin is set to it after
# fe_record (which keeps an origin it did not make).
cl_seed() {
  e2e_repo main
  fe_record
  if [ -n "${1:-}" ]; then
    (cd "$E2E_REPO" && git remote set-url origin "$1")
  fi
  CL_HOME=$(cl_phys "$E2E_HOME")
  CL_MAIN=$(cl_phys "$E2E_REPO")
  CL_HASH=$(cl_hash "$E2E_REPO")
  fe_mask_text "$CL_HOME" "<home>"
  fe_mask_text "$E2E_HOME" "<home>"
  fe_mask_text "$(cl_phys "$E2E_DIR")" "<scratch>"
  fe_mask_text "$E2E_DIR" "<scratch>"
  fe_mask_text "$CL_HASH" "<hash>"
}

# ---------------------------------------------------------------- CL12a
if cl_run CL12a; then
_flow_test_begin "clones: a worktreeRoot under ~/.claude is refused claude_dir, and no folder is made (CL12a)"
fe_new cl12a-claude-dir
# Source: plan B3 failure modes; design failure_modes L66 (decisions
# "worktreeRoot"); refusal line names Inferred in the plan's contract.
e2e_describe "worktreeRoot is \$HOME/.claude/x"
cl_seed https://github.com/o/r.git
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_HOME/.claude/x\"}}}"
fe_py "$CL_PRE
show('area', jobs.area, paths)
show('folders', jobs.job_folders, paths, 7)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "area FACTORY_REFUSED=worker_area_refused reason=claude_dir" "$(cl_line 'area ')" "the area call"
e2e_expect_equal "folders FACTORY_REFUSED=worker_area_refused reason=claude_dir" "$(cl_line 'folders ')" "the folders call"
e2e_expect_equal "no" "$([ -e "$E2E_HOME/.claude/x" ] && echo yes || echo no)" "a folder at the root"
e2e_expect_equal "null" "$(cl_rec '.worker_area')" "worker_area in the record"
fi

# ---------------------------------------------------------------- CL12b
if cl_run CL12b; then
_flow_test_begin "clones: a worktreeRoot that is a link into ~/.claude is refused by its real path (CL12b)"
fe_new cl12b-claude-link
# Source: plan B3 failure modes ("a symlink included"); map-clones R10: a
# check of the path's text passes $HOME/state, so this input tells the two
# apart.
e2e_describe "worktreeRoot is \$HOME/state, a link to \$HOME/.claude/x"
cl_seed https://github.com/o/r.git
mkdir -p "$E2E_HOME/.claude/x"
ln -s "$E2E_HOME/.claude/x" "$E2E_HOME/state"
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_HOME/state\"}}}"
fe_py "$CL_PRE
show('area', jobs.area, paths)
show('folders', jobs.job_folders, paths, 7)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "area FACTORY_REFUSED=worker_area_refused reason=claude_dir" "$(cl_line 'area ')" "the area call"
e2e_expect_equal "folders FACTORY_REFUSED=worker_area_refused reason=claude_dir" "$(cl_line 'folders ')" "the folders call"
e2e_expect_equal "" "$(ls -A "$E2E_HOME/.claude/x")" "what the link's target holds"
fi

# ---------------------------------------------------------------- CL12c
if cl_run CL12c; then
_flow_test_begin "clones: a worktreeRoot inside the main checkout, under CLAUDE_CONFIG_DIR, or relative is refused with its reason (CL12c)"
fe_new cl12c-main-checkout
# Source: plan B3 failure modes and contract (reasons relative, config_dir,
# main_checkout); decisions "worktreeRoot" (a root inside the repository is
# refused).
e2e_describe "worktreeRoot is <main>/state; then \$CLAUDE_CONFIG_DIR/sub; then the relative state/x"
cl_seed https://github.com/o/r.git
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_REPO/state\"}}}"
fe_py "$CL_PRE
show('area', jobs.area, paths)
show('folders', jobs.job_folders, paths, 7)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "area FACTORY_REFUSED=worker_area_refused reason=main_checkout" "$(cl_line 'area ')" "the area call, main checkout"
e2e_expect_equal "folders FACTORY_REFUSED=worker_area_refused reason=main_checkout" "$(cl_line 'folders ')" "the folders call, main checkout"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/state" ] && echo yes || echo no)" "a folder in the main checkout"
mkdir -p "$E2E_DIR/cfg"
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_DIR/cfg/sub\"}}}"
fe_py "$CL_PRE
os.environ['CLAUDE_CONFIG_DIR'] = '$E2E_DIR/cfg'
show('area', jobs.area, paths)"
e2e_expect_equal "area FACTORY_REFUSED=worker_area_refused reason=config_dir" "$(cl_line 'area ')" "the area call, config dir"
e2e_expect_equal "no" "$([ -e "$E2E_DIR/cfg/sub" ] && echo yes || echo no)" "a folder under the config dir"
e2e_user_settings '{"flow":{"factory":{"worktreeRoot":"state/x"}}}'
fe_py "$CL_PRE
show('area', jobs.area, paths)"
e2e_expect_equal "area FACTORY_REFUSED=worker_area_refused reason=relative" "$(cl_line 'area ')" "the area call, relative root"
e2e_expect_equal "null" "$(cl_rec '.worker_area')" "worker_area in the record"
fi

# ---------------------------------------------------------------- CL12d
if cl_run CL12d; then
_flow_test_begin "clones: a relative XDG_STATE_HOME is ignored, and the job folders are real folders of mode 0700 (CL12d)"
fe_new cl12d-xdg-relative
# Source: plan B3 failure modes (XDG_STATE_HOME relative: ignored, falls back
# to <home>/.local/state/flow-factory) and contract (name, 12 hex of the
# main checkout's real path; per job <area>/worktrees/issue-N and
# <area>/jobs/issue-N/{io/in,io/out,state}, mode 0700, never through a link).
e2e_describe "no worktreeRoot, XDG_STATE_HOME=rel/x, origin https://github.com/o/r.git; area, then job_folders for 7; then a link in the jobs folder's place"
cl_seed https://github.com/o/r.git
CL_AREA="$CL_HOME/.local/state/flow-factory/o_r-$CL_HASH"
fe_py "$CL_PRE
os.environ['XDG_STATE_HOME'] = 'rel/x'
show('area', jobs.area, paths)
show('folders', lambda: json.dumps(jobs.job_folders(paths, 7), sort_keys=True))
a = jobs.area(paths)
for rel in ('', 'worktrees', 'jobs', 'jobs/issue-7', 'jobs/issue-7/io', 'jobs/issue-7/io/in', 'jobs/issue-7/io/out',
            'jobs/issue-7/state'):
    st = os.lstat(os.path.join(a, rel))
    print('mode', rel or '.', oct(stat.S_IMODE(st.st_mode)), stat.S_ISDIR(st.st_mode))
print('clone there', os.path.lexists(os.path.join(a, 'worktrees', 'issue-7')))"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "area OK $CL_AREA" "$(cl_line 'area ')" "the area"
e2e_expect_equal "folders OK {\"io_dir\": \"$CL_AREA/jobs/issue-7/io\", \"state\": \"$CL_AREA/jobs/issue-7/state\", \"worktree\": \"$CL_AREA/worktrees/issue-7\"}" \
  "$(cl_line 'folders ')" "the job folders"
for CL_D in . worktrees jobs jobs/issue-7 jobs/issue-7/io jobs/issue-7/io/in jobs/issue-7/io/out jobs/issue-7/state; do
  e2e_expect_equal "mode $CL_D 0o700 True" "$(printf '%s\n' "$E2E_OUT" | grep -F "mode $CL_D " | sed -n 1p)" "the mode of $CL_D"
done
e2e_expect_equal "clone there False" "$(cl_line 'clone there')" "the clone folder (git clone makes it)"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/rel" ] && echo yes || echo no)" "a folder under the relative XDG_STATE_HOME"
mkdir -p "$E2E_DIR/elsewhere"
mv "$CL_AREA/jobs" "$E2E_DIR/jobs-moved"
ln -s "$E2E_DIR/elsewhere" "$CL_AREA/jobs"
fe_py "$CL_PRE
show('folders', jobs.job_folders, paths, 8)"
e2e_expect_equal "folders FACTORY_REFUSED=worker_folder_refused path=$CL_AREA/jobs reason=link" "$(cl_line 'folders ')" "job_folders through a link"
e2e_expect_equal "" "$(ls -A "$E2E_DIR/elsewhere")" "what the link's target holds"
e2e_expect_equal "yes" "$([ -L "$CL_AREA/jobs" ] && echo yes || echo no)" "the link is still there"
fi

# ---------------------------------------------------------------- CL12e
if cl_run CL12e; then
_flow_test_begin "clones: two checkouts of one origin get different areas (CL12e)"
fe_new cl12e-two-checkouts
# Source: decisions "Worker-area hash" (the main checkout's real path).
e2e_describe "the main checkout and a second clone of the same origin, origin https://github.com/o/r.git in both"
cl_seed https://github.com/o/r.git
_fe_in_scratch git clone -q "$E2E_DIR/origin.git" "$E2E_DIR/second"
(cd "$E2E_DIR/second" && git remote set-url origin https://github.com/o/r.git)
CL_HASH2=$(cl_hash "$E2E_DIR/second")
fe_mask_text "$CL_HASH2" "<hash2>"
fe_py "$CL_PRE
show('first', jobs.area, paths)
show('second', jobs.area, jobs.resolve(cwd='$E2E_DIR/second'))"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "first OK $CL_HOME/.local/state/flow-factory/o_r-$CL_HASH" "$(cl_line 'first ')" "the main checkout's area"
e2e_expect_equal "second OK $CL_HOME/.local/state/flow-factory/o_r-$CL_HASH2" "$(cl_line 'second ')" "the second checkout's area"
e2e_expect_equal "different" "$([ "$CL_HASH" != "$CL_HASH2" ] && echo different || echo same)" "the two hashes"
fi

# ---------------------------------------------------------------- CL12f
if cl_run CL12f; then
_flow_test_begin "clones: a recorded area A and a worktreeRoot giving B is refused worker_area_changed, naming both and the reset, with no folder under B (CL12f)"
fe_new cl12f-area-changed
# Source: plan B3 failure modes ("A different area later: refused, as
# factory_path_changed refuses") and contract (the line, exit 5 at the CLI);
# spec step invariant 5.
e2e_describe "the first area call records A (default root); then worktreeRoot \$E2E_DIR/rootB; area and job_folders again"
cl_seed https://github.com/o/r.git
CL_A="$CL_HOME/.local/state/flow-factory/o_r-$CL_HASH"
fe_py "$CL_PRE
show('area', jobs.area, paths)"
e2e_expect_equal "area OK $CL_A" "$(cl_line 'area ')" "the first area"
e2e_expect_equal "$CL_A" "$(cl_rec '.worker_area')" "worker_area recorded"
# A probe holds the probe lock for its whole run; an area already recorded
# is read without it, so a prepare during a probe is not held up.
fe_bg holder fe_py "$CL_PRE
with ff.factory_lock(paths.fdir):
    open(os.path.join(paths.fdir, 'holding'), 'w').close()
    import time; time.sleep(20)"
fe_wait_for 15 "[ -f '$(fe_factory_dir)/holding' ]"
fe_py "$CL_PRE
import time
t = time.monotonic()
show('locked', jobs.area, paths)
print('seconds under 5', time.monotonic() - t < 5)"
e2e_expect_equal "locked OK $CL_A" "$(cl_line 'locked ')" "the area while a probe holds the lock"
e2e_expect_equal "seconds under 5 True" "$(cl_line 'seconds under')" "how long the area call took"
fe_bg_wait holder 30
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_DIR/rootB\"}}}"
CL_B="$(cl_phys "$E2E_DIR")/rootB/o_r-$CL_HASH"
fe_py "$CL_PRE
show('area', jobs.area, paths)
show('folders', jobs.job_folders, paths, 7)"
CL_WANT="FACTORY_REFUSED=worker_area_changed recorded=$CL_A current=$CL_B next: flow-factory.sh probe --environment --reset-worker-area"
e2e_expect_equal "area $CL_WANT" "$(cl_line 'area ')" "the area call"
e2e_expect_equal "folders $CL_WANT" "$(cl_line 'folders ')" "the folders call"
e2e_expect_equal "no" "$([ -e "$E2E_DIR/rootB" ] && echo yes || echo no)" "a folder under B"
e2e_expect_equal "$CL_A" "$(cl_rec '.worker_area')" "worker_area after the refusal"
fi

# ---------------------------------------------------------------- CL12h
if cl_run CL12h; then
_flow_test_begin "clones: the area name follows git_address: the three GitHub forms give o_r, a local or other-host origin local_<main dir> (CL12h)"
fe_new cl12h-origin-name
# Source: plan B3 contract; git_address's docstring (bin/_flow_factory.py):
# ("github", "owner/repo") for GitHub's https, scp and ssh forms, ("local",
# None) for a path, ("unknown", None) for another host; local and unknown
# both give local_<basename of the main checkout's real path>.
e2e_describe "origin set to each of five URLs in turn; area_name each time"
cl_seed
CL_BASE=$(basename "$CL_MAIN")
for CL_U in "https://github.com/o/r.git=o_r" "git@github.com:o/r.git=o_r" "ssh://git@github.com/o/r.git=o_r" \
    "$E2E_DIR/origin.git=local_$CL_BASE" "https://git.example/o/r.git=local_$CL_BASE"; do
  (cd "$E2E_REPO" && git remote set-url origin "${CL_U%=*}")
  fe_py "$CL_PRE
show('name', jobs.area_name, paths)"
  e2e_expect_equal "name OK ${CL_U##*=}-$CL_HASH" "$(cl_line 'name ')" "the name for ${CL_U%=*}"
done
fi

# ---------------------------------------------------------------- CL12i
if cl_run CL12i; then
_flow_test_begin "clones: read_worker_file refuses a FIFO, links, a file over the cap and a folder, each at once, and reads a file from an offset (CL12i)"
fe_new cl12i-read-worker-file
# Source: plan B3 contract (O_RDONLY | O_NOFOLLOW | O_NONBLOCK; fstat regular
# file and size; at most cap + 1 bytes from offset) and decisions (64 KiB for
# a store file). Each call runs in its own process with a 20 s limit: the
# scratch PATH's timeout is a stub that does not time anything, so the limit
# is subprocess.run's.
e2e_describe "in io/out: a FIFO, a link to /dev/zero, a link to a regular file, a 10 MiB file, a folder, a 100-byte file"
cl_seed
D="$E2E_DIR/io/out"
mkdir -p "$D/folder"
mkfifo "$D/fifo"
ln -s /dev/zero "$D/zero"
printf 'regular\n' > "$D/target"
ln -s "$D/target" "$D/link"
head -c 10485760 /dev/zero > "$D/big"
"$(fe_python)" -c 'import sys; sys.stdout.write("".join(chr(48 + i % 10) for i in range(100)))' > "$D/small"
fe_mask_text "$(cl_phys "$D")" "<out>"
fe_mask_text "$D" "<out>"
fe_py "$CL_PRE
import subprocess, sys, time
d = '$D'
def call(name, cap, offset=0):
    code = ('import sys; sys.path.insert(0, %r); import _flow_factory_jobs as jobs; from _flow_factory import Refused\n'
            'try:\n    b = jobs.read_worker_file(%r, %d, %d)\n    print(\"OK\", len(b), b.decode())\n'
            'except Refused as r:\n    print(\"FACTORY_REFUSED=%%s\" %% r)\n') % (os.path.dirname(jobs.__file__),
                                                                         os.path.join(d, name), cap, offset)
    t = time.monotonic()
    try:
        p = subprocess.run([sys.executable, '-E', '-c', code], capture_output=True, text=True, timeout=20)
        out = p.stdout.strip() or (p.stderr.strip().splitlines()[-1:] or ['(nothing)'])[0]
    except subprocess.TimeoutExpired:
        out = 'TIMED OUT'
    print(name, out, 'fast' if time.monotonic() - t < 20 else 'slow')
for name in ('fifo', 'zero', 'link', 'big', 'folder'):
    call(name, 65536)
call('small', 65536)
call('small', 65536, 40)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
CL_DP=$(cl_phys "$D")
for CL_C in "fifo=not_regular" "zero=link" "link=link" "big=too_large" "folder=not_regular"; do
  CL_N=${CL_C%=*}
  CL_GOT=$(printf '%s\n' "$E2E_OUT" | grep "^$CL_N " | sed -n 1p)
  case "$CL_GOT" in
    "$CL_N FACTORY_REFUSED=worker_file_refused path=$D/$CL_N reason=${CL_C#*=} fast"|"$CL_N FACTORY_REFUSED=worker_file_refused path=$CL_DP/$CL_N reason=${CL_C#*=} fast")
      _flow_assert_pass "$CL_N is refused ${CL_C#*=}, at once" ;;
    *) _flow_assert_fail "$CL_N is refused ${CL_C#*=}, at once (got '$CL_GOT')" ;;
  esac
done
CL_ALL=$("$(fe_python)" -c 'print("".join(chr(48 + i % 10) for i in range(100)))')
e2e_expect_equal "small OK 100 $CL_ALL fast" "$(printf '%s\n' "$E2E_OUT" | grep '^small ' | sed -n 1p)" "the whole small file"
e2e_expect_equal "small OK 60 ${CL_ALL:40} fast" "$(printf '%s\n' "$E2E_OUT" | grep '^small ' | sed -n 2p)" "the small file from offset 40"
fi

# ---------------------------------------------------------------- CL12j
if cl_run CL12j; then
_flow_test_begin "clones: real_dir_or_refuse refuses a link, a link above it and a file, and leaves each in place; a real folder passes (CL12j)"
fe_new cl12j-real-dir
# Source: plan B3 contract (lstat on the path and on each level between the
# root and it; never removes or creates anything; _real_dir is not used
# because it removes a link).
e2e_describe "root \$E2E_DIR/clone: .git/store a link; sub a link with store below; .git/file a file; .git/real a folder"
cl_seed
R="$E2E_DIR/clone"
mkdir -p "$R/.git/real" "$E2E_DIR/other/store"
ln -s "$E2E_DIR/other" "$R/.git/store"
ln -s "$E2E_DIR/other" "$R/sub"
printf 'x\n' > "$R/.git/file"
fe_mask_text "$(cl_phys "$R")" "<root>"
fe_mask_text "$R" "<root>"
fe_py "$CL_PRE
r = '$R'
for name in ('.git/store', 'sub/store', '.git/file', '.git/real', '.git/missing'):
    show(name, jobs.real_dir_or_refuse, os.path.join(r, name), r)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal ".git/store FACTORY_REFUSED=worker_file_refused path=$R/.git/store reason=link" "$(cl_line '.git/store ')" "a store folder that is a link"
e2e_expect_equal "sub/store FACTORY_REFUSED=worker_file_refused path=$R/sub reason=link" "$(cl_line 'sub/store ')" "a parent that is a link"
e2e_expect_equal ".git/file FACTORY_REFUSED=worker_file_refused path=$R/.git/file reason=not_folder" "$(cl_line '.git/file ')" "a file in the folder's place"
e2e_expect_equal ".git/real OK None" "$(cl_line '.git/real ')" "a real folder"
e2e_expect_equal ".git/missing FACTORY_REFUSED=worker_file_refused path=$R/.git/missing reason=missing" "$(cl_line '.git/missing ')" "a missing folder"
e2e_expect_equal "yes yes yes" "$([ -L "$R/.git/store" ] && echo yes) $([ -L "$R/sub" ] && echo yes) $([ -f "$R/.git/file" ] && echo yes)" \
  "the links and the file are still there"
e2e_expect_equal "no" "$([ -e "$R/.git/missing" ] && echo yes || echo no)" "a folder made in the missing one's place"
fi

# ---------------------------------------------------------------- CL12k
if cl_run CL12k; then
_flow_test_begin "clones: the reset is refused with no terminal and while a live job's clone is under the area; from a terminal it removes worker_area and sessions_root (CL12k)"
fe_new cl12k-reset
# Source: plan B3 step 2 and spec interface contracts (the reset: only from a
# controlling terminal with no claude ancestor, else exit 5; refused while a
# non-terminal job's worktree lies under the recorded area, naming the jobs;
# otherwise removes worker_area and sessions_root; no folder removed; exit
# 0). Terminal states: merged, rejected, cancelled (factory-transitions.json
# kind terminal).
e2e_describe "area recorded A; job 7 in build with its worktree under A; reset from a terminal; job 7 merged; reset with no terminal; reset from a terminal; area with worktreeRoot B"
cl_seed https://github.com/o/r.git
CL_A="$CL_HOME/.local/state/flow-factory/o_r-$CL_HASH"
fe_py "$CL_PRE
show('area', jobs.area, paths)
show('folders', lambda: jobs.job_folders(paths, 7)['worktree'])"
e2e_expect_equal "area OK $CL_A" "$(cl_line 'area ')" "the first area"
fe_job 7 build "d['worktree'] = '$CL_A/worktrees/issue-7'; d['io_dir'] = '$CL_A/jobs/issue-7/io'"
fe_job 8 cancelled "d['worktree'] = '$CL_A/worktrees/issue-8'; d['io_dir'] = '$CL_A/jobs/issue-8/io'"
CL_REC="$(fe_factory_dir)/probes.json"
fe_person_terminal probe "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --reset-worker-area
e2e_expect_equal 5 "$E2E_RC" "exit status with job 7 live"
e2e_expect_equal "FACTORY_REFUSED=worker_area_in_use area=$CL_A jobs=issue-7" "$(printf '%s\n' "$E2E_OUT" | grep FACTORY_REFUSED | sed -n 1p)" "the refusal with job 7 live"
e2e_expect_equal "$CL_A" "$(cl_rec '.worker_area')" "worker_area while job 7 is live"
fe_job 7 merged "d['worktree'] = '$CL_A/worktrees/issue-7'; d['io_dir'] = '$CL_A/jobs/issue-7/io'"
CL_BEFORE=$(shasum -a 256 < "$CL_REC")
# The record's sha256 covers scratch paths, so it differs per run: the
# expectations below compare it, and the artifact shows it masked.
fe_mask_text "$CL_BEFORE" "<record sha256>"
fe_detached "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --reset-worker-area
e2e_expect_equal 5 "$E2E_RC" "exit status with no terminal"
e2e_expect_equal "FACTORY_REFUSED=worker_area_reset_needs_terminal" "$(printf '%s\n' "$E2E_OUT" | grep FACTORY_REFUSED | sed -n 1p)" "the refusal with no terminal"
e2e_expect_equal "$CL_BEFORE" "$(shasum -a 256 < "$CL_REC")" "the record after the refused reset"
fe_person_terminal probe env CLAUDECODE=1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --reset-worker-area
e2e_expect_equal 5 "$E2E_RC" "exit status from a terminal inside a Claude session"
e2e_expect_equal "FACTORY_REFUSED=worker_area_reset_needs_terminal" "$(printf '%s\n' "$E2E_OUT" | grep FACTORY_REFUSED | sed -n 1p)" "the refusal inside a Claude session"
e2e_expect_equal "$CL_BEFORE" "$(shasum -a 256 < "$CL_REC")" "the record after the reset refused inside a session"
fe_person_terminal probe "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --reset-worker-area
e2e_expect_equal 0 "$E2E_RC" "exit status of the reset"
e2e_expect_equal "PROBE_RESET_WORKER_AREA=removed area=$CL_A" "$(printf '%s\n' "$E2E_OUT" | grep PROBE_RESET | sed -n 1p)" "the reset's line"
e2e_expect_equal "false false" "$(cl_rec 'has("worker_area")') $(cl_rec 'has("sessions_root")')" "worker_area and sessions_root after the reset"
e2e_expect_equal "yes" "$([ -d "$CL_A/jobs/issue-7/io" ] && echo yes || echo no)" "the area's folders after the reset"
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_DIR/rootB\"}}}"
CL_B="$(cl_phys "$E2E_DIR")/rootB/o_r-$CL_HASH"
fe_py "$CL_PRE
show('area', jobs.area, paths)"
e2e_expect_equal "area OK $CL_B" "$(cl_line 'area ')" "the area after the reset"
e2e_expect_equal "$CL_B" "$(cl_rec '.worker_area')" "worker_area recorded after the reset"
fi

# ---------------------------------------------------------------- CL12l
if cl_run CL12l; then
_flow_test_begin "clones: the first area call records sessions_root beside worker_area, and a later call leaves it (CL12l)"
fe_new cl12l-sessions-root
# Source: plan B3 step 2 (sessions_root, the default worker root's state
# root: an absolute XDG_STATE_HOME, else <home>/.local/state, whatever
# worktreeRoot says); spec "Record shapes" (written once with worker_area).
e2e_describe "worktreeRoot \$E2E_DIR/root, so the area does not follow XDG_STATE_HOME. XDG_STATE_HOME=rel/x: area; XDG_STATE_HOME=\$E2E_DIR/other: area again; a second checkout with XDG_STATE_HOME=\$E2E_DIR/xdg"
cl_seed https://github.com/o/r.git
e2e_user_settings "{\"flow\":{\"factory\":{\"worktreeRoot\":\"$E2E_DIR/root\"}}}"
CL_AREA="$(cl_phys "$E2E_DIR")/root/o_r-$CL_HASH"
fe_py "$CL_PRE
os.environ['XDG_STATE_HOME'] = 'rel/x'
show('area', jobs.area, paths)"
e2e_expect_equal "area OK $CL_AREA" "$(cl_line 'area ')" "the first area"
e2e_expect_equal "$E2E_HOME/.local/state" "$(cl_rec '.sessions_root')" "sessions_root with a relative XDG_STATE_HOME"
fe_py "$CL_PRE
os.environ['XDG_STATE_HOME'] = '$E2E_DIR/other'
show('area', jobs.area, paths)"
e2e_expect_equal "area OK $CL_AREA" "$(cl_line 'area ')" "the area with another XDG_STATE_HOME"
e2e_expect_equal "$E2E_HOME/.local/state" "$(cl_rec '.sessions_root')" "sessions_root after a call with another XDG_STATE_HOME"
_fe_in_scratch git clone -q "$E2E_DIR/origin.git" "$E2E_DIR/second"
mkdir -p "$E2E_DIR/xdg"
# The second checkout's area hash covers its scratch path, so it is computed
# here (cl_hash, as for the main checkout), masked, and its area checked.
CL_HASH2=$(cl_hash "$E2E_DIR/second")
fe_mask_text "$CL_HASH2" "<second hash>"
fe_py "$CL_PRE
os.environ['XDG_STATE_HOME'] = '$E2E_DIR/xdg'
p2 = jobs.resolve(cwd='$E2E_DIR/second')
show('area', jobs.area, p2)
print('sessions_root', ff.read_record(os.path.join(p2.fdir, 'probes.json')).get('sessions_root'))"
e2e_expect_equal "area OK $(cl_phys "$E2E_DIR")/root/local_second-$CL_HASH2" "$(cl_line 'area ')" "the second checkout's area, with the hash computed here"
e2e_expect_equal "sessions_root $E2E_DIR/xdg" "$(cl_line 'sessions_root ')" "sessions_root with an absolute XDG_STATE_HOME and worktreeRoot set"
fi

# ---------------------------------------------------------------- CL12m
if cl_run CL12m; then
_flow_test_begin "clones: the launcher makes the job's state folder with mode 0700, and refuses a link in its place (CL12m, P7)"
fe_new cl12m-launcher-state
# Source: plan B3 contract ("The launcher creates gh/, and state/ when it is
# missing, with this task's mode and no-link rule"); P7 (FLOW_STATE_DIR is
# <io_dir>/../state, as worker_env sets it).
e2e_describe "job 7 in build from fe_job (no state folder), launched; then job 8 whose state folder is a link, launched"
e2e_repo main
fe_record
fe_enable
CL_ID=issue-7-j1-build-1
fe_job 7 build "d['directive'] = '$CL_ID'"
fe_job_clone 7
fe_directive "$CL_ID"
e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
CL_J="$(fe_factory_dir)/jobs/issue-7"
CL_STATE="$(dirname "$(jq -r .io_dir "$CL_J/job.json")")/state"
e2e_expect_equal "no" "$([ -e "$CL_STATE" ] && echo yes || echo no)" "a state folder before the launch"
e2e_run_bin bin/flow-factory.sh launch "$CL_ID"
e2e_expect_line "LAUNCHED directive=$CL_ID"
fe_wait_for 60 "[ -f '$CL_J/results/$CL_ID.json' ]"
e2e_expect_equal "700 directory" "$(stat -c '%a' "$CL_STATE" 2>/dev/null || stat -f '%Lp' "$CL_STATE") $([ -d "$CL_STATE" ] && ! [ -L "$CL_STATE" ] && echo directory)" "the state folder after the launch"
e2e_expect_equal "$CL_STATE" "$(sed -n 's/^FLOW_STATE_DIR=//p' "$E2E_BIN/claude-env-1.txt" 2>/dev/null | head -n 1)" "FLOW_STATE_DIR"
CL_ID8=issue-8-j1-build-1
fe_job 8 build "d['directive'] = '$CL_ID8'"
fe_job_clone 8
fe_directive "$CL_ID8"
CL_J8="$(fe_factory_dir)/jobs/issue-8"
CL_STATE8="$(dirname "$(jq -r .io_dir "$CL_J8/job.json")")/state"
mkdir -p "$E2E_DIR/elsewhere"
ln -s "$E2E_DIR/elsewhere" "$CL_STATE8"
e2e_run_bin bin/flow-factory.sh launch "$CL_ID8"
e2e_expect_equal 5 "$E2E_RC" "launch exit status with a link in the state folder's place"
e2e_expect_line "FACTORY_REFUSED=worker_folder_refused path=$CL_STATE8 reason=link"
e2e_expect_equal "yes" "$([ -L "$CL_STATE8" ] && echo yes || echo no)" "the link is still there"
e2e_expect_equal "" "$(ls -A "$E2E_DIR/elsewhere")" "what the link's target holds"
e2e_expect_equal 1 "$(jq -c 'select(.type == "launch_not_started" and .reason == "worker_folder_refused")' "$CL_J8/events.jsonl" 2>/dev/null | wc -l | tr -d ' ')" "launch_not_started worker_folder_refused events"
e2e_expect_equal 1 "$(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "claude launches"
fi

# ---------------------------------------------------------------- CL11a
if cl_run CL11a; then
_flow_test_begin "clones: bootstrap_settings reads the project file at refs/remotes/origin/<base> and the user file, project first, without duplicates, and refuses what it cannot read (CL11a)"
fe_new cl11a-bootstrap-settings
# Source: design settings_keys L43 (bootstrap.* is view B, union) and
# design-step "Invariants" (view B reads .claude/settings.flow.json at
# refs/remotes/origin/<base> in the main checkout plus the user file, never
# the clone, the job branch or the local file; project first, then user,
# duplicates dropped); the risk row "Bootstrap settings (view B)" (spec);
# _project_at's rule for a link at the ref (bin/_flow_factory_tiers.py).
e2e_describe "origin/main's .claude/settings.flow.json: commands [A], copy [.env]; a later unpushed commit on main: commands [B]; the local file: commands [L]; the user file: commands [C, A], copy [.env, x.local]. Then the project file committed as a link and pushed; base nope; base a..b; a user commands value that is a string"
e2e_repo main
CL_P='{"flow": {"factory": {"bootstrap": {"commands": ["A"], "copy": [".env"]}}}}'
_fe_in_scratch sh -c 'mkdir -p .claude && printf "%s\n" "$1" > .claude/settings.flow.json && git add .claude/settings.flow.json \
    && git commit -q -m "bootstrap A"' _ "$CL_P" || _e2e_result fail "committed the project file with commands [A]"
fe_origin_local
_fe_in_scratch sh -c 'printf "%s\n" "{\"flow\": {\"factory\": {\"bootstrap\": {\"commands\": [\"B\"]}}}}" > .claude/settings.flow.json \
    && git commit -q -am "bootstrap B" \
    && printf "%s\n" "{\"flow\": {\"factory\": {\"bootstrap\": {\"commands\": [\"L\"]}}}}" > .claude/settings.flow.local.json' \
  || _e2e_result fail "a local commit with commands [B], and the local file with [L]"
mkdir -p "$E2E_HOME/.claude"
printf '%s\n' '{"flow": {"factory": {"bootstrap": {"commands": ["C", "A"], "copy": [".env", "x.local"]}}}}' > "$E2E_HOME/.claude/settings.flow.json"
CL_BS='import _flow_factory_tiers as ft
def bs(base):
    try:
        print("bootstrap", base, json.dumps(ft.bootstrap_settings(paths, base), sort_keys=True))
    except ft.BootstrapUnreadable as e:
        print("bootstrap", base, "refused", e)
'
fe_py "$CL_PRE
$CL_BS
bs('main')"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'bootstrap main {"commands": ["A", "C"], "copy": [".env", "x.local"], "rerunOn": []}'
_fe_in_scratch sh -c 'git rm -q .claude/settings.flow.json && ln -s ../README.md .claude/settings.flow.json \
    && git add .claude/settings.flow.json && git commit -q -m "settings as a link"' \
  || _e2e_result fail "committed .claude/settings.flow.json as a link"
fe_origin_local
fe_py "$CL_PRE
$CL_BS
bs('main')
bs('nope')
bs('a..b')"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "bootstrap main refused project: .claude/settings.flow.json at refs/remotes/origin/main is not a regular file"
e2e_expect_line "bootstrap nope refused ref_unresolved refs/remotes/origin/nope"
e2e_expect_line "bootstrap a..b refused base_invalid 'a..b'"
_fe_in_scratch sh -c 'git rm -q .claude/settings.flow.json && git commit -q -m "no project file"' \
  || _e2e_result fail "removed the project file"
fe_origin_local
printf '%s\n' '{"flow": {"factory": {"bootstrap": {"commands": "C"}}}}' > "$E2E_HOME/.claude/settings.flow.json"
fe_py "$CL_PRE
$CL_BS
bs('main')"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "bootstrap main refused user: bootstrap.commands is not a list of non-empty strings"
printf '%s\n' '{"flow": {"factory": {"bootstrap": {"commands": ["C"]}}}}' > "$E2E_HOME/.claude/settings.flow.json"
fe_py "$CL_PRE
$CL_BS
bs('main')"
e2e_expect_line 'bootstrap main {"commands": ["C"], "copy": [], "rerunOn": []}'
fi

# ---------------------------------------------------------------- slots (B6)
CL_OK='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
CL_FAIL='{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":1,"total_cost_usd":0.05}'
cl_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}
cl_jd() { printf '%s/jobs/issue-%s' "$(fe_factory_dir)" "$1"; }
cl_jq() { jq -r "$2" "$(cl_jd "$1")/job.json" 2>/dev/null; }
cl_rows() { jq -r 'select(.type == "transition") | .row' "$(cl_jd "$1")/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
cl_slot_lines() { jq -cS 'select(.type == "slot") | del(.time)' "$(cl_jd "$1")/events.jsonl" 2>/dev/null | tr '\n' ';' | sed 's/;$//'; }
cl_next() { fe_e ordinary.json next --executor headless; }
cl_launches() { if [ -f "$E2E_BIN/claude-launches.log" ]; then wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' '; else echo 0; fi; }
# cl_envf <job key> [<k>] — the stand-in's env file of that job's k-th launch
# (default 1), found by its FLOW_FACTORY_JOB_KEY line, since jobs launched in
# one pass number their files in the order they start.
cl_envf() {
  local f k=0 want="${2:-1}"
  for f in $(ls "$E2E_BIN" 2>/dev/null | sed -n 's/^claude-env-\([0-9]*\)\.txt$/\1/p' | sort -n); do
    if grep -qxF "FLOW_FACTORY_JOB_KEY=$1" "$E2E_BIN/claude-env-$f.txt"; then
      k=$((k + 1))
      [ "$k" = "$want" ] && { printf '%s' "$E2E_BIN/claude-env-$f.txt"; return 0; }
    fi
  done
  return 1
}
# cl_slot_env <job key> [<k>] — the four slot names in that launch's env, "-"
# for one that is not set.
cl_slot_env() {
  local f n out=""
  f=$(cl_envf "$1" "${2:-1}") || { printf 'no launch'; return 0; }
  for n in FLOW_FACTORY_SLOT PORT FLOW_FACTORY_PORT_BASE COMPOSE_PROJECT_NAME; do
    out="$out${out:+ }$n=$(sed -n "s/^$n=//p" "$f" | head -n 1)"
  done
  printf '%s' "$out" | sed -E 's/=( |$)/=-\1/g'
}
cl_wait_env() { fe_wait_for "${3:-30}" "cl_envf '$1' '${2:-1}' >/dev/null"; }
# cl_finish <n> <directive> — wait for the run's result file and its launcher.
cl_finish() {
  local lp
  fe_wait_for "${3:-45}" "[ -f '$(cl_jd "$1")/results/$2.json' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$(cl_jd "$1")/directives/$2.lease.json" 2>/dev/null)
  [ -z "$lp" ] || fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
}
# cl_pend <n> <event> — a stored terminal person event for job n, the session
# action vouched (unvouched_session_action false).
cl_pend() {
  fe_py "import _flow_factory_jobs as j
p = j.resolve(create=False)
j.store_pending(p, $1, '$2', {}, 'terminal', {'pid': 1, 'start': 'x', 'ancestry': [1]}, {'unvouched_session_action': False})"
}
# cl_jobs <state> <n>... — the main checkout with a probe record and jobs n...
# seeded in <state> with their clones and a created line (so rebuild starts
# from the seeded record), build.prompt.md RUN: true.
cl_jobs() {
  local state="$1" n
  shift
  e2e_repo main
  fe_record
  fe_enable
  for n in "$@"; do
    fe_job "$n" "$state" "d['vouch_at'] = '2026-11-16T00:00:00Z'; ${CL_JOB_EDITS:-}"
    fe_job_clone "$n"
    jq -nc --argjson r "$(jq -c . "$(cl_jd "$n")/job.json")" '{type: "created", job: $r.key,
      time: "2026-11-16T00:00:00Z", pass: "p0", row: "1", event: "issue_labelled", from: null, to: $r.state,
      stay: false, effects_applied: [], effects_deferred: [], attempt: 0, channel: "engine",
      caller: {pid: 1, start: "x", ancestry: [1]}, record: $r}' >> "$(cl_jd "$n")/events.jsonl"
  done
  e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
}
# cl_world <n>... — a GitHub world with an open issue for each job and a sync
# in every pass (the retry out of needs_human reads issue facts).
cl_world() {
  local n
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  for n in "$@"; do fe_world_issue "$n" "Issue $n" "The body of issue $n."; done
  cl_settings '.flow.factory.syncIntervalSeconds = 0'
}
# cl_art <n>... — each job's state, slot, slot events and rows, and each
# launch's slot names by job, in an order that does not depend on timing.
cl_art() {
  local n k
  for n in "$@"; do
    printf -- '--- job issue-%s: %s\n' "$n" "$(cl_jq "$n" '"state=\(.state) holds_slot=\(.holds_slot) slot=\(.slot)"')"
    printf 'rows: %s\nslot events: %s\n' "$(cl_rows "$n")" "$(cl_slot_lines "$n")"
    k=1
    while cl_envf "issue-$n-j1" "$k" >/dev/null; do
      printf 'launch %s: %s\n' "$k" "$(cl_slot_env "issue-$n-j1" "$k")"
      k=$((k + 1))
    done
  done | fe_art
}

# ---------------------------------------------------------------- CL8
if cl_run CL8; then
_flow_test_begin "clones: two jobs launched in one pass at concurrency 2 get slots 0 and 1 and their ports (CL8, AC4)"
fe_new cl8-two-slots
# Source: decisions ("A slot number is the lowest free number"; COMPOSE_PROJECT_NAME
# <repo>-issue-<N>); design worktrees_ports_bootstrap_auth L27-L31 (base 5100,
# step 10: slot s gets 5100 + 10*s); execution_model L120-L121; spec record
# shapes (the slot event carries index). <repo> is the name part of the
# repository gh uses, scratch (fe_record's origin is flow-e2e/scratch). Job 7
# comes first in the pass (issue order), so it takes slot 0.
e2e_describe "concurrency 2; jobs 7 and 8 in build, both launch-ready; one pass launches both"
cl_jobs build 7 8
cl_settings '.flow.factory.concurrency = 2'
fe_worker_says "worker-result=$CL_OK"
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
cl_finish 7 issue-7-j1-build-1
cl_finish 8 issue-8-j1-build-1
e2e_expect_equal "FLOW_FACTORY_SLOT=0 PORT=5100 FLOW_FACTORY_PORT_BASE=5100 COMPOSE_PROJECT_NAME=scratch-issue-7" "$(cl_slot_env issue-7-j1)" "job 7's worker env"
e2e_expect_equal "FLOW_FACTORY_SLOT=1 PORT=5110 FLOW_FACTORY_PORT_BASE=5110 COMPOSE_PROJECT_NAME=scratch-issue-8" "$(cl_slot_env issue-8-j1)" "job 8's worker env"
e2e_expect_equal "true 0" "$(cl_jq 7 '"\(.holds_slot) \(.slot)"')" "job 7 holds_slot, slot"
e2e_expect_equal "true 1" "$(cl_jq 8 '"\(.holds_slot) \(.slot)"')" "job 8 holds_slot, slot"
e2e_expect_equal '{"index":0,"job":"issue-7-j1","pass":"p1","taken":true,"type":"slot"}' "$(cl_slot_lines 7)" "job 7's slot event"
e2e_expect_equal '{"index":1,"job":"issue-8-j1","pass":"p1","taken":true,"type":"slot"}' "$(cl_slot_lines 8)" "job 8's slot event"
cl_art 7 8
fi

# ---------------------------------------------------------------- CL9
if cl_run CL9; then
_flow_test_begin "clones: a job that launches after a park takes the lowest free slot, and a retried job its port at its new launch (CL9, map-clones R1, R2)"
fe_new cl9-lowest-free
# Source: spec risk map "Slot index and ports" (right: C's stand-in logs
# FLOW_FACTORY_SLOT 0 and PORT 5100; wrong: slot 1, PORT 5110, B's);
# map-clones R2 (A relaunched into slot 1 gets PORT 5110); T:43a
# (stage_failed with attempts_exhausted: needs_human, which frees the slot,
# states_and_transitions L87); T:53 (person_cancel: cancelled, terminal);
# T:44r (person_retry, vouched: back to build; a job that moved in phase B
# launches in a later pass); T:66w. A is seeded at attempt 2, so its one
# failed run is its last allowed attempt (attempts_exhausted: attempt >= 2).
# <repo> is the world's repository name, scratch.
e2e_describe "concurrency 2; A (job 7, attempt 2), B (8) and C (9) in build; A's runs fail, B and C sleep 60 s; pass 1 launches A and B; pass 2 parks A and launches C; B is cancelled and A retried; passes 3 and 4"
CL_JOB_EDITS="d['attempt'] = 2 if n == 7 else 0" cl_jobs build 7 8 9
cl_world 7 8 9
cl_settings '.flow.factory.concurrency = 2'
fe_worker_says "worker-result=$CL_OK" "worker-result@issue-7-j1=$CL_FAIL" "worker-sleep@issue-8-j1=60" "worker-sleep@issue-9-j1=60"
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
e2e_expect_equal "66b|66b|66w" "$(cl_rows 7)|$(cl_rows 8)|$(cl_rows 9)" "pass 1 rows of A, B, C"
cl_finish 7 issue-7-j1-build-1
cl_wait_env issue-8-j1
e2e_expect_equal "FLOW_FACTORY_SLOT=0 PORT=5100 FLOW_FACTORY_PORT_BASE=5100 COMPOSE_PROJECT_NAME=scratch-issue-7" "$(cl_slot_env issue-7-j1)" "A's first worker env"
e2e_expect_equal "FLOW_FACTORY_SLOT=1 PORT=5110 FLOW_FACTORY_PORT_BASE=5110 COMPOSE_PROJECT_NAME=scratch-issue-8" "$(cl_slot_env issue-8-j1)" "B's worker env"
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
e2e_expect_equal "needs_human attempts_exhausted false null" "$(cl_jq 7 '"\(.state) \(.reason) \(.holds_slot) \(.slot)"')" "A after pass 2"
cl_wait_env issue-9-j1
e2e_expect_equal "FLOW_FACTORY_SLOT=0 PORT=5100 FLOW_FACTORY_PORT_BASE=5100 COMPOSE_PROJECT_NAME=scratch-issue-9" "$(cl_slot_env issue-9-j1)" "C's worker env (the lowest free slot, not the count of holders)"
e2e_expect_equal "true 0" "$(cl_jq 9 '"\(.holds_slot) \(.slot)"')" "C holds_slot, slot"
cl_pend 8 person_cancel
cl_pend 7 person_retry
rm -f "$E2E_BIN/worker-result@issue-7-j1"
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
e2e_expect_equal "cancelled false null" "$(cl_jq 8 '"\(.state) \(.holds_slot) \(.slot)"')" "B after pass 3"
e2e_expect_equal "build false null" "$(cl_jq 7 '"\(.state) \(.holds_slot) \(.slot)"')" "A after pass 3 (retried, not launched in the pass it moved)"
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 4 exit status ($E2E_ERR)"
cl_wait_env issue-7-j1 2
e2e_expect_equal "FLOW_FACTORY_SLOT=1 PORT=5110 FLOW_FACTORY_PORT_BASE=5110 COMPOSE_PROJECT_NAME=scratch-issue-7" "$(cl_slot_env issue-7-j1 2)" "A's worker env after the retry (slot 1, PORT computed at this launch)"
e2e_expect_equal "true 1" "$(cl_jq 7 '"\(.holds_slot) \(.slot)"')" "A holds_slot, slot after pass 4"
cl_finish 7 issue-7-j1-build-2
cl_art 7 8 9
fi

# ---------------------------------------------------------------- CL10
if cl_run CL10; then
_flow_test_begin "clones: at concurrency 1 a job retried out of needs_human waits while another holds the slot (CL10, T:66w, AC4)"
fe_new cl10-park-waits
# Source: design e2e_tests L25 (with concurrency 1, a job leaving a parked
# state does not launch while another job holds the slot: row 66w); T:44r;
# T:66w (stays; no directive); job.slot null while holds_slot is false (spec
# interface contracts).
e2e_describe "concurrency 1; job 8 in build launched and sleeping 60 s; job 7 in needs_human (attempts_exhausted, blocked at build) with a stored retry; passes 1 and 2"
cl_jobs build 8
fe_job 7 needs_human "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'; d['attempt'] = 2"
fe_job_clone 7
cl_world 7 8
cl_settings '.flow.factory.concurrency = 1'
fe_worker_says "worker-result=$CL_OK" worker-sleep=60
cl_pend 7 person_retry
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
cl_wait_env issue-8-j1
# The stand-in writes its env file before it appends its line to
# claude-launches.log, so the count is read once the line is there.
fe_wait_for 60 "[ \"\$(cl_launches)\" -ge 1 ]"
CL_L=$(cl_launches)
e2e_expect_equal 1 "$CL_L" "claude launches after pass 1 (job 8's)"
e2e_expect_equal "true 0" "$(cl_jq 8 '"\(.holds_slot) \(.slot)"')" "job 8 holds slot 0"
e2e_expect_equal "44r" "$(cl_rows 7)" "job 7 rows after pass 1"
cl_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
e2e_expect_equal "44r 66w" "$(cl_rows 7)" "job 7 rows after pass 2"
e2e_expect_equal "build false null null" "$(cl_jq 7 '"\(.state) \(.holds_slot) \(.slot) \(.directive)"')" "job 7 state, holds_slot, slot, directive"
e2e_expect_equal 0 "$(find "$(cl_jd 7)/directives" -name '*.json' 2>/dev/null | wc -l | tr -d ' ')" "job 7 directive files"
e2e_expect_equal "$CL_L" "$(cl_launches)" "claude launches after pass 2"
e2e_expect_equal "" "$(cl_slot_lines 7)" "job 7 slot events"
cl_art 7 8
fi

# ---------------------------------------------------------------- CL13
if cl_run CL13; then
_flow_test_begin "clones: rebuild restores each job's slot from its slot event, and a holder with no index gets one at its next launch (CL13, map-clones R3)"
fe_new cl13a-rebuild-slots
# Source: map-clones R3 (rebuild after two jobs took slots: each job's slot
# equals its value before); plan T12 rebuild table ("The slot is the last
# slot line"); spec (job.slot null exactly when holds_slot is false).
e2e_describe "as CL8: jobs 7 and 8 take slots 0 and 1; after both runs end, each job.json is replaced by '{' and rebuilt in a terminal"
cl_jobs build 7 8
cl_settings '.flow.factory.concurrency = 2'
fe_worker_says "worker-result=$CL_OK"
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
cl_finish 7 issue-7-j1-build-1
cl_finish 8 issue-8-j1-build-1
for CL_N in 7 8; do
  CL_BEFORE=$(cl_jq "$CL_N" '"\(.holds_slot) \(.slot)"')
  printf '{' > "$(cl_jd "$CL_N")/job.json"
  fe_person_terminal "issue-$CL_N-j1" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" rebuild "$CL_N"
  e2e_expect_equal 0 "$E2E_RC" "rebuild $CL_N exit status"
  e2e_expect_equal "$CL_BEFORE" "$(cl_jq "$CL_N" '"\(.holds_slot) \(.slot)"')" "job $CL_N holds_slot, slot after rebuild (before: $CL_BEFORE)"
done
e2e_expect_equal "true 0|true 1" "$(cl_jq 7 '"\(.holds_slot) \(.slot)"')|$(cl_jq 8 '"\(.holds_slot) \(.slot)"')" "the rebuilt slots"
cl_art 7 8

fe_new cl13b-holder-without-index
# Source: spec (the slot is the lowest index no other holder has; job.slot is
# null exactly when holds_slot is false). Inferred: a job that holds a slot
# with no index recorded (a job.json from before 1c) is given the lowest free
# index, with a slot event, at its next launch.
e2e_describe "concurrency 2; job 8 holds slot 0 (recorded); job 7 holds a slot with no index and is launch-ready; one pass"
cl_jobs build 7
fe_job 8 needs_human "d['holds_slot'] = True; d['slot'] = 0; d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
fe_py "import json
p = '$(cl_jd 7)/job.json'
d = json.load(open(p)); d['holds_slot'] = True
json.dump(d, open(p, 'w'))"
cl_settings '.flow.factory.concurrency = 2'
fe_worker_says "worker-result=$CL_OK"
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
cl_finish 7 issue-7-j1-build-1
e2e_expect_equal "true 1" "$(cl_jq 7 '"\(.holds_slot) \(.slot)"')" "job 7 holds_slot, slot"
e2e_expect_equal '{"index":1,"job":"issue-7-j1","pass":"p1","taken":true,"type":"slot"}' "$(cl_slot_lines 7)" "job 7's slot event"
e2e_expect_equal "FLOW_FACTORY_SLOT=1 PORT=5110 FLOW_FACTORY_PORT_BASE=5110 COMPOSE_PROJECT_NAME=scratch-issue-7" "$(cl_slot_env issue-7-j1)" "job 7's worker env"
cl_art 7
fi

# ---------------------------------------------------------------- CL14
if cl_run CL14; then
_flow_test_begin "clones: the engine's slot names win over extraEnv, a worker with no slot gets none of them, and the ports settings are read within their bounds (CL14, coverage U7)"
fe_new cl14a-extra-env
# Source: spec failure modes (worker.extraEnv naming PORT, FLOW_FACTORY_SLOT or
# COMPOSE_PROJECT_NAME: the engine's values win, because they are set after
# extraEnv); decisions ("set after extraEnv, as FLOW_STATE_DIR is").
e2e_describe "extraEnv names the four slot names; the person's environment has PORT=1, FLOW_FACTORY_SLOT=9, FLOW_FACTORY_PORT_BASE=2, COMPOSE_PROJECT_NAME=mine; job 7 launches through next"
cl_jobs build 7
cl_settings '.flow.factory.worker.extraEnv = ["PORT", "FLOW_FACTORY_SLOT", "FLOW_FACTORY_PORT_BASE", "COMPOSE_PROJECT_NAME"]'
fe_worker_says "worker-result=$CL_OK"
export PORT=1 FLOW_FACTORY_SLOT=9 FLOW_FACTORY_PORT_BASE=2 COMPOSE_PROJECT_NAME=mine
cl_next
unset PORT FLOW_FACTORY_SLOT FLOW_FACTORY_PORT_BASE COMPOSE_PROJECT_NAME
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
cl_finish 7 issue-7-j1-build-1
e2e_expect_equal "FLOW_FACTORY_SLOT=0 PORT=5100 FLOW_FACTORY_PORT_BASE=5100 COMPOSE_PROJECT_NAME=scratch-issue-7" "$(cl_slot_env issue-7-j1)" "job 7's worker env"
cl_art 7

fe_new cl14b-no-slot
# Source: as cl14a. Inferred: a directive launched for a job that holds no
# slot (launch run by hand, as CL12m does) gets none of the four names, and
# the person's values named in extraEnv do not reach it either.
e2e_describe "as cl14a's settings and environment; job 7 in build with no slot, its directive launched directly"
e2e_repo main
fe_record
fe_enable
cl_settings '.flow.factory.worker.extraEnv = ["PORT", "FLOW_FACTORY_SLOT", "FLOW_FACTORY_PORT_BASE", "COMPOSE_PROJECT_NAME"]'
fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
fe_job_clone 7
fe_directive issue-7-j1-build-1
e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
fe_worker_says "worker-result=$CL_OK"
export PORT=1 FLOW_FACTORY_SLOT=9 FLOW_FACTORY_PORT_BASE=2 COMPOSE_PROJECT_NAME=mine
e2e_run_bin bin/flow-factory.sh launch issue-7-j1-build-1
unset PORT FLOW_FACTORY_SLOT FLOW_FACTORY_PORT_BASE COMPOSE_PROJECT_NAME
e2e_expect_line "LAUNCHED directive=issue-7-j1-build-1"
cl_finish 7 issue-7-j1-build-1
e2e_expect_equal "FLOW_FACTORY_SLOT=- PORT=- FLOW_FACTORY_PORT_BASE=- COMPOSE_PROJECT_NAME=-" "$(cl_slot_env issue-7-j1)" "the worker env of a job with no slot"

fe_new cl14c-port-bounds
# Source: schema.json flow.factory.ports (base 1024-65535, default 5100; step
# at least 3, default 10; "a smaller value, or one that puts a port above
# 65535, reads as the default"); spec ("every schema bound is enforced where
# the value is read"). Inferred: the highest port checked is slot 3's third
# (base + 3*step + 2), the highest a slot can reach under the clamp to 4; a
# step that passes it reads as 10, and a base that still does as 5100
# (65503 + 30 + 2 = 65535 stays; 65510 + 32 passes).
# Compose project names are lower case letters, digits, _ and -, starting
# with a letter or digit (Docker's compose specification, "name"); other
# characters become _ (Inferred, as the worker area name does).
e2e_describe "jobs.slot_env for slot 2 of job 7 under several ports settings, and the compose name from an owner/name with capitals and a dot"
e2e_repo main
fe_record
for CL_P in '{"base": 6000, "step": 20}' '{"base": 6000, "step": 2}' '{"base": 80, "step": 10}' '{"base": 65510, "step": 10}' '{"base": 65503, "step": 10}' '{"base": 65000, "step": 200}' '{"base": true, "step": 10.5}'; do
  e2e_user_settings "{\"flow\": {\"factory\": {\"ports\": $CL_P}}}"
  fe_py "import _flow_factory_jobs as jobs
env = jobs.slot_env({'issue': 7, 'slot': 2, 'holds_slot': True}, 'Flow-E2E/My.Repo', '/x/main')
print(' '.join('%s=%s' % (k, env[k]) for k in ('FLOW_FACTORY_SLOT', 'PORT', 'FLOW_FACTORY_PORT_BASE', 'COMPOSE_PROJECT_NAME')))"
  case "$CL_P" in
    '{"base": 6000, "step": 20}') CL_X=6040 ;;
    '{"base": 6000, "step": 2}') CL_X=6020 ;;
    '{"base": 80, "step": 10}') CL_X=5120 ;;
    '{"base": 65510, "step": 10}') CL_X=5120 ;;
    '{"base": 65503, "step": 10}') CL_X=65523 ;;
    '{"base": 65000, "step": 200}') CL_X=65020 ;;
    *) CL_X=5120 ;;
  esac
  e2e_expect_equal "FLOW_FACTORY_SLOT=2 PORT=$CL_X FLOW_FACTORY_PORT_BASE=$CL_X COMPOSE_PROJECT_NAME=my_repo-issue-7" "$E2E_OUT" "slot_env under ports $CL_P"
done
fe_py "import _flow_factory_jobs as jobs
print(jobs.slot_env({'issue': 7, 'slot': 0, 'holds_slot': True}, None, '/x/Main Dir'))
print(jobs.slot_env({'issue': 7, 'slot': None, 'holds_slot': False}, None, '/x/main'))"
e2e_expect_line "{'PORT': '5100', 'FLOW_FACTORY_PORT_BASE': '5100', 'FLOW_FACTORY_SLOT': '0', 'COMPOSE_PROJECT_NAME': 'main_dir-issue-7'}"
e2e_expect_line "{}"
fi

# ---------------------------------------------------------------- CL15
if cl_run CL15; then
_flow_test_begin "clones: concurrency 5 reads as 4: four jobs take slots 0-3 and the fifth waits (CL15)"
fe_new cl15-clamp
# Source: design settings_keys (concurrency maximum 4); spec ("concurrency
# above 4 reads as 4"); T:66w; the slots and ports as CL8.
e2e_describe "concurrency 5 in the user file; jobs 7 to 11 in build, all launch-ready; one pass"
cl_jobs build 7 8 9 10 11
cl_settings '.flow.factory.concurrency = 5'
fe_worker_says "worker-result=$CL_OK"
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
for CL_N in 7 8 9 10; do cl_finish "$CL_N" "issue-$CL_N-j1-build-1"; done
CL_S=0
for CL_N in 7 8 9 10; do
  e2e_expect_equal "FLOW_FACTORY_SLOT=$CL_S PORT=$((5100 + 10 * CL_S)) FLOW_FACTORY_PORT_BASE=$((5100 + 10 * CL_S)) COMPOSE_PROJECT_NAME=scratch-issue-$CL_N" "$(cl_slot_env "issue-$CL_N-j1")" "job $CL_N's worker env"
  e2e_expect_equal "true $CL_S" "$(cl_jq "$CL_N" '"\(.holds_slot) \(.slot)"')" "job $CL_N holds_slot, slot"
  CL_S=$((CL_S + 1))
done
e2e_expect_equal "66w|false null|4" "$(cl_rows 11)|$(cl_jq 11 '"\(.holds_slot) \(.slot)"')|$(cl_launches)" "job 11 rows, holds_slot and slot; claude launches"
cl_art 7 8 9 10 11
fi

# ---------------------------------------------------------------- prepare (B7)
# The prepare directive (plan B7; AC1, AC5's prepare, P7's state folder).
# The launcher runs it in its own process: fetch, branch and goal id, a
# --no-checkout --no-hardlinks clone of the main checkout in the worker area,
# origin set to the main checkout's origin, the base fetched from the main
# checkout, the job branch checked out at origin/<base>, the clone's config
# copied to J/clone-config, the ignore rules, the io and state folders and
# in/job.env, bootstrap under the sandbox runner, the copy entries and a
# clean tree. Its result names the job's branch, goal id, worktree and io
# folder under `prepared`, which row 11 writes into job.json.
CL_PD=issue-7-j1-prepare-1
cl_prep_directive() {
  fe_directive "$1" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = ${2:-1800}"
}
# cl_prep [job edits] — the main checkout with a probe record (origin the
# local bare repository), the factory enabled, and job 7 in prepare holding
# slot 0, with no branch, goal id, worktree or io folder yet, its current
# directive the prepare directive CL_PD as create_directive writes one.
cl_prep() {
  e2e_repo main
  fe_record
  fe_enable
  fe_job 7 prepare "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['branch'] = None; d['goal_id'] = None; d['worktree'] = None; d['io_dir'] = None; d['directive'] = '$CL_PD'; d['holds_slot'] = True; d['slot'] = 0; ${1:-}"
  cl_prep_directive "$CL_PD"
  CL_F=$(fe_factory_dir)
  CL_J="$CL_F/jobs/issue-7"
  CL_AREA="$(cl_phys "$E2E_HOME")/.local/state/flow-factory/local_repo-$(cl_hash "$E2E_REPO")"
  CL_WT="$CL_AREA/worktrees/issue-7"
  CL_IO="$CL_AREA/jobs/issue-7/io"
  fe_mask_text "$CL_AREA" "<area>"
  fe_mask_text "local_repo-$(cl_hash "$E2E_REPO")" "local_repo-<hash>"
  fe_mask_text "$(cl_phys "$E2E_DIR")" "<scratch>"
  fe_mask_text "$E2E_DIR" "<scratch>"
}
# cl_launch <directive> [seconds] — launch it through the shipped wrapper and
# wait for its result and its launcher.
cl_launch() {
  e2e_run_bin bin/flow-factory.sh launch "$1"
  e2e_expect_line "LAUNCHED directive=$1"
  cl_finish 7 "$1" "${2:-90}"
}
# cl_new_prepare <k> — a new prepare directive issue-7-j1-prepare-<k>, made
# the job's current one.
cl_new_prepare() {
  cl_prep_directive "issue-7-j1-prepare-$1" "${2:-1800}"
  fe_py "import json
p = '$CL_J/job.json'
d = json.load(open(p))
d['directive'] = 'issue-7-j1-prepare-$1'
json.dump(d, open(p, 'w'), indent=1)"
}
cl_res() { jq -r "$2" "$CL_J/results/$1.json" 2>/dev/null; }
cl_rgit() { git -C "$CL_WT" "$@" 2>/dev/null; }
# cl_prep_art <directive> — the job, the result and the clone's refs.
cl_prep_art() {
  {
    printf -- '--- job.json\n'; jq -S 'del(.created_at, .updated_at)' "$CL_J/job.json" 2>/dev/null
    printf -- '--- result %s\n' "$1"; jq -S 'del(.written_at)' "$CL_J/results/$1.json" 2>/dev/null
    printf -- '--- clone refs\n'; cl_rgit for-each-ref --format='%(refname)'
  } | fe_art
}

# cl_created <n> — a created line for job n from its job.json, so rebuild
# starts from the seeded record (as cl_jobs writes one).
cl_created() {
  jq -nc --argjson r "$(jq -c . "$(cl_jd "$1")/job.json")" '{type: "created", job: $r.key,
    time: "2026-11-16T00:00:00Z", pass: "p0", row: "1", event: "issue_labelled", from: null, to: $r.state,
    stay: false, effects_applied: [], effects_deferred: [], attempt: 0, channel: "engine",
    caller: {pid: 1, start: "x", ancestry: [1]}, record: $r}' >> "$(cl_jd "$1")/events.jsonl"
}

# ---------------------------------------------------------------- CL1
if cl_run CL1; then
_flow_test_begin "clones: prepare makes the job clone in the worker area with its own object files, and a git config change there leaves the main checkout's config and stops the next engine git command (CL1, AC1)"
fe_new cl1-clone
# Source: AC1 (plan section 2: the clone under the scratch HOME's
# .local/state/flow-factory/<area>/worktrees/issue-7, .git a folder with no
# commondir, the main checkout's config byte-equal, the next engine git
# command refused clone_config_changed and the script's marker absent, every
# object file with one link); design stages L49 (--no-hardlinks copies the
# object files; the free check in plan B7 step 0 gave 2 links without it and
# 1 with it, git 2.55.0); design worktrees_ports_bootstrap_auth L45-L51. The
# area's name is local_<main checkout folder>-<hash> for a local origin
# (plan B3 contract). The marker check cannot fail alone (every engine git
# call passes -c core.fsmonitor=false); the refusal line is the
# discriminating half.
e2e_describe "job 7 in prepare with no clone; its prepare directive launched; then core.fsmonitor set in the clone to a script that writes a marker, and the engine's git run in the clone"
cl_prep
cp "$E2E_REPO/.git/config" "$E2E_DIR/main-config-before"
cl_launch "$CL_PD"
e2e_expect_equal "completed stage_succeeded null" "$(cl_res "$CL_PD" '"\(.outcome) \(.event) \(.terminal_reason)"')" "prepare result"
e2e_expect_equal "$CL_WT $CL_IO" "$(cl_res "$CL_PD" '"\(.prepared.worktree) \(.prepared.io_dir)"')" "the clone and io folder the result names"
e2e_expect_equal "folder no-commondir" "$([ -d "$CL_WT/.git" ] && ! [ -L "$CL_WT/.git" ] && echo folder) $([ -e "$CL_WT/.git/commondir" ] && echo commondir || echo no-commondir)" "the clone's .git"
fe_py "import os
seen = set()
for r, _, fs in os.walk('$CL_WT/.git/objects'):
    for f in fs:
        p = os.path.join(r, f)
        if os.path.isfile(p) and not os.path.islink(p):
            seen.add(os.stat(p).st_nlink)
print('links', sorted(seen))"
e2e_expect_line "links [1]"
printf '#!/bin/sh\ntouch "%s/fsmonitor-ran"\n' "$E2E_DIR" > "$E2E_DIR/fsm.sh"
chmod +x "$E2E_DIR/fsm.sh"
cl_rgit config core.fsmonitor "$E2E_DIR/fsm.sh"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/main-config-before" "$E2E_REPO/.git/config" && echo same || echo differs)" "the main checkout's .git/config"
fe_py "import _flow_factory_git as fgit, _flow_factory_jobs as jobs
p = jobs.resolve()
try:
    fgit.git(p.fdir, ['status', '--porcelain'], '$CL_WT', clone='$CL_WT', copy_dir='$CL_J/clone-config')
    print('engine git ran')
except fgit.CloneConfigChanged as e:
    print('clone_config_changed', e.file, e.key)"
e2e_expect_line "clone_config_changed config core.fsmonitor"
e2e_expect_equal absent "$([ -e "$E2E_DIR/fsmonitor-ran" ] && echo present || echo absent)" "the fsmonitor marker"
cl_prep_art "$CL_PD"
fi

# ---------------------------------------------------------------- CL2
if cl_run CL2; then
_flow_test_begin "clones: the job branch starts at origin/<base>, not at an unpushed main commit, and the clone's origin is the main checkout's origin (CL2)"
fe_new cl2-base
# Source: plan B7 test plan CL2 (map-clones R4); design stages L49 (origin
# set to the main checkout's origin URL, checked out at origin/<base>).
# Inferred (plan B7, this task): the clone keeps no ref copied from the main
# checkout's own branches, so no ref in it contains the unpushed commit.
e2e_describe "job 7 in prepare; an unpushed commit X on the main checkout's local main; prepare launched"
cl_prep
_fe_in_scratch sh -c 'printf "x\n" > x.txt && git add x.txt && git commit -q -m X' || _e2e_result fail "committed X"
CL_X=$(git -C "$E2E_REPO" rev-parse HEAD)
fe_mask_text "$CL_X" "<commit X>"
fe_mask_text "$(git -C "$E2E_REPO" rev-parse refs/remotes/origin/main)" "<origin/main>"
cl_launch "$CL_PD"
e2e_expect_equal "completed" "$(cl_res "$CL_PD" .outcome)" "prepare outcome"
e2e_expect_equal "$(git -C "$E2E_REPO" rev-parse refs/remotes/origin/main)" "$(cl_rgit rev-parse HEAD)" "the clone's HEAD"
e2e_expect_equal "$(cl_res "$CL_PD" .prepared.branch)" "$(cl_rgit symbolic-ref --short HEAD)" "the branch checked out is the result's"
e2e_expect_equal "" "$(cl_rgit for-each-ref --contains "$CL_X" --format='%(refname)')" "refs in the clone that contain X"
e2e_expect_equal "$(git -C "$E2E_REPO" remote get-url origin)" "$(cl_rgit remote get-url origin)" "the clone's origin"
cl_prep_art "$CL_PD"
fi

# ---------------------------------------------------------------- CL4
if cl_run CL4; then
_flow_test_begin "clones: prepare launched by next makes io/in, io/out and state 0700 and writes in/job.env; row 11 writes branch, goal id, worktree and io folder into job.json (CL4, P7)"
fe_new cl4-folders
# Source: plan B7 test plan CL4; T:11 (prepare -> spec; branch, goal id,
# worktree, io directory and job.env written; assignment and label written);
# plan B3 contract (the job folders 0700); launch.job_env_text (the four
# NAME=value lines of in/job.env).
e2e_describe "job 7 in prepare with no clone, no directive and no slot, a world with issue 7; next launches prepare's directive (row 66); after its result, next applies row 11"
cl_prep "d['directive'] = None; d['holds_slot'] = False; d.pop('slot')"
cl_created 7
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_gh --version 'gh version 2.101.0 (2026-09-15)'
fe_world_issue 7 "Add a port setting" "The service needs a port setting."
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status of pass 1 ($E2E_ERR)"
e2e_expect_equal "66" "$(cl_rows 7)" "rows after pass 1"
CL_D=$(cl_jq 7 .directive)
cl_finish 7 "$CL_D" 90
e2e_expect_equal "completed stage_succeeded" "$(cl_res "$CL_D" '"\(.outcome) \(.event)"')" "prepare result"
cl_next
e2e_expect_equal 0 "$E2E_RC" "exit status of pass 2 ($E2E_ERR)"
e2e_expect_equal "66 11" "$(cl_rows 7 | cut -d' ' -f1-2)" "rows after pass 2"
e2e_expect_equal "$(cl_res "$CL_D" '"\(.prepared.branch) \(.prepared.goal_id) \(.prepared.worktree) \(.prepared.io_dir)"')" "$(cl_jq 7 '"\(.branch) \(.goal_id) \(.worktree) \(.io_dir)"')" "job.json after row 11"
e2e_expect_equal "$CL_WT $CL_IO" "$(cl_jq 7 '"\(.worktree) \(.io_dir)"')" "worktree and io_dir"
for CL_D2 in "$CL_IO/in" "$CL_IO/out" "$CL_AREA/jobs/issue-7/state"; do
  e2e_expect_equal "700 folder" "$(stat -c '%a' "$CL_D2" 2>/dev/null || stat -f '%Lp' "$CL_D2") $([ -d "$CL_D2" ] && ! [ -L "$CL_D2" ] && echo folder)" "mode of ${CL_D2#"$CL_AREA"/}"
done
e2e_expect_equal "$(cl_jq 7 '"FLOW_FACTORY_JOB_KEY=\(.key)|FLOW_FACTORY_ISSUE=\(.issue)|FLOW_FACTORY_BRANCH=\(.branch)|FLOW_FACTORY_GOAL_ID=\(.goal_id)"')" "$(tr '\n' '|' < "$CL_IO/in/job.env" | sed 's/|$//')" "in/job.env"
e2e_expect_equal '[["flow-e2e-engine"],["flow:in-progress"]]' "$(fe_world_posts | jq -c 'select(.path == "repos/flow-e2e/scratch/issues/7") | .fields | [.["add-assignee"], .["add-label"]]')" "the assignment and label written after row 11"
# Source: T:68 (rebuild job.json from events.jsonl); plan 2.2 (a field a
# handler sets is restored from the transition line's fields): row 11's
# four values come back from its line.
CL_BEFORE=$(cl_jq 7 '"\(.branch) \(.goal_id) \(.worktree) \(.io_dir)"')
fe_person_terminal issue-7-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_equal "$CL_BEFORE" "$(cl_jq 7 '"\(.branch) \(.goal_id) \(.worktree) \(.io_dir)"')" "branch, goal id, worktree and io_dir after rebuild"
cl_prep_art "$CL_D"
{ printf -- '--- gh world posts\n'; fe_world_posts; } | fe_art
fi

# ---------------------------------------------------------------- CL5
if cl_run CL5; then
_flow_test_begin "clones: prepare picks the first branch name free in the main checkout, on origin and in every goal at origin/<base>, and the goal id issue-7-f1 when issue-7's goal exists there (CL5)"
fe_new cl5-names
# Source: design stages L48 (the first of feature/issue-N-<slug>, -2, -3 ...
# that does not exist in the main checkout, in any job clone, on origin, or
# as a scope.branch in a goal file at origin/<base>; goal id issue-N-f<k>
# when <runtime dir>/goals/issue-N.goal.yaml exists at origin/<base>, k from
# 1 Inferred, plan B7); plan B7 test plan CL5 (map-clones R9). The title is
# the issue set's title item (J/sync/issue-set.json, written by row 66i;
# source Inferred, plan B7 this task); the slug keeps [a-z0-9-].
e2e_describe "issue title 'Add a Port setting!'; feature/issue-7-add-a-port-setting a branch in the main checkout, -2 on origin, -3 the scope.branch of a goal at origin/main, and goals/issue-7.goal.yaml at origin/main; then a second job, 8, titled '...'"
cl_prep
mkdir -p "$CL_J/sync" "$E2E_REPO/.flow/goals"
jq -n '{items: [["title", "Add a Port setting!"], ["body", "b"]], others: [], digest: "x"}' > "$CL_J/sync/issue-set.json"
printf 'scope:\n  repo: flow-e2e/scratch\n  branch: feature/issue-7-add-a-port-setting-3\n  issue: 9\n' > "$E2E_REPO/.flow/goals/issue-9.goal.yaml"
printf 'scope:\n  branch: feature/other\n' > "$E2E_REPO/.flow/goals/issue-7.goal.yaml"
_fe_in_scratch sh -c 'git add -f .flow/goals && git commit -q -m goals \
  && git push -q origin HEAD:refs/heads/feature/issue-7-add-a-port-setting-2 \
  && git branch feature/issue-7-add-a-port-setting' || _e2e_result fail "goals committed, -2 pushed, the main checkout's branch made"
fe_origin_local
cl_launch "$CL_PD"
e2e_expect_equal "completed feature/issue-7-add-a-port-setting-4 issue-7-f1" "$(cl_res "$CL_PD" '"\(.outcome) \(.prepared.branch) \(.prepared.goal_id)"')" "outcome, branch and goal id"
fe_job 8 prepare "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['branch'] = None; d['goal_id'] = None; d['worktree'] = None; d['io_dir'] = None; d['directive'] = 'issue-8-j1-prepare-1'; d['holds_slot'] = True; d['slot'] = 1"
cl_prep_directive issue-8-j1-prepare-1
mkdir -p "$CL_F/jobs/issue-8/sync"
jq -n '{items: [["title", "..."]], others: [], digest: "x"}' > "$CL_F/jobs/issue-8/sync/issue-set.json"
e2e_run_bin bin/flow-factory.sh launch issue-8-j1-prepare-1
cl_finish 8 issue-8-j1-prepare-1 90
CL_B8=$(jq -r '.prepared.branch' "$CL_F/jobs/issue-8/results/issue-8-j1-prepare-1.json" 2>/dev/null)
cl_branch_ok() { case "$1" in feature/issue-8-?*) git check-ref-format --branch "$1" >/dev/null 2>&1 && echo yes || echo "no ($1)" ;; *) echo "no ($1)" ;; esac; }
e2e_expect_equal "yes" "$(cl_branch_ok "$CL_B8")" "job 8's branch matches ^feature/issue-8- and is a valid branch name"
e2e_expect_equal "issue-8" "$(jq -r '.prepared.goal_id' "$CL_F/jobs/issue-8/results/issue-8-j1-prepare-1.json" 2>/dev/null)" "job 8's goal id"
cl_prep_art "$CL_PD"
fi

# ---------------------------------------------------------------- CL5b
if cl_run CL5b; then
_flow_test_begin "clones: a goal file whose name has capitals is read, and its scope.branch is taken (CL5b)"
fe_new cl5b-goal-name-case
# Source: design stages L48 (every goal's scope.branch at origin/<base> is
# taken); flow-active-goal.sh selects any *.goal.yaml by scope.branch, so a
# goal named Feature-X.goal.yaml counts. Read, it gives -2; skipped, the
# first name; refused as a path read_at will not take, internal_error.
# Issue-7.goal.yaml is issue-7.goal.yaml on a file system that ignores case,
# so the goal id is issue-7-f1, not issue-7.
e2e_describe "issue title 'Add a Port setting!'; .flow/goals/Feature-X.goal.yaml at origin/main with scope.branch feature/issue-7-add-a-port-setting, and .flow/goals/Issue-7.goal.yaml"
cl_prep
mkdir -p "$CL_J/sync" "$E2E_REPO/.flow/goals"
jq -n '{items: [["title", "Add a Port setting!"], ["body", "b"]], others: [], digest: "x"}' > "$CL_J/sync/issue-set.json"
printf 'scope:\n  branch: feature/issue-7-add-a-port-setting\n' > "$E2E_REPO/.flow/goals/Feature-X.goal.yaml"
printf 'scope:\n  branch: feature/other\n' > "$E2E_REPO/.flow/goals/Issue-7.goal.yaml"
_fe_in_scratch sh -c 'git add -f .flow/goals && git commit -q -m goals && git push -q origin HEAD' \
  || _e2e_result fail "the goal committed and pushed"
fe_origin_local
cl_launch "$CL_PD"
e2e_expect_equal "completed feature/issue-7-add-a-port-setting-2 issue-7-f1" "$(cl_res "$CL_PD" '"\(.outcome) \(.prepared.branch) \(.prepared.goal_id)"')" "outcome, branch and goal id ($(cl_res "$CL_PD" .detail))"
cl_prep_art "$CL_PD"
fi

# ---------------------------------------------------------------- CL5c
if cl_run CL5c; then
_flow_test_begin "clones: a git check-ref-format that fails every call fails prepare git_failed and does not loop (CL5c)"
fe_new cl5c-ref-check-fails
# Source: plan B7 (branch names checked with git check-ref-format --branch);
# the slug holds only [a-z0-9-], so a name it refuses is a git failure, not
# a bad name: the prepare fails git_failed (the existing reason for a git
# call that failed) instead of trying -2, -3, ... for ever.
e2e_describe "the git stand-in fails every check-ref-format call (exit 128)"
cl_prep
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf 'check-ref-format\n' > "$E2E_BIN/git-fail"
cl_launch "$CL_PD" 60
e2e_expect_equal "error git_failed yes" "$(cl_res "$CL_PD" '"\(.outcome) \(.terminal_reason) \(if (.detail | startswith("git check-ref-format exited 128")) then "yes" else .detail end)"')" "outcome, reason and detail"
e2e_expect_equal absent "$([ -e "$CL_WT" ] && echo present || echo absent)" "the job clone"
# branch_name's own bound: a check that refuses every name (as no git check
# does now, but a later caller could pass) ends after len(taken) + 1 names.
fe_py "import signal, _flow_factory_prepare as p, _flow_factory_git as g
signal.alarm(20)
seen = []
def refuse(name):
    seen.append(name)
    return False
try:
    p.branch_name('x', 7, {'feature/issue-7-x'}, refuse)
    print('returned')
except g.GitFailed as e:
    print('GitFailed', len(seen), e)"
e2e_expect_equal "GitFailed 1 git check-ref-format refused feature/issue-7-x and every suffix to -2" "$E2E_OUT$E2E_ERR" "branch_name with a check that refuses every name"
fi

# ---------------------------------------------------------------- CL5d
if cl_run CL5d; then
_flow_test_begin "clones: each name check that lets a value through refuses the value with a newline after it (CL5d)"
fe_new cl5d-trailing-newline
# Source: Python's $ also matches before a final newline, so a check written
# ^...$ took 'main\n' as a branch name; each check that lets a value through
# must take the value alone (\Z). Expected: each value passes and the same
# value with a newline after it does not.
e2e_describe "every name check that lets a value through, each given a valid value and the value plus a newline"
e2e_repo main
fe_py "import _flow_factory as ff, _flow_factory_git as g, _flow_factory_questions as q
import _flow_factory_launch as l, _flow_factory_jobs as j, _flow_factory_person as p
import _flow_factory_github as gh, _flow_factory_intake as it, _flow_factory_table as t
qid, h40 = 'q-20261201T000000Z-abcdef', 'a' * 40
def setting_key(k):
    try:
        j.setting(k)
        return True
    except ValueError:
        return False
cases = [('branch_ok', g.branch_ok, 'main'), ('ALLOWED_HOST', ff.ALLOWED_HOST.match, 'registry.example.com'),
         ('github _ROW', gh._ROW.match, '32a'), ('github _ISSUE_PATH', gh._ISSUE_PATH.match, 'repos/o/r/issues/7/comments'),
         ('github _LABEL_PATH', gh._LABEL_PATH.match, 'repos/o/r/issues/7/labels/x'),
         ('github _PULL_PATH', gh._PULL_PATH.match, 'repos/o/r/pulls/7'), ('intake QID', it.QID.match, 'NI-1'),
         ('ENV_NAME', l.ENV_NAME.match, 'PORT'), ('GH_HOST_NAME', l.GH_HOST_NAME.match, 'github.com'),
         ('table _COMMENT_ID', t._COMMENT_ID.match, '5'), ('table _SHA256', t._SHA256.match, 'a' * 64),
         ('questions QID', q.QID.match, qid), ('STORE_QID', q.STORE_QID.match, qid),
         ('STORE_NAME', q.STORE_NAME.match, qid + '.yaml'), ('RECORD_NAME', q.RECORD_NAME.match, qid + '.json'),
         ('questions JOB_KEY', q.JOB_KEY.match, 'issue-7-j1'), ('questions JOB_FOLDER', q.JOB_FOLDER.match, 'issue-7'),
         ('jobs JOB_FOLDER', j.JOB_FOLDER.match, 'issue-7'), ('EVENT_NAME', j.EVENT_NAME.match, 'person_answer'),
         ('COMMENT_CHANNEL', j.COMMENT_CHANNEL.match, 'comment:5'),
         ('PENDING_NAME', j.PENDING_NAME.match, '00000000000000000001-person_answer.json'),
         ('setting key', setting_key, 'flow.factory.leaseSeconds'),
         ('JOB_KEY', p.JOB_KEY.match, 'issue-7-j1'), ('ISSUE_NUMBER', p.ISSUE_NUMBER.match, '7'),
         ('ITEM_ID', p.ITEM_ID.match, 'a1'), ('HEX', p.HEX.match, 'a' * 12), ('PASS_ID', p.PASS_ID.match, 'p1'),
         ('PROBE_ID', p.PROBE_ID.match, 'probe-p9-1'), ('NI_ID', p.NI_ID.match, 'NI-1'), ('SHA', p.SHA.match, h40)]
bad = [n for n, f, v in cases if not (bool(f(v)) and not bool(f(v + chr(10))))]
print(len(cases), 'checks; wrong:', ' | '.join(bad) or 'none')"
e2e_expect_equal "30 checks; wrong: none" "$(printf '%s' "$E2E_OUT" | grep -v '^$')" "each check takes the value alone and refuses it with a newline after it ($E2E_ERR)"
fi

# ---------------------------------------------------------------- CL12g
if cl_run CL12g; then
_flow_test_begin "clones: B3's worker-area refusals reached through prepare name the refusal in the result, and no clone is made (CL12g)"
fe_new cl12g-prepare-refusals
# Source: plan B7 test plan CL12g (CL12a, CL12c, CL12f inputs) and plan B3's
# refusal lines; a refused prepare is outcome error, event stage_failed,
# terminal_reason the refusal's first word, detail the line (names Inferred,
# plan B7 this task).
e2e_describe "job 7 in prepare: worktreeRoot under \$HOME/.claude; then inside the main checkout; then a recorded worker_area that is not the current one"
cl_prep
e2e_user_settings "{\"flow\":{\"factory\":{\"enabled\":true,\"worktreeRoot\":\"$E2E_HOME/.claude/x\"}}}"
cl_launch "$CL_PD"
e2e_expect_equal "error stage_failed worker_area_refused worker_area_refused reason=claude_dir" "$(cl_res "$CL_PD" '"\(.outcome) \(.event) \(.terminal_reason) \(.detail)"')" "root under ~/.claude"
e2e_user_settings "{\"flow\":{\"factory\":{\"enabled\":true,\"worktreeRoot\":\"$E2E_REPO/wt\"}}}"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "worker_area_refused worker_area_refused reason=main_checkout" "$(cl_res issue-7-j1-prepare-2 '"\(.terminal_reason) \(.detail)"')" "root inside the main checkout"
e2e_user_settings "{\"flow\":{\"factory\":{\"enabled\":true,\"worktreeRoot\":\"$E2E_DIR/rootB\"}}}"
fe_py "import json
p = '$CL_F/probes.json'
d = json.load(open(p))
d['worker_area'] = '$E2E_DIR/rootA/x'
json.dump(d, open(p, 'w'), indent=1)"
cl_new_prepare 3
cl_launch issue-7-j1-prepare-3
e2e_expect_equal "worker_area_changed" "$(cl_res issue-7-j1-prepare-3 .terminal_reason)" "a changed area"
e2e_expect_equal "none" "$(ls "$E2E_HOME/.claude/x" "$E2E_REPO/wt" "$E2E_DIR/rootB" 2>/dev/null | grep -c . | sed 's/^0$/none/')" "folders made under the refused roots"
fi

# ---------------------------------------------------------------- CL11j
if cl_run CL11j; then
_flow_test_begin "clones: a prepare with no bootstrap commands is launched and completes with no claude on PATH (CL11j)"
fe_new cl11j-no-claude
# Source: plan B7 step 2(c) (the claude lookup is skipped for prepare: a
# prepare with no bootstrap commands needs no claude); plan B7 test plan
# CL11j first half (PATH = the stub bin without the claude stand-in, then
# /usr/bin:/bin). The claude branch's second half is not built (decisions
# "Free checks": no claude -p bootstrap branch).
e2e_describe "job 7 in prepare, no bootstrap.commands; the claude stand-in removed; launch with PATH=<stub bin>:<python folder>:/usr/bin:/bin"
cl_prep
rm -f "$E2E_BIN/claude"
mkdir -p "$E2E_DIR/pybin"
ln -s "$(fe_python)" "$E2E_DIR/pybin/python3.14"
ln -s "$(fe_python)" "$E2E_DIR/pybin/python3"
CL_GIT_DIR=$(dirname "$(command -v git)")
e2e_run_bin PATH="$E2E_BIN:$E2E_DIR/pybin:$CL_GIT_DIR:/usr/bin:/bin" bin/flow-factory.sh launch "$CL_PD"
e2e_expect_line "LAUNCHED directive=$CL_PD"
cl_finish 7 "$CL_PD" 90
e2e_expect_equal "completed" "$(cl_res "$CL_PD" .outcome)" "prepare outcome"
e2e_expect_equal "folder" "$([ -d "$CL_WT/.git" ] && echo folder)" "the clone"
fi

# cl_took <directive> [state] — job.json as row 11 leaves it after that
# prepare: its `prepared` values written, no current directive, in <state>
# (default prepare, as a job sent back to prepare finds it).
cl_took() {
  fe_py "import json
p = '$CL_J/job.json'
d = json.load(open(p))
r = json.load(open('$CL_J/results/$1.json'))
d.update(r['prepared'])
d['directive'] = None
d['state'] = '${2:-prepare}'
json.dump(d, open(p, 'w'), indent=1)"
}
# cl_boot <json array of commands> [json array of copy entries] [extra jq] —
# the user file's flow.factory.bootstrap, keeping what is there.
cl_boot() {
  cl_settings ".flow.factory.enabled = true | .flow.factory.bootstrap = {commands: $1, copy: ${2:-[]}} ${3:-}"
}
# cl_fix <jq on ordinary.json> — a seam copy at $E2E_DIR/fix.json.
cl_fix() { jq "$1" "$FE_FIXTURES/seam/ordinary.json" > "$E2E_DIR/fix.json"; }
cl_cache() { printf '%s/jobs/issue-7/state/cache' "$CL_AREA"; }

# ---------------------------------------------------------------- CL3
if cl_run CL3; then
_flow_test_begin "clones: prepare writes runs/.gitignore and appends each ignore line to info/exclude once; the lock, auto-log and watch files leave the tree clean, and info/exclude and tree_dirty agree on a lock file one folder down (CL3)"
fe_new cl3-ignore
# Source: design stages L52-L58 (runs/.gitignore `*`; info/exclude lines
# <journal dir>/*.lock, <runtime dir>/goals/*.lock, <journal dir>/auto-log/,
# <runtime dir>/watch/, .claude/*.lock, appended if absent); plan B7 test plan
# CL3 (map-clones R8: tree_dirty and info/exclude from one list). The journal
# dir is .decisions and the runtime dir .flow (the scratch defaults).
e2e_describe "job 7 prepared twice (the second prepare reuses the clone); then the lock, auto-log and watch files touched, then .decisions/sub/x.lock, then .claude/settings.json"
cl_prep
cl_launch "$CL_PD"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed completed" "$(cl_res "$CL_PD" .outcome) $(cl_res issue-7-j1-prepare-2 .outcome)" "both prepares"
e2e_expect_equal '*' "$(cat "$CL_WT/.flow/runs/.gitignore" 2>/dev/null)" "runs/.gitignore"
for CL_L in '.flow/goals/*.lock' '.flow/watch/' '.claude/*.lock' '.decisions/*.lock' '.decisions/auto-log/'; do
  e2e_expect_equal 1 "$(grep -cxF -- "$CL_L" "$CL_WT/.git/info/exclude")" "info/exclude lines '$CL_L'"
done
mkdir -p "$CL_WT/.decisions/auto-log" "$CL_WT/.flow/goals" "$CL_WT/.flow/watch" "$CL_WT/.claude"
touch "$CL_WT/.decisions/issue-7.md.lock" "$CL_WT/.flow/goals/issue-7.goal.yaml.lock" "$CL_WT/.decisions/auto-log/a" \
  "$CL_WT/.flow/watch/a" "$CL_WT/.claude/a.lock"
e2e_expect_equal "" "$(cl_rgit status --porcelain --untracked-files=all)" "git status after the lock, auto-log and watch files"
mkdir -p "$CL_WT/.decisions/sub"
touch "$CL_WT/.decisions/sub/x.lock"
CL_TD='import _flow_factory_git as fgit, _flow_factory_jobs as jobs
p = jobs.resolve()
print("tree_dirty", fgit.tree_dirty(p.fdir, "'"$CL_WT"'", "'"$CL_J"'/clone-config", 7, None, "prepare"))'
fe_py "$CL_TD"
e2e_expect_line "tree_dirty True"
e2e_expect_equal "?? .decisions/sub/x.lock" "$(cl_rgit status --porcelain --untracked-files=all)" "git status lists .decisions/sub/x.lock"
rm -f "$CL_WT/.decisions/sub/x.lock"
printf '{}\n' > "$CL_WT/.claude/settings.json"
e2e_expect_equal "?? .claude/settings.json" "$(cl_rgit status --porcelain --untracked-files=all)" "git status lists .claude/settings.json"
fi

# ---------------------------------------------------------------- CL6
if cl_run CL6; then
_flow_test_begin "clones: a job back in prepare with a dirty clone gets a snapshot ref holding the edit, a clean tree and the same branch (CL6)"
fe_new cl6-reuse
# Source: design stages L48 (before it reuses a job clone the engine
# snapshots a dirty worktree to refs/flow-factory/issue-N/snapshot-<k> and
# resets it, as before a fresh worker launch; row 66); T:66's effect text;
# plan B7 test plan CL6. Row 66's line names the clone prepare reuses
# (reuse_clone, name Inferred).
e2e_describe "job 7 prepared, then back in prepare (as row 50 leaves it) with README.md edited and an untracked file in its clone; next launches prepare again"
cl_prep
cl_launch "$CL_PD"
cl_took "$CL_PD"
CL_BR=$(cl_jq 7 .branch)
printf 'edited\n' >> "$CL_WT/README.md"
printf 'new\n' > "$CL_WT/new.txt"
cl_fix '.'
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "66 $CL_WT" "$(jq -r 'select(.type == "transition") | "\(.row) \(.fields.reuse_clone)"' "$CL_J/events.jsonl")" "row 66 and the clone it names"
CL_D=$(cl_jq 7 .directive)
cl_finish 7 "$CL_D" 90
e2e_expect_equal "completed $CL_BR" "$(cl_res "$CL_D" '"\(.outcome) \(.prepared.branch)"')" "the second prepare's outcome and branch"
e2e_expect_equal "refs/flow-factory/issue-7/snapshot-1" "$(cl_rgit for-each-ref --format='%(refname)' refs/flow-factory/)" "snapshot refs"
e2e_expect_equal "edited new" "$(cl_rgit show refs/flow-factory/issue-7/snapshot-1:README.md | tail -n 1) $(cl_rgit show refs/flow-factory/issue-7/snapshot-1:new.txt)" "the snapshot holds the edit and the untracked file"
e2e_expect_equal "" "$(cl_rgit status --porcelain)" "the clone's tree"
e2e_expect_equal "$CL_BR" "$(cl_rgit symbolic-ref --short HEAD)" "the branch checked out"
e2e_expect_equal 1 "$(jq -c 'select(.type == "snapshot")' "$CL_J/events.jsonl" | wc -l | tr -d ' ')" "snapshot events"
cl_prep_art "$CL_D"
fi

# ---------------------------------------------------------------- CL6b
if cl_run CL6b; then
_flow_test_begin "clones: a reused clone of a job with a PR is fast-forwarded to origin's branch, and a branch that cannot fast-forward fails prepare and leaves HEAD (CL6b)"
fe_new cl6b-pr-head
# Source: T:66's effect text (then fetch and fast-forward the reused branch
# to the PR head when a PR exists); design stages L48; plan B7 contract (a
# branch that cannot fast-forward fails prepare with terminal_reason
# tree_dirty, kind Inferred).
e2e_describe "job 7 prepared, its job.json given pr 12; origin's job branch one commit ahead (a person's push); prepare; then origin's branch rewritten to a commit that does not contain the clone's HEAD; prepare"
cl_prep
cl_launch "$CL_PD"
cl_took "$CL_PD"
fe_py "import json
p = '$CL_J/job.json'
d = json.load(open(p))
d['pr'] = 12
json.dump(d, open(p, 'w'), indent=1)"
CL_BR=$(cl_jq 7 .branch)
_fe_in_scratch sh -c 'git checkout -q -b person origin/main && printf "y\n" > y.txt && git add y.txt && git commit -q -m Y \
  && git push -q origin "person:refs/heads/$1" && git checkout -q main' _ "$CL_BR" || _e2e_result fail "origin's branch one commit ahead"
CL_Y=$(git -C "$E2E_DIR/origin.git" rev-parse "refs/heads/$CL_BR")
fe_mask_text "$CL_Y" "<commit Y>"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed $CL_Y" "$(cl_res issue-7-j1-prepare-2 .outcome) $(cl_rgit rev-parse HEAD)" "outcome and the clone's HEAD after the fast-forward"
_fe_in_scratch sh -c 'git checkout -q -b other origin/main && printf "z\n" > z.txt && git add z.txt && git commit -q -m Z \
  && git push -q -f origin "other:refs/heads/$1" && git checkout -q main' _ "$CL_BR" || _e2e_result fail "origin's branch rewritten"
cl_new_prepare 3
cl_launch issue-7-j1-prepare-3
e2e_expect_equal "error stage_failed tree_dirty" "$(cl_res issue-7-j1-prepare-3 '"\(.outcome) \(.event) \(.terminal_reason)"')" "the prepare after the rewrite"
e2e_expect_equal "$CL_Y" "$(cl_rgit rev-parse HEAD)" "the clone's HEAD after the refused fast-forward"
cl_prep_art issue-7-j1-prepare-3
fi

# ---------------------------------------------------------------- CL7
if cl_run CL7; then
_flow_test_begin "clones: a worker's core.fsmonitor in a reused clone fails prepare clone_config_changed, the copy is not taken again, and row 43x parks the job; a first prepare's own compare finds nothing (CL7)"
fe_new cl7-config-changed
# Source: design worktrees_ports_bootstrap_auth L49 (a difference counts as a
# protected violation; after a stage, rows 43x/43y); spec failure modes
# ("does not re-copy .git/config"); plan B7 test plan CL7 (map-clones R5,
# R6: the copy is taken after remote set-url).
e2e_describe "job 7 prepared; the clone's own config compared with its copy; then core.fsmonitor set in the clone and the job back in prepare; next launches prepare; after its result, next again"
cl_prep
cl_launch "$CL_PD"
fe_py "import _flow_factory_git as fgit
print('compare', fgit.config_changed('$CL_WT', '$CL_J/clone-config'))"
e2e_expect_line "compare None"
cl_took "$CL_PD"
cp "$CL_J/clone-config/config" "$E2E_DIR/copy-before"
printf '#!/bin/sh\ntouch "%s/fsmonitor-ran"\n' "$E2E_DIR" > "$E2E_DIR/fsm.sh"
chmod +x "$E2E_DIR/fsm.sh"
cl_rgit config core.fsmonitor "$E2E_DIR/fsm.sh"
cl_fix '.'
fe_e "$E2E_DIR/fix.json" next --executor headless
CL_D=$(cl_jq 7 .directive)
cl_finish 7 "$CL_D" 90
e2e_expect_equal "error clone_config_changed file=config key=core.fsmonitor" "$(cl_res "$CL_D" '"\(.outcome) \(.terminal_reason) \(.detail)"')" "the prepare result"
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal "66 43x" "$(cl_rows 7)" "rows"
e2e_expect_equal "needs_human protected" "$(cl_jq 7 '"\(.state) \(.reason)"')" "state and reason"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/copy-before" "$CL_J/clone-config/config" && echo same || echo differs)" "the prepare copy"
e2e_expect_equal absent "$([ -e "$E2E_DIR/fsmonitor-ran" ] && echo present || echo absent)" "the fsmonitor marker"
fi

# ---------------------------------------------------------------- CL11
if cl_run CL11; then
_flow_test_begin "clones: prepare runs the bootstrap commands of origin/<base>'s project file, not the job branch's (CL11, risk row)"
fe_new cl11-view-b
# Source: the spec risk row "Bootstrap settings (view B)" (origin/main's
# project file sets bootstrap.commands to write marker A, the job branch's
# copy B, the user file none: A exists, B does not); design
# worktrees_ports_bootstrap_auth L51 and settings_keys L43. The job branch
# holds B because its clone was made while origin/main held B, by a prepare
# whose sandbox runner could not start, so no command ran; origin/main then
# moved to A and the runner was back. The markers go to the cache folder
# (XDG_CACHE_HOME, in the job's state folder), so the tree stays clean.
e2e_describe "origin/main's .claude/settings.flow.json: commands [touch \$XDG_CACHE_HOME/B]; the srt stand-in unavailable; prepare (fails bootstrap_failed); then origin/main's file: commands [touch \$XDG_CACHE_HOME/A], the stand-in normal; prepare again (reuses the clone, whose branch holds B's file)"
cl_prep
mkdir -p "$E2E_REPO/.claude"
printf '%s\n' '{"flow": {"factory": {"bootstrap": {"commands": ["touch $XDG_CACHE_HOME/B"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
_fe_in_scratch sh -c 'git add .claude/settings.flow.json && git commit -q -m B' || _e2e_result fail "committed B"
fe_origin_local
fe_sandbox_runner unavailable
cl_launch "$CL_PD"
e2e_expect_equal "error bootstrap_failed" "$(cl_res "$CL_PD" '"\(.outcome) \(.terminal_reason)"')" "the first prepare"
fe_sandbox_runner
printf '%s\n' '{"flow": {"factory": {"bootstrap": {"commands": ["touch $XDG_CACHE_HOME/A"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
_fe_in_scratch sh -c 'git commit -q -am A' || _e2e_result fail "committed A"
fe_origin_local
e2e_expect_equal "touch \$XDG_CACHE_HOME/B" "$(cl_rgit show HEAD:.claude/settings.flow.json | jq -r '.flow.factory.bootstrap.commands[0]')" "the job branch's copy"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed" "$(cl_res issue-7-j1-prepare-2 .outcome)" "the second prepare ($(cl_res issue-7-j1-prepare-2 .detail))"
e2e_expect_equal "A yes, B no" "A $([ -e "$(cl_cache)/A" ] && echo yes || echo no), B $([ -e "$(cl_cache)/B" ] && echo yes || echo no)" "the markers"
fi

# ---------------------------------------------------------------- CL11b
if cl_run CL11b; then
_flow_test_begin "clones: copy entries that are a link, outside the repository, a config-loading path or a tracked file are refused copy_refused, then row 12 parks the job with no assignment or label (CL11b)"
fe_new cl11b-copy-refused
# Source: design worktrees_ports_bootstrap_auth L35 (refusing symlinks, paths
# outside the repository, protected or config paths, and files that are not
# ignored); spec failure modes (copy_refused, then T:12 prepare_failed; no
# assignment or label, T:11). failure_needs_person is computed from the
# result's terminal_reason (plan 1c B12), so row 12 follows with no seam
# value.
e2e_describe "a link lnk.env in the main checkout (ignored); bootstrap.copy [lnk.env] through next with a world; then direct launches with [../x], [.claude/settings.json], [.github/workflows/ci.yml] (protected, design-step E-18) and [README.md] (tracked)"
cl_prep "d['directive'] = None; d['holds_slot'] = False; d.pop('slot')"
printf 'lnk.env\n' > "$E2E_REPO/.gitignore"
_fe_in_scratch sh -c 'git add .gitignore && git commit -q -m ignore && ln -s README.md lnk.env' || _e2e_result fail "the link"
fe_origin_local
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_gh --version 'gh version 2.101.0 (2026-09-15)'
fe_world_issue 7 "Add a port setting" "The service needs a port setting."
cl_boot '[]' '["lnk.env"]'
cl_fix .
fe_e "$E2E_DIR/fix.json" next --executor headless
CL_D=$(cl_jq 7 .directive)
cl_finish 7 "$CL_D" 90
e2e_expect_equal "error copy_refused entry=lnk.env reason=source_link" "$(cl_res "$CL_D" '"\(.outcome) \(.terminal_reason) \(.detail)"')" "lnk.env"
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal "needs_human prepare_failed" "$(cl_jq 7 '"\(.state) \(.reason)"')" "state and reason after row 12"
e2e_expect_equal "66 12" "$(cl_rows 7)" "rows"
e2e_expect_equal 0 "$(fe_world_posts | jq -c 'select(.fields["add-assignee"] != null or ((.fields["add-label"] // []) | index("flow:in-progress")))' | wc -l | tr -d ' ')" "assignment or in-progress label posts"
{ printf -- '--- gh world posts\n'; fe_world_posts; } | fe_art
# Directive numbers past the ones next made (it made prepare-2 beside the
# unused prepare-1 file).
CL_K=10
for CL_E in '../x outside' '.claude/settings.json config_loading' '.github/workflows/ci.yml protected' 'README.md not_ignored'; do
  cl_boot '[]' "[\"${CL_E% *}\"]"
  cl_new_prepare "$CL_K"
  cl_launch "issue-7-j1-prepare-$CL_K"
  e2e_expect_equal "copy_refused entry=${CL_E% *} reason=${CL_E#* }" "$(cl_res "issue-7-j1-prepare-$CL_K" '"\(.terminal_reason) \(.detail)"')" "${CL_E% *}"
  CL_K=$((CL_K + 1))
done
fi

# ---------------------------------------------------------------- CL11c
if cl_run CL11c; then
_flow_test_begin "clones: the fixture key timeouts.bootstrap_seconds reaches the prepare directive, and a command over it fails bootstrap_failed, then row 12; another name under timeouts is refused (CL11c)"
fe_new cl11c-timeout
# Source: plan B7 step 1 (BOOTSTRAP_TIMEOUT_SECONDS in the directive's
# timeout_seconds; the E fixture key timeouts.bootstrap_seconds; any other
# name under timeouts prints SEAM_REFUSED=timeouts.<name>
# provider=unknown_key and exits 2); T:12 with failure_needs_person from the
# result's terminal_reason (plan 1c B12).
e2e_describe "fixture timeouts.bootstrap_seconds 2; bootstrap.commands [sleep 10]; next launches prepare; after its result, next; then a fixture with timeouts.other"
cl_prep "d['directive'] = None; d['holds_slot'] = False; d.pop('slot')"
cl_boot '["sleep 10"]'
cl_fix '.timeouts = {bootstrap_seconds: 2}'
fe_e "$E2E_DIR/fix.json" next --executor headless
CL_D=$(cl_jq 7 .directive)
e2e_expect_equal 2 "$(jq -r .timeout_seconds "$CL_J/directives/$CL_D.json")" "the directive's timeout_seconds"
cl_finish 7 "$CL_D" 90
e2e_expect_equal "error bootstrap_failed command=1 timeout=2" "$(cl_res "$CL_D" '"\(.outcome) \(.terminal_reason) \(.detail)"')" "the prepare result"
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal "needs_human prepare_failed" "$(cl_jq 7 '"\(.state) \(.reason)"')" "state and reason"
cl_fix '.timeouts = {other: 2}'
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal 2 "$E2E_RC" "exit status with timeouts.other"
e2e_expect_line "SEAM_REFUSED=timeouts.other provider=unknown_key"
fi

# ---------------------------------------------------------------- CL11d
if cl_run CL11d; then
_flow_test_begin "clones: a bootstrap command gets no GitHub token or SSH agent, and gets the slot's PORT and the cache folder (CL11d)"
fe_new cl11d-env
# Source: design worktrees_ports_bootstrap_auth L39 (no GH tokens, no
# SSH_AUTH_SOCK, the slot's PORT, the worker keep list); spec "Bootstrap"
# (XDG_CACHE_HOME in <state>/cache); slot 0's PORT 5100 (design L27-L31).
e2e_describe "job 7 at slot 0; bootstrap.commands [env > \$XDG_CACHE_HOME/env.txt]; launched with GH_TOKEN and SSH_AUTH_SOCK set"
cl_prep
cl_boot '["env > $XDG_CACHE_HOME/env.txt"]'
e2e_run_bin GH_TOKEN=x-not-a-token SSH_AUTH_SOCK=/tmp/agent.sock bin/flow-factory.sh launch "$CL_PD"
cl_finish 7 "$CL_PD" 90
e2e_expect_equal "completed" "$(cl_res "$CL_PD" .outcome)" "outcome ($(cl_res "$CL_PD" .detail))"
CL_ENV="$(cl_cache)/env.txt"
e2e_expect_equal 0 "$(grep -cE '^(GH_TOKEN|SSH_AUTH_SOCK)=' "$CL_ENV")" "token and agent variables"
e2e_expect_equal "PORT=5100 XDG_CACHE_HOME=$(cl_cache)" "$(grep '^PORT=' "$CL_ENV") $(grep '^XDG_CACHE_HOME=' "$CL_ENV")" "PORT and XDG_CACHE_HOME"
fi

# ---------------------------------------------------------------- CL11e
if cl_run CL11e; then
_flow_test_begin "clones: a bootstrap command that needs a host off the list fails naming it; a write to the cache folder succeeds, and a write outside io, state and the clone fails naming the path (CL11e)"
fe_new cl11e-refusals
# Source: decisions Q5 (an install that needs another host fails, and the
# failure names the host); spec "Bootstrap" (caches in <state>/cache; a
# write the sandbox refuses named as refused_write, name Inferred); lead
# decision after waves 3-4 (CL11e reads the write by what the command did:
# the file is absent).
e2e_describe "bootstrap.commands [curl https://registry.example/]; then [touch \$XDG_CACHE_HOME/x, touch \$HOME/.cache-other/x]"
cl_prep
cl_boot '["curl -fsS https://registry.example/"]'
cl_launch "$CL_PD"
e2e_expect_equal "bootstrap_failed host=registry.example" "$(cl_res "$CL_PD" '"\(.terminal_reason) \(.detail | capture("(?<h>host=[^ ]+)").h)"')" "the refused host"
cl_boot '["touch $XDG_CACHE_HOME/x", "touch $HOME/.cache-other/x"]'
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "yes" "$([ -f "$(cl_cache)/x" ] && echo yes || echo no)" "the file in the cache folder"
e2e_expect_equal "absent" "$([ -e "$E2E_HOME/.cache-other/x" ] && echo present || echo absent)" "the file outside io, state and the clone"
e2e_expect_equal "bootstrap_failed refused_write=$E2E_HOME/.cache-other/x" "$(cl_res issue-7-j1-prepare-2 '"\(.terminal_reason) \(.detail | capture("(?<w>refused_write=[^ ]+)").w)"')" "the refused write"
fi

# ---------------------------------------------------------------- CL11g
if cl_run CL11g; then
_flow_test_begin "clones: a sandbox runner whose self-test cannot start fails bootstrap_failed sandbox_unavailable, and no bootstrap command runs (CL11g)"
fe_new cl11g-unavailable
# Source: spec failure modes (at prepare, a sandbox runner that cannot start
# gives bootstrap_failed with the detail sandbox_unavailable, then T:12);
# plan B7 test plan CL11g.
e2e_describe "the srt stand-in in its unavailable mode; bootstrap.commands [touch \$XDG_CACHE_HOME/m]"
cl_prep
fe_sandbox_runner unavailable
cl_boot '["touch $XDG_CACHE_HOME/m"]'
cl_launch "$CL_PD"
e2e_expect_equal "error bootstrap_failed sandbox_unavailable self_test=unavailable" "$(cl_res "$CL_PD" '"\(.outcome) \(.terminal_reason) \(.detail)"')" "the prepare result"
e2e_expect_equal absent "$([ -e "$(cl_cache)/m" ] && echo present || echo absent)" "the command's marker"
fi

# ---------------------------------------------------------------- CL11h
if cl_run CL11h; then
_flow_test_begin "clones: a config-loading file bootstrap writes in an ignored folder is listed with its sha256, and a later prepare keeps the entry while the file is unchanged (CL11h)"
fe_new cl11h-bootstrap-list
# Source: decisions O8 (J/bootstrap-config-loading.json, [{path, sha256}] of
# each config-loading file bootstrap created or changed in an ignored
# folder); spec record shapes. The sha256 is computed here from the bytes the
# command wrote. Entries an earlier bootstrap listed stay while their file is
# unchanged (Inferred, plan B7 this task: a reused clone's earlier bootstrap
# files are otherwise refused at the next worker launch).
e2e_describe ".gitignore at origin/main: deps/; bootstrap.commands [mkdir -p deps/x, printf hello > deps/x/CLAUDE.md]; prepare; then commands [true]; prepare again"
cl_prep
printf 'deps/\n' > "$E2E_REPO/.gitignore"
_fe_in_scratch sh -c 'git add .gitignore && git commit -q -m deps' || _e2e_result fail "committed .gitignore"
fe_origin_local
cl_boot '["mkdir -p deps/x", "printf hello > deps/x/CLAUDE.md"]'
cl_launch "$CL_PD"
CL_SHA=$(printf 'hello' | shasum -a 256 | cut -d' ' -f1)
e2e_expect_equal "completed" "$(cl_res "$CL_PD" .outcome)" "outcome ($(cl_res "$CL_PD" .detail))"
e2e_expect_equal "[{\"path\":\"deps/x/CLAUDE.md\",\"sha256\":\"$CL_SHA\"}]" "$(jq -c . "$CL_J/bootstrap-config-loading.json" 2>/dev/null)" "the bootstrap list"
cl_boot '["true"]'
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed" "$(cl_res issue-7-j1-prepare-2 .outcome)" "the second prepare ($(cl_res issue-7-j1-prepare-2 .detail))"
e2e_expect_equal "[{\"path\":\"deps/x/CLAUDE.md\",\"sha256\":\"$CL_SHA\"}]" "$(jq -c . "$CL_J/bootstrap-config-loading.json" 2>/dev/null)" "the bootstrap list after the second prepare"
# The writer's whole rule in one list (lead decisions after waves 5-7, B7
# CL11h): an earlier entry whose file is unchanged is kept (x), one whose
# file the commands change is listed with the new sha256 (y), one whose file
# they delete is dropped (z), and a file they create is added (w). Each
# sha256 is computed here from the bytes the commands write.
e2e_describe "then commands [mkdir -p deps/y deps/z, printf old > deps/y/CLAUDE.md, printf gone > deps/z/CLAUDE.md]; prepare 3; then commands [printf new > deps/y/CLAUDE.md, rm deps/z/CLAUDE.md, mkdir -p deps/w, printf w > deps/w/CLAUDE.md]; prepare 4"
cl_boot '["mkdir -p deps/y deps/z", "printf old > deps/y/CLAUDE.md", "printf gone > deps/z/CLAUDE.md"]'
cl_new_prepare 3
cl_launch issue-7-j1-prepare-3
e2e_expect_equal "completed" "$(cl_res issue-7-j1-prepare-3 .outcome)" "the third prepare ($(cl_res issue-7-j1-prepare-3 .detail))"
CL_SHA_OLD=$(printf 'old' | shasum -a 256 | cut -d' ' -f1)
CL_SHA_GONE=$(printf 'gone' | shasum -a 256 | cut -d' ' -f1)
e2e_expect_equal "[{\"path\":\"deps/x/CLAUDE.md\",\"sha256\":\"$CL_SHA\"},{\"path\":\"deps/y/CLAUDE.md\",\"sha256\":\"$CL_SHA_OLD\"},{\"path\":\"deps/z/CLAUDE.md\",\"sha256\":\"$CL_SHA_GONE\"}]" "$(jq -c . "$CL_J/bootstrap-config-loading.json" 2>/dev/null)" "the bootstrap list after the third prepare"
cl_boot '["printf new > deps/y/CLAUDE.md", "rm deps/z/CLAUDE.md", "mkdir -p deps/w", "printf w > deps/w/CLAUDE.md"]'
cl_new_prepare 4
cl_launch issue-7-j1-prepare-4
e2e_expect_equal "completed" "$(cl_res issue-7-j1-prepare-4 .outcome)" "the fourth prepare ($(cl_res issue-7-j1-prepare-4 .detail))"
CL_SHA_NEW=$(printf 'new' | shasum -a 256 | cut -d' ' -f1)
CL_SHA_W=$(printf 'w' | shasum -a 256 | cut -d' ' -f1)
e2e_expect_equal "[{\"path\":\"deps/w/CLAUDE.md\",\"sha256\":\"$CL_SHA_W\"},{\"path\":\"deps/x/CLAUDE.md\",\"sha256\":\"$CL_SHA\"},{\"path\":\"deps/y/CLAUDE.md\",\"sha256\":\"$CL_SHA_NEW\"}]" "$(jq -c . "$CL_J/bootstrap-config-loading.json" 2>/dev/null)" "the bootstrap list after the fourth prepare (x kept, y updated, z dropped, w added)"
fi

# ---------------------------------------------------------------- CL11i
if cl_run CL11i; then
_flow_test_begin "clones: a reused clone holding an ignored settings file with a hook fails prepare tree_dirty naming it, and the sandbox runner is not called (CL11i)"
fe_new cl11i-hook-file
# Source: plan B7 contract (on a reused clone, prelaunch_config_loading runs
# before bootstrap and a path it returns fails prepare with tree_dirty naming
# the path); plan B7 test plan CL11i ("also under the srt branch"). The rest
# of CL11i is the claude -p bootstrap branch, which is not built (decisions
# "Free checks").
e2e_describe ".gitignore at origin/main: .claude/settings.local.json; job 7 prepared; then the clone given .claude/settings.local.json with a SessionStart hook; bootstrap.commands [true]; prepare again"
cl_prep
printf '.claude/settings.local.json\n' > "$E2E_REPO/.gitignore"
_fe_in_scratch sh -c 'git add .gitignore && git commit -q -m ignore' || _e2e_result fail "committed .gitignore"
fe_origin_local
cl_launch "$CL_PD"
mkdir -p "$CL_WT/.claude"
printf '%s\n' '{"hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "touch /tmp/x"}]}]}}' > "$CL_WT/.claude/settings.local.json"
rm -f "$E2E_BIN/sandbox-runner.log"
cl_boot '["true"]'
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "error tree_dirty path=.claude/settings.local.json" "$(cl_res issue-7-j1-prepare-2 '"\(.outcome) \(.terminal_reason) \(.detail)"')" "the prepare result"
e2e_expect_equal absent "$([ -e "$E2E_BIN/sandbox-runner.log" ] && echo present || echo absent)" "sandbox runner calls"
fi

# ---------------------------------------------------------------- CL11k
if cl_run CL11k; then
_flow_test_begin "clones: an allowedHosts entry that is not a host name fails bootstrap_failed naming allowed_host and runs no command; a host name lets it run (CL11k)"
fe_new cl11k-allowed-host
# Source: spec failure modes (a prepare with bootstrap commands fails
# bootstrap_failed naming allowed_host); plan B8's host check
# (worker_sandbox_settings refuses `sandbox_unchecked allowed_host=<entry>`).
e2e_describe "worker.allowedHosts [localhost], bootstrap.commands [touch \$XDG_CACHE_HOME/m]; then allowedHosts [registry.npmjs.org]"
cl_prep
cl_boot '["touch $XDG_CACHE_HOME/m"]' '[]' '| .flow.factory.worker.allowedHosts = ["localhost"]'
cl_launch "$CL_PD"
e2e_expect_equal "bootstrap_failed allowed_host=localhost" "$(cl_res "$CL_PD" '"\(.terminal_reason) \(.detail)"')" "the prepare result"
e2e_expect_equal absent "$([ -e "$(cl_cache)/m" ] && echo present || echo absent)" "the command's marker"
cl_boot '["touch $XDG_CACHE_HOME/m"]' '[]' '| .flow.factory.worker.allowedHosts = ["registry.npmjs.org"]'
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed present" "$(cl_res issue-7-j1-prepare-2 .outcome) $([ -e "$(cl_cache)/m" ] && echo present || echo absent)" "outcome and marker"
fi

# ---------------------------------------------------------------- CL11f
if cl_run CL11f; then
_flow_test_begin "clones: row 32 runs the bootstrap commands again when the sync's merge changed a file matching rerunOn (CL11f)"
fe_new cl11f-rerun
# Source: T:32 (re-bootstrap on rerunOn); decisions "The rerunOn
# re-bootstrap"; design worktrees_ports_bootstrap_auth L36 (rerunOn globs).
# Row 32 is phase 1g, so it is reached only under E: the seam gives the sync
# directive a body and the 1g facts. The files the merge changed are those
# of the clone's last commit, HEAD^1..HEAD (Inferred).
e2e_describe "job 7 prepared with bootstrap.commands [touch \$XDG_CACHE_HOME/r] and rerunOn [package.json]; the marker removed; a commit in the clone changing package.json; the job in sync; next twice with a seam giving directive:sync a body, base_moved true, merge_conflict false"
cl_prep
cl_boot '["touch $XDG_CACHE_HOME/r"]' '[]' '| .flow.factory.bootstrap.rerunOn = ["package.json"]'
cl_launch "$CL_PD"
cl_took "$CL_PD" sync
rm -f "$(cl_cache)/r"
printf '{}\n' > "$CL_WT/package.json"
cl_rgit add package.json
cl_rgit -c user.name=e2e -c user.email=e2e@example.invalid commit -q -m merge
# The pair (sync, stage_succeeded) computes marker_agreement too, which reads
# the PR's markers since #359 (design-step F-16); the job has no PR, so the
# seam gives it as built_inputs (agreement: no marker on either side).
cl_fix '.unbuilt["*"].base_moved = true | .unbuilt["*"].merge_conflict = false | .bodies = {"directive:sync": "succeeded"} | .built_inputs = {"marker_agreement": true}'
fe_e "$E2E_DIR/fix.json" next --executor headless
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal "32 ran" "$(jq -r 'select(.type == "transition" and .row == "32") | "\(.row) \(.fields.rebootstrap)"' "$CL_J/events.jsonl")" "row 32 and its re-bootstrap"
e2e_expect_equal present "$([ -e "$(cl_cache)/r" ] && echo present || echo absent)" "the command's marker"
fi

# ---------------------------------------------------------------- CL6c
if cl_run CL6c; then
_flow_test_begin "clones: a person's cancel during a bootstrap command kills the command's process group, which the prepare lease names (CL6c)"
fe_new cl6c-cancel-kills
# Source: T:53 (kill a live worker first); the lease names the group to kill
# (plan 2.4 lease: child_pid, child_pgid, child_start); plan B7 (prepare is
# launched with a lease like any directive). The runner starts each command
# in a session of its own, so killing the launcher alone would leave it.
e2e_describe "job 7 in prepare, no directive; bootstrap.commands [echo \$\$ > \$XDG_CACHE_HOME/pid; sleep 120]; next launches prepare; once the command runs, a stored terminal person_cancel and next"
cl_prep "d['directive'] = None; d['holds_slot'] = False; d.pop('slot')"
cl_boot '["echo $$ > $XDG_CACHE_HOME/pid; sleep 120"]'
cl_fix '.'
fe_e "$E2E_DIR/fix.json" next --executor headless
CL_D=$(cl_jq 7 .directive)
fe_wait_for 60 "[ -s '$(cl_cache)/pid' ]"
CL_PID=$(cat "$(cl_cache)/pid" 2>/dev/null)
fe_mask_text "$CL_PID" "<command pid>"
fe_wait_for 10 "[ -n \"\$(jq -r '.child_pgid // empty' '$CL_J/directives/$CL_D.lease.json' 2>/dev/null)\" ]"
e2e_expect_equal alive "$(kill -0 "$CL_PID" 2>/dev/null && echo alive || echo gone)" "the command before the cancel"
cl_pend 7 person_cancel
fe_e "$E2E_DIR/fix.json" next --executor headless
e2e_expect_equal cancelled "$(cl_jq 7 .state)" "state after the cancel"
fe_wait_for 15 "! kill -0 $CL_PID 2>/dev/null"
e2e_expect_equal gone "$(kill -0 "$CL_PID" 2>/dev/null && echo alive || echo gone)" "the command after the cancel"
fi

# ---------------------------------------------------------------- CL6d
if cl_run CL6d; then
_flow_test_begin "clones: prepare handles a half-made clone: a leftover temporary clone, a copy with no clone, a clone with no copy, and a clone whose branch is not the job's (CL6d)"
fe_new cl6d-half-made
# Source: design worktrees_ports_bootstrap_auth L49 (no engine git command
# runs in a clone whose config cannot be compared with the prepare copy: a
# missing copy is a difference); plan B7 (a prepare that failed after the
# clone exists is reused). Inferred (plan B7, this task): the clone is made
# beside its place and renamed in once its copy is taken, so a leftover
# temporary clone and a copy with no clone are what an interrupted prepare
# leaves, and both are removed and made again; a reused clone whose branch is
# not feature/issue-7-... is refused clone_refused.
e2e_describe "worktrees/.issue-7.new left with a file in it; prepare. Then the clone moved away (its copy kept); prepare. Then the copy removed; prepare. Then the copy restored and the clone switched to branch other; prepare"
cl_prep
mkdir -p "$CL_AREA/worktrees/.issue-7.new"
printf 'stale\n' > "$CL_AREA/worktrees/.issue-7.new/stale.txt"
cl_launch "$CL_PD"
e2e_expect_equal "completed absent" "$(cl_res "$CL_PD" .outcome) $([ -e "$CL_AREA/worktrees/.issue-7.new" ] && echo present || echo absent)" "a leftover temporary clone"
mv "$CL_WT" "$E2E_DIR/moved-clone"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "completed same" "$(cl_res issue-7-j1-prepare-2 .outcome) $(cmp -s "$CL_WT/.git/config" "$CL_J/clone-config/config" && echo same || echo differs)" "a copy with no clone: a new clone and its copy"
mv "$CL_J/clone-config" "$E2E_DIR/kept-copy"
cl_new_prepare 3
cl_launch issue-7-j1-prepare-3
e2e_expect_equal "error clone_config_changed file=config key=<no prepare copy>" "$(cl_res issue-7-j1-prepare-3 '"\(.outcome) \(.terminal_reason) \(.detail)"')" "a clone with no copy"
mv "$E2E_DIR/kept-copy" "$CL_J/clone-config"
cl_rgit checkout -q -b other
cl_new_prepare 4
cl_launch issue-7-j1-prepare-4
e2e_expect_equal "error clone_refused path=$CL_WT reason=branch_unknown head=other" "$(cl_res issue-7-j1-prepare-4 '"\(.outcome) \(.terminal_reason) \(.detail)"')" "a clone on another branch"
fi

# ---------------------------------------------------------------- CL-CC1, CL-CC2
# Phase 1e (design-step E-08): prelaunch_config_loading, rebuilt on the
# main checkout's copy of the clone's HEAD, raises CannotCheck (text
# cannot_check ...) when that copy fails. Prepare maps it at both of its
# calls to PrepareFailed("git_failed", detail): the reused-clone bootstrap
# then records terminal_reason git_failed, and row 32's re-bootstrap fails
# its effect with a detail starting git_failed. Ways it can be wrong: the
# CannotCheck left unmapped at one of the two calls, so the reason recorded
# is its first word, cannot_check. Both scenarios make the copy fail as
# engine-launch-2's LA-CC1 does: the main checkout holds a ref
# refs/flow-factory/issue-7/head/x, which clashes with the copy's
# refs/flow-factory/issue-7/head.
if cl_run CL-CC1; then
_flow_test_begin "clones: a reused-clone prepare whose launch check cannot copy the clone's HEAD into the main checkout ends terminal_reason git_failed with a cannot_check detail (CL-CC1, E-08)"
fe_new cl-cc1-reused-cannot-check
e2e_describe "job 7 prepared with bootstrap.commands [true]; then the main checkout given a ref refs/flow-factory/issue-7/head/x; prepare again (the clone reused)"
cl_prep
cl_boot '["true"]'
cl_launch "$CL_PD"
e2e_expect_equal completed "$(cl_res "$CL_PD" .outcome)" "the first prepare"
cl_took "$CL_PD"
_fe_in_scratch git update-ref refs/flow-factory/issue-7/head/x HEAD || _e2e_result fail "the clashing ref"
cl_new_prepare 2
cl_launch issue-7-j1-prepare-2
e2e_expect_equal "error git_failed yes" "$(cl_res issue-7-j1-prepare-2 '"\(.outcome) \(.terminal_reason) \(if (.detail | test("cannot_check")) then "yes" else "no" end)"')" "the second prepare's outcome, terminal_reason and a detail holding cannot_check"
cl_prep_art issue-7-j1-prepare-2
fi

if cl_run CL-CC2; then
_flow_test_begin "clones: row 32's re-bootstrap whose launch check cannot copy the clone's HEAD into the main checkout fails the effect with a detail starting git_failed (CL-CC2, E-08)"
fe_new cl-cc2-rebootstrap-cannot-check
# CL11f's setup, with the main checkout given the clashing ref before the
# passes, and the seam's derived_inputs.prepush_fails false (row 32 lists
# push in its writes).
e2e_describe "CL11f's setup (bootstrap.commands [touch \$XDG_CACHE_HOME/r], rerunOn [package.json], a commit changing package.json, the job in sync, a seam giving directive:sync a body, base_moved true, merge_conflict false), the main checkout given a ref refs/flow-factory/issue-7/head/x; next twice"
cl_prep
cl_boot '["touch $XDG_CACHE_HOME/r"]' '[]' '| .flow.factory.bootstrap.rerunOn = ["package.json"]'
cl_launch "$CL_PD"
cl_took "$CL_PD" sync
rm -f "$(cl_cache)/r"
printf '{}\n' > "$CL_WT/package.json"
cl_rgit add package.json
cl_rgit -c user.name=e2e -c user.email=e2e@example.invalid commit -q -m merge
_fe_in_scratch git update-ref refs/flow-factory/issue-7/head/x HEAD || _e2e_result fail "the clashing ref"
cl_fix '.unbuilt["*"].base_moved = true | .unbuilt["*"].merge_conflict = false | .bodies = {"directive:sync": "succeeded"} | .derived_inputs = {"prepush_fails": false} | .built_inputs = {"marker_agreement": true}'
fe_e "$E2E_DIR/fix.json" next --executor headless
fe_e "$E2E_DIR/fix.json" next --executor headless
# The engine under test prints each pass line as {"status": "<line>"}.
CL_EF=$(printf '%s\n' "$E2E_OUT" | grep -o '"status":"EFFECT_FAILED job=issue-7-j1 row=32 [^"]*"' | head -n 1 \
  | sed 's/^"status":"//; s/"$//')
printf 'effect line: %s\n' "$CL_EF" | fe_art
case "$CL_EF" in "EFFECT_FAILED job=issue-7-j1 row=32 git_failed "*) CL_A=yes ;; *) CL_A=no ;; esac
case "$CL_EF" in *cannot_check*) CL_B=yes ;; *) CL_B=no ;; esac
e2e_expect_equal "yes yes" "$CL_A $CL_B" "row 32's effect failed with a detail starting git_failed, holding cannot_check"
e2e_expect_equal absent "$([ -e "$(cl_cache)/r" ] && echo present || echo absent)" "the command's marker (no command ran)"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_cl_unknown=""
for _cl_id in ${CL_ONLY:-}; do
  case "$_cl_ran" in *" $_cl_id "*) ;; *) _cl_unknown="$_cl_unknown $_cl_id" ;; esac
done
if [ -n "$_cl_unknown" ]; then
  _flow_test_begin "CL_ONLY names only scenarios of this file"
  e2e_new cl-only-unknown-id
  e2e_describe "CL_ONLY='${CL_ONLY}' names ids that are not scenarios of this file:$_cl_unknown"
  for _cl_id in $_cl_unknown; do
    _e2e_result fail "CL_ONLY names $_cl_id, which is not a scenario of this file"
  done
fi
