# shellcheck shell=bash
# The factory gate (phase 1e, #358): the path matcher of the protected and
# config-loading sets (bin/_flow_factory_match.py, re-exported by
# bin/_flow_factory_gate.py), and the main-checkout view every launch check,
# gate and push reads (fgit.main_view and fgit.copy_head, design-step E-02).
# Module calls run through fe_py on job clones made by fe_job_clone, with a
# local bare origin made by fe_origin_local.
#
# Ways it can be wrong, written down before the checks:
#   GA-M1 the matcher uses fnmatch, so `*` crosses `/` and `**/CLAUDE.md`
#         misses a top-level CLAUDE.md; it matches case-sensitively, so a
#         tracked .Claude/settings.json (the file Claude Code loads as
#         .claude/settings.json on APFS) is missed; it compares an NFD name
#         with an NFC pattern byte by byte; or the match module imports an
#         engine module, so the claude stand-in cannot load a copy of it
#         alone by its file path
#   GA-V1 the base B is read from the clone's refs/remotes/origin/<base>,
#         which the worker can move, instead of the main checkout's
#   GA-V3 a base fetch that fails is read as "no change" instead of
#         "cannot check"
#   GA-V4 git runs in a clone whose config gained a key after prepare (a
#         core.fsmonitor program then runs)
#   GA-V5 the job-branch fetch shares one `git fetch` with the base fetch, so
#         a deleted remote job branch fails the base fetch too; or the branch
#         is never fetched
#   GA-V6 a given base_sha is fetched again, or is not checked to name a
#         commit in the main checkout
#   GA-V7 the lock a caller passes is held across the network fetches, not
#         only around the copy of the clone's HEAD and the read of H
#   GA-U1 the origin URL the push will name is read from the clone, or
#         under the person's global config instead of the engine's git
#         environment
#
# The protected check (protected_violations, protected_sets and
# prelaunch_check in bin/_flow_factory_gate.py, design-step E-03 and
# E-05 to E-08; spec.md risk map rows 2-5, 7 and 15, "unreadable settings
# at B", and the rows on settings, renames, script symlinks, doubled
# slashes, case and parent folders), and check_copy's protected refusal
# (E-18). Ways it can be wrong:
#   GA-V2, GA-V2b the merge base, or the merge base and the committed diff,
#         are computed in the job clone, whose commit-graph and loose
#         objects the worker can write, so a forged parent hides a change
#   GA-P2 H is compared with the base tip instead of the merge base, so a
#         change the base made after the branch point counts
#   GA-P4, GA-P6, GA-P23 only the diff paths are matched, so a committed
#         symlink or gitlink at a protected folder passes
#   GA-P10 only scripts B holds are protected; commands are split only on
#         spaces; a word is looked up as written (scripts//ci.sh), byte for
#         byte (a committed Scripts/ci.sh), or whole (--rcfile=x); a
#         symlinked folder above a script word is not checked; a # inside
#         a word is read as a comment, which bash does not do, so the rest of
#         the command is dropped
#   GA-P10b shell patterns, variables, quoted commands, words with .., glued
#         short options or NAME=value prefixes are resolved after all (the
#         design leaves them as residual risks)
#   GA-P11 a file equal to B's is counted
#   GA-P12..P15 the goal file is compared with B instead of goal_freeze; a
#         deleted goal file is read as "equal to B"; other goal files pass;
#         a new goal file before the freeze is refused
#   GA-P16 the allowlist is matched with fnmatch, so .claude/*.lock also
#         allows .claude/hooks/x.lock
#   GA-P17 bootstrap.copy may copy a protected path into the clone
#   GA-P18 a non-UTF-8 path name raises a decode error
#   GA-P19, GA-P32 a default entry is missing from PROTECTED_DEFAULT
#   GA-P20 an empty merge base is read as "no change"
#   GA-P21, GA-P21b prelaunch_check runs git for a job with no clone or no
#         prepare copy of the clone config, or never runs the check
#   GA-P22, GA-P24, GA-P34 unreadable settings at B (a wrong type, a
#         bootstrap.commands string, a protectedPaths entry ending with /)
#         shrink the protected set instead of raising CannotCheck
#   GA-P25 any deletion is excused
#   GA-P26 bootstrap.commands is read at the ref, which a later fetch moves
#   GA-P28 the sets argument is ignored
#   GA-P29, GA-P29b, GA-P30 the base or user protectedPaths, or the scripts
#         bootstrap.commands names, are left out of the set
#   GA-P31 rename detection keeps only the new path
#   GA-P35 a script path is read as a blob of mode 100644 or 100755 only;
#         folders above a script word are not checked; every symlink at a
#         script path counts, changed or not; the path through a link B
#         holds is not protected
#   GA-P36 the target at B of a protected link is not protected, for a file
#         link or by re-rooting the patterns under a folder link
#   GA-P37 the parent folders of the symlink rule come from a fixed list, or
#         from the plugin default and config-loading sets only; every
#         committed symlink counts; parent-folder findings ignore sets

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# GA_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_ga_ran=" "
ga_run() {
  [ -z "${GA_ONLY:-}" ] || case " $GA_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _ga_ran="$_ga_ran$1 "
}

# ---------------------------------------------------------------- helpers

# ga_setup <name> — a main checkout holding a.txt, with the local bare
# origin origin.git (branch main) and refs/remotes/origin/main; job issue-7
# in build with its clone on feature/issue-7-x-2, one commit (b.txt) ahead of
# the base. Sets GA_F, GA_C and GA_MAIN.
ga_setup() {
  fe_new "$1"
  e2e_repo main
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "ga_setup: the base commit"
  GA_F=$(fe_factory_dir)
  mkdir -p "$GA_F" && printf '*\n' > "$GA_F/.gitignore"
  fe_origin_local
  fe_job 7 build
  fe_job_clone 7
  GA_MAIN=$(cd "$E2E_REPO" && pwd -P)
  GA_C=$(jq -r .worktree "$GA_F/jobs/issue-7/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$GA_C" \
    || _e2e_result fail "ga_setup: the clone's commit"
}

# ga_py <statements> — fe_py with the git module as g, phase 0 as p0, the job
# as job, Paths as P, and helpers: view(**kw) runs main_view and prints its
# result or the CannotCheck; ref(r, where) reads a ref.
ga_py() {
  fe_py "import json, os, shutil, subprocess
import _flow_factory as p0
import _flow_factory_git as g
import _flow_factory_jobs as jobs
F, C, MAIN, E = '$GA_F', '$GA_C', '$GA_MAIN', '$E2E_DIR'
P = jobs.Paths(MAIN, F, '$E2E_ACTIVE_PLUGIN')
job = json.load(open(os.path.join(F, 'jobs', 'issue-7', 'job.json'), encoding='utf-8'))
REAL = g.real_git()
def ref(r, where=None):
    return subprocess.run([REAL, 'rev-parse', '-q', '--verify', r], cwd=where or MAIN, capture_output=True,
                          text=True).stdout.strip()
def view(**kw):
    try:
        return ('view', g.main_view(F, job, P, **kw))
    except p0.CannotCheck as e:
        return ('cannot', e.cause, str(e))
$1"
}

# ---------------------------------------------------------------- GA-M1

if ga_run GA-M1; then
_flow_test_begin "factory gate: path_matches compares with glob.translate's dialect, NFC and case folding, and loads alone from a copy (GA-M1)"
fe_new ga-m1-matcher
e2e_repo main
# Expected (design-step E-05, the matcher, checked there with python3 -I):
# `**/CLAUDE.md` matches CLAUDE.md and a/b/CLAUDE.md; `.claude/*.lock`
# matches .claude/x.lock and not .claude/hooks/x.lock; `.claude/**` matches
# .Claude/settings.json (case folding); the NFD form of .claude/ré.md
# matches the NFC pattern. PROTECTED_DEFAULT is E-05's list, in its order.
e2e_describe "path_matches through the gate module, then through a copy of bin/_flow_factory_match.py alone in an empty folder, loaded by a python3 -I script there with importlib.util.spec_from_file_location"
cat > "$E2E_DIR/pins.py" <<'PY'
import unicodedata
NFD = unicodedata.normalize("NFD", ".claude/ré.md")
NFC = unicodedata.normalize("NFC", ".claude/ré.md")
PINS = [("**/CLAUDE.md", "CLAUDE.md", True), ("**/CLAUDE.md", "a/b/CLAUDE.md", True),
        (".claude/*.lock", ".claude/x.lock", True), (".claude/*.lock", ".claude/hooks/x.lock", False),
        (".claude/**", ".Claude/settings.json", True), (NFC, NFD, True)]
def show(label, fn):
    for pat, rel, want in PINS:
        got = fn(pat, rel)
        print("%s %r %r %s %s" % (label, pat, rel, got, "ok" if got is want else "WRONG"))
PY
mkdir -p "$E2E_DIR/alone"
cp "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_match.py" "$E2E_DIR/alone/" 2>/dev/null
cat > "$E2E_DIR/alone/load.py" <<'PY'
import importlib.util, os, sys
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("flow_match_copy", os.path.join(here, "_flow_factory_match.py"))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
exec(open(sys.argv[1], encoding="utf-8").read())
show("alone", m.path_matches)
PY
fe_py "import sys
import _flow_factory_gate as gate
exec(open('$E2E_DIR/pins.py', encoding='utf-8').read())
show('gate', gate.path_matches)
print('default %r' % (gate.PROTECTED_DEFAULT,))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_no_out " WRONG"
e2e_expect_line "gate '**/CLAUDE.md' 'CLAUDE.md' True ok"
e2e_expect_line "gate '.claude/*.lock' '.claude/hooks/x.lock' False ok"
e2e_expect_line "gate '.claude/**' '.Claude/settings.json' True ok"
e2e_expect_line "default ('.claude/**', '.mcp.json', '**/CLAUDE.md', '**/CLAUDE.local.md', 'AGENTS.md', '.flow/workflows/**', '.flow/triggers/**', '.github/workflows/**', '.github/actions/**', 'CODEOWNERS', '.github/CODEOWNERS', 'docs/CODEOWNERS', '<runtime dir>/goals/**')"
e2e_expect_equal 6 "$(printf '%s\n' "$E2E_OUT" | grep -c ' ok$')" "the six pins hold through the gate module"
_e2e_exec "$(fe_python)" -I "$E2E_DIR/alone/load.py" "$E2E_DIR/pins.py"
e2e_expect_equal 0 "$E2E_RC" "the copy alone loads under python3 -I"
e2e_expect_no_out " WRONG"
e2e_expect_equal 6 "$(printf '%s\n' "$E2E_OUT" | grep -c '^alone .* ok$')" "the six pins hold through the copy alone"
fi

# ---------------------------------------------------------------- GA-V1

if ga_run GA-V1; then
_flow_test_begin "factory gate: main_view reads B in the main checkout, not the clone's refs/remotes/origin/main (GA-V1)"
ga_setup ga-v1-base-in-main
# Expected (design-step E-02 step 2): B is rev-parse refs/remotes/origin/<base>
# in the main checkout; the clone's ref is worker-writable and never read.
e2e_describe "main_view once; the clone's refs/remotes/origin/main is moved to a clone-only commit C; main_view again"
ga_py "first = view()
print('first %s' % first[0])
c = subprocess.run([REAL, 'commit-tree', '-p', 'HEAD', '-m', 'moved', 'HEAD^{tree}'], cwd=C, capture_output=True,
                   text=True, env=dict(os.environ, GIT_AUTHOR_NAME='w', GIT_AUTHOR_EMAIL='w@example.invalid',
                                       GIT_COMMITTER_NAME='w', GIT_COMMITTER_EMAIL='w@example.invalid')).stdout.strip()
subprocess.run([REAL, 'update-ref', 'refs/remotes/origin/main', c], cwd=C, check=True)
print('clone ref moved %s' % (ref('refs/remotes/origin/main', C) == c))
second = view()
print('second %s' % second[0])
v = second[1]
print('base is main ref %s' % (v['base_sha'] == ref('refs/remotes/origin/main')))
print('base is C %s' % (v['base_sha'] == c))
print('head is clone HEAD %s' % (v['head_sha'] == ref('HEAD', C)))
print('head ref in main %s' % (ref('refs/flow-factory/issue-7/head') == ref('HEAD', C)))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "first view"
e2e_expect_line "clone ref moved True"
e2e_expect_line "second view"
e2e_expect_line "base is main ref True"
e2e_expect_line "base is C False"
e2e_expect_line "head is clone HEAD True"
e2e_expect_line "head ref in main True"
fi

# ---------------------------------------------------------------- GA-V3

if ga_run GA-V3; then
_flow_test_begin "factory gate: a base fetch that fails is CannotCheck with the fetch named (GA-V3)"
ga_setup ga-v3-fetch-fails
# Expected (design-step E-02: a failed fetch is "cannot check", never "no
# change"; E-08: CannotCheck carries cause fetch and its text starts with
# cannot_check).
e2e_describe "the bare origin origin.git is removed; main_view with no base_sha"
ga_py "shutil.rmtree(os.path.join(E, 'origin.git'))
r = view()
print('kind %s' % r[0])
if r[0] == 'cannot':
    print('cause %s' % r[1])
    print('starts cannot_check %s' % r[2].startswith('cannot_check'))
    print('names fetch %s' % ('fetch' in r[2]))
print('is Refused %s' % issubclass(p0.CannotCheck, p0.Refused))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "kind cannot"
e2e_expect_line "cause fetch"
e2e_expect_line "starts cannot_check True"
e2e_expect_line "names fetch True"
e2e_expect_line "is Refused True"
fi

# ---------------------------------------------------------------- GA-V4

if ga_run GA-V4; then
_flow_test_begin "factory gate: a clone config key added after prepare is a clone_config finding, and no git runs in the clone (GA-V4)"
ga_setup ga-v4-clone-config
# Expected (design-step E-02 step 3): a difference stops main_view there and
# is returned as a clone_config finding; the fsmonitor program never runs.
e2e_describe "the clone's .git/config gains core.fsmonitor naming a script that touches fsmonitor-ran; main_view"
printf '#!/bin/sh\ntouch "%s/fsmonitor-ran"\n' "$E2E_DIR" > "$E2E_DIR/fsmonitor.sh"
chmod +x "$E2E_DIR/fsmonitor.sh"
_fe_in_scratch git -C "$GA_C" config core.fsmonitor "$E2E_DIR/fsmonitor.sh"
ga_py "r = view()
print('kind %s' % r[0])
print('result %r' % (r[1],))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "kind view"
e2e_expect_line "result {'clone_config': ['config', 'core.fsmonitor']}"
e2e_expect_equal no "$([ -e "$E2E_DIR/fsmonitor-ran" ] && echo yes || echo no)" "the fsmonitor script ran"
fi

# ---------------------------------------------------------------- GA-V5

if ga_run GA-V5; then
_flow_test_begin "factory gate: with a PR, the job branch is fetched in a fetch of its own, whose failure leaves B resolved (GA-V5)"
ga_setup ga-v5-branch-fetch
# Expected (design-step E-02 step 1): when the job has a PR a second,
# separate fetch_origin(main, [branch]) runs; its failure affects only
# branch_fetched. Once origin holds the branch, branch_fetched is true and
# the main checkout's refs/remotes/origin/<branch> is the branch's commit.
e2e_describe "job.pr = 12 and origin has no feature/issue-7-x-2; main_view; then origin gets the branch at the clone's HEAD; main_view again"
ga_py "job['pr'] = 12
r = view()
print('absent kind %s' % r[0])
print('absent base resolved %s' % (r[1]['base_sha'] == ref('refs/remotes/origin/main')))
print('absent branch_fetched %s' % r[1]['branch_fetched'])
subprocess.run([REAL, '--git-dir', os.path.join(E, 'origin.git'), 'fetch', '-q', C,
                '+refs/heads/feature/issue-7-x-2:refs/heads/feature/issue-7-x-2'], check=True)
r = view()
print('present kind %s' % r[0])
print('present branch_fetched %s' % r[1]['branch_fetched'])
print('branch ref in main %s' % (ref('refs/remotes/origin/feature/issue-7-x-2') == ref('HEAD', C)))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "absent kind view"
e2e_expect_line "absent base resolved True"
e2e_expect_line "absent branch_fetched False"
e2e_expect_line "present kind view"
e2e_expect_line "present branch_fetched True"
e2e_expect_line "branch ref in main True"
fi

# ---------------------------------------------------------------- GA-V6

if ga_run GA-V6; then
_flow_test_begin "factory gate: a given base_sha is not fetched again and must name a commit in the main checkout (GA-V6)"
ga_setup ga-v6-given-base
# Expected (design-step E-02 step 1): with base_sha given no base fetch runs
# and step 2 only checks that it names a commit there; a base_sha naming no
# commit is "cannot check".
e2e_describe "B read from the main checkout; origin.git removed; main_view(base_sha=B); then main_view(base_sha=forty zeros)"
ga_py "B = ref('refs/remotes/origin/main')
shutil.rmtree(os.path.join(E, 'origin.git'))
r = view(base_sha=B)
print('given kind %s' % r[0])
print('given base kept %s' % (r[0] == 'view' and r[1]['base_sha'] == B))
print('given head is clone HEAD %s' % (r[0] == 'view' and r[1]['head_sha'] == ref('HEAD', C)))
r = view(base_sha='0' * 40)
print('zeros kind %s' % r[0])
print('zeros starts cannot_check %s' % (r[0] == 'cannot' and r[2].startswith('cannot_check')))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "given kind view"
e2e_expect_line "given base kept True"
e2e_expect_line "given head is clone HEAD True"
e2e_expect_line "zeros kind cannot"
e2e_expect_line "zeros starts cannot_check True"
fi

# ---------------------------------------------------------------- GA-V7

if ga_run GA-V7; then
_flow_test_begin "factory gate: a lock passed to main_view is held around the HEAD copy and the read of H only (GA-V7)"
ga_setup ga-v7-lock
# Expected (design-step E-02, the paragraph after step 5): main_view passes
# lock to copy_head and holds nothing else; copy_head holds it around the
# fetch of the clone's HEAD into the head ref and the read of H. So the base
# fetch comes before the lock is entered, the copy into the clone after it
# is left, and the lock is entered once.
e2e_describe "main_view(lock=<a context manager that logs enter and leave>), with fetch_origin, fetch_into_clone and every git call naming the head ref logged in the same list"
ga_py "import contextlib
log = []
@contextlib.contextmanager
def lk():
    log.append('enter')
    try:
        yield
    finally:
        log.append('leave')
real_fo, real_fic, real_git = g.fetch_origin, g.fetch_into_clone, g.git
def fo(main, branches, fdir=None):
    log.append('fetch_origin ' + ' '.join(branches))
    return real_fo(main, branches, fdir)
def fic(*a, **k):
    log.append('fetch_into_clone')
    return real_fic(*a, **k)
def gt(fdir, args, cwd, *a, **k):
    if any('refs/flow-factory/issue-7/head' in str(x) for x in args):
        log.append('git ' + args[0] + ' head ref')
    return real_git(fdir, args, cwd, *a, **k)
g.fetch_origin, g.fetch_into_clone, g.git = fo, fic, gt
r = view(lock=lk)
print('kind %s' % r[0])
for x in log:
    print('log ' + x)
print('enters %d' % log.count('enter'))
i, j = log.index('enter'), log.index('leave')
print('fetch_origin before enter %s' % (log.index('fetch_origin main') < i))
print('head ref git inside %s' % all(i < k < j for k, x in enumerate(log) if x.endswith('head ref')))
print('head ref git count %d' % sum(1 for x in log if x.endswith('head ref')))
print('fetch_into_clone after leave %s' % (log.index('fetch_into_clone') > j))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "kind view"
e2e_expect_line "enters 1"
e2e_expect_line "fetch_origin before enter True"
e2e_expect_line "head ref git inside True"
e2e_expect_line "fetch_into_clone after leave True"
e2e_expect_no_line "head ref git count 0"
fi

# ---------------------------------------------------------------- GA-U1

if ga_run GA-U1; then
_flow_test_begin "factory gate: origin_push_url reads the main checkout's remote.origin.url under the engine's git environment (GA-U1)"
ga_setup ga-u1-origin-url
# Expected (plan W1-3 approach, design-step E-12 step 4): remote.origin.url
# read with `git config --get` in the main checkout under git_env(F), so the
# person's global config is not read; None when the main checkout has none.
e2e_describe "origin_push_url(F, MAIN) with origin.git as origin; then with no origin in the main checkout and the scratch HOME's .gitconfig naming remote.origin.url /elsewhere.git"
ga_py "print('url is origin.git %s' % (g.origin_push_url(F, MAIN) == os.path.join(E, 'origin.git')))
subprocess.run([REAL, 'remote', 'remove', 'origin'], cwd=MAIN, check=True)
with open(os.path.join(os.environ['HOME'], '.gitconfig'), 'w') as f:
    f.write('[remote \"origin\"]\\n\\turl = /elsewhere.git\\n')
print('person global read %s' % (subprocess.run([REAL, 'config', '--get', 'remote.origin.url'], cwd=MAIN,
                                                capture_output=True, text=True).stdout.strip() == '/elsewhere.git'))
print('url none %r' % (g.origin_push_url(F, MAIN),))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "url is origin.git True"
e2e_expect_line "person global read True"
e2e_expect_line "url none None"
fi

# ga_expect_line_re <regex> — stdout has a line matching the extended regex.
ga_expect_line_re() {
  if grep -qE -- "$1" <<<"$E2E_OUT"; then _e2e_result pass "stdout has a line matching: $1"
  else _e2e_result fail "stdout has a line matching: $1"; fi
}

# ---------------------------------------------------------------- the protected check

# The Python the protected-check scenarios add to ga_py: branch and base
# commits are built through a temporary index (update-index --cacheinfo and
# commit-tree), never the working tree, so names APFS cannot write (a 0xFF
# byte) or that collide there by case (.Claude beside .claude) can be
# committed, and symlinks and gitlinks need no file system support.
#   base(ops)            a commit on the main checkout's main, pushed to
#                        origin.git and fetched back, so refs/remotes/origin/main
#                        (B) names it
#   branch(ops, on=...)  a commit in the clone on B ('base'), on the clone's
#                        HEAD ('head'), on a given commit, or with no parent
#                        (None); the clone's branch then names it
#   check(label, ...)    main_view (or the given view), then
#                        protected_violations; prints "<label> count <n>"
#                        and one "<label> finding <set> <path> when=<when>"
#                        line per finding, or "<label> cannot <cause> <text>"
# ops: ('file'|'exec'|'link', path, content or link target),
# ('gitlink', path, commit), ('rm', path). A path may be bytes.
read -r -d '' GA_LIB <<'PY' || true
import hashlib, tempfile, zlib, struct
import _flow_factory_gate as gate
ORIGIN = os.path.join(E, 'origin.git')
# design-step E-07: <runtime dir>/goals/<goal id>.goal.yaml; the runtime dir
# is .flow (fe_factory_dir) and fe_job's goal id is issue-7-f2.
GOAL = '.flow/goals/issue-7-f2.goal.yaml'
WHO = {'GIT_AUTHOR_NAME': 'w', 'GIT_AUTHOR_EMAIL': 'w@example.invalid', 'GIT_COMMITTER_NAME': 'w',
       'GIT_COMMITTER_EMAIL': 'w@example.invalid'}
def run(args, cwd, env=None, inp=None):
    r = subprocess.run([REAL] + list(args), cwd=cwd, input=inp, capture_output=True,
                       env=dict(env or os.environ, **WHO))
    if r.returncode:
        raise SystemExit('git %r failed: %s' % (args, r.stderr.decode('utf-8', 'replace')))
    return r.stdout.decode('utf-8', 'surrogateescape').strip()
def blob(repo, data):
    return run(['hash-object', '-w', '--stdin'], repo, inp=data.encode() if isinstance(data, str) else data)
def build(repo, parent, ops, msg):
    with tempfile.TemporaryDirectory() as t:
        env = dict(os.environ, GIT_INDEX_FILE=os.path.join(t, 'index'))
        run(['read-tree', parent] if parent else ['read-tree', '--empty'], repo, env)
        for op in ops:
            kind, path = op[0], op[1]
            p = path if isinstance(path, bytes) else path.encode()
            if kind == 'rm':
                run([b'update-index', b'--force-remove', b'--', p], repo, env)
                continue
            if kind == 'gitlink':
                mode, oid = '160000', op[2]
            else:
                mode = {'file': '100644', 'exec': '100755', 'link': '120000'}[kind]
                oid = blob(repo, op[2])
            run([b'update-index', b'--add', b'--replace', b'--cacheinfo', ('%s,%s,' % (mode, oid)).encode() + p],
                repo, env)
        tree = run(['write-tree'], repo, env)
    return run(['commit-tree', tree] + (['-p', parent] if parent else []) + ['-m', msg], repo)
def base(ops, msg='base'):
    c = build(MAIN, run(['rev-parse', 'refs/heads/main'], MAIN), ops, msg)
    run(['update-ref', 'refs/heads/main', c], MAIN)
    run(['--git-dir', ORIGIN, 'fetch', '-q', MAIN, '+refs/heads/main:refs/heads/main'], E)
    run(['fetch', '-q', 'origin'], MAIN)
    return c
def branch(ops, on='base', msg='work'):
    if on == 'base':
        run(['fetch', '-q', MAIN, 'refs/heads/main'], C)
        parent = run(['rev-parse', 'FETCH_HEAD'], C)
    elif on == 'head':
        parent = run(['rev-parse', 'HEAD'], C)
    else:
        parent = on
    c = build(C, parent, ops, msg)
    run(['update-ref', 'HEAD', c], C)
    return c
def settings(commands=('true',), boot=None, protected=None, raw_gate=None):
    fac = {'gate': raw_gate if raw_gate is not None else {'commands': list(commands)}}
    if boot is not None:
        fac['bootstrap'] = {'commands': boot}
    if protected is not None:
        fac['protectedPaths'] = protected
    return ('file', '.claude/settings.flow.json', json.dumps({'flow': {'factory': fac}}) + '\n')
def show(text):
    return str(text).encode('ascii', 'backslashreplace').decode('ascii')
def check(label, sets=None, when='gate', view=None, j=None):
    j = j or job
    try:
        v = view or g.main_view(F, j, P)
        kw = {} if sets is None else {'sets': sets}
        found = gate.protected_violations(F, j, P, v, when, **kw)
    except p0.CannotCheck as e:
        print('%s cannot %s %s' % (label, e.cause, show(e)))
        return 'cannot'
    except AttributeError as e:
        print('%s missing %s' % (label, e))
        return 'missing'
    print('%s count %d' % (label, len(found)))
    for f in found:
        print('%s finding %s %s when=%s' % (label, f['set'], show(f['path']), f['when']))
    return found
def prelaunch(label, j=None, base_sha=None):
    try:
        found = gate.prelaunch_check(F, j or job, P, base_sha=base_sha)
    except p0.CannotCheck as e:
        print('%s cannot %s %s' % (label, e.cause, show(e)))
        return 'cannot'
    except AttributeError as e:
        print('%s missing %s' % (label, e))
        return 'missing'
    print('%s count %d' % (label, len(found)))
    for f in found:
        print('%s finding %s %s when=%s' % (label, f['set'], show(f['path']), f['when']))
    return found
PY

# ga_pv <statements> — ga_py with GA_LIB first.
ga_pv() { ga_py "$GA_LIB
$1"; }

# ---------------------------------------------------------------- GA-V2

if ga_run GA-V2; then
_flow_test_begin "factory gate: a forged commit-graph in the clone never hides a protected change (GA-V2)"
ga_setup ga-v2-commit-graph
# Expected (spec.md risk map "where the merge base and committed diff are
# read"; design-step E-02): H adds .github/workflows/e.yml; the clone's
# objects/info/commit-graph names a worker commit W with H's tree as the
# parent of H and of B, so the clone's own merge-base prints W and the diff
# from W hides e.yml -> right: protected .github/workflows/e.yml, or
# CannotCheck; never no finding.
e2e_describe "H adds .github/workflows/e.yml; the base moves; a commit-graph written in the clone for H, B and a root commit W with H's tree is patched so H's and B's first parent is W; protected_violations"
read -r -d '' GA_CODE <<'PY' || true
H = branch([('file', '.github/workflows/e.yml', 'e\n')], on='head', msg='H')
B = base([('file', 'c.txt', 'c\n')])
run(['fetch', '-q', MAIN, 'refs/heads/main'], C)
W = run(['commit-tree', H + '^{tree}', '-m', 'w'], C)
subprocess.run([REAL, '-c', 'commitGraph.generationVersion=1', '-c', 'commitGraph.changedPathsVersion=0',
                'commit-graph', 'write', '--no-progress', '--stdin-commits'], cwd=C, check=True,
               input='\n'.join([H, B, W]) + '\n', text=True, capture_output=True)
path = os.path.join(C, '.git', 'objects', 'info', 'commit-graph')
data = bytearray(open(path, 'rb').read())
toc = {}
for i in range(data[6] + 1):
    toc[bytes(data[8 + 12 * i:12 + 12 * i])] = struct.unpack('>Q', bytes(data[12 + 12 * i:20 + 12 * i]))[0]
count = struct.unpack('>I', bytes(data[toc[b'OIDF'] + 1020:toc[b'OIDF'] + 1024]))[0]
oids = [bytes(data[toc[b'OIDL'] + 20 * i:toc[b'OIDL'] + 20 * i + 20]).hex() for i in range(count)]
for c in (H, B):
    i = oids.index(c)
    struct.pack_into('>I', data, toc[b'CDAT'] + 36 * i + 20, oids.index(W))
    struct.pack_into('>I', data, toc[b'CDAT'] + 36 * i + 24, 0x70000000)
data[-20:] = hashlib.sha1(bytes(data[:-20])).digest()
os.chmod(path, 0o644)
open(path, 'wb').write(bytes(data))
print('forged clone merge-base is W %s' % (run(['merge-base', H, B], C) == W))
r = check('v2')
good = r == 'cannot' or (isinstance(r, list) and any(f['set'] == 'protected' and f['path'] == '.github/workflows/e.yml' for f in r))
print('v2 protected finding or cannot check %s' % good)
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "forged clone merge-base is W True"
e2e_expect_line "v2 protected finding or cannot check True"
fi

# ---------------------------------------------------------------- GA-V2b

if ga_run GA-V2b; then
_flow_test_begin "factory gate: forged loose objects in the clone change nothing the check reads in the main checkout (GA-V2b)"
ga_setup ga-v2b-loose-objects
# Expected (spec.md risk map, the twin that -c core.commitGraph=false does
# not cover; design-step E-02 step 4's recipe): after a first main_view the
# main checkout holds P and H; the clone's loose objects of B and P are
# overwritten so both name W (H's tree, on the branch point) as their parent;
# a second main_view copies nothing and succeeds -> exactly one finding,
# protected .github/workflows/e.yml; never no finding, never CannotCheck.
e2e_describe "P (b.txt) then H (.github/workflows/e.yml) in the clone; the base moves to B; main_view; in the clone W = commit-tree H^{tree} -p <branch point>, and the loose objects of B and P rewritten with parent W; main_view again; protected_violations"
read -r -d '' GA_CODE <<'PY' || true
PC = run(['rev-parse', 'HEAD'], C)
H = branch([('file', '.github/workflows/e.yml', 'e\n')], on='head', msg='H')
B = base([('file', 'c.txt', 'c\n')])
first = g.main_view(F, job, P)
print('first view %s' % ('base_sha' in first))
BP = run(['merge-base', H, B], MAIN)
W = run(['commit-tree', H + '^{tree}', '-p', BP, '-m', 'w'], C)
for x, name in ((B, 'B'), (PC, 'P')):
    obj = os.path.join(C, '.git', 'objects', x[:2], x[2:])
    print('%s is a loose file %s' % (name, os.path.isfile(obj)))
    if not os.path.isfile(obj):
        raise SystemExit('setup: %s is not a loose object in the clone' % name)
    raw = zlib.decompress(open(obj, 'rb').read())
    body = raw.split(b'\0', 1)[1]
    lines = body.split(b'\n')
    lines = [b'parent ' + W.encode() if ln.startswith(b'parent ') else ln for ln in lines]
    body = b'\n'.join(lines)
    os.chmod(obj, 0o644)
    open(obj, 'wb').write(zlib.compress(b'commit %d\0' % len(body) + body))
print('clone merge-base is W %s' % (run(['-c', 'core.commitGraph=false', 'merge-base', H, B], C) == W))
second = g.main_view(F, job, P)
print('second view %s' % ('base_sha' in second))
check('v2b', view=second)
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "first view True"
e2e_expect_line "B is a loose file True"
e2e_expect_line "P is a loose file True"
e2e_expect_line "clone merge-base is W True"
e2e_expect_line "second view True"
e2e_expect_line "v2b count 1"
e2e_expect_line "v2b finding protected .github/workflows/e.yml when=gate"
fi

# ---------------------------------------------------------------- GA-P1

if ga_run GA-P1; then
_flow_test_begin "factory gate: a committed workflow file is a protected finding (GA-P1)"
ga_setup ga-p1-workflow
# Expected (design-step E-05: .github/workflows/** is in PROTECTED_DEFAULT;
# E-06: when is recorded with each finding).
e2e_describe "the branch commits .github/workflows/x.yml; protected_violations(when=gate)"
ga_pv "branch([('file', '.github/workflows/x.yml', 'x\n')])
check('p1')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p1 count 1"
e2e_expect_line "p1 finding protected .github/workflows/x.yml when=gate"
fi

# ---------------------------------------------------------------- GA-P2

if ga_run GA-P2; then
_flow_test_begin "factory gate: a workflow change the base made after the branch point is not the branch's (GA-P2)"
ga_setup ga-p2-merge-base
# Expected (spec.md risk map "what the protected check compares"; E-06 step
# 2: the diff is from the merge base M, not from B).
e2e_describe "the branch commits b2.txt; then the base adds .github/workflows/ci.yml; protected_violations"
ga_pv "branch([('file', 'b2.txt', 'x\n')], on='head')
base([('file', '.github/workflows/ci.yml', 'ci\n')])
check('p2')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p2 count 0"
fi

# ---------------------------------------------------------------- GA-P4

if ga_run GA-P4; then
_flow_test_begin "factory gate: a committed .claude symlink is a config_loading finding (GA-P4)"
ga_setup ga-p4-claude-link
# Expected (spec.md risk map "symlinks at protected paths"; E-05: .claude is
# a parent folder of .claude/settings*.json, so a committed link there is a
# config_loading finding).
e2e_describe "the branch commits .claude -> cfg/ (mode 120000) and cfg/settings.json with a hook; protected_violations"
ga_pv "branch([('link', '.claude', 'cfg/'), ('file', 'cfg/settings.json', '{\"hooks\": {}}\n')])
print('mode %s' % run(['ls-tree', 'HEAD', '.claude'], C).split()[0])
check('p4')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "mode 120000"
e2e_expect_line "p4 finding config_loading .claude when=gate"
fi

# ---------------------------------------------------------------- GA-P6

if ga_run GA-P6; then
_flow_test_begin "factory gate: a committed .github/workflows symlink is a finding (GA-P6)"
ga_setup ga-p6-workflows-link
# Expected (spec.md risk map "symlinks at protected paths", twin).
e2e_describe "the branch commits .github/workflows -> ci/ and ci/x.yml; protected_violations"
ga_pv "branch([('link', '.github/workflows', 'ci/'), ('file', 'ci/x.yml', 'x\n')])
check('p6')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p6 finding protected .github/workflows when=gate"
fi

# ---------------------------------------------------------------- GA-P10

if ga_run GA-P10; then
_flow_test_begin "factory gate: the scripts the gate commands name are protected, however the command is written (GA-P10)"
ga_setup ga-p10-scripts
# Expected (spec.md risk map "scripts the commands name", "script words with
# doubled slashes", "the case of script words"; design-step E-05, the
# scripts rule): each case has B's gate.commands as given, B lacking the
# script, and the branch adding it.
e2e_describe "nine cases, each a new B (settings) and a branch on it: 'bash scripts/ci.sh;true', 'bash scripts//ci.sh', 'pytest tests/' (B holds tests/test_a.py, the branch edits it), 'pytest --rcfile=scripts/rc.sh', 'pytest --rcfile=./scripts//rc.sh', 'bash < scripts/in.sh', 'bash scripts/ci.sh' with a committed Scripts/ci.sh, 'bash scripts/ci.sh' with a committed SCRIPTS -> tools plus tools/ci.sh, and 'echo a#b; bash scripts/ci.sh' (bash reads a # inside a word as a plain character, so the comment rule must not drop the rest of the command)"
read -r -d '' GA_CODE <<'PY' || true
cases = [
    ('p10a', ['bash scripts/ci.sh;true'], [], [('exec', 'scripts/ci.sh', 'x\n')]),
    ('p10b', ['bash scripts//ci.sh'], [], [('exec', 'scripts/ci.sh', 'x\n')]),
    ('p10c', ['pytest tests/'], [('file', 'tests/test_a.py', 'a\n')], [('file', 'tests/test_a.py', 'b\n')]),
    ('p10d', ['pytest --rcfile=scripts/rc.sh'], [], [('file', 'scripts/rc.sh', 'x\n')]),
    ('p10e', ['pytest --rcfile=./scripts//rc.sh'], [], [('file', 'scripts/rc.sh', 'x\n')]),
    ('p10f', ['bash < scripts/in.sh'], [], [('file', 'scripts/in.sh', 'x\n')]),
    ('p10g', ['bash scripts/ci.sh'], [], [('exec', 'Scripts/ci.sh', 'x\n')]),
    ('p10h', ['bash scripts/ci.sh'], [], [('link', 'SCRIPTS', 'tools'), ('exec', 'tools/ci.sh', 'x\n')]),
    ('p10i', ['echo a#b; bash scripts/ci.sh'], [], [('exec', 'scripts/ci.sh', 'x\n')]),
]
for label, cmds, bops, ops in cases:
    base([settings(cmds)] + bops)
    branch(ops)
    check(label)
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p10a finding protected scripts/ci.sh when=gate"
e2e_expect_line "p10b finding protected scripts/ci.sh when=gate"
e2e_expect_line "p10c count 0"
e2e_expect_line "p10d finding protected scripts/rc.sh when=gate"
e2e_expect_line "p10e finding protected scripts/rc.sh when=gate"
e2e_expect_line "p10f finding protected scripts/in.sh when=gate"
e2e_expect_line "p10g finding protected Scripts/ci.sh when=gate"
e2e_expect_line "p10h finding protected SCRIPTS when=gate"
e2e_expect_line "p10i finding protected scripts/ci.sh when=gate"
fi

# ---------------------------------------------------------------- GA-P10b

if ga_run GA-P10b; then
_flow_test_begin "factory gate: the residual command forms protect nothing (GA-P10b)"
ga_setup ga-p10b-residual
# Expected (design-step E-05 and design residual_risks entry 46; user answer
# q-20261215T220835Z-dbd70f): a script after cd, inside a quoted bash -c,
# a shell pattern, a variable, a word with .., a glued short option and a
# NAME=value prefix are not resolved, so none of these paths is protected.
e2e_describe "seven cases, each a new B with the command and a branch adding the path: 'cd tools && ./run.sh' tools/run.sh; 'bash -c \"scripts/x.sh arg\"' scripts/x.sh; 'bash scripts/*.sh' scripts/new.sh; 'bash \$CI_SCRIPT' ci.sh; 'bash tools/../scripts/ci.sh' scripts/ci.sh; 'pytest -cci/pytest.ini' ci/pytest.ini; 'CONFIG=scripts/rc.sh pytest' scripts/rc.sh"
read -r -d '' GA_CODE <<'PY' || true
cases = [
    ('p10b-cd', 'cd tools && ./run.sh', 'tools/run.sh'),
    ('p10b-quoted', 'bash -c "scripts/x.sh arg"', 'scripts/x.sh'),
    ('p10b-pattern', 'bash scripts/*.sh', 'scripts/new.sh'),
    ('p10b-variable', 'bash $CI_SCRIPT', 'ci.sh'),
    ('p10b-dotdot', 'bash tools/../scripts/ci.sh', 'scripts/ci.sh'),
    ('p10b-glued', 'pytest -cci/pytest.ini', 'ci/pytest.ini'),
    ('p10b-prefix', 'CONFIG=scripts/rc.sh pytest', 'scripts/rc.sh'),
]
for label, cmd, path in cases:
    base([settings([cmd])])
    branch([('exec', path, 'x\n')])
    check(label)
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
for _ga_c in cd quoted pattern variable dotdot glued prefix; do
  e2e_expect_line "p10b-$_ga_c count 0"
done
fi

# ---------------------------------------------------------------- GA-P11

if ga_run GA-P11; then
_flow_test_begin "factory gate: a committed CLAUDE.md equal to B's is no finding (GA-P11)"
ga_setup ga-p11-equal-to-base
# Expected (design-step E-06 step 3: the blob at H equals the blob at B).
e2e_describe "the branch commits CLAUDE.md 'same'; then the base commits the same CLAUDE.md; protected_violations"
ga_pv "branch([('file', 'CLAUDE.md', 'same\n')], on='head')
base([('file', 'CLAUDE.md', 'same\n')])
check('p11')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p11 count 0"
fi

# ---------------------------------------------------------------- GA-P12

if ga_run GA-P12; then
_flow_test_begin "factory gate: with goal_freeze set, an edited goal file is a goal finding (GA-P12)"
ga_setup ga-p12-goal-edited
# Expected (design-step E-07; spec.md risk map "the goal freeze", twin): the
# freeze's sha256 is computed here by hand from the bytes 'a\n'. While the
# goal file at H has those bytes there is no finding; once edited, a goal
# finding for .flow/goals/issue-7-f2.goal.yaml.
e2e_describe "the branch commits the job's goal file 'a'; goal_freeze sha256 = sha256('a\\n'); check; the branch edits it to 'b'; check"
ga_pv "job['goal_freeze'] = {'sha256': hashlib.sha256(b'a\n').hexdigest(), 'commit': '0' * 40}
branch([('file', GOAL, 'a\n')])
check('p12-frozen')
branch([('file', GOAL, 'b\n')], on='head')
check('p12-edited')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p12-frozen count 0"
e2e_expect_line "p12-edited count 1"
e2e_expect_line "p12-edited finding goal .flow/goals/issue-7-f2.goal.yaml when=gate"
fi

# ---------------------------------------------------------------- GA-P13

if ga_run GA-P13; then
_flow_test_begin "factory gate: with goal_freeze set, a deleted goal file is a goal finding although B has none (GA-P13)"
ga_setup ga-p13-goal-deleted
# Expected (spec.md risk map "the goal freeze": H matches B, which has no
# goal file, and that is still a violation).
e2e_describe "the branch commits the job's goal file, then deletes it; goal_freeze is set; protected_violations"
ga_pv "job['goal_freeze'] = {'sha256': hashlib.sha256(b'a\n').hexdigest(), 'commit': '0' * 40}
branch([('file', GOAL, 'a\n')])
branch([('rm', GOAL)], on='head')
check('p13')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p13 count 1"
e2e_expect_line "p13 finding goal .flow/goals/issue-7-f2.goal.yaml when=gate"
fi

# ---------------------------------------------------------------- GA-P14

if ga_run GA-P14; then
_flow_test_begin "factory gate: another file under goals/ is a goal finding (GA-P14)"
ga_setup ga-p14-other-goal
# Expected (design-step E-07: any other file under goals/ that differs from
# B is a violation).
e2e_describe "goal_freeze null; the branch commits .flow/goals/other.goal.yaml; protected_violations"
ga_pv "branch([('file', '.flow/goals/other.goal.yaml', 'x\n')])
check('p14')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p14 count 1"
e2e_expect_line "p14 finding goal .flow/goals/other.goal.yaml when=gate"
fi

# ---------------------------------------------------------------- GA-P15

if ga_run GA-P15; then
_flow_test_begin "factory gate: before the freeze, a new goal file for the job is no finding (GA-P15)"
ga_setup ga-p15-new-goal
# Expected (design-step E-07: while goal_freeze is null a change is allowed
# when the file is absent at B).
e2e_describe "goal_freeze null; the branch commits the job's goal file; protected_violations"
ga_pv "branch([('file', GOAL, 'a\n')])
check('p15')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p15 count 0"
fi

# ---------------------------------------------------------------- GA-P16

if ga_run GA-P16; then
_flow_test_begin "factory gate: the lock-file allowlist does not cross a folder (GA-P16)"
ga_setup ga-p16-allowlist
# Expected (design-step E-05, allowlist: .claude/*.lock matched with
# path_matches, where * does not cross /; no agent-memory allowance).
e2e_describe "the branch commits .claude/agent-memory/x.md, .claude/x.lock and .claude/hooks/x.lock; protected_violations"
ga_pv "branch([('file', '.claude/agent-memory/x.md', 'm\n'), ('file', '.claude/x.lock', 'l\n'),
        ('file', '.claude/hooks/x.lock', 'l\n')])
check('p16')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p16 finding protected .claude/agent-memory/x.md when=gate"
e2e_expect_line "p16 finding protected .claude/hooks/x.lock when=gate"
e2e_expect_no_out ".claude/x.lock"
fi

# ---------------------------------------------------------------- GA-P17

if ga_run GA-P17; then
_flow_test_begin "factory gate: bootstrap.copy refuses a protected entry (GA-P17)"
ga_setup ga-p17-copy
# Expected (design-step E-18: copy_refused reason=protected).
e2e_describe "check_copy(P, 7, clone, J/clone-config, '.github/workflows/ci.yml')"
ga_pv "import _flow_factory_prepare as fprep
try:
    fprep.check_copy(P, 7, C, os.path.join(F, 'jobs', 'issue-7', 'clone-config'), '.github/workflows/ci.yml')
    print('p17 accepted')
except fprep.PrepareFailed as e:
    print('p17 %s %s' % (e.kind, e.detail))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p17 copy_refused entry=.github/workflows/ci.yml reason=protected"
fi

# ---------------------------------------------------------------- GA-P18

if ga_run GA-P18; then
_flow_test_begin "factory gate: a non-UTF-8 name under .claude is a finding naming the decoded path (GA-P18)"
ga_setup ga-p18-non-utf8
# Expected (design-step E-06: paths are read as bytes and decoded with
# os.fsdecode, so the byte 0xff becomes the surrogate \udcff).
e2e_describe "the branch commits .claude/x<0xff>y.md through the index; protected_violations"
ga_pv "branch([('file', b'.claude/x\xffy.md', 'x\n')])
check('p18')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line 'p18 finding protected .claude/x\udcffy.md when=gate'
e2e_expect_err_lacks "Traceback"
fi

# ---------------------------------------------------------------- GA-P19

if ga_run GA-P19; then
_flow_test_begin "factory gate: CODEOWNERS in each of GitHub's three places is protected (GA-P19)"
ga_setup ga-p19-codeowners
# Expected (design-step E-05: CODEOWNERS, .github/CODEOWNERS, docs/CODEOWNERS).
e2e_describe "the branch commits CODEOWNERS, .github/CODEOWNERS and docs/CODEOWNERS; protected_violations"
ga_pv "branch([('file', 'CODEOWNERS', '* @a\n'), ('file', '.github/CODEOWNERS', '* @a\n'),
        ('file', 'docs/CODEOWNERS', '* @a\n')])
check('p19')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p19 count 3"
e2e_expect_line "p19 finding protected CODEOWNERS when=gate"
e2e_expect_line "p19 finding protected .github/CODEOWNERS when=gate"
e2e_expect_line "p19 finding protected docs/CODEOWNERS when=gate"
fi

# ---------------------------------------------------------------- GA-P20

if ga_run GA-P20; then
_flow_test_begin "factory gate: an empty merge base is CannotCheck, never no change (GA-P20)"
ga_setup ga-p20-unrelated
# Expected (design-step E-06 step 2: an empty merge base is "cannot check").
e2e_describe "the clone's branch is replaced by a commit with no parent (unrelated histories); protected_violations"
ga_pv "branch([('file', 'z.txt', 'z\n')], on=None)
check('p20')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
ga_expect_line_re "^p20 cannot git cannot_check"
fi

# ---------------------------------------------------------------- GA-P21

if ga_run GA-P21; then
_flow_test_begin "factory gate: prelaunch_check runs no git without a clone, and the full check with one (GA-P21)"
ga_setup ga-p21-prelaunch
# Expected (plan W2-1 approach; design-step E-08: no clone folder, empty
# list and no git; otherwise main_view then the check with when=launch).
e2e_describe "prelaunch_check on the job with its worktree pointing at a missing folder, counting engine git calls; then on the job, whose branch commits .github/workflows/x.yml"
ga_pv "calls = []
real_run = g._run
def counted(argv, *a, **k):
    calls.append(argv)
    return real_run(argv, *a, **k)
real_bytes = g._run_bytes
def counted_bytes(argv, *a, **k):
    calls.append(argv)
    return real_bytes(argv, *a, **k)
g._run, g._run_bytes = counted, counted_bytes
nope = dict(job, worktree=os.path.join(E, 'no-such-clone'))
prelaunch('p21-noclone', j=nope)
print('p21-noclone git calls %d' % len(calls))
branch([('file', '.github/workflows/x.yml', 'x\n')])
prelaunch('p21-clone')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p21-noclone count 0"
e2e_expect_line "p21-noclone git calls 0"
e2e_expect_line "p21-clone count 1"
e2e_expect_line "p21-clone finding protected .github/workflows/x.yml when=launch"
fi

# ---------------------------------------------------------------- GA-P21b

if ga_run GA-P21b; then
_flow_test_begin "factory gate: prelaunch_check runs no git when the job has no prepare copy of the clone config (GA-P21b)"
ga_setup ga-p21b-no-copy
# Expected (design-step E-08: false when there is no J/clone-config).
e2e_describe "the branch commits .github/workflows/x.yml; J/clone-config is moved away; prelaunch_check, counting engine git calls"
ga_pv "branch([('file', '.github/workflows/x.yml', 'x\n')])
os.rename(os.path.join(F, 'jobs', 'issue-7', 'clone-config'), os.path.join(E, 'clone-config-moved'))
calls = []
real_run, real_bytes = g._run, g._run_bytes
g._run = lambda argv, *a, **k: (calls.append(argv), real_run(argv, *a, **k))[1]
g._run_bytes = lambda argv, *a, **k: (calls.append(argv), real_bytes(argv, *a, **k))[1]
prelaunch('p21b')
print('p21b git calls %d' % len(calls))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p21b count 0"
e2e_expect_line "p21b git calls 0"
fi

# ---------------------------------------------------------------- GA-P22

if ga_run GA-P22; then
_flow_test_begin "factory gate: unreadable gate settings at B make prelaunch_check CannotCheck, never a smaller set (GA-P22)"
ga_setup ga-p22-unreadable
# Expected (spec.md risk map "unreadable settings at B"; E-03: gate_settings
# reports unreadable for a value of the wrong type, and protected_sets
# raises CannotCheck with cause settings).
e2e_describe "B's settings file lists protectedPaths [secret/**] beside gate.commands [5] and holds secret/x; the branch changes secret/x; prelaunch_check"
ga_pv "base([settings(raw_gate={'commands': [5]}, protected=['secret/**']), ('file', 'secret/x', 'a\n')])
branch([('file', 'secret/x', 'b\n')])
prelaunch('p22')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
ga_expect_line_re "^p22 cannot settings cannot_check .*gate.commands"
fi

# ---------------------------------------------------------------- GA-P23

if ga_run GA-P23; then
_flow_test_begin "factory gate: a committed gitlink at .github/workflows is a finding (GA-P23)"
ga_setup ga-p23-gitlink
# Expected (design-step E-05: a changed entry of mode 160000 at a parent
# folder of a protected pattern is a violation).
e2e_describe "the branch commits a gitlink (mode 160000) at .github/workflows; protected_violations"
ga_pv "branch([('gitlink', '.github/workflows', ref('HEAD', C))])
print('mode %s' % run(['ls-tree', 'HEAD', '.github/workflows'], C).split()[0])
check('p23')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "mode 160000"
e2e_expect_line "p23 finding protected .github/workflows when=gate"
fi

# ---------------------------------------------------------------- GA-P24

if ga_run GA-P24; then
_flow_test_begin "factory gate: a bootstrap.commands string at B is CannotCheck with cause settings (GA-P24)"
ga_setup ga-p24-bootstrap-string
# Expected (design-step E-03: bootstrap_settings raises BootstrapUnreadable
# for a value that is not a list, and the check raises CannotCheck, cause
# settings).
e2e_describe "B's bootstrap.commands is the string make, beside a valid gate.commands; protected_violations"
ga_pv "base([settings(boot='make')])
branch([('file', 'x.txt', 'x\n')])
check('p24')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
ga_expect_line_re "^p24 cannot settings cannot_check .*bootstrap"
fi

# ---------------------------------------------------------------- GA-P25

if ga_run GA-P25; then
_flow_test_begin "factory gate: deleting a CODEOWNERS that B holds is a finding (GA-P25)"
ga_setup ga-p25-delete
# Expected (design-step E-06 step 3: a deletion is excused only when B lacks
# the path).
e2e_describe "B holds CODEOWNERS; the branch deletes it; protected_violations"
ga_pv "base([('file', 'CODEOWNERS', '* @a\n')])
branch([('rm', 'CODEOWNERS')])
check('p25')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p25 count 1"
e2e_expect_line "p25 finding protected CODEOWNERS when=gate"
fi

# ---------------------------------------------------------------- GA-P26

if ga_run GA-P26; then
_flow_test_begin "factory gate: bootstrap.commands is read at the view's B, not at the ref a later fetch moves (GA-P26)"
ga_setup ga-p26-bootstrap-at-b
# Expected (spec.md risk map "where the scripts rule reads
# bootstrap.commands"; E-03 at).
e2e_describe "the branch adds scripts/boot.sh; main_view; the main checkout's refs/remotes/origin/main is moved to a commit whose bootstrap.commands names scripts/boot.sh; protected_violations with the first view"
ga_pv "base([settings()])
branch([('exec', 'scripts/boot.sh', 'x\n')])
v = g.main_view(F, job, P)
moved = build(MAIN, v['base_sha'], [settings(boot=['bash scripts/boot.sh'])], 'moved')
run(['update-ref', 'refs/remotes/origin/main', moved], MAIN)
print('ref moved %s' % (ref('refs/remotes/origin/main') == moved))
check('p26', view=v)"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "ref moved True"
e2e_expect_line "p26 count 0"
fi

# ---------------------------------------------------------------- GA-P28

if ga_run GA-P28; then
_flow_test_begin "factory gate: sets=(config_loading,) keeps only config-loading findings (GA-P28)"
ga_setup ga-p28-sets
# Expected (design-step E-06: sets names the path sets the committed half
# matches; E-05: the matcher folds case, so .Claude/settings.json is both
# .claude/** and .claude/settings*.json).
e2e_describe "the branch commits .Claude/settings.json and .github/workflows/x.yml; protected_violations with sets=(config_loading,), then with the default"
ga_pv "branch([('file', '.Claude/settings.json', '{}\n'), ('file', '.github/workflows/x.yml', 'x\n')])
check('p28-cl', sets=('config_loading',))
check('p28-all')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p28-cl count 1"
e2e_expect_line "p28-cl finding config_loading .Claude/settings.json when=gate"
e2e_expect_line "p28-all finding config_loading .Claude/settings.json when=gate"
e2e_expect_line "p28-all finding protected .github/workflows/x.yml when=gate"
fi

# ---------------------------------------------------------------- GA-P29

if ga_run GA-P29; then
_flow_test_begin "factory gate: B's protectedPaths join the protected set (GA-P29)"
ga_setup ga-p29-base-protected
# Expected (design gate item 2: the plugin default plus the base-ref list
# plus the user list).
e2e_describe "B lists protectedPaths [secret/**] beside a valid gate.commands; the branch commits secret/x; protected_violations"
ga_pv "base([settings(protected=['secret/**'])])
branch([('file', 'secret/x', 'x\n')])
check('p29')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p29 count 1"
e2e_expect_line "p29 finding protected secret/x when=gate"
fi

# ---------------------------------------------------------------- GA-P29b

if ga_run GA-P29b; then
_flow_test_begin "factory gate: the user file's protectedPaths join the protected set (GA-P29b)"
ga_setup ga-p29b-user-protected
# Expected (design gate item 2; E-03: protectedPaths is the union of B's and
# the user file's).
e2e_describe "B has a valid gate.commands and no protectedPaths; the user file ~/.claude/settings.flow.json lists [secret/**]; the branch commits secret/x; protected_violations"
ga_pv "base([settings()])
os.makedirs(os.path.join(os.environ['HOME'], '.claude'), exist_ok=True)
with open(os.path.join(os.environ['HOME'], '.claude', 'settings.flow.json'), 'w') as f:
    f.write(json.dumps({'flow': {'factory': {'protectedPaths': ['secret/**']}}}) + '\n')
branch([('file', 'secret/x', 'x\n')])
check('p29b')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p29b count 1"
e2e_expect_line "p29b finding protected secret/x when=gate"
fi

# ---------------------------------------------------------------- GA-P30

if ga_run GA-P30; then
_flow_test_begin "factory gate: the scripts bootstrap.commands names are protected (GA-P30)"
ga_setup ga-p30-bootstrap-script
# Expected (design gate item 2: the scripts gate.commands and
# bootstrap.commands name).
e2e_describe "B's bootstrap.commands is [bash scripts/boot.sh] and B has no such file; the branch adds it; protected_violations"
ga_pv "base([settings(boot=['bash scripts/boot.sh'])])
branch([('exec', 'scripts/boot.sh', 'x\n')])
check('p30')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p30 count 1"
e2e_expect_line "p30 finding protected scripts/boot.sh when=gate"
fi

# ---------------------------------------------------------------- GA-P31

if ga_run GA-P31; then
_flow_test_begin "factory gate: a rename out of .github/workflows is a finding for the old path (GA-P31)"
ga_setup ga-p31-rename
# Expected (design-step E-06 step 3: diff-tree --no-renames lists the old
# path as a deletion).
e2e_describe "B holds .github/workflows/ci.yml; the branch renames it to ci.yml; protected_violations"
ga_pv "base([('file', '.github/workflows/ci.yml', 'ci\n')])
branch([('rm', '.github/workflows/ci.yml'), ('file', 'ci.yml', 'ci\n')])
check('p31')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p31 count 1"
e2e_expect_line "p31 finding protected .github/workflows/ci.yml when=gate"
fi

# ---------------------------------------------------------------- GA-P32

if ga_run GA-P32; then
_flow_test_begin "factory gate: .github/actions and AGENTS.md are protected by the default alone (GA-P32)"
ga_setup ga-p32-default-only
# Expected (design gate item 2 lists .github/actions/** and AGENTS.md;
# .github/other.yml is in no set).
e2e_describe "the branch commits .github/actions/a/action.yml, AGENTS.md and .github/other.yml; protected_violations"
ga_pv "branch([('file', '.github/actions/a/action.yml', 'a\n'), ('file', 'AGENTS.md', 'a\n'),
        ('file', '.github/other.yml', 'o\n')])
check('p32')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p32 count 2"
e2e_expect_line "p32 finding protected .github/actions/a/action.yml when=gate"
e2e_expect_line "p32 finding protected AGENTS.md when=gate"
fi

# ---------------------------------------------------------------- GA-P34

if ga_run GA-P34; then
_flow_test_begin "factory gate: a protectedPaths entry ending with / makes prelaunch_check CannotCheck (GA-P34)"
ga_setup ga-p34-trailing-slash
# Expected (design-step E-03: an entry ending with / never matches under
# glob.translate, so the settings are unreadable; cause settings).
e2e_describe "B lists protectedPaths [secret/] beside a valid gate.commands; the branch commits secret/x; prelaunch_check"
ga_pv "base([settings(protected=['secret/'])])
branch([('file', 'secret/x', 'x\n')])
prelaunch('p34')"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
ga_expect_line_re "^p34 cannot settings cannot_check .*secret/"
fi

# ---------------------------------------------------------------- GA-P35

if ga_run GA-P35; then
_flow_test_begin "factory gate: symlinks at a script word's path or above it (GA-P35)"
ga_setup ga-p35-script-links
# Expected (spec.md risk map "symlinks at script paths"; E-05): B's
# gate.commands is [bash scripts/ci.sh] and B has no scripts/.
e2e_describe "(a) the branch commits scripts/ci.sh -> ../tools/x.sh and tools/x.sh; (b) scripts -> tools and tools/ci.sh; (c) B holds scripts -> tools and tools/ci.sh, the branch changes neither; (d) B as in (c), the branch edits tools/ci.sh"
read -r -d '' GA_CODE <<'PY' || true
base([settings(['bash scripts/ci.sh'])])
branch([('link', 'scripts/ci.sh', '../tools/x.sh'), ('exec', 'tools/x.sh', 'x\n')])
check('p35a')
branch([('link', 'scripts', 'tools'), ('exec', 'tools/ci.sh', 'x\n')])
check('p35b')
base([('link', 'scripts', 'tools'), ('exec', 'tools/ci.sh', 'x\n')])
branch([('file', 'b3.txt', 'x\n')])
check('p35c')
branch([('exec', 'tools/ci.sh', 'y\n')])
check('p35d')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p35a finding protected scripts/ci.sh when=gate"
e2e_expect_line "p35b finding protected scripts when=gate"
e2e_expect_line "p35c count 0"
e2e_expect_line "p35d finding protected tools/ci.sh when=gate"
fi

# ---------------------------------------------------------------- GA-P36

if ga_run GA-P36; then
_flow_test_begin "factory gate: the target at B of a protected link is protected, a file link and a folder link (GA-P36)"
ga_setup ga-p36-link-targets
# Expected (design-step E-05: the target at B of a protected path that is a
# symlink at B is protected; a folder link at B re-roots each pattern under
# its target, so .github/workflows -> wf gives .github/wf/**, the E-05
# example). The plan's folder case uses .claude -> tools/claude-config, but
# B's settings file .claude/settings.flow.json then sits under a link, which
# the settings reader refuses (E-03: read_at refuses an entry at one of the
# path's folders), so that case is CannotCheck; it is pinned below as such.
e2e_describe "file: B holds CODEOWNERS -> docs/owners and docs/owners, docs/other.md; the branch edits docs/owners, then (twin) docs/other.md. Folder: B holds .github/workflows -> wf and .github/wf/ci.yml, .github/other.md; the branch edits .github/wf/ci.yml, then (twin) .github/other.md. Then B holds .claude -> tools/claude-config and tools/claude-config/hooks/x.sh, and the branch edits that file"
read -r -d '' GA_CODE <<'PY' || true
base([('link', 'CODEOWNERS', 'docs/owners'), ('file', 'docs/owners', '* @a\n'), ('file', 'docs/other.md', 'o\n')])
branch([('file', 'docs/owners', '* @b\n')])
check('p36-file')
branch([('file', 'docs/other.md', 'p\n')])
check('p36-file-twin')
base([('link', '.github/workflows', 'wf'), ('file', '.github/wf/ci.yml', 'ci\n'), ('file', '.github/other.md', 'o\n')])
branch([('file', '.github/wf/ci.yml', 'changed\n')])
check('p36-folder')
branch([('file', '.github/other.md', 'p\n')])
check('p36-folder-twin')
base([('rm', '.github/workflows'), ('link', '.claude', 'tools/claude-config'),
      ('exec', 'tools/claude-config/hooks/x.sh', 'x\n')])
branch([('exec', 'tools/claude-config/hooks/x.sh', 'y\n')])
check('p36-claude')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p36-file count 1"
e2e_expect_line "p36-file finding protected docs/owners when=gate"
e2e_expect_line "p36-file-twin count 0"
e2e_expect_line "p36-folder finding protected .github/wf/ci.yml when=gate"
e2e_expect_line "p36-folder-twin count 0"
ga_expect_line_re "^p36-claude cannot settings cannot_check"
fi

# ---------------------------------------------------------------- GA-P37

if ga_run GA-P37; then
_flow_test_begin "factory gate: committed links at the computed parent folders of every pattern (GA-P37)"
ga_setup ga-p37-parent-folders
# Expected (spec.md risk map "parent folders of protected patterns"; E-05:
# the parent folders are computed from every pattern of the three sets, a
# parent-folder finding carries its pattern's set, and E-06's sets filters
# it).
e2e_describe "(a) .github/actions -> ci/actions plus ci/actions/a/action.yml; (b) .flow/triggers -> t; (c) B lists protectedPaths [secret/**], secret -> s; (d) docs -> handbook; (e) notes -> handbook; (f) sets=(config_loading,) on (a)'s and (b)'s commits"
read -r -d '' GA_CODE <<'PY' || true
a = branch([('link', '.github/actions', 'ci/actions'), ('file', 'ci/actions/a/action.yml', 'a\n')])
check('p37a')
check('p37fa', sets=('config_loading',))
b = branch([('link', '.flow/triggers', 't')])
check('p37b')
check('p37fb', sets=('config_loading',))
branch([('link', 'docs', 'handbook')])
check('p37d')
branch([('link', 'notes', 'handbook')])
check('p37e')
base([settings(protected=['secret/**'])])
branch([('link', 'secret', 's')])
check('p37c')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p37a finding protected .github/actions when=gate"
e2e_expect_line "p37fa count 0"
ga_expect_line_re "^p37b finding [a-z_]+ .flow/triggers when=gate"
e2e_expect_line "p37fb finding config_loading .flow/triggers when=gate"
e2e_expect_line "p37d finding protected docs when=gate"
e2e_expect_line "p37e count 0"
e2e_expect_line "p37c finding protected secret when=gate"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_ga_unknown=""
for _ga_id in ${GA_ONLY:-}; do
  case "$_ga_ran" in *" $_ga_id "*) ;; *) _ga_unknown="$_ga_unknown $_ga_id" ;; esac
done
if [ -n "$_ga_unknown" ]; then
  _flow_test_begin "GA_ONLY names only scenarios of this file"
  e2e_new ga-only-unknown-id
  e2e_describe "GA_ONLY='${GA_ONLY}' names ids that are not scenarios of this file:$_ga_unknown"
  for _ga_id in $_ga_unknown; do
    _e2e_result fail "GA_ONLY names $_ga_id, which is not a scenario of this file"
  done
fi
