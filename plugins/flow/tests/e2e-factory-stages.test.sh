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
#          check reads the forged index (D-14), or builds its index from
#          the clone's own object store, where a forged subtree object hides
#          an edit (1e design-step E-02, E-08; SG-DIRTY11)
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
#   SG-F11 the engine changes the job branch itself after a
#          commit_attribution or stage_committed failure; in/stage-feedback.md
#          is missing at the next launch, names commits origin holds or a
#          plain commit, leaves a worker-written line or path outside its
#          fence, stays after the stage passes, once the commits are fixed
#          or at a stage entry, or is missing after an attempt that ended
#          with no result while the commits are still flagged; the resume
#          prompt does not name it or names it when it is absent; a
#          command a fresh relaunch runs does not tell the worker to read
#          it; a retry that fixed nothing passes (SG-FEED1 to SG-FEED5,
#          SG-FEED8); a long line or many commits make the file pass its
#          cap or lose its instructions, many paths are counted without
#          their quote, or a path that is not UTF-8 stops the launch
#          (SG-FEED6, SG-FEED7, SG-FEED9); the check and the other readers split a
#          message into lines differently, so a line after a lone CR is
#          missed (SG-ATTR21); a trailer or footer written with other
#          markdown (italic, __bold__, a "+ ", "1. " or task-box list item)
#          is missed, or an ordinary line with underscores or asterisks is
#          flagged (SG-ATTR23, SG-ATTR12); a human Co-authored-by trailer, a
#          sentence that starts with Co-Authored-By: (also one naming
#          Claude) or a Generated with Claude Code sentence that goes on is
#          flagged, or a footer with a full stop, in <sub> tags or with
#          :robot:, a session URL as a markdown link, or a key spelled with
#          a Unicode hyphen is missed (SG-ATTR12, SG-ATTR23); a key inside a
#          <code> or <tt> span, a Claude-Session: sentence, a human trailer
#          with text after its address or a footer sentence after a heading
#          marker is flagged, or a Claude trailer followed by punctuation,
#          <br> or more text, written without angle brackets or with no
#          name, a footer in <p> tags, after a heading marker or followed by
#          <br>, or a key spelled with an em dash or a fullwidth colon is
#          missed (SG-ATTR12, SG-ATTR23); a Co-Authored-By: sentence with
#          words after the address, a name with punctuation or of more than
#          four words, or a Claude-Session: value of one plain word is
#          flagged, or a Claude trailer written with HTML entities, a
#          session URL in <kbd> tags or a Claude-Session URL followed by
#          more words is missed (SG-ATTR12, SG-ATTR23)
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
# la_launch, la_wait; now shared in tests/lib/factory-engine-launch-e2e.sh),
# copied and widened to every worker stage.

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

# ---------------------------------------------------------------- SG-DIRTY11
if sg_run_id SG-DIRTY11; then
sg_new sg-dirty11-forged-subtree
# Source: 1e's design-step E-08 (the launcher's working-tree half compares
# the clone's working tree with an index built by `read-tree H` in the main
# checkout, not from the clone's HEAD) and E-02 (the clone's object store is
# worker-writable, so every tree a check reads is read in the main
# checkout); the refusal is SG-DIRTY10's (1c's launch check:
# worker_config_loading, exit 5, no claude launch). git checks the hash of
# the root tree that `read-tree HEAD` peels the commit to, but not of a
# subtree it then reads (tried with git 2.56.1 in a throwaway repository), so
# the test replaces the loose object file of HEAD's docs tree. The build
# commits docs/notes.txt so that tree is a loose object of the clone, and the
# head step has already copied H, with its true docs tree, into the main
# checkout, so the next launch's copy of HEAD fetches nothing.
e2e_describe "a build that commits docs/notes.txt succeeds; the test then edits tracked docs/CLAUDE.md in the clone and replaces the loose object file of HEAD's docs tree with a tree that lists the edited blob, so an index read from HEAD in the clone matches the working tree; the next launch is refused"
SG_BASE='mkdir -p docs && printf "base rules\n" > docs/CLAUDE.md && git add docs && git commit -q -m docs'
sg_seed build
unset SG_BASE
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=printf 'notes\n' > docs/notes.txt && git add docs/notes.txt && git -c commit.gpgsign=false commit -q -m notes || exit 3"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
SG_H=$(sg_head)
e2e_expect_equal "$SG_H" "$(sg_res '.head // "none"')" "the result's head (the head step copied it into the main checkout)"
# The forge, run by the test in the clone: the edited blob, a tree built
# from HEAD with docs/CLAUDE.md pointing at it, and that tree's docs entry
# copied over the loose file of HEAD's docs tree.
_fe_in_scratch bash -c 'cd "$1" || exit 3
printf "worker rules\n" > docs/CLAUDE.md
z=$(git hash-object -w docs/CLAUDE.md) && td=$(git rev-parse HEAD:docs) || exit 3
[ -f ".git/objects/${td:0:2}/${td:2}" ] || { echo "HEAD:docs is not a loose object" > "$2/forge.txt"; exit 3; }
GIT_INDEX_FILE="$2/forge-index" git read-tree HEAD || exit 3
GIT_INDEX_FILE="$2/forge-index" git update-index --cacheinfo "100644,$z,docs/CLAUDE.md" || exit 3
tf=$(GIT_INDEX_FILE="$2/forge-index" git write-tree) && tfd=$(git rev-parse "$tf:docs") || exit 3
chmod u+w ".git/objects/${td:0:2}/${td:2}" && cp ".git/objects/${tfd:0:2}/${tfd:2}" ".git/objects/${td:0:2}/${td:2}" || exit 3
printf "forged docs tree %s with the bytes of %s\n" "$td" "$tfd" > "$2/forge.txt"' _ "$SG_WT" "$E2E_DIR" \
  || _e2e_result fail "the test's forge of HEAD's docs tree ($(cat "$E2E_DIR/forge.txt" 2>/dev/null))"
{ printf 'forge: '; cat "$E2E_DIR/forge.txt" 2>/dev/null || echo none; } | _e2e_art
# The two indexes differ: built from HEAD in the clone, docs/CLAUDE.md is
# the edited blob and the clone's working tree shows no change; built from H
# in the main checkout, it is the base blob and the working tree differs.
SG_ZB=$(printf 'worker rules\n' | _fe_in_scratch git hash-object --stdin)
SG_BB=$(printf 'base rules\n' | _fe_in_scratch git hash-object --stdin)
e2e_expect_equal "$SG_ZB $SG_BB" "$(sg_git rev-parse HEAD:docs/CLAUDE.md) $(_fe_in_scratch git -C "$E2E_REPO" rev-parse "$SG_H:docs/CLAUDE.md")" \
  "docs/CLAUDE.md at HEAD in the clone, and at H in the main checkout"
_fe_in_scratch bash -c 'GIT_INDEX_FILE="$2/clone-index" git -C "$1" read-tree HEAD && GIT_INDEX_FILE="$2/clone-index" git -C "$1" diff --name-status -- > "$2/clone-diff.txt"' _ "$SG_WT" "$E2E_DIR" \
  || _e2e_result fail "the test's diff under an index read from HEAD in the clone"
e2e_expect_equal "" "$(cat "$E2E_DIR/clone-diff.txt" 2>/dev/null || echo missing)" "the clone's working tree against an index read from HEAD in the clone (the edit is hidden)"
_fe_in_scratch bash -c 'GIT_INDEX_FILE="$3/main-index" git -C "$1" read-tree "$4" && GIT_INDEX_FILE="$3/main-index" git -C "$2" diff --name-status -- > "$3/main-diff.txt"' _ "$E2E_REPO" "$SG_WT" "$E2E_DIR" "$SG_H" \
  || _e2e_result fail "the test's diff under an index read from H in the main checkout"
e2e_expect_equal "$(printf 'M\tdocs/CLAUDE.md')" "$(cat "$E2E_DIR/main-diff.txt" 2>/dev/null || echo missing)" "the clone's working tree against an index read from H in the main checkout"
SG_L=$(sg_launches)
fe_directive "$SG_KEY-build-2"
sg_job "d['directive'] = '$SG_KEY-build-2'"
sg_launch "$SG_KEY-build-2"
e2e_expect_line "FACTORY_REFUSED=worker_config_loading directive=$SG_KEY-build-2 path=docs/CLAUDE.md"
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
e2e_describe "spec attempt 1 commits src/x.txt and leaves notes.txt; the row 39d relaunch puts its own commit back to the start commit (reset --soft, src/x.txt restored), writes valid outputs and passes"
sg_seed spec
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'spec edit\n' > src/x.txt && git commit -q -m x -- src/x.txt && printf 'n\n' > notes.txt
else git reset -q --soft $SG_H0 && git restore --source=$SG_H0 --staged --worktree -- src/x.txt || exit 3; fi"
sg_run
sg_expect stage_failed "stage_committed src/x.txt"
sg_next
sg_wait "$SG_KEY-spec-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies (tree_dirty: notes.txt)"
# The relaunch's worker rewrites its own commit (in/stage-feedback.md, as
# in SG-FEED3), so the kept start head no longer finds the failed
# attempt's change.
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

# ---------------------------------------------------------------- SG-ATTR and SG-FEED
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
# Source: the P1-8 finding (the trailer Claude Code adds, typed into the
# worker's commit).
e2e_describe "a resolve worker commits fix.txt with the trailer 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>'; the stage fails commit_attribution naming that commit, and no finalize commit is made"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>')"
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
# Source: the rule (case-insensitive, after optional leading whitespace; the
# value names claude as a word).
e2e_describe "a resolve worker's trailer is written '  co-authored-by: claude <s@example.invalid>' (lower case, two leading spaces)"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit fix.txt 'fix: a fix' '  co-authored-by: claude <s@example.invalid>')"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
fi

if sg_run_id SG-ATTR4; then
sg_new sg-attr4-earlier-commit
# Source: the rule (every commit of the stage, not HEAD alone).
e2e_describe "a resolve worker makes two commits: the first carries a Co-Authored-By trailer, the second (HEAD) is clean"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit one.txt 'fix: one' 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>')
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
e2e_describe "after the clone was made, the origin's main gains a commit with a Claude Co-Authored-By trailer; the launch's base fetch brings it into the clone's origin/main; the resolve worker merges origin/main"
sg_seed resolve
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: Claude <noreply@anthropic.com>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
fe_worker_says "worker-result=$SG_OK" "worker-script=git -c commit.gpgsign=false merge -q --no-ff --no-edit origin/main || exit 3"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "feat: m" "$(sg_git log -1 --format=%s refs/remotes/origin/main)" "the clone's origin/main after the launch"
e2e_expect_equal 1 "$(sg_git log --format=%B HEAD | grep -c 'Co-Authored-By: Claude <noreply@anthropic.com>')" "the job branch's history holds the merged commit's trailer"
fi

if sg_run_id SG-ATTR9; then
sg_new sg-attr9-base-moves-on-relaunch
# Source: the rule (commits origin/<base> holds are other people's); every
# launch copies the main checkout's origin refs into the clone before the
# claim (fetch_into_clone), so a relaunch that keeps J/stage-start-head
# still leaves out what origin/<base> holds at that relaunch.
e2e_describe "resolve attempt 1 leaves an untracked notes.txt and fails tree_dirty; the origin's main then gains a commit with a Claude Co-Authored-By trailer; attempt 2 (cause row 39d, the start head kept) merges origin/main and passes"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then printf 'n\\n' > notes.txt; else git -c commit.gpgsign=false merge -q --no-ff --no-edit origin/main || exit 3; fi"
sg_run
sg_expect stage_failed "tree_dirty notes.txt"
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: Claude <noreply@anthropic.com>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_succeeded "" "$SG_KEY-resolve-2"
e2e_expect_equal 1 "$(sg_git log --format=%B HEAD | grep -c 'Co-Authored-By: Claude <noreply@anthropic.com>')" "the job branch's history holds the merged commit's trailer"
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
# Source: the rule as the review states it (P2-2, P2-3), narrowed by the
# person's decision (q-20261214T092318Z-6c0d65): a Co-Authored-By trailer
# whose value names Claude or holds an anthropic.com address (a subdomain
# too), or a Claude-Session trailer (its value an id that holds a digit or
# an underscore, or a session URL), any case, after optional whitespace,
# Unicode whitespace such as a no-break space included, with optional
# whitespace before the colon; or a line that is, after optional whitespace
# and an optional emoji, "Generated with" followed by "[Claude Code]" (with
# or without its link) or "Claude Code" and nothing more; and (the
# review's P3-1) the same after leading markdown list, quote or bold markers ("- ", "* ", "> ", "**"), with zero-width
# characters and byte order marks taken out and runs of whitespace
# collapsed, and a line that is only a https://claude.ai/code/session_ URL.
# Each form is one commit, so each must be named on its own.
e2e_describe "a resolve worker makes fourteen commits, one attribution form each: a Claude-Session trailer, a space before the colon with a mail.anthropic.com address, a no-break space before the key, a lower-case claude-session with no-break spaces and an id holding digits, the bare 'Generated with Claude Code' footer, the indented emoji footer with the bracket, a lower-case bracket footer, a trailer as a list item, a quoted claude-session with an id holding an underscore, a bold trailer key, a zero-width space before the colon, a byte order mark before the key, a list item footer with runs of spaces, and a line that is only a Claude Code session URL"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit f1.txt 'fix: one' 'Claude-Session: https://claude.ai/code/session_x')
$(sg_attr_commit f2.txt 'fix: two' 'Co-Authored-By : A Bot <bot@mail.anthropic.com>')
$(sg_attr_commit f3.txt 'fix: three' $'\xc2\xa0Co-Authored-By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f4.txt 'fix: four' $'\xc2\xa0claude-session\xc2\xa0: 01Jea2V')
$(sg_attr_commit f5.txt 'fix: five' 'Generated with Claude Code')
$(sg_attr_commit f6.txt 'fix: six' '  🤖 Generated with [Claude Code](https://claude.ai/code)')
$(sg_attr_commit f7.txt 'fix: seven' 'generated with [claude code]')
$(sg_attr_commit f8.txt 'fix: eight' '- Co-Authored-By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f9.txt 'fix: nine' '> claude-session: session_x')
$(sg_attr_commit f10.txt 'fix: ten' '**Co-Authored-By:** Claude <noreply@anthropic.com>')
$(sg_attr_commit f11.txt 'fix: eleven' $'Co-Authored-By\xe2\x80\x8b: Claude <noreply@anthropic.com>')
$(sg_attr_commit f12.txt 'fix: twelve' $'\xef\xbb\xbfCo-Authored-By: Claude <noreply@anthropic.com>')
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
# another word, so neither is attribution (the review of 1841547d). The
# person's decision (q-20261214T092318Z-6c0d65) adds three: a human
# Co-authored-by trailer, a sentence that starts with Co-Authored-By:, and a
# Generated with Claude Code sentence that goes on; and the rule's own
# bounds: an address at notanthropic.com or anthropic.com.example.org, and a
# name that only starts with Claude. A Co-Authored-By line counts only with
# an address after a name that holds Claude or an anthropic.com address, so
# a sentence that names Claude's check and human trailers whose address
# holds claude pass; and the forms the rule folds (a markdown link to a
# session URL, the :robot: shortcode, <sub> tags) do not make a sentence
# that holds them an attribution line (the review of d903226c). A key inside
# a <code> or <tt> span is prose as in backticks, a Claude-Session: key
# followed by a sentence is not a trailer (also in <b> tags), a human
# trailer may have text after its address, an anthropic.com address
# without angle brackets inside a sentence is not a trailer, and a heading
# marker does not make a sentence a footer (the module doc's rule). The
# trailer grammar adds one commit: the four false positives of the previous
# review (a Co-Authored-By: sentence with words after an address in angle
# brackets, a name with a comma, a name of five words before a bare
# address, a name with a comma and words after the address), a Claude
# trailer followed by "# bot" and one followed by a sentence (not a
# trailer: more than one punctuation mark or other words after the
# address), and Claude-Session: followed by abc, removed or TBD (one word
# with no digit and no underscore, so not an id).
e2e_describe "a resolve worker makes eight commits whose messages say 'test(flow): fixtures regenerated with the claude stand-in', 'docs: output generated with claude-judge.sh', 'docs: drop the Generated with Claude Code footer from the template', a list item that mentions co-authored-by: mid-line, a sentence that holds a Claude Code session URL, a subject with snake_case words, an a* glob and an italic Note: before a mid-line co-authored-by:, a task box and an ordered item whose words hold underscores, a line that starts with Co-Authored-By: as a code span, a body line 'Generated with Claude Code-gen tools from the schema', 'Co-authored-by: Jane Doe <jane@example.com>', 'Co-Authored-By: trailers are rejected by the check', 'Generated with Claude Code, then edited by hand.', trailers at notanthropic.com and anthropic.com.example.org, a Claudette Roe trailer, 'Co-Authored-By: trailers are rejected by Claude's check', trailers by Ana Lima at claude-fans.example and Pat at claude@example.com, a sentence holding a session URL as a markdown link, a sentence holding :robot: Generated with Claude Code, and a Generated with Claude Code sentence that goes on inside <sub> tags, '<code>Claude-Session:</code> names the key', '<b>Claude-Session:</b> is a trailer the check rejects', a whole Claude trailer inside a <tt> span followed by words, 'Co-authored-by: Jane Doe <jane@example.com> (not Claude)', a Co-Authored-By: sentence holding noreply@anthropic.com without angle brackets, and '## Generated with Claude Code, then edited by hand.'; and one more commit whose body holds 'Co-Authored-By: lines naming Claude with an address such as <bot@example.com> now fail the stage', 'Co-Authored-By: a trailer that names Claude, see the note at <docs@example.com>.', 'Co-Authored-By: questions about Claude go to jane@example.com', 'Co-Authored-By: when a name has Claude, the trailer <x@y.z> fails', 'Co-Authored-By: Claude <noreply@anthropic.com> # bot', 'Co-Authored-By: Claude <noreply@anthropic.com> is the trailer the check rejects', 'Claude-Session: abc', 'Claude-Session: removed' and 'Claude-Session: TBD'"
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
$(sg_attr_commit f10.txt 'docs: ten' 'Generated with Claude Code-gen tools from the schema')
$(sg_attr_commit f11.txt 'feat: eleven' 'Co-authored-by: Jane Doe <jane@example.com>')
$(sg_attr_commit f12.txt 'docs: twelve' 'Co-Authored-By: trailers are rejected by the check')
$(sg_attr_commit f13.txt 'docs: thirteen' 'Generated with Claude Code, then edited by hand.')
$(sg_attr_commit f14.txt 'feat: fourteen' 'Co-Authored-By: Pat <pat@notanthropic.com>' 'Co-Authored-By: Pat <pat@anthropic.com.example.org>' 'Co-Authored-By: Claudette Roe <c@example.com>')
$(sg_attr_commit f15.txt 'docs: fifteen' "Co-Authored-By: trailers are rejected by Claude's check" 'Co-Authored-By: Ana Lima <ana@claude-fans.example>' 'Co-Authored-By: Pat <claude@example.com>')
$(sg_attr_commit f16.txt 'docs: sixteen' 'See [https://claude.ai/code/session_01AbCdEf](https://claude.ai/code/session_01AbCdEf) for the log.' 'The :robot: Generated with Claude Code footer is gone.' '<sub>Generated with Claude Code, then edited by hand.</sub>')
$(sg_attr_commit f17.txt 'docs: seventeen' '<code>Claude-Session:</code> names the key' '<b>Claude-Session:</b> is a trailer the check rejects' '<tt>Co-Authored-By: Claude <noreply@anthropic.com></tt> is the trailer' 'Co-authored-by: Jane Doe <jane@example.com> (not Claude)' 'Co-Authored-By: trailers with noreply@anthropic.com are rejected' '## Generated with Claude Code, then edited by hand.')
$(sg_attr_commit f18.txt 'docs: eighteen' 'Co-Authored-By: lines naming Claude with an address such as <bot@example.com> now fail the stage' 'Co-Authored-By: a trailer that names Claude, see the note at <docs@example.com>.' 'Co-Authored-By: questions about Claude go to jane@example.com' 'Co-Authored-By: when a name has Claude, the trailer <x@y.z> fails' 'Co-Authored-By: Claude <noreply@anthropic.com> # bot' 'Co-Authored-By: Claude <noreply@anthropic.com> is the trailer the check rejects' 'Claude-Session: abc' 'Claude-Session: removed' 'Claude-Session: TBD')"
sg_run
sg_expect stage_succeeded
fi

# The engine does not change the job branch after a commit_attribution or
# stage_committed failure: at every relaunch of the stage (cause row not
# first or 52e) whose commits are still flagged it writes
# in/stage-feedback.md (J/in-copies first, copied by rewrite_in), and the
# worker fixes its own commits. The expected values below come from the
# person's decision (q-20261214T092316Z-1c37d2): the file names the stage's
# start commit and either the flagged commits with each attribution line,
# or the committed paths the stage may not commit with the allowed list,
# every worker-written string inside an UNTRUSTED_WORKER fence; a resume
# prompt names it, a fresh prompt of spec, build or open_pr says to read it
# first, and so do the commands resolve, address, review, start and pr; it
# is removed when the stage passes, when nothing is flagged any more and at
# a stage entry.
#
# sg_feed_copy <file> — worker-script lines that copy in/stage-feedback.md
# to <file>, or write "absent" there when there is none.
sg_feed_copy() {
  printf 'if [ -e "$FLOW_FACTORY_IO/in/stage-feedback.md" ]; then cp "$FLOW_FACTORY_IO/in/stage-feedback.md" %q; else echo absent > %q; fi\n' "$1" "$1"
}
# sg_fence <file> <name> — the lines of <file> from <<<UNTRUSTED_WORKER_<name>>>>
# to its end marker, both included.
sg_fence() {
  SG_A_="<<<UNTRUSTED_WORKER_$2>>>" SG_B_="<<<END_UNTRUSTED_WORKER_$2>>>" \
    awk '$0 == ENVIRON["SG_A_"] { on = 1 } on { print } on && $0 == ENVIRON["SG_B_"] { exit }' "$1" 2>/dev/null
}
sg_has_file() { [ -e "$1" ] && echo yes || echo no; }
sg_count() { grep -cF -- "$2" "$1" 2>/dev/null || true; }
sg_names() { grep -qF -- "$2" "$1" 2>/dev/null && echo yes || echo no; }
SG_SID=44444444-4444-4444-8444-444444444444
SG_FEED="in-copies/stage-feedback.md"
# The sentence each of commands/resolve.md, address.md, review.md, start.md
# and pr.md holds once: a fresh relaunch of resolve, review or rework runs
# the bare command, so the command tells the worker about the file.
SG_FEED_SENTENCE='when `$FLOW_FACTORY_IO/in/stage-feedback.md` exists, read it first: this stage'"'"'s commits fail the factory'"'"'s checks, and the file names those commits and says how to rewrite them. Rewrite them before anything else.'

if sg_run_id SG-FEED1; then
sg_new sg-feed1-resume-not-fixed
# Source: the decision above. The origin commit (another person's, with a
# Claude trailer) and the plain commit are not named; the flagged commit is
# named by its full id with its line fenced; the branch is the same after
# the relaunch (no commit id changed); a retry that fixes nothing fails the
# same way.
e2e_describe "the origin's main gains a commit with a Claude Co-Authored-By trailer; resolve attempt 1 commits a.txt with a Claude trailer, then b.txt plainly, then merges origin/main, and fails commit_attribution naming the first commit; attempt 2 (row 39, a resume) copies in/stage-feedback.md and changes nothing"
sg_seed resolve "" "d['sessions'] = {'resolve': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
SG_H0=$(sg_head)
_fe_in_scratch sh -c 'cd "$1" && m=$(git commit-tree "HEAD^{tree}" -p HEAD -m "feat: m" -m "Co-Authored-By: Claude <noreply@anthropic.com>") && git push -q origin "$m:refs/heads/main"' _ "$E2E_REPO" \
  || _e2e_result fail "the commit on the origin's main"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit a.txt 'fix: a' 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>')
$(sg_attr_commit b.txt 'fix: b')
git -c commit.gpgsign=false merge -q --no-ff -m 'Merge origin/main' origin/main || exit 3
else
$(sg_feed_copy "$E2E_DIR/feed-2")
fi"
sg_run
SG_A=$(sg_git rev-parse HEAD~2); SG_B=$(sg_git rev-parse HEAD~1); SG_M=$(sg_git rev-parse HEAD); SG_SIDE=$(sg_git rev-parse HEAD^2)
sg_expect stage_failed "commit_attribution ${SG_A:0:12}"
e2e_expect_equal no "$(sg_has_file "$SG_J/$SG_FEED")" "J/$SG_FEED after attempt 1 (written at the next launch)"
fe_directive "$SG_KEY-resolve-2" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_failed "commit_attribution ${SG_A:0:12}" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_A $SG_B $SG_M" "$(sg_git rev-parse HEAD~2 HEAD~1 HEAD | tr '\n' ' ' | sed 's/ $//')" "the branch's three commits after the relaunch (the engine rewrote nothing)"
printf 'in/stage-feedback.md as attempt 2 saw it:\n%s\n' "$(cat "$E2E_DIR/feed-2" 2>&1)" | _e2e_art
e2e_expect_equal "yes yes" "$(sg_names "$E2E_DIR/feed-2" "$SG_H0") $(sg_names "$E2E_DIR/feed-2" "$SG_A")" "in/stage-feedback.md names the start commit, and the flagged commit"
e2e_expect_equal "<<<UNTRUSTED_WORKER_ATTRIBUTION commit=$SG_A>>>
> Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
<<<END_UNTRUSTED_WORKER_ATTRIBUTION commit=$SG_A>>>" "$(sg_fence "$E2E_DIR/feed-2" "ATTRIBUTION commit=$SG_A")" "the flagged commit's fenced attribution line"
e2e_expect_equal "0 0 0 0" "$(sg_count "$E2E_DIR/feed-2" "$SG_B") $(sg_count "$E2E_DIR/feed-2" "$SG_M") $(sg_count "$E2E_DIR/feed-2" "$SG_SIDE") $(sg_count "$E2E_DIR/feed-2" COMMITTED_PATHS)" "lines naming the plain commit, the merge, the origin commit, and a committed-paths fence"
e2e_expect_equal "0 1" "$(sg_count "$E2E_BIN/claude-stdin-1.txt" stage-feedback.md) $(sg_count "$E2E_BIN/claude-stdin-2.txt" 'in/stage-feedback.md')" "lines naming in/stage-feedback.md in the first prompt and in the resume prompt"
e2e_expect_equal yes "$(sg_has_file "$SG_J/$SG_FEED")" "J/$SG_FEED after attempt 2 failed"
e2e_expect_equal 0 "$(sg_count "$SG_J/events.jsonl" stage_repair)" "stage_repair events"
fi

if sg_run_id SG-FEED2; then
sg_new sg-feed2-fresh-origin-moved
# Source: the decision above, and the rule that the commits origin holds
# are not the worker's: a commit that reached origin/<job branch> between
# the failure and the relaunch is not named. A worker that rewrites the
# flagged commit passes, and the file is then removed. The fresh resolve
# prompt is the bare command, so commands/resolve.md (and the other
# commands a stage runs) tells the worker to read the file first (the
# review of d903226c).
e2e_describe "resolve attempt 1 commits one.txt with a Claude-Session trailer, then two.txt with the Claude Code footer, and fails commit_attribution naming both; then the main checkout's origin/<job branch> is set to the first commit; attempt 2 (row 39d, fresh) copies in/stage-feedback.md and makes the second commit again with a plain message"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(sg_attr_commit one.txt 'fix: one' 'Claude-Session: https://claude.ai/code/session_x')
$(sg_attr_commit two.txt 'fix: two' '🤖 Generated with [Claude Code](https://claude.com/claude-code)')
else
$(sg_feed_copy "$E2E_DIR/feed-2")
git reset -q --soft HEAD~1 && git -c commit.gpgsign=false commit -q -m 'fix: two' || exit 3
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
printf 'in/stage-feedback.md as attempt 2 saw it:\n%s\n' "$(cat "$E2E_DIR/feed-2" 2>&1)" | _e2e_art
e2e_expect_equal "no yes" "$(sg_names "$E2E_DIR/feed-2" "$SG_ONE") $(sg_names "$E2E_DIR/feed-2" "$SG_TWO")" "in/stage-feedback.md names the commit origin holds, and the other flagged commit"
e2e_expect_equal "<<<UNTRUSTED_WORKER_ATTRIBUTION commit=$SG_TWO>>>
> 🤖 Generated with [Claude Code](https://claude.com/claude-code)
<<<END_UNTRUSTED_WORKER_ATTRIBUTION commit=$SG_TWO>>>" "$(sg_fence "$E2E_DIR/feed-2" "ATTRIBUTION commit=$SG_TWO")" "the flagged commit's fenced footer line"
e2e_expect_equal "$SG_ONE fix: two" "$(sg_git rev-parse HEAD~1) $(sg_git log -1 --format=%B HEAD | tr '\n' ' ' | sed 's/ *$//')" "the commit origin holds stays, under the worker's new commit and its plain message"
# The row 39d prompt of resolve, review and rework is the bare command, so
# the command text itself tells the worker to read the file first.
for SG_C in resolve address review start pr; do
  e2e_expect_equal 1 "$(grep -cF "$SG_FEED_SENTENCE" "$E2E_PLUGIN_DIR/commands/$SG_C.md")" "lines of commands/$SG_C.md that say to read in/stage-feedback.md first"
done
e2e_expect_equal no "$(sg_has_file "$SG_J/$SG_FEED")" "J/$SG_FEED after the stage passed"
fi

if sg_run_id SG-FEED3; then
sg_new sg-feed3-stage-committed-fixed
# Source: the decision above: after stage_committed the file names the
# committed paths the stage may not commit (fenced) and the paths it may;
# a fresh open_pr prompt says to read the file first; a worker that follows
# the file's example (reset --soft to the start commit, put each path back
# to its state there, commit again) passes. Paths are those the stage check
# named: src/x.txt changed, new.txt added; the journal is allowed.
e2e_describe "open_pr attempt 1 makes one commit that changes src/x.txt, adds new.txt and adds a PR notes section to the journal, writes a valid out/pr.md, and fails stage_committed; attempt 2 (row 39d, fresh) copies in/stage-feedback.md, resets softly to the start commit, puts src/x.txt back and drops new.txt, and commits the journal again"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
printf 'pr edit\\n' > src/x.txt && printf 'new\\n' > new.txt && printf '\\n## PR notes\\n\\nA pr note.\\n' >> $SG_JOURNAL || exit 3
git add src/x.txt new.txt $SG_JOURNAL && git -c commit.gpgsign=false commit -q -m 'pr: edits' || exit 3
else
$(sg_feed_copy "$E2E_DIR/feed-2")
git reset -q --soft $SG_H0 && git restore --source=$SG_H0 --staged --worktree -- src/x.txt && git rm -q --cached new.txt && rm new.txt || exit 3
git -c commit.gpgsign=false commit -q -m 'pr: notes' || exit 3
fi"
sg_run
SG_H1=$(sg_head)
sg_expect stage_failed "stage_committed new.txt src/x.txt"
fe_directive "$SG_KEY-open_pr-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
sg_expect stage_succeeded "" "$SG_KEY-open_pr-2"
printf 'in/stage-feedback.md as attempt 2 saw it:\n%s\n' "$(cat "$E2E_DIR/feed-2" 2>&1)" | _e2e_art
e2e_expect_equal "<<<UNTRUSTED_WORKER_COMMITTED_PATHS>>>
> new.txt
> src/x.txt
<<<END_UNTRUSTED_WORKER_COMMITTED_PATHS>>>" "$(sg_fence "$E2E_DIR/feed-2" COMMITTED_PATHS)" "the fenced committed paths"
e2e_expect_equal "yes 1 1 0" "$(sg_names "$E2E_DIR/feed-2" "$SG_H0") $(sg_count "$E2E_DIR/feed-2" "- $SG_JOURNAL") $(sg_count "$E2E_DIR/feed-2" "- $SG_GOAL") $(sg_count "$E2E_DIR/feed-2" UNTRUSTED_WORKER_ATTRIBUTION)" "in/stage-feedback.md names the start commit; lines listing the allowed journal and goal paths, and attribution fence lines"
e2e_expect_equal 1 "$(sg_count "$E2E_BIN/claude-stdin-2.txt" 'in/stage-feedback.md')" "lines naming in/stage-feedback.md in the fresh open_pr prompt"
e2e_expect_equal "$(sg_git rev-parse "$SG_H0:src/x.txt")" "$(sg_git rev-parse HEAD:src/x.txt)" "src/x.txt at HEAD is its start-head blob"
e2e_expect_equal no "$(sg_git cat-file -e HEAD:new.txt 2>/dev/null && echo yes || echo no)" "new.txt is in HEAD"
e2e_expect_equal "$(sg_git rev-parse "$SG_H1:$SG_JOURNAL")" "$(sg_git rev-parse "HEAD:$SG_JOURNAL")" "the journal at HEAD keeps attempt 1's section"
e2e_expect_equal no "$(sg_has_file "$SG_J/$SG_FEED")" "J/$SG_FEED after the stage passed"
fi

if sg_run_id SG-FEED4; then
sg_new sg-feed4-other-failure
# Source: the decision above: the file names only commits still flagged, so
# once attempt 2 rewrote them (and then failed tree_dirty) it is gone, and
# the resume prompt then has no line naming it.
e2e_describe "resolve attempt 1 commits fix.txt with a Claude trailer and fails commit_attribution; attempt 2 (row 39, a resume) copies in/stage-feedback.md, resets softly to the start commit and commits again plainly, but leaves an untracked notes.txt, and fails tree_dirty; attempt 3 (row 39, a resume) copies in/stage-feedback.md and removes notes.txt"
sg_seed resolve "" "d['sessions'] = {'resolve': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
SG_H0=$(sg_head)
fe_worker_says "worker-result=$SG_OK" "worker-script=if [ -e $(printf %q "$E2E_DIR/attempt-2") ]; then A=3; elif [ -e $(printf %q "$E2E_DIR/attempt-1") ]; then : > $(printf %q "$E2E_DIR/attempt-2"); A=2; else : > $(printf %q "$E2E_DIR/attempt-1"); A=1; fi
if [ \$A = 1 ]; then
$(sg_attr_commit fix.txt 'fix: a fix' 'Co-Authored-By: Claude <noreply@anthropic.com>')
elif [ \$A = 2 ]; then
$(sg_feed_copy "$E2E_DIR/feed-2")
git reset -q --soft $SG_H0 && git -c commit.gpgsign=false commit -q -m 'fix: a fix' && printf 'n\\n' > notes.txt || exit 3
else
$(sg_feed_copy "$E2E_DIR/feed-3")
rm -f notes.txt
fi"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
for SG_K in 2 3; do
  fe_directive "$SG_KEY-resolve-$SG_K" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
  sg_job "d['directive'] = '$SG_KEY-resolve-$SG_K'"
  sg_run "$SG_KEY-resolve-$SG_K"
  [ "$SG_K" = 3 ] || sg_expect stage_failed "tree_dirty notes.txt" "$SG_KEY-resolve-2"
done
sg_expect stage_succeeded "" "$SG_KEY-resolve-3"
e2e_expect_equal "yes absent" "$(sg_names "$E2E_DIR/feed-2" "$SG_H0") $(cat "$E2E_DIR/feed-3" 2>&1)" "attempt 2's file names the start commit; attempt 3 found no file"
e2e_expect_equal "1 0" "$(sg_count "$E2E_BIN/claude-stdin-2.txt" 'in/stage-feedback.md') $(sg_count "$E2E_BIN/claude-stdin-3.txt" stage-feedback.md)" "lines naming the file in the second and third prompts"
e2e_expect_equal no "$(sg_has_file "$SG_J/$SG_FEED")" "J/$SG_FEED at the end"
fi

if sg_run_id SG-FEED5; then
sg_new sg-feed5-stage-entry
# Source: the decision above: a stage entry (cause row first) starts the
# stage again with a new start commit, so the file goes.
e2e_describe "resolve attempt 1 commits fix.txt with a Claude trailer and fails commit_attribution; attempt 2 (row 39d) copies in/stage-feedback.md and changes nothing, and fails again; then a new directive enters the stage (cause row first) and copies in/stage-feedback.md"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=if [ -e $(printf %q "$E2E_DIR/attempt-2") ]; then A=3; elif [ -e $(printf %q "$E2E_DIR/attempt-1") ]; then : > $(printf %q "$E2E_DIR/attempt-2"); A=2; else : > $(printf %q "$E2E_DIR/attempt-1"); A=1; fi
if [ \$A = 1 ]; then
$(sg_attr_commit fix.txt 'fix: a fix' 'Co-Authored-By: Claude <noreply@anthropic.com>')
elif [ \$A = 2 ]; then
$(sg_feed_copy "$E2E_DIR/feed-2")
else
$(sg_feed_copy "$E2E_DIR/feed-3")
fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}" "$SG_KEY-resolve-2"
e2e_expect_equal "$SG_OLD yes" "$(sg_head) $(sg_has_file "$SG_J/$SG_FEED")" "HEAD after attempt 2 (not rewritten), and J/$SG_FEED"
fe_directive "$SG_KEY-resolve-3" "d['cause_row'] = 'first'"
sg_job "d['directive'] = '$SG_KEY-resolve-3'"
sg_run "$SG_KEY-resolve-3"
sg_expect stage_succeeded "" "$SG_KEY-resolve-3"
e2e_expect_equal "yes absent no" "$(sg_names "$E2E_DIR/feed-2" "$SG_OLD") $(cat "$E2E_DIR/feed-3" 2>&1) $(sg_has_file "$SG_J/$SG_FEED")" "attempt 2's file names the flagged commit; the stage entry found no file; J/$SG_FEED at the end"
fi

if sg_run_id SG-FEED6; then
sg_new sg-feed6-caps
# Source: the bounds the file keeps (FEEDBACK_ITEM_CAP 1000 characters for
# one worker line, FEEDBACK_CAP 65,536 bytes for the file, as for
# verdict-feedback.md). Seventy commits, each with a trailer line of 1,226
# characters, need more than 70,000 bytes, so some are left out and
# counted; the start commit and the instructions stay, and every fence that
# opens closes.
e2e_describe "resolve attempt 1 makes seventy commits, each with a Co-Authored-By: Claude trailer followed by 1,200 x characters, and fails commit_attribution; attempt 2 (row 39d) copies in/stage-feedback.md"
sg_seed resolve
SG_STATE=none
SG_H0=$(sg_head)
SG_LONG="Co-Authored-By: Claude $(printf 'x%.0s' $(seq 1 1200)) <noreply@anthropic.com>"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
for i in \$(seq 1 70); do printf '%s\\n' \"\$i\" > f\$i.txt && git add f\$i.txt && git -c commit.gpgsign=false commit -q -m \"fix: \$i\" -m $(printf %q "$SG_LONG") || exit 3; done
else
$(sg_feed_copy "$E2E_DIR/feed-2")
fi"
sg_run
SG_FIRST=$(sg_git rev-list --reverse HEAD --not "$SG_H0" | head -n 1)
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
SG_SIZE=$(wc -c < "$E2E_DIR/feed-2" | tr -d ' ')
e2e_expect_equal yes "$([ "$SG_SIZE" -le 65536 ] && [ "$SG_SIZE" -gt 60000 ] && echo yes || echo "no ($SG_SIZE bytes)")" "in/stage-feedback.md is over 60,000 and at most 65,536 bytes"
e2e_expect_equal "> ${SG_LONG:0:1000} (cut here)" "$(sg_fence "$E2E_DIR/feed-2" "ATTRIBUTION commit=$SG_FIRST" | sed -n 2p)" "the first commit's line, cut at 1,000 characters"
e2e_expect_equal yes "$(grep -qE '^\([0-9]+ more commits with an attribution line are not listed here\.\)$' "$E2E_DIR/feed-2" && echo yes || echo no)" "a line counts the commits left out"
e2e_expect_equal "yes yes" "$(sg_names "$E2E_DIR/feed-2" "This stage started at commit $SG_H0.") $(sg_names "$E2E_DIR/feed-2" '## What to do')" "the start commit line and the instructions are kept"
e2e_expect_equal "$(grep -c '^<<<UNTRUSTED_WORKER_ATTRIBUTION' "$E2E_DIR/feed-2")" "$(grep -c '^<<<END_UNTRUSTED_WORKER_ATTRIBUTION' "$E2E_DIR/feed-2")" "fences that close, as many as open"
unset SG_STATE
fi

if sg_run_id SG-FEED7; then
sg_new sg-feed7-many-paths
# Source: the file's cap (65,536 bytes) counts each path as the file holds
# it, quoted ("> " before it). Five thousand paths of 18 characters need
# about 95,000 bytes, so some are left out and counted; counted without the
# quote, the file would pass the cap by about 6,000 bytes.
e2e_describe "open_pr attempt 1 commits five thousand new files d/p-<n>.txt and fails stage_committed; attempt 2 (row 39d) copies in/stage-feedback.md"
sg_seed open_pr
SG_STATE=none
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
mkdir -p d && for i in \$(seq 1 5000); do : > d/p-\$(printf %010d \$i).txt; done && git add d && git -c commit.gpgsign=false commit -q -m 'pr: files' || exit 3
else
$(sg_feed_copy "$E2E_DIR/feed-2")
fi"
sg_run
fe_directive "$SG_KEY-open_pr-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
SG_SIZE=$(wc -c < "$E2E_DIR/feed-2" | tr -d ' ')
e2e_expect_equal yes "$([ "$SG_SIZE" -le 65536 ] && [ "$SG_SIZE" -gt 60000 ] && echo yes || echo "no ($SG_SIZE bytes)")" "in/stage-feedback.md is over 60,000 and at most 65,536 bytes"
e2e_expect_equal "> d/p-0000000001.txt" "$(sg_fence "$E2E_DIR/feed-2" COMMITTED_PATHS | sed -n 2p)" "the first path, quoted"
e2e_expect_equal yes "$(grep -qE '^\([0-9]+ more paths are not listed here\.\)$' "$E2E_DIR/feed-2" && echo yes || echo no)" "a line counts the paths left out"
e2e_expect_equal "1 1 yes" "$(grep -c '^<<<UNTRUSTED_WORKER_COMMITTED_PATHS>>>$' "$E2E_DIR/feed-2") $(grep -c '^<<<END_UNTRUSTED_WORKER_COMMITTED_PATHS>>>$' "$E2E_DIR/feed-2") $(sg_names "$E2E_DIR/feed-2" '## What to do')" "the paths fence opens and closes once, and the instructions are kept"
unset SG_STATE
fi

if sg_run_id SG-FEED8; then
sg_new sg-feed8-no-result-between
# Source: the review of d903226c (RV-FEED-ERR): the file follows the
# commits, not the last failure. At a relaunch (cause row not first or
# 52e) it is written whenever the commits since the stage's start commit
# are still flagged, so an attempt that ends with no result between two
# others does not take it away.
e2e_describe "resolve attempt 1 commits fix.txt with a Claude trailer and fails commit_attribution; attempt 2 (39d) copies the feedback file, then the worker run ends with no result (no checks run); attempt 3 (39d) copies the feedback file and changes nothing"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" worker-on-answer=exit "worker-script=if [ -e $(printf %q "$E2E_DIR/attempt-2") ]; then A=3; elif [ -e $(printf %q "$E2E_DIR/attempt-1") ]; then : > $(printf %q "$E2E_DIR/attempt-2"); A=2; else : > $(printf %q "$E2E_DIR/attempt-1"); A=1; fi
if [ \$A = 1 ]; then
$(sg_attr_commit fix.txt 'fix: a fix' 'Co-Authored-By: Claude <noreply@anthropic.com>')
elif [ \$A = 2 ]; then
$(sg_feed_copy "$E2E_DIR/feed-2")
exit 99
else
$(sg_feed_copy "$E2E_DIR/feed-3")
fi"
sg_run
SG_OLD=$(sg_head)
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}"
fe_directive "$SG_KEY-resolve-2" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-2'"
sg_run "$SG_KEY-resolve-2"
printf 'attempt 2 result: %s\n' "$(cat "$SG_J/results/$SG_KEY-resolve-2.json" 2>&1)" | _e2e_art
fe_directive "$SG_KEY-resolve-3" "d['cause_row'] = '39d'"
sg_job "d['directive'] = '$SG_KEY-resolve-3'"
sg_run "$SG_KEY-resolve-3"
printf 'attempt 3 result: %s\n' "$(cat "$SG_J/results/$SG_KEY-resolve-3.json" 2>&1)" | _e2e_art
e2e_expect_equal "yes" "$(sg_names "$E2E_DIR/feed-2" "$SG_OLD")" "attempt 2's file names the flagged commit"
e2e_expect_equal "$SG_OLD" "$(sg_head)" "HEAD is still the flagged commit after attempt 3"
e2e_expect_equal "yes" "$(sg_names "$E2E_DIR/feed-3" "$SG_OLD")" "attempt 3 (the commit still flagged) got the file naming it"
sg_expect stage_failed "commit_attribution ${SG_OLD:0:12}" "$SG_KEY-resolve-3"
fi

if sg_run_id SG-FEED9; then
sg_new sg-feed9-non-utf8-path
# Source: the review of d903226c: git gives a path that is not UTF-8 with
# its bytes kept as surrogate escapes, and in/stage-feedback.md is UTF-8,
# so each path is written with its bad bytes as U+FFFD. The worker commits
# bad<0xFF>.txt through the index only (a file system may refuse the name),
# marked skip-worktree so the tree looks clean. Attempt 2 is a resume (row
# 39): a fresh launch resets the tree, which cannot write that name here.
e2e_describe "open_pr attempt 1 commits a path whose name holds the byte 0xFF, through git update-index only, and fails stage_committed; attempt 2 (row 39, a resume) copies in/stage-feedback.md"
sg_seed open_pr "" "d['sessions'] = {'open_pr': '$SG_SID'}" "d['session_id'] = '$SG_SID'"
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
P=\$(printf 'bad\\377.txt') && B=\$(printf 'x\\n' | git hash-object -w --stdin) && git update-index --add --cacheinfo \"100644,\$B,\$P\" && git update-index --skip-worktree -- \"\$P\" && git -c commit.gpgsign=false commit -q -m 'pr: bad' || exit 3
else
$(sg_feed_copy "$E2E_DIR/feed-2")
fi"
sg_run
printf 'attempt 1 result: %s\n' "$(cat "$SG_J/results/$SG_KEY-open_pr-1.json" 2>&1)" | _e2e_art
fe_directive "$SG_KEY-open_pr-2" "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'; d['session_id'] = '$SG_SID'"
sg_job "d['directive'] = '$SG_KEY-open_pr-2'"
sg_run "$SG_KEY-open_pr-2"
printf 'attempt 2 result: %s\n' "$(cat "$SG_J/results/$SG_KEY-open_pr-2.json" 2>&1)" | _e2e_art
printf 'in/stage-feedback.md as attempt 2 saw it:\n%s\n' "$(cat "$E2E_DIR/feed-2" 2>&1)" | _e2e_art
e2e_expect_equal "<<<UNTRUSTED_WORKER_COMMITTED_PATHS>>>
> bad$(printf '\357\277\275').txt
<<<END_UNTRUSTED_WORKER_COMMITTED_PATHS>>>" "$(sg_fence "$E2E_DIR/feed-2" COMMITTED_PATHS)" "the fenced committed path, its bad byte written as U+FFFD"
fi

if sg_run_id SG-ATTR21; then
sg_new sg-attr21-lone-cr
# Source: the review's P3-2 and the lead's rule that the check, P1 and the
# pr.md writer split a message into lines the same way: universal newlines
# on the raw bytes (CR LF, a lone CR and a lone LF each end a line), so the
# message "subject<CR><CR>Co-Authored-By: Claude <noreply@anthropic.com><CR>"
# holds a trailer line. The worker writes the commit with hash-object, so no
# tool changes its bytes.
e2e_describe "a resolve worker commits one.txt with the message 'subject<CR><CR>Co-Authored-By: Claude <noreply@anthropic.com><CR>' written as a raw commit object"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=printf 't\\n' > one.txt && git add one.txt && T=\$(git write-tree) && P=\$(git rev-parse HEAD) || exit 3
C=\$(printf 'tree %s\\nparent %s\\nauthor W <w@example.invalid> 1700000000 +0000\\ncommitter W <w@example.invalid> 1700000000 +0000\\n\\nsubject\\r\\rCo-Authored-By: Claude <noreply@anthropic.com>\\r' \"\$T\" \"\$P\" | git hash-object -t commit -w --stdin) && git update-ref HEAD \"\$C\" || exit 3"
sg_run
sg_expect stage_failed "commit_attribution $(sg_short HEAD)"
fi

if sg_run_id SG-ATTR23; then
sg_new sg-attr23-markdown-forms
# Source: the review's P3-4 (eight lines the matcher missed) and the lead's
# rule: a line is read as markdown before the anchored rules apply. Leading
# block markers go (a quote ">", a bullet "-", "+" or "*", an ordered "N."
# or "N)", a task box "[ ]" or "[x]"), then every * and _ character, the
# zero-width characters and the byte order mark, and runs of whitespace
# become one space. The review of d903226c adds four forms the rule folds:
# a footer ending in "." or "!", simple inline HTML tags and the :robot:
# shortcode, a session URL as a markdown link to itself, and a trailer key
# spelled with a Unicode hyphen. The module doc's rule adds ten: a
# Claude-Session trailer in <b> tags, a Claude trailer followed by a comma
# or by <br>, an address without angle brackets, an address at
# anthropic.com with no name, the footer in <p> tags, after a heading
# marker or followed by <br>, and a key spelled with U+2014 or with a
# fullwidth colon. The trailer grammar adds three: a Claude trailer whose
# angle brackets are written as HTML entities (&lt; and &gt;), a session
# URL in <kbd> tags, and a Claude-Session session URL followed by more
# words. Two real trailers that Claude Code and its GitHub app write add
# two more: a model name with (1M context) before the address, and a
# claude[bot] name. Each line is one commit, so each must be named.
e2e_describe "a resolve worker makes twenty-seven commits, one line form each: an italic trailer in underscores, an italic trailer in asterisks, a bold footer after the emoji, a __bold__ trailer key, an italic key before the colon, a '+ ' list item, a '1. ' list item, a '- [ ] ' task box, the bare footer ending in a full stop, the footer with :robot: inside <sub> tags, a session URL as a markdown link to itself, a trailer key spelled with U+2011 hyphens, a Claude-Session trailer in <b> tags, a Claude trailer followed by a comma, by <br>, a Claude trailer whose angle brackets are &lt; and &gt;, 'Co-Authored-By: Claude noreply@anthropic.com', 'Co-Authored-By: <noreply@anthropic.com>', the footer in <p> tags, after '## ' and followed by <br>, trailer keys spelled with U+2014 and with a fullwidth colon, a session URL in <kbd> tags, 'Claude-Session: https://claude.ai/code/session_01Jea (bot)', a Claude trailer with (1M context) before the address, and a claude[bot] trailer"
sg_seed resolve
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attr_commit f1.txt 'fix: one' '_Co-Authored-By: Claude <noreply@anthropic.com>_')
$(sg_attr_commit f2.txt 'fix: two' '*Co-Authored-By: Claude <noreply@anthropic.com>*')
$(sg_attr_commit f3.txt 'fix: three' '🤖 **Generated with [Claude Code](https://claude.com/claude-code)**')
$(sg_attr_commit f4.txt 'fix: four' '__Co-Authored-By__: Claude <noreply@anthropic.com>')
$(sg_attr_commit f5.txt 'fix: five' '*Claude-Session*: https://claude.ai/code/session_x')
$(sg_attr_commit f6.txt 'fix: six' '+ Co-Authored-By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f7.txt 'fix: seven' '1. Co-Authored-By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f8.txt 'fix: eight' '- [ ] Co-Authored-By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f9.txt 'fix: nine' 'Generated with Claude Code.')
$(sg_attr_commit f10.txt 'fix: ten' '<sub>:robot: Generated with [Claude Code](https://claude.com/claude-code)</sub>')
$(sg_attr_commit f11.txt 'fix: eleven' '[https://claude.ai/code/session_x](https://claude.ai/code/session_x)')
$(sg_attr_commit f12.txt 'fix: twelve' $'Co\xe2\x80\x91Authored\xe2\x80\x91By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f13.txt 'fix: thirteen' '<b>Claude-Session:</b> https://claude.ai/code/session_x')
$(sg_attr_commit f14.txt 'fix: fourteen' 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>,')
$(sg_attr_commit f15.txt 'fix: fifteen' 'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com><br>')
$(sg_attr_commit f16.txt 'fix: sixteen' 'Co-Authored-By: Claude &lt;noreply@anthropic.com&gt;')
$(sg_attr_commit f17.txt 'fix: seventeen' 'Co-Authored-By: Claude noreply@anthropic.com')
$(sg_attr_commit f18.txt 'fix: eighteen' 'Co-Authored-By: <noreply@anthropic.com>')
$(sg_attr_commit f19.txt 'fix: nineteen' '<p>Generated with Claude Code</p>')
$(sg_attr_commit f20.txt 'fix: twenty' '## Generated with Claude Code')
$(sg_attr_commit f21.txt 'fix: twenty-one' 'Generated with Claude Code<br>')
$(sg_attr_commit f22.txt 'fix: twenty-two' $'Co\xe2\x80\x94Authored\xe2\x80\x94By: Claude <noreply@anthropic.com>')
$(sg_attr_commit f23.txt 'fix: twenty-three' $'Co-Authored-By\xef\xbc\x9a Claude <noreply@anthropic.com>')
$(sg_attr_commit f24.txt 'fix: twenty-four' '<kbd>https://claude.ai/code/session_x</kbd>')
$(sg_attr_commit f25.txt 'fix: twenty-five' 'Claude-Session: https://claude.ai/code/session_01Jea (bot)')
$(sg_attr_commit f26.txt 'fix: twenty-six' 'Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>')
$(sg_attr_commit f27.txt 'fix: twenty-seven' 'Co-authored-by: claude[bot] <209825114+claude[bot]@users.noreply.github.com>')"
sg_run
SG_WANT=""
for k in $(seq 26 -1 0); do SG_WANT="$SG_WANT $(sg_short "HEAD~$k")"; done
sg_expect stage_failed "commit_attribution${SG_WANT}"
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
