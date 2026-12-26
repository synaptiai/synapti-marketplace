# shellcheck shell=bash
# Factory mode in /flow:pr and /flow:commit (phase 1d, #357; design-step
# D-05, D-10, D-24, D-27; design factory_mode_in_commands "pr.md" and
# "commit.md"; plan W4-2).
#
# Every scenario runs the shipped text (e2e_run_fence by a line inside the
# fence, e2e_run_block by marker), never a copy. The worker context is the
# one e2e-factory-mode.test.sh calls valid (FM-CTX2's seeding): job 7 in
# build with its clone, current directive issue-7-j1-build-1, a live lease,
# cwd the clone and the eight FLOW_FACTORY_* variables as the launcher sets
# them. in/issue.md is written by hand in the shape effect_issue_md renders
# (bin/_flow_factory_text.py render_issue_md: each item quoted inside an
# <<<UNTRUSTED_ISSUE_...>>> fence and followed by an empty line, then the
# "Other comments" list). gh is the factory stub fe_new installs, which logs
# every call to $E2E_BIN/fe-gh-calls.log.
#
# Ways it can be wrong, written down before the checks:
#   MP-F1  a worker's Phase 1 (pr.md) or Phase 1 (commit.md) still reads the
#          issue with `gh issue view`, which the P1 stand-in does not answer
#          (D-24: the issue comes from in/issue.md)
#   MP-F2  the title printed in factory mode is not the engine's quoted line,
#          or a missing in/issue.md is replaced by a gh call or by an empty
#          title instead of FACTORY_INPUT_MISSING and the stop line
#   MP-F3  an invalid worker context prints anything before or after the
#          stop line, or makes a gh call (D-05)
#   MP-F4  out/pr.md does not have D-10's shape: the marker line not first,
#          another job's key, no blank third line, a carriage return, so
#          the engine's reader (fspec.read_pr_md) refuses it; a body with an
#          attribution line is written (with the line, or with the line
#          silently taken out) instead of refused; a human Co-authored-by
#          trailer, a sentence that names Claude Code or a Co-Authored-By:
#          sentence that holds an address is refused; or the writer and
#          the engine's attribution rule disagree on a line
#   MP-F5  writing out/pr.md pushes, creates a pull request or commits the
#          journal churn (steps 9 and 10 run in factory mode)
#   MP-F6  a bad title (a line break, over 256 characters) or a body that
#          does not close the issue is written anyway, or an earlier
#          out/pr.md is left for the engine to read after a refusal
#   MP-F7  the decisions block lists questions of another issue, a question a
#          person answered, a `blocking: no` question or an open one, so the
#          PR body's "Decisions taken on a recommendation" is wrong (AC5)
#   MP-F8  the prose of steps 9, 10 or 12 lets a worker push, create the pull
#          request or view it (rows 8, 10 and 17 of the plan's section 3)
#   MP-F9  the writer checks raw lengths only, so a title or body that the
#          launcher refuses after cleaning is written; a length helper that
#          does not run, or prints something else, is read as "within the
#          limit"; the launcher's attribution check is not the writer's rule
#          (MP-OUT3, MP-OUT5, MP-OUT6, MP-OUT7; design-step E-15, E-25)
#   MP-F10 the writer checks the body for attribution lines and not the
#          title, so a title the launcher refuses (pr_md_invalid
#          attribution) is written and the stage fails with no refusal the
#          worker could act on; or a title that only names Claude Code in a
#          sentence is refused (MP-OUT8; review finding PR-4)
#
# MP_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# MP_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_mp_ran=" "
mp_run() {
  [ -z "${MP_ONLY:-}" ] || case " $MP_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _mp_ran="$_mp_ran$1 "
}

MP_PR_MD=commands/pr.md
MP_COMMIT_MD=commands/commit.md
MP_STOP="factory context invalid; stopping"
MP_QID_RE='q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6}'
# The title lines of in/issue.md (render_issue_md: _fence("TITLE", ["> " +
# title])) and the whole file.
MP_TITLE_LINES='<<<UNTRUSTED_ISSUE_TITLE>>>
> Add the x switch
<<<END_UNTRUSTED_ISSUE_TITLE>>>'
MP_ISSUE_MD="$MP_TITLE_LINES

<<<UNTRUSTED_ISSUE_BODY>>>
> The x switch turns y off.
>
> - [ ] x off turns y off
<<<END_UNTRUSTED_ISSUE_BODY>>>

Other comments: none
"

# ---------------------------------------------------------------- helpers
# The valid worker context of e2e-factory-mode.test.sh (fm_at, fm_lease,
# fm_job, fm_seed there), written again here: a test file cannot source
# another.
mp_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
mp_phys() { (cd "$1" && pwd -P); }
mp_io() { printf '%s/area/jobs/issue-%s/io' "$(mp_phys "$E2E_DIR")" "$1"; }
# mp_seed — the main checkout with a probe record, and job 7 in build with
# its clone (fe_job_clone, on feature/issue-7-x-2), current directive
# issue-7-j1-build-1, a live lease written by hand in the shape
# live_lease_jobs reads, and in/issue.md. Sets MP_WT (the clone), MP_IO
# and MP_ENV (the eight worker variables).
mp_seed() {
  local at
  e2e_repo main
  fe_record
  MP_F=$(fe_factory_dir)
  fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
  fe_job_clone 7
  fe_directive issue-7-j1-build-1
  at=$(mp_at 0)
  jq -n --arg at "$at" \
    '{directive: "issue-7-j1-build-1", kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: null}' \
    > "$MP_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
  printf 'lease: job 7, heartbeat now\n' | _e2e_art
  MP_WT="$E2E_DIR/area/worktrees/issue-7"
  # The clone's one commit is made at the time of the run: its id is masked
  # so two runs of the same code write the same artifact.
  MP_HEAD=$(mp_git "$MP_WT" rev-parse HEAD)
  fe_mask_text "$MP_HEAD" "<clone head>"
  fe_mask_text "$(mp_git "$MP_WT" rev-parse --short HEAD)" "<clone head short>"
  MP_IO=$(mp_io 7)
  printf '%s' "$MP_ISSUE_MD" > "$MP_IO/in/issue.md"
  printf 'in/issue.md:\n%s\n' "$MP_ISSUE_MD" | _e2e_art
  MP_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_IO="$MP_IO"
    FLOW_FACTORY_MAIN="$E2E_REPO" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2)
}
# mp_in <cwd> <e2e_run_* call...> — the call with <cwd> as the working
# directory (the scratch repository _e2e_exec runs in).
mp_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  "$@"
  E2E_REPO="$keep"
}
mp_git() { local d="$1"; shift; _fe_in_scratch git -C "$d" "$@"; }
# mp_gh_reset / mp_gh_log — the factory gh stub's call log, emptied before a
# run and read after it (written to the artifact).
mp_gh_reset() { : > "$E2E_BIN/fe-gh-calls.log"; }
mp_gh_log() {
  printf 'gh calls (%s):\n%s\n' "$1" "$(cat "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)" | _e2e_art
  cat "$E2E_BIN/fe-gh-calls.log" 2>/dev/null
}
mp_has() { printf '%s\n' "$1" | grep -F -- "$2" >/dev/null && echo yes || echo no; }
# mp_state <dir> — what a block could change in a repository: its HEAD, its
# porcelain status.
mp_state() {
  printf 'head:%s\n' "$(mp_git "$1" rev-parse HEAD)"
  printf 'status:%s\n' "$(mp_git "$1" status --porcelain --untracked-files=all | tr '\n' ' ')"
}
# mp_read_pr <path> — out/pr.md through the engine's own reader
# (fspec.read_pr_md, D-10), printed as OK, the title, then the body, or the
# reader's refusal.
mp_read_pr() {
  "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin" "$1" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import _flow_factory_spec as fspec
try:
    title, body = fspec.read_pr_md(sys.argv[2], "issue-7-j1")
except Exception as e:
    print("REFUSED %s" % getattr(e, "args", [e])[0])
    sys.exit(0)
sys.stdout.write("OK\n%s\n%s" % (title, body))
PY
}
# mp_out_block [NAME=value ...] — PR_FACTORY_OUT from the clone with the
# eight worker variables and the given ones.
# mp_beat — set the lease's heartbeat_at to now (the launcher would keep it
# fresh): a scenario with many block runs outlives the lease window on a
# loaded machine, and the context check then stops the block.
mp_beat() {
  local f="$MP_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
  [ -f "$f" ] || return 0
  jq --arg at "$(mp_at 0)" '.heartbeat_at = $at' "$f" > "$f.t" && mv -f "$f.t" "$f"
}
mp_out_block() { mp_beat; mp_in "$MP_WT" e2e_run_block "${MP_ENV[@]}" "$@" "$MP_PR_MD" PR_FACTORY_OUT; }
# It is defined here, not in MP-OUT1, so MP-OUT5, MP-OUT6 and MP-OUT7 run
# alone (MP_ONLY) still have it.
# mp_refused <label> <title> <body file> <reason> — the block refuses with
# that reason, exit 1, and an earlier out/pr.md is gone.
mp_refused() {
  printf 'earlier\n' > "$MP_IO/out/pr.md"
  mp_out_block PR_TITLE="$2" PR_BODY_FILE="$3"
  e2e_expect_equal 1 "$E2E_RC" "($1) exit status"
  e2e_expect_equal "FACTORY_MODE=on
PR_FACTORY_OUT_REFUSED=$4" "$E2E_OUT" "($1) stdout"
  e2e_expect_equal no "$([ -e "$MP_IO/out/pr.md" ] && echo yes || echo no)" "($1) out/pr.md exists after the refusal"
}

# ---------------------------------------------------------------- MP-P1
if mp_run MP-P1; then
_flow_test_begin "pr.md Phase 1 in a worker prints the quoted title from in/issue.md and makes no gh issue view call; an invalid context or a missing in/issue.md stops it before any other line (MP-P1, D-05, D-24)"
fe_new mp-p1-pr-phase1
# Source: design factory_mode_in_commands "pr.md" (the ! block prints the
# quoted title from issue.md instead of the gh issue view line); design-step
# D-24 (pr.md reads the issue from in/issue.md, no gh issue view of text);
# D-05 (FACTORY_MODE=on printed first; anything else with a worker variable
# set prints the value and the stop line and nothing else; a fence that
# cannot get a value prints FACTORY_INPUT_MISSING=<file> and the stop line);
# render_issue_md for the title lines.
e2e_describe "job 7's clone in a valid worker context; Phase 1 of $MP_PR_MD from the clone (a) with the eight variables, (b) with none (control: the ordinary path reads the issue with gh), (c) with FLOW_FACTORY_GOAL_ID=issue-7-f9, (d) with in/issue.md removed"
mp_seed
mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "a: factory mode")
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "(a) the first line of stdout"
e2e_expect_line "BRANCH=feature/issue-7-x-2"
e2e_expect_line "ISSUE_NUM=7"
e2e_expect_line "ISSUE_TITLE_FILE=in/issue.md"
e2e_expect_equal yes "$(mp_has "$E2E_OUT" "$MP_TITLE_LINES")" "(a) stdout holds in/issue.md's three title lines in order"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^ISSUE_TITLE=')" "(a) ISSUE_TITLE= lines (the gh issue view line)"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c 'UNTRUSTED_ISSUE_BODY')" "(a) lines of the issue body printed"
e2e_expect_equal no "$(mp_has "$MP_LOG" 'issue view')" "(a) a gh issue view call in the log"
e2e_expect_no_line "$MP_STOP"

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "b: no worker variable")
e2e_expect_equal 0 "$E2E_RC" "(b) exit status"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_MODE=')" "(b) FACTORY_MODE= lines"
e2e_expect_equal yes "$(mp_has "$MP_LOG" 'issue view 7 --json title,body,labels')" "(b) the ordinary path calls gh issue view 7 --json title,body,labels"
e2e_expect_equal no "$(mp_has "$E2E_OUT" 'UNTRUSTED_ISSUE_TITLE')" "(b) in/issue.md's title printed"

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" FLOW_FACTORY_GOAL_ID=issue-7-f9 "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "c: invalid context")
e2e_expect_equal 0 "$E2E_RC" "(c) exit status"
e2e_expect_equal "FACTORY_MODE=invalid
$MP_STOP" "$E2E_OUT" "(c) stdout"
e2e_expect_equal "" "$MP_LOG" "(c) gh calls"

rm -f "$MP_IO/in/issue.md"
mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "d: in/issue.md missing")
e2e_expect_equal 0 "$E2E_RC" "(d) exit status"
e2e_expect_equal "FACTORY_MODE=on
FACTORY_INPUT_MISSING=in/issue.md
$MP_STOP" "$E2E_OUT" "(d) stdout"
e2e_expect_equal "" "$MP_LOG" "(d) gh calls"
fi

# ---------------------------------------------------------------- MP-C1
if mp_run MP-C1; then
_flow_test_begin "commit.md Phase 1 in a worker prints the quoted title from in/issue.md and makes no gh issue view call; an invalid context or a missing in/issue.md stops it (MP-C1, D-05, D-24)"
fe_new mp-c1-commit-phase1
# Source: design factory_mode_in_commands "commit.md" (the ! block prints the
# quoted title from issue.md instead of the gh issue view line); design-step
# D-24, D-05; render_issue_md for the title lines.
e2e_describe "job 7's clone in a valid worker context; Phase 1 of $MP_COMMIT_MD from the clone (a) with the eight variables, (b) with none, (c) with FLOW_FACTORY_GOAL_ID=issue-7-f9, (d) with in/issue.md removed"
mp_seed
mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MP_COMMIT_MD" '### Recent Commits (for style)'
MP_LOG=$(mp_gh_log "a: factory mode")
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "(a) the first line of stdout"
e2e_expect_line "ISSUE_NUM=7"
e2e_expect_line "ISSUE_TITLE_FILE=in/issue.md"
e2e_expect_equal yes "$(mp_has "$E2E_OUT" "$MP_TITLE_LINES")" "(a) stdout holds in/issue.md's three title lines in order"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^ISSUE_TITLE=')" "(a) ISSUE_TITLE= lines (the gh issue view line)"
e2e_expect_line "### Recent Commits (for style)"
e2e_expect_equal no "$(mp_has "$MP_LOG" 'issue view')" "(a) a gh issue view call in the log"
e2e_expect_no_line "$MP_STOP"

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MP_COMMIT_MD" '### Recent Commits (for style)'
MP_LOG=$(mp_gh_log "b: no worker variable")
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_MODE=')" "(b) FACTORY_MODE= lines"
e2e_expect_equal yes "$(mp_has "$MP_LOG" 'issue view 7 --json title,body')" "(b) the ordinary path calls gh issue view 7 --json title,body"

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" FLOW_FACTORY_GOAL_ID=issue-7-f9 "$E2E_ACTIVE_PLUGIN/$MP_COMMIT_MD" '### Recent Commits (for style)'
MP_LOG=$(mp_gh_log "c: invalid context")
e2e_expect_equal "FACTORY_MODE=invalid
$MP_STOP" "$E2E_OUT" "(c) stdout"
e2e_expect_equal "" "$MP_LOG" "(c) gh calls"

rm -f "$MP_IO/in/issue.md"
mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MP_COMMIT_MD" '### Recent Commits (for style)'
MP_LOG=$(mp_gh_log "d: in/issue.md missing")
e2e_expect_equal "FACTORY_MODE=on
FACTORY_INPUT_MISSING=in/issue.md
$MP_STOP" "$E2E_OUT" "(d) stdout"
e2e_expect_equal "" "$MP_LOG" "(d) gh calls"
fi

# ---------------------------------------------------------------- MP-OUT1
if mp_run MP-OUT1; then
_flow_test_begin "PR_FACTORY_OUT writes out/pr.md in D-10's shape, which the engine's reader accepts, and pushes, creates and commits nothing; it refuses a bad title or a body that does not close the issue (MP-OUT1, D-10, D-27)"
fe_new mp-out1-pr-md
# Source: design-step D-10 (line 1 `<!-- factory-pr job=<job key> -->`, line
# 2 `# <title>`, 1-256 characters with no control character, line 3 empty,
# then the body with at least one non-blank line holding `Closes #<N>`; LF;
# UTF-8); plan W4-2 (no commit-journal-churn.sh, no push, no gh pr create);
# fspec.read_pr_md is the engine's format check;
# D-05 for the off and invalid lines.
e2e_describe "job 7's clone in a valid worker context; a body file holding a CRLF line, Closes #7 and two blank lines at its end; PR_FACTORY_OUT run from the clone"
mp_seed
MP_BODY="$E2E_DIR/body.md"
printf '## Summary\r\n\nAdds the x switch.\n\nCloses #7\n\n\n' > "$MP_BODY"
printf 'body file:\n%s\n' "$(cat "$MP_BODY")" | _e2e_art
MP_BEFORE=$(mp_state "$MP_WT")
mp_gh_reset
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$MP_BODY"
MP_LOG=$(mp_gh_log "factory mode")
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal "FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_OUT" "stdout"
# The file, built by hand from D-10: the marker, the title line, an empty
# line, the body with its CR removed and its trailing blank lines dropped.
MP_WANT='<!-- factory-pr job=issue-7-j1 -->
# Add the x switch

## Summary

Adds the x switch.

Closes #7'
e2e_expect_equal "$MP_WANT" "$(cat "$MP_IO/out/pr.md" 2>/dev/null)" "out/pr.md"
e2e_expect_equal 0 "$(LC_ALL=C tr -cd '\r' < "$MP_IO/out/pr.md" 2>/dev/null | wc -c | tr -d ' ')" "carriage returns in out/pr.md"
MP_READ=$(mp_read_pr "$MP_IO/out/pr.md")
printf 'read_pr_md:\n%s\n' "$MP_READ" | _e2e_art
e2e_expect_equal "OK
Add the x switch
## Summary

Adds the x switch.

Closes #7" "$MP_READ" "fspec.read_pr_md's answer (title, then body)"
e2e_expect_equal "" "$MP_LOG" "gh calls (no pr create, no other)"
e2e_expect_equal "$MP_BEFORE" "$(mp_state "$MP_WT")" "the clone's HEAD and status (no churn commit, nothing written)"

# Refusals: each leaves no out/pr.md, the earlier one included (mp_refused,
# defined above with mp_out_block).
printf '## Summary\n\nAdds the x switch.\n' > "$E2E_DIR/body2.md"
printf '## Summary\n\nAdds the x switch.\n\nCloses #70\n' > "$E2E_DIR/body3.md"
mp_refused title-newline "$(printf 'Add\nx')" "$MP_BODY" title
mp_refused title-tab "$(printf 'Add\tx')" "$MP_BODY" title
mp_refused title-long "$(printf 'x%.0s' $(seq 1 257))" "$MP_BODY" title
mp_refused title-blank "   " "$MP_BODY" title
mp_refused no-closes "Add the x switch" "$E2E_DIR/body2.md" body_no_closes
mp_refused closes-other "Add the x switch" "$E2E_DIR/body3.md" body_no_closes
mp_refused no-body-file "Add the x switch" "$E2E_DIR/none.md" body_file
# A title of exactly 256 characters is accepted (the bound itself).
MP_256=$(printf 'x%.0s' $(seq 1 256))
mp_out_block PR_TITLE="$MP_256" PR_BODY_FILE="$MP_BODY"
e2e_expect_equal 0 "$E2E_RC" "(title of 256 characters) exit status"
e2e_expect_equal "OK" "$(mp_read_pr "$MP_IO/out/pr.md" | head -n 1)" "(title of 256 characters) read_pr_md accepts it"

# Characters, not bytes: 256 two-byte characters are a valid title (D-10
# counts characters, as read_pr_md's len() does), 257 are not.
MP_E=$(printf '\303\251')
MP_T256=""; for MP_I in $(seq 1 256); do MP_T256="$MP_T256$MP_E"; done
mp_out_block PR_TITLE="$MP_T256" PR_BODY_FILE="$MP_BODY"
e2e_expect_equal "0|OK" "$E2E_RC|$(mp_read_pr "$MP_IO/out/pr.md" | head -n 1)" "(256 two-byte characters) exit status and read_pr_md"
mp_refused title-257-two-byte "$MP_T256$MP_E" "$MP_BODY" title
# Text that is not UTF-8, a body file that is a link, a body with no
# non-blank line.
mp_refused title-not-utf8 "$(printf 'Add \377')" "$MP_BODY" title
printf '## Summary\n\nCloses #7 \377\n' > "$E2E_DIR/body-bad.md"
mp_refused body-not-utf8 "Add the x switch" "$E2E_DIR/body-bad.md" body_file
ln -s "$MP_BODY" "$E2E_DIR/body-link.md"
mp_refused body-link "Add the x switch" "$E2E_DIR/body-link.md" body_file
printf '   \n\n\t\n' > "$E2E_DIR/body-blank.md"
mp_refused body-blank "Add the x switch" "$E2E_DIR/body-blank.md" body_empty
# The size bound (design-step E-15): the body as out/pr.md holds it (lines
# 4 onward, its last line end included, as read_pr_md reads it), cleaned,
# plus a 512-character reserve for the engine's marker, blank lines and
# sentence, is at most 65,536 characters; this body (ASCII letters and
# Closes #7) is unchanged by cleaning, so a file of MP_HDR + 65,024 bytes is
# written and read_pr_md accepts it, and one byte more is refused. A file
# over 65,536 bytes stays refused by the raw check.
MP_HDR=$(printf '%s\n# %s\n\n' '<!-- factory-pr job=issue-7-j1 -->' 'Add the x switch' | wc -c | tr -d ' ')
mp_sized() { printf 'Closes #7\n%s\n' "$(printf 'a%.0s' $(seq 1 $(( $1 - MP_HDR - 11 ))))" > "$2"; }
MP_MAX=$((MP_HDR + 65536 - 512))
mp_sized "$MP_MAX" "$E2E_DIR/body-max.md"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/body-max.md"
e2e_expect_equal "0|$MP_MAX|OK" "$E2E_RC|$(wc -c < "$MP_IO/out/pr.md" | tr -d ' ')|$(mp_read_pr "$MP_IO/out/pr.md" | head -n 1)" "(header and 65,024 body bytes) exit status, file size and read_pr_md"
mp_sized $((MP_MAX + 1)) "$E2E_DIR/body-over.md"
mp_refused too-large "Add the x switch" "$E2E_DIR/body-over.md" too_large
mp_sized 65537 "$E2E_DIR/body-over-raw.md"
mp_refused too-large-raw "Add the x switch" "$E2E_DIR/body-over-raw.md" too_large
# An out folder the worker cannot write: refused, nothing left behind.
rm -f "$MP_IO/out/pr.md"
chmod a-w "$MP_IO/out"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$MP_BODY"
chmod u+w "$MP_IO/out"
e2e_expect_equal "1|FACTORY_MODE=on
PR_FACTORY_OUT_REFUSED=out_unwritable" "$E2E_RC|$E2E_OUT" "(out/ not writable) exit status and stdout"
e2e_expect_equal "" "$(ls -A "$MP_IO/out")" "(out/ not writable) files in out/"

# Off and invalid: one line, or the stop line; no file.
rm -f "$MP_IO/out/pr.md"
mp_in "$MP_WT" e2e_run_block PR_TITLE="Add the x switch" PR_BODY_FILE="$MP_BODY" "$MP_PR_MD" PR_FACTORY_OUT
e2e_expect_equal "0|PR_FACTORY_OUT: not_factory_mode" "$E2E_RC|$E2E_OUT" "(no worker variable) exit status and stdout"
mp_out_block FLOW_FACTORY_GOAL_ID=issue-7-f9 PR_TITLE="Add the x switch" PR_BODY_FILE="$MP_BODY"
# The stop line ends the command with exit 1, as the address blocks do: a
# caller that reads only the exit status must not take it for a written
# out/pr.md.
e2e_expect_equal "1|FACTORY_MODE=invalid
$MP_STOP" "$E2E_RC|$E2E_OUT" "(invalid context) exit status and stdout"
e2e_expect_equal no "$([ -e "$MP_IO/out/pr.md" ] && echo yes || echo no)" "(off and invalid) out/pr.md written"
fi

# ---------------------------------------------------------------- MP-OUT2
if mp_run MP-OUT2; then
_flow_test_begin "PR_DECISIONS lists the soft questions of the issue answered by recommendation, and PR_FACTORY_OUT keeps the body's Decisions taken on a recommendation section unchanged (MP-OUT2, AC5, D-10)"
fe_new mp-out2-decisions
# Source: pr.md step 8 and templates/pr-body.md:48-50 (questions stored for
# the issue with blocking: soft and answered_by: recommendation, from
# `flow-question.sh list --status answered --issue N` then `get <id>`; a
# `blocking: no` question is not listed); design-step D-10 (the body holds
# the section step 8 builds); plan W4-2 MP-OUT2.
e2e_describe "job 7's clone; six questions stored there: A and B soft for issue 7 answered by recommendation, C soft for issue 7 answered by a person, D blocking no for issue 7 answered by recommendation, E soft for issue 8 answered by recommendation, F soft for issue 7 still open; PR_DECISIONS with ISSUE_NUM=7, then PR_FACTORY_OUT with a body holding the section"
mp_seed
# mp_q <label> <issue> <blocking> [<answered by>] — store a question in the
# clone (and answer it); sets MP_Q_<label> to its id.
mp_q() {
  local id
  mp_in "$MP_WT" e2e_run_bin bin/flow-question.sh add --situation "situation $1" --tried "tried $1" \
    --option "option one $1" --option "option two $1" --recommendation "option one $1" --blocking "$3" \
    --risk "risk $1" --command "/flow:start" --class decision --issue "$2"
  id=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^QUESTION_ID=//p')
  fe_mask_back "$id" "<question $1>"
  e2e_expect_equal yes "$(printf '%s' "$id" | grep -E "^$MP_QID_RE\$" >/dev/null && echo yes || echo no)" "question $1 stored"
  if [ -n "${4:-}" ]; then
    mp_in "$MP_WT" e2e_run_bin bin/flow-question.sh answer "$id" --choice 1 --by "$4"
    e2e_expect_equal 0 "$E2E_RC" "question $1 answered by $4"
  fi
  printf -v "MP_Q_$1" '%s' "$id"
}
mp_q A 7 soft recommendation
mp_q B 7 soft recommendation
mp_q C 7 soft person
mp_q D 7 no recommendation
mp_q E 8 soft recommendation
mp_q F 7 soft
mp_in "$MP_WT" e2e_run_block "${MP_ENV[@]}" ISSUE_NUM=7 "$MP_PR_MD" PR_DECISIONS
e2e_expect_equal 0 "$E2E_RC" "the decisions block's exit status"
e2e_expect_line "### Decisions taken on a recommendation"
e2e_expect_line "PR_DECISION_COUNT=2"
e2e_expect_equal "$(printf '%s\n' "$MP_Q_A" "$MP_Q_B" | LC_ALL=C sort)" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PR_DECISION=//p' | LC_ALL=C sort)" "the ids listed (A and B only)"
e2e_expect_equal 2 "$(printf '%s\n' "$E2E_OUT" | grep -cx 'PR_DECISION_ANSWERED_BY=recommendation')" "PR_DECISION_ANSWERED_BY=recommendation lines"
e2e_expect_line 'PR_DECISION_SITUATION="situation A"'
e2e_expect_line 'PR_DECISION_ANSWER="option one A"'
e2e_expect_line 'PR_DECISION_SITUATION="situation B"'
for MP_X in C D E F; do
  e2e_expect_no_out "situation $MP_X"
done

# The body step 8 writes, with the section naming A and B.
MP_SECTION="## Decisions taken on a recommendation

- \`$MP_Q_A\` — situation A → option one A
- \`$MP_Q_B\` — situation B → option one B"
printf '## Summary\n\nAdds the x switch.\n\nCloses #7\n\n%s\n\n## Review Findings\n\nNone.\n' "$MP_SECTION" > "$E2E_DIR/body.md"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/body.md"
e2e_expect_equal 0 "$E2E_RC" "PR_FACTORY_OUT's exit status"
e2e_expect_equal "$MP_SECTION" "$(awk '/^## Decisions taken on a recommendation$/ { on = 1 } on && /^## Review Findings$/ { exit } on' "$MP_IO/out/pr.md" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')" "the section in out/pr.md"
e2e_expect_equal "OK" "$(mp_read_pr "$MP_IO/out/pr.md" | head -n 1)" "read_pr_md accepts out/pr.md"

# No issue number: the block says so and lists nothing.
mp_in "$MP_WT" e2e_run_block "$MP_PR_MD" PR_DECISIONS
e2e_expect_equal "0|### Decisions taken on a recommendation
STATE=unavailable
REASON=ISSUE_NUM is not set" "$E2E_RC|$E2E_OUT" "(no ISSUE_NUM) exit status and stdout"
fi

# ---------------------------------------------------------------- MP-OUT3
if mp_run MP-OUT3; then
_flow_test_begin "PR_FACTORY_OUT refuses a body that holds a line the engine's attribution rule names, printing each such line, and writes a body of ordinary lines as it is (MP-OUT3, D-10)"
fe_new mp-out3-attribution-lines
# Source: the person's decision on the attribution rule (q-20261214T092318Z-6c0d65):
# an attribution line is a Co-Authored-By trailer whose name holds the word
# Claude or whose address is at anthropic.com or a subdomain of it; a
# Claude-Session trailer; the Claude Code footer as the whole line; or a
# line that is only a session URL, each line read as markdown first. Human
# co-author trailers and prose that mentions these keys pass. /flow:pr
# refuses such a body instead of taking the line out. The module doc of
# bin/_flow_attribution.py states the grammar: a Co-Authored-By trailer is
# the key, the colon, a name of at most four words that hold none of
# , ; : ? ! ( ) [ ] < >, an address in angle brackets or bare, at most one
# ".", ",", ";" or "!", and nothing else; a Claude-Session trailer has no
# value, a value that starts with a session URL (bare, in angle brackets or
# as a markdown link's target), or a value of one word that holds a digit
# or an underscore; HTML character entities are decoded first; a key
# inside a code span (backticks, <code>, <kbd>, <samp>, <tt>) is prose; the
# hyphen fold covers U+2010 to U+2015 and U+2212, and a fullwidth colon is
# a colon; <p>, <div>, <h1> to <h6> and <br> tags, a heading marker and the
# other block markers go. The lists below are fixed here by hand from that
# rule: MP_ATTR holds sixty-four attribution lines (one ends with CR LF),
# MP_PLAIN fifty-two ordinary ones, three of them the decision's own
# examples of lines that do not count, four the false positives of the
# previous review. The same lists are then put to attribution_line, which
# must name the sixty-four and none of the fifty-two.
e2e_describe "job 7's clone in a valid worker context; (a) a body file holding Closes #7 and the fifty-two MP_PLAIN lines: human Co-authored-by trailers (plain, with a parenthetical before the address, a dependabot[bot] name, with text or a full stop or <br> after the address, without angle brackets), sentences that start with Co-Authored-By: (with Claude's in them, with Unicode hyphens in the key, after a heading marker, holding an anthropic.com address inside the sentence, holding an address in angle brackets followed by more words, a name with a comma, a name of five words), Claude trailers followed by # bot, (bot), a sentence or two punctuation marks, Claude-Session: followed by abc, removed, _removed_., TBD or a sentence (plain and in <b> tags), Generated with Claude Code sentences that go on (in <sub> or <p> tags, after a heading marker, after an em dash), trailers at notanthropic.com and anthropic.com.example.org, a Claudette trailer, human trailers whose address holds claude, a plain Generated with line, a mid-line co-authored-by: mention, a sentence holding a session URL (also as a markdown link), :robot: Generated with Claude Code inside a sentence, a list item, a quote, and keys, a trailer and the footer inside <code>, <kbd>, <samp> and <tt> spans; (b) the same with the sixty-four MP_ATTR lines between them: Claude trailers (plain, with a model name, with a model name and (1M context) before the address, a claude[bot] name, with a four-word name at example.com, lower case with a space before the colon, mail.anthropic.com addresses, as a list item, bold, with a zero-width space, with CR LF, with the address written as HTML entities, keys spelled with U+2010, U+2012, U+2014 and U+2212 or a fullwidth colon, followed by , or . or <br> or <br/> or <br /> , an address without angle brackets, also ending a sentence of four words, an address with no name), Claude-Session trailers (a session URL plain, in <b> tags, in angle brackets, as a markdown link's target, followed by (bot), # bot or a comma and words; an id with a digit or with an underscore, quoted, empty, keys spelled with U+2011, U+2013 and U+2015), the footer (emoji, spaced list item, bare, bracket only, ending in . or !, in <sub>, <p>, <div> or <h2> tags, with :robot:, after a heading marker, followed by <br>) and a session URL (bare, quoted in emphasis, in angle brackets, as a markdown link to itself, in <sub>, <code>, <kbd> or <samp> tags)"
mp_seed
MP_PLAIN=('Co-authored-by: Jane Doe <jane@example.com>'
  'Co-Authored-By: trailers are rejected by the check'
  'Generated with Claude Code, then edited by hand.'
  'Co-Authored-By: Pat <pat@notanthropic.com>'
  'Co-Authored-By: Pat <pat@anthropic.com.example.org>'
  'Co-Authored-By: Claudette Roe <c@example.com>'
  'Generated with a script.'
  'This drops the co-authored-by: lines the old script added.'
  'See https://claude.ai/code/session_01AbCdEf for the log.'
  '- a list item'
  '> a quote'
  'Generated with [Claude Code](https://claude.com/claude-code) and a linter'
  "Co-Authored-By: trailers are rejected by Claude's check"
  'Co-Authored-By: Ana Lima <ana@claude-fans.example>'
  'Co-Authored-By: Pat <claude@example.com>'
  $'Co\xe2\x80\x90Authored\xe2\x80\x90By: trailers are rejected by the check'
  'The :robot: Generated with Claude Code footer is gone.'
  'See [https://claude.ai/code/session_01AbCdEf](https://claude.ai/code/session_01AbCdEf) for the log.'
  '<sub>Generated with Claude Code, then edited by hand.</sub>'
  '<code>Claude-Session:</code> names the key'
  '<b>Claude-Session:</b> is a trailer the check rejects'
  'Claude-Session: is a trailer the check rejects'
  '<kbd>Co-Authored-By:</kbd> names the key'
  '<samp>Claude-Session: abc</samp> is the shape'
  '<tt>Co-Authored-By: Claude <noreply@anthropic.com></tt> is the trailer'
  '<code>Generated with Claude Code</code>'
  'Co-Authored-By: Pat claude@example.com'
  'Co-authored-by: Jane Doe <jane@example.com> (not Claude)'
  'Co-authored-by: Jane Doe <jane@example.com>.'
  'Co-authored-by: Jane Doe jane@example.com'
  'Co-authored-by: Jane Doe <jane@example.com><br>'
  'Co-Authored-By: trailers with noreply@anthropic.com are rejected'
  '<p>Generated with Claude Code, then edited by hand.</p>'
  '## Generated with Claude Code, then edited by hand.'
  $'Generated with Claude Code \xe2\x80\x94 then edited by hand.'
  '## Co-Authored-By: trailers are rejected by the check'
  'Co-Authored-By: lines naming Claude with an address such as <bot@example.com> now fail the stage'
  'Co-Authored-By: a trailer that names Claude, see the note at <docs@example.com>.'
  'Co-Authored-By: questions about Claude go to jane@example.com'
  'Co-Authored-By: when a name has Claude, the trailer <x@y.z> fails'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com> # bot'
  'Co-Authored-By: Claude <noreply@anthropic.com> (bot)'
  'Co-Authored-By: Claude <noreply@anthropic.com> is the trailer the check rejects'
  'Co-Authored-By: ask Claude about it at <bot@example.com>'
  'Co-Authored-By: Claude, see <docs@example.com>'
  'Co-Authored-By: Claude <noreply@anthropic.com>.,'
  'Claude-Session: abc'
  'Claude-Session: removed'
  'Claude-Session: TBD'
  'Claude-Session: _removed_.'
  'Co-authored-by: dependabot[bot] <49699333+dependabot[bot]@users.noreply.github.com>'
  'Co-Authored-By: Jane Doe (work) <jane@example.com>')
MP_ATTR=('Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>'
  'co-authored-by : claude <c@example.invalid>'
  'Co-Authored-By: A Bot <bot@mail.anthropic.com>'
  'Claude-Session: https://claude.ai/code/session_x'
  '- Co-Authored-By: Claude <noreply@anthropic.com>'
  '> claude-session: 01Jea2V'
  '**Co-Authored-By:** Claude <noreply@anthropic.com>'
  $'Co-Authored-By\xe2\x80\x8b: Claude <noreply@anthropic.com>'
  $'\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code)'
  '*   Generated   with   [Claude Code](https://claude.com/claude-code)'
  'Generated with Claude Code'
  'Generated with [Claude Code]'
  'https://claude.ai/code/session_01AbCdEf'
  '> _https://claude.ai/code/session_01AbCdEf_'
  $'Co-Authored-By: Claude <noreply@anthropic.com>\r'
  'Co-Authored-By: Claude <noreply@anthropic.com>'
  'Co-authored-by: Someone <bot@mail.anthropic.com>'
  '<https://claude.ai/code/session_01AbCdEf>'
  $'\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code).'
  'Generated with Claude Code!'
  $'<sub>\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code)</sub>'
  ':robot: Generated with [Claude Code](https://claude.com/claude-code)'
  '[https://claude.ai/code/session_01AbCdEf](https://claude.ai/code/session_01AbCdEf)'
  '<sub>https://claude.ai/code/session_01AbCdEf</sub>'
  $'Co\xe2\x80\x90Authored\xe2\x80\x90By: Claude <noreply@anthropic.com>'
  $'Claude\xe2\x80\x91Session: https://claude.ai/code/session_x'
  $'Co\xe2\x80\x92Authored\xe2\x80\x92By: Claude <noreply@anthropic.com>'
  $'Claude\xe2\x80\x93Session: session_x'
  $'Co\xe2\x88\x92Authored\xe2\x88\x92By: A Bot <bot@anthropic.com>'
  '<b>Claude-Session:</b> https://claude.ai/code/session_x'
  'Claude-Session: 01Jea2V'
  'Claude-Session:'
  '<code>https://claude.ai/code/session_x</code>'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>,'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>.'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com><br>'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com><br/>'
  'Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com><br />'
  'Co-Authored-By: Claude noreply@anthropic.com'
  'Co-Authored-By: Claude noreply@anthropic.com.'
  'Co-Authored-By: <noreply@anthropic.com>'
  '<p>Generated with Claude Code</p>'
  $'<div>\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code)</div>'
  '## Generated with Claude Code'
  'Generated with Claude Code<br>'
  $'Co\xe2\x80\x94Authored\xe2\x80\x94By: Claude <noreply@anthropic.com>'
  $'Claude\xe2\x80\x95Session: 01Jea2V'
  $'Co-Authored-By\xef\xbc\x9a Claude <noreply@anthropic.com>'
  'Co-Authored-By: lines are sent from noreply@anthropic.com.'
  '<h2>Generated with Claude Code</h2>'
  'Claude-Session: session_x'
  'Claude-Session: https://claude.ai/code/session_01Jea (bot)'
  'Claude-Session: https://claude.ai/code/session_01Jea # bot'
  'Claude-Session: https://claude.ai/code/session_01Jea, see above'
  'Claude-Session: <https://claude.ai/code/session_x>'
  'Claude-Session: [session](https://claude.ai/code/session_x)'
  'Co-Authored-By: Claude &lt;noreply@anthropic.com&gt;'
  '<kbd>https://claude.ai/code/session_x</kbd>'
  '<samp>https://claude.ai/code/session_x</samp>'
  'Co-Authored-By: Claude Opus 4 Bot <bot@example.com>'
  'Co-Authored-By: Claude Probe <noreply@anthropic.com>'
  'Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>'
  'Co-Authored-By: Claude Sonnet 4.5 (1M context) <noreply@anthropic.com>'
  'Co-authored-by: claude[bot] <209825114+claude[bot]@users.noreply.github.com>')
# (a) ordinary lines only: written as they are.
printf '%s\n' 'Closes #7' "${MP_PLAIN[@]}" > "$E2E_DIR/plain.md"
printf 'body file (a):\n%s\n' "$(cat "$E2E_DIR/plain.md")" | _e2e_art
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/plain.md"
e2e_expect_equal "0|FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_RC|$E2E_OUT" "(a) exit status and stdout"
e2e_expect_equal "$(printf '%s\n' '<!-- factory-pr job=issue-7-j1 -->' '# Add the x switch' '' 'Closes #7' "${MP_PLAIN[@]}")" \
  "$(cat "$MP_IO/out/pr.md" 2>/dev/null)" "(a) out/pr.md"
# (b) the attribution lines between the ordinary ones: refused, each one
# printed (the CR of the CR LF line read as a line end), no out/pr.md.
MP_MIXED=('Closes #7')
for MP_I in "${!MP_ATTR[@]}"; do
  MP_MIXED+=("${MP_ATTR[$MP_I]}")
  [ "$MP_I" -ge "${#MP_PLAIN[@]}" ] || MP_MIXED+=("${MP_PLAIN[$MP_I]}")
done
printf '%s\n' "${MP_MIXED[@]}" > "$E2E_DIR/mixed.md"
printf 'body file (b):\n%s\n' "$(cat "$E2E_DIR/mixed.md")" | _e2e_art
printf 'earlier\n' > "$MP_IO/out/pr.md"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/mixed.md"
MP_WANT="FACTORY_MODE=on"
for MP_X in "${MP_ATTR[@]}"; do MP_WANT="$MP_WANT
PR_FACTORY_OUT_ATTRIBUTION_LINE=${MP_X%$'\r'}"; done
MP_WANT="$MP_WANT
PR_FACTORY_OUT_REFUSED=attribution_line"
e2e_expect_equal "1|$MP_WANT" "$E2E_RC|$E2E_OUT" "(b) exit status and stdout"
e2e_expect_equal "" "$(ls -A "$MP_IO/out")" "(b) files in out/ (the earlier out/pr.md removed)"
# Each attribution line alone in a body is refused too.
for MP_X in "${MP_ATTR[@]}"; do
  printf '%s\n' 'Closes #7' "$MP_X" > "$E2E_DIR/one.md"
  mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/one.md"
  e2e_expect_equal "1|PR_FACTORY_OUT_REFUSED=attribution_line" "$E2E_RC|$(printf '%s\n' "$E2E_OUT" | tail -n 1)" "(c) the body with only: ${MP_X%$'\r'}"
done
# The engine's rule on the same lines.
printf '%s\n' "${MP_ATTR[@]}" "${MP_PLAIN[@]}" > "$E2E_DIR/all.txt"
fe_py "import _flow_attribution as A
lines = open('$E2E_DIR/all.txt', encoding='utf-8', newline='').read().split('\\n')[:-1]
print(' '.join(str(i) for i, x in enumerate(lines) if A.attribution_line(x)))"
e2e_expect_equal "$(seq 0 $((${#MP_ATTR[@]} - 1)) | paste -sd ' ' -)" "$E2E_OUT" "the lines attribution_line names (0-$((${#MP_ATTR[@]} - 1)) are MP_ATTR, the next ${#MP_PLAIN[@]} MP_PLAIN) ($E2E_ERR)"
# The launcher's open_pr check (flaunch.check_pr_md, design-step E-15, E-25)
# on the same lines, each alone after Closes #7 in an out/pr.md body (a CR
# read as a line end, as the writer reads it): it refuses pr_md_invalid
# attribution for exactly the MP_ATTR lines, so the writer and the launcher
# hold one rule.
fe_py "import json, os
import _flow_factory as p0
import _flow_factory_jobs as jobs
import _flow_factory_launch as fl
F = '$MP_F'
P = jobs.Paths('$(mp_phys "$E2E_REPO")', F, '$E2E_ACTIVE_PLUGIN')
job = json.load(open(os.path.join(F, 'jobs', 'issue-7', 'job.json'), encoding='utf-8'))
lines = open('$E2E_DIR/all.txt', encoding='utf-8', newline='').read().split('\\n')[:-1]
out = []
for i, x in enumerate(lines):
    path = os.path.join('$E2E_DIR', 'pr-one.md')
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write('<!-- factory-pr job=issue-7-j1 -->\\n# Add the x switch\\n\\nCloses #7\\n'
                + x.replace('\\r\\n', '\\n').replace('\\r', '\\n') + '\\n')
    try:
        fl.check_pr_md(P, job, 'issue-7-j1-open_pr-1', path)
    except p0.Refused as e:
        out.append(str(i) if str(e) == 'pr_md_invalid attribution' else '%d:%s' % (i, e))
print(' '.join(out))"
e2e_expect_equal "$(seq 0 $((${#MP_ATTR[@]} - 1)) | paste -sd ' ' -)" "$E2E_OUT" "the lines the launcher's check_pr_md refuses as attribution ($E2E_ERR)"
# A checker that fails stops the block: no pr.md, the earlier one removed.
e2e_describe "the same, with a plugin copy whose bin/flow-attribution-lines.sh exits 2"
e2e_plugin_copy bin/flow-attribution-lines.sh '#!/bin/sh
exit 2'
printf 'earlier\n' > "$MP_IO/out/pr.md"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/plain.md"
e2e_expect_equal "1|FACTORY_MODE=on
PR_FACTORY_OUT_REFUSED=attribution_filter" "$E2E_RC|$E2E_OUT" "(failing checker) exit status and stdout"
e2e_expect_equal "" "$(ls -A "$MP_IO/out")" "(failing checker) files in out/"
# A checker that says it found lines (exit 1) but prints none did not run as
# the rule's checker: the same refusal, and no empty line printed.
e2e_describe "the same, with a plugin copy whose bin/flow-attribution-lines.sh exits 1 and prints nothing"
e2e_plugin_copy bin/flow-attribution-lines.sh '#!/bin/sh
exit 1'
printf 'earlier\n' > "$MP_IO/out/pr.md"
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/plain.md"
e2e_expect_equal "1|FACTORY_MODE=on
PR_FACTORY_OUT_REFUSED=attribution_filter" "$E2E_RC|$E2E_OUT" "(silent checker) exit status and stdout"
e2e_expect_equal "" "$(ls -A "$MP_IO/out")" "(silent checker) files in out/"
fi

# ---------------------------------------------------------------- MP-OUT4
if mp_run MP-OUT4; then
_flow_test_begin "PR_FACTORY_OUT reads the body as markdown and splits it at every line end, as the engine's check does (MP-OUT4)"
fe_new mp-out4-markdown-and-cr
# Source: the review's P3-2 and P3-4 and the lead's rules: one rule for the
# check, P1 and this writer; a line is read as markdown (leading block
# markers, then every * and _ taken out) before the anchored rules, and a
# CR LF, a lone CR or a lone LF each end a line. The expected output is
# built by hand: (a) the eight markdown forms and the Claude trailer after a
# lone CR are printed and the body refused; (b) ordinary lines with
# underscores and asterisks and a lone CR are written, the CR read as a
# line end.
e2e_describe "job 7's clone in a valid worker context; (a) a body file holding Closes #7, the eight markdown forms of SG-ATTR23, a line 'Notes<CR>Co-Authored-By: Claude <noreply@anthropic.com>', and three ordinary lines with underscores and asterisks; (b) Closes #7, a line 'Notes<CR>More notes' and the three ordinary lines"
mp_seed
MP_FORMS=('_Co-Authored-By: Claude <noreply@anthropic.com>_'
  '*Co-Authored-By: Claude <noreply@anthropic.com>*'
  $'\xf0\x9f\xa4\x96 **Generated with [Claude Code](https://claude.com/claude-code)**'
  '__Co-Authored-By__: Claude <noreply@anthropic.com>'
  '*Claude-Session*: https://claude.ai/code/session_x'
  '+ Co-Authored-By: Claude <noreply@anthropic.com>'
  '1. Co-Authored-By: Claude <noreply@anthropic.com>'
  '- [ ] Co-Authored-By: Claude <noreply@anthropic.com>')
MP_ORD=('Renames the snake_case field co_authored_by.'
  'Lists the files with the a* glob.'
  '- [ ] check the __init__ file')
printf '%s\n' 'Closes #7' "${MP_FORMS[@]}" $'Notes\rCo-Authored-By: Claude <noreply@anthropic.com>' "${MP_ORD[@]}" > "$E2E_DIR/body.md"
printf 'body file (a):\n%s\n' "$(cat "$E2E_DIR/body.md")" | _e2e_art
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/body.md"
MP_WANT="FACTORY_MODE=on"
for MP_X in "${MP_FORMS[@]}" 'Co-Authored-By: Claude <noreply@anthropic.com>'; do MP_WANT="$MP_WANT
PR_FACTORY_OUT_ATTRIBUTION_LINE=$MP_X"; done
e2e_expect_equal "1|$MP_WANT
PR_FACTORY_OUT_REFUSED=attribution_line" "$E2E_RC|$E2E_OUT" "(a) exit status and stdout"
e2e_expect_equal no "$([ -e "$MP_IO/out/pr.md" ] && echo yes || echo no)" "(a) out/pr.md written"
printf '%s\n' 'Closes #7' $'Notes\rMore notes' "${MP_ORD[@]}" > "$E2E_DIR/body-b.md"
printf 'body file (b):\n%s\n' "$(cat "$E2E_DIR/body-b.md")" | _e2e_art
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/body-b.md"
e2e_expect_equal "0|FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_RC|$E2E_OUT" "(b) exit status and stdout"
e2e_expect_equal '<!-- factory-pr job=issue-7-j1 -->
# Add the x switch

Closes #7
Notes
More notes
Renames the snake_case field co_authored_by.
Lists the files with the a* glob.
- [ ] check the __init__ file' "$(cat "$MP_IO/out/pr.md" 2>/dev/null)" "(b) out/pr.md"
fi

# ---------------------------------------------------------------- MP-OUT5, MP-OUT6, MP-OUT7
# The writer's cleaned lengths (design-step E-15): PR_FACTORY_OUT runs
# bin/flow-pr-text-length.sh, which cleans the title and the body with the
# module github.py imports (clean_pr_text, the job's issue number, no
# repository), and refuses a title whose cleaned length passes 256 (title),
# a body whose cleaned length plus 512 passes 65,536 (too_large), and a
# helper that does not run or prints anything but its two lines
# (length_filter). The expected lengths are the hand computations of
# engine-launch-2's LA-PR2 and LA-PR4, repeated here.
if mp_run MP-OUT5; then
_flow_test_begin "PR_FACTORY_OUT refuses a body whose cleaned length plus 512 passes 65,536, at the launcher's bound (MP-OUT5, E-15)"
fe_new mp-out5-cleaned-body
# Hand computation: 6,000 lines "Fixes #9" and "Closes #7" are 54,009
# characters with the last line end (54,521 with the reserve, within the
# bound before cleaning); each "#9" after Fixes is cleaned to "&#35;9" (+4),
# so 78,009 + 512 = 78,521 > 65,536. The twin, 4,000 lines: 36,009, cleaned
# 52,009, + 512 = 52,521, within.
e2e_describe "job 7's clone in a valid worker context; a body of 6000 lines Fixes #9 and Closes #7; then the twin with 4000 lines"
mp_seed
"$(fe_python)" -I -c 'print("Fixes #9\n" * 6000 + "Closes #7")' > "$E2E_DIR/fixes-6000.md"
"$(fe_python)" -I -c 'print("Fixes #9\n" * 4000 + "Closes #7")' > "$E2E_DIR/fixes-4000.md"
mp_refused fixes-6000 "Add the x switch" "$E2E_DIR/fixes-6000.md" too_large
mp_out_block PR_TITLE="Add the x switch" PR_BODY_FILE="$E2E_DIR/fixes-4000.md"
e2e_expect_equal "0|FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_RC|$E2E_OUT" "(4000 lines) exit status and stdout"
fi

if mp_run MP-OUT6; then
_flow_test_begin "PR_FACTORY_OUT refuses a title whose cleaned length passes 256, and accepts one that cleans to 254 (MP-OUT6, E-15)"
fe_new mp-out6-cleaned-title
# Hand computation (engine-launch-2 LA-PR4): 227 a's and " @alice @bob \`
# Fixes #9" (250 characters) clean to 250 + 1 (the backtick escaped) + 8 (two
# mentions in two-backtick fences) + 4 (#9 as &#35;9) = 263; 238 a's and
# " @alice @bob" (250) clean to 254 (one-backtick fences).
e2e_describe "job 7's clone in a valid worker context; a 250-character title that cleans to 263 characters; then one that cleans to 254"
mp_seed
MP_BODY="$E2E_DIR/body.md"
printf '## Summary\n\nAdds the x switch.\n\nCloses #7\n' > "$MP_BODY"
MP_T263="$(printf 'a%.0s' $(seq 1 227)) @alice @bob \` Fixes #9"
MP_T254="$(printf 'a%.0s' $(seq 1 238)) @alice @bob"
e2e_expect_equal "250 250" "${#MP_T263} ${#MP_T254}" "the raw titles' lengths"
mp_refused title-263 "$MP_T263" "$MP_BODY" title
mp_out_block PR_TITLE="$MP_T254" PR_BODY_FILE="$MP_BODY"
e2e_expect_equal "0|FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_RC|$E2E_OUT" "(title cleaning to 254) exit status and stdout"
fi

if mp_run MP-OUT7; then
_flow_test_begin "PR_FACTORY_OUT refuses length_filter when bin/flow-pr-text-length.sh does not run or prints something else, and writes no out/pr.md (MP-OUT7, E-15)"
fe_new mp-out7-length-filter
e2e_describe "job 7's clone in a valid worker context; a plugin copy whose bin/flow-pr-text-length.sh exits 127; then one that prints one line and exits 0"
mp_seed
MP_BODY="$E2E_DIR/body.md"
printf '## Summary\n\nAdds the x switch.\n\nCloses #7\n' > "$MP_BODY"
e2e_plugin_copy bin/flow-pr-text-length.sh '#!/bin/sh
exit 127'
mp_refused helper-127 "Add the x switch" "$MP_BODY" length_filter
e2e_plugin_copy bin/flow-pr-text-length.sh '#!/bin/sh
echo title=1'
mp_refused helper-one-line "Add the x switch" "$MP_BODY" length_filter
fi

if mp_run MP-OUT8; then
_flow_test_begin "PR_FACTORY_OUT refuses a title that is an attribution line, as the launcher does, and writes one that names Claude Code in a sentence (MP-OUT8)"
fe_new mp-out8-title-attribution
# Source: review finding PR-4 (check_pr_md runs the attribution rule over
# the title as well as the body, bin/_flow_factory_launch.py) and the rule
# of bin/_flow_attribution.py: the Claude Code footer as the whole line and
# a line that is only a session URL are attribution lines; a sentence that
# names Claude Code is not (MP-OUT3's MP_PLAIN holds such sentences). The
# expected stdout is written by hand: the title printed after
# PR_FACTORY_OUT_ATTRIBUTION_LINE=, then the refusal attribution_line.
e2e_describe "job 7's clone in a valid worker context, an ordinary body that closes the issue; titles (a) 'Generated with Claude Code', (b) 'https://claude.ai/code/session_x', each refused with no out/pr.md; (c) 'Make the Claude Code footer optional' written; the launcher's check_pr_md on the same three titles refuses (a) and (b) as attribution and accepts (c)"
mp_seed
MP_BODY="$E2E_DIR/body.md"
printf '## Summary\n\nAdds the x switch.\n\nCloses #7\n' > "$MP_BODY"
MP_TITLES=('Generated with Claude Code' 'https://claude.ai/code/session_x' 'Make the Claude Code footer optional')
for MP_I in 0 1; do
  printf 'earlier\n' > "$MP_IO/out/pr.md"
  mp_out_block PR_TITLE="${MP_TITLES[$MP_I]}" PR_BODY_FILE="$MP_BODY"
  e2e_expect_equal "1|FACTORY_MODE=on
PR_FACTORY_OUT_ATTRIBUTION_LINE=${MP_TITLES[$MP_I]}
PR_FACTORY_OUT_REFUSED=attribution_line" "$E2E_RC|$E2E_OUT" "(title ${MP_TITLES[$MP_I]}) exit status and stdout"
  e2e_expect_equal no "$([ -e "$MP_IO/out/pr.md" ] && echo yes || echo no)" "(title ${MP_TITLES[$MP_I]}) out/pr.md exists after the refusal"
done
mp_out_block PR_TITLE="${MP_TITLES[2]}" PR_BODY_FILE="$MP_BODY"
e2e_expect_equal "0|FACTORY_MODE=on
PR_FACTORY_OUT=out/pr.md" "$E2E_RC|$E2E_OUT" "(title ${MP_TITLES[2]}) exit status and stdout"
fe_py "import json, os
import _flow_factory as p0
import _flow_factory_jobs as jobs
import _flow_factory_launch as fl
F = '$MP_F'
P = jobs.Paths('$(mp_phys "$E2E_REPO")', F, '$E2E_ACTIVE_PLUGIN')
job = json.load(open(os.path.join(F, 'jobs', 'issue-7', 'job.json'), encoding='utf-8'))
out = []
for t in ('${MP_TITLES[0]}', '${MP_TITLES[1]}', '${MP_TITLES[2]}'):
    path = os.path.join('$E2E_DIR', 'pr-title.md')
    with open(path, 'w', encoding='utf-8') as f:
        f.write('<!-- factory-pr job=issue-7-j1 -->\n# ' + t + '\n\nCloses #7\n')
    try:
        fl.check_pr_md(P, job, 'issue-7-j1-open_pr-1', path)
        out.append('ok')
    except p0.Refused as e:
        out.append(str(e))
print('|'.join(out))"
e2e_expect_equal "pr_md_invalid attribution|pr_md_invalid attribution|ok" "$E2E_OUT" "the launcher's check_pr_md on the three titles ($E2E_ERR)"
fi

# ---------------------------------------------------------------- MP-SCAN1
if mp_run MP-SCAN1; then
_flow_test_begin "pr.md's steps 9, 10, 11, 12 and 13, Phase 3 and Phase 4 steps 1-6 each carry their factory-mode sentence (MP-SCAN1)"
e2e_new mp-scan1-prose
# Source: design factory_mode_in_commands "pr.md" (Phase 3, Phase 4 steps 1-6
# and step 11 skipped; 7a kept; steps 9-10 write out/pr.md and stop); plan
# W4-2 (no commit-journal-churn.sh, no push, no gh pr create, no step 12,
# end the command); plan section 3 rows 8, 10 and 17; plan Wave 4 common
# text (one prose line per model-run step: "In factory mode
# (`FACTORY_MODE=on` above): ...").
e2e_describe "the text of each step of $MP_PR_MD, cut from its number to the next step's"
# mp_step <from regex> <to regex> — the lines from the first match of <from>
# up to the line before <to>.
# The two regexes reach awk through the environment: -v would read their
# backslashes as escapes.
mp_step() { MP_A="$1" MP_B="$2" awk '$0 ~ ENVIRON["MP_A"] { on = 1 } on && $0 ~ ENVIRON["MP_B"] && !($0 ~ ENVIRON["MP_A"]) { exit } on' "$E2E_PLUGIN_DIR/$MP_PR_MD"; }
# mp_sentence <text> — its factory-mode sentence (the line holding it).
mp_sentence() { printf '%s\n' "$1" | grep -F 'In factory mode (`FACTORY_MODE=on`'; }
mp_want() {
  local where="$1" text="$2" s w
  shift 2
  s=$(mp_sentence "$text")
  printf '%s factory-mode sentence:\n%s\n' "$where" "$s" | _e2e_art
  e2e_expect_equal 1 "$(printf '%s' "$s" | grep -c .)" "$where carries one factory-mode sentence"
  for w in "$@"; do
    e2e_expect_equal yes "$(mp_has "$s" "$w")" "$where's factory-mode sentence names: $w"
  done
}
mp_want "step 9" "$(mp_step '^9\. \*\*Push' '^10\. ')" PR_FACTORY_OUT out/pr.md commit-journal-churn.sh 'git push' 'end the command'
mp_want "step 10" "$(mp_step '^10\. \*\*Create PR' '^11\. ')" 'gh pr create' out/pr.md 'not run'
mp_want "step 11" "$(mp_step '^11\. \*\*Suggest' '^12\. ')" 'not run'
mp_want "step 12" "$(mp_step '^12\. \*\*Verify' '^13\. ')" 'not run' 'gh pr view'
mp_want "step 13" "$(mp_step '^13\. \*\*Manifest' '^## Final reply')" 'not run'
mp_want "Phase 3" "$(mp_step '^## Phase 3' '^## Phase 4')" 'Phase 3'
mp_want "Phase 4 steps 1-6" "$(mp_step '^## Phase 4' '^1\. \*\*Synthesize')" 'steps 1-6' '7a'
mp_want "step 8" "$(mp_step '^8\. \*\*Generate PR body' '^9\. ')" PR_DECISIONS 'git fetch origin'
# The push and create fences are at column 0, so e2e_fence (and a test)
# reaches them; their text is the base commit's.
e2e_expect_equal "git push -u origin HEAD" "$(e2e_fence "$E2E_PLUGIN_DIR/$MP_PR_MD" 'git push -u origin HEAD')" "the push fence at column 0"
e2e_expect_equal 'gh pr create --title "$TITLE" --body "$BODY"' "$(e2e_fence "$E2E_PLUGIN_DIR/$MP_PR_MD" 'gh pr create')" "the create fence at column 0"
fi

# ---------------------------------------------------------------- MP-EXC1
if mp_run MP-EXC1; then
_flow_test_begin "pr.md Phase 1 in a worker reads the review exceptions at origin/<default> from git, with no gh api commits call; with no worker variable it still resolves the ref on GitHub (MP-EXC1, D-24)"
fe_new mp-exc1-pr-exceptions
# Source: design-step D-24 (a worker's gh reads are repo view, issue view
# --json state, pr list --head, auth status and api user; a commits read is
# not one of them, and the P1 stand-in does not answer it);
# bin/flow-review-exceptions.sh's header (--base-oid with --base-ref reads
# the file at that commit with git and keeps the default-branch check);
# review.md's factory branch, which passes the same two flags. The expected
# row is the one written below, on origin/main only.
e2e_describe "job 7's clone in a valid worker context; origin/main moved to a commit that adds .flow/review-exceptions.md with one row, the feature branch without it; gh answers repo view (flow-e2e/scratch, default branch main); Phase 1 of $MP_PR_MD from the clone (a) with the eight variables, (b) with none"
mp_seed
MP_EXC_ROW='| no-trailing-newline-check | src/** | the generator owns newlines | PR #3 |'
mp_git "$MP_WT" checkout -q -b mp-base origin/main
mkdir -p "$MP_WT/.flow"
printf '| Rule | Scope (path glob) | Why | Source |\n|---|---|---|---|\n%s\n' "$MP_EXC_ROW" > "$MP_WT/.flow/review-exceptions.md"
mp_git "$MP_WT" add -f .flow/review-exceptions.md
mp_git "$MP_WT" commit -q -m "exceptions on the base"
MP_BASE_OID=$(mp_git "$MP_WT" rev-parse HEAD)
mp_git "$MP_WT" update-ref refs/remotes/origin/main "$MP_BASE_OID"
mp_git "$MP_WT" checkout -q feature/issue-7-x-2
mp_git "$MP_WT" branch -q -D mp-base
fe_mask_text "$MP_BASE_OID" "<origin/main>"
printf 'origin/main: a commit adding .flow/review-exceptions.md with the row %s\n' "$MP_EXC_ROW" | _e2e_art
printf '%s\n' "flow-e2e/scratch" > "$E2E_BIN/fe-gh/repo_view_--json_nameWithOwner_--jq_.nameWithOwner.json"
printf '%s\n' "main" > "$E2E_BIN/fe-gh/repo_view_--json_defaultBranchRef_--jq_.defaultBranchRef.name.json"
printf '%s\n' "main" > "$E2E_BIN/fe-gh/repo_view_flow-e2e_scratch_--json_defaultBranchRef_--jq_.defaultBranchRef.name.json"
# mp_exc_section — the Review Exceptions section of stdout, without its heading.
mp_exc_section() { printf '%s\n' "$E2E_OUT" | awk '/^### /{ on = ($0 == "### Review Exceptions"); next } on && NF'; }

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "${MP_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "a: factory mode")
e2e_expect_equal 0 "$E2E_RC" "(a) exit status"
e2e_expect_line "FACTORY_MODE=on"
MP_EXC=$(mp_exc_section)
printf 'Review Exceptions section (a):\n%s\n' "$MP_EXC" | _e2e_art
e2e_expect_equal "EXCEPTIONS_REF=$MP_BASE_OID|STATE=ok|EXCEPTION=no-trailing-newline-check|src/**|the generator owns newlines|PR #3" \
  "$(printf '%s\n' "$MP_EXC" | grep -E '^(EXCEPTIONS_REF|STATE|EXCEPTION)=' | tr '\n' '|' | sed 's/|$//')" \
  "(a) the Review Exceptions section: read at origin/main, the row written there"
e2e_expect_equal "" "$(printf '%s\n' "$MP_LOG" | grep -E '^api .*/commits/')" "(a) gh api commits calls"
e2e_expect_equal yes "$(mp_has "$MP_LOG" 'repo view flow-e2e/scratch --json defaultBranchRef')" "(a) the helper's default-branch check (gh repo view) is kept"

mp_gh_reset
mp_in "$MP_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MP_PR_MD" '### Branch Context'
MP_LOG=$(mp_gh_log "b: no worker variable")
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_MODE=')" "(b) FACTORY_MODE= lines"
e2e_expect_equal yes "$(mp_has "$MP_LOG" 'api repos/flow-e2e/scratch/commits/main')" "(b) the ordinary path resolves the default branch with gh api commits (control)"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_mp_unknown=""
for _mp_id in ${MP_ONLY:-}; do
  case "$_mp_ran" in *" $_mp_id "*) ;; *) _mp_unknown="$_mp_unknown $_mp_id" ;; esac
done
if [ -n "$_mp_unknown" ]; then
  _flow_test_begin "MP_ONLY names only scenarios of this file"
  e2e_new mp-only-unknown-id
  e2e_describe "MP_ONLY='${MP_ONLY}' names ids that are not scenarios of this file:$_mp_unknown"
  for _mp_id in $_mp_unknown; do
    _e2e_result fail "MP_ONLY names $_mp_id, which is not a scenario of this file"
  done
fi
