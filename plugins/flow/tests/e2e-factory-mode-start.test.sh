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
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep -qF '<!-- flow-factory job=<job key> -->' && echo yes || echo no)" "Step 1 names the job marker"
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep -i 'factory mode' | grep -q 'updatedAt' && printf '%s' "$MS_STEP1" | grep -qi 'not applied' && echo yes || echo no)" "Step 1 says the updatedAt staleness rule is not applied in factory mode"
e2e_expect_equal yes "$(printf '%s' "$MS_STEP1" | grep -q 'SPEC_CAPTURE_BLOCK: spec_marker_missing' && echo yes || echo no)" "Step 1 names the build stop line"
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
    e2e_expect_equal yes "$(printf '%s' "$MS_QID" | grep -qE "^$MS_QID_RE\$" && echo yes || echo no)" "($MS_SH, $MS_EL) the block names its stored question"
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
e2e_expect_equal yes "$(grep -F 'BTM_FACTORY_PRECONDITIONS' "$E2E_PLUGIN_DIR/$MS_BTM_MD" | grep -qF "$MS_BTM_REF" && echo yes || echo no)" "the skill's Pre-Conditions send a worker to the mode check in $MS_BTM_REF"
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
    e2e_expect_equal yes "$(printf '%s' "$MS_SIDE_OUT" | grep -qxF 'refs/heads/feature/issue-{N}-{desc}' && echo yes || echo no)" "($MS_SET, $MS_SH) the ordinary path ran (it made its branch)"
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
