# shellcheck shell=bash
# Factory mode in the skills /flow:start runs: specification-capture's three
# SPEC_FACTORY_* blocks and branch-and-task-management's mode check and
# Branch Creation fence (phase 1d, #357; design-step D-05, D-07, D-08, D-27,
# D-31; design factory_mode_in_commands "skills/specification-capture" and
# "skills/branch-and-task-management").
#
# Every scenario runs the shipped text (e2e_run_block by marker, e2e_run_fence
# by a line inside the fence), never a copy. The factory-mode detail of each
# skill, and its blocks, are in the skill's reference file
# (references/specification-capture.md, references/branch-and-task-management.md),
# because a skill body is held to 600 words (flow-load-skills.test.sh); the
# Branch Creation fence stays in its SKILL.md. A block that runs
# in a worker asks bin/flow-worker-mode.sh for the mode itself and reads the
# job key, issue number and branch from the worker environment only after it
# printed FACTORY_MODE=on (Invariant 5). The worker context is the one
# e2e-factory-mode.test.sh calls valid (FM-CTX2's seeding): job 7 in build
# with its clone, current directive issue-7-j1-build-1, a live lease, cwd the
# clone and the eight FLOW_FACTORY_* variables as the launcher sets them.
#
# Ways it can be wrong, written down before the checks:
#   MS-F1  the spec stage keeps a section that already carries this job's
#          marker instead of rewriting it, so a redraft never reaches the
#          journal and the spec hash does not change (D-08)
#   MS-F2  the rewritten section does not start with the job marker, or
#          carries a blank line or other text before it, so the engine's
#          D-07 reader counts it absent and the hash is that of "<absent>"
#   MS-F3  at build, a section with no marker, or with another job's marker
#          (issue-7-j9; issue-7-j10, a key that starts with this one), is
#          taken as this job's: the marker test matches any
#          `flow-factory job=` line or a prefix of the key
#   MS-F4  at build, every section is reported missing whatever it holds (a
#          block that always prints the stop line passes MS-F3's checks)
#   MS-F5  a drafted element's question is stored without --issue, so the
#          worker's add is refused, or pr.md's `list --status answered
#          --issue N` does not find it; or it is not answered by
#          recommendation, or not blocking soft
#   MS-F6  a block run with no worker variable, or in an invalid worker
#          context, writes the journal or stores a question, or prints
#          anything but its one off line or the stop line
#   MS-F7  the Branch Creation fence fetches or makes a branch in a worker,
#          or prints a branch other than the job's
#   MS-F8  the Branch Creation fence prints, exits or does otherwise than at
#          the base commit 57c9667b when no worker variable is set
#   MS-F9  a factory-mode block in a reference file is denied by tier-gate
#          with a factory, without jq or in a valid worker (D-27)
#   MS-F17 flow-goal-record.sh --remove-achieved removes a goal for a
#          process that is not a worker, or a worker of an invalid job; for
#          a goal id other than the job's, or one holding '..' or '/'; for a
#          goal that is active, failed or cancelled (a check widened to every
#          terminal status); through a symlink, the goal file's or the goals
#          directory's, including a goals directory swapped for a symlink
#          after the checks; a file put in the goal's place while it was
#          read; or reports success, or exit 2, for a goal that is not there
#          or that went before it was read (D-06; Claude Code refuses at load
#          a fence with rm of a variable, so the goal block removes an
#          achieved goal through this mode)
#   MS-F18 the goal block, when --remove-achieved refuses, prints anything
#          but FLOW_GOAL_STATE=blocked, or a FLOW_GOAL_ERROR without the
#          script's own reason on one line
#   MS-F19 flow-goal-record.sh takes an option its mode does not use
#          (--lifecycle-file, --merge, --patch, --increment-turns,
#          --from-status or --goal-file with --remove-achieved) and goes on
#          as if it were not there
#
# MS_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# MS_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_ms_ran=" "
ms_run() {
  [ -z "${MS_ONLY:-}" ] || case " $MS_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _ms_ran="$_ms_ran$1 "
}

MS_SPEC_MD=skills/specification-capture/SKILL.md
MS_BTM_MD=skills/branch-and-task-management/SKILL.md
MS_BTM_REF=references/branch-and-task-management.md
MS_SPEC_REF=references/specification-capture.md
MS_MARK='<!-- flow-factory job=issue-7-j1 -->'
# The base of the off-mode comparison (design-step D-31): origin/main when
# this branch started. A later change to the Branch Creation fence made on
# purpose re-pins it or removes MS-BTM2.
MS_BASE=57c9667b
MS_QID_RE='q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6}'

# ---------------------------------------------------------------- helpers
# The valid worker context of e2e-factory-mode.test.sh (fm_at, fm_lease,
# fm_job, fm_seed there), written again here: a test file cannot source
# another.
ms_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
ms_phys() { (cd "$1" && pwd -P); }
ms_io() { printf '%s/area/jobs/issue-%s/io' "$(ms_phys "$E2E_DIR")" "$1"; }
# ms_seed — the main checkout with a probe record, and job 7 in build with
# its clone (fe_job_clone), current directive issue-7-j1-build-1 and a live
# lease written by hand in the shape live_lease_jobs reads. Sets MS_WT (the
# clone) and MS_ENV (the eight worker variables).
ms_seed() {
  local at
  e2e_repo main
  fe_record
  MS_F=$(fe_factory_dir)
  fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
  fe_job_clone 7
  fe_directive issue-7-j1-build-1
  at=$(ms_at 0)
  jq -n --arg at "$at" \
    '{directive: "issue-7-j1-build-1", kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: null}' \
    > "$MS_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
  printf 'lease: job 7, heartbeat now\n' | _e2e_art
  MS_WT="$E2E_DIR/area/worktrees/issue-7"
  MS_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_IO="$(ms_io 7)"
    FLOW_FACTORY_MAIN="$E2E_REPO" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2)
}
# ms_in <cwd> <e2e_run_* call...> — the call with <cwd> as the working
# directory (the scratch repository _e2e_exec runs in).
ms_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  "$@"
  E2E_REPO="$keep"
}
# ms_block <BLOCK> [NAME=value ...] — the specification-capture block from
# the clone, with the eight worker variables and the given ones.
ms_block() {
  local b="$1"; shift
  ms_in "$MS_WT" e2e_run_block "${MS_ENV[@]}" "$@" "$MS_SPEC_REF" "$b"
}
# ms_git <dir> <git arguments> — git in a scratch folder.
ms_git() { local d="$1"; shift; _fe_in_scratch git -C "$d" "$@"; }
# ms_journal <text> — the clone's .decisions/issue-7.md, committed.
ms_journal() {
  mkdir -p "$MS_WT/.decisions"
  printf '%s' "$1" > "$MS_WT/.decisions/issue-7.md"
  ms_git "$MS_WT" add .decisions/issue-7.md && ms_git "$MS_WT" commit -q -m "journal" \
    || _e2e_result fail "committed the journal in the clone"
  printf 'journal .decisions/issue-7.md in the clone, committed:\n%s\n' "$1" | _e2e_art
}
# ms_section <heading> — the journal section as journal-read-section.sh
# prints it, from the clone's working tree.
ms_section() {
  "$E2E_ACTIVE_PLUGIN/bin/journal-read-section.sh" --file "$MS_WT/.decisions/issue-7.md" --heading "$1"
}
# ms_first <heading> — the section's first non-blank line after the heading.
ms_first() { ms_section "$1" | sed 1d | awk 'NF { print; exit }'; }
ms_sha() { _e2e_sha256_stdin; }
# ms_state <dir> — what a block could change: git status, the journal's
# sha256 and the stored questions.
ms_state() {
  printf 'status:%s\n' "$(ms_git "$1" status --porcelain --untracked-files=all | tr '\n' ' ')"
  printf 'journal:%s\n' "$( [ -f "$1/.decisions/issue-7.md" ] && _e2e_sha256 "$1/.decisions/issue-7.md" || printf none)"
  printf 'questions:%s\n' "$(ls "$1/.flow/questions" 2>/dev/null | grep -c '\.yaml$')"
}

# The three bodies a spec run drafts (MS-SKILL2, MS-SKILL5): each a section's
# text without its heading and marker.
MS_SPEC_NEW='_Captured by specification-capture on 2026-12-06. Source: drafted-by-factory._

### Non-goals
- No new command.

### Failure modes
- none — a text change.

### Interface contracts
- The marker line comes first.

### Risk map
| Area | Wrong version | Check |
|---|---|---|
| marker | another key accepted | MS-SKILL3b |
| rewrite | marked section kept | MS-SKILL5 |'
MS_CRIT_NEW='- [ ] The block rewrites every section.
- [ ] The marker comes first.'
MS_DESIGN_NEW='Short: one block per step, named variables only.'
MS_OLD_JOURNAL='# Decision Journal: Issue #7 — x

## Specification

_Captured by specification-capture on 2026-11-01. Source: mixed._

### Non-goals
- old non-goal

## Factory criteria

- [ ] old criterion

## Design

old design
'

# ---------------------------------------------------------------- MS-SKILL1
if ms_run MS-SKILL1; then
_flow_test_begin "specification-capture's factory Step 1 states the job marker rule and that updatedAt staleness is not applied in factory mode (MS-SKILL1)"
e2e_new ms-skill1-text
# Source: design factory_mode_in_commands "skills/specification-capture"
# Step 1 (the updatedAt rule is not applied; a section counts as present only
# with `<!-- flow-factory job=<job key> -->`); plan W3-3 step 1. The
# factory text of Step 1 is in $MS_SPEC_REF's "## Step 1" section, so the
# skill keeps only ordinary-mode rules and its factory pointer (the lead's
# fix list of 2026-12-08, item 5).
e2e_describe "the text of Step 1 of $MS_SPEC_REF"
MS_STEP1=$(awk '/^## Step 1:/ { on = 1; next } /^## Step 2:/ { on = 0 } on' "$E2E_PLUGIN_DIR/$MS_SPEC_REF")
printf 'Step 1:\n%s\n' "$MS_STEP1" | _e2e_art
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep -F '<!-- flow-factory job=<job key> -->' >/dev/null && echo yes || echo no)" "Step 1 names the job marker"
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep -i 'factory mode' | grep 'updatedAt' >/dev/null && printf '%s' "$MS_STEP1" | grep -i 'not applied' >/dev/null && echo yes || echo no)" "Step 1 says the updatedAt staleness rule is not applied in factory mode"
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep 'SPEC_CAPTURE_BLOCK: spec_marker_missing' >/dev/null && echo yes || echo no)" "Step 1 names the build stop line"
e2e_expect_equal yes "$(grep -qF "$MS_SPEC_REF" "$E2E_PLUGIN_DIR/$MS_SPEC_MD" && echo yes || echo no)" "the skill names $MS_SPEC_REF, which holds the factory-mode blocks"
for MS_B in SPEC_FACTORY_MARKER SPEC_FACTORY_REWRITE SPEC_FACTORY_DRAFT; do
  e2e_expect_equal 1 "$(grep -c "^# ${MS_B}_BEGIN\$" "$E2E_PLUGIN_DIR/$MS_SPEC_REF")" "$MS_B is in $MS_SPEC_REF once"
done
# Source: git show 57c9667b:plugins/flow/skills/specification-capture/SKILL.md
# (the skill before factory mode). Ordinary-mode rules stay in the skill
# body, word for word, so an ordinary run reads no factory reference for them.
for MS_RULE in \
  'Cues. Non-goals: `## Non-goals`, `## Out of scope`, "Does NOT". Failure modes: `## Failure modes`, `## Error cases`, "timeout", "fallback". Interface contracts: `## API`, `## Schema`, `## Contract`, type definitions, signatures. Risk map: `## Risks`, `## Tricky parts`, "edge", "subtle", "off-by-one".' \
  'Risk map draft: 2-6 rows from the issue and the touched files. Each: where the logic is likeliest subtly wrong; what the plausible wrong version does (reversed order, off-by-one, wrong precedence, wrong empty case); one input where right and wrong differ.' \
  '(3) reject (update the issue first)' \
  '(replace if present, append otherwise)' \
  'MUST verify'; do
  e2e_expect_equal 1 "$(grep -cF -- "$MS_RULE" "$E2E_PLUGIN_DIR/$MS_SPEC_MD")" "the skill keeps the ordinary-mode rule: ${MS_RULE:0:40}"
done
e2e_expect_equal 0 "$(grep -c 'the reference' "$E2E_PLUGIN_DIR/$MS_SPEC_MD")" "the skill names each reference file instead of saying \"the reference\""
fi

# ---------------------------------------------------------------- MS-SKILL2
if ms_run MS-SKILL2; then
_flow_test_begin "factory spec stage: the marker and rewrite blocks write all three sections with the job marker first, and the spec hash of the commit is the hash of the D-07 text built by hand (MS-SKILL2, D-07, D-08, risk row 3)"
fe_new ms-skill2-rewrite
# Source: design-step D-08 (the spec stage writes all three sections with the
# job marker on every run); D-07 (the hash text: per heading, the heading,
# the body after the marker with the first capture line's date as <date>, no
# trailing blank lines, LF); spec.md risk row "spec_hash input text".
e2e_describe "job 7's clone holds a committed journal whose three sections carry no marker; the marker block, then the rewrite block, run at factory_stage=spec"
ms_seed
ms_journal "$MS_OLD_JOURNAL"
ms_in "$MS_WT" e2e_run_bin "${MS_ENV[@]}" bin/flow-worker-mode.sh
e2e_expect_equal "FACTORY_MODE=on" "$E2E_OUT" "the worker context is valid (flow-worker-mode.sh from the clone)"
ms_block SPEC_FACTORY_MARKER FACTORY_STAGE=spec
e2e_expect_equal 0 "$E2E_RC" "the marker block's exit status"
e2e_expect_equal "FACTORY_MODE=on
SPEC_SECTION_ABSENT=## Specification
SPEC_SECTION_ABSENT=## Factory criteria
SPEC_SECTION_ABSENT=## Design" "$E2E_OUT" "the marker block's stdout at spec (no section carries the marker)"
ms_block SPEC_FACTORY_REWRITE SPEC_BODY="$MS_SPEC_NEW" CRITERIA_BODY="$MS_CRIT_NEW" DESIGN_BODY="$MS_DESIGN_NEW"
e2e_expect_equal 0 "$E2E_RC" "the rewrite block's exit status"
e2e_expect_equal "FACTORY_MODE=on
SPEC_SECTION_WRITTEN=## Specification
SPEC_SECTION_WRITTEN=## Factory criteria
SPEC_SECTION_WRITTEN=## Design" "$E2E_OUT" "the rewrite block's stdout"
for MS_H in '## Specification' '## Factory criteria' '## Design'; do
  e2e_expect_equal "$MS_MARK" "$(ms_first "$MS_H")" "the first non-blank line of $MS_H"
done
ms_git "$MS_WT" add .decisions/issue-7.md && ms_git "$MS_WT" commit -q -m "spec" || _e2e_result fail "committed the rewritten journal"
# The D-07 text, built by hand from the three bodies above: the marker
# removed, the first capture line's date as <date>, no trailing blank line.
MS_TEXT="## Specification
_Captured by specification-capture on <date>. Source: drafted-by-factory._

### Non-goals
- No new command.

### Failure modes
- none — a text change.

### Interface contracts
- The marker line comes first.

### Risk map
| Area | Wrong version | Check |
|---|---|---|
| marker | another key accepted | MS-SKILL3b |
| rewrite | marked section kept | MS-SKILL5 |
## Factory criteria
- [ ] The block rewrites every section.
- [ ] The marker comes first.
## Design
Short: one block per step, named variables only.
"
MS_OLD_TEXT='## Specification
<absent>
## Factory criteria
<absent>
## Design
<absent>
'
MS_WANT=$(printf '%s' "$MS_TEXT" | ms_sha)
MS_OLD=$(printf '%s' "$MS_OLD_TEXT" | ms_sha)
printf 'hand-built D-07 text sha256: %s\nthe old text (every section absent) sha256: %s\n' "$MS_WANT" "$MS_OLD" | _e2e_art
ms_git "$MS_WT" show HEAD:.decisions/issue-7.md > "$E2E_DIR/head-journal.md"
ms_git "$MS_WT" show HEAD~1:.decisions/issue-7.md > "$E2E_DIR/base-journal.md"
fe_py "import _flow_factory_spec as S
print(S.text_hash(open('$E2E_DIR/head-journal.md', encoding='utf-8').read(), 'issue-7-j1'))
print(S.text_hash(open('$E2E_DIR/base-journal.md', encoding='utf-8').read(), 'issue-7-j1'))"
e2e_expect_equal "$MS_WANT
$MS_OLD" "$E2E_OUT" "the engine's spec hash of HEAD, then of the commit before the rewrite"
e2e_expect_equal yes "$([ "$MS_WANT" != "$MS_OLD" ] && echo yes || echo no)" "the hash after the rewrite differs from the hash of the old text"
fi

# ---------------------------------------------------------------- MS-SKILL3, MS-SKILL3b
if ms_run MS-SKILL3 || ms_run MS-SKILL3b; then
_flow_test_begin "factory build stage: the marker block stops on a section without this job's marker, and passes one that carries it (MS-SKILL3, MS-SKILL3b)"
fe_new ms-skill3-build
# Source: plan W3-3 step 1 (at build, a section without the marker prints
# `SPEC_CAPTURE_BLOCK: spec_marker_missing <heading>`); design-step D-07 item 3
# (the first non-blank line after the heading is exactly
# `<!-- flow-factory job=<job_key> -->`; any other text, another job's key
# among them, is absent).
e2e_describe "job 7's clone; the marker block at factory_stage=build over journals whose sections carry this job's marker, none, or another job's"
ms_seed
# ms_build <name> <spec marker> — a journal whose ## Factory criteria and
# ## Design carry this job's marker and whose ## Specification starts with
# the given line (none: a body line), then the marker block at build.
ms_build() {
  local first="$2" body
  e2e_describe "($1) ## Specification starts with: $first"
  body="# Decision Journal: Issue #7 — x

## Specification

$first
### Non-goals
- n

## Factory criteria

$MS_MARK
- [ ] c

## Design

$MS_MARK
d
"
  ms_journal "$body"
  ms_block SPEC_FACTORY_MARKER FACTORY_STAGE=build
  e2e_expect_equal 0 "$E2E_RC" "($1) the marker block's exit status"
}
if ms_run MS-SKILL3; then
  ms_build "all three marked" "$MS_MARK"
  e2e_expect_equal "FACTORY_MODE=on
SPEC_SECTION_MARKED=## Specification
SPEC_SECTION_MARKED=## Factory criteria
SPEC_SECTION_MARKED=## Design" "$E2E_OUT" "(all three marked) stdout: every section this job's, no stop line"
  ms_build "no marker" "_Captured by specification-capture on 2026-11-01. Source: mixed._"
  e2e_expect_equal "FACTORY_MODE=on
SPEC_CAPTURE_BLOCK: spec_marker_missing ## Specification
SPEC_SECTION_MARKED=## Factory criteria
SPEC_SECTION_MARKED=## Design" "$E2E_OUT" "(no marker) stdout"
fi
if ms_run MS-SKILL3b; then
  ms_build "job issue-7-j9" '<!-- flow-factory job=issue-7-j9 -->'
  e2e_expect_line "SPEC_CAPTURE_BLOCK: spec_marker_missing ## Specification"
  e2e_expect_no_line "SPEC_SECTION_MARKED=## Specification"
  ms_build "job issue-7-j10, a key that starts with this job's" '<!-- flow-factory job=issue-7-j10 -->'
  e2e_expect_line "SPEC_CAPTURE_BLOCK: spec_marker_missing ## Specification"
  e2e_expect_no_line "SPEC_SECTION_MARKED=## Specification"
fi
fi

# ---------------------------------------------------------------- MS-SKILL5
if ms_run MS-SKILL5; then
_flow_test_begin "factory spec stage: sections that already carry this job's marker are rewritten with the new draft (MS-SKILL5, D-08)"
fe_new ms-skill5-redraft
# Source: design-step D-08 (the spec stage writes all three sections on every
# run, first or redraft: the marker decides what build may reuse, not what
# spec keeps).
e2e_describe "job 7's clone holds a journal whose three sections carry this job's marker and an old body; the rewrite block runs with new bodies"
ms_seed
ms_journal "# Decision Journal: Issue #7 — x

## Specification

$MS_MARK
_Captured by specification-capture on 2026-11-01. Source: mixed._
### Non-goals
- old non-goal

## Factory criteria

$MS_MARK
- [ ] old criterion

## Design

$MS_MARK
old design
"
ms_block SPEC_FACTORY_REWRITE SPEC_BODY="$MS_SPEC_NEW" CRITERIA_BODY="$MS_CRIT_NEW" DESIGN_BODY="$MS_DESIGN_NEW"
e2e_expect_equal 0 "$E2E_RC" "the rewrite block's exit status"
e2e_expect_line "SPEC_SECTION_WRITTEN=## Design"
# journal-append.sh writes a section as its heading, a blank line, the text
# and one blank line (_journal_atomic._splice_section).
e2e_expect_equal "## Specification

$MS_MARK
$MS_SPEC_NEW" "$(ms_section '## Specification')" "## Specification after the run"
e2e_expect_equal "## Factory criteria

$MS_MARK
$MS_CRIT_NEW" "$(ms_section '## Factory criteria')" "## Factory criteria after the run"
e2e_expect_equal "## Design

$MS_MARK
$MS_DESIGN_NEW" "$(ms_section '## Design')" "## Design after the run"
e2e_expect_equal 0 "$(grep -c -e 'old non-goal' -e 'old criterion' -e 'old design' "$MS_WT/.decisions/issue-7.md")" "lines of the old bodies left in the journal"
fi

# ---------------------------------------------------------------- MS-SKILL6
if ms_run MS-SKILL6; then
_flow_test_begin "the three SPEC_FACTORY_* blocks print only their off line with no worker variable, and only the stop line in an invalid worker context, and change no file (MS-SKILL6, D-05)"
fe_new ms-skill6-off-invalid
# Source: design-step D-05 (the specification-capture blocks: `on` runs the
# block, `off` prints `SPEC_CAPTURE_BLOCK: not_factory_mode` and does nothing
# else, anything else prints the value and `factory context invalid;
# stopping`); D-03 check 8 (FLOW_FACTORY_GOAL_ID must equal job.json's).
e2e_describe "job 7's clone with a committed journal whose sections carry no marker; each block run with its inputs, (a) with no worker variable, (b) with the eight variables but FLOW_FACTORY_GOAL_ID=issue-7-f9"
ms_seed
ms_journal "$MS_OLD_JOURNAL"
# ms_each <label> [NAME=value ...] — each block from the clone with its
# inputs and the given variables.
ms_each() {
  local label="$1" b before
  shift
  for b in SPEC_FACTORY_MARKER SPEC_FACTORY_REWRITE SPEC_FACTORY_DRAFT; do
    before=$(ms_state "$MS_WT")
    ms_in "$MS_WT" e2e_run_block "$@" FACTORY_STAGE=build SPEC_BODY="$MS_SPEC_NEW" CRITERIA_BODY="$MS_CRIT_NEW" \
      DESIGN_BODY="$MS_DESIGN_NEW" SPEC_ELEMENT="Risk map" SPEC_DRAFT="two rows" "$MS_SPEC_REF" "$b"
    e2e_expect_equal 0 "$E2E_RC" "($label) $b exit status"
    e2e_expect_equal "$MS_WANT_OUT" "$E2E_OUT" "($label) $b stdout"
    e2e_expect_equal "$before" "$(ms_state "$MS_WT")" "($label) $b changed nothing (git status, journal, questions)"
  done
}
MS_WANT_OUT="SPEC_CAPTURE_BLOCK: not_factory_mode"
ms_each "a: no worker variable"
MS_WANT_OUT="FACTORY_MODE=invalid
factory context invalid; stopping"
ms_each "b: invalid context" "${MS_ENV[@]}" FLOW_FACTORY_GOAL_ID=issue-7-f9
fi

# ---------------------------------------------------------------- MS-SKILL4
if ms_run MS-SKILL4; then
_flow_test_begin "factory mode: each drafted element is stored as a soft decision question for the job's issue and answered by recommendation (MS-SKILL4, AC5)"
fe_new ms-skill4-drafts
# Source: plan W3-3 step 1 (`flow-question.sh add --journal --class decision
# --blocking soft --issue <N> --option "accept draft" --option "edit"
# --option "reject" ... --recommendation "accept draft"`, then `answer <id>
# --choice 1 --by recommendation --journal`); Invariant 9; pr.md step 8 reads
# `list --status answered --issue N`.
e2e_describe "job 7's clone; the draft block run for two drafted elements, Failure modes and Risk map, once per shell (each shell's run stores its own two questions)"
ms_seed
ms_journal "$MS_OLD_JOURNAL"
MS_SEEN=" "
for MS_SH in $E2E_FENCE_SHELLS; do
  for MS_EL in "Failure modes" "Risk map"; do
    E2E_FENCE_SHELLS="$MS_SH" ms_block SPEC_FACTORY_DRAFT SPEC_ELEMENT="$MS_EL" SPEC_DRAFT="a draft of the $MS_EL"
    fe_mask_output "$MS_QID_RE" "<question id>"
    e2e_expect_equal 0 "$E2E_RC" "($MS_SH, $MS_EL) exit status"
    e2e_expect_equal 2 "$(printf '%s\n' "$E2E_OUT" | grep -c .)" "($MS_SH, $MS_EL) stdout lines ($E2E_OUT)"
    e2e_expect_line "FACTORY_MODE=on"
    MS_QID=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^SPEC_DRAFT_QUESTION=\(q-[^ ]*\) answered$/\1/p')
    e2e_expect_equal yes "$(printf '%s' "$MS_QID" | grep -E "^$MS_QID_RE\$" >/dev/null && echo yes || echo no)" "($MS_SH, $MS_EL) the block names its stored question"
    ms_in "$MS_WT" e2e_run_bin bin/flow-question.sh get "$MS_QID"
    fe_mask_output "$MS_QID_RE" "<question id>"
    fe_mask_output '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' "<time>"
    e2e_expect_line "answered_by: recommendation"
    e2e_expect_line "blocking: soft"
    e2e_expect_line "class: decision"
    e2e_expect_line "issue: 7"
    e2e_expect_line "status: answered"
    MS_SEEN="$MS_SEEN$MS_QID "
  done
done
ms_in "$MS_WT" e2e_run_bin bin/flow-question.sh list --status answered --issue 7
fe_mask_output "$MS_QID_RE" "<question id>"
MS_N=$(printf '%s\n' "$E2E_OUT" | grep -c .)
e2e_expect_equal "$(( $(printf '%s' "$E2E_FENCE_SHELLS" | wc -w) * 2 ))" "$MS_N" "answered questions listed for issue 7"
for MS_QID in $MS_SEEN; do
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c "^$MS_QID|answered|decision|soft|7|")" "the list holds $MS_QID as an answered soft decision for issue 7"
done
e2e_expect_equal "$(printf '%s' "$E2E_FENCE_SHELLS" | wc -w | tr -d ' ')" "$(printf '%s\n' "$E2E_OUT" | grep -c 'Risk map')" "questions naming Risk map, one per shell"
fi

# ---------------------------------------------------------------- MS-BTM1
if ms_run MS-BTM1; then
_flow_test_begin "branch-and-task-management in a worker: the mode check prints FACTORY_PRECONDITIONS=ok, and Branch Creation prints the job's branch with no fetch and no new branch (MS-BTM1, D-05, D-06)"
fe_new ms-btm1-worker
# Source: plan W3-3 step 2 (Pre-Conditions print FACTORY_PRECONDITIONS=ok
# after the skill's own flow-worker-mode.sh call; the Branch Creation fence
# prints FACTORY_BRANCH=$FLOW_FACTORY_BRANCH and stops with no fetch and no
# checkout); design-step D-06 (branch creation is skipped; the branch comes
# from the engine); fe_job (branch feature/issue-7-x-2).
e2e_describe "job 7's clone in a valid worker context; git on the PATH is a shim that logs each call's arguments and runs git"
ms_seed
MS_REAL_GIT=$(command -v git)
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/git-calls.log"\nexec %s "$@"\n' "$E2E_DIR" "$MS_REAL_GIT" > "$E2E_BIN/git"
chmod +x "$E2E_BIN/git"
: > "$E2E_DIR/git-calls.log"
MS_BRANCHES=$(ms_git "$MS_WT" for-each-ref --format='%(refname)' refs/heads)
e2e_expect_equal yes "$(grep -F 'BTM_FACTORY_PRECONDITIONS' "$E2E_PLUGIN_DIR/$MS_BTM_MD" | grep -F "$MS_BTM_REF" >/dev/null && echo yes || echo no)" "the skill's Pre-Conditions send a worker to the mode check in $MS_BTM_REF"
ms_in "$MS_WT" e2e_run_block "${MS_ENV[@]}" "$MS_BTM_REF" BTM_FACTORY_PRECONDITIONS
e2e_expect_equal 0 "$E2E_RC" "the mode check's exit status"
e2e_expect_equal "FACTORY_MODE=on
FACTORY_PRECONDITIONS=ok" "$E2E_OUT" "the mode check's stdout"
ms_in "$MS_WT" e2e_run_fence "${MS_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MS_BTM_MD" 'git fetch origin'
e2e_expect_equal 0 "$E2E_RC" "Branch Creation's exit status"
e2e_expect_equal "FACTORY_MODE=on
FACTORY_BRANCH=feature/issue-7-x-2" "$E2E_OUT" "Branch Creation's stdout"
printf 'git calls:\n%s\n' "$(cat "$E2E_DIR/git-calls.log")" | _e2e_art
e2e_expect_equal 0 "$(grep -cE '(^| )(fetch|checkout|switch|branch)( |$)' "$E2E_DIR/git-calls.log")" "git fetch, checkout, switch or branch calls"
e2e_expect_equal "$MS_BRANCHES" "$(ms_git "$MS_WT" for-each-ref --format='%(refname)' refs/heads)" "the clone's branches"
e2e_expect_equal "" "$(cat "$E2E_GH/unhandled.log")" "gh calls"
fi

# ---------------------------------------------------------------- MS-BTM2
if ms_run MS-BTM2; then
_flow_test_begin "branch-and-task-management with no worker variable: Branch Creation does at HEAD what it does at $MS_BASE, and the mode check prints nothing (MS-BTM2, D-31)"
e2e_new ms-btm2-off
# Source: design-step D-31 (off-mode identity against the base commit's own
# fence run with the base commit's own plugin tree, same paths, fixed commit
# dates; flow.factory.enabled unset and true); Invariant 1. The expected
# output is the base commit's own output.
e2e_describe "Branch Creation of $MS_BASE (git archive of plugins/flow, unpacked) and of HEAD, each in a fresh repository with a local origin at the same relative path, the gh stub answering repo view with main; settings (a) flow.factory.enabled unset, (b) true"
MS_BASE_PLUGIN="$E2E_DIR/base-plugin"
mkdir -p "$MS_BASE_PLUGIN"
if (cd "$REPO_ROOT" && command git archive "$MS_BASE" plugins/flow) | tar -x -C "$MS_BASE_PLUGIN" 2>"$E2E_DIR/archive.err"; then
  MS_BASE_PLUGIN="$MS_BASE_PLUGIN/plugins/flow"
else
  _e2e_result fail "unpacked plugins/flow of $MS_BASE ($(cat "$E2E_DIR/archive.err"))"
fi
e2e_gh_fixture repo '{"defaultBranchRef":{"name":"main"}}'
# ms_side <side> <plugin> — a fresh repository under $E2E_DIR/<side> with a
# bare origin, commits made at one fixed date; then Branch Creation of that
# plugin's skill from it. Sets MS_SIDE_OUT to the fence's exit status,
# stdout, stderr and the repository's branches, with the side's folder as
# <side>.
ms_side() {
  local side="$1" plugin="$2" d="$E2E_DIR/$1"
  mkdir -p "$d/repo"
  ( _e2e_git_env
    export GIT_AUTHOR_DATE='2026-12-01T00:00:00Z' GIT_COMMITTER_DATE='2026-12-01T00:00:00Z'
    cd "$d/repo" && git init -q -b main && git config user.email e2e@example.invalid && git config user.name e2e \
      && git config commit.gpgsign false && printf 'e2e\n' > README.md && git add README.md && git commit -q -m init \
      && git clone -q --bare . "$d/origin.git" && git remote add origin "$d/origin.git" ) \
    || _e2e_result fail "($side) seeded the repository"
  E2E_ACTIVE_PLUGIN="$plugin"
  ms_in "$d/repo" e2e_run_fence "$plugin/$MS_BTM_MD" 'git fetch origin'
  MS_SIDE_OUT="rc=$E2E_RC
--- stdout
$E2E_OUT
--- stderr
$E2E_ERR
--- branches
$( (_e2e_git_env; git -C "$d/repo" for-each-ref --format='%(refname)' refs/heads) )"
  MS_SIDE_OUT=${MS_SIDE_OUT//"$d"/<side>}
  E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
}
# The fence makes a branch, so a second shell in the same repository would
# find it made: each shell gets fresh repositories of its own.
MS_SHELLS="$E2E_FENCE_SHELLS"
for MS_SET in a b; do
  [ "$MS_SET" = b ] && fe_enable
  for MS_SH in $MS_SHELLS; do
    E2E_FENCE_SHELLS="$MS_SH"
    ms_side "base-$MS_SET-$MS_SH" "$MS_BASE_PLUGIN"
    MS_BASE_OUT="$MS_SIDE_OUT"
    ms_side "head-$MS_SET-$MS_SH" "$E2E_PLUGIN_DIR"
    printf '(%s, %s) base:\n%s\n(%s, %s) head:\n%s\n' "$MS_SET" "$MS_SH" "$MS_BASE_OUT" "$MS_SET" "$MS_SH" "$MS_SIDE_OUT" | _e2e_art
    e2e_expect_equal "$MS_BASE_OUT" "$MS_SIDE_OUT" "($MS_SET, $MS_SH) Branch Creation at HEAD against $MS_BASE: exit status, stdout, stderr and branches"
    e2e_expect_equal yes "$(printf '%s' "$MS_SIDE_OUT" | grep -xF 'refs/heads/feature/issue-{N}-{desc}' >/dev/null && echo yes || echo no)" "($MS_SET, $MS_SH) the ordinary path ran (it made its branch)"
  done
  E2E_FENCE_SHELLS="$MS_SHELLS"
  ms_in "$E2E_DIR/head-$MS_SET-${MS_SHELLS%% *}/repo" e2e_run_block "$MS_BTM_REF" BTM_FACTORY_PRECONDITIONS
  e2e_expect_equal "0|" "$E2E_RC|$E2E_OUT" "($MS_SET) the mode check's exit status and stdout"
done
e2e_expect_equal "" "$(cat "$E2E_GH/unhandled.log")" "gh calls left unanswered"
fi

# ---------------------------------------------------------------- MS-TG1
if ms_run MS-TG1; then
_flow_test_begin "the factory-mode blocks of the two reference files pass tier-gate with a factory, without jq and in a valid worker (MS-TG1, D-27)"
fe_new ms-tg1-blocks
# Source: design-step D-27 (the job marker text `flow-factory job=` in the
# SPEC_FACTORY_* blocks costs one parse and no deny: rule 1 denies only text
# naming flow-factory.sh or _flow_factory.py, rule 3 needs a comment or
# review post). FM-TG1 (e2e-factory-mode.test.sh) runs the fences of its own
# file list, which names the skills but not these reference files.
e2e_describe "SPEC_FACTORY_MARKER, SPEC_FACTORY_REWRITE, SPEC_FACTORY_DRAFT and BTM_FACTORY_PRECONDITIONS, each sent to hooks/scripts/tier-gate.sh as a Bash PreToolUse payload: (b) a factory folder and flow.factory.enabled true; (c) as (b) with no jq on PATH; (d) the eight variables of a valid job 7, cwd its clone"
ms_seed
fe_enable
MS_TD="$E2E_DIR/blocks"
mkdir -p "$MS_TD"
for MS_B in "$MS_SPEC_REF:SPEC_FACTORY_MARKER" "$MS_SPEC_REF:SPEC_FACTORY_REWRITE" "$MS_SPEC_REF:SPEC_FACTORY_DRAFT" "$MS_BTM_REF:BTM_FACTORY_PRECONDITIONS"; do
  (cd "$E2E_PLUGIN_DIR" && flow_block "${MS_B%%:*}" "${MS_B##*:}") > "$MS_TD/${MS_B##*:}" || _e2e_result fail "extracted ${MS_B##*:}"
done
# ms_tg <setting> <cwd> [NAME=value ...] — each block through tier-gate.
ms_tg() {
  local setting="$1" cwd="$2" p got
  shift 2
  for p in "$MS_TD"/*; do
    e2e_run_hook "$@" hooks/scripts/tier-gate.sh "$(jq -cn --rawfile c "$p" --arg cwd "$cwd" '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}')"
    got=$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "unparsed"' 2>/dev/null)
    [ -n "$E2E_OUT" ] || got=silent
    e2e_expect_equal 0 "$E2E_RC" "($setting) exit status for $(basename "$p")"
    e2e_expect_equal yes "$([ "$got" != deny ] && echo yes || echo no)" "($setting) $(basename "$p") not denied ($got)"
  done
}
ms_tg b "$E2E_REPO"
ms_tg c "$E2E_REPO" PATH="$(e2e_path_without jq)"
ms_tg d "$MS_WT" "${MS_ENV[@]}"
fi

# ======================================================= /flow:start (W4-1)
# start.md's fences in factory mode and its off-mode live-job guard (design
# factory_mode_in_commands "start.md" items 1-8; design-step D-05, D-06,
# D-08, D-21, D-28). The fences are found by a line of their text, as other
# suites find them: the preflight by `PREFLIGHT_STATE=BLOCKED`, EXPLORE by
# `### Issue Reference`, the goal block by `FLOW_GOAL_MODE=$GOAL_MODE`, the
# FlowRun block by its markers.
#
# Ways it can be wrong, written down before the checks:
#   MS-F10 a fence in a worker runs its ordinary path, or prints output
#          before it stops in an invalid context or when the mode script
#          cannot start (an empty answer read as off) (D-05)
#   MS-F11 EXPLORE still reads the issue and its comments from GitHub in a
#          worker, or goes on with no issue text when in/issue.md is missing
#   MS-F12 the goal block keeps issue-N as the goal id, prints `terminal`
#          for the job's own goal of an earlier build, says `create` for an
#          achieved goal without removing it (so --create refuses), or reads
#          goalCreation/enabled from the clone's settings in a worker (D-06)
#   MS-F13 the FlowRun block links the run to issue-N, not the job's goal
#   MS-F14 the clean-tree check fails in a job clone on the lock files and
#          auto-log the prepare ignore rules hide
#   MS-F15 the off-mode guard runs when flow.factory.enabled is unset or
#          false (a status call, a new line), prints a line when the issue
#          has no job, stops on an unavailable factory, or does not stop on
#          a live job (D-21)
#   MS-F16 the factory-mode sentences that tell the model which steps do not
#          run in a build (risk check, design step, verdict judge and its
#          manifest emit, goal evaluation, each question of Phase 1) are
#          missing, so a worker runs them (D-08, D-28)

MS_START_MD=commands/start.md
MS_PRE='PREFLIGHT_STATE=BLOCKED'
MS_EXPLORE='### Issue Reference'
MS_GOALB='FLOW_GOAL_MODE=$GOAL_MODE'
MS_STOP='factory context invalid; stopping'
# The in/ file the engine writes for EXPLORE (references/flow-factory.md,
# `in/issue.md`): the issue quoted inside an UNTRUSTED fence.
MS_ISSUE_MD='<<<UNTRUSTED_ISSUE_ITEM id=body>>>
# Off mode guard

- [ ] The start command reads the issue from the in/ file.
<<<END_UNTRUSTED_ISSUE_ITEM id=body>>>'

# ms_new <name> — a scenario on e2e.sh's gh stub (it answers from fixtures
# and logs every other call), with the factory's user site for fe_python.
ms_new() {
  _fe_cleanup
  e2e_new "$1"
  fe_user_site
}
# ms_gh_log — put a shim in front of the gh stub that writes each call's
# arguments to $E2E_DIR/gh-calls.log: the stub itself logs only the calls
# no fixture answers, and every `issue view N ...` form shares one fixture.
ms_gh_log() {
  mv "$E2E_BIN/gh" "$E2E_BIN/gh-fixtures"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/gh-calls.log"\nexec "%s/gh-fixtures" "$@"\n' "$E2E_DIR" "$E2E_BIN" > "$E2E_BIN/gh"
  chmod +x "$E2E_BIN/gh"
  : > "$E2E_DIR/gh-calls.log"
}
# ms_gh_calls — the logged gh calls, each once: a fence runs once per shell
# in E2E_FENCE_SHELLS, and each run makes the same calls.
ms_gh_calls() { LC_ALL=C sort -u "$E2E_DIR/gh-calls.log"; }
# ms_start <fence text> [NAME=value ...] — the start.md fence holding that
# text, from job 7's clone, with the eight worker variables and the argument 7.
ms_start() {
  local m="$1"; shift
  ms_in "$MS_WT" e2e_run_fence "${MS_ENV[@]}" "$@" "$E2E_ACTIVE_PLUGIN/$MS_START_MD" "$m" 7
}
ms_issue_fixtures() {
  e2e_gh_fixture auth 'Logged in to github.com account e2e-user'
  e2e_gh_fixture issue-7 '{"number":7,"title":"Off mode guard","body":"From GitHub.","state":"OPEN","labels":[],"assignees":[],"milestone":null}'
  e2e_gh_fixture repo '{"nameWithOwner":"flow-e2e/scratch","defaultBranchRef":{"name":"main"}}'
  e2e_gh_fixture comments-7 '[{"user":{"login":"e2e-user"},"created_at":"2026-12-01T00:00:00Z","body":"From GitHub."}]'
}
# ms_goal_file <id> <status> — a goal in the clone's .flow/goals, committed.
ms_goal_file() {
  ms_in "$MS_WT" e2e_goal "$1" feature/issue-7-x-2 "$2" "true"
  ms_git "$MS_WT" add ".flow/goals/$1.goal.yaml" && ms_git "$MS_WT" commit -q -m "goal $1" \
    || _e2e_result fail "committed goal $1 in the clone"
  printf 'goal %s (%s) in the clone, committed\n' "$1" "$2" | _e2e_art
}
# ms_text <from> <to> — start.md's lines from the first line starting with
# <from> (leading blanks ignored) up to the line before the next line
# holding <to>.
ms_text() {
  awk -v a="$1" -v b="$2" '{ t = $0; sub(/^[ \t]+/, "", t) } index(t, a) == 1 && !on && !done { on = 1 } on && index($0, b) { on = 0; done = 1 } on' "$E2E_PLUGIN_DIR/$MS_START_MD"
}
# ms_holds <text> <part> — yes when <text> holds <part>.
ms_holds() { case "$1" in *"$2"*) printf yes ;; *) printf no ;; esac; }
# ms_has <text> <word>... — yes when one line of <text> holds every word.
ms_has() {
  local t="$1"; shift
  printf '%s\n' "$t" | "$(fe_python)" -I -c '
import sys
words = sys.argv[1:]
print("yes" if any(all(w in l for w in words) for l in sys.stdin.read().split("\n")) else "no")' "$@"
}

# ---------------------------------------------------------------- MS-PRE1
if ms_run MS-PRE1; then
_flow_test_begin "start.md preflight in a worker prints FACTORY_MODE=on and keeps its checks; in an invalid context it prints the mode and the stop line and nothing else (MS-PRE1, D-05)"
ms_new ms-pre1-preflight
# Source: design factory_mode_in_commands "start.md" item 1 (prints
# FACTORY_MODE; gh auth status, issue state and ls-remote run as in an
# ordinary run); design-step D-05 (invalid: the value it got and the stop
# line, before any other output); D-03 check 7 (cwd the main checkout is
# invalid).
e2e_describe "job 7 valid, its clone on feature/issue-7-x-2; gh answers auth status and issue 7 (state OPEN); (a) from the clone; (b) the same variables from the main checkout"
ms_seed
ms_issue_fixtures
ms_gh_log
ms_start "$MS_PRE"
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "(a) the first line of stdout"
e2e_expect_line "### Pre-Flight"
e2e_expect_line "ISSUE_NUM=7"
e2e_expect_line "PREFLIGHT_STATE=PASSED"
e2e_expect_no_line "$MS_STOP"
e2e_expect_equal "auth status
issue view 7 --json state --jq .state" "$(ms_gh_calls)" "(a) gh calls: the auth and issue-state reads only"
: > "$E2E_DIR/gh-calls.log"
ms_in "$E2E_REPO" e2e_run_fence "${MS_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MS_START_MD" "$MS_PRE" 7
e2e_expect_equal 0 "$E2E_RC" "(b) exit status"
e2e_expect_equal "FACTORY_MODE=invalid
$MS_STOP" "$E2E_OUT" "(b) stdout: the mode and the stop line only"
e2e_expect_equal "" "$(ms_gh_calls)" "(b) gh calls"
fi

# ---------------------------------------------------------------- MS-PRE2
if ms_run MS-PRE2; then
_flow_test_begin "start.md preflight in a job clone after a spec finalize commit: the clean-tree check passes with the ignored lock files, auto-log and runs/ present, and fails on another untracked file (MS-PRE2)"
ms_new ms-pre2-clean-tree
# Source: design factory_mode_in_commands "start.md" item 1 (the :101
# clean-tree check is unchanged and passes: io is outside the worktree,
# runs/ ignores itself, lock files and auto-log are in info/exclude, the
# finalize commit clears tracked dirt). The ignore lines are the prepare
# list of design stages L52-L58, as _flow_factory_git.ignore_lines states
# it for the default folders (.flow, .decisions); prepare writes them, and
# fe_job_clone (a plain clone) does not, so they are written here.
e2e_describe "job 7's clone with the prepare ignore lines in .git/info/exclude and runs/.gitignore '*'; the spec stage's journal committed (the finalize commit); then a goal lock, a journal lock, a .claude lock, an auto-log file, a watch/ file and a run folder; (b) one more untracked file, notes.txt"
ms_seed
ms_issue_fixtures
printf '%s\n' '.flow/goals/*.lock' '.flow/watch/' '.claude/*.lock' '.decisions/*.lock' '.decisions/auto-log/' >> "$MS_WT/.git/info/exclude"
mkdir -p "$MS_WT/.flow/runs" "$MS_WT/.flow/goals" "$MS_WT/.flow/watch" "$MS_WT/.claude" "$MS_WT/.decisions/auto-log" "$MS_WT/.flow/runs/2026-12-08T000000Z-issue-7"
printf '*\n' > "$MS_WT/.flow/runs/.gitignore"
ms_journal "$MS_OLD_JOURNAL"
printf 'x\n' > "$MS_WT/.flow/goals/issue-7-f2.goal.yaml.lock"
printf 'x\n' > "$MS_WT/.decisions/issue-7.md.lock"
printf 'x\n' > "$MS_WT/.claude/settings.lock"
printf '{}\n' > "$MS_WT/.decisions/auto-log/2026-12-08.jsonl"
printf 'x\n' > "$MS_WT/.flow/watch/pid"
printf 'x\n' > "$MS_WT/.flow/runs/2026-12-08T000000Z-issue-7/run.yaml"
printf 'clone status --ignored:\n%s\n' "$(ms_git "$MS_WT" status --porcelain --ignored --untracked-files=all)" | _e2e_art
ms_start "$MS_PRE"
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_line "FACTORY_MODE=on"
e2e_expect_no_line "PREFLIGHT_FAIL=Uncommitted changes"
e2e_expect_line "PREFLIGHT_ERRORS=0"
e2e_expect_line "PREFLIGHT_STATE=PASSED"
printf 'notes\n' > "$MS_WT/notes.txt"
ms_start "$MS_PRE"
e2e_expect_line "FACTORY_MODE=on"
e2e_expect_line "PREFLIGHT_FAIL=Uncommitted changes"
e2e_expect_line "PREFLIGHT_STATE=BLOCKED"
fi

# ---------------------------------------------------------------- MS-PRE3
if ms_run MS-PRE3; then
_flow_test_begin "start.md's factory-mode fences in a worker whose mode script cannot start: each prints the stop line and nothing else (MS-PRE3, D-05)"
ms_new ms-pre3-no-mode
# Source: design-step D-05 (anything but FACTORY_MODE=on or off with a
# worker variable set, an empty answer from a script that cannot start
# among them, prints the value when not empty and the stop line, and stops
# before any other output; only with no worker variable does an empty
# answer run the ordinary path).
e2e_describe "job 7 valid; a plugin copy with bin/flow-worker-mode.sh not executable; the preflight, EXPLORE, the goal block and the FlowRun block from the clone with the eight variables"
ms_seed
ms_issue_fixtures
ms_gh_log
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || _e2e_result fail "copied the plugin"
E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
chmod a-x "$E2E_ACTIVE_PLUGIN/bin/flow-worker-mode.sh"
printf 'plugin: a copy with bin/flow-worker-mode.sh mode a-x\n' | _e2e_art
for MS_F in "$MS_PRE" "$MS_EXPLORE" "$MS_GOALB"; do
  ms_start "$MS_F"
  e2e_expect_equal "0|$MS_STOP" "$E2E_RC|$E2E_OUT" "(fence with $MS_F) exit status|stdout"
done
ms_in "$MS_WT" e2e_run_block "${MS_ENV[@]}" "$MS_START_MD" FLOW_RUN_BLOCK 7
e2e_expect_equal "0|$MS_STOP" "$E2E_RC|$E2E_OUT" "(FLOW_RUN_BLOCK) exit status|stdout"
e2e_expect_equal "" "$(ms_gh_calls)" "gh calls"
e2e_expect_equal "" "$(ms_git "$MS_WT" status --porcelain --untracked-files=all)" "the clone's status"
E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
fi

# ---------------------------------------------------------------- MS-EXPLORE1
if ms_run MS-EXPLORE1; then
_flow_test_begin "start.md EXPLORE in a worker prints in/issue.md and reads neither the issue nor its comments from GitHub; with in/issue.md missing it stops (MS-EXPLORE1)"
ms_new ms-explore1-issue-md
# Source: design factory_mode_in_commands "start.md" item 2 (in/issue.md
# instead of gh issue view; plan W4-1 step 2: skip the comment count);
# plan section 3 row 6; W4 common text (a fence that cannot get a value
# prints FACTORY_INPUT_MISSING=<file> and the stop line; a missing in/
# file is never replaced by a gh call).
e2e_describe "job 7 valid; in/issue.md holds a quoted issue; gh has fixtures for the issue and its comments, so a call would succeed and be logged; (b) in/issue.md removed"
ms_seed
ms_issue_fixtures
ms_gh_log
printf '%s\n' "$MS_ISSUE_MD" > "$(ms_io 7)/in/issue.md"
ms_start "$MS_EXPLORE"
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "(a) the first line of stdout"
e2e_expect_line "ISSUE_NUM=7"
e2e_expect_equal yes "$(ms_holds "$E2E_OUT" "### Issue Details
$MS_ISSUE_MD")" "(a) in/issue.md follows ### Issue Details"
e2e_expect_no_line "COMMENT_COUNT=0"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^COMMENT')" "(a) comment lines"
e2e_expect_equal 0 "$(grep -c '^issue view' "$E2E_DIR/gh-calls.log")" "(a) gh issue view calls"
e2e_expect_equal 0 "$(grep -c 'comments' "$E2E_DIR/gh-calls.log")" "(a) gh comment reads"
e2e_expect_equal 0 "$(grep -vc '^repo view ' "$E2E_DIR/gh-calls.log")" "(a) gh calls other than repo view ($(tr '\n' ';' < "$E2E_DIR/gh-calls.log"))"
rm "$(ms_io 7)/in/issue.md"
: > "$E2E_DIR/gh-calls.log"
ms_start "$MS_EXPLORE"
e2e_expect_equal "0|FACTORY_MODE=on
FACTORY_INPUT_MISSING=in/issue.md
$MS_STOP" "$E2E_RC|$E2E_OUT" "(b) exit status|stdout"
e2e_expect_equal "" "$(ms_gh_calls)" "(b) gh calls"
fi

# ---------------------------------------------------------------- MS-CRIT1
if ms_run MS-CRIT1; then
_flow_test_begin "start.md's factory-mode criteria read command, run as the prose writes it, prints the marked ## Factory criteria's two items (MS-CRIT1)"
ms_new ms-crit1-criteria
# Source: design factory_mode_in_commands "start.md" item 3 (criteria come
# from `## Factory criteria` carrying this job's marker); plan W4-1 step 3
# (the `- [ ]` lines, read with journal-read-section.sh). The journal's two
# items are the expected lines; the other lines of the section are not
# criteria.
e2e_describe "the command in start.md's factory-mode criteria sentence (the code span naming journal-read-section.sh), run from job 7's clone with FLOW_ROOT the plugin and ISSUE_NUM=7, on a journal whose three sections carry the job marker"
ms_seed
ms_journal "# Decision Journal: Issue #7 — x

## Specification

$MS_MARK
_Captured by specification-capture on 2026-12-06. Source: drafted-by-factory._

### Non-goals
- none

## Factory criteria

$MS_MARK
Two criteria:
- [ ] The command reads in/issue.md.
- [ ] The goal id is the job's.

## Design

$MS_MARK
Short.
"
MS_CMD=$("$(fe_python)" -I -c '
import re, sys
for line in open(sys.argv[1], encoding="utf-8"):
    if "factory mode" not in line.lower() or "## Factory criteria" not in line:
        continue
    for span in re.findall(r"`([^`]*journal-read-section\.sh[^`]*)`", line):
        print(span)
        sys.exit(0)' "$E2E_PLUGIN_DIR/$MS_START_MD")
e2e_expect_equal yes "$([ -n "$MS_CMD" ] && echo yes || echo no)" "start.md names the criteria read command in a factory-mode sentence"
printf '%s\n' "$MS_CMD" > "$E2E_DIR/fence.sh.raw"
MS_KEEP="$E2E_REPO"; E2E_REPO="$MS_WT"
_e2e_run_code "$MS_START_MD (factory-mode criteria read command)" 7 FLOW_ROOT="$E2E_PLUGIN_DIR" ISSUE_NUM=7
E2E_REPO="$MS_KEEP"
e2e_expect_equal "0|- [ ] The command reads in/issue.md.
- [ ] The goal id is the job's." "$E2E_RC|$E2E_OUT" "exit status|stdout: the two criteria"
fi

# ---------------------------------------------------------------- MS-GOAL1..4
if ms_run MS-GOAL1; then
_flow_test_begin "start.md goal block in a worker uses the job's goal id; the base's achieved issue-7 goal is left as it is (MS-GOAL1, D-06)"
ms_new ms-goal1-id
# Source: design-step D-06 (GOAL_ID="$FLOW_FACTORY_GOAL_ID"); fe_job
# (goal_id issue-7-f2).
e2e_describe "job 7 valid (goal id issue-7-f2); the clone holds an achieved issue-7.goal.yaml, committed, and no issue-7-f2 goal"
ms_seed
ms_goal_file issue-7 achieved
MS_SUM=$(_e2e_sha256 "$MS_WT/.flow/goals/issue-7.goal.yaml")
ms_start "$MS_GOALB"
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the first line of stdout"
e2e_expect_line "FLOW_GOAL_STATE=create"
e2e_expect_line "GOAL_ID=issue-7-f2"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -cE '^GOAL_PATH=(.*/)?\.flow/goals/issue-7-f2\.goal\.yaml$')" "GOAL_PATH names issue-7-f2.goal.yaml"
e2e_expect_no_line "FLOW_GOAL_STATE=terminal"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$MS_WT/.flow/goals/issue-7.goal.yaml")" "issue-7.goal.yaml unchanged"
fi

if ms_run MS-GOAL2; then
_flow_test_begin "start.md goal block in a worker: a failed or cancelled goal under the job's id gives create, and its file stays for --create to replace (MS-GOAL2, D-06)"
ms_new ms-goal2-failed
# Source: design-step D-06 (every terminal status prints create; only an
# achieved goal is removed first, because --create replaces a failed or
# cancelled one, bin/flow-goal-record.sh).
e2e_describe "job 7 valid; issue-7-f2.goal.yaml failed, then cancelled, committed in the clone"
ms_seed
for MS_ST in failed cancelled; do
  ms_goal_file issue-7-f2 "$MS_ST"
  ms_start "$MS_GOALB"
  e2e_expect_equal 0 "$E2E_RC" "($MS_ST) exit status"
  e2e_expect_line "FLOW_GOAL_STATE=create"
  e2e_expect_line "GOAL_ID=issue-7-f2"
  e2e_expect_no_line "FLOW_GOAL_STATE=terminal"
  e2e_expect_equal yes "$([ -f "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" ] && echo yes || echo no)" "($MS_ST) the goal file is still there"
done
fi

if ms_run MS-GOAL3; then
_flow_test_begin "start.md goal block in a worker: an achieved goal under the job's id gives create, and its file is removed first (MS-GOAL3, D-06)"
ms_new ms-goal3-achieved
# Source: design-step D-06 (an achieved goal file is removed first, because
# flow-goal-record.sh --create refuses to replace an achieved goal; no
# terminal line, so the :482 question cannot run).
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved, committed in the clone"
ms_seed
ms_goal_file issue-7-f2 achieved
ms_start "$MS_GOALB"
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_line "FLOW_GOAL_STATE=create"
e2e_expect_line "GOAL_ID=issue-7-f2"
e2e_expect_no_line "FLOW_GOAL_STATE=terminal"
e2e_expect_no_line "GOAL_STATUS=achieved"
e2e_expect_equal no "$([ -e "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" ] && echo yes || echo no)" "the achieved goal file is there after the block"
fi

if ms_run MS-GOAL4; then
_flow_test_begin "start.md goal block in a worker creates the goal whatever the clone's goalCreation and enabled say (MS-GOAL4, D-06)"
ms_new ms-goal4-always
# Source: design-step D-06 (in factory mode the creation mode is always, and
# flow.goals.enabled and flow.goals.goalCreation are not read). The (b)
# half, with no worker variable, shows those settings are read there.
e2e_describe "job 7 valid; the clone's .claude/settings.flow.json sets flow.goals.goalCreation off and flow.goals.enabled false; (a) the goal block with the worker variables; (b) the same block from the clone with none"
ms_seed
mkdir -p "$MS_WT/.claude"
printf '%s\n' '{"flow":{"goals":{"goalCreation":"off","enabled":false}}}' > "$MS_WT/.claude/settings.flow.json"
ms_start "$MS_GOALB"
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_line "FLOW_GOAL_MODE=always"
e2e_expect_line "FLOW_GOAL_STATE=create"
e2e_expect_line "GOAL_ID=issue-7-f2"
ms_in "$MS_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MS_START_MD" "$MS_GOALB" 7
e2e_expect_equal "0|FLOW_GOAL_MODE=off
FLOW_GOAL_STATE=skip" "$E2E_RC|$E2E_OUT" "(b) exit status|stdout"
fi

if ms_run MS-GOAL5; then
_flow_test_begin "start.md goal block in a worker: when --remove-achieved refuses, the state is blocked and the error carries the script's reason on one line (MS-GOAL5, D-06)"
ms_new ms-goal5-remove-refused
# Source: start.md's dispatch (blocked: surface FLOW_GOAL_ERROR and halt);
# the --remove-achieved rules (a lockfile that is a symlink is refused, exit
# 2, "lockfile ... is a symlink"). The block's own checks read the goal and
# not its lock, so only the script refuses.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved, committed in the clone; issue-7-f2.goal.yaml.lock a symlink to a file outside the clone"
ms_seed
ms_goal_file issue-7-f2 achieved
: > "$E2E_DIR/outside.lock"
ln -s "$E2E_DIR/outside.lock" "$MS_WT/.flow/goals/issue-7-f2.goal.yaml.lock"
MS_SUM=$(_e2e_sha256 "$MS_WT/.flow/goals/issue-7-f2.goal.yaml")
ms_start "$MS_GOALB"
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_line "FLOW_GOAL_STATE=blocked"
e2e_expect_no_line "FLOW_GOAL_STATE=create"
MS_GERR=$(printf '%s\n' "$E2E_OUT" | grep '^FLOW_GOAL_ERROR=')
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FLOW_GOAL_ERROR=')" "one FLOW_GOAL_ERROR line"
e2e_expect_equal "yes yes" "$(ms_holds "$MS_GERR" "could not remove the achieved goal") $(ms_holds "$MS_GERR" "issue-7-f2.goal.yaml.lock is a symlink")" "FLOW_GOAL_ERROR: the block's words and the script's reason"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$MS_WT/.flow/goals/issue-7-f2.goal.yaml")" "the goal file unchanged"
fi

if ms_run MS-GOAL6; then
_flow_test_begin "start.md goal block in a worker: a reason over several lines with control characters reaches FLOW_GOAL_ERROR as its first line only, with no control character (MS-GOAL6, D-06)"
ms_new ms-goal6-reason-one-line
# Source: start.md's goal block (the first stderr line, \r and \n removed,
# every other control character made a space), worked by hand: stderr
# "first\r\tline \033[31mred" "second line" gives "first line  [31mred".
# A crash prints a traceback over several lines, and FLOW_GOAL_ERROR is one
# KEY=value line.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved, committed in the clone; a plugin copy whose bin/flow-goal-record.sh prints two lines with CR, tab and ESC on stderr and exits 2"
ms_seed
ms_goal_file issue-7-f2 achieved
e2e_plugin_copy bin/flow-goal-record.sh "#!/bin/sh
printf 'first\r\tline \033[31mred\nsecond line\n' >&2
exit 2"
ms_start "$MS_GOALB"
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_line "FLOW_GOAL_STATE=blocked"
MS_GERR=$(printf '%s\n' "$E2E_OUT" | grep '^FLOW_GOAL_ERROR=')
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FLOW_GOAL_ERROR=')" "one FLOW_GOAL_ERROR line"
e2e_expect_equal "first line  [31mred" "${MS_GERR##*of an earlier build: }" "FLOW_GOAL_ERROR ends with the first stderr line, control characters made spaces"
e2e_expect_equal "0" "$(printf '%s\n' "$E2E_OUT" | grep -c 'second line')" "the second stderr line is not printed"
e2e_expect_equal "0" "$(printf '%s' "$E2E_OUT" | LC_ALL=C tr -d '\n' | LC_ALL=C tr -cd '\000-\037\177' | wc -c | tr -d ' ')" "no control character but newlines in the output"
fi

# ---------------------------------------------------------------- MS-GREM1..7
# flow-goal-record.sh --remove-achieved, which the goal block calls for an
# achieved goal under the job's goal id (D-06). Claude Code refuses at load a
# command fence holding rm with a variable operand, so the removal is made by
# this script, which checks itself that the caller is a worker of a valid job
# and that the goal is that job's and achieved. Every refusal below is set up
# so that one check only can refuse it.
# ms_grem [NAME=value ...] <goal id> — the script from the clone, stdin closed.
ms_grem() {
  local envs=()
  while [ $# -gt 1 ]; do envs+=("$1"); shift; done
  ms_in "$MS_WT" e2e_run_bin ${envs[@]+"${envs[@]}"} bin/flow-goal-record.sh --remove-achieved --goal-id "$1" < /dev/null
}
# ms_goal_sum <id> — the sha256 of the clone's goal file, or "absent".
ms_goal_sum() {
  local p="$MS_WT/.flow/goals/$1.goal.yaml"
  if [ -e "$p" ] || [ -L "$p" ]; then _e2e_sha256 "$p"; else printf absent; fi
}

if ms_run MS-GREM1; then
_flow_test_begin "flow-goal-record.sh --remove-achieved: a worker of a valid job removes the achieved goal under its own goal id (MS-GREM1, D-06)"
ms_new ms-grem1-removed
# Source: the --remove-achieved rules (worker of a valid job, FACTORY_MODE=on;
# --goal-id equal to FLOW_FACTORY_GOAL_ID; a regular file whose
# lifecycle.status is achieved; exit 0 when removed); fe_job (goal id
# issue-7-f2).
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved, committed in the clone; the eight worker variables"
ms_seed
ms_goal_file issue-7-f2 achieved
ms_grem "${MS_ENV[@]}" issue-7-f2
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal absent "$(ms_goal_sum issue-7-f2)" "issue-7-f2.goal.yaml after the call"
e2e_expect_err "removed"
fi

if ms_run MS-GREM2; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a process that is not a worker, and keeps the file (MS-GREM2, D-06)"
ms_new ms-grem2-not-worker
# Source: the --remove-achieved rules (flow-worker-mode.sh must print exactly
# FACTORY_MODE=on; a refusal of the state exits 1 with one line naming why).
# FLOW_FACTORY_GOAL_ID is set and matches, so only the mode check can refuse.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved in the clone; only FLOW_FACTORY_GOAL_ID=issue-7-f2 set (no FLOW_FACTORY_JOB, _DIRECTIVE or _IO)"
ms_seed
ms_goal_file issue-7-f2 achieved
MS_SUM=$(ms_goal_sum issue-7-f2)
ms_grem FLOW_FACTORY_GOAL_ID=issue-7-f2 issue-7-f2
e2e_expect_equal 1 "$E2E_RC" "exit status"
e2e_expect_equal "$MS_SUM" "$(ms_goal_sum issue-7-f2)" "issue-7-f2.goal.yaml unchanged"
e2e_expect_err "not a factory worker in a valid job"
e2e_expect_err "FACTORY_MODE=off"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_ERR" | grep -c .)" "stderr lines"
fi

if ms_run MS-GREM3; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a worker whose job context is invalid, and keeps the file (MS-GREM3, D-03, D-06)"
ms_new ms-grem3-invalid
# Source: the --remove-achieved rules (FACTORY_MODE=invalid is refused,
# exit 1); design-step D-03 check 6 (a revoked lease is invalid). The cwd,
# the variables and the goal are those of MS-GREM1, so only the mode check
# can refuse.
e2e_describe "job 7 with its lease revoked; issue-7-f2.goal.yaml achieved in the clone; the eight worker variables"
ms_seed
MS_LEASE="$MS_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
jq --arg at "$(ms_at 0)" '.revoked_at = $at' "$MS_LEASE" > "$MS_LEASE.new" && mv "$MS_LEASE.new" "$MS_LEASE"
ms_in "$MS_WT" e2e_run_bin "${MS_ENV[@]}" bin/flow-worker-mode.sh
e2e_expect_equal "FACTORY_MODE=invalid" "$E2E_OUT" "the worker context is invalid (flow-worker-mode.sh from the clone)"
ms_goal_file issue-7-f2 achieved
MS_SUM=$(ms_goal_sum issue-7-f2)
ms_grem "${MS_ENV[@]}" issue-7-f2
e2e_expect_equal 1 "$E2E_RC" "exit status"
e2e_expect_equal "$MS_SUM" "$(ms_goal_sum issue-7-f2)" "issue-7-f2.goal.yaml unchanged"
e2e_expect_err "not a factory worker in a valid job"
e2e_expect_err "FACTORY_MODE=invalid"
fi

if ms_run MS-GREM4; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a goal id other than the job's, and keeps that goal (MS-GREM4, D-06)"
ms_new ms-grem4-other-id
# Source: the --remove-achieved rules (--goal-id must equal
# FLOW_FACTORY_GOAL_ID, exit 1). The goal named is there and achieved, so
# only the id check can refuse.
e2e_describe "job 7 valid (goal id issue-7-f2); issue-7.goal.yaml achieved in the clone; --goal-id issue-7"
ms_seed
ms_goal_file issue-7 achieved
MS_SUM=$(ms_goal_sum issue-7)
ms_grem "${MS_ENV[@]}" issue-7
e2e_expect_equal 1 "$E2E_RC" "exit status"
e2e_expect_equal "$MS_SUM" "$(ms_goal_sum issue-7)" "issue-7.goal.yaml unchanged"
e2e_expect_err "is not this job's goal id"
fi

if ms_run MS-GREM5; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a goal that is active, failed or cancelled, and keeps it (MS-GREM5, D-06)"
ms_new ms-grem5-status
# Source: the --remove-achieved rules (lifecycle.status must be exactly
# achieved, exit 1). failed and cancelled are the other terminal statuses,
# so a check widened to "terminal" fails here.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml active, then failed, then cancelled, committed in the clone"
ms_seed
for MS_ST in active failed cancelled; do
  ms_goal_file issue-7-f2 "$MS_ST"
  MS_SUM=$(ms_goal_sum issue-7-f2)
  ms_grem "${MS_ENV[@]}" issue-7-f2
  e2e_expect_equal 1 "$E2E_RC" "($MS_ST) exit status"
  e2e_expect_equal "$MS_SUM" "$(ms_goal_sum issue-7-f2)" "($MS_ST) issue-7-f2.goal.yaml unchanged"
  e2e_expect_err "'$MS_ST', not achieved"
done
fi

if ms_run MS-GREM6; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a goal file that is a symlink; the link and its target stay (MS-GREM6, D-06)"
ms_new ms-grem6-symlink
# Source: the --remove-achieved rules (a symlink is not read or removed;
# a file it cannot read exits 2, as --create's pre-flight does).
e2e_describe "job 7 valid; issue-7-f2.goal.yaml a symlink to an achieved goal outside the clone"
ms_seed
ms_goal_file issue-7-f2 achieved
MS_OUTSIDE="$E2E_DIR/outside.goal.yaml"
mv "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$MS_OUTSIDE"
ln -s "$MS_OUTSIDE" "$MS_WT/.flow/goals/issue-7-f2.goal.yaml"
MS_SUM=$(_e2e_sha256 "$MS_OUTSIDE")
ms_grem "${MS_ENV[@]}" issue-7-f2
e2e_expect_equal 2 "$E2E_RC" "exit status"
e2e_expect_equal yes "$([ -L "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" ] && echo yes || echo no)" "the goal path is still the symlink"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$MS_OUTSIDE")" "the link's target unchanged"
e2e_expect_err "is a symlink"
fi

if ms_run MS-GREM7; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a goal that is not there (MS-GREM7, D-06)"
ms_new ms-grem7-missing
# Source: the --remove-achieved rules (no file: exit 1 with the reason).
e2e_describe "job 7 valid; no issue-7-f2.goal.yaml in the clone"
ms_seed
ms_grem "${MS_ENV[@]}" issue-7-f2
e2e_expect_equal 1 "$E2E_RC" "exit status"
e2e_expect_err "does not exist"
fi

# ms_seam — $E2E_DIR/seam/yaml.py, which flow-goal-record.sh's python3
# imports in place of PyYAML when PYTHONPATH names that folder (the script
# keeps a PYTHONPATH folder outside the repository; a module of the same name
# is honoured wherever PYTHONPATH is, where sitecustomize.py was not on a
# macOS runner, flow-goal-record-jsonschema.test.sh). It loads the real
# PyYAML and puts it in its own place, and with MS_SEAM set it changes the
# goal once, at a set point of the script's run, so a race happens on
# purpose: gone removes the goal when, with the goal's lock taken, the
# script opens the goal to read it; file
# moves the goal aside and writes an achieved goal in its place right after
# it was parsed; dir, right after it was parsed, moves the goals directory
# to goals.real and puts in its place a symlink to MS_SEAM_OUTSIDE; parent,
# right after the goal's lock is taken (after the goals directory was
# checked), moves the directory above the goals directory to <name>.real and
# puts in its place a symlink to MS_SEAM_OUTSIDE. MS_SEAM_GOALS is the goals
# directory, MS_SEAM_ID the goal id; the seam writes seam-done beside the
# goals directory when it acts.
ms_seam() {
  mkdir -p "$E2E_DIR/seam"
  cat > "$E2E_DIR/seam/yaml.py" <<'PY'
import os, sys
_here = os.path.dirname(os.path.abspath(__file__))
_path = sys.path[:]
sys.path[:] = [p for p in sys.path if os.path.abspath(p or os.curdir) != _here]
del sys.modules["yaml"]
import yaml as _real
sys.path[:] = _path
sys.modules["yaml"] = _real
_mode = os.environ.get("MS_SEAM")
if _mode:
    _goals = os.environ["MS_SEAM_GOALS"]
    _id = os.environ["MS_SEAM_ID"]
    _target = os.path.join(_goals, _id + ".goal.yaml")
    _done = os.path.join(os.path.dirname(_goals), "seam-done")

    def _once():
        if os.path.lexists(_done):
            return False
        open(_done, "w").close()
        return True

    if _mode == "gone":
        import fcntl
        _flock, _open, _armed = fcntl.flock, os.open, []

        def _flock_seam(fd, op):
            r = _flock(fd, op)
            try:
                if os.path.samestat(os.fstat(fd), os.stat(_target + ".lock")):
                    _armed.append(True)
            except OSError:
                pass
            return r

        def _open_seam(path, *a, **k):
            if _armed and os.path.basename(os.fsdecode(path)) == os.path.basename(_target) and _once():
                os.unlink(_target)
            return _open(path, *a, **k)
        fcntl.flock = _flock_seam
        os.open = _open_seam
        # It passes dir_fd on, as os.open does.
        os.supports_dir_fd.add(_open_seam)
    elif _mode == "parent":
        import fcntl
        _flock = fcntl.flock

        def _flock_parent(fd, op):
            r = _flock(fd, op)
            try:
                mine = os.path.samestat(os.fstat(fd), os.stat(_target + ".lock"))
            except OSError:
                mine = False
            if mine and _once():
                parent = os.path.dirname(_goals)
                os.rename(parent, parent + ".real")
                os.symlink(os.environ["MS_SEAM_OUTSIDE"], parent)
            return r
        fcntl.flock = _flock_parent
    else:
        _load = _real.safe_load

        def _load_seam(stream):
            r = _load(stream)
            if isinstance(r, dict) and (r.get("metadata") or {}).get("id") == _id and _once():
                if _mode == "file":
                    os.rename(_target, _target + ".moved")
                    with open(_target, "w", encoding="utf-8") as f:
                        f.write("lifecycle:\n  status: achieved\n# put in its place\n")
                elif _mode == "dir":
                    os.rename(_goals, _goals + ".real")
                    os.symlink(os.environ["MS_SEAM_OUTSIDE"], _goals)
            return r
        _real.safe_load = _load_seam
PY
  printf 'seam: %s/seam/yaml.py\n' "$E2E_DIR" | _e2e_art
}

if ms_run MS-GREM8; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a goals directory that is a symlink to a folder outside the clone; the goal there stays (MS-GREM8, D-06)"
ms_new ms-grem8-goals-link
# Source: the --remove-achieved rules (nothing is removed through a symlink;
# a goals directory refused exits 2, as the header says for every mode).
e2e_describe "job 7 valid; the clone's .flow/goals is a symlink to $E2E_DIR/outside-goals, which holds an achieved issue-7-f2.goal.yaml"
ms_seed
ms_goal_file issue-7-f2 achieved
mv "$MS_WT/.flow/goals" "$E2E_DIR/outside-goals"
ln -s "$E2E_DIR/outside-goals" "$MS_WT/.flow/goals"
MS_SUM=$(_e2e_sha256 "$E2E_DIR/outside-goals/issue-7-f2.goal.yaml")
ms_grem "${MS_ENV[@]}" issue-7-f2
e2e_expect_equal 2 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$E2E_DIR/outside-goals/issue-7-f2.goal.yaml" 2>/dev/null || echo absent)" "the goal in the outside folder unchanged"
e2e_expect_equal yes "$([ -L "$MS_WT/.flow/goals" ] && echo yes || echo no)" "the goals directory is still the symlink"
fi

if ms_run MS-GREM9; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses, exit 2, a goal file put in the goal's place while it was read, and leaves both (MS-GREM9, D-06)"
ms_new ms-grem9-swapped-file
# Source: the --remove-achieved rules (the file removed is the one read; a
# goal that changed while it was read exits 2). The seam moves the goal
# aside and writes another achieved goal at its name right after the script
# parsed the first.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved; the seam swaps the file right after it is parsed"
ms_seed
ms_goal_file issue-7-f2 achieved
ms_seam
ms_grem "${MS_ENV[@]}" PYTHONPATH="$E2E_DIR/seam" MS_SEAM=file MS_SEAM_GOALS="$MS_WT/.flow/goals" MS_SEAM_ID=issue-7-f2 issue-7-f2
e2e_expect_equal yes "$([ -e "$MS_WT/.flow/seam-done" ] && echo yes || echo no)" "the seam ran"
e2e_expect_equal 2 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_err "changed while it was read"
e2e_expect_equal "lifecycle:
  status: achieved
# put in its place" "$(cat "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" 2>/dev/null || echo absent)" "the file put in the goal's place is still there"
e2e_expect_equal yes "$([ -f "$MS_WT/.flow/goals/issue-7-f2.goal.yaml.moved" ] && echo yes || echo no)" "the goal that was read is still there, moved aside"
fi

if ms_run MS-GREM10; then
_flow_test_begin "flow-goal-record.sh --remove-achieved: a goals directory swapped for a symlink after its checks; the file outside the clone stays (MS-GREM10, D-06)"
ms_new ms-grem10-swapped-dir
# Source: the --remove-achieved rules (the goals directory is opened once,
# without following a symlink, checked to be the directory the checks saw,
# and the goal is read and removed through it). The seam, right after the
# goal is parsed, moves .flow/goals to .flow/goals.real and puts in its
# place a symlink to an outside folder holding a hard link to the same
# goal file, so a check by name sees the same file there, and a removal by
# name would remove the outside link.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved, and a hard link to it in $E2E_DIR/outside-goals; the seam swaps .flow/goals for a symlink to that folder right after the goal is parsed"
ms_seed
ms_goal_file issue-7-f2 achieved
mkdir "$E2E_DIR/outside-goals"
ln "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$E2E_DIR/outside-goals/issue-7-f2.goal.yaml"
MS_SUM=$(_e2e_sha256 "$E2E_DIR/outside-goals/issue-7-f2.goal.yaml")
ms_seam
ms_grem "${MS_ENV[@]}" PYTHONPATH="$E2E_DIR/seam" MS_SEAM=dir MS_SEAM_GOALS="$MS_WT/.flow/goals" MS_SEAM_ID=issue-7-f2 MS_SEAM_OUTSIDE="$E2E_DIR/outside-goals" issue-7-f2
e2e_expect_equal yes "$([ -L "$MS_WT/.flow/goals" ] && echo yes || echo no)" "the seam ran: .flow/goals is now the symlink"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$E2E_DIR/outside-goals/issue-7-f2.goal.yaml" 2>/dev/null || echo absent)" "the file outside the clone is still there, unchanged"
e2e_expect_equal absent "$([ -e "$MS_WT/.flow/goals.real/issue-7-f2.goal.yaml" ] && echo present || echo absent)" "the goal in the directory that was checked (now .flow/goals.real)"
fi

if ms_run MS-GREM14; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses, exit 2, a goals directory that is not the one checked: .flow swapped for a symlink after the checks; the goal outside stays (MS-GREM14, D-06)"
ms_new ms-grem14-swapped-parent
# Source: the --remove-achieved rules (the goals directory opened after the
# checks must be the one whose identity was taken before them, else exit 2).
# The seam, right after the goal's lock is taken, moves .flow to .flow.real
# and puts in its place a symlink to an outside folder whose goals/ holds an
# achieved issue-7-f2.goal.yaml: opening .flow/goals then reaches the
# outside folder, since only the last name is opened without following a
# symlink.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved in the clone, and a copy in $E2E_DIR/outside-flow/goals; the seam swaps .flow for a symlink to $E2E_DIR/outside-flow right after the lock is taken"
ms_seed
ms_goal_file issue-7-f2 achieved
mkdir -p "$E2E_DIR/outside-flow/goals"
cp "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$E2E_DIR/outside-flow/goals/issue-7-f2.goal.yaml"
MS_SUM=$(_e2e_sha256 "$E2E_DIR/outside-flow/goals/issue-7-f2.goal.yaml")
ms_seam
ms_grem "${MS_ENV[@]}" PYTHONPATH="$E2E_DIR/seam" MS_SEAM=parent MS_SEAM_GOALS="$MS_WT/.flow/goals" MS_SEAM_ID=issue-7-f2 MS_SEAM_OUTSIDE="$E2E_DIR/outside-flow" issue-7-f2
e2e_expect_equal yes "$([ -L "$MS_WT/.flow" ] && echo yes || echo no)" "the seam ran: .flow is now the symlink"
e2e_expect_equal 2 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_err "changed while it was checked"
e2e_expect_equal "$MS_SUM" "$(_e2e_sha256 "$E2E_DIR/outside-flow/goals/issue-7-f2.goal.yaml" 2>/dev/null || echo absent)" "the goal outside the clone is still there, unchanged"
e2e_expect_equal yes "$([ -f "$MS_WT/.flow.real/goals/issue-7-f2.goal.yaml" ] && echo yes || echo no)" "the clone's goal (now under .flow.real) is still there"
fi

if ms_run MS-GREM11; then
_flow_test_begin "flow-goal-record.sh --remove-achieved: a goal that goes between the first check and the read is reported as not there, exit 1 (MS-GREM11, D-06)"
ms_new ms-grem11-gone
# Source: the header's exit 1 for --remove-achieved with no goal file; the
# seam removes the goal after the script took its lock and checked it was
# there, when the script opens it to read it.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved; the seam removes it when, with the lock taken, the script opens it to read it"
ms_seed
ms_goal_file issue-7-f2 achieved
ms_seam
ms_grem "${MS_ENV[@]}" PYTHONPATH="$E2E_DIR/seam" MS_SEAM=gone MS_SEAM_GOALS="$MS_WT/.flow/goals" MS_SEAM_ID=issue-7-f2 issue-7-f2
e2e_expect_equal yes "$([ -e "$MS_WT/.flow/seam-done" ] && echo yes || echo no)" "the seam ran"
e2e_expect_equal 1 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_err "does not exist"
fi

if ms_run MS-GREM12; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses a --goal-id holding '..' or '/', exit 1, and removes nothing (MS-GREM12, D-06)"
ms_new ms-grem12-id-path
# Source: the header (a --goal-id holding '..' or '/' exits 1). The goals
# such an id would reach are there and achieved, and FLOW_FACTORY_GOAL_ID
# is the same id, so a missing path check would reach them.
e2e_describe "job 7 valid; achieved goals at .flow/issue-7-f2.goal.yaml and .flow/goals/sub/issue-7-f2.goal.yaml; --goal-id ../issue-7-f2, then sub/issue-7-f2, each also as FLOW_FACTORY_GOAL_ID"
ms_seed
ms_goal_file issue-7-f2 achieved
mkdir -p "$MS_WT/.flow/goals/sub"
cp "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$MS_WT/.flow/issue-7-f2.goal.yaml"
cp "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$MS_WT/.flow/goals/sub/issue-7-f2.goal.yaml"
for MS_ID in ../issue-7-f2 sub/issue-7-f2; do
  ms_in "$MS_WT" e2e_run_bin "${MS_ENV[@]}" FLOW_FACTORY_GOAL_ID="$MS_ID" bin/flow-goal-record.sh --remove-achieved --goal-id "$MS_ID" < /dev/null
  e2e_expect_equal 1 "$E2E_RC" "($MS_ID) exit status"
  e2e_expect_err "--goal-id contains '..' or '/'"
done
e2e_expect_equal "yes yes yes" "$([ -f "$MS_WT/.flow/issue-7-f2.goal.yaml" ] && echo yes || echo no) $([ -f "$MS_WT/.flow/goals/sub/issue-7-f2.goal.yaml" ] && echo yes || echo no) $([ -f "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" ] && echo yes || echo no)" "the three goal files are still there"
fi

if ms_run MS-GREM13; then
_flow_test_begin "flow-goal-record.sh --remove-achieved refuses, exit 1, every option it does not use, and keeps the goal (MS-GREM13, D-06)"
ms_new ms-grem13-unused-options
# Source: the header's Usage (--remove-achieved --goal-id <id>, and
# --runtime-dir, which any mode takes). Each call is otherwise the one
# MS-GREM1 makes, which removes the goal.
e2e_describe "job 7 valid; issue-7-f2.goal.yaml achieved; --remove-achieved --goal-id issue-7-f2 with each of --lifecycle-file f.yaml, --merge, --patch, --increment-turns, --from-status achieved, --goal-file g.yaml and --goal-file ''"
ms_seed
ms_goal_file issue-7-f2 achieved
printf 'lifecycle:\n  status: achieved\n' > "$MS_WT/f.yaml"
cp "$MS_WT/.flow/goals/issue-7-f2.goal.yaml" "$MS_WT/g.yaml"
MS_SUM=$(ms_goal_sum issue-7-f2)
for MS_OPT in "--lifecycle-file|f.yaml" --merge --patch --increment-turns "--from-status|achieved" "--goal-file|g.yaml" "--goal-file|"; do
  case "$MS_OPT" in
    *"|"*) MS_ARGS=("${MS_OPT%%|*}" "${MS_OPT#*|}") ;;
    *) MS_ARGS=("$MS_OPT") ;;
  esac
  ms_in "$MS_WT" e2e_run_bin "${MS_ENV[@]}" bin/flow-goal-record.sh --remove-achieved --goal-id issue-7-f2 "${MS_ARGS[@]}" < /dev/null
  e2e_expect_equal 1 "$E2E_RC" "($MS_OPT) exit status"
  e2e_expect_err "${MS_ARGS[0]} is not an option of --remove-achieved"
  e2e_expect_equal "$MS_SUM" "$(ms_goal_sum issue-7-f2)" "($MS_OPT) issue-7-f2.goal.yaml unchanged"
done
fi

# ---------------------------------------------------------------- MS-LINK1
if ms_run MS-LINK1; then
_flow_test_begin "start.md FlowRun block in a worker links the run to the job's goal (MS-LINK1, D-06)"
ms_new ms-link1-goal-link
# Source: design-step D-06 (the FlowRun block prints
# GOAL_LINK=$FLOW_FACTORY_GOAL_ID); design "start.md" item 6.
e2e_describe "job 7 valid; FLOW_RUN_BLOCK with the argument 7, (a) with the worker variables, (b) without"
ms_seed
# RUN_ID holds the time to the second, so each shell runs on its own: two
# shells a second apart print different ids.
MS_SHELLS="$E2E_FENCE_SHELLS"
for MS_SH in $MS_SHELLS; do
  E2E_FENCE_SHELLS="$MS_SH"
  ms_in "$MS_WT" e2e_run_block "${MS_ENV[@]}" "$MS_START_MD" FLOW_RUN_BLOCK 7
  e2e_expect_equal 0 "$E2E_RC" "(a, $MS_SH) exit status"
  e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "(a, $MS_SH) the first line of stdout"
  e2e_expect_line "FLOW_RUN_STATE=create"
  e2e_expect_line "GOAL_LINK=issue-7-f2"
  e2e_expect_no_line "GOAL_LINK=issue-7"
  ms_in "$MS_WT" e2e_run_block "$MS_START_MD" FLOW_RUN_BLOCK 7
  e2e_expect_line "GOAL_LINK=issue-7"
  e2e_expect_no_line "FACTORY_MODE=on"
done
E2E_FENCE_SHELLS="$MS_SHELLS"
fi

# ---------------------------------------------------------------- scans
if ms_run MS-NOEVAL1; then
_flow_test_begin "start.md step 9a: in factory mode GOAL_EVALUATE_BLOCK does not run, the goal stays active and the engine evaluates it (MS-NOEVAL1, D-28)"
e2e_new ms-noeval1-scan
# Source: design-step D-28 (step 9a does not run: the worker leaves the goal
# active; the engine runs the verdict judge and moves the goal); plan W4-1
# step 6.
e2e_describe "the text of step 9a before GOAL_EVALUATE_BLOCK_BEGIN"
MS_T=$(ms_text '9a. **Goal evaluation**' '# GOAL_EVALUATE_BLOCK_BEGIN')
printf '%s\n' "$MS_T" | _e2e_art
e2e_expect_equal yes "$(ms_has "$MS_T" 'In factory mode' '`GOAL_EVALUATE_BLOCK`' 'not run' '`active`' 'engine')" "one sentence: in factory mode the block does not run, the goal stays active, the engine evaluates it"
fi

if ms_run MS-DESIGN2; then
_flow_test_begin "start.md risk check and design step: in factory mode neither runs, and the marked ## Design is the design (MS-DESIGN2, D-08)"
e2e_new ms-design2-scan
# Source: design-step D-08 (at build start.md does not run RISK_CHECK_BLOCK
# and does not run the design step: the marked ## Design is the design; the
# build post-check fails a build whose ## Design lacks this job's marker).
e2e_describe "the text from **Risk check** up to **Specification capture**"
MS_T=$(ms_text '**Risk check**' '**Specification capture**')
printf '%s\n' "$MS_T" | _e2e_art
e2e_expect_equal yes "$(ms_has "$MS_T" 'In factory mode' '`RISK_CHECK_BLOCK`' 'design step' 'neither' '`## Design`' 'marker')" "one sentence: in factory mode neither the risk check block nor the design step runs; the marked ## Design is the design"
fi

if ms_run MS-VERDICT1; then
_flow_test_begin "start.md step 6: in factory mode the worker writes the bundle and holdout to out/ and runs neither VERDICT_JUDGE_BLOCK nor VERDICT_EMIT_BLOCK (MS-VERDICT1, D-28)"
e2e_new ms-verdict1-scan
# Source: design-step D-28, worker side (no VERDICT_JUDGE_BLOCK and no
# VERDICT_EMIT_BLOCK; in/verdict-feedback.md read first when it exists;
# out/verdict-bundle.md and out/verdict-holdout.md; the engine runs the
# judge after the stage).
e2e_describe "the text of step 6 before VERDICT_JUDGE_BLOCK_BEGIN, and the manifest-emit paragraph before VERDICT_EMIT_BLOCK_BEGIN"
MS_T=$(ms_text '6. **Independent verdict**' '# VERDICT_JUDGE_BLOCK_BEGIN')
printf 'step 6:\n%s\n' "$MS_T" | _e2e_art
e2e_expect_equal yes "$(ms_has "$MS_T" 'In factory mode' '`VERDICT_JUDGE_BLOCK`' 'not run' 'in/verdict-feedback.md' 'out/verdict-bundle.md' 'out/verdict-holdout.md' 'engine' 'verdict judge')" "step 6: one factory-mode sentence naming the two out/ files, in/verdict-feedback.md, the block not run and the engine's judge"
MS_T=$(ms_text '**Manifest emit** — record the verdict' '# VERDICT_EMIT_BLOCK_BEGIN')
printf 'manifest emit:\n%s\n' "$MS_T" | _e2e_art
e2e_expect_equal yes "$(ms_has "$MS_T" 'In factory mode' '`VERDICT_EMIT_BLOCK`' 'not run')" "manifest emit: the factory-mode sentence that VERDICT_EMIT_BLOCK is not run"
fi

if ms_run MS-NOASK1; then
_flow_test_begin "start.md from Phase 1 up to the FlowRun section: every [ask: decision] and [ask: permission] line says what factory mode does (MS-NOASK1)"
e2e_new ms-noask1-scan
# Source: design factory_mode_in_commands "start.md" items 3 and 5 (the
# zero-criteria question and the terminal-goal question cannot run in a
# build). The accepted parks of "Other ask sites: accepted parks on abnormal
# runs" (start.md 692, 756, 999, 1008, 1044, 1115, 1122, 1169 at 8b8d34e8)
# all lie after the FlowRun section, so none is in this range and each line
# here must carry its own factory-mode sentence.
e2e_describe "the lines of start.md from '## Phase 1: EXPLORE' up to '### FlowRun' carrying [ask: decision] or [ask: permission]"
MS_T=$(ms_text '## Phase 1: EXPLORE' '### FlowRun')
MS_N=0
while IFS= read -r MS_L; do
  case "$MS_L" in *'[ask: decision]'*|*'[ask: permission]'*) ;; *) continue ;; esac
  MS_N=$((MS_N + 1))
  MS_OK=no
  printf '%s' "$MS_L" | grep -i 'factory mode' >/dev/null && MS_OK=yes
  e2e_expect_equal yes "$MS_OK" "factory-mode sentence: ${MS_L:0:90}"
done <<< "$MS_T"
# The four in range at this commit: zero criteria, specification capture,
# the Spec Validation Gate's BLOCK, the terminal goal.
e2e_expect_equal 4 "$MS_N" "[ask: decision] and [ask: permission] lines in range"
fi

# ---------------------------------------------------------------- MS-GUARD1..5
# ms_guard_seed — a main checkout with no job (e2e_repo), the gh shim and the
# issue fixtures; with a plugin copy whose bin/flow-factory.sh is a stand-in:
# it logs each call to $E2E_DIR/ff-calls.log, answers `context --mode` with
# FACTORY_MODE=off (the wrapper's answer with no worker variable) and
# `status` with $E2E_DIR/status.json.
ms_guard_seed() {
  e2e_repo main
  ms_issue_fixtures
  ms_gh_log
  : > "$E2E_DIR/ff-calls.log"
  if [ "${1:-}" = standin ]; then
    e2e_plugin_copy bin/flow-factory.sh "#!/bin/sh
printf '%s\n' \"\$*\" >> '$E2E_DIR/ff-calls.log'
case \"\$1\" in
  context) printf '%s\n' FACTORY_MODE=off ;;
  status) cat '$E2E_DIR/status.json' ;;
  *) exit 9 ;;
esac"
  fi
}
# ms_guard_run — the preflight from the main checkout with the argument 7, no
# worker variable; prints exit status, stdout and stderr.
ms_guard_run() {
  e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MS_START_MD" "$MS_PRE" 7
  MS_RUN="rc=$E2E_RC
--- stdout
$E2E_OUT
--- stderr
$E2E_ERR"
}
ms_status_calls() { grep -c '^status' "$E2E_DIR/ff-calls.log"; }
MS_NSH=$(printf '%s' "$E2E_FENCE_SHELLS" | wc -w | tr -d ' ')

if ms_run MS-GUARD1; then
_flow_test_begin "start.md preflight, off mode, factory enabled, a live job for the issue: it prints the job line and stops (MS-GUARD1, D-21)"
ms_new ms-guard1-live
# Source: design-step D-21 (with flow.factory.enabled resolving to true and
# the mode off, flow-live-job.sh N; a live job prints `factory job <key> is
# in <state>; cancel it or act through the factory` and the fence stops);
# bin/flow-live-job.sh (the line's text).
e2e_describe "user settings flow.factory.enabled true; the stand-in's status lists job issue-7-j1 in build"
ms_guard_seed standin
printf '%s\n' '{"jobs":[{"key":"issue-7-j1","state":"build"}],"unreadable":[]}' > "$E2E_DIR/status.json"
e2e_user_settings '{"flow":{"factory":{"enabled":true}}}'
ms_guard_run
e2e_expect_equal "rc=0
--- stdout
factory job issue-7-j1 is in build; cancel it or act through the factory
--- stderr
" "$MS_RUN" "exit status, stdout and stderr"
e2e_expect_equal "status --json --issue 7 --jobs-only" "$(grep '^status' "$E2E_DIR/ff-calls.log" | LC_ALL=C sort -u)" "the status call"
e2e_expect_equal "$MS_NSH" "$(ms_status_calls)" "status calls, one per shell"
e2e_expect_equal "" "$(ms_gh_calls)" "gh calls"
fi

if ms_run MS-GUARD2; then
_flow_test_begin "start.md preflight, off mode, factory enabled, status refused: it prints factory: unavailable and goes on (MS-GUARD2, D-21)"
ms_new ms-guard2-unavailable
# Source: design-step D-21 (`factory: unavailable (<reason>)` when status is
# refused; the command goes on); the real wrapper with no probe record
# refuses status with no_probe_record.
e2e_describe "user settings flow.factory.enabled true; the real plugin; no probe record, so status is refused"
ms_guard_seed
e2e_user_settings '{"flow":{"factory":{"enabled":true}}}'
ms_guard_run
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal yes "$(printf '%s\n' "$E2E_OUT" | head -n 1 | grep -E '^factory: unavailable \(no_probe_record.*\)$' >/dev/null && echo yes || echo no)" "the first line is factory: unavailable (no_probe_record ...) ($(printf '%s\n' "$E2E_OUT" | head -n 1))"
e2e_expect_line "### Pre-Flight"
e2e_expect_line "ISSUE_NUM=7"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^PREFLIGHT_STATE=')" "the preflight goes on to its state line"
fi

if ms_run MS-GUARD3; then
_flow_test_begin "start.md preflight, off mode, flow.factory.enabled unset: no status call (MS-GUARD3, D-21)"
ms_new ms-guard3-unset
# Source: design-step D-21 (with the setting false, unset or unreadable,
# nothing runs and nothing is printed). FM-OFF1 compares the whole output
# with the base commit's.
e2e_describe "no user settings; the stand-in would list a live job for issue 7"
ms_guard_seed standin
printf '%s\n' '{"jobs":[{"key":"issue-7-j1","state":"build"}],"unreadable":[]}' > "$E2E_DIR/status.json"
ms_guard_run
e2e_expect_equal 0 "$(ms_status_calls)" "status calls"
e2e_expect_no_line "factory job issue-7-j1 is in build; cancel it or act through the factory"
e2e_expect_line "### Pre-Flight"
fi

if ms_run MS-GUARD4; then
_flow_test_begin "start.md preflight, off mode, factory enabled, no job for the issue: the output is the enabled-unset run's (MS-GUARD4, D-21)"
ms_new ms-guard4-no-job
# Source: design-step D-21 (with the setting true and no live job, nothing
# is printed either).
e2e_describe "the stand-in's status lists no job; (a) no user settings; (b) flow.factory.enabled true"
ms_guard_seed standin
printf '%s\n' '{"jobs":[],"unreadable":[]}' > "$E2E_DIR/status.json"
ms_guard_run
MS_UNSET="$MS_RUN"
e2e_user_settings '{"flow":{"factory":{"enabled":true}}}'
ms_guard_run
e2e_expect_equal "$MS_NSH" "$(ms_status_calls)" "(b) status calls, one per shell"
e2e_expect_equal "$MS_UNSET" "$MS_RUN" "(b) exit status, stdout and stderr equal (a)'s"
fi

if ms_run MS-GUARD5; then
_flow_test_begin "start.md preflight, off mode, flow.factory.enabled false: no status call and the enabled-unset run's output (MS-GUARD5, D-21)"
ms_new ms-guard5-false
# Source: design-step D-21 (the guard runs only when the value resolves to
# exactly true).
e2e_describe "the stand-in would list a live job; (a) no user settings; (b) flow.factory.enabled false"
ms_guard_seed standin
printf '%s\n' '{"jobs":[{"key":"issue-7-j1","state":"build"}],"unreadable":[]}' > "$E2E_DIR/status.json"
ms_guard_run
MS_UNSET="$MS_RUN"
e2e_user_settings '{"flow":{"factory":{"enabled":false}}}'
ms_guard_run
e2e_expect_equal 0 "$(ms_status_calls)" "status calls"
e2e_expect_equal "$MS_UNSET" "$MS_RUN" "(b) exit status, stdout and stderr equal (a)'s"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_ms_unknown=""
for _ms_id in ${MS_ONLY:-}; do
  case "$_ms_ran" in *" $_ms_id "*) ;; *) _ms_unknown="$_ms_unknown $_ms_id" ;; esac
done
if [ -n "$_ms_unknown" ]; then
  _flow_test_begin "MS_ONLY names only scenarios of this file"
  e2e_new ms-only-unknown-id
  e2e_describe "MS_ONLY='${MS_ONLY}' names ids that are not scenarios of this file:$_ms_unknown"
  for _ms_id in $_ms_unknown; do
    _e2e_result fail "MS_ONLY names $_ms_id, which is not a scenario of this file"
  done
fi
