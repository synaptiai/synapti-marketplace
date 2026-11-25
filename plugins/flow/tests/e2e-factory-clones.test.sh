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
#
# CL_ONLY=<id> (CL11a, CL12a ... CL12m) runs only that scenario.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

cl_run() { [ -z "${CL_ONLY:-}" ] || [ "$CL_ONLY" = "$1" ]; }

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
fe_py "$CL_PRE
os.environ['XDG_STATE_HOME'] = '$E2E_DIR/xdg'
p2 = jobs.resolve(cwd='$E2E_DIR/second')
show('area', jobs.area, p2)
print('sessions_root', ff.read_record(os.path.join(p2.fdir, 'probes.json')).get('sessions_root'))"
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
e2e_expect_equal "700 directory" "$(stat -f '%Lp' "$CL_STATE" 2>/dev/null || stat -c '%a' "$CL_STATE") $([ -d "$CL_STATE" ] && ! [ -L "$CL_STATE" ] && echo directory)" "the state folder after the launch"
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
