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
