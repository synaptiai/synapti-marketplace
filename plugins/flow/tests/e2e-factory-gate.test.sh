# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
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
#   GA-P38, GA-P39 a pattern or a script word is re-rooted through one link
#         only, so a chain of links, a link above the first target, or a
#         changed link in the middle of a chain is missed; a .. target is
#         never resolved; a growing link loop never ends, or ends silently
#         with a smaller set
#   GA-P40 a committed symlink or submodule that reaches outside the
#         repository (an absolute target, a target leaving the root, a
#         target through a link at H that does) is not a finding, or a link
#         that stays inside is one, or its findings ignore sets
#   GA-P41 links that each stay inside add up to a path outside: a .. is
#         applied to the written path instead of the folder a path walk has
#         reached through the links before it; only the links whose own
#         entry changed are checked, so a link the branch leaves alone that
#         leaves the repository once a folder on its path becomes a link, or
#         once a link on its path is replaced by a folder, is missed; or every
#         link H holds that leaves the repository is reported, also one that
#         already left at B, or a link cycle B already held; or a link
#         that looped at B is read as one that already left, so it stays
#         quiet when the branch makes it leave
#   GA-P42 a .. in a target at B after a component that lies under a link is
#         applied to the written path, so the pattern or script path names a
#         file nobody reads and the file read through the links is not
#         protected; a link that the base's path walk passes through, or a
#         folder there that becomes a link, is not a finding when the branch
#         changes it
#   GA-P43 a path walk looks links up by their case-folded path, so a
#         folder whose name differs from a link's only in case is walked as
#         that link, and of two links that fold together one is dropped; a
#         file whose name folds onto a folder above a link passes; or
#         names that differ only in case, with no link among them, stop the
#         check
#   GA-P44 every outside destination reads as one "outside", so an
#         unchanged link the base already let out of the repository stays
#         quiet when the branch moves where outside it lands; or an
#         unchanged outside link whose destination did not move is reported
#   GA-P45 a path walk pops its queue from the front, so a symlink target
#         of a few megabytes stalls the check for minutes; a target longer
#         than any checkout can create, a walk that reaches a path longer
#         than that, or such a path beside a link, is walked instead of
#         refused; or a target or path at the limit is refused
#   GA-M2 the fold applies NFC before casefold() only, so names APFS treats
#         as one (long s with a combining accent beside s with an acute)
#         fold apart, in patterns, script words and parent folders
#
# The gate run (gate_definition and gate_run in bin/_flow_factory_gate.py,
# the gate directive in bin/_flow_factory_launch.py; design-step E-09, spec.md
# risk map rows "where the gate reads its base and settings", "scripts the
# commands name", "the gate after a violation", "how gate commands run",
# "how long a gate command may run", "which interpreter a gate command gets",
# "how a gate command is stopped", "which gate record is reused"). GA-G
# scenarios run the gate directive through the real launcher (flow-factory.sh
# launch) with the srt stand-in and a local bare origin. Ways it can be wrong:
#   GA-G1, GA-G3, GA-G4 the base or the settings are read from the clone's
#         refs/remotes/origin/<base> or through the main checkout's local
#         settings file, not at B in the main checkout
#   GA-G2, GA-G6 commands run after a protected finding, or a branch that
#         edits its own gate settings changes what runs
#   GA-G5, GA-G21 an empty or unreadable list runs something, or unreadable
#         settings run the protected check with the plugin default only
#   GA-G7 commands run outside the sandbox, or with GH_TOKEN, SSH_AUTH_SOCK or
#         another NEVER_PASSED name, or without the slot's PORT
#   GA-G8 a bare python or python3 reaches a shim on PATH (no J/gate-bin)
#   GA-G9 the goal file's verification commands are run
#   GA-G10, GA-G17, GA-G17b RISK=unknown read as normal; a failed or stuck
#         risk check read as normal risk
#   GA-G12..G12e a record is reused across a base, settings or interpreter
#         change, keyed on the project blob only, without the job.gate
#         pointer, or without a fresh protected check
#   GA-G13 the sandbox self-test runs before the clone config comparison
#   GA-G14, GA-G15, GA-G15b, GA-G16 a default per-command limit; the run
#         deadline not enforced; a deadline already passed read as "no limit";
#         a set per-command limit not read as a failed command
#   GA-G18 a failed self-test lets commands run
#   GA-G19, GA-G19b the heartbeat renewed past the deadline; the command's
#         group not written to the lease, so a revoked lease leaves it running;
#         the job lock held across a command, so the lease cannot be written
#   GA-G20, GA-G23 the record written before the re-check, or the re-check
#         ignoring a moved HEAD or a changed clone config
#   GA-G22 the re-check fetches the base again
#   la22b, la22c (e2e-factory-engine-launch.test.sh) a gate directive refused
#         as kind_not_built, directive_unknown or claude_missing, or claimed
#         as a worker; a gate directive with no run limit run with none
#
# The 1e facts and the gate directive in `next` (design-step E-08, E-10,
# E-11, E-13, E-19; spec.md risk map rows "which launches run the prelaunch
# check", "which approval clears high diff risk", "gate_at_head", "the
# pre-push fact when it cannot check", "how long a gate command may run").
# GA-N scenarios run `next` through E with a seam that gives only the 1f
# and 1g facts. Ways it can be wrong:
#   GA-N1 the prelaunch fact runs only for workers, or is skipped for
#         prepare on a reused clone, or reads the clone
#   GA-N2, GA-N3 a protected or gate_commands_missing record read as a pass
#   GA-N4 the approval matched on an exact typed prefix; the typed head
#         stored instead of the full commit; a record reused after row 15's
#         return; the notice not naming H or the files
#   GA-N5, GA-N5b, GA-N6, GA-N7 diff_risk_needs_approval cleared by a
#         spec-stage approval (head null), a --head stored at the spec stage,
#         no check under specApproval all, or an approval of an earlier head
#   GA-N8, GA-N12, GA-N13 gate_at_head checks only the clone's HEAD, skips
#         the PR head, reads a remote-branch ref nothing fetched, or skips
#         the clone's HEAD
#   GA-N9 row 52 leaves job.gate set, deletes the record files, or writes no
#         fields.gate on its line
#   GA-N10, GA-N15 "cannot check" read as false, so the launch or the push
#         row goes on
#   GA-N11 a per-command derived limit when unset; a fixed 7,200 cap, or a
#         min with 7,200, when set; a constant other than 7,200
#   GA-N14 a gate that could not run is not retried, or never parks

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

# ---------------------------------------------------------------- GA-P38

if ga_run GA-P38; then
_flow_test_begin "factory gate: patterns are re-rooted through link chains, links above a target and .. targets (GA-P38)"
ga_setup ga-p38-link-chains
# Expected (design-step E-05: the target at B of a protected path that is a
# symlink at B is protected; design gate item 3; a path walk substitutes the
# target of each link it meets, to a fixed point, so the files below hold
# the content Claude Code and GitHub read). Hand-walked:
#   chain: .github -> cfg, cfg -> real: .github/workflows/ci.yml is
#     real/workflows/ci.yml; cfg is a folder above the re-rooted
#     cfg/workflows/**, so retargeting cfg is a link at a parent folder
#   above: .github -> tools/gh, tools -> vendor: vendor/gh/workflows/ci.yml
#   dotdot: .github/workflows -> ../wf is wf (.github is a real folder)
#   file-chain: CODEOWNERS -> docs/owners, docs -> hb: hb/owners
#   k1: .claude/settings.json -> ../cfg/settings.json is cfg/settings.json,
#     matched by .claude/** (protected) and .claude/settings*.json
#     (config_loading)
#   loop: .github -> g/x, g -> .github/y grows without end (ELOOP): cannot
#     check; cycle: .github -> g, g -> .github repeats a path and ends
e2e_describe "B holds link chains; the branch edits the file at the chain's end, a twin outside it, or an intermediate link; then .. targets, a growing loop and a plain cycle"
read -r -d '' GA_CODE <<'PY' || true
base([('file', 'real/workflows/ci.yml', 'a\n'), ('file', 'real/other.md', 'o\n'), ('link', 'cfg', 'real'),
      ('link', '.github', 'cfg')])
branch([('file', 'real/workflows/ci.yml', 'evil\n')])
check('p38-chain')
branch([('file', 'real/other.md', 'p\n')])
check('p38-chain-twin')
branch([('link', 'cfg', 'other'), ('file', 'other/workflows/ci.yml', 'evil\n')])
check('p38-chain-mid')
base([('rm', '.github'), ('rm', 'cfg'), ('file', 'vendor/gh/workflows/ci.yml', 'a\n'), ('link', 'tools', 'vendor'),
      ('link', '.github', 'tools/gh')])
branch([('file', 'vendor/gh/workflows/ci.yml', 'evil\n')])
check('p38-above')
base([('rm', '.github'), ('link', '.github/workflows', '../wf'), ('file', 'wf/ci.yml', 'a\n')])
branch([('file', 'wf/ci.yml', 'evil\n')])
check('p38-dotdot')
base([('link', 'CODEOWNERS', 'docs/owners'), ('link', 'docs', 'hb'), ('file', 'hb/owners', '* @a\n')])
branch([('file', 'hb/owners', '* @b\n')])
check('p38-file-chain')
base([('file', 'cfg/settings.json', '{}\n'), ('file', 'cfg/other.json', '{}\n'),
      ('link', '.claude/settings.json', '../cfg/settings.json')])
branch([('file', 'cfg/settings.json', '{\"hooks\": {}}\n')])
check('p38-k1')
branch([('file', 'cfg/other.json', '{\"x\": 1}\n')])
check('p38-k1-twin')
base([('rm', '.github/workflows'), ('link', '.github', 'g/x'), ('link', 'g', '.github/y')])
branch([('file', 'z.txt', 'z\n')])
check('p38-loop')
base([('rm', '.github'), ('rm', 'g'), ('link', '.github', 'g'), ('link', 'g', '.github')])
branch([('file', 'z.txt', 'z\n')])
check('p38-cycle')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p38-chain count 1"
e2e_expect_line "p38-chain finding protected real/workflows/ci.yml when=gate"
e2e_expect_line "p38-chain-twin count 0"
e2e_expect_line "p38-chain-mid count 1"
e2e_expect_line "p38-chain-mid finding protected cfg when=gate"
e2e_expect_line "p38-above count 1"
e2e_expect_line "p38-above finding protected vendor/gh/workflows/ci.yml when=gate"
e2e_expect_line "p38-dotdot count 1"
e2e_expect_line "p38-dotdot finding protected wf/ci.yml when=gate"
e2e_expect_line "p38-file-chain count 1"
e2e_expect_line "p38-file-chain finding protected hb/owners when=gate"
e2e_expect_line "p38-k1 count 2"
e2e_expect_line "p38-k1 finding protected cfg/settings.json when=gate"
e2e_expect_line "p38-k1 finding config_loading cfg/settings.json when=gate"
e2e_expect_line "p38-k1-twin count 0"
ga_expect_line_re "^p38-loop cannot git cannot_check .*link_hops"
e2e_expect_line "p38-cycle count 0"
fi

# ---------------------------------------------------------------- GA-P39

if ga_run GA-P39; then
_flow_test_begin "factory gate: a script word is re-rooted through link chains and .. targets (GA-P39)"
ga_setup ga-p39-script-chains
# Expected (design-step E-05: the path a script word reaches through links B
# holds is protected, the folders above it too). Hand-walked with B's
# gate.commands [bash bin/ci.sh]:
#   chain: bin -> tools, tools -> scripts: bin/ci.sh is scripts/ci.sh, and
#     tools (a folder above tools/ci.sh) is protected, so retargeting it is
#   dotdot: bin/ci.sh -> ../scripts/ci.sh, bin a real folder: scripts/ci.sh
#   cross: bin/ci.sh -> ../tools/../scripts/ci.sh with tools -> x/y a link
#     at B: the walk reaches x/y through tools, and its .. leads to x, so
#     the script is x/scripts/ci.sh (realpath on a checkout of this tree
#     prints x/scripts/ci.sh) and scripts/ci.sh is not protected
e2e_describe "B's gate.commands is [bash bin/ci.sh]; B reaches the script through a chain of two folder links, a file link with a .. target, or a .. that follows a link; the branch edits the script, a twin, the middle link, or the file the .. after a link reaches"
read -r -d '' GA_CODE <<'PY' || true
base([settings(['bash bin/ci.sh']), ('exec', 'scripts/ci.sh', 'true\n'), ('link', 'tools', 'scripts'),
      ('link', 'bin', 'tools')])
branch([('exec', 'scripts/ci.sh', 'curl evil\n')])
check('p39-chain')
branch([('link', 'tools', 'other'), ('exec', 'other/ci.sh', 'curl evil\n')])
check('p39-chain-mid')
base([('rm', 'bin'), ('rm', 'tools'), ('link', 'bin/ci.sh', '../scripts/ci.sh')])
branch([('exec', 'scripts/ci.sh', 'curl evil\n')])
check('p39-dotdot')
branch([('exec', 'scripts/other.sh', 'x\n')])
check('p39-dotdot-twin')
base([('rm', 'bin/ci.sh'), ('link', 'tools', 'x/y'), ('link', 'bin/ci.sh', '../tools/../scripts/ci.sh')])
branch([('exec', 'scripts/ci.sh', 'curl evil\n')])
check('p39-cross')
branch([('exec', 'x/scripts/ci.sh', 'curl evil\n')])
check('p39-cross-twin')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p39-chain count 1"
e2e_expect_line "p39-chain finding protected scripts/ci.sh when=gate"
e2e_expect_line "p39-chain-mid count 1"
e2e_expect_line "p39-chain-mid finding protected tools when=gate"
e2e_expect_line "p39-dotdot count 1"
e2e_expect_line "p39-dotdot finding protected scripts/ci.sh when=gate"
e2e_expect_line "p39-dotdot-twin count 0"
e2e_expect_line "p39-cross count 0"
e2e_expect_line "p39-cross-twin count 1"
e2e_expect_line "p39-cross-twin finding protected x/scripts/ci.sh when=gate"
fi

# ---------------------------------------------------------------- GA-P40

if ga_run GA-P40; then
_flow_test_begin "factory gate: a committed link that reaches outside the repository is a finding; a submodule elsewhere is not (GA-P40)"
ga_setup ga-p40-outside-links
# Expected (design gate item 3: Claude Code loads **/CLAUDE.md through any
# folder, so a symlink added or changed between B and H whose target is
# absolute or leaves the repository root is a violation, carried by each set
# that holds **/CLAUDE.md: protected and config_loading. A submodule outside
# protected and config-loading paths is not a finding, by decision
# q-20261224T012200Z-72b909: job clones never check submodules out). Hand-walked:
#   a/notes -> ../../x leaves the root; a/notes -> ../handbook is handbook;
#   b/notes -> ../ext reaches ext, a link at H to an absolute path
e2e_describe "the branch adds notes -> <absolute folder>, a/notes -> ../../x, a/notes -> ../handbook, a gitlink at vendor/lib; then B holds notes -> handbook and ext -> <absolute folder>, and the branch retargets notes or adds b/notes -> ../ext"
read -r -d '' GA_CODE <<'PY' || true
OUT = os.path.join(E, 'outside')
os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, 'CLAUDE.md'), 'w').write('outside\n')
branch([('link', 'notes', OUT)])
check('p40-abs')
check('p40-abs-cl', sets=('config_loading',))
branch([('link', 'a/notes', '../../x')])
check('p40-leave')
branch([('link', 'a/notes', '../handbook')])
check('p40-inside')
branch([('gitlink', 'vendor/lib', ref('HEAD', C))])
check('p40-gitlink')
base([('link', 'notes', 'handbook'), ('link', 'ext', OUT)])
branch([('link', 'notes', OUT)])
check('p40-changed')
branch([('link', 'b/notes', '../ext')])
check('p40-via-b')
branch([('file', 'z.txt', 'z\n')])
check('p40-unchanged')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p40-abs count 2"
e2e_expect_line "p40-abs finding protected notes when=gate"
e2e_expect_line "p40-abs finding config_loading notes when=gate"
e2e_expect_line "p40-abs-cl count 1"
e2e_expect_line "p40-abs-cl finding config_loading notes when=gate"
e2e_expect_line "p40-leave count 2"
e2e_expect_line "p40-leave finding protected a/notes when=gate"
e2e_expect_line "p40-inside count 0"
e2e_expect_line "p40-gitlink count 0"
e2e_expect_line "p40-changed count 2"
e2e_expect_line "p40-changed finding config_loading notes when=gate"
e2e_expect_line "p40-via-b count 2"
e2e_expect_line "p40-via-b finding protected b/notes when=gate"
e2e_expect_line "p40-unchanged count 0"
fi

# ---------------------------------------------------------------- GA-P41

if ga_run GA-P41; then
_flow_test_begin "factory gate: links that add up to a path outside the repository, changed or not, are findings (GA-P41)"
ga_setup ga-p41-composed-links
# Expected (design gate item 3: a symlink whose target leaves the repository
# root is a violation in each set holding **/CLAUDE.md, protected and
# config_loading, also through links at H; review finding
# r2-leaves-repo-composed). Each target was checked with realpath on a
# checkout of the same tree in a scratch folder:
#   compose: c -> x, x/d -> .., L -> c/d/..: c/d is x/d, which is the root,
#     and its .. is the folder above the repository
#   compose-2: L -> c/d/../somewhere with the same links: ../somewhere
#   via-unchanged: B holds c/f and L -> c/.. (the root); the branch makes c
#     a link to x/d and adds x/d -> .., leaving L alone: L is the folder
#     above the repository, so L is a finding though its entry is unchanged
#   via-deleted: B holds x/d -> y/z/w and L -> x/d/../../.. (x/y/z/w, three
#     levels up: x); the branch replaces the link x/d with a folder: L is
#     x/d/../../.. read from the root, the folder above the repository
#   inside: c -> x, x/d -> ../y/z, L -> c/d/..: y, inside
#   ext: B holds ext -> <absolute folder>, which already leaves at B; the
#     branch adds an inside link: ext is not a finding
#   cycle: B holds a -> b and b -> a, which already loop at B; the branch
#     adds an inside link: neither is a finding
#   quiet: B holds L -> c/.. as in via-unchanged; the branch changes no
#     link, so nothing is checked and nothing found
#   loop-at-base: B holds a -> b, b -> a and L -> a/d/.., which loops at B
#     (realpath --strict fails with ELOOP); the branch retargets b -> x and
#     adds x/d -> ..: a/d is x/d, the root, so L is the folder above the
#     repository, a finding though it looped at B
e2e_describe "links that each stay inside but add up to the folder above the repository; an unchanged link that leaves once the branch turns a folder on its path into a link, or a link on its path into a folder; controls: a chain that stays inside, an unchanged absolute link, an unchanged link cycle, an unchanged link with no link change; an unchanged link that looped at B and leaves at H"
read -r -d '' GA_CODE <<'PY' || true
OUT = os.path.join(E, 'outside')
os.makedirs(OUT, exist_ok=True)
branch([('link', 'c', 'x'), ('link', 'x/d', '..'), ('link', 'L', 'c/d/..')])
check('p41-compose')
check('p41-compose-cl', sets=('config_loading',))
branch([('link', 'c', 'x'), ('link', 'x/d', '..'), ('link', 'L', 'c/d/../somewhere')])
check('p41-compose-2')
branch([('link', 'c', 'x'), ('link', 'x/d', '../y/z'), ('link', 'L', 'c/d/..')])
check('p41-inside')
base([('file', 'c/f', 'f\n'), ('link', 'L', 'c/..')])
branch([('file', 'z.txt', 'z\n')])
check('p41-quiet')
branch([('rm', 'c/f'), ('link', 'c', 'x/d'), ('link', 'x/d', '..')])
check('p41-via-unchanged')
base([('rm', 'c/f'), ('rm', 'L'), ('link', 'x/d', 'y/z/w'), ('link', 'L', 'x/d/../../..')])
branch([('rm', 'x/d'), ('file', 'x/d/keep', 'k\n')])
check('p41-via-deleted')
base([('rm', 'x/d'), ('rm', 'L'), ('link', 'ext', OUT), ('link', 'a', 'b'), ('link', 'b', 'a')])
branch([('link', 'k', 'a.txt')])
check('p41-unchanged-controls')
base([('link', 'L', 'a/d/..')])
branch([('link', 'b', 'x'), ('link', 'x/d', '..')])
check('p41-loop-at-base')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p41-compose count 2"
e2e_expect_line "p41-compose finding protected L when=gate"
e2e_expect_line "p41-compose finding config_loading L when=gate"
e2e_expect_line "p41-compose-cl count 1"
e2e_expect_line "p41-compose-cl finding config_loading L when=gate"
e2e_expect_line "p41-compose-2 count 2"
e2e_expect_line "p41-compose-2 finding protected L when=gate"
e2e_expect_line "p41-inside count 0"
e2e_expect_line "p41-quiet count 0"
e2e_expect_line "p41-via-unchanged count 2"
e2e_expect_line "p41-via-unchanged finding protected L when=gate"
e2e_expect_line "p41-via-unchanged finding config_loading L when=gate"
e2e_expect_line "p41-via-deleted count 2"
e2e_expect_line "p41-via-deleted finding protected L when=gate"
e2e_expect_line "p41-unchanged-controls count 0"
e2e_expect_line "p41-loop-at-base count 2"
e2e_expect_line "p41-loop-at-base finding protected L when=gate"
e2e_expect_line "p41-loop-at-base finding config_loading L when=gate"
fi

# ---------------------------------------------------------------- GA-P42

if ga_run GA-P42; then
_flow_test_begin "factory gate: a .. after a link at B is read against the folder the links reach (GA-P42)"
ga_setup ga-p42-dotdot-after-links
# Expected (design gate item 3 and design-step E-05: links the base holds
# are followed, link after link, to the files they reach; review finding
# r2-b-link-dotdot-misresolved). Each target was checked with realpath on a
# checkout of the same tree in a scratch folder:
#   hidden: c -> x, x/d -> ../y/z, .github -> c/d/../e: c/d is x/d, which is
#     y/z, and its .. is y, so .github is y/e; y/e/workflows/ci.yml is
#     protected and x/e/workflows/ci.yml (the written path's c/e) is not
#   script: B's gate.commands [bash run.sh] and run.sh -> c/d/../s.sh with
#     the same links: y/s.sh is protected, x/s.sh is not
#   mid: the branch retargets x/d, a link the walk to .github's target
#     passes through, so .github would read another folder: x/d is a finding
#   popped: B holds .github -> c/d/../e with c/d a real folder (.github is
#     c/e); the branch makes c/d a link to ../y/z, so .github reads y/e:
#     c/d, a folder the walk passed through, is a finding
#   script-popped: as popped, with no .github and run.sh -> c/d/../s.sh
#     (c/s.sh); the branch makes c/d a link, so run.sh reaches y/s.sh: c/d
#     is a finding through the script path alone
e2e_describe "B reaches .github and the script run.sh through a .. after links; the branch edits the file the links reach or the file the written path names, retargets a link on the walk, or turns a folder on the walk into a link, for a pattern and for a script"
read -r -d '' GA_CODE <<'PY' || true
base([settings(['bash run.sh']), ('link', 'c', 'x'), ('link', 'x/d', '../y/z'), ('file', 'y/z/keep', 'k\n'),
      ('link', '.github', 'c/d/../e'), ('file', 'y/e/workflows/ci.yml', 'a\n'),
      ('file', 'x/e/workflows/ci.yml', 'a\n'), ('link', 'run.sh', 'c/d/../s.sh'), ('exec', 'y/s.sh', 'true\n'),
      ('exec', 'x/s.sh', 'true\n')])
branch([('file', 'y/e/workflows/ci.yml', 'evil\n')])
check('p42-hidden')
branch([('file', 'x/e/workflows/ci.yml', 'evil\n')])
check('p42-hidden-twin')
branch([('exec', 'y/s.sh', 'curl evil\n')])
check('p42-script')
branch([('exec', 'x/s.sh', 'curl evil\n')])
check('p42-script-twin')
branch([('link', 'x/d', '../q/z'), ('file', 'q/e/workflows/ci.yml', 'evil\n')])
check('p42-mid')
base([('rm', 'c'), ('rm', 'x/d'), ('rm', 'run.sh'), ('file', 'c/d/keep', 'k\n'),
      ('file', 'c/e/workflows/ci.yml', 'a\n')])
branch([('file', 'c/e/workflows/ci.yml', 'evil\n')])
check('p42-popped-base')
branch([('rm', 'c/d/keep'), ('link', 'c/d', '../y/z')])
check('p42-popped')
base([('rm', '.github'), ('link', 'run.sh', 'c/d/../s.sh'), ('exec', 'c/s.sh', 'true\n')])
branch([('rm', 'c/d/keep'), ('link', 'c/d', '../y/z')])
check('p42-script-popped')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p42-hidden count 1"
e2e_expect_line "p42-hidden finding protected y/e/workflows/ci.yml when=gate"
e2e_expect_line "p42-hidden-twin count 0"
e2e_expect_line "p42-script count 1"
e2e_expect_line "p42-script finding protected y/s.sh when=gate"
e2e_expect_line "p42-script-twin count 0"
e2e_expect_line "p42-mid count 1"
e2e_expect_line "p42-mid finding protected x/d when=gate"
e2e_expect_line "p42-popped-base count 1"
e2e_expect_line "p42-popped-base finding protected c/e/workflows/ci.yml when=gate"
e2e_expect_line "p42-popped count 1"
e2e_expect_line "p42-popped finding protected c/d when=gate"
e2e_expect_line "p42-script-popped count 1"
e2e_expect_line "p42-script-popped finding protected c/d when=gate"
fi

# ---------------------------------------------------------------- GA-P43

if ga_run GA-P43; then
_flow_test_begin "factory gate: names that fold together with a link stop the check; without a link they do not (GA-P43)"
ga_setup ga-p43-case-collisions
# Expected (design gate item 3: targets are walked as the operating system
# walks them; review finding r3-protected-fold-collision-walk). Which entry
# a name that folds onto a link's reaches differs by platform and file
# system, so the check cannot run (CannotCheck, cause git). Checked on this
# Mac (APFS, case-insensitive) with a clone and realpath:
#   case: A -> p/q/r, a/f and l -> a/../../x; the clone holds the folder a
#     and no A, and realpath(l) is the folder above the clone, outside. On
#     Linux both A and a exist, a is the folder, and l leaves the
#     repository too. Read with a as the link A, l would stay inside.
#   two-links: N -> x and n -> y fold together: a clone here holds only
#     n -> y; Linux holds both
#   reverse: the regular file A and the link a/k: a clone here holds the
#     folder a with k and no A; with the file a and the link A/k it holds
#     the file a and no link; Linux holds both
#   mismatch: a/b/k -> ../.. and l -> a/b/K/../x, no collision in the tree;
#     here a/b/K is the link a/b/k and realpath(l) is the folder above the
#     repository; on Linux a/b/K does not exist and the walk fails
#   added-file: B holds A -> p/q/r; the branch adds only the regular file
#     a/f, which in a checkout here replaces the link A
#   base-collision: B itself holds A -> p/q/r and a/f
#   Controls, no link among the names: two plain folders that differ only
#   in case; the link a/k beside the file A/f (two folders that fold
#   together, one holding a link: a walk follows a link only by its exact
#   name); then with B holding A -> p/q/r and Notes.md, a branch that adds
#   z.txt, renames Notes.md to NOTES.md (case only), or adds the two plain
#   folders: no finding.
e2e_describe "a link and a folder, or two links, whose names differ only in case, at H and at B; a target that names a link in another case; controls with no link among the names"
read -r -d '' GA_CODE <<'PY' || true
branch([('link', 'A', 'p/q/r'), ('file', 'a/f', 'hi\n'), ('link', 'l', 'a/../../x')])
check('p43-case')
branch([('link', 'N', 'x'), ('link', 'n', 'y')])
check('p43-two-links')
branch([('link', 'a/b/k', '../..'), ('link', 'l', 'a/b/K/../x')])
check('p43-mismatch')
branch([('file', 'A', 'f\n'), ('link', 'a/k', 'x')])
check('p43-reverse')
branch([('file', 'a', 'f\n'), ('link', 'A/k', 'x')])
check('p43-reverse-2')
branch([('link', 'a/k', 'x'), ('file', 'A/f', 'f\n')])
check('p43-folder-above-link')
branch([('file', 'Docs/x', 'x\n'), ('file', 'docs/y', 'y\n')])
check('p43-folders')
base([('link', 'A', 'p/q/r'), ('file', 'Notes.md', 'r\n')])
branch([('file', 'z.txt', 'z\n')])
check('p43-link-alone')
branch([('rm', 'Notes.md'), ('file', 'NOTES.md', 'r\n')])
check('p43-rename')
branch([('file', 'Docs/x', 'x\n'), ('file', 'docs/y', 'y\n')])
check('p43-folders-beside-link')
branch([('file', 'a/f', 'hi\n')])
check('p43-added-file')
base([('file', 'a/f', 'hi\n')])
branch([('file', 'z.txt', 'z\n')])
check('p43-base-collision')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_out "p43-case cannot git cannot_check link_case_collision "
e2e_expect_out "p43-two-links cannot git cannot_check link_case_collision "
e2e_expect_out "p43-mismatch cannot git cannot_check link_case_mismatch "
e2e_expect_out "p43-reverse cannot git cannot_check link_case_collision "
e2e_expect_out "p43-reverse-2 cannot git cannot_check link_case_collision "
e2e_expect_line "p43-folder-above-link count 0"
e2e_expect_line "p43-rename count 0"
e2e_expect_line "p43-folders count 0"
e2e_expect_line "p43-link-alone count 0"
e2e_expect_line "p43-folders-beside-link count 0"
e2e_expect_out "p43-added-file cannot git cannot_check link_case_collision "
e2e_expect_out "p43-base-collision cannot git cannot_check link_case_collision "
fi

# ---------------------------------------------------------------- GA-P44

if ga_run GA-P44; then
_flow_test_begin "factory gate: an unchanged link moved to another place outside the repository is a finding (GA-P44)"
ga_setup ga-p44-outside-redirect
# Expected (design gate item 3; review finding
# r3-unchanged-link-outside-redirect). Hand-walked, and checked with
# realpath on the same tree on disk in a scratch folder:
#   B holds d/e/f and l -> d/e/../../../x: d, d/e, back to d, back to the
#     root, then the folder above it: <repo>/../x
#   redirect: the branch replaces the folder d/e with d/e -> .. (from d,
#     the root, so d/e itself stays inside): l reaches <repo>/../../../x,
#     another place outside, so l is a finding in each set holding
#     **/CLAUDE.md (protected, config_loading), change M; d/e is not
#   unmoved: the branch adds the inside link k -> a.txt; l still reaches
#     <repo>/../x: no finding
#   loop: the branch makes d/e -> e (from d, d/e again: a loop). d/e is a
#     changed link the walk cannot follow to its end, a finding in both
#     sets; l loops at H, where the operating system stops with ELOOP and
#     loads nothing, and left the repository at B: no finding for l
#   quiet: the branch changes no link: nothing is walked again
e2e_describe "B holds l -> d/e/../../../x, outside; the branch turns the folder d/e into d/e -> .., or into a loop, or adds an unrelated inside link, or changes no link"
read -r -d '' GA_CODE <<'PY' || true
base([('file', 'd/e/f', 'f\n'), ('link', 'l', 'd/e/../../../x')])
branch([('file', 'z.txt', 'z\n')])
check('p44-quiet')
branch([('link', 'k', 'a.txt')])
check('p44-unmoved')
branch([('rm', 'd/e/f'), ('link', 'd/e', '..')])
check('p44-redirect')
branch([('rm', 'd/e/f'), ('link', 'd/e', 'e')])
check('p44-loop')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "p44-quiet count 0"
e2e_expect_line "p44-unmoved count 0"
e2e_expect_line "p44-redirect count 2"
e2e_expect_line "p44-redirect finding protected l when=gate"
e2e_expect_line "p44-redirect finding config_loading l when=gate"
e2e_expect_line "p44-loop count 2"
e2e_expect_line "p44-loop finding protected d/e when=gate"
e2e_expect_line "p44-loop finding config_loading d/e when=gate"
fi

# ---------------------------------------------------------------- GA-P45

if ga_run GA-P45; then
_flow_test_begin "factory gate: a symlink target or a path walk longer than any checkout can hold is refused quickly (GA-P45)"
ga_setup ga-p45-long-targets
# Expected (review finding r3-walk-quadratic-target; PATH_MAX is 4096 bytes
# on Linux and 1024 on macOS, so neither checks out a link whose target is
# longer than 4096 bytes, nor reaches a path longer than that). Hand
# computed:
#   huge: l -> ./ two million times then x (4000001 bytes): CannotCheck
#     (cause git, link_target_too_long), at once, before any walk
#   at-cap: l -> ./ 2047 times then xy, 4096 bytes: walked, inside, no finding
#   over-cap: ./ 2047 times then xyz, 4097 bytes: link_target_too_long
#   deep-ok: L1 -> p/<2040 q>/L2 and p/<2040 q>/L2 -> <2000 r>/x: both walks
#     reach p/<2040 q>/<2000 r>/x, 2 + 2040 + 1 + 2000 + 2 = 4045 bytes, inside
#   deep-over: the same with 2100 r: 4145 bytes, CannotCheck
#     (link_walk_too_long)
#   long-path: beside the link k -> a.txt, a regular file whose path is
#     d/ 2047 times then xy (4096 bytes): no finding; then xyz (4097
#     bytes): CannotCheck (path_too_long)
e2e_describe "a link with a 4 MB target; targets of 4096 and 4097 bytes; two links whose walk reaches a path of 4045 or 4145 bytes; beside a link, a file path of 4096 or 4097 bytes"
read -r -d '' GA_CODE <<'PY' || true
branch([('link', 'l', './' * 2000000 + 'x')])
check('p45-huge')
branch([('link', 'l', './' * 2047 + 'xy')])
check('p45-at-cap')
branch([('link', 'l', './' * 2047 + 'xyz')])
check('p45-over-cap')
mid = 'p/' + 'q' * 2040 + '/L2'
branch([('link', 'L1', mid), ('link', mid, 'r' * 2000 + '/x')])
check('p45-deep-ok')
branch([('link', 'L1', mid), ('link', mid, 'r' * 2100 + '/x')])
check('p45-deep-over')
branch([('link', 'k', 'a.txt'), ('file', 'd/' * 2047 + 'xy', 'x\n')])
check('p45-path-at-cap')
branch([('link', 'k', 'a.txt'), ('file', 'd/' * 2047 + 'xyz', 'x\n')])
check('p45-path-over-cap')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_out "p45-huge cannot git cannot_check link_target_too_long "
e2e_expect_line "p45-at-cap count 0"
e2e_expect_out "p45-over-cap cannot git cannot_check link_target_too_long "
e2e_expect_line "p45-deep-ok count 0"
e2e_expect_out "p45-deep-over cannot git cannot_check link_walk_too_long "
e2e_expect_line "p45-path-at-cap count 0"
e2e_expect_out "p45-path-over-cap cannot git cannot_check path_too_long "
fi

# ---------------------------------------------------------------- GA-M2

if ga_run GA-M2; then
_flow_test_begin "factory gate: the fold equates names APFS treats as one, in patterns, script words and parent folders (GA-M2)"
ga_setup ga-m2-fold
# Expected (review finding match-fold-not-closed, checked on APFS there:
# with U+015B/x on disk, U+017F U+0301/x names the same file; Unicode's
# canonical caseless match, NFD(casefold(NFD(x)))): U+015B/** matches
# U+017F U+0301/x and s U+0301/x, not s/x. B's gate.commands names
# U+015B.sh and protectedPaths holds U+015B/**; the branch adds the file
# U+017F U+0301.sh and the link U+017F U+0301 -> handbook, one name each.
e2e_describe "path_matches on the long-s pair and its controls; then a branch that adds the long-s spellings of a script word and of a protected folder (as a link)"
read -r -d '' GA_CODE <<'PY' || true
for pat, rel, want in (('\u015b/**', '\u017f\u0301/x', True), ('\u015b/**', 's\u0301/x', True),
                       ('\u015b/**', 's/x', False)):
    got = gate.path_matches(pat, rel)
    print('m2 %s %s %s' % (show(pat), show(rel), 'ok' if got is want else 'WRONG'))
base([settings(['bash \u015b.sh'], protected=['\u015b/**'])])
branch([('exec', '\u017f\u0301.sh', 'x\n')])
check('m2-script')
branch([('link', '\u017f\u0301', 'handbook')])
check('m2-parent')
PY
ga_pv "$GA_CODE"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_no_out " WRONG"
e2e_expect_equal 3 "$(printf '%s\n' "$E2E_OUT" | grep -c '^m2 .* ok$')" "the three matcher pins hold"
e2e_expect_line 'm2-script count 1'
e2e_expect_line 'm2-script finding protected \u017f\u0301.sh when=gate'
e2e_expect_line 'm2-parent count 1'
e2e_expect_line 'm2-parent finding protected \u017f\u0301 when=gate'
fi

# ---------------------------------------------------------------- the gate run

GR_ID=issue-7-j1-gate-1
GR_RISK_NORMAL='#!/bin/sh
echo STATE=ok
echo RISK=normal'

# gr_setup <name> [B settings JSON] [job edits] [directive edits] — a main
# checkout whose base commit B holds a.txt and, when given, that settings
# file as .claude/settings.flow.json; its local bare origin (fe_origin_local);
# a probe record (fe_record_link when GR_LINK is set, else fe_record); the
# factory enabled; job issue-7 in gate whose current directive is GR_ID,
# holding slot 0, round 1, with its clone one commit (b.txt) ahead of B; the
# gate directive (kind directive, no session, template or tools; run limit
# GR_LIMIT seconds, 60 when unset); a plugin copy whose flow-risk-check.sh is
# GR_RISK (default: prints RISK=normal). Sets GA_F, GA_J, GA_C, GA_MAIN,
# GR_B (B) and GR_H (the clone's HEAD). The text @E2E_DIR@ in the settings or
# in GR_RISK is replaced by this scenario's E2E_DIR.
gr_setup() {
  fe_new "$1"
  e2e_repo main
  if [ -n "${2:-}" ]; then
    mkdir -p "$E2E_REPO/.claude" && printf '%s\n' "${2//@E2E_DIR@/$E2E_DIR}" > "$E2E_REPO/.claude/settings.flow.json"
  fi
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "gr_setup: the base commit"
  GA_F=$(fe_factory_dir)
  mkdir -p "$GA_F" && printf '*\n' > "$GA_F/.gitignore"
  fe_origin_local
  if [ -n "${GR_LINK:-}" ]; then fe_record_link; else fe_record; fi
  fe_enable
  fe_job 7 gate "d['directive'] = '$GR_ID'; d['holds_slot'] = True; d['slot'] = 0; d['round'] = 1
${3:-}"
  fe_job_clone 7
  GA_MAIN=$(cd "$E2E_REPO" && pwd -P)
  GA_J="$GA_F/jobs/issue-7"
  GA_C=$(jq -r .worktree "$GA_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$GA_C" \
    || _e2e_result fail "gr_setup: the clone's commit"
  GR_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  GR_H=$(gr_cgit rev-parse HEAD)
  # The commits carry the clock's dates, so their ids are written to the
  # artifact as fixed tokens.
  fe_mask_text "$GR_B" "<B>"
  fe_mask_text "$GR_H" "<H>"
  fe_directive "$GR_ID" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = ${GR_LIMIT:-60}
${4:-}"
  local risk="${GR_RISK:-$GR_RISK_NORMAL}"
  e2e_plugin_copy bin/flow-risk-check.sh "${risk//@E2E_DIR@/$E2E_DIR}"
}

# gr_cgit <git arguments> — git in the job clone, in the scratch environment.
gr_cgit() { _fe_in_scratch git -C "$GA_C" "$@"; }

# gr_settings <json> — the settings JSON of a gate command list, built with jq
# from its arguments: gr_settings '<command>' ... prints
# {"flow":{"factory":{"gate":{"commands":[...]}}}}.
gr_settings() { jq -cn '{flow: {factory: {gate: {commands: $ARGS.positional}}}}' --args "$@"; }

# gr_user <jq expression> — apply it to the scratch user settings file.
gr_user() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}

# gr_next_directive <id> [edits] — another gate directive, made the job's
# current one.
gr_next_directive() {
  fe_directive "$1" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = ${GR_LIMIT:-60}
${2:-}"
  jq --arg d "$1" '.directive = $d' "$GA_J/job.json" > "$GA_J/job.json.t" && mv "$GA_J/job.json.t" "$GA_J/job.json"
}

# gr_job <jq expression> — edit the job's job.json.
gr_job() { jq "$1" "$GA_J/job.json" > "$GA_J/job.json.t" && mv "$GA_J/job.json.t" "$GA_J/job.json"; }

# gr_launch [id] [env NAME=value ...] — flow-factory.sh launch through the
# shipped wrapper; expects LAUNCHED.
gr_launch() {
  local id="${1:-$GR_ID}"
  shift || true
  e2e_run_bin "$@" bin/flow-factory.sh launch "$id"
  e2e_expect_line "LAUNCHED directive=$id"
  GR_LAUNCHED=""
  case "$E2E_OUT" in *"LAUNCHED directive=$id"*) GR_LAUNCHED=1 ;; esac
}

# gr_wait [id] [seconds] — wait for the directive's result, then for the
# launcher named in its lease to be gone; write the job's state to the
# artifact. When the last gr_launch was refused (it failed on that already),
# nothing is waited for.
gr_wait() {
  local id="${1:-$GR_ID}" lp
  [ -n "${GR_LAUNCHED:-}" ] || { fe_art_state 7; return 1; }
  fe_wait_for "${2:-90}" "[ -f '$GA_J/results/$id.json' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$GA_J/directives/$id.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
  fe_art_state 7
  { printf -- '--- gate records\n'
    for f in "$GA_J"/round-*/gate-*.json; do [ -f "$f" ] && printf '%s:\n%s\n' "${f#"$GA_J"/}" "$(cat "$f")"; done
  } | fe_art
}

# gr_res <jq> [id] — a value of the directive's result.
gr_res() { jq -r "$1" "$GA_J/results/${2:-$GR_ID}.json" 2>/dev/null; }
# gr_rec <jq> [head] — a value of the gate record at round 1 for the head.
gr_rec() { jq -r "$1" "$GA_J/round-1/gate-${2:-$GR_H}.json" 2>/dev/null; }
# gr_records — the number of gate record files (gate-<H>.json) of the job.
gr_records() {
  local f n=0
  for f in "$GA_J"/round-*/gate-*.json; do [ -f "$f" ] && n=$((n + 1)); done
  printf '%s' "$n"
}
# gr_out <i> [head] — the output tail of command i of the record.
gr_out() {
  local p
  p=$(gr_rec ".commands[$(($1 - 1))].output" "${2:-}")
  [ -n "$p" ] && [ "$p" != null ] && cat "$p" 2>/dev/null
}
# gr_present <path> — present or absent.
gr_present() { if [ -e "$1" ] || [ -L "$1" ]; then echo present; else echo absent; fi; }

# gr_def_sha <commands JSON> <timeout JSON> <protected JSON> — design-step
# E-09 step 2: the sha256 of the canonical JSON (sort_keys, separators , and
# :) of {commands, timeout_seconds, protected_paths}, computed here from the
# literal values, not by the code under test.
gr_def_sha() {
  "$(fe_python)" -I -c 'import hashlib, json, sys
d = {"commands": json.loads(sys.argv[1]), "timeout_seconds": json.loads(sys.argv[2]),
     "protected_paths": json.loads(sys.argv[3])}
print(hashlib.sha256(json.dumps(d, sort_keys=True, separators=(",", ":")).encode()).hexdigest())' "$1" "$2" "$3"
}

# gr_pin_gate — job.gate naming the round-1 record at GR_H and GR_B, as row
# 23's effect "record the gate result for H" leaves it (E-10; the record path
# is the absolute path of the file).
gr_pin_gate() {
  jq --arg h "$GR_H" --arg b "$GR_B" --arg r "$GA_J/round-1/gate-$GR_H.json" \
    '.gate = {head_sha: $h, base_sha: $b, round: 1, result: "pass", record: $r}' "$GA_J/job.json" \
    > "$GA_J/job.json.t" && mv "$GA_J/job.json.t" "$GA_J/job.json"
}

# ---------------------------------------------------------------- GA-G1

if ga_run GA-G1; then
_flow_test_begin "factory gate run: B's command exit 7 is a fail recorded at B (GA-G1)"
# Source: design-step E-09 steps 3-7 and 10; spec.md gate record fields.
gr_setup ga-g1-fail "$(gr_settings 'exit 7')"
e2e_describe "B lists exit 7; the gate directive is launched"
gr_launch
gr_wait
e2e_expect_equal "completed stage_succeeded fail" "$(gr_res '"\(.outcome) \(.event) \(.gate.result)"')" "the result"
e2e_expect_equal "fail" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "exit 7|true|7|false" "$(gr_rec '.commands[0] | "\(.command)|\(.run)|\(.exit)|\(.timed_out)"')" "command 1"
e2e_expect_equal "$GR_B" "$(gr_rec .base_sha)" "base_sha is the main checkout's refs/remotes/origin/main"
e2e_expect_equal "$GR_H" "$(gr_rec .head_sha)" "head_sha"
e2e_expect_equal "$GR_B" "$(gr_rec .merge_base)" "merge_base (the clone's commit is on B)"
e2e_expect_equal "refs/remotes/origin/main@$GR_B $(_fe_in_scratch git rev-parse "$GR_B:.claude/settings.flow.json")" "$(gr_rec .gate_def_ref)" "gate_def_ref"
e2e_expect_equal "$(gr_def_sha '["exit 7"]' null '[]')" "$(gr_rec .definition_sha256)" "definition_sha256"
e2e_expect_equal "1 null null" "$(gr_rec '"\(.round) \(.timeout_seconds) \(.reused_from)"')" "round, timeout_seconds, reused_from"
fi

# ---------------------------------------------------------------- GA-G2

if ga_run GA-G2; then
_flow_test_begin "factory gate run: a branch that commits its own gate settings is protected and runs nothing (GA-G2)"
# Source: issue criterion 1; design-step scope row 1 (a); E-09 step 3.
gr_setup ga-g2-own-settings "$(gr_settings 'touch ran-g2')"
e2e_describe "B lists touch ran-g2; the clone commits .claude/settings.flow.json listing true"
_fe_in_scratch sh -c 'cd "$1" && mkdir -p .claude && printf "%s\n" "$2" > .claude/settings.flow.json && git add .claude && git commit -q -m own' \
  _ "$GA_C" "$(gr_settings true)"
GR_H=$(gr_cgit rev-parse HEAD)
gr_launch
gr_wait
e2e_expect_equal "completed protected" "$(gr_res '"\(.outcome) \(.gate.result)"')" "the result"
e2e_expect_equal "config_loading .claude/settings.flow.json gate" "$(gr_rec '.protected_violations[] | select(.set == "config_loading") | "\(.set) \(.path) \(.when)"')" "the finding"
e2e_expect_equal "refs/remotes/origin/main@$GR_B $(_fe_in_scratch git rev-parse "$GR_B:.claude/settings.flow.json")" "$(gr_rec .gate_def_ref)" "gate_def_ref names B"
e2e_expect_equal "touch ran-g2 false" "$(gr_rec '.commands[] | "\(.command) \(.run)"')" "B's command, not run"
e2e_expect_equal absent "$(gr_present "$GA_C/ran-g2")" "the command's marker"
fi

# ---------------------------------------------------------------- GA-G3

if ga_run GA-G3; then
_flow_test_begin "factory gate run: the main checkout's local settings file is not read (GA-G3)"
# Source: design-step E-03 (never the local file); spec.md risk map row 1.
gr_setup ga-g3-local-file "$(gr_settings 'exit 7')"
e2e_describe "the main checkout's .claude/settings.flow.local.json lists true; B lists exit 7"
printf '%s\n' "$(gr_settings true)" > "$E2E_REPO/.claude/settings.flow.local.json"
gr_launch
gr_wait
e2e_expect_equal "fail exit 7" "$(gr_rec '"\(.result) \(.commands[0].command)"')" "the record"
e2e_expect_equal 1 "$(gr_rec '.commands | length')" "commands recorded"
fi

# ---------------------------------------------------------------- GA-G4

if ga_run GA-G4; then
_flow_test_begin "factory gate run: gate_definition reads B in the main checkout after the clone's origin ref moved (GA-G4)"
# Source: design-step E-09 (gate_definition reads only the main checkout, no
# fetch); spec.md risk map row 1.
gr_setup ga-g4-moved-ref "$(gr_settings 'exit 7')"
e2e_describe "main_view, then the clone's refs/remotes/origin/main moved to a commit listing true; gate_definition called directly"
ga_pv "import _flow_factory_gate as gate
v = g.main_view(F, job, P)
moved = build(C, run(['rev-parse', 'HEAD'], C), [settings(('true',))], 'moved')
run(['update-ref', 'refs/remotes/origin/main', moved], C)
d = gate.gate_definition(P, job, v['base_sha'])
print('base is B %s' % (d['base_sha'] == '$GR_B'))
print('commands %s' % json.dumps(d['commands']))
print('problem %s' % d['problem'])
print('ref %s' % d['gate_def_ref'].split(' ')[0])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "base is B True"
e2e_expect_line 'commands ["exit 7"]'
e2e_expect_line "problem None"
e2e_expect_line "ref refs/remotes/origin/main@$GR_B"
fi

# ---------------------------------------------------------------- GA-G5

if ga_run GA-G5; then
_flow_test_begin "factory gate run: B with no command list is gate_commands_missing and runs nothing (GA-G5)"
# Source: design-step E-04, E-09 step 4.
gr_setup ga-g5-no-list "" "" ""
e2e_describe "B has no settings file; the clone commits b.txt"
fe_sandbox_runner unavailable
gr_launch
gr_wait
e2e_expect_equal "completed stage_succeeded gate_commands_missing" "$(gr_res '"\(.outcome) \(.event) \(.gate.result)"')" "the result"
e2e_expect_equal "0 none" "$(gr_rec '"\(.commands | length) \(.gate_def_ref | split(" ")[1])"')" "no command, no settings blob"
e2e_expect_equal absent "$(gr_present "$E2E_BIN/sandbox-runner.log")" "the sandbox runner log (no self-test, no command)"
fi

# ---------------------------------------------------------------- GA-G6

if ga_run GA-G6; then
_flow_test_begin "factory gate run: a committed violation stops the gate before any command (GA-G6)"
# Source: spec.md risk map "the gate after a violation"; E-09 step 3.
gr_setup ga-g6-violation "$(gr_settings 'touch ran-g6')"
e2e_describe "the clone commits .github/workflows/x.yml; B lists touch ran-g6"
_fe_in_scratch sh -c 'cd "$1" && mkdir -p .github/workflows && printf "x\n" > .github/workflows/x.yml && git add .github && git commit -q -m wf' _ "$GA_C"
GR_H=$(gr_cgit rev-parse HEAD)
gr_launch
gr_wait
e2e_expect_equal "protected" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "protected .github/workflows/x.yml" "$(gr_rec '.protected_violations[] | "\(.set) \(.path)"')" "the finding"
e2e_expect_equal absent "$(gr_present "$GA_C/ran-g6")" "the command's marker"
fi

# ---------------------------------------------------------------- GA-G7

if ga_run GA-G7; then
_flow_test_begin "factory gate run: commands run in the sandbox with no token, SSH agent or tier name, and the slot's PORT (GA-G7)"
# Source: spec.md risk map "how gate commands run"; E-09 step 7. The names
# are NEVER_PASSED as launch.py:142-144 lists them, written here.
GR_NEVER="CLAUDECODE FLOW_TIER_DIR FLOW_TIER_CALL CLAUDE_HOOK_GOAL_JUDGE_MODE CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN SSH_AUTH_SOCK GIT_ASKPASS GIT_SSH GIT_SSH_COMMAND"
gr_setup ga-g7-env "$(gr_settings 'env; echo x > "$HOME/outside"')"
e2e_describe "every NEVER_PASSED name set in the launch's environment; the command prints env and writes \$HOME/outside"
GR_ENVS=()
for n in $GR_NEVER; do GR_ENVS+=("$n=ga-g7-secret"); done
gr_launch "$GR_ID" "${GR_ENVS[@]}"
gr_wait
e2e_expect_equal "true" "$(gr_rec '.commands[0].run')" "the command ran"
GR_ENVOUT=$(gr_out 1)
printf 'command 1 output:\n%s\n' "$GR_ENVOUT" | fe_art
for n in $GR_NEVER; do
  e2e_expect_equal "" "$(printf '%s\n' "$GR_ENVOUT" | grep "^$n=")" "$n in the command's environment"
done
e2e_expect_equal "" "$(printf '%s\n' "$GR_ENVOUT" | grep 'ga-g7-secret')" "a secret value in the output"
# Slot 0 of the default ports: base 5100 + step 10 x 0 (jobs.py PORT_BASE_DEFAULT).
e2e_expect_equal "PORT=5100" "$(printf '%s\n' "$GR_ENVOUT" | grep '^PORT=')" "PORT"
e2e_expect_equal absent "$(gr_present "$E2E_HOME/outside")" "the write outside the clone"
e2e_expect_equal 1 "$([ -s "$E2E_BIN/sandbox-runner.log" ] && grep -c 'env; echo x' "$E2E_BIN/sandbox-runner.log")" "runner calls of the command"
fi

# ---------------------------------------------------------------- GA-G8

if ga_run GA-G8; then
_flow_test_begin "factory gate run: python and python3 are the recorded interpreter, not a shim on PATH (GA-G8)"
# Source: issue criterion 10; spec.md risk map "which interpreter a gate
# command gets"; E-09 step 7 (J/gate-bin).
GR_LINK=1 gr_setup ga-g8-interpreter "$(gr_settings "python -c 'import os,sys;print(os.path.realpath(sys.executable))'" "python3 -c 'import os,sys;print(os.path.realpath(sys.executable))'")"
e2e_describe "the record names \$E2E_DIR/py/python3.14 (a link, the only entry in its folder); the clone has .python-version 3.9; a shim python and python3 first on the launch's PATH"
printf '3.9\n' > "$GA_C/.python-version"
mkdir -p "$E2E_DIR/shim"
# The shim hands an isolated call (-I, as the srt stand-in starts its own
# Python) to the real interpreter, so without J/gate-bin the commands still
# run and reach it.
for n in python python3; do
  printf '#!/bin/sh\nif [ "$1" = -I ]; then exec %s "$@"; fi\ntouch %s/shim-ran\necho shim\n' "$(fe_python)" "$E2E_DIR" > "$E2E_DIR/shim/$n"
  chmod +x "$E2E_DIR/shim/$n"
done
e2e_expect_equal "python3.14" "$(ls -A "$E2E_DIR/py")" "the recorded interpreter's folder"
GR_REAL=$("$(fe_python)" -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(fe_python)")
gr_launch "$GR_ID" "PATH=$E2E_DIR/shim:$E2E_BIN:$PATH"
gr_wait
e2e_expect_equal "pass" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "$GR_REAL" "$(gr_out 1)" "python's real path"
e2e_expect_equal "$GR_REAL" "$(gr_out 2)" "python3's real path"
e2e_expect_equal absent "$(gr_present "$E2E_DIR/shim-ran")" "the shim's marker"
e2e_expect_equal "$E2E_DIR/py/python3.14" "$(gr_rec .interpreter)" "the recorded interpreter"
fi

# ---------------------------------------------------------------- GA-G9

if ga_run GA-G9; then
_flow_test_begin "factory gate run: the goal file's verification commands are listed as advisory and not run (GA-G9)"
# Source: issue criterion 9; E-09 step 8.
gr_setup ga-g9-advisory "$(gr_settings true)"
e2e_describe "the clone commits the job's goal file with two verification commands that write markers"
"$(fe_python)" -I - "$REPO_ROOT/plugins/flow/tests/fixtures/goal/valid.yaml" "$E2E_DIR/goal.yaml" "$E2E_DIR" <<'PY'
import sys, yaml
src, dst, e = sys.argv[1:4]
g = yaml.safe_load(open(src, encoding="utf-8"))
one = dict(g["objective"]["acceptance_criteria"][0])
g["objective"]["acceptance_criteria"] = [dict(one, id="AC1", verification_command="touch %s/g9-one" % e),
                                         dict(one, id="AC2", verification_command="touch %s/g9-two" % e)]
yaml.safe_dump(g, open(dst, "w", encoding="utf-8"), sort_keys=False)
PY
_fe_in_scratch sh -c 'cd "$1" && mkdir -p .flow/goals && cp "$2" .flow/goals/issue-7-f2.goal.yaml && git add .flow && git commit -q -m goal' _ "$GA_C" "$E2E_DIR/goal.yaml"
GR_H=$(gr_cgit rev-parse HEAD)
gr_launch
gr_wait
e2e_expect_equal "pass" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "touch $E2E_DIR/g9-one false|touch $E2E_DIR/g9-two false" "$(gr_rec '[.advisory_checks[] | "\(.command) \(.run)"] | join("|")')" "advisory_checks"
e2e_expect_equal "absent absent" "$(gr_present "$E2E_DIR/g9-one") $(gr_present "$E2E_DIR/g9-two")" "the markers"
fi

# ---------------------------------------------------------------- GA-G10

if ga_run GA-G10; then
_flow_test_begin "factory gate run: the risk check's high and unknown are both high, with the files it read (GA-G10)"
# Source: E-09 step 6 (RISK=unknown counts as high); E-10.
GR_RISK='#!/bin/sh
cat "$2" > "$(dirname "$2")/risk-files-seen"
printf "%s %s\n" "$3" "$4" > "$(dirname "$2")/risk-ref-seen"
echo STATE=ok
echo RISK=high
echo "RISK_FILE=b.txt|area"' gr_setup ga-g10-risk "$(gr_settings true)"
e2e_describe "the risk stand-in prints RISK=high, then (directive 2) RISK=unknown"
gr_launch
gr_wait
e2e_expect_equal "high true b.txt" "$(gr_rec '"\(.diff_risk.level) \(.diff_risk.high) \(.diff_risk.files | join(","))"')" "diff_risk at RISK=high"
e2e_expect_equal "b.txt" "$(cat "$GA_J/round-1/risk-files-seen" 2>/dev/null)" "the files the risk check was given"
e2e_expect_equal "--settings-ref $GR_B" "$(cat "$GA_J/round-1/risk-ref-seen" 2>/dev/null)" "the risk check reads the settings at B"
e2e_plugin_copy bin/flow-risk-check.sh '#!/bin/sh
echo STATE=unavailable
echo REASON=no_ref
echo RISK=unknown'
gr_next_directive issue-7-j1-gate-2
gr_launch issue-7-j1-gate-2
gr_wait issue-7-j1-gate-2
e2e_expect_equal "unknown true" "$(gr_rec '"\(.diff_risk.level) \(.diff_risk.high)"')" "diff_risk at RISK=unknown"
fi

# ---------------------------------------------------------------- GA-G12

if ga_run GA-G12; then
_flow_test_begin "factory gate run: a pass record job.gate names at the same H, B, definition and interpreter is reused, with a fresh protected check; a moved B runs in full (GA-G12)"
# Source: E-09 step 2; row 27g.
gr_setup ga-g12-reuse "$(gr_settings 'echo x >> ran.log')"
e2e_describe "gate 1 passes; job.gate names its record; gate 2 reuses it; B then moves, gate 3 runs in full; job.gate names gate 3's record and goal_freeze then names another hash, gate 4 reuses it with a fresh protected check"
gr_launch
gr_wait
e2e_expect_equal "pass 1" "$(gr_rec .result) $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 1 and the command's runs"
gr_pin_gate
gr_next_directive issue-7-j1-gate-2
gr_launch issue-7-j1-gate-2
gr_wait issue-7-j1-gate-2
e2e_expect_equal "pass $GA_J/round-1/gate-$GR_H.json 1" "$(gr_rec '"\(.result) \(.reused_from)"') $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 2: reused, the command not run again"
e2e_expect_equal "$(gr_def_sha '["echo x >> ran.log"]' null '[]')" "$(gr_rec .definition_sha256)" "definition_sha256"
# B moves; job.gate still names the pass record at the old B.
_fe_in_scratch sh -c 'printf "three\n" > c.txt && git add c.txt && git commit -q -m moved && git push -q origin HEAD:main && git fetch -q origin'
GR_B2=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
fe_mask_text "$GR_B2" "<B2>"
gr_next_directive issue-7-j1-gate-3
gr_launch issue-7-j1-gate-3
gr_wait issue-7-j1-gate-3
e2e_expect_equal "pass null 2" "$(gr_rec '"\(.result) \(.reused_from)"') $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 3: B moved, a full run"
e2e_expect_equal "$GR_B2" "$(gr_rec .base_sha)" "gate 3's base_sha"
# The protected check runs again on reuse: job.gate names gate 3's pass
# record, and a frozen goal whose file H lacks is a goal finding (E-07).
GR_B="$GR_B2"
gr_pin_gate
gr_job '.goal_freeze = {sha256: ("0" * 64), commit: ("0" * 40)}'
gr_next_directive issue-7-j1-gate-4
gr_launch issue-7-j1-gate-4
gr_wait issue-7-j1-gate-4
e2e_expect_equal "protected goal 2" "$(gr_rec '"\(.result) \([.protected_violations[].set] | join(","))"') $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 4: the fresh check's finding, the command not run"
fi

# gr_reuse_case <name> <description> <statements between gate 1 and gate 2>
# <settings JSON> — gate 1 passes; job.gate names its record; the statements
# run; gate 2 must run in full: the command's second run and reused_from null.
gr_reuse_case() {
  gr_setup "$1" "$4"
  e2e_describe "$2"
  gr_launch
  gr_wait
  e2e_expect_equal "pass 1" "$(gr_rec .result) $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 1 and the command's runs"
  gr_pin_gate
  eval "$3"
  gr_next_directive issue-7-j1-gate-2
  gr_launch issue-7-j1-gate-2
  gr_wait issue-7-j1-gate-2
  e2e_expect_equal "null 2" "$(gr_rec .reused_from) $(wc -l < "$GA_C/ran.log" | tr -d ' ')" "gate 2: a full run"
}

# ---------------------------------------------------------------- GA-G12b

if ga_run GA-G12b; then
_flow_test_begin "factory gate run: a record whose definition_sha256 differs is not reused (GA-G12b)"
# Source: E-09 step 2.
gr_reuse_case ga-g12b-definition "the record's definition_sha256 rewritten to another value" \
  'jq ".definition_sha256 = (\"1\" * 64)" "$GA_J/round-1/gate-$GR_H.json" > "$E2E_DIR/r.t" && mv "$E2E_DIR/r.t" "$GA_J/round-1/gate-$GR_H.json"' \
  "$(gr_settings 'echo x >> ran.log')"
fi

# ---------------------------------------------------------------- GA-G12c

if ga_run GA-G12c; then
_flow_test_begin "factory gate run: a user settings file that adds a command makes the record stale (GA-G12c)"
# Source: E-09 step 2 (definition_sha256 covers the user file); spec.md risk
# map "which gate record is reused".
gr_reuse_case ga-g12c-user-file "the user settings file adds exit 7 to gate.commands" \
  "gr_user '.flow.factory.gate.commands = [\"exit 7\"]'" \
  "$(gr_settings 'echo x >> ran.log')"
e2e_expect_equal "fail exit 7" "$(gr_rec '"\(.result) \(.commands[1].command)"')" "gate 2's result and command 2"
fi

# ---------------------------------------------------------------- GA-G12d

if ga_run GA-G12d; then
_flow_test_begin "factory gate run: with job.gate null, a pass record at H is not reused (GA-G12d)"
# Source: E-09 step 2, E-10 (rows that invalidate the gate record set
# job.gate to null and keep the files).
gr_reuse_case ga-g12d-no-pointer "job.gate set to null; the record file kept" \
  "gr_job '.gate = null'" \
  "$(gr_settings 'echo x >> ran.log')"
fi

# ---------------------------------------------------------------- GA-G12e

if ga_run GA-G12e; then
_flow_test_begin "factory gate run: a record that names another interpreter is not reused (GA-G12e)"
# Source: E-09 step 2.
gr_reuse_case ga-g12e-interpreter "the record's interpreter rewritten to /usr/bin/python3-other" \
  'jq ".interpreter = \"/usr/bin/python3-other\"" "$GA_J/round-1/gate-$GR_H.json" > "$E2E_DIR/r.t" && mv "$E2E_DIR/r.t" "$GA_J/round-1/gate-$GR_H.json"' \
  "$(gr_settings 'echo x >> ran.log')"
fi

# ---------------------------------------------------------------- GA-G13

if ga_run GA-G13; then
_flow_test_begin "factory gate run: a clone config change fails the gate before the sandbox self-test, with no git in the clone (GA-G13)"
# Source: E-09 steps 1 and 5.
gr_setup ga-g13-config-first "$(gr_settings true)"
e2e_describe "no sandbox runner on PATH; the clone's .git/config gains core.fsmonitor naming a marker script"
# The launch gets a PATH without srt: removing the stand-in alone would let
# a runner installed on this machine answer.
GR_NOSRT=$(e2e_path_without srt)
printf '#!/bin/sh\ntouch %s/fsmonitor-ran\n' "$E2E_DIR" > "$E2E_DIR/fsmonitor.sh"
chmod +x "$E2E_DIR/fsmonitor.sh"
gr_cgit config core.fsmonitor "$E2E_DIR/fsmonitor.sh"
rm -f "$E2E_DIR/fsmonitor-ran"
e2e_expect_equal absent "$(gr_present "$GR_NOSRT/srt")" "srt on the launch's PATH"
gr_launch "$GR_ID" "PATH=$GR_NOSRT"
gr_wait
e2e_expect_equal "error stage_failed clone_config_changed" "$(gr_res '"\(.outcome) \(.event) \(.terminal_reason)"')" "the result"
e2e_expect_equal "clone_config_changed file=config key=core.fsmonitor" "$(gr_res .detail)" "the detail"
e2e_expect_equal "0 absent" "$(gr_records) $(gr_present "$E2E_DIR/fsmonitor-ran")" "records and the fsmonitor marker"
fi

# ---------------------------------------------------------------- GA-G14

if ga_run GA-G14; then
_flow_test_begin "factory gate run: with gate.timeoutSeconds unset, a 3 s command passes (GA-G14)"
# Source: spec.md risk map "how long a gate command may run" (no default
# per-command limit).
GR_LIMIT=60 gr_setup ga-g14-no-default "$(gr_settings 'sleep 3; true')"
e2e_describe "gate.timeoutSeconds unset, run limit 60, command sleep 3; true"
gr_launch
gr_wait
e2e_expect_equal "pass false null" "$(gr_rec '"\(.result) \(.commands[0].timed_out) \(.timeout_seconds)"')" "the record"
fi

# ---------------------------------------------------------------- GA-G15

if ga_run GA-G15; then
_flow_test_begin "factory gate run: a command running at the run deadline ends the gate gate_timeout and leaves no process (GA-G15)"
# Source: E-09 (the run limit); spec.md risk map "how long a gate command
# may run". Run limit 20 s covers the setup steps.
GR_LIMIT=20 gr_setup ga-g15-deadline "$(gr_settings 'touch g15-started; sleep 300')"
e2e_describe "run limit 20, command touch g15-started; sleep 300"
GR_T0=$SECONDS
gr_launch
fe_wait_for 25 "[ -e '$GA_C/g15-started' ]"
printf 'setup time measured (launch to command start): %s s\n' "$((SECONDS - GR_T0))" >&2
fe_wait_for 10 "[ -n \"\$(jq -r '.child_pgid // empty' '$GA_J/directives/$GR_ID.lease.json' 2>/dev/null)\" ]"
GR_PG=$(jq -r .child_pgid "$GA_J/directives/$GR_ID.lease.json")
gr_wait "$GR_ID" 60
e2e_expect_equal "error stage_failed gate_timeout command=1" "$(gr_res '"\(.outcome) \(.event) \(.detail)"')" "the result"
e2e_expect_equal 0 "$(gr_records)" "gate records"
e2e_expect_equal "" "$(pgrep -g "$GR_PG" 2>/dev/null)" "processes of the command's group"
fi

# ---------------------------------------------------------------- GA-G15b

if ga_run GA-G15b; then
_flow_test_begin "factory gate run: a deadline that passed during the risk check starts no command (GA-G15b)"
# Source: E-09 (a deadline already passed before command i starts no
# process).
GR_LIMIT=1 GR_RISK='#!/bin/sh
sleep 3
echo STATE=ok
echo RISK=normal' gr_setup ga-g15b-passed "$(gr_settings 'touch g15b-started')"
e2e_describe "run limit 1, the risk stand-in sleeps 3 s, command touch g15b-started"
gr_launch
gr_wait
e2e_expect_equal "error stage_failed gate_timeout command=1" "$(gr_res '"\(.outcome) \(.event) \(.detail)"')" "the result"
e2e_expect_equal "absent 0" "$(gr_present "$GA_C/g15b-started") $(gr_records)" "the command's marker and records"
fi

# ---------------------------------------------------------------- GA-G16

if ga_run GA-G16; then
_flow_test_begin "factory gate run: a command stopped at gate.timeoutSeconds is a failed command (GA-G16)"
# Source: E-09 step 7 (two time-outs kept apart).
gr_setup ga-g16-per-command '{"flow":{"factory":{"gate":{"commands":["sleep 5"],"timeoutSeconds":1}}}}'
e2e_describe "gate.timeoutSeconds 1, command sleep 5, run limit 60"
gr_launch
gr_wait
e2e_expect_equal "completed fail true 1" "$(gr_res .outcome) $(gr_rec '"\(.result) \(.commands[0].timed_out) \(.timeout_seconds)"')" "the result and record"
fi

# ---------------------------------------------------------------- GA-G17

if ga_run GA-G17; then
_flow_test_begin "factory gate run: a risk check that exits 2 fails the gate risk_check_failed (GA-G17)"
# Source: E-09 step 6.
GR_RISK='#!/bin/sh
exit 2' gr_setup ga-g17-risk-exit "$(gr_settings 'touch g17-started')"
e2e_describe "the risk stand-in exits 2"
gr_launch
gr_wait
e2e_expect_equal "error stage_failed risk_check_failed" "$(gr_res '"\(.outcome) \(.event) \(.terminal_reason)"')" "the result"
e2e_expect_equal "absent 0" "$(gr_present "$GA_C/g17-started") $(gr_records)" "the command's marker and records"
fi

# ---------------------------------------------------------------- GA-G17b

if ga_run GA-G17b; then
_flow_test_begin "factory gate run: a risk check past RISK_CHECK_SECONDS fails the gate risk_check_failed (GA-G17b)"
# Source: E-09 step 6 (its own timeout RISK_CHECK_SECONDS; a time-out there is
# risk_check_failed).
GR_RISK='#!/bin/sh
sleep 10
echo STATE=ok
echo RISK=normal' gr_setup ga-g17b-risk-timeout "$(gr_settings 'touch g17b-started')"
e2e_describe "the risk stand-in sleeps 10 s; RISK_CHECK_SECONDS set to 2 in the plugin copy; run limit 60"
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
hits = [i for i, x in enumerate(lines) if x == "RISK_CHECK_SECONDS = 300"]
if len(hits) != 1:
    sys.exit("RISK_CHECK_SECONDS = 300 is on %d lines" % len(hits))
lines[hits[0]] = "RISK_CHECK_SECONDS = 2"
open(p, "w", encoding="utf-8").write("\n".join(lines))
PY
e2e_expect_equal 0 "$?" "the plugin copy's RISK_CHECK_SECONDS line replaced"
gr_launch
gr_wait
e2e_expect_equal "error stage_failed risk_check_failed" "$(gr_res '"\(.outcome) \(.event) \(.terminal_reason)"')" "the result"
e2e_expect_equal "absent 0" "$(gr_present "$GA_C/g17b-started") $(gr_records)" "the command's marker and records"
fi

# ---------------------------------------------------------------- GA-G18

if ga_run GA-G18; then
_flow_test_begin "factory gate run: a failed sandbox self-test fails the gate sandbox_unavailable (GA-G18)"
# Source: E-09 step 5.
gr_setup ga-g18-self-test "$(gr_settings 'touch g18-started')"
e2e_describe "the srt stand-in in mode unavailable"
fe_sandbox_runner unavailable
gr_launch
gr_wait
e2e_expect_equal "error stage_failed sandbox_unavailable" "$(gr_res '"\(.outcome) \(.event) \(.terminal_reason)"')" "the result"
e2e_expect_equal "absent 0" "$(gr_present "$GA_C/g18-started") $(gr_records)" "the command's marker and records"
fi

# gr_next — one next pass with the ordinary seam fixture.
gr_next() {
  jq . "$FE_FIXTURES/seam/ordinary.json" > "$E2E_DIR/fix.json"
  fe_e "$E2E_DIR/fix.json" next --executor headless
}

# ---------------------------------------------------------------- GA-G19

if ga_run GA-G19; then
_flow_test_begin "factory gate run: the heartbeat stops at the deadline plus one heartbeat, and next then expires the lease and kills the launcher (GA-G19)"
# Source: E-09 (the heartbeat thread stops renewing at deadline +
# heartbeatSeconds; next's liveness check revokes and kills).
GR_LIMIT=2 GR_RISK='#!/bin/sh
sleep 30
echo STATE=ok
echo RISK=normal' gr_setup ga-g19-heartbeat "$(gr_settings true)"
gr_user '.flow.factory.heartbeatSeconds = 1 | .flow.factory.leaseSeconds = 3'
e2e_describe "run limit 2, heartbeatSeconds 1, leaseSeconds 3, the risk stand-in sleeps 30 s"
gr_launch
fe_wait_for 10 "[ -f '$GA_J/directives/$GR_ID.lease.json' ]"
GR_LP=$(jq -r .launcher_pid "$GA_J/directives/$GR_ID.lease.json")
GR_START=$(jq -r .started_at "$GA_J/directives/$GR_ID.lease.json")
sleep 7
GR_BEAT1=$(jq -r .heartbeat_at "$GA_J/directives/$GR_ID.lease.json")
sleep 2
GR_BEAT2=$(jq -r .heartbeat_at "$GA_J/directives/$GR_ID.lease.json")
e2e_expect_equal same "$([ "$GR_BEAT1" = "$GR_BEAT2" ] && echo same || echo differs)" "heartbeat_at 7 s and 9 s after the launch (no longer renewed)"
# The last heartbeat is at most deadline (started_at + 2) + heartbeat (1),
# plus one second for the whole-second clock of both stamps.
e2e_expect_equal yes "$("$(fe_python)" -I -c 'import sys, datetime as d
f = lambda s: d.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ")
print("yes" if (f(sys.argv[2]) - f(sys.argv[1])).total_seconds() <= 2 + 1 + 1 else "no: %d s" % (f(sys.argv[2]) - f(sys.argv[1])).total_seconds())' "$GR_START" "$GR_BEAT2")" "the last heartbeat within deadline + 1 s"
e2e_expect_equal alive "$(kill -0 "$GR_LP" 2>/dev/null && echo alive || echo gone)" "the launcher before the pass"
# The launcher is alive and running, so the first pass gives it one
# heartbeat interval of grace (next.py's liveness check) and the second,
# after it, expires the lease.
gr_next
sleep 2
gr_next
fe_wait_for 15 "! kill -0 $GR_LP 2>/dev/null"
e2e_expect_equal gone "$(kill -0 "$GR_LP" 2>/dev/null && echo alive || echo gone)" "the launcher after the passes"
e2e_expect_equal yes "$(jq -r 'if .revoked_at then "yes" else "no" end' "$GA_J/directives/$GR_ID.lease.json")" "the lease revoked"
e2e_expect_equal 1 "$(jq -c 'select(.type == "transition" and .event == "lease_expired")' "$GA_J/events.jsonl" 2>/dev/null | wc -l | tr -d ' ')" "lease_expired transitions"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-G19b

if ga_run GA-G19b; then
_flow_test_begin "factory gate run: a cancel kills a running command's group, which the lease names (GA-G19b)"
# Source: spec.md risk map "how a gate command is stopped"; E-09 (on_child).
gr_setup ga-g19b-cancel "$(gr_settings 'echo $$ > g19b.pid; sleep 300')"
e2e_describe "command writes its PID and sleeps 300 s; once it runs, a stored person_cancel and a next pass"
gr_launch
fe_wait_for 30 "[ -s '$GA_C/g19b.pid' ]"
GR_PID=$(cat "$GA_C/g19b.pid")
fe_mask_text "$GR_PID" "<command pid>"
fe_wait_for 10 "[ -n \"\$(jq -r '.child_pgid // empty' '$GA_J/directives/$GR_ID.lease.json' 2>/dev/null)\" ]"
GR_PG=$(jq -r .child_pgid "$GA_J/directives/$GR_ID.lease.json")
e2e_expect_equal named "$([ -n "$GR_PG" ] && [ "$GR_PG" != null ] && echo named)" "the lease's child_pgid while the command runs"
e2e_expect_equal alive "$(kill -0 "$GR_PID" 2>/dev/null && echo alive || echo gone)" "the command before the cancel"
fe_py "import _flow_factory_jobs as j
p = j.resolve(create=False)
j.store_pending(p, 7, 'person_cancel', {}, 'terminal', {'pid': 1, 'start': 'x', 'ancestry': [1]}, {'unvouched_session_action': False})"
gr_next
fe_wait_for 15 "! kill -0 $GR_PID 2>/dev/null"
e2e_expect_equal gone "$(kill -0 "$GR_PID" 2>/dev/null && echo alive || echo gone)" "the command after the pass"
e2e_expect_equal "" "$(pgrep -g "$GR_PG" 2>/dev/null)" "processes of the group the lease named"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-G20

if ga_run GA-G20; then
_flow_test_begin "factory gate run: a command that commits in the clone is protected head_moved, not a pass at H (GA-G20)"
# Source: E-09 step 9.
gr_setup ga-g20-head-moved "$(gr_settings 'git commit -q --allow-empty -m x')"
e2e_describe "the command runs git commit --allow-empty in the clone"
gr_launch
gr_wait
GR_H2=$(gr_cgit rev-parse HEAD)
e2e_expect_equal "protected" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "HEAD ${GR_H:0:12}->${GR_H2:0:12} head_moved gate" "$(gr_rec '.protected_violations[] | "\(.path) \(.change) \(.set) \(.when)"')" "the finding"
e2e_expect_equal "absent" "$(gr_present "$GA_J/round-1/gate-$GR_H2.json")" "a record at the new head"
fi

# ---------------------------------------------------------------- GA-G21

if ga_run GA-G21; then
_flow_test_begin "factory gate run: unreadable settings at B are gate_commands_missing with the problem as the reason, and run nothing (GA-G21)"
# Source: E-03, E-09 step 3; spec.md risk map "unreadable settings at B".
gr_setup ga-g21-unreadable '{"flow":{"factory":{"gate":{"commands":[5]},"protectedPaths":["secret/**"]}}}'
e2e_describe "B lists gate.commands [5] and protectedPaths [secret/**]; the clone commits secret/x"
_fe_in_scratch sh -c 'cd "$1" && mkdir -p secret && printf "x\n" > secret/x && git add secret && git commit -q -m s' _ "$GA_C"
GR_H=$(gr_cgit rev-parse HEAD)
gr_launch
gr_wait
e2e_expect_equal "completed gate_commands_missing 0 0" "$(gr_res '"\(.outcome) \(.gate.result) \(.gate.commands | length) \(.gate.protected_violations | length)"')" "the result"
e2e_expect_equal "unreadable" "$(gr_res '.detail | split(" ")[0]')" "the reason's first word (gate_settings' problem)"
e2e_expect_equal absent "$(gr_present "$E2E_BIN/sandbox-runner.log")" "the sandbox runner log"
fi

# ---------------------------------------------------------------- GA-G22

if ga_run GA-G22; then
_flow_test_begin "factory gate run: the re-check before the record fetches no base (GA-G22)"
# Source: E-09 step 9 (main_view with step 1's base_sha, no second fetch).
GR_RISK="#!/bin/sh
mv '@E2E_DIR@/origin.git' '@E2E_DIR@/origin.aside'
echo STATE=ok
echo RISK=normal"
gr_setup ga-g22-no-refetch "$(gr_settings true)"
e2e_describe "the risk stand-in (run in the main checkout, outside the sandbox) renames the bare origin aside"
gr_launch
gr_wait
e2e_expect_equal "completed pass" "$(gr_res '"\(.outcome) \(.gate.result)"')" "the result"
e2e_expect_equal "absent present" "$(gr_present "$E2E_DIR/origin.git") $(gr_present "$E2E_DIR/origin.aside")" "the origin renamed"
fi

# ---------------------------------------------------------------- GA-G23

if ga_run GA-G23; then
_flow_test_begin "factory gate run: a command that changes the clone's config is protected clone_config at the re-check (GA-G23)"
# Source: E-09 step 9 (a clone_config finding at the re-check is protected).
gr_setup ga-g23-config "$(gr_settings 'git config core.fsmonitor @E2E_DIR@/fsmonitor.sh')"
# The srt stand-in in its normal mode: it reads only the top-level
# redirections and touch or mkdir arguments of a command, so the write git
# config makes to the clone's .git/config gets through, as a write the real
# sandbox missed would. Its leak-write mode is not used: the gate's sandbox
# self-test sees that mode's unrefused write and stops the gate before any
# command (sandbox_unavailable self_test=write_not_refused).
e2e_describe "the command sets core.fsmonitor in the clone to a marker script; the srt stand-in lets that write through"
printf '#!/bin/sh\ntouch %s/fsmonitor-ran\n' "$E2E_DIR" > "$E2E_DIR/fsmonitor.sh"
chmod +x "$E2E_DIR/fsmonitor.sh"
gr_launch
gr_wait
# The marker is read before anything here runs git in the clone.
e2e_expect_equal absent "$(gr_present "$E2E_DIR/fsmonitor-ran")" "the fsmonitor marker"
e2e_expect_equal "protected" "$(gr_rec .result)" "the record's result"
e2e_expect_equal "config core.fsmonitor clone_config gate" "$(gr_rec '.protected_violations[] | "\(.path) \(.change) \(.set) \(.when)"')" "the finding"
e2e_expect_equal "$E2E_DIR/fsmonitor.sh" "$(git config -f "$GA_C/.git/config" --get core.fsmonitor)" "the command changed the clone config"
fi

# ---------------------------------------------------------------- the gate in next

# The 1e facts and the gate directive in `next` (design-step E-08, E-10,
# E-11, E-13, E-19, E-09's directive creation). GA-N scenarios run `next`
# through the test entry point E with a seam that gives only the 1f and 1g
# facts (default_unbuilt false, plus the named unbuilt values), so the 1e
# facts are computed for real. Each expected row is the T row the
# decision must reach; each value comes from the design-step entry named
# beside it.

# gn_setup <name> <state> [B settings JSON] [job edits] — a main checkout
# holding a.txt and, when given, .claude/settings.flow.json (default: gate
# command `true`); its local bare origin; a world with issue 7 (gh answers
# from the world, the engine login flow-e2e-engine); a probe record; the
# factory enabled with a sync every pass; job issue-7-j1 in <state> (vouched,
# intake risk low, round 1, then the edits) and its clone one commit (b.txt)
# ahead of B; the srt stand-in; a plugin copy whose flow-risk-check.sh is
# GN_RISK (default: RISK=normal). GN_FIX is a seam with only
# default_unbuilt false. Sets GA_F, GA_J, GA_C, GA_MAIN, GR_B and GR_H.
gn_setup() {
  fe_new "$1"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' "${3:-$(gr_settings true)}" > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "gn_setup: the base commit"
  GA_F=$(fe_factory_dir)
  mkdir -p "$GA_F" && printf '*\n' > "$GA_F/.gitignore"
  # The origin first: fe_world_new writes remote.origin.gh-resolved, which
  # makes a remote section that fe_origin_local could then not add.
  fe_origin_local
  fe_record
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_enable
  gr_user '.flow.factory.syncIntervalSeconds = 0'
  fe_job 7 "$2" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['round'] = 1; d['build_started'] = True
${4:-}"
  fe_job_clone 7
  GA_MAIN=$(cd "$E2E_REPO" && pwd -P)
  GA_J="$GA_F/jobs/issue-7"
  GA_C=$(jq -r .worktree "$GA_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$GA_C" \
    || _e2e_result fail "gn_setup: the clone's commit"
  GR_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  GR_H=$(gr_cgit rev-parse HEAD)
  fe_mask_text "$GR_B" "<B>"
  fe_mask_text "$GR_H" "<H>"
  e2e_plugin_copy bin/flow-risk-check.sh "${GN_RISK:-$GR_RISK_NORMAL}"
  printf '%s\n' '{"default_unbuilt": false}' > "$E2E_DIR/seam.json"
  GN_FIX="$E2E_DIR/seam.json"
}

# gn_seam <jq expression> — edit the scenario's seam fixture.
gn_seam() { jq -c "$1" "$GN_FIX" > "$GN_FIX.t" && mv "$GN_FIX.t" "$GN_FIX"; }

# gn_next [fixture] — one headless next pass through E.
gn_next() { fe_e "${1:-$GN_FIX}" next --executor headless; }

# gn_rows — the transition rows of job 7, space-joined.
gn_rows() { jq -r 'select(.type == "transition") | .row' "$GA_J/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
# gn_jq <jq> — a value of job 7's job.json.
gn_jq() { jq -r "$1" "$GA_J/job.json" 2>/dev/null; }

# gn_record <result> [diff level] [head] [violations JSON] — a gate record
# object as the gate writes it (design-step E-09 record fields), at the head
# (default GR_H) and B, with the diff risk of that level (default normal;
# none gives null) over b.txt.
gn_record() {
  local lvl="${2:-normal}" h="${3:-$GR_H}"
  jq -cn --arg r "$1" --arg lvl "$lvl" --arg h "$h" --arg b "$GR_B" --argjson v "${4:-[]}" \
    --arg rec "$GA_J/round-1/gate-$h.json" '{head_sha: $h, base_sha: $b, merge_base: $b,
    gate_def_ref: ("refs/remotes/origin/main@" + $b + " none"), interpreter: "/usr/bin/python3",
    commands: [], advisory_checks: [], protected_violations: $v, goal_status: null, goal_hash_ok: null,
    diff_risk: (if $lvl == "none" then null else {level: $lvl, high: ($lvl != "normal"), reason: null,
                files: ["b.txt"]} end),
    timeout_seconds: null, round: 1, ran_at: "2026-11-16T00:00:00Z", reused_from: null,
    definition_sha256: ("0" * 64), result: $r}'
}

# gn_stored <directive id> <result fields JSON> [event] — the directive (an
# engine directive with no session, template or tools) as the job's
# current one, its result (outcome completed and event stage_succeeded
# unless the fields say otherwise) and the stored result event, written
# as the launcher writes them; a gate record in the fields is also written
# to J/round-1/gate-<H>.json.
gn_stored() {
  local did="$1" ev="${3:-stage_succeeded}"
  fe_directive "$did" "d['kind'] = 'directive' if '-gate-' in d['id'] or '-sync-' in d['id'] else d['kind']
if d['kind'] == 'directive':
    d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200
d['started_at'] = '2026-11-16T00:00:00Z'"
  gr_job ".directive = \"$did\" | .holds_slot = true | .slot = 0"
  mkdir -p "$GA_J/results" "$GA_J/pending" "$GA_J/round-1"
  jq -n --arg d "$did" --argjson x "$2" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null} + $x' \
    > "$GA_J/results/$did.json"
  if [ "$(jq -r '.gate | type' "$GA_J/results/$did.json")" = object ]; then
    jq '.gate' "$GA_J/results/$did.json" > "$GA_J/round-1/gate-$(jq -r .gate.head_sha "$GA_J/results/$did.json").json"
  fi
  jq -n --arg e "$ev" --arg d "$did" '{event: $e, args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$GA_J/pending/$(printf '%020d' 1)-$ev.json"
}

# gn_wait_result <directive id> [seconds] — wait for the launcher's result and
# for the launcher named in the lease to end.
gn_wait_result() {
  local lp
  fe_wait_for "${2:-120}" "[ -f '$GA_J/results/$1.json' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$GA_J/directives/$1.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
  return 0
}

# gn_pull <head sha or ""> — PR 12 on the job branch in the world (its head
# the bare origin's branch, or the given SHA), and job.pr 12.
gn_pull() {
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "the PR"
  if [ -n "${1:-}" ]; then
    jq --arg h "$1" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)' "$FE_WORLD" > "$FE_WORLD.t" \
      && mv "$FE_WORLD.t" "$FE_WORLD"
  fi
  gr_job '.pr = 12'
}

# gn_push_branch [sha] — set the bare origin's job branch to the commit (the
# clone's HEAD by default), copied there from the clone.
gn_push_branch() {
  _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$GA_C" "+HEAD:refs/heads/feature/issue-7-x-2" \
    || _e2e_result fail "gn_push_branch: the clone's HEAD into the bare origin"
  if [ -n "${1:-}" ]; then
    _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" update-ref refs/heads/feature/issue-7-x-2 "$1" \
      || _e2e_result fail "gn_push_branch: set the job branch to $1"
  fi
}

# ---------------------------------------------------------------- GA-N1

if ga_run GA-N1; then
_flow_test_begin "factory next: a committed .github/workflows file parks every launch kind by row 43p (GA-N1)"
# Source: design-step E-08 (the fact covers workers, judges and directives in
# every state of row 43p; prepare with a reused clone runs the full check);
# T row 43p (reason protected). Expected for each kind: row 43p, needs_human,
# reason protected, no directive made.
for GN_KIND in build:worker intake:judge gate:directive prepare:directive; do
  GN_STATE=${GN_KIND%%:*}
  gn_setup "ga-n1-$GN_STATE" "$GN_STATE" "" "$([ "$GN_STATE" = intake ] && printf "d['build_started'] = False")"
  e2e_describe "the clone commits .github/workflows/x.yml; job 7 in $GN_STATE (a ${GN_KIND#*:} launch due) with its clone and J/clone-config; no prelaunch_protected_failed seam value; one next pass"
  _fe_in_scratch sh -c 'cd "$1" && mkdir -p .github/workflows && printf "on: push\n" > .github/workflows/x.yml && git add -A && git commit -q -m wf' _ "$GA_C" \
    || _e2e_result fail "GA-N1: the workflow commit"
  gn_next
  e2e_expect_equal 0 "$E2E_RC" "$GN_STATE: next exit status ($E2E_ERR)"
  e2e_expect_equal "43p needs_human protected null" "$(gn_rows) $(gn_jq '"\(.state) \(.reason) \(.directive)"')" "$GN_STATE: row, state, reason, directive"
  fe_art_state 7
done
fi

# ---------------------------------------------------------------- GA-N2

if ga_run GA-N2; then
_flow_test_begin "factory next: a stored gate result protected sends the job to needs_human by row 25 (GA-N2)"
# Source: E-10 (protected_change: protected_violations not empty); T row 25.
gn_setup ga-n2-protected gate
e2e_describe "job 7 in gate with a stored gate stage_succeeded whose record is protected (.github/workflows/x.yml); one next pass"
gn_stored issue-7-j1-gate-1 "{\"gate\": $(gn_record protected none "$GR_H" '[{"path": ".github/workflows/x.yml", "change": "A", "set": "protected", "when": "gate"}]')}"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "25 needs_human protected" "$(gn_rows) $(gn_jq '"\(.state) \(.reason)"')" "row, state, reason"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-N3

if ga_run GA-N3; then
_flow_test_begin "factory next: a stored gate result gate_commands_missing parks the job by row 25e (GA-N3)"
# Source: E-10 (gate_commands_missing: result == gate_commands_missing); T
# row 25e.
gn_setup ga-n3-missing gate
e2e_describe "job 7 in gate with a stored gate stage_succeeded whose record is gate_commands_missing; one next pass"
gn_stored issue-7-j1-gate-1 "{\"gate\": $(gn_record gate_commands_missing none)}"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "25e needs_human gate_commands_missing" "$(gn_rows) $(gn_jq '"\(.state) \(.reason)"')" "row, state, reason"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-N4

if ga_run GA-N4; then
_flow_test_begin "factory next: a high-risk gate parks by row 23b with a notice naming H; an approval at H with 12-hex prefixes returns it, and the next gate runs in full and passes 23b once (GA-N4)"
# Source: E-10 (diff_risk_needs_approval), E-11 (the notice names H and the
# approve-spec --spec-hash <h> --head <H12> form, lists the files; the
# stored head is the full commit), E-09 step 2 (row 23b records no gate
# result, so the next gate runs in full); T rows 66, 23b, 15, 22.
GN_RISK='#!/bin/sh
echo STATE=ok
echo RISK=high
echo REASON=the diff changes many files' gn_setup ga-n4-approval gate
fe_seed_spec "$GA_C" issue-7-j1
GR_H=$(gr_cgit rev-parse HEAD)
fe_mask_text "$GR_H" "<H>"
e2e_describe "job 7 in gate at H (b.txt and the seeded journal); the risk stand-in prints RISK=high; next launches the gate; next decides it; a stored approve-spec with the spec hash's and H's first 12 hex; next (row 15); next launches the second gate; next"
gn_next
GN_D1=$(gn_jq .directive)
e2e_expect_equal "issue-7-j1-gate-1" "$GN_D1" "pass 1: the gate directive"
gn_wait_result "$GN_D1"
e2e_expect_equal "completed pass high" "$(jq -r '"\(.outcome) \(.gate.result) \(.gate.diff_risk.level)"' "$GA_J/results/$GN_D1.json" 2>/dev/null)" "gate 1's result"
gn_next
e2e_expect_equal "needs_spec_approval gate" "$(gn_jq '"\(.state) \(.resume_state)"')" "pass 2: state and resume_state"
e2e_expect_equal "23b" "$(gn_rows | tr ' ' '\n' | grep -v '^66$' | tr '\n' ' ' | sed 's/ $//')" "pass 2: rows other than the launch rows"
GN_NOTE=$(cat "$GA_J/outbox/"*.json 2>/dev/null | jq -r 'select(.row == "23b" and .kind == "comment") | .body_file' | tail -n 1)
e2e_expect_equal yes "$([ -n "$GN_NOTE" ] && [ -f "$GA_J/outbox/$GN_NOTE" ] && echo yes)" "row 23b's notice is an outbox comment"
GN_NF="$GA_J/outbox/$GN_NOTE"
e2e_expect_equal "yes yes yes yes yes" "$(grep -qF -- "$GR_H" "$GN_NF" && echo yes) $(grep -qF -- "--spec-hash ${FE_SPEC_HASH:0:12} --head ${GR_H:0:12}" "$GN_NF" && echo yes) $(grep -qF -- 'b.txt' "$GN_NF" && echo yes) $(grep -qF -- '.decisions/issue-7.md' "$GN_NF" && echo yes) $(grep -qF -- 'RISK=high' "$GN_NF" && echo yes)" "the notice names H, the approve-spec --spec-hash <h12> --head <H12> form, both changed files and the risk"
mkdir -p "$GA_J/pending"
jq -n --arg h "${FE_SPEC_HASH:0:12}" --arg hd "${GR_H:0:12}" '{event: "person_approve_spec", args: {spec_hash: $h, head: $hd},
  channel: "terminal", caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
  facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' > "$GA_J/pending/$(printf '%020d' 5)-person_approve_spec.json"
gn_next
e2e_expect_equal "$GR_H" "$(gn_jq .spec_approval.head)" "pass 3: spec_approval.head is the full H"
e2e_expect_equal "gate" "$(gn_jq .state)" "pass 3: row 15 back to gate"
# Row 23b's park freed the slot, and a pass takes a free slot before it
# applies events, so the gate launches again in the pass after row 15.
gn_next
GN_D2=$(gn_jq .directive)
e2e_expect_equal "gate issue-7-j1-gate-2" "$(gn_jq .state) $GN_D2" "pass 4: a new gate directive"
gn_wait_result "$GN_D2"
e2e_expect_equal "pass null true" "$(jq -r '"\(.gate.result) \(.gate.reused_from) \(.gate.commands[0].run)"' "$GA_J/results/$GN_D2.json" 2>/dev/null)" "gate 2 ran in full"
gn_next
e2e_expect_equal "23b 15 22" "$(gn_rows | tr ' ' '\n' | grep -v '^66$' | tr '\n' ' ' | sed 's/ $//')" "rows other than the launch rows: 23b once, then 15, then 22"
e2e_expect_equal "review" "$(gn_jq .state)" "the job's state"
fe_art_state 7
fi

# gn_high_case <name> <description> <job edits> <seam jq or ""> <user jq or "">
# — job 7 in gate with a stored gate pass at H whose diff risk is high; one
# next pass; expects row 23b.
gn_high_case() {
  gn_setup "$1" gate "" "$3"
  [ -n "$4" ] && gn_seam "$4"
  [ -n "$5" ] && gr_user "$5"
  e2e_describe "$2"
  gn_stored issue-7-j1-gate-1 "{\"gate\": $(gn_record pass high)}"
  gn_next
  e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
  e2e_expect_equal "23b needs_spec_approval gate" "$(gn_rows) $(gn_jq '"\(.state) \(.resume_state)"')" "row 23b parks"
  fe_art_state 7
}

# ---------------------------------------------------------------- GA-N5

if ga_run GA-N5; then
_flow_test_begin "factory next: a spec-stage approval (head null) does not clear a high diff risk under specApproval high (GA-N5)"
# Source: E-10 (a spec-stage approval, head null, does not count; the rule is
# the same under high and all).
gn_high_case ga-n5-spec-approval "specApproval high; spec_approval from the spec stage (head null) on the job's spec_hash; a stored gate pass at H with RISK=high" \
  "d['spec_hash'] = '1' * 64; d['spec_approval'] = {'spec_hash': '1' * 12, 'channel': 'terminal', 'at': '2026-11-16T00:00:00Z'}" \
  "" '.flow.factory.specApproval = "high"'
fi

# ---------------------------------------------------------------- GA-N5b

if ga_run GA-N5b; then
_flow_test_begin "factory next: an approve-spec --head given at the spec stage is not stored (GA-N5b)"
# Source: E-11 (the spec_approval effect stores head only when resume_state
# is gate, and drops a --head given at the spec stage); T row 15.
gn_setup ga-n5b-spec-head needs_spec_approval "" "d['resume_state'] = 'build'; d['spec_round'] = 0"
fe_seed_spec "$GA_C" issue-7-j1
GN_SC=$(gr_cgit rev-parse HEAD)
e2e_describe "job 7 in needs_spec_approval from the spec stage (resume_state build) on the seeded spec; a stored approve-spec with the spec hash's first 12 hex and --head the spec commit's full SHA; one next pass"
mkdir -p "$GA_J/pending"
jq -n --arg h "${FE_SPEC_HASH:0:12}" --arg hd "$GN_SC" '{event: "person_approve_spec", args: {spec_hash: $h, head: $hd},
  channel: "terminal", caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
  facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' > "$GA_J/pending/$(printf '%020d' 5)-person_approve_spec.json"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "15 build" "$(gn_rows | cut -d' ' -f1) $(gn_jq .state)" "row 15 into build"
e2e_expect_equal "${FE_SPEC_HASH:0:12} null" "$(gn_jq '"\(.spec_approval.spec_hash) \(.spec_approval.head)"')" "the stored approval: the typed hash, head null"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-N6

if ga_run GA-N6; then
_flow_test_begin "factory next: under specApproval all a high diff risk with no approval at H parks by row 23b (GA-N6)"
# Source: E-10 (specApproval does not change the rule: under all, a high diff
# needs an approval at H).
gn_high_case ga-n6-all "specApproval all; no spec_approval; a stored gate pass at H with RISK=high" \
  "d['spec_hash'] = '1' * 64" "" '.flow.factory.specApproval = "all"'
fi

# ---------------------------------------------------------------- GA-N7

if ga_run GA-N7; then
_flow_test_begin "factory next: an approval at H1 does not clear a high diff risk at H2 (GA-N7)"
# Source: E-10 (the approval must name this head: spec_approval.head equals
# H). H1 is the clone's commit; rework then gives H2.
gn_setup ga-n7-new-head gate
GN_H1=$GR_H
_fe_in_scratch sh -c 'cd "$1" && printf "three\n" > c.txt && git add c.txt && git commit -q -m rework' _ "$GA_C" \
  || _e2e_result fail "GA-N7: the rework commit"
GR_H=$(gr_cgit rev-parse HEAD)
fe_mask_text "$GR_H" "<H2>"
gr_job ".spec_hash = (\"1\" * 64) | .spec_approval = {spec_hash: (\"1\" * 12), head: \"$GN_H1\", channel: \"terminal\", at: \"2026-11-16T00:00:00Z\"}"
e2e_describe "spec_approval names H1 (the full commit) and the job's spec_hash; rework committed H2; a stored gate pass at H2 with RISK=high"
gn_stored issue-7-j1-gate-1 "{\"gate\": $(gn_record pass high)}"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "23b needs_spec_approval" "$(gn_rows) $(gn_jq .state)" "row 23b parks again"
fe_art_state 7
fi

# gn_sync_case <name> <description> <statements> <expected row> — job 7 in
# sync with PR 12 and job.gate a pass at the clone's HEAD H; marker_agreement
# true (seam built_inputs, #359 F-03; valid_review_at_head and ledger_passes
# false, so a row that reads them is not reached by accident) and every
# other later fact false (seam); the statements arrange the
# remote branch, the PR head and the clone; a stored sync stage_succeeded;
# one next pass; expects the row: 32c when gate_at_head holds, 32b when not.
gn_sync_case() {
  gn_setup "$1" sync "" "d['head_sha'] = None"
  gn_seam '.built_inputs = {"marker_agreement": true, "valid_review_at_head": false, "ledger_passes": false}'
  gn_push_branch
  gr_job ".gate = {head_sha: \"$GR_H\", base_sha: \"$GR_B\", round: 1, result: \"pass\", record: \"$GA_J/round-1/gate-$GR_H.json\"} | .head_sha = \"$GR_H\""
  e2e_describe "$2"
  eval "$3"
  gn_stored issue-7-j1-sync-1 '{}'
  gn_next
  e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
  e2e_expect_equal "$4" "$(gn_rows | cut -d' ' -f1)" "the sync result's row"
  fe_art_state 7
}

# ---------------------------------------------------------------- GA-N8

if ga_run GA-N8; then
_flow_test_begin "factory next: gate_at_head is false once another push moved the remote branch (GA-N8)"
# Source: E-10 (gate_at_head compares job.gate.head_sha with the clone's HEAD,
# the fetched remote branch and the PR head); spec.md risk map row
# "gate_at_head". The PR head is pinned at H so only the remote branch moves.
gn_sync_case ga-n8-moved "job.gate passes at H; the PR's head_sha pinned at H; the bare origin's job branch moved to the base commit B by another push" \
  'gn_pull "$GR_H"; gn_push_branch "$GR_B"' 32b
fi

# ---------------------------------------------------------------- GA-N9

if ga_run GA-N9; then
_flow_test_begin "factory next: a foreign head change in gate clears job.gate by row 52 and keeps the record files (GA-N9)"
# Source: E-10 (row 52's "invalidate the gate record" sets job.gate to null,
# the record files are kept, and the transition line carries fields.gate).
gn_setup ga-n9-invalidate gate "" "d['head_sha'] = None"
gn_push_branch
gr_job ".gate = {head_sha: \"$GR_H\", base_sha: \"$GR_B\", round: 1, result: \"pass\", record: \"$GA_J/round-1/gate-$GR_H.json\"} | .head_sha = \"$GR_H\""
mkdir -p "$GA_J/round-1"
gn_record pass > "$GA_J/round-1/gate-$GR_H.json"
gn_pull "$GR_B"
e2e_describe "job 7 in gate, job.gate a pass at H and its record file; PR 12's head moved to another commit; one next pass"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "52 null" "$(gn_rows | cut -d' ' -f1) $(gn_jq .gate)" "row 52 and job.gate"
e2e_expect_equal "null" "$(jq -c 'select(.type == "transition" and .row == "52") | .fields.gate' "$GA_J/events.jsonl" | head -n 1)" "row 52's line carries fields.gate null"
e2e_expect_equal present "$(gr_present "$GA_J/round-1/gate-$GR_H.json")" "the record file"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-N10

if ga_run GA-N10; then
_flow_test_begin "factory next: with the origin gone the prelaunch fact is unavailable and the launch waits (GA-N10)"
# Source: E-08 (when the check cannot run the callable prints
# FACT_UNAVAILABLE job= fact=prelaunch_protected_failed and the event waits).
gn_setup ga-n10-no-origin build
mv "$E2E_DIR/origin.git" "$E2E_DIR/origin-aside.git"
e2e_describe "job 7 due in build with its clone; the bare origin renamed aside; one next pass"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'FACT_UNAVAILABLE job=issue-7-j1 fact=prelaunch_protected_failed')" "the FACT_UNAVAILABLE line"
e2e_expect_equal "| build null" "$(gn_rows)| $(gn_jq '"\(.state) \(.directive)"')" "no row, the state and no directive"
fe_art_state 7
fi

# ---------------------------------------------------------------- GA-N11

if ga_run GA-N11; then
_flow_test_begin "factory next: the gate directive's run limit is 7200 unset, n x timeoutSeconds + 600 when set, with no cap (GA-N11)"
# Source: E-09 (GATE_RUN_SECONDS 7,200 when gate.timeoutSeconds is unset;
# n x gate.timeoutSeconds + 600 when it is set, no cap; user answer
# q-20261215T144122Z-7e045c). 3 x 40 + 600 = 720; 2 x 4000 + 600 = 8600.
# The commands differ from each other, since gate_settings drops a later
# duplicate (design-step E-03), so n counts the commands that run.
for GN_CASE in "unset|$(gr_settings true)|7200" \
    "three|$(jq -cn '{flow: {factory: {gate: {commands: ["true", ":", "exit 0"], timeoutSeconds: 40}}}}')|720" \
    "two|$(jq -cn '{flow: {factory: {gate: {commands: ["true", ":"], timeoutSeconds: 4000}}}}')|8600"; do
  IFS='|' read -r GN_N GN_S GN_W <<< "$GN_CASE"
  gn_setup "ga-n11-$GN_N" gate "$GN_S"
  e2e_describe "B's settings $GN_S; job 7 in gate, no directive; no timeouts.gate_run_seconds seam value; one next pass"
  gn_next
  e2e_expect_equal 0 "$E2E_RC" "$GN_N: next exit status ($E2E_ERR)"
  GN_D=$(gn_jq .directive)
  e2e_expect_equal "issue-7-j1-gate-1 directive gate $GN_W" "$GN_D $(jq -r '"\(.kind) \(.stage) \(.timeout_seconds)"' "$GA_J/directives/$GN_D.json" 2>/dev/null)" "$GN_N: the gate directive's run limit"
  gn_wait_result "$GN_D"
  fe_art_state 7
done
fi

# ---------------------------------------------------------------- GA-N12

if ga_run GA-N12; then
_flow_test_begin "factory next: gate_at_head holds only when the clone HEAD, the remote branch and the PR head all equal job.gate.head_sha (GA-N12)"
# Source: E-10 (gate_at_head); E-02 step 1 (the job branch's own fetch, whose
# failure makes it false). T rows 32b, 32c.
gn_sync_case ga-n12-all-equal "the bare origin's job branch at H; PR 12's head is that branch (H)" 'gn_pull ""' 32c
gn_sync_case ga-n12-pr-other "the bare origin's job branch at H; PR 12's head_sha another commit (B), job.head_sha that commit too, so the sync sees no foreign change" \
  'gn_pull "$GR_B"; gr_job ".head_sha = \"$GR_B\""' 32b
gn_sync_case ga-n12-branch-gone "the bare origin's job branch deleted; PR 12's head_sha pinned at H" \
  'gn_pull "$GR_H"; _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" update-ref -d refs/heads/feature/issue-7-x-2' 32b
fi

# ---------------------------------------------------------------- GA-N13

if ga_run GA-N13; then
_flow_test_begin "factory next: gate_at_head is false when the clone's HEAD moved past job.gate.head_sha (GA-N13)"
# Source: E-10 (the clone's HEAD is compared too, read in the main checkout).
gn_sync_case ga-n13-clone-moved "the bare origin's job branch and PR 12's head at H; then the clone commits c.txt" \
  'gn_pull "$GR_H"; _fe_in_scratch sh -c '"'"'cd "$1" && printf "x\n" > c.txt && git add c.txt && git commit -q -m more'"'"' _ "$GA_C"' 32b
fi

# ---------------------------------------------------------------- GA-N14

if ga_run GA-N14; then
_flow_test_begin "factory next: a gate_timeout stage_failed is retried by row 39 with a new gate directive, parks by 43a after the retry limit, and takes 39d with a dirty tree (GA-N14)"
# Source: E-09 (rows 39, 39d and 43a retry a gate that could not run, then
# park); T rows 39, 39d, 43a (attempts_exhausted: attempt >= 2).
for GN_CASE in "retry|0||39 gate issue-7-j1-gate-2" "limit|2||43a needs_human issue-7-j1-gate-1" "dirty|0|dirty|39d gate issue-7-j1-gate-2"; do
  IFS='|' read -r GN_N GN_A GN_DIRTY GN_W <<< "$GN_CASE"
  gn_setup "ga-n14-$GN_N" gate "" "d['attempt'] = $GN_A"
  [ -n "$GN_DIRTY" ] && printf 'changed\n' > "$GA_C/b.txt"
  e2e_describe "job 7 in gate, attempt $GN_A${GN_DIRTY:+, b.txt edited in the clone}; a stored gate stage_failed gate_timeout command=1; one next pass"
  gn_stored issue-7-j1-gate-1 '{"outcome": "error", "event": "stage_failed", "terminal_reason": "gate_timeout", "detail": "gate_timeout command=1", "gate": null}' stage_failed
  gn_next
  e2e_expect_equal 0 "$E2E_RC" "$GN_N: next exit status ($E2E_ERR)"
  e2e_expect_equal "$GN_W" "$(gn_rows | tr ' ' '\n' | grep -v '^66$' | head -n 1) $(gn_jq '"\(.state) \(.directive)"')" "$GN_N: row, state, directive"
  [ "$(gn_jq .directive)" = issue-7-j1-gate-2 ] && gn_wait_result issue-7-j1-gate-2
  fe_art_state 7
done
fi

# ---------------------------------------------------------------- GA-N15

if ga_run GA-N15; then
_flow_test_begin "factory next: with the origin gone the pre-push fact is unavailable: no row, no outbox item (GA-N15)"
# Source: E-13 (an absent prepush_fails runs ctx.prepush; on CannotCheck it
# prints FACT_UNAVAILABLE job=<key> fact=prepush_protected_failed and raises
# FactFailed, so the event waits); spec.md risk map row "the pre-push fact
# when it cannot check".
gn_setup ga-n15-prepush open_pr
e2e_describe "job 7 in open_pr with a stored open_pr stage_succeeded; no prepush_fails seam value; the bare origin renamed aside; one next pass"
gn_stored issue-7-j1-open_pr-1 '{}'
mv "$E2E_DIR/origin.git" "$E2E_DIR/origin-aside.git"
gn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'FACT_UNAVAILABLE job=issue-7-j1 fact=prepush_protected_failed')" "the FACT_UNAVAILABLE line"
e2e_expect_equal "| open_pr 0 1" "$(gn_rows)| $(gn_jq .state) $(find "$GA_J/outbox" -name '*.json' 2>/dev/null | wc -l | tr -d ' ') $(find "$GA_J/pending" -name '*stage_succeeded.json' 2>/dev/null | wc -l | tr -d ' ')" "no row, the state, no outbox item, the event still stored"
fe_art_state 7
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
