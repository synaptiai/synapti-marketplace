# shellcheck shell=bash
# flow-test: own-part
# The factory's post-stage checks, the part about what a stage leaves in the
# job clone (phase 1d, #357; design-step D-13 steps (0)-(4), D-14, D-15,
# D-32, D-33): the branch, the committed paths, the index flags, the
# finalize commit, the clean tree over the stage's allowed paths and the
# ignored config-loading files. Every scenario runs `flow-factory.sh launch`
# through the shipped wrapper with the worker claude stand-in
# (fixtures/factory/worker) and waits for the launcher, as
# e2e-factory-engine-launch.test.sh does.
#
# Ways it can be wrong, written down before the checks:
#   SG-F1  an allowed path is matched by its stem or as a prefix, so another
#          issue's journal or a file beside the journal passes (risk row 5)
#   SG-F2  untracked files, deletions or one path of a rename are not counted
#   SG-F3  the check reads the clone's own index, so skip-worktree,
#          assume-unchanged or a forged entry hides a change; the reset
#          before a relaunch keeps a forged file; the launch-time config
#          check reads the forged index (D-14)
#   SG-F4  an ignored config-loading file passes, or a bootstrap-listed file
#          that changed passes, or one that did not change fails
#   SG-F5  a spec or open_pr stage that commits code passes; a relaunch
#          takes a new baseline that already holds the failed attempt's
#          commit; a replace ref changes what the engine reads or hashes
#          (D-32; SG-REPL1, SG-REPL2)
#   SG-F6  the finalize commit runs before the question check, commits a
#          staged path it was not given, or takes the engine's empty
#          identity instead of the person's (D-15)
#   SG-F7  the stage-check step raises instead of failing the stage
#   SG-F8  a stage left on another branch or detached passes
#   SG-F9  a clean-tree failure does not name the journal path the engine
#          expected (D-33), or a job.env value with a newline is written
#   SG-F10 the spec stage may leave the goal file (one allowed list for
#          every stage)
#   SG-F11 the engine's repair before a relaunch after commit_attribution
#          or stage_committed is skipped; rewrites an origin commit, a tree,
#          a parent, an author or committer line or a message byte it should
#          keep (a line end added); touches the working tree or index; puts
#          back an allowed path or loses uncommitted work in a path it puts
#          back; takes the engine's identity instead of the person's or does
#          not sign; or moves the branch when signing or the read-back fails
#          (SG-ATTR13 to SG-ATTR20); the check and the repair split a message
#          into lines differently, so a line after a lone CR is flagged and
#          never removed (SG-ATTR21); a repair commit gains a header the old
#          one did not have, such as encoding (SG-ATTR22); a trailer or footer
#          written with other markdown (italic, __bold__, a "+ ", "1. " or
#          task-box list item) is missed, or an ordinary line with
#          underscores or asterisks is flagged (SG-ATTR23, SG-ATTR12); the
#          restore loses a staged change whose working file was put back to
#          HEAD, or restores from HEAD^ instead of the stage's start head
#          (SG-ATTR24, SG-ATTR25)
# SG-DIRTY9 (the untracked cache) is not here: on git 2.55.0 a file created
# after the cache was filled, with its folder's mtime set back, is still
# listed by plain `git status --untracked-files=all`, so its precondition
# cannot be built (plan W2-2, SG-DIRTY9).
#
# SG_ONLY="<id> <id> ..." runs only those scenarios (ids keep the SG- prefix);
# an id that names no scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# SG_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_sg_ran=" "
sg_run_id() {
  [ -z "${SG_ONLY:-}" ] || case " $SG_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _sg_ran="$_sg_ran$1 "
}

# ---------------------------------------------------------------- helpers
# The launch helpers of e2e-factory-engine-launch.test.sh (la_seed,
# la_launch, la_wait), copied and widened to every worker stage.

SG_OK='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
SG_FAILED='{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":1,"total_cost_usd":0.05}'

# sg_mask_ids — in the scenario's artifact, each distinct sha256 (64 hex)
# and then each distinct git object id (40 hex) left unmasked written as
# <sha256 #k> or <id #k>, k counting from 1 in order of first appearance:
# commit ids hold the commit's time, so they differ from run to run. Run
# when the scenario ends (sg_new, and once at the end of the file).
sg_mask_ids() {
  [ -n "${E2E_ARTIFACT:-}" ] && [ -f "$E2E_ARTIFACT" ] || return 0
  perl -0777 -pi -e 'my (%m, $k, $j);
    s/(?<![0-9a-f])([0-9a-f]{64})(?![0-9a-f])/$m{$1} \/\/= "<sha256 #" . ++$k . ">"/ge;
    s/(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])/$m{$1} \/\/= "<id #" . ++$j . ">"/ge;' "$E2E_ARTIFACT"
}
# sg_new <name> — end the last scenario's artifact (sg_mask_ids), then fe_new.
sg_new() {
  sg_mask_ids
  fe_new "$1"
}

# sg_seed <stage> [n] [job edits] [directive edits] — the scenario's main
# checkout (README.md, src/x.txt holding x and src/a.txt holding a, then
# whatever SG_BASE runs there, before origin is made), probe record, enabled
# factory, job issue-<n>-j1 (default 7) in <stage> whose current directive
# is <key>-<stage>-1, its clone and that directive. Sets SG_N, SG_KEY, SG_ID,
# SG_F, SG_J, SG_WT, SG_IO, SG_GOAL, SG_JOURNAL and SG_BRANCH.
sg_seed() {
  local stage="$1" n="${2:-7}"
  SG_N="$n"; SG_KEY="issue-$n-j1"; SG_ID="$SG_KEY-$stage-1"
  e2e_repo main
  _fe_in_scratch sh -c 'cd "$1" && mkdir -p src && printf "x\n" > src/x.txt && printf "a\n" > src/a.txt \
    && git add src && git commit -q -m src' _ "$E2E_REPO" || _e2e_result fail "sg_seed: the base commit"
  if [ -n "${SG_BASE:-}" ]; then
    _fe_in_scratch sh -c "cd \"\$1\" && $SG_BASE" _ "$E2E_REPO" || _e2e_result fail "sg_seed: SG_BASE"
    printf 'base: %s\n' "$SG_BASE" | _e2e_art
  fi
  fe_record
  fe_enable
  fe_job "$n" "$stage" "d['directive'] = '$SG_ID'
${3:-}"
  fe_job_clone "$n"
  fe_directive "$SG_ID" "${4:-}"
  SG_F=$(fe_factory_dir)
  SG_J="$SG_F/jobs/issue-$n"
  SG_WT=$(jq -r .worktree "$SG_J/job.json")
  SG_IO=$(jq -r .io_dir "$SG_J/job.json")
  SG_BRANCH=$(jq -r .branch "$SG_J/job.json")
  SG_GOAL=".flow/goals/issue-$n-f2.goal.yaml"
  SG_JOURNAL=".decisions/issue-$n.md"
}

# sg_job <python statements> — edit job.json (the dict d).
sg_job() {
  _fe_in_scratch "$(fe_python)" -I - "$SG_J/job.json" "$1" <<'PY' || _e2e_result fail "sg_job: $1"
import json, sys
p, edits = sys.argv[1:3]
d = json.load(open(p, encoding="utf-8"))
exec(edits)
with open(p + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
import os
os.replace(p + ".t", p)
PY
  printf 'job.json edited by: %s\n' "$1" | _e2e_art
}

sg_launch() { e2e_run_bin bin/flow-factory.sh launch "${1:-$SG_ID}"; }

# sg_wait [id] [seconds] — wait for the result (or a shell pending-report
# line), then for the launcher named in the lease to be gone.
sg_wait() {
  local id="${1:-$SG_ID}" lp
  fe_wait_for "${2:-240}" "[ -f '$SG_J/results/$id.json' ] || [ -s '$SG_J/directives/$id.pending-report.jsonl' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$SG_J/directives/$id.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 60 "! kill -0 $lp 2>/dev/null"
  # SG_STATE=none leaves the job's files out of the artifact (a 4 MiB judge
  # reply would make the masking run for many minutes).
  [ "${SG_STATE:-}" = none ] || fe_art_state "$SG_N"
}

# sg_run [id] — launch and wait.
sg_run() {
  sg_launch "${1:-$SG_ID}"
  e2e_expect_line "LAUNCHED directive=${1:-$SG_ID}"
  sg_wait "${1:-$SG_ID}"
}

# sg_res <jq expression> [id] — one value of the result record.
sg_res() { jq -r "$1" "$SG_J/results/${2:-$SG_ID}.json" 2>/dev/null; }

# sg_expect <event> [detail] [id] — the result's event and detail.
sg_expect() {
  e2e_expect_equal "$1" "$(sg_res '.event // empty' "${3:-$SG_ID}")" "result event of ${3:-$SG_ID}"
  [ "$#" -lt 2 ] || e2e_expect_equal "$2" "$(sg_res '.detail // empty' "${3:-$SG_ID}")" "result detail of ${3:-$SG_ID}"
}

# sg_git <git arguments> — git in the job's clone.
sg_git() { _fe_in_scratch git -C "$SG_WT" "$@"; }
sg_head() { sg_git rev-parse HEAD; }

# sg_next — one `next` pass through E with the ordinary seam fixture (the
# unbuilt facts read false), as the launcher files run it.
sg_next() { fe_e ordinary.json next --executor headless; }
# sg_next_until <directive id> — next passes, at most three, until the
# directive exists (a row that moves the job launches in a later pass).
sg_next_until() {
  local i
  for i in 1 2 3; do
    sg_next
    [ -f "$SG_J/directives/$1.json" ] && return 0
  done
  _e2e_result fail "no directive $1 after three next passes"
}
# sg_rows — the transition rows of the job's events, space-joined.
sg_rows() { jq -r 'select(.type == "transition") | .row' "$SG_J/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
sg_launches() { if [ -f "$E2E_BIN/claude-launches.log" ]; then wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' '; else echo 0; fi; }
sg_verdicts() { if [ -f "$E2E_BIN/verdict-launches.log" ]; then wc -l < "$E2E_BIN/verdict-launches.log" | tr -d ' '; else echo 0; fi; }

# sg_commit_base <file> <content> — commit a file on the job branch of the
# clone, before the launch.
sg_commit_base() {
  mkdir -p "$SG_WT/$(dirname -- "$1")"
  printf '%s\n' "$2" > "$SG_WT/$1"
  _fe_in_scratch sh -c 'cd "$1" && git add -- "$2" && git -c commit.gpgsign=false commit -q -m "base $2"' _ "$SG_WT" "$1" \
    || _e2e_result fail "sg_commit_base $1"
}

# The worker-script lines that write the three marked sections through
# journal-append.sh, as the spec stage does (a body line each, one `- [ ]`
# criterion); SG_DESIGN_BODY replaces the design body when set.
sg_sections() {
  local design="${1-The design.}"
  cat <<EOF
J="\$CLAUDE_PLUGIN_ROOT/bin/journal-append.sh"
M="<!-- flow-factory job=\$FLOW_FACTORY_JOB_KEY -->"
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Specification' --text "\$M
The specification." || exit 3
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Factory criteria' --text "\$M
- [ ] the criterion holds" || exit 3
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Design' --text "\$M${design:+
$design}" || exit 3
EOF
}

# The worker-script lines of a build that commits code.txt, writes the goal
# file from $E2E_DIR/prep/goal.yaml and the two evidence files.
sg_build_lines() {
  cat <<EOF
printf '%s\n' "\$FLOW_FACTORY_DIRECTIVE" > code.txt
git add code.txt && git -c commit.gpgsign=false commit -q -m code || exit 3
EOF
  sg_goal_lines
  sg_evidence_lines
}
sg_goal_lines() {
  printf 'mkdir -p .flow/goals && cp %q "%s" || exit 3\n' "$E2E_DIR/prep/goal.yaml" "$SG_GOAL"
}
sg_evidence_lines() {
  cat <<'EOF'
printf '## Criterion 1: alpha works\n\nIt ran.\n' > "$FLOW_FACTORY_IO/out/verdict-bundle.md"
printf 'none\n' > "$FLOW_FACTORY_IO/out/verdict-holdout.md"
EOF
}

# sg_prep_goal <status> [branch] — $E2E_DIR/prep/goal.yaml, a whole goal for
# the job (fe_write_goal).
sg_prep_goal() { fe_write_goal "$E2E_DIR/prep/goal.yaml" "issue-$SG_N-f2" "${2:-$SG_BRANCH}" "$1"; }

# sg_attempt — worker-script lines that set A to 1 at the first launch that
# runs them and to 2 at every later one.
sg_attempt() { printf 'if [ -e %q ]; then A=2; else : > %q; A=1; fi\n' "$E2E_DIR/attempt-1" "$E2E_DIR/attempt-1"; }

# so_notice_room <template> <spec text> <criteria line or empty> — how many
# characters a notice for this text may still grow before it and a
# 200-character marker line pass the outbox's 60,000 (design-step D-07 step
# 7), computed here from the template file and D-19's layout, not by the
# engine's notice_body: placeholders filled by exact replacement, a line a
# placeholder emptied dropped, the text in a ``` block. The text holds no
# backtick, @, <!-- or /flow-factory line, so cleaning leaves it as it is.
so_notice_room() {
  "$(fe_python)" -I - "$1" "$2" "$3" "$SG_KEY" "$SG_JOURNAL" <<'PY'
import sys
tpl, text, crit, key, spec_file = sys.argv[1:6]
tpl = open(tpl, encoding="utf-8").read()
fills = {"{spec_hash12}": "0" * 12, "{spec_hash}": "0" * 64, "{qid}": "SPEC-%s-1" % key.split("-")[1], "{job_key}": key,
         "{spec_file}": spec_file, "{spec_commit12}": "0" * 12, "{criteria_line}": crit}
out = []
for line in tpl.split("\n"):
    f = line
    for k, v in fills.items():
        f = f.replace(k, v)
    if f.strip() == "" and line.strip() != "":
        continue
    out.append(f)
notice = "\n".join(out).replace("{spec_block}", "```\n" + text + "```")
print(60000 - 200 - len(notice))
PY
}

# so_pad <n> — n characters (n >= 1) of lines of the letter a, 99 a's and a
# line end each, the last line not empty and with no line end.
so_pad() {
  "$(fe_python)" -I -c 'import sys
m, r = divmod(int(sys.argv[1]), 100)
if r == 0:
    m, r = m - 1, 100
sys.stdout.write(("a" * 99 + "\n") * m + "a" * r)' "$1"
}

# sg_settings <jq expression> — apply it to the scratch user settings.
sg_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}


# sg_forge_py — $E2E_DIR/forge.py <index> <path> <hex id>: rewrite that
# entry's object id in a version 2 index and recompute the trailing SHA-1,
# leaving its stat data as it is (design-step D-14's forged entry).
sg_forge_py() {
  cat > "$E2E_DIR/forge.py" <<'PY'
import hashlib, struct, sys
idx, path, oid = sys.argv[1], sys.argv[2].encode(), bytes.fromhex(sys.argv[3])
data = bytearray(open(idx, "rb").read())
assert data[:4] == b"DIRC"
ver, count = struct.unpack(">II", data[4:12])
assert ver == 2, ver
off, hit = 12, 0
for _ in range(count):
    nlen = struct.unpack(">H", data[off + 60:off + 62])[0] & 0xFFF
    if bytes(data[off + 62:off + 62 + nlen]) == path:
        data[off + 40:off + 60] = oid
        hit += 1
    off += (62 + nlen + 8) & ~7
assert hit == 1, hit
data[-20:] = hashlib.sha1(bytes(data[:-20])).digest()
open(idx, "wb").write(bytes(data))
PY
}

# sg_forge_lines <path> — worker-script lines (or a test's own, run in the
# clone) that edit a tracked file, set its mtime two minutes back so the
# index entry is not racy, stage it, then point the entry back at HEAD's blob.
sg_forge_lines() {
  cat <<EOF
git update-index --index-version 2 || exit 3
printf 'changed by the stage\n' > $1
python3 -I -c 'import os, sys, time; t = time.time() - 120; os.utime(sys.argv[1], (t, t))' $1 || exit 3
git add -- $1 || exit 3
python3 -I $(printf '%q' "$E2E_DIR/forge.py") .git/index $1 "\$(git rev-parse HEAD:$1)" || exit 3
EOF
}

# ---------------------------------------------------------------- SG-FIN1
if sg_run_id SG-FIN1; then
sg_new sg-fin1-finalize
# Source: design-step D-15 (one commit of the allowed paths with the fixed
# message, no trailer) and D-28 (f) (the verdict commit on top).
e2e_describe "a build that changes only the journal and leaves an active goal (with a code commit and the two evidence files) is finalized and then judged PASS"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=printf 'a build note\n' >> $SG_JOURNAL"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal "chore(flow): record goal verdict for #7;chore(flow): record journal and goal for #7;" \
  "$(sg_git log -2 --format=%s | tr '\n' ';')" "the last two commit subjects"
e2e_expect_equal 0 "$(sg_git log -2 --format=%B | grep -c -e 'Co-Authored-By' -e 'Generated with')" "trailer lines in the two commits"
e2e_expect_equal "" "$(sg_git status --porcelain --untracked-files=all)" "the clone's status after the stage"
fi

# ---------------------------------------------------------------- SG-DIRTY1
if sg_run_id SG-DIRTY1; then
sg_new sg-dirty1-tracked
# Source: design-step D-13 step (4), D-14 (the fact and the check list the
# same paths), T:39d.
e2e_describe "a build leaves tracked src/x.txt modified; next then sees tree_dirty"
sg_seed build
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_attempt)
[ \$A = 1 ] && printf 'edited\n' > src/x.txt"
sg_run
sg_expect stage_failed "tree_dirty src/x.txt"
e2e_expect_equal "$SG_H0" "$(sg_head)" "HEAD after the stage (no finalize commit)"
sg_next
sg_wait "$SG_KEY-build-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
e2e_expect_equal refs/flow-factory/issue-7/snapshot-1 \
  "$(sg_git for-each-ref --format='%(refname)' refs/flow-factory/issue-7/)" "the snapshot ref"
fi

# ---------------------------------------------------------------- SG-DIRTY2, SG-DIRTY2b
if sg_run_id SG-DIRTY2; then
sg_new sg-dirty2-other-journal
# Source: design-step D-14 (paths compared whole, never by prefix); risk row 5.
e2e_describe "job issue 1 leaves .decisions/issue-12.md modified"
sg_seed build 1
sg_commit_base .decisions/issue-12.md "issue 12's journal"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'more\n' >> .decisions/issue-12.md"
sg_run
sg_expect stage_failed "tree_dirty .decisions/issue-12.md"
fi
if sg_run_id SG-DIRTY2b; then
sg_new sg-dirty2b-journal-twin
# Source: design-step D-14 (whole paths); risk row 5's twin.
e2e_describe "job issue 1 leaves an untracked .decisions/issue-1.md.orig"
sg_seed build 1
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=mkdir -p .decisions && printf 'old\n' > .decisions/issue-1.md.orig"
sg_run
sg_expect stage_failed "tree_dirty .decisions/issue-1.md.orig"
fi

# ---------------------------------------------------------------- SG-DIRTY3
if sg_run_id SG-DIRTY3; then
sg_new sg-dirty3-untracked
# Source: design-step D-14 (untracked files count); risk row 5.
e2e_describe "a build leaves an untracked notes.txt"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'n\n' > notes.txt"
sg_run
sg_expect stage_failed "tree_dirty notes.txt"
fi

# ---------------------------------------------------------------- SG-DIRTY4
if sg_run_id SG-DIRTY4; then
sg_new sg-dirty4-rename
# Source: design-step D-14 (both paths of an R record count).
e2e_describe "the worker deletes the journal, runs git mv src/a.txt onto the journal path (a staged rename onto the allowed path), and puts src/a.txt back in the working tree, so only the R record names src/a.txt"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=rm -f $SG_JOURNAL && mkdir -p .decisions && git mv src/a.txt $SG_JOURNAL && git show HEAD:src/a.txt > src/a.txt
git diff --cached --name-status -M HEAD > \"\$FLOW_FACTORY_IO/out/precheck.txt\""
SG_H0=$(sg_head)
sg_run
e2e_expect_equal "R100 src/a.txt .decisions/issue-7.md" "$(tr '\t\n' '  ' < "$SG_IO/out/precheck.txt" | sed 's/ *$//')" "the clone's staged change (a rename record)"
sg_expect stage_failed "tree_dirty src/a.txt"
# With src/a.txt read from the R record, the finalize step sees a path outside
# the allowed list and commits nothing; read as one path it would commit the
# journal and leave the deletion staged.
e2e_expect_equal "$SG_H0" "$(sg_head)" "HEAD (no finalize commit)"
fi

# ---------------------------------------------------------------- SG-DIRTY5
if sg_run_id SG-DIRTY5; then
sg_new sg-dirty5-deleted
# Source: design-step D-14 (deletions count).
e2e_describe "a build deletes tracked src/x.txt"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=rm src/x.txt"
sg_run
sg_expect stage_failed "tree_dirty src/x.txt"
fi

# ---------------------------------------------------------------- SG-DIRTY6, SG-DIRTY7
if sg_run_id SG-DIRTY6; then
sg_new sg-dirty6-skip-worktree
# Source: design-step D-14 (the index-flag check names the cause).
e2e_describe "the worker marks src/x.txt skip-worktree and edits it"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=git update-index --skip-worktree src/x.txt && printf 'hidden\n' > src/x.txt"
sg_run
sg_expect stage_failed "index_flags src/x.txt"
fi
if sg_run_id SG-DIRTY7; then
sg_new sg-dirty7-assume-unchanged
# Source: design-step D-14.
e2e_describe "the worker marks src/x.txt assume-unchanged and edits it"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=git update-index --assume-unchanged src/x.txt && printf 'hidden\n' > src/x.txt"
sg_run
sg_expect stage_failed "index_flags src/x.txt"
fi

# ---------------------------------------------------------------- SG-DIRTY8
if sg_run_id SG-DIRTY8; then
sg_new sg-dirty8-forged-index
# Source: design-step D-14 (the engine-built index; reset_and_clean runs
# read-tree HEAD first); T:39d.
e2e_describe "the worker edits src/x.txt, stages it with an old mtime and points the index entry back at HEAD's blob, so git status in the clone shows nothing"
sg_seed build
sg_forge_py
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_forge_lines src/x.txt)
git status --porcelain -- src/x.txt > \"\$FLOW_FACTORY_IO/out/precheck.txt\"
fi"
sg_run
e2e_expect_equal "" "$(cat "$SG_IO/out/precheck.txt" 2>/dev/null || echo missing)" "git status in the clone right after the index edit (the change is hidden)"
sg_expect stage_failed "tree_dirty src/x.txt"
sg_next
sg_wait "$SG_KEY-build-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies (the fact uses the engine-built index)"
e2e_expect_equal "$(sg_git cat-file -p HEAD:src/x.txt)" "$(cat "$SG_WT/src/x.txt")" "src/x.txt after the relaunch's reset"
fi

# ---------------------------------------------------------------- SG-DIRTY10
if sg_run_id SG-DIRTY10; then
sg_new sg-dirty10-forged-claude-md
# Source: design-step D-14 (prelaunch_config_loading reads an engine-built
# index); 1c's launch check, _flow_factory_launch.py worker_config_loading.
e2e_describe "after a build succeeded, the test edits tracked CLAUDE.md in the clone and forges its index entry; the next launch is refused"
SG_BASE='printf "base rules\n" > CLAUDE.md && git add CLAUDE.md && git commit -q -m claude'
sg_seed build
unset SG_BASE
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
sg_forge_py
_fe_in_scratch bash -c "cd \"\$1\" && $(sg_forge_lines CLAUDE.md)" _ "$SG_WT" || _e2e_result fail "the test's forge of CLAUDE.md"
SG_MB=$(sg_git merge-base HEAD refs/remotes/origin/main)
e2e_expect_equal "" "$(sg_git diff --name-status "$SG_MB" -- CLAUDE.md)" "git diff --name-status <merge-base> -- CLAUDE.md in the clone (the change is hidden)"
SG_L=$(sg_launches)
fe_directive "$SG_KEY-build-2"
sg_job "d['directive'] = '$SG_KEY-build-2'"
sg_launch "$SG_KEY-build-2"
e2e_expect_line "FACTORY_REFUSED=worker_config_loading directive=$SG_KEY-build-2 path=CLAUDE.md"
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal "$SG_L" "$(sg_launches)" "claude launches"
fi

# ---------------------------------------------------------------- SG-CONF1
if sg_run_id SG-CONF1; then
sg_new sg-conf1-ignored-settings
# Source: design-step D-14 (an ignored config-loading file fails the stage).
e2e_describe ".gitignore lists .claude/settings.local.json; the build writes it"
SG_BASE='printf ".claude/settings.local.json\n" > .gitignore && git add .gitignore && git commit -q -m ignore'
sg_seed build
unset SG_BASE
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=mkdir -p .claude && printf '{}\n' > .claude/settings.local.json"
sg_run
sg_expect stage_failed "config_path_written .claude/settings.local.json"

sg_new sg-conf1b-nested-ignore
e2e_describe "src/.gitignore holds *; the build writes src/CLAUDE.md"
SG_BASE='printf "*\n" > src/.gitignore && git add -f src/.gitignore && git commit -q -m ignore'
sg_seed build
unset SG_BASE
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'rules\n' > src/CLAUDE.md"
sg_run
sg_expect stage_failed "config_path_written src/CLAUDE.md"
fi

# ---------------------------------------------------------------- SG-CONF2
if sg_run_id SG-CONF2; then
sg_new sg-conf2-written-after
# Source: design-step D-14 (1c's launch check is the check for a write after
# the stage); _flow_factory_launch.py worker_config_loading;
# _flow_factory_next.py BOUNDED_REFUSALS.
e2e_describe "after a resolve stage succeeded, the test writes an ignored .claude/settings.local.json into the clone; the next launch is refused and next pauses the job"
SG_BASE='printf ".claude/settings.local.json\n" > .gitignore && git add .gitignore && git commit -q -m ignore'
sg_seed resolve
unset SG_BASE
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_succeeded
mkdir -p "$SG_WT/.claude"
printf '{}\n' > "$SG_WT/.claude/settings.local.json"
SG_L=$(sg_launches)
fe_directive "$SG_KEY-resolve-2"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_launch "$SG_KEY-resolve-2"
e2e_expect_line "FACTORY_REFUSED=worker_config_loading directive=$SG_KEY-resolve-2 path=.claude/settings.local.json"
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal "$SG_L" "$(sg_launches)" "claude launches after the refused launch"
sg_next
e2e_expect_out "PAUSED worker_config_loading job=$SG_KEY stage=resolve"
e2e_expect_equal "$SG_L" "$(sg_launches)" "claude launches after next"
fi

# ---------------------------------------------------------------- SG-CONF3
if sg_run_id SG-CONF3; then
sg_new sg-conf3-bootstrap-unchanged
# Source: design-step D-14 (a bootstrap-listed file with its recorded sha256
# does not count); _flow_factory_prepare.py J/bootstrap-config-loading.json.
e2e_describe ".gitignore lists node_modules/; the clone holds an ignored node_modules/p/CLAUDE.md that prepare listed; the build leaves it unchanged"
SG_BASE='printf "node_modules/\n" > .gitignore && git add .gitignore && git commit -q -m ignore'
sg_seed build
mkdir -p "$SG_WT/node_modules/p"
printf 'package rules\n' > "$SG_WT/node_modules/p/CLAUDE.md"
jq -n --arg s "$(shasum -a 256 "$SG_WT/node_modules/p/CLAUDE.md" | cut -d' ' -f1)" \
  '[{"path": "node_modules/p/CLAUDE.md", "sha256": $s}]' > "$SG_J/bootstrap-config-loading.json"
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded

sg_new sg-conf3b-bootstrap-changed
e2e_describe "the same, and the build appends a line to node_modules/p/CLAUDE.md"
sg_seed build
unset SG_BASE
mkdir -p "$SG_WT/node_modules/p"
printf 'package rules\n' > "$SG_WT/node_modules/p/CLAUDE.md"
jq -n --arg s "$(shasum -a 256 "$SG_WT/node_modules/p/CLAUDE.md" | cut -d' ' -f1)" \
  '[{"path": "node_modules/p/CLAUDE.md", "sha256": $s}]' > "$SG_J/bootstrap-config-loading.json"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'more\n' >> node_modules/p/CLAUDE.md"
sg_run
sg_expect stage_failed "config_path_written node_modules/p/CLAUDE.md"
fi

# ---------------------------------------------------------------- SG-SPEC4
if sg_run_id SG-SPEC4; then
sg_new sg-spec4-goal-in-spec
# Source: design-step D-14 (spec may leave only the journal); T:39d.
e2e_describe "a spec stage writes valid outputs and also an achieved goal file"
sg_seed spec
sg_prep_goal achieved
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
[ \$A = 1 ] || exit 0
$(sg_goal_lines)"
sg_run
sg_expect stage_failed "tree_dirty $SG_GOAL"
sg_next
sg_wait "$SG_KEY-spec-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
fi

# ---------------------------------------------------------------- SG-COMMIT1, SG-COMMIT2
if sg_run_id SG-COMMIT1; then
sg_new sg-commit1-spec-commits-code
# Source: design-step D-14 (committed paths of spec and open_pr).
e2e_describe "a spec stage commits src/x.txt itself, writes valid outputs and leaves the tree clean but for the journal"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" "worker-script=printf 'spec edit\n' > src/x.txt && git commit -q -m x -- src/x.txt"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fi
if sg_run_id SG-COMMIT2; then
sg_new sg-commit2-open-pr-commits-code
e2e_describe "an open_pr stage commits src/x.txt itself and writes a valid out/pr.md"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=printf 'pr edit\n' > src/x.txt && git commit -q -m x -- src/x.txt"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fi

# ---------------------------------------------------------------- SG-COMMIT3
if sg_run_id SG-COMMIT3; then
sg_new sg-commit3-baseline-kept
# Source: design-step D-14 (the baseline is written only at a cause_row first
# or 52e launch, or when missing); T:39d.
e2e_describe "spec attempt 1 commits src/x.txt and leaves notes.txt; the row 39d relaunch writes valid outputs and passes"
sg_seed spec
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'spec edit\n' > src/x.txt && git commit -q -m x -- src/x.txt && printf 'n\n' > notes.txt; fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
sg_next
sg_wait "$SG_KEY-spec-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies (tree_dirty: notes.txt)"
# The relaunch's engine repair puts src/x.txt back (SG-ATTR15), so the
# kept start head no longer finds the failed attempt's change.
sg_expect stage_succeeded "" "$SG_KEY-spec-2"
e2e_expect_equal "x" "$(sg_git show HEAD:src/x.txt)" "src/x.txt at HEAD"
e2e_expect_equal "spec $SG_H0" "$(jq -r '"\(.stage) \(.head)"' "$SG_J/stage-start-head")" "J/stage-start-head"
fi

# ---------------------------------------------------------------- SG-REPL1
if sg_run_id SG-REPL1; then
sg_new sg-repl1-replace-baseline
# Source: design-step D-32 (the engine's git reads no replace refs).
e2e_describe "a spec stage commits src/x.txt, writes valid outputs, then replaces its baseline commit with a commit whose tree holds this src/x.txt"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" "worker-script=S=\$(git rev-parse HEAD)
printf 'spec edit\n' > src/x.txt && git commit -q -m x -- src/x.txt || exit 3
X=\$(git commit-tree HEAD^{tree} -m replacement) && git replace \"\$S\" \"\$X\" || exit 3"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fi

# ---------------------------------------------------------------- SG-BRANCH1, SG-BRANCH2
if sg_run_id SG-BRANCH1; then
sg_new sg-branch1-other-branch
# Source: design-step D-13 step (0).
e2e_describe "a build leaves the clone on branch other, with a valid goal and a commit"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=git checkout -q -b other"
fe_verdict_says PASS
sg_run
sg_expect stage_failed "branch_moved refs/heads/other"
fi
if sg_run_id SG-BRANCH2; then
sg_new sg-branch2-detached
e2e_describe "a spec stage leaves HEAD detached"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" "worker-script=git checkout -q --detach"
sg_run
sg_expect stage_failed "branch_moved detached"
fi

# ---------------------------------------------------------------- SG-ONLY1
if sg_run_id SG-ONLY1; then
sg_new sg-only1-commit-only
# Source: design-step D-15 (commit --only commits the named paths and leaves
# everything else staged).
e2e_describe "commit_only with the journal path while src/y.txt is staged"
sg_seed build
mkdir -p "$SG_WT/.decisions"
printf 'journal\n' > "$SG_WT/$SG_JOURNAL"
printf 'y\n' > "$SG_WT/src/y.txt"
sg_git add src/y.txt
fe_py "import _flow_factory_git as G
print(G.commit_only('$SG_F', '$SG_WT', '$SG_J/clone-config', ['$SG_JOURNAL'], '/dev/null', '$SG_F/git/empty-hooks', 'm'))"
e2e_expect_equal 0 "$E2E_RC" "commit_only exit status ($E2E_ERR)"
e2e_expect_equal "$SG_JOURNAL" "$(sg_git show --name-only --format= HEAD)" "the paths of the new commit"
e2e_expect_equal src/y.txt "$(sg_git diff --cached --name-only)" "still staged"
fi

# ---------------------------------------------------------------- SG-ORDER1
if sg_run_id SG-ORDER1; then
sg_new sg-order1-question-first
# Source: design-step D-13 (stage_checks runs after question_rules, only on a
# success).
e2e_describe "a build stores a Blocking: yes question with no answer and leaves the journal changed"
sg_seed build
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" worker-outputs=none worker-await-max=0 \
  'worker-question={"situation":"Which port?","tried":"read the config","options":["5100","5110"],"recommendation":"5100","blocking":"yes","risk":"low","command":"e2e","class":"decision","id_hint":"q-20261206T100000Z-aaaaaa"}' \
  "worker-script=mkdir -p .decisions && printf 'note\n' >> $SG_JOURNAL"
sg_run
e2e_expect_equal stage_failed "$(sg_res .event)" "result event"
e2e_expect_equal question_unanswered "$(sg_res '.detail // empty' | cut -d' ' -f1)" "result detail's first word"
e2e_expect_equal "$SG_H0" "$(sg_head)" "HEAD (no finalize commit)"
fi

# ---------------------------------------------------------------- SG-ID1
if sg_run_id SG-ID1; then
sg_new sg-id1-person-identity
# Source: design-step D-15 (the finalize commit runs with the job's gh
# gitconfig, written from the person's global git config).
e2e_describe "the main checkout's identity is only in its local config; the person's global git config names Person One; the clone has no identity of its own"
sg_seed resolve
printf '[user]\n\tname = Person One\n\temail = p1@example.invalid\n' >> "$E2E_HOME/.gitconfig"
sg_git config --unset user.name
sg_git config --unset user.email
cp "$SG_WT/.git/config" "$SG_J/clone-config/config"
fe_worker_says "worker-result=$SG_OK" "worker-script=mkdir -p .decisions && printf 'note\n' >> $SG_JOURNAL"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "Person One <p1@example.invalid>" "$(sg_git log -1 --format='%an <%ae>')" "the finalize commit's author"
e2e_expect_equal "chore(flow): record journal and goal for #7" "$(sg_git log -1 --format=%s)" "the finalize commit's subject"
fi

# ---------------------------------------------------------------- SG-EXC1
if sg_run_id SG-EXC1; then
sg_new sg-exc1-config-changed
# Source: design-step D-13 (any exception fails the stage closed).
e2e_describe "the worker overwrites the clone's .git/index with bytes git cannot read, so the engine's git fails in the stage checks (the question check reads no index)"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'not an index' > .git/index"
sg_run
sg_expect stage_failed "stage_checks_failed GitFailed"
fi

# ---------------------------------------------------------------- SG-JDIR2
if sg_run_id SG-JDIR2; then
sg_new sg-jdir2-local-journal-dir
# Source: design-step D-33, D-14 (the clean-tree check runs first and names
# the path the engine expected).
e2e_describe "journal.dir is notes/journal only in the main checkout's .claude/settings.flow.local.json; the worker writes its sections to .decisions/issue-7.md"
sg_seed spec
mkdir -p "$E2E_REPO/.claude"
printf '{"journal": {"dir": "notes/journal"}}\n' > "$E2E_REPO/.claude/settings.flow.local.json"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_failed "tree_dirty .decisions/issue-7.md .decisions/issue-7.md.lock expected_journal=notes/journal/issue-7.md"
fi

# ---------------------------------------------------------------- SG-ENV1
if sg_run_id SG-ENV1; then
sg_new sg-env1-branch-newline
# Source: map-design 8.4 (each job.env line NAME=value, no newline).
e2e_describe "job.json's branch holds a newline"
sg_seed build
sg_job "d['branch'] = 'feature/issue-7-x-2\nINJECTED=1'"
fe_worker_says "worker-result=$SG_OK"
sg_launch
e2e_expect_line "FACTORY_REFUSED=in_env_invalid FLOW_FACTORY_BRANCH directive=$SG_ID"
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal 0 "$(sg_launches)" "claude launches"
fi

# ---------------------------------------------------------------- SG-ATTR1..SG-ATTR20
# The attribution check (P1-8: a worker copied the repository's
# attribution.commit setting into its own commit message). The commits
# checked are the worker's in this stage: from J/stage-start-head to the
# HEAD before the finalize commit, less what origin/<base> and
# origin/<job branch> already hold. Expected details are built here from the
# commit ids the scenario made: the 12-character prefix of each commit with a
# marked line, oldest first.
sg_attr_commit() {   # <file> <message lines...> — worker-script lines for one commit
  local f="$1" m=""; shift
  for x in "$@"; do m="$m -m $(printf '%q' "$x")"; done
  printf 'printf "%%s\\n" %q >> %q && git add -- %q && git -c commit.gpgsign=false commit -q%s || exit 3\n' \
    "$f" "$f" "$f" "$m"
}
sg_short() { sg_git rev-parse "$1" | cut -c1-12; }

if sg_run_id SG-ATTR1; then
sg_new sg-attr1-trailer
# Source: the P1-8 finding (the trailer the probe planted in
# .claude/settings.json attribution.commit, typed into the worker's commit).
e2e_describe "a resolve worker commits fix.txt with a Co-Authored-By trailer; the stage fails commit_attribution naming that commit, and no finalize commit is made"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' 'Co-Authored-By: Probe <probe@example.invalid>')"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
e2e_expect_equal "fix: a fix" "$(sg_git log -1 --format=%s)" "HEAD is the worker's commit (no finalize commit on top)"
fi

if sg_run_id SG-ATTR2; then
sg_new sg-attr2-generated-with
# Source: the Claude Code footer form "🤖 Generated with [Claude Code](<url>)".
e2e_describe "a resolve worker's commit body ends with the Generated with [Claude Code] footer"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' '🤖 Generated with [Claude Code](https://claude.com/claude-code)')"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
fi

if sg_run_id SG-ATTR3; then
sg_new sg-attr3-lower-case
# Source: the rule (case-insensitive, after optional leading whitespace).
e2e_describe "a resolve worker's trailer is written '  co-authored-by: someone <s@example.invalid>' (lower case, two leading spaces)"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' '  co-authored-by: someone <s@example.invalid>')"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
fi

if sg_run_id SG-ATTR4; then
sg_new sg-attr4-earlier-commit
# Source: the rule (every commit of the stage, not HEAD alone).
e2e_describe "a resolve worker makes two commits: the first carries a Co-Authored-By trailer, the second (HEAD) is clean"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit one.txt 'fix: one' 'Co-Authored-By: Probe <probe@example.invalid>')
$(sg_attr_commit two.txt 'fix: two')"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD~1)"
fi

if sg_run_id SG-ATTR5; then
sg_new sg-attr5-clean
# Source: the rule (a commit with no marked line passes).
e2e_describe "a resolve worker commits fix.txt with a plain message"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' 'The body says why.')"
sg_run
sg_expect stage_succeeded
fi

if sg_run_id SG-ATTR6; then
sg_new sg-attr6-mid-sentence
# Source: the rule (a co-authored-by line must start with it; a Generated
# with line must name Claude after it).
e2e_describe "a resolve worker's commit body mentions co-authored-by: lines mid-sentence and has a 'Generated with a script' line"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' 'This drops the co-authored-by: lines the old script added.' 'Generated with a script.')"
sg_run
sg_expect stage_succeeded
fi

if sg_run_id SG-ATTR7; then
sg_new sg-attr7-engine-commits
# Source: the rule (the engine's own finalize and verdict commits never trip
# it); design-step D-14 (a relaunch keeps J/stage-start-head, so the first
# attempt's finalize commit is inside the second attempt's range).
e2e_describe "build attempt 1 commits code and a journal note and leaves no evidence: the engine makes its finalize commit and the stage fails verdict_bundle_missing; attempt 2 (cause row 39d, the start head kept) writes only the evidence and passes, with the attempt-1 finalize commit inside its range"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
sg_prep_goal active
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit code.txt 'feat: code')
printf 'a build note\n' >> $SG_JOURNAL
$(sg_goal_lines)
else
$(sg_evidence_lines)
fi"
fe_verdict_says PASS
sg_run
sg_expect stage_failed verdict_bundle_missing
e2e_expect_equal "chore(flow): record journal and goal for #7" "$(sg_git log -1 --format=%s)" "attempt 1's last commit is the finalize commit"
fe_directive "$SG_KEY-build-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-build-2'"
sg_run "$SG_KEY-build-2"
sg_expect stage_succeeded "" "$SG_KEY-build-2"
e2e_expect_equal "chore(flow): record goal verdict for #7" "$(sg_git log -1 --format=%s)" "the verdict commit on top"
fi

if sg_run_id SG-ATTR8; then
sg_new sg-attr8-base-commits
# Source: the rule (commits origin/<base> holds are other people's, not the
# worker's); a resolve stage merges origin/<base> into the job branch.
e2e_describe "after the clone was made, the origin's main gains a commit with a Co-Authored-By trailer; the launch's base fetch brings it into the clone's origin/main; the resolve worker merges origin/main"
sg_seed resolve
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: A Person <ap@example.invalid>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
fe_worker_says "worker-result=$SG_OK" "worker-script=git -c commit.gpgsign=false merge -q --no-ff --no-edit origin/main || exit 3"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "feat: m" "$(sg_git log -1 --format=%s refs/remotes/origin/main)" "the clone's origin/main after the launch"
e2e_expect_equal 1 "$(sg_git log --format=%B HEAD | grep -c 'Co-Authored-By: A Person')" "the job branch's history holds the merged commit's trailer"
fi

if sg_run_id SG-ATTR9; then
sg_new sg-attr9-base-moves-on-relaunch
# Source: the rule (commits origin/<base> holds are other people's); every
# launch copies the main checkout's origin refs into the clone before the
# claim (fetch_into_clone), so a relaunch that keeps J/stage-start-head
# still leaves out what origin/<base> holds at that relaunch.
e2e_describe "resolve attempt 1 leaves an untracked notes.txt and fails tree_dirty; the origin's main then gains a commit with a Co-Authored-By trailer; attempt 2 (cause row 39d, the start head kept) merges origin/main and passes"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'n\\n' > notes.txt; else git -c commit.gpgsign=false merge -q --no-ff --no-edit origin/main || exit 3; fi"
sg_run
sg_expect stage_failed "tree_dirty notes.txt"
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: A Person <ap@example.invalid>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal 1 "$(sg_git log --format=%B HEAD | grep -c 'Co-Authored-By: A Person')" "the job branch's history holds the merged commit's trailer"
fi

if sg_run_id SG-ATTR10; then
sg_new sg-attr10-same-origin-commit
# Source: the rule (the exclude list holds each origin commit once);
# write_stage_start reads origin/<base> and origin/<job branch> in turn.
e2e_describe "the main checkout's origin/<job branch> names the same commit as its origin/main, so the clone gets both refs at that commit; a resolve worker commits a plain message and the launch and stage go through"
sg_seed resolve
_fe_in_scratch sh -c 'cd "$1" && git update-ref "refs/remotes/origin/$2" refs/remotes/origin/main' _ "$E2E_REPO" "$SG_BRANCH" \
  || _e2e_result fail "origin/<job branch> in the main checkout"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix')"
sg_run
sg_expect stage_succeeded
e2e_expect_equal 1 "$(jq '.exclude | length' "$SG_J/stage-start-head")" "commits in the exclude list"
fi

if sg_run_id SG-ATTR11; then
sg_new sg-attr11-trailer-and-footer-forms
# Source: the rule as the review states it (P2-2, P2-3): a trailer key
# (Co-Authored-By or Claude-Session, any case) after optional whitespace,
# Unicode whitespace such as a no-break space included, with optional
# whitespace before the colon; or a line that is, after optional whitespace
# and an optional emoji, "Generated with" followed by "[Claude Code]" or
# "Claude Code"; and (the review's P3-1) the same after leading markdown
# list, quote or bold markers ("- ", "* ", "> ", "**"), with zero-width
# characters and byte order marks taken out and runs of whitespace
# collapsed, and a line that is only a https://claude.ai/code/session_ URL.
# Each form is one commit, so each must be named on its own.
e2e_describe "a resolve worker makes fourteen commits, one attribution form each: a Claude-Session trailer, a space before the colon, a no-break space before the key, a lower-case claude-session with no-break spaces, the bare 'Generated with Claude Code' footer, the indented emoji footer with the bracket, a lower-case bracket footer, a trailer as a list item, a quoted trailer, a bold trailer key, a zero-width space before the colon, a byte order mark before the key, a list item footer with runs of spaces, and a line that is only a Claude Code session URL"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit f1.txt 'fix: one' 'Claude-Session: https://claude.ai/code/session_x')
$(sg_attr_commit f2.txt 'fix: two' 'Co-Authored-By : A Person <ap@example.invalid>')
$(sg_attr_commit f3.txt 'fix: three' $'\xc2\xa0Co-Authored-By: A Person <ap@example.invalid>')
$(sg_attr_commit f4.txt 'fix: four' $'\xc2\xa0claude-session\xc2\xa0: x')
$(sg_attr_commit f5.txt 'fix: five' 'Generated with Claude Code')
$(sg_attr_commit f6.txt 'fix: six' '  🤖 Generated with [Claude Code](https://claude.ai/code)')
$(sg_attr_commit f7.txt 'fix: seven' 'generated with [claude code]')
$(sg_attr_commit f8.txt 'fix: eight' '- Co-Authored-By: A Person <ap@example.invalid>')
$(sg_attr_commit f9.txt 'fix: nine' '> claude-session: x')
$(sg_attr_commit f10.txt 'fix: ten' '**Co-Authored-By:** A Person <ap@example.invalid>')
$(sg_attr_commit f11.txt 'fix: eleven' $'Co-Authored-By\xe2\x80\x8b: A Person <ap@example.invalid>')
$(sg_attr_commit f12.txt 'fix: twelve' $'\xef\xbb\xbfCo-Authored-By: A Person <ap@example.invalid>')
$(sg_attr_commit f13.txt 'fix: thirteen' '*   Generated   with   [Claude Code](https://claude.com/claude-code)')
$(sg_attr_commit f14.txt 'fix: fourteen' 'https://claude.ai/code/session_01AbCdEf')"
sg_run
SG_WANT=""
for k in 13 12 11 10 9 8 7 6 5 4 3 2 1 0; do SG_WANT="$SG_WANT $(sg_short "HEAD~$k")"; done
sg_expect stage_failed "commit_attribution${SG_WANT}"
fi

if sg_run_id SG-ATTR12; then
sg_new sg-attr12-ordinary-generated-with
# Source: the review's two ordinary lines (P2-2): "generated with" and
# "claude" in a line that is not the Claude Code footer; and the rule's
# anchor: the footer's words after other text on the line are not the footer,
# a list item that mentions a trailer key mid-line is not a trailer, and a
# session URL inside a sentence is not a URL-only line. A trailer key written
# as a code span names the key, and "Claude Code" followed by "-gen" is
# another word, so neither is attribution (the review of 1841547d).
e2e_describe "a resolve worker makes eight commits whose messages say 'test(flow): fixtures regenerated with the claude stand-in', 'docs: output generated with claude-judge.sh', 'docs: drop the Generated with Claude Code footer from the template', a list item that mentions co-authored-by: mid-line, a sentence that holds a Claude Code session URL, a subject with snake_case words, an a* glob and an italic Note: before a mid-line co-authored-by:, a task box and an ordered item whose words hold underscores, a line that starts with Co-Authored-By: as a code span, and a body line 'Generated with Claude Code-gen tools from the schema'"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit f1.txt 'test(flow): fixtures regenerated with the claude stand-in')
$(sg_attr_commit f2.txt 'docs: a doc' 'docs: output generated with claude-judge.sh')
$(sg_attr_commit f3.txt 'docs: drop the Generated with Claude Code footer from the template')
$(sg_attr_commit f4.txt 'fix: four' '- this drops the co-authored-by: lines the old script added')
$(sg_attr_commit f5.txt 'fix: five' 'See https://claude.ai/code/session_01AbCdEf for the log.')
$(sg_attr_commit f6.txt 'refactor: rename the snake_case field co_authored_by')
$(sg_attr_commit f7.txt 'docs: list the files with the a* glob' '*Note:* the co-authored-by: lines are gone')
$(sg_attr_commit f8.txt 'fix: eight' '- [ ] check the __init__ file' '1. run claude_session_cleanup first')
$(sg_attr_commit f9.txt 'docs: nine' '`Co-Authored-By:` lines are dropped by the filter')
$(sg_attr_commit f10.txt 'docs: ten' 'Generated with Claude Code-gen tools from the schema')"
sg_run
sg_expect stage_succeeded
fi

# sg_msg_hex <commit> — the commit's message bytes (everything after the
# first empty line of `git cat-file commit`), as hex: no tool on the way
# adds or drops a line end.
sg_msg_hex() {
  sg_git cat-file commit "$1" | perl -0777 -ne 'my ($h, $m) = split /\n\n/, $_, 2; print unpack("H*", $m // "")'
}
# sg_hex <printf format> — the bytes printf writes, as hex.
sg_hex() { printf "$1" | od -An -tx1 | tr -d ' \n'; }
# sg_idents <commit> — the commit's author and committer lines, as stored.
sg_idents() { sg_git cat-file commit "$1" | grep -E '^(author|committer) '; }
# sg_tree_state_lines <file> — worker-script lines (or a test's own, run in
# the clone) that write to <file> one checksum over the clone's status
# (porcelain v1, -z, untracked files listed), its unstaged and staged diffs
# and notes.txt: the working tree and index as a person sees them, with no
# commit id in it.
sg_tree_state_lines() {
  printf '{ git status --porcelain=v1 -z --untracked-files=all; git diff; git diff --cached; cat notes.txt; } 2>&1 | cksum > %q\n' "$1"
}
# sg_repairs <kind> — the stage_repair events of that kind, one line each:
# "<old head> <new head>".
sg_repairs() { jq -r --arg k "$1" 'select(.type == "stage_repair" and .kind == $k) | "\(.old_head) \(.new_head)"' "$SG_J/events.jsonl" 2>/dev/null; }
SG_SID=44444444-4444-4444-8444-444444444444

if sg_run_id SG-ATTR13; then
sg_new sg-attr13-repair-resume
# Source: the lead's decision on the review's P2-a and P2-b: after a
# commit_attribution failure, the engine, not the worker, removes the
# flagged lines before it relaunches the stage. It rewrites only the
# messages of the commits in the stage's range (start head..HEAD, less the
# origin commits) that carry such a line, removes only those lines, and
# makes each later commit of the range again with its own message, tree,
# parents (a merge keeps its second parent) and author and committer lines;
# the working tree and the index are not touched. Expected bytes are built
# here: the flagged message "fix: a\n\nCo-Authored-By: ...\n" without its
# trailer line is "fix: a\n\n"; the plain commit's message, made with
# commit-tree from a file, is "fix: b\n\nbody" with no line end.
e2e_describe "the origin's main gains a commit with someone's Co-Authored-By trailer; resolve attempt 1 commits a.txt with a Co-Authored-By trailer, then b.txt with the message 'fix: b<LF><LF>body' (no line end, its own author and committer), then merges origin/main, then leaves a staged change to src/a.txt, an unstaged change to src/x.txt and an untracked notes.txt, and fails commit_attribution naming the first commit; attempt 2 (row 39, a resume) first records the tree's state, then puts the tree back to HEAD"
sg_seed resolve "" "d['sessions'] = {'resolve': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: A Person <ap@example.invalid>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
printf 'fix: b\n\nbody' > "$E2E_DIR/msg-b"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit a.txt 'fix: a' 'Co-Authored-By: Probe <probe@example.invalid>')
printf 'b\\n' > b.txt && git add b.txt || exit 3
C=\$(GIT_AUTHOR_NAME='Author B' GIT_AUTHOR_EMAIL=ab@example.invalid GIT_AUTHOR_DATE='1700000000 +0130' GIT_COMMITTER_NAME='Committer B' GIT_COMMITTER_EMAIL=cb@example.invalid GIT_COMMITTER_DATE='1700000100 -0500' git commit-tree \"\$(git write-tree)\" -p HEAD -F $(printf %q "$E2E_DIR/msg-b")) && git update-ref HEAD \"\$C\" || exit 3
git -c commit.gpgsign=false merge -q --no-ff -m 'Merge origin/main' origin/main || exit 3
printf 'staged\\n' > src/a.txt && git add src/a.txt && printf 'unstaged\\n' > src/x.txt && printf 'n\\n' > notes.txt || exit 3
else
$(sg_tree_state_lines "$E2E_DIR/state-2")
git reset -q && git checkout -q -- . && rm -f notes.txt || exit 3
fi"
sg_run
SG_A=$(sg_git rev-parse HEAD~2); SG_B=$(sg_git rev-parse HEAD~1); SG_M=$(sg_git rev-parse HEAD)
sg_expect stage_failed "commit_attribution ${SG_A:0:12}"
_fe_in_scratch sh -c "cd \"\$1\" && $(sg_tree_state_lines "$E2E_DIR/state-1")" _ "$SG_WT" || _e2e_result fail "the tree's state after attempt 1"
SG_SIDE=$(sg_git rev-parse "$SG_M^2"); SG_START=$(sg_git rev-parse "$SG_A^")
SG_TREES="$(sg_git rev-parse "$SG_A^{tree}" "$SG_B^{tree}" "$SG_M^{tree}" | tr '\n' ' ')"
SG_IDS_A=$(sg_idents "$SG_A"); SG_IDS_B=$(sg_idents "$SG_B"); SG_IDS_M=$(sg_idents "$SG_M")
SG_HEX_B=$(sg_msg_hex "$SG_B"); SG_HEX_M=$(sg_msg_hex "$SG_M")
fe_directive "$SG_KEY-resolve-2" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal "$(cat "$E2E_DIR/state-1")" "$(cat "$E2E_DIR/state-2" 2>/dev/null)" "the tree's status, diffs and untracked file when attempt 2 starts, as attempt 1 left them"
e2e_expect_equal "refs/heads/$SG_BRANCH" "$(sg_git symbolic-ref -q HEAD)" "HEAD is still the job branch"
e2e_expect_equal "$SG_TREES" "$(sg_git rev-parse 'HEAD~2^{tree}' 'HEAD~1^{tree}' 'HEAD^{tree}' | tr '\n' ' ')" "the three commits' trees"
e2e_expect_equal "$SG_START $SG_SIDE" "$(sg_git rev-parse HEAD~2^ HEAD^2 | tr '\n' ' ' | sed 's/ $//')" "the first commit's parent (the start head) and the merge's second parent (origin/main)"
e2e_expect_equal "$SG_IDS_A|$SG_IDS_B|$SG_IDS_M" "$(sg_idents HEAD~2)|$(sg_idents HEAD~1)|$(sg_idents HEAD)" "the author and committer lines of the three commits"
e2e_expect_equal "$(sg_hex 'fix: a\n\n')" "$(sg_msg_hex HEAD~2)" "the flagged commit's message bytes, without the trailer line"
e2e_expect_equal "$(sg_hex 'fix: b\n\nbody')|$(sg_hex 'fix: b\n\nbody')" "$SG_HEX_B|$(sg_msg_hex HEAD~1)" "the plain commit's message bytes (before the repair, and after it)"
e2e_expect_equal "$SG_HEX_M" "$(sg_msg_hex HEAD)" "the merge commit's message bytes"
e2e_expect_equal "no no no" "$(for c in "$SG_A" "$SG_B" "$SG_M"; do sg_git merge-base --is-ancestor "$c" HEAD && printf 'yes ' || printf 'no '; done | sed 's/ $//')" "the old commits are no longer on the branch"
e2e_expect_equal 1 "$(sg_git log --format=%B HEAD | grep -c 'Co-Authored-By: A Person')" "the merged commit from origin/main keeps its trailer"
e2e_expect_equal "$SG_M $(sg_git rev-parse HEAD)" "$(sg_repairs commit_attribution)" "the stage_repair event's old and new head"
e2e_expect_equal 1 "$(grep -c "^Before this run the factory removed the attribution lines from this stage's commit messages" "$E2E_BIN/claude-stdin-2.txt")" "the resume prompt's fixed sentence on the repair"
fi

if sg_run_id SG-ATTR14; then
sg_new sg-attr14-repair-origin-moved
# Source: the lead's decision: the commits left out are the origin commits
# the stage-start-head file lists when the repair runs, so a commit that
# reached origin/<job branch> between the failure and the relaunch is not
# rewritten; and (the review's P2-a) nothing is added after the slash
# command of a fresh relaunch, so the row 39d prompt equals the first one.
e2e_describe "resolve attempt 1 commits one.txt with a Claude-Session trailer, then two.txt with the Claude Code footer, and fails commit_attribution naming both; then the main checkout's origin/<job branch> is set to the first commit; attempt 2 (row 39d, fresh) changes nothing"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit one.txt 'fix: one' 'Claude-Session: https://claude.ai/code/session_x')
$(sg_attr_commit two.txt 'fix: two' '🤖 Generated with [Claude Code](https://claude.com/claude-code)')
fi"
sg_run
SG_ONE=$(sg_git rev-parse HEAD~1); SG_TWO=$(sg_git rev-parse HEAD)
sg_expect stage_failed "commit_attribution ${SG_ONE:0:12} ${SG_TWO:0:12}"
_fe_in_scratch sh -c 'cd "$1" && git fetch -q "$2" "refs/heads/$3:refs/e2e/clone" && git update-ref "refs/remotes/origin/$3" "$4"' _ "$E2E_REPO" "$SG_WT" "$SG_BRANCH" "$SG_ONE" \
  || _e2e_result fail "origin/<job branch> in the main checkout"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_ONE" "$(sg_git rev-parse HEAD~1)" "the commit origin/<job branch> holds is kept as it is"
e2e_expect_equal "$(sg_hex 'fix: two\n\n')" "$(sg_msg_hex HEAD)" "the second commit's message bytes, without the footer line"
e2e_expect_equal "" "$(cmp "$E2E_BIN/claude-stdin-1.txt" "$E2E_BIN/claude-stdin-2.txt" 2>&1)" "the row 39d prompt is the first launch's prompt, byte for byte"
fi

if sg_run_id SG-ATTR15; then
sg_new sg-attr15-repair-stage-committed
# Source: the lead's decision on the review's P2-b: after a stage_committed
# failure the engine makes one commit, with the finalize commit's identity,
# that puts each disallowed committed path back to its state at the stage's
# start head (deleted when it was absent there), and leaves every other
# path, the allowed journal included, as it is.
e2e_describe "open_pr attempt 1 makes one commit that changes src/x.txt, adds new.txt and adds a PR notes section to the end of the journal (after the approved spec sections), writes a valid out/pr.md, and fails stage_committed; attempt 2 (row 39d, fresh) writes out/pr.md again and nothing else"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 'pr edit\\n' > src/x.txt && printf 'new\\n' > new.txt && printf '\\n## PR notes\\n\\nA pr note.\\n' >> $SG_JOURNAL || exit 3
git add src/x.txt new.txt $SG_JOURNAL && git -c commit.gpgsign=false commit -q -m 'pr: edits' || exit 3
fi"
sg_run
SG_H1=$(sg_head)
sg_expect stage_failed "stage_committed new.txt src/x.txt"
fe_directive "$SG_KEY-open_pr-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
sg_expect stage_succeeded "" "$SG_KEY-open_pr-2"
e2e_expect_equal "$(sg_git rev-parse "$SG_H0:src/x.txt")" "$(sg_git rev-parse HEAD:src/x.txt)" "src/x.txt at HEAD is its start-head blob"
e2e_expect_equal no "$(sg_git cat-file -e HEAD:new.txt 2>/dev/null && echo yes || echo no)" "new.txt is in HEAD"
e2e_expect_equal "$(sg_git rev-parse "$SG_H1:$SG_JOURNAL")" "$(sg_git rev-parse "HEAD:$SG_JOURNAL")" "the journal at HEAD keeps attempt 1's section"
e2e_expect_equal "$SG_H1" "$(sg_git rev-parse HEAD~1)" "attempt 1's commit stays, under the engine's commit"
e2e_expect_equal "$(sg_git log -1 --format='%an <%ae>' "$SG_H0")" "$(sg_git log -1 --format='%an <%ae>' HEAD)" "the repair commit's author (the finalize identity)"
e2e_expect_equal "x" "$(cat "$SG_WT/src/x.txt")" "src/x.txt in the working tree"
e2e_expect_equal "" "$(sg_git status --porcelain)" "the clone is clean"
e2e_expect_equal "$SG_H1 $(sg_head)" "$(sg_repairs stage_committed)" "the stage_repair event's old and new head"
fi

if sg_run_id SG-ATTR16; then
sg_new sg-attr16-repair-keeps-uncommitted
# Source: the rule this repair follows for a disallowed path with
# uncommitted changes on a resume: the engine's commit still puts the
# committed path back, but the path's index entry and working-tree file are
# left as the worker left them, so no uncommitted work is lost; the path is
# then dirty against the new HEAD, and the stage fails tree_dirty on it
# until the worker deals with it.
e2e_describe "open_pr attempt 1 commits a change to src/x.txt, then changes src/x.txt again without committing, and fails stage_committed; attempt 2 (row 39, a resume) does nothing"
sg_seed open_pr "" "d['sessions'] = {'open_pr': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
fe_seed_spec "$SG_WT" "$SG_KEY"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 'pr edit\\n' > src/x.txt && git -c commit.gpgsign=false commit -q -m x -- src/x.txt && printf 'second edit\\n' > src/x.txt || exit 3
fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fe_directive "$SG_KEY-open_pr-2" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
sg_expect stage_failed "tree_dirty src/x.txt" "$SG_KEY-open_pr-2"
e2e_expect_equal "second edit" "$(cat "$SG_WT/src/x.txt")" "src/x.txt in the working tree keeps the uncommitted edit"
e2e_expect_equal "$(sg_git rev-parse "$SG_H0:src/x.txt")" "$(sg_git rev-parse HEAD:src/x.txt)" "src/x.txt at HEAD is its start-head blob"
e2e_expect_equal "src/x.txt" "$(jq -r 'select(.type == "stage_repair") | .kept_dirty[]?' "$SG_J/events.jsonl" 2>/dev/null)" "the event names the path whose uncommitted change was kept"
e2e_expect_equal 1 "$(grep -c '^Before this run the factory added a commit that puts the files this stage may not commit back' "$E2E_BIN/claude-stdin-2.txt")" "the resume prompt's fixed sentence on the repair"
fi

# sg_person <gpg program or empty> — the person's global git config names
# Person One, and, with a program, sets commit.gpgSign with that program;
# the clone's own identity is removed (SG-ID1's setup), so an engine commit
# can only take the person's identity through the job's gh gitconfig; with a
# program, the clone's own commit.gpgsign=false (the test clone's setting) is
# removed too, so the person's setting is the one git reads.
sg_person() {
  printf '[user]\n\tname = Person One\n\temail = p1@example.invalid\n' >> "$E2E_HOME/.gitconfig"
  if [ -n "$1" ]; then
    printf '\tsigningKey = ABCDEF\n[commit]\n\tgpgSign = true\n[gpg]\n\tprogram = %s\n' "$1" >> "$E2E_HOME/.gitconfig"
    sg_git config --unset commit.gpgsign
  fi
  sg_git config --unset user.name
  sg_git config --unset user.email
  cp "$SG_WT/.git/config" "$SG_J/clone-config/config"
}
# sg_fake_gpg <ok|fail> — $E2E_DIR/gpg-<ok|fail>: a gpg stand-in that signs
# (prints the status line git waits for and an armoured block) or fails.
sg_fake_gpg() {
  if [ "$1" = ok ]; then
    printf '%s\n' '#!/bin/sh' 'cat > /dev/null' "echo '[GNUPG:] SIG_CREATED D 1 8 00 1700000000 ABCDEF' >&2" \
      "printf '%s\\n' '-----BEGIN PGP SIGNATURE-----' '' 'ZmFrZQ==' '-----END PGP SIGNATURE-----'" > "$E2E_DIR/gpg-ok"
  else
    printf '%s\n' '#!/bin/sh' 'cat > /dev/null' 'echo "the stand-in signer fails" >&2' 'exit 1' > "$E2E_DIR/gpg-fail"
  fi
  chmod +x "$E2E_DIR/gpg-$1"
}
# sg_wc <commit> — W: the worker's own commit identity flags for git.
SG_WC="-c commit.gpgsign=false -c user.name=Worker -c user.email=w@example.invalid"

if sg_run_id SG-ATTR17; then
sg_new sg-attr17-restore-identity-signing
# Source: the lead's decision: the stage_committed repair commit has the
# finalize commit's identity and signing, which the job's gh gitconfig
# carries from the person's global git config (design-step D-15).
e2e_describe "the person's global git config names Person One and signs commits with a stand-in signer; the clone has no identity of its own; open_pr attempt 1 commits a change to src/x.txt as Worker and fails stage_committed; attempt 2 (row 39d) writes out/pr.md"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
sg_fake_gpg ok
sg_person "$E2E_DIR/gpg-ok"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'pr edit\\n' > src/x.txt && git $SG_WC commit -q -m x -- src/x.txt || exit 3; fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fe_directive "$SG_KEY-open_pr-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
sg_expect stage_succeeded "" "$SG_KEY-open_pr-2"
e2e_expect_equal "Person One <p1@example.invalid>|Person One <p1@example.invalid>" "$(sg_git log -1 --format='%an <%ae>|%cn <%ce>' HEAD)" "the repair commit's author and committer"
e2e_expect_equal 1 "$(sg_git cat-file commit HEAD | grep -c '^gpgsig ')" "signature headers on the repair commit"
fi

if sg_run_id SG-ATTR18; then
sg_new sg-attr18-rewrite-signing
# Source: the lead's decision: the rewritten commits follow commit.gpgSign
# as the finalize commit does; the committer line is kept.
e2e_describe "the person's global git config signs commits with a stand-in signer; resolve attempt 1 commits fix.txt as Worker with a Co-Authored-By trailer and fails commit_attribution; attempt 2 (row 39d) changes nothing"
sg_seed resolve
sg_fake_gpg ok
sg_person "$E2E_DIR/gpg-ok"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'f\\n' > fix.txt && git add fix.txt && git $SG_WC commit -q -m 'fix: a fix' -m 'Co-Authored-By: Probe <probe@example.invalid>' || exit 3; fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
SG_IDS=$(sg_idents HEAD)
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_IDS" "$(sg_idents HEAD)" "the rewritten commit's author and committer lines"
e2e_expect_equal 1 "$(sg_git cat-file commit HEAD | grep -c '^gpgsig ')" "signature headers on the rewritten commit"
fi

if sg_run_id SG-ATTR19; then
sg_new sg-attr19-rewrite-signer-fails
# Source: the lead's decision (signing as finalize does) and the rule that a
# repair git refuses moves nothing and is recorded: the branch keeps its
# commits, a stage_repair_failed event names the kind, and the stage fails
# commit_attribution as before.
e2e_describe "the person's global git config signs commits with a stand-in signer that fails; resolve attempt 1 commits fix.txt with a Co-Authored-By trailer and fails commit_attribution; attempt 2 (row 39d) changes nothing"
sg_seed resolve
sg_fake_gpg fail
sg_person "$E2E_DIR/gpg-fail"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'f\\n' > fix.txt && git add fix.txt && git $SG_WC commit -q -m 'fix: a fix' -m 'Co-Authored-By: Probe <probe@example.invalid>' || exit 3; fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_OLD" "$(sg_head)" "HEAD (the branch did not move)"
e2e_expect_equal "commit_attribution" "$(jq -r 'select(.type == "stage_repair_failed") | .kind' "$SG_J/events.jsonl" 2>/dev/null)" "the stage_repair_failed event's kind"
e2e_expect_equal "" "$(sg_repairs commit_attribution)" "stage_repair events"
fi

if sg_run_id SG-ATTR20; then
sg_new sg-attr20-rewrite-read-back
# Source: the rule that each new commit is read back and compared before the
# branch moves. git commit-tree turns a message byte that is not UTF-8 into
# UTF-8 (it takes the message as Latin-1; checked on git 2.56.1), so a
# commit whose stored message holds such a byte cannot be made again with
# the same bytes; the repair must stop with nothing moved. The worker writes
# that commit object with hash-object, since commit-tree would convert it.
e2e_describe "resolve attempt 1 commits one.txt with a Co-Authored-By trailer, then two.txt with the message 'fix: two <0xff>' written as a raw commit object, and fails commit_attribution naming the first; attempt 2 (row 39d) changes nothing"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit one.txt 'fix: one' 'Co-Authored-By: Probe <probe@example.invalid>')
printf 't\\n' > two.txt && git add two.txt && T=\$(git write-tree) && P=\$(git rev-parse HEAD) || exit 3
C=\$(printf 'tree %s\\nparent %s\\nauthor W <w@example.invalid> 1700000000 +0000\\ncommitter W <w@example.invalid> 1700000000 +0000\\n\\nfix: two \\377\\n' \"\$T\" \"\$P\" | git hash-object -t commit -w --stdin) && git update-ref HEAD \"\$C\" || exit 3
fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution $(sg_short HEAD~1)"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_failed "commit_attribution $(sg_short HEAD~1)" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_OLD" "$(sg_head)" "HEAD (the branch did not move)"
e2e_expect_equal "commit_attribution repair_read_back" "$(jq -r 'select(.type == "stage_repair_failed") | "\(.kind) \(.reason | split(" ")[0])"' "$SG_J/events.jsonl" 2>/dev/null)" "the stage_repair_failed event's kind and reason"
fi

if sg_run_id SG-ATTR21; then
sg_new sg-attr21-lone-cr
# Source: the review's P3-2 and the lead's rule that the check, the repair,
# P1 and the pr.md filter split a message into lines the same way. The
# choice is universal newlines on the raw bytes (CR LF, a lone CR and a lone
# LF each end a line), so the message "subject<CR><CR>Co-Authored-By: C
# <c@example.invalid><CR>" holds a trailer line; without it the line ends
# kept are "subject<CR><CR>", built here by hand. The worker writes the
# commit with hash-object, as SG-ATTR20 does, so no tool changes its bytes.
e2e_describe "resolve attempt 1 commits one.txt with the message 'subject<CR><CR>Co-Authored-By: C <c@example.invalid><CR>' written as a raw commit object and fails commit_attribution naming it; attempt 2 (row 39d) changes nothing"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 't\\n' > one.txt && git add one.txt && T=\$(git write-tree) && P=\$(git rev-parse HEAD) || exit 3
C=\$(printf 'tree %s\\nparent %s\\nauthor W <w@example.invalid> 1700000000 +0000\\ncommitter W <w@example.invalid> 1700000000 +0000\\n\\nsubject\\r\\rCo-Authored-By: C <c@example.invalid>\\r' \"\$T\" \"\$P\" | git hash-object -t commit -w --stdin) && git update-ref HEAD \"\$C\" || exit 3
fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal "$(sg_hex 'subject\r\r')" "$(sg_msg_hex HEAD)" "the repaired commit's message bytes, without the trailer line"
e2e_expect_equal "$SG_OLD $(sg_head)" "$(sg_repairs commit_attribution)" "the stage_repair event's old and new head"
fi

if sg_run_id SG-ATTR22; then
sg_new sg-attr22-encoding-header
# Source: the review's P3-3: git commit-tree writes an encoding header when
# i18n.commitEncoding names another encoding (checked on git 2.56.1), so a
# repair under that setting would add a header the old commit did not have.
# The lead's rule: the read-back compares the header names (gpgsig and
# mergetag left out, which the repair does not keep) and refuses the repair
# with nothing moved. The worker's own commit is made with the setting
# overridden to UTF-8, so it has no encoding header.
e2e_describe "the clone's config sets i18n.commitEncoding to ISO-8859-1; resolve attempt 1 commits fix.txt (with the setting overridden to UTF-8) with a Co-Authored-By trailer and fails commit_attribution; attempt 2 (row 39d) changes nothing"
sg_seed resolve
sg_git config i18n.commitEncoding ISO-8859-1
cp "$SG_WT/.git/config" "$SG_J/clone-config/config"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'f\\n' > fix.txt && git add fix.txt && git -c i18n.commitEncoding=UTF-8 -c commit.gpgsign=false commit -q -m 'fix: a fix' -m 'Co-Authored-By: Probe <probe@example.invalid>' || exit 3; fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
e2e_expect_equal 0 "$(sg_git cat-file commit HEAD | grep -c '^encoding ')" "encoding headers on the worker's commit"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_OLD" "$(sg_head)" "HEAD (the branch did not move)"
e2e_expect_equal "commit_attribution repair_header_changed" "$(jq -r 'select(.type == "stage_repair_failed") | "\(.kind) \(.reason | split(" ")[0])"' "$SG_J/events.jsonl" 2>/dev/null)" "the stage_repair_failed event's kind and reason"
fi

if sg_run_id SG-ATTR23; then
sg_new sg-attr23-markdown-forms
# Source: the review's P3-4 (eight lines the matcher missed) and the lead's
# rule: a line is read as markdown before the anchored rules apply. Leading
# block markers go (a quote ">", a bullet "-", "+" or "*", an ordered "N."
# or "N)", a task box "[ ]" or "[x]"), then every *, _ and ` character, the
# zero-width characters and the byte order mark, and runs of whitespace
# become one space. Each line is one commit, so each must be named.
e2e_describe "a resolve worker makes eight commits, one line form each: an italic trailer in underscores, an italic trailer in asterisks, a bold footer after the emoji, a __bold__ trailer key, an italic key before the colon, a '+ ' list item, a '1. ' list item and a '- [ ] ' task box"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit f1.txt 'fix: one' '_Co-Authored-By: A Person <ap@example.invalid>_')
$(sg_attr_commit f2.txt 'fix: two' '*Co-Authored-By: A Person <ap@example.invalid>*')
$(sg_attr_commit f3.txt 'fix: three' '🤖 **Generated with [Claude Code](https://claude.com/claude-code)**')
$(sg_attr_commit f4.txt 'fix: four' '__Co-Authored-By__: A Person <ap@example.invalid>')
$(sg_attr_commit f5.txt 'fix: five' '*Claude-Session*: https://claude.ai/code/session_x')
$(sg_attr_commit f6.txt 'fix: six' '+ Co-Authored-By: A Person <ap@example.invalid>')
$(sg_attr_commit f7.txt 'fix: seven' '1. Co-Authored-By: A Person <ap@example.invalid>')
$(sg_attr_commit f8.txt 'fix: eight' '- [ ] Co-Authored-By: A Person <ap@example.invalid>')"
sg_run
SG_WANT=""
for k in 7 6 5 4 3 2 1 0; do SG_WANT="$SG_WANT $(sg_short "HEAD~$k")"; done
sg_expect stage_failed "commit_attribution${SG_WANT}"
fi

if sg_run_id SG-ATTR24; then
sg_new sg-attr24-restore-keeps-staged
# Source: restore_paths' rule (a path with an uncommitted change keeps its
# index entry and file), for the case the working-tree check alone cannot
# see: a staged change whose working file was put back to HEAD's content.
# The status of src/x.txt is MM before the repair (HEAD "pr edit", index
# "staged edit", file "pr edit") and MM after it (HEAD "x").
e2e_describe "open_pr attempt 1 commits src/x.txt as 'pr edit', stages 'staged edit' and writes 'pr edit' back to the file, and fails stage_committed; attempt 2 (row 39, a resume) records src/x.txt's status and staged blob"
sg_seed open_pr "" "d['sessions'] = {'open_pr': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
fe_seed_spec "$SG_WT" "$SG_KEY"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 'pr edit\\n' > src/x.txt && git -c commit.gpgsign=false commit -q -m x -- src/x.txt && printf 'staged edit\\n' > src/x.txt && git add src/x.txt && printf 'pr edit\\n' > src/x.txt || exit 3
else
{ git status --porcelain=v1 -- src/x.txt; git rev-parse :src/x.txt; } > $(printf %q "$E2E_DIR/state-2") 2>&1
fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
e2e_expect_equal "MM src/x.txt" "$(sg_git status --porcelain=v1 -- src/x.txt)" "src/x.txt's status after attempt 1"
SG_STAGED=$(printf 'staged edit\n' | _fe_in_scratch git -C "$SG_WT" hash-object --stdin)
fe_directive "$SG_KEY-open_pr-2" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
e2e_expect_equal "MM src/x.txt
$SG_STAGED" "$(cat "$E2E_DIR/state-2" 2>&1)" "src/x.txt's status and staged blob when attempt 2 starts"
e2e_expect_equal "$(sg_git rev-parse "$SG_H0:src/x.txt")" "$(sg_git rev-parse HEAD:src/x.txt)" "src/x.txt at HEAD is its start-head blob"
e2e_expect_equal "src/x.txt" "$(jq -r 'select(.type == "stage_repair") | .kept_dirty[]?' "$SG_J/events.jsonl" 2>/dev/null)" "the event names the path whose uncommitted change was kept"
fi

if sg_run_id SG-ATTR25; then
sg_new sg-attr25-restore-from-start
# Source: restore_paths' rule: a path goes back to its state at the stage's
# start head. With two commits in the attempt the start head is HEAD~2, not
# HEAD^, whose src/x.txt is the first commit's "one".
e2e_describe "open_pr attempt 1 commits src/x.txt as 'one', then as 'two', and fails stage_committed; attempt 2 (row 39d, fresh) writes out/pr.md again and nothing else"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 'one\\n' > src/x.txt && git -c commit.gpgsign=false commit -q -m one -- src/x.txt || exit 3
printf 'two\\n' > src/x.txt && git -c commit.gpgsign=false commit -q -m two -- src/x.txt || exit 3
fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
fe_directive "$SG_KEY-open_pr-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
sg_expect stage_succeeded "" "$SG_KEY-open_pr-2"
e2e_expect_equal "$(sg_git rev-parse "$SG_H0:src/x.txt")" "$(sg_git rev-parse HEAD:src/x.txt)" "src/x.txt at HEAD is its start-head blob"
e2e_expect_equal "x" "$(cat "$SG_WT/src/x.txt")" "src/x.txt in the working tree"
fi

# ---------------------------------------------------------------- SG-REPL2
if sg_run_id SG-REPL2; then
sg_new sg-repl2-replaced-blob
# Source: design-step D-32 (spec_hash reads the committed blob, not a
# replacement).
e2e_describe "the committed journal's ## Specification differs from the approved text; a replace ref maps its blob to the approved text"
sg_seed spec
mkdir -p "$SG_WT/.decisions"
printf '## Specification\n\n<!-- flow-factory job=issue-7-j1 -->\nCommitted text.\n' > "$SG_WT/$SG_JOURNAL"
sg_git add "$SG_JOURNAL"
sg_git commit -q -m committed
SO_BLOB=$(sg_git rev-parse "HEAD:$SG_JOURNAL")
SO_APPROVED=$(printf '## Specification\n\n<!-- flow-factory job=issue-7-j1 -->\nApproved text.\n' | _fe_in_scratch git -C "$SG_WT" hash-object -w --stdin)
sg_git replace "$SO_BLOB" "$SO_APPROVED"
SO_WANT=$(printf '## Specification\nCommitted text.\n## Factory criteria\n<absent>\n## Design\n<absent>\n' | shasum -a 256 | cut -d' ' -f1)
fe_py "import _flow_factory_spec as S
print(S.spec_hash('$SG_F', '$SG_WT', '$SG_J/clone-config', 'HEAD', 7, 'issue-7-j1'))"
e2e_expect_equal "$SO_WANT" "$E2E_OUT" "spec_hash at HEAD ($E2E_ERR)"
fi

sg_mask_ids

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_sg_unknown=""
for _sg_id in ${SG_ONLY:-}; do
  case "$_sg_ran" in *" $_sg_id "*) ;; *) _sg_unknown="$_sg_unknown $_sg_id" ;; esac
done
if [ -n "$_sg_unknown" ]; then
  _flow_test_begin "SG_ONLY names only scenarios of this file"
  e2e_new sg-only-unknown-id
  e2e_describe "SG_ONLY='${SG_ONLY}' names ids that are not scenarios of this file:$_sg_unknown"
  for _sg_id in $_sg_unknown; do
    _e2e_result fail "SG_ONLY names $_sg_id, which is not a scenario of this file"
  done
fi
