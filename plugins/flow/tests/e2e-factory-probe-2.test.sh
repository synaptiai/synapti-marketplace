# shellcheck shell=bash
# flow-test: own-part
# The factory probe command, part 2 of 4: the GitHub write group, the probe
# record's checks, and the interactive group up to P14 and P9's executor
# part.
# The scenarios were moved here unchanged from e2e-factory-probe.test.sh,
# so that each file fits a Linux CI part of its own; the helpers the
# files share are in tests/lib/factory-probe-e2e.sh.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The factory test helpers: the masks that keep each artifact the same from
# run to run (fe_mask_text, fe_mask_back, fe_mask_output, fe_mask_random), and
# fe_bg, fe_py and fe_person_terminal for the scenarios near the end, which
# start background holders and a terminal. The scenarios still start with
# this file's own helpers.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The helpers the probe files share (the scenario setups, the record
# readers, the scratch-factory drivers) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-probe-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-probe-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# _fp_env_scenario <name> <description> [stub config] — a runner scenario with
# a journal approving the fixture sandbox, the security stand-in holding a
# fake token, a local bare origin, and a stub API server answering with the
# config (default: the GET succeeds and every write gets 403).
_fp_env_scenario() {
  _fp_runner_scenario "$1" "$2"
  _fp_journal "$FP_SANDBOX"
  cp "$FP_FIXTURES/bin/security" "$E2E_BIN/"
  printf '%s\n' "$FP_KEYCHAIN_VALUE" > "$E2E_BIN/security-token"
  # P3 reads the Keychain item the user setting names (plan 1c B9).
  e2e_user_settings '{"flow": {"factory": {"worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
  (
    _e2e_git_env
    cd "$E2E_DIR" && git init -q --bare origin.git || exit 1
    cd "$E2E_REPO" && git remote add origin "$E2E_DIR/origin.git" && git push -q origin HEAD:refs/heads/main
  ) || _flow_assert_fail "$E2E_NAME: could not give the scratch repository an origin"
  e2e_stub_start api "${3:-$FP_API_403}"
  FP_HEAD_BEFORE=$(cd "$E2E_REPO" && command git rev-parse HEAD)
  FP_CONFIG_BEFORE=$(cksum < "$E2E_REPO/.git/config")
  fe_mask_text "$FP_HEAD_BEFORE" '<scratch HEAD>'
  fe_mask_text "$FP_CONFIG_BEFORE" '<checksum> <size>'
}

# The GitHub write group, `probe --github-write --sandbox <owner/repo>`: P3's
# push and draft pull request on the sandbox, and P6 on that pull request.
# gh is tests/fixtures/factory/github/gh, a stand-in that keeps what is posted
# to it and exits 99 on any call it does not know; the scratch HOME's git
# config rewrites the sandbox's GitHub address to a local bare repository and
# refuses the network transports, so nothing can leave the machine.
#
# Ways it can be wrong, written down before the checks:
#   G1 a sandbox other than the one the decision journal approves is written
#      to, or gh runs before the name is compared (a refusal with calls in
#      the gh log)
#   G2 the approval is read from anywhere but the sandbox: line under
#      ## Phase 0 decisions, or a name that only starts with the approved one
#      passes
#   G3 a sandbox gh repo view cannot find is written to
#   G4 P6 is go although COMMENT failed, or its association is outside
#      /flow:merge's default trust list; a COMMENT refusal is recorded without
#      the issue-comment fallback
#   G5 an APPROVE or REQUEST_CHANGES on one's own PR that GitHub allows is
#      not flagged
#   G6 a posted marker that the lookup cannot find again passes
#   G7 a GitHub write goes to another repository, or a write is missing from
#      the record
#   G8 P3's sandbox writes run although gh is not signed in, or although the
#      environment group recorded gh auth status no-go
#   G9 the GitHub write run drops P3's environment parts, or an environment
#      run drops P3's sandbox parts and writes
#   G10 whether ready or --undo started or cancelled CI decides P6's result
#   G11 P6 is recorded deferred (it has no stand-in), or the marker part
#      still defers /flow:merge's reading of the engine's markers to phase
#      1f instead of the merge_reads_marker part checking it (#359
#      design-step F-20)
#   G12 any 422 to APPROVE or REQUEST_CHANGES counts as GitHub's refusal of a
#      review of one's own pull request, or GitHub's errors are not kept
#   G13 a push or draft pull request the probe's own shim refuses is recorded
#      no-go, as if GitHub or the sandbox had refused it, or the refusal's
#      text is lost
#   G14 a P6 review, comment, list call or gh pr ready, or the sandbox push,
#      that got no answer, or a list call that failed, is recorded no-go with
#      a fallback, as if GitHub had refused it
#   G15 a sandbox push that reaches the sandbox but whose answer comes after
#      its time limit is recorded no-go, and the draft pull request part says
#      no branch was pushed, although the sandbox holds the commit
#   G16 a gh repo view that got no answer is refused as sandbox_not_found,
#      saying the approved sandbox does not exist
#   G17 a call that got no answer is followed by a reason that says what it
#      would have made was not made: P6 not run because the draft pull request
#      "was not opened" after gh pr create got no answer, or the association
#      part saying "no review was posted" after the COMMENT review got none
#   G18 a sandbox push that exited non-zero is recorded not_run when the git
#      ls-remote after it gets no answer, which hides a refusal that was seen;
#      or its no-go says the sandbox does not hold the commit, which nothing
#      showed

FP_GW_SANDBOX="probe-fixture/sandbox"

# _fp_gw_scenario <name> <description> [gh stand-in config] — a runner
# scenario with the sandbox gh stand-in, a journal approving the fixture
# sandbox, and a local bare repository holding main where the sandbox's
# address leads.
_fp_gw_scenario() {
  local cfg='{}'
  [ $# -ge 3 ] && cfg=$3
  _fp_runner_scenario "$1" "$2"
  cp "$FP_FIXTURES/github/gh" "$FP_FIXTURES/github/gh_sandbox.py" "$E2E_BIN/"
  printf '%s\n' "$cfg" > "$E2E_BIN/gh-config.json"
  printf 'gh stand-in config: %s\n' "$cfg" | _e2e_art
  _fp_journal "$FP_GW_SANDBOX"
  (
    _e2e_git_env
    cd "$E2E_DIR" && git init -q --bare sandbox.git && git init -q seed || exit 1
    cd seed && git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m seed \
      && git push -q ../sandbox.git HEAD:refs/heads/main
  ) || _flow_assert_fail "$E2E_NAME: could not create the sandbox's bare repository"
  printf '[url "%s"]\n\tinsteadOf = https://github.com/%s.git\n[protocol "https"]\n\tallow = never\n[protocol "ssh"]\n\tallow = never\n[protocol "git"]\n\tallow = never\n' \
    "$E2E_DIR/sandbox.git" "$FP_GW_SANDBOX" > "$E2E_HOME/.gitconfig"
}

_fp_gh_calls() {   # how many calls reached the gh stand-in
  if [ -f "$E2E_BIN/gh-calls.jsonl" ]; then wc -l < "$E2E_BIN/gh-calls.jsonl" | tr -d ' '; else printf '0'; fi
}

_fp_probe_branches() {   # the probe branches the sandbox's bare repository holds
  (cd "$E2E_DIR/sandbox.git" && command git for-each-ref --format='%(refname:short)' 'refs/heads/flow-factory-probe-*' | wc -l | tr -d ' ')
}

_fp_parts() {   # <probe id> — {part: result} of a recorded probe
  _fp_get "$E2E_REPO/$FP_REC" "{k: v['result'] for k, v in sorted(d['probes']['$1']['parts'].items())}"
}

_flow_test_begin "github write: a sandbox other than the approved one is refused before gh runs (G1)"
_fp_gw_scenario fp-gw-other "the journal approves probe-fixture/sandbox and the call names someone/else: refused with exit 5, naming the approved sandbox, no gh call and no record"
_fp_gw_run someone/else
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_approved"
e2e_expect_out "approved: probe-fixture/sandbox"
e2e_expect_equal "0" "$(_fp_gh_calls)" "calls that reached gh"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"

_flow_test_begin "github write: a name that only starts with the approved one is refused (G2)"
_fp_gw_scenario fp-gw-suffix "the call names probe-fixture/sandbox2: refused, no gh call"
_fp_gw_run probe-fixture/sandbox2
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_approved"
e2e_expect_equal "0" "$(_fp_gh_calls)" "calls that reached gh"

_flow_test_begin "github write: a sandbox line outside ## Phase 0 decisions approves nothing (G2)"
_fp_gw_scenario fp-gw-outside "the decisions section approves no sandbox and the specification above it names someone/else: a call naming someone/else is refused"
_fp_journal ""
_fp_gw_run someone/else
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_approved"
e2e_expect_out "no sandbox: line"
e2e_expect_equal "0" "$(_fp_gh_calls)" "calls that reached gh"

_flow_test_begin "github write: no decision journal approves nothing (G2)"
_fp_gw_scenario fp-gw-nojournal "the journal file is missing: refused as a repository this epic's probe does not record for, no gh call"
rm -f "$E2E_REPO/.decisions/issue-353.md"
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=not_this_epic"
e2e_expect_equal "0" "$(_fp_gh_calls)" "calls that reached gh"

_flow_test_begin "github write: an approved sandbox gh repo view cannot find is refused (G3)"
_fp_gw_scenario fp-gw-notfound "gh repo view fails for the approved sandbox: refused with sandbox_not_found after that one call, and nothing is written" '{"repo_view_fails": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_found"
e2e_expect_equal "1" "$(_fp_gh_calls)" "calls that reached gh"
e2e_expect_equal '["repo", "view", "probe-fixture/sandbox"]' "$(head -1 "$E2E_BIN/gh-calls.jsonl" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)[:3]))')" "the one call"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"

_flow_test_begin "github write: P3 pushes and opens a draft PR, and P6 is go with writes only to the sandbox (G4, G7, G10, G11)"
_fp_gw_scenario fp-gw-go "the stand-in answers COMMENT with review id 1 as OWNER and refuses APPROVE and REQUEST_CHANGES with 422; ready starts a run and --undo cancels it: P3's sandbox parts are go, P6 is go, every write names the sandbox" \
  '{"ready_starts_run": true, "undo_cancels": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PROBE_GITHUB_WRITE="
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
e2e_expect_equal '{"approve_refused": "go", "comment_review": "go", "marker_lookup": "go", "merge_reads_marker": "go", "ready_undo": "go", "request_changes_refused": "go", "review_association": "go"}' "$(_fp_parts P6)" "every P6 part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "review id 1" in d["probes"]["P6"]["parts"]["comment_review"]["reason"] else d["probes"]["P6"]["parts"]["comment_review"]["reason"]')" "the COMMENT part names the review id"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "OWNER" in d["probes"]["P6"]["parts"]["review_association"]["reason"] else d["probes"]["P6"]["parts"]["review_association"]["reason"]')" "the association part names OWNER"
e2e_expect_equal "absent go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P6"]["parts"]["marker_lookup"].get("deferred_to", "absent"), d["probes"]["P6"]["parts"].get("merge_reads_marker", {}).get("result"))')" "the marker part defers nothing, and merge_reads_marker checks /flow:merge's reading of the markers"
e2e_expect_equal "false absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (str(d["probes"]["P6"]["stand_in"]).lower(), d["probes"]["P6"].get("deferred_to", "absent"))')" "P6 stand_in and probe deferred_to"
e2e_expect_equal "github_write" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["group"]')" "P6 group"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if {w["call"] for w in d["probes"]["P6"]["github_writes"]} >= {"POST repos/probe-fixture/sandbox/pulls/7/reviews", "POST repos/probe-fixture/sandbox/issues/7/comments", "gh pr ready"} else d["probes"]["P6"]["github_writes"]')" "P6's writes: the reviews, the marker comment and gh pr ready"
e2e_expect_equal '{"environment_checks": "not_run", "sandbox_draft_pr": "go", "sandbox_push": "go"}' "$(_fp_parts P3)" "P3 parts with no environment run"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result while its environment checks have not run"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if [w["call"].split(" ")[:2] for w in d["probes"]["P3"]["github_writes"]] == [["git", "push"], ["gh", "pr"]] else d["probes"]["P3"]["github_writes"]')" "P3's writes: the push, then gh pr create"
e2e_expect_equal "probe-fixture/sandbox" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(sorted({w["repo"] for p in d["probes"].values() for w in p["github_writes"]}))')" "the repositories written to"
e2e_expect_equal "1" "$(_fp_probe_branches)" "probe branches in the sandbox"
e2e_expect_equal "" "$(cat "$E2E_BIN/gh-unhandled.log" 2>/dev/null)" "calls the gh stand-in did not know"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_expect_equal "probe-fixture/sandbox" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["github_write"]["keyed_on"]["sandbox"]')" "keyed_on sandbox"
e2e_expect_equal "gh version 2.80.0 (2026-10-01)" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["github_write"]["keyed_on"]["gh_version"]')" "keyed_on gh_version"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["evidence"]')/facts.json"
e2e_expect_equal "[9000] [9000]" "$(_fp_get "$FP_FACTS" '"%s %s" % (d["ci"]["started_by_ready"], d["ci"]["cancelled_by_undo"])')" "CI started by ready and cancelled by --undo, as facts"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions --writes-only-to "$FP_GW_SANDBOX"
e2e_expect_no_out "write_outside_sandbox"
e2e_expect_no_out "stand_in_go"
e2e_expect_no_out "parts_mismatch"
e2e_expect_no_out "deferred_without_phase"
e2e_expect_no_out "not_run_without_reason"

_flow_test_begin "github write: a COMMENT refused with 422 makes P6 no-go with the issue-comment fallback (G4)"
_fp_gw_scenario fp-gw-comment-422 "the stand-in answers COMMENT with 422: P6 is no-go, its fallback moves markers to issue comments, and the association part is not run" '{"status_COMMENT": 422}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
e2e_expect_equal "no-go not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P6"]["parts"]["comment_review"]["result"], d["probes"]["P6"]["parts"]["review_association"]["result"])')" "COMMENT and association parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "markers move to issue comments; /flow:merge will not see them" in d["probes"]["P6"].get("fallback", "") else d["probes"]["P6"]')" "P6 fallback"
e2e_expect_equal "" "$(cat "$E2E_BIN/gh-unhandled.log" 2>/dev/null)" "calls the gh stand-in did not know"

_flow_test_begin "github write: an association outside the default trust list makes P6 no-go (G4)"
_fp_gw_scenario fp-gw-assoc "the review is posted as CONTRIBUTOR, which /flow:merge's default trust list leaves out: the association part and P6 are no-go" '{"association": "CONTRIBUTOR"}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P6"]["parts"]["comment_review"]["result"], d["probes"]["P6"]["parts"]["review_association"]["result"])')" "COMMENT and association parts"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "CONTRIBUTOR" in d["probes"]["P6"]["parts"]["review_association"]["reason"] else d["probes"]["P6"]["parts"]["review_association"]["reason"]')" "the reason names the association"

_flow_test_begin "github write: an APPROVE GitHub allows on one's own PR is flagged (G5)"
_fp_gw_scenario fp-gw-approve "the stand-in accepts APPROVE: that part is no-go and the fallback keeps the rework departure" '{"status_APPROVE": 200}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "no-go go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P6"]["parts"]["approve_refused"]["result"], d["probes"]["P6"]["parts"]["request_changes_refused"]["result"])')" "APPROVE and REQUEST_CHANGES parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "rework departure is still kept" in d["probes"]["P6"].get("fallback", "") else d["probes"]["P6"]')" "P6 fallback"

# GitHub refuses a review of one's own pull request with 422. A 403 says the
# token could not post a review at all, which shows nothing about that rule.
_flow_test_begin "github write: an APPROVE answered 403 is not taken for GitHub's own-PR refusal (G5)"
_fp_gw_scenario fp-gw-approve-403 "the stand-in answers APPROVE with 403 and REQUEST_CHANGES with 422: the APPROVE part is not_run naming 403, the REQUEST_CHANGES part is go, P6 is not go, and the facts keep GitHub's message" \
  '{"status_APPROVE": 403, "message_APPROVE": "Resource not accessible by integration"}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P6"]["parts"]["approve_refused"]["result"], d["probes"]["P6"]["parts"]["request_changes_refused"]["result"])')" "APPROVE and REQUEST_CHANGES parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "403" in d["probes"]["P6"]["parts"]["approve_refused"]["reason"] else d["probes"]["P6"]["parts"]["approve_refused"]["reason"]')" "the APPROVE part names 403"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["evidence"]')/facts.json"
e2e_expect_equal "403 Resource not accessible by integration|422 Unprocessable Entity" "$(_fp_get "$FP_FACTS" '"%s %s|%s %s" % (d["approve"]["status"], d["approve"]["message"], d["request_changes"]["status"], d["request_changes"]["message"])')" "each answer's status and message, as facts"

# GitHub refuses a review of one's own pull request with 422 and an errors
# entry saying so. A 422 for another reason shows nothing about that rule.
# _fp_p6_errors <name> <description> <gh stand-in config> <APPROVE part>
# <REQUEST_CHANGES part> (G12)
_fp_p6_errors() {
  _fp_gw_scenario "$1" "$2" "$3"
  _fp_gw_run "$FP_GW_SANDBOX"
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  e2e_expect_equal "$4 $5" "$(_fp_get "$E2E_REPO/$FP_REC" \
    '"%s %s" % tuple(d["probes"]["P6"]["parts"][k]["result"]
                     for k in ("approve_refused", "request_changes_refused"))')" \
    "APPROVE and REQUEST_CHANGES parts"
  FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["evidence"]')/facts.json"
}

_flow_test_begin "github write: only GitHub's own-pull-request refusal counts as one (G12)"
FP_D="APPROVE is refused with 422 for a closed pull request, and REQUEST_CHANGES with 422 and APPROVE's own-PR"
FP_D+=" text: both parts are not_run with GitHub's text, and the facts keep the errors"
_fp_p6_errors fp-gw-p6-other "$FP_D" \
  '{"errors_APPROVE": ["Pull request is closed"], "errors_REQUEST_CHANGES": ["Can not approve your own pull request"]}' \
  not_run not_run
e2e_expect_equal "yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join("yes" if t in d["probes"]["P6"]["parts"][k]["reason"]
  else d["probes"]["P6"]["parts"][k]["reason"] for k, t in (("approve_refused", "Pull request is closed"),
  ("request_changes_refused", "Can not approve your own pull request")))')" "each reason gives GitHub's text"
e2e_expect_equal '["Pull request is closed"]' "$(_fp_get "$FP_FACTS" 'd["approve"]["errors"]')" \
  "APPROVE's errors, as facts"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
FP_D="APPROVE is refused with 422 and no errors list; REQUEST_CHANGES's errors are objects whose message, in"
FP_D+=" lower case, is GitHub's own-PR text: APPROVE is not_run, REQUEST_CHANGES is go"
FP_CFG='{"errors_APPROVE": null, "errors_REQUEST_CHANGES": [{"resource": "PullRequestReview", "code": "custom",'
FP_CFG+=' "message": "can not request changes on your own pull request"}]}'
_fp_p6_errors fp-gw-p6-noerrors "$FP_D" "$FP_CFG" not_run go
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda r: "yes" if "Unprocessable Entity" in r else r)(
  d["probes"]["P6"]["parts"]["approve_refused"]["reason"])')" "the APPROVE reason gives GitHub's message"
FP_D="both events are refused with GitHub's own-PR texts: both parts are go and the facts keep the errors"
_fp_p6_errors fp-gw-p6-own "$FP_D" '{}' go go
e2e_expect_equal '["Can not request changes on your own pull request"]' \
  "$(_fp_get "$FP_FACTS" 'd["request_changes"]["errors"]')" "REQUEST_CHANGES's errors, as facts"
e2e_expect_equal "gh version 2.80.0 (2026-10-01)" "$(_fp_get "$E2E_REPO/$FP_REC" \
  'd["probes"]["P3"]["parts"]["sandbox_push"]["keyed_on"]["gh_version"]')" \
  "the gh version the sandbox part was recorded under (R6)"

_flow_test_begin "github write: a marker the lookup cannot find again is no-go (G6)"
_fp_gw_scenario fp-gw-lookup "the stand-in lists no reviews or comments: the marker part is no-go and the fallback looks for the effect itself" '{"lookup_loses": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["parts"]["marker_lookup"]["result"]')" "marker part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "effect itself" in d["probes"]["P6"].get("fallback", "") else d["probes"]["P6"]')" "P6 fallback"

_flow_test_begin "github write: a failing gh pr ready is no-go, and CI never decides (G10)"
_fp_gw_scenario fp-gw-ready "gh pr ready exits 1: the ready part is no-go with its reason" '{"ready_fails": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["parts"]["ready_undo"]["result"]')" "ready part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if d["probes"]["P6"].get("fallback") else d["probes"]["P6"]')" "P6 names a fallback"

_flow_test_begin "github write: with gh not signed in nothing is written (G8)"
_fp_gw_scenario fp-gw-noauth "gh auth status exits 1: the sandbox parts and P6 are not run, no branch is pushed, and no write is recorded" '{"auth_fails": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["parts"]["sandbox_push"]["result"], d["probes"]["P3"]["parts"]["sandbox_draft_pr"]["result"])')" "sandbox parts"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["result"]')" "P6 result"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"
e2e_expect_equal "[] []" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["github_writes"], d["probes"]["P6"]["github_writes"])')" "github_writes"
e2e_expect_equal "repo view|auth status" "$(python3 -c 'import json,sys; print("|".join(" ".join(json.loads(l)[:2]) for l in open(sys.argv[1])))' "$E2E_BIN/gh-calls.jsonl")" "the gh calls made"

# The main checkout's origin is an ssh address, so the sandbox is pushed to
# over ssh, and the user's git config sets core.sshCommand: the shim cannot
# tell where that push goes, so it refuses it. The scratch HOME's config
# leads the sandbox's ssh address to the local bare repository, so the fetch
# before the push still works.
_flow_test_begin "github write: a sandbox push the probe's own shim refuses is not run, never no-go (G13)"
FP_D="core.sshCommand in the user's git config makes the shim refuse the ssh push to the sandbox: sandbox_push is"
FP_D+=" not_run with the shim's refusal as its reason, the draft pull request and P6 are not run, P3 has no"
FP_D+=" fallback, no branch reaches the sandbox, and the refused write is listed"
_fp_gw_scenario fp-gw-shim-refused "$FP_D"
(
  _e2e_git_env
  cd "$E2E_REPO" && git remote add origin git@github.com:probe-fixture/main-checkout.git
) || _flow_assert_fail "$E2E_NAME: could not give the main checkout an ssh origin"
printf '[url "%s"]\n\tinsteadOf = git@github.com:%s.git\n[core]\n\tsshCommand = ssh\n' \
  "$E2E_DIR/sandbox.git" "$FP_GW_SANDBOX" >> "$E2E_HOME/.gitconfig"
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"environment_checks": "not_run", "sandbox_draft_pr": "not_run", "sandbox_push": "not_run"}' \
  "$(_fp_parts P3)" "P3 parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda r: "yes" if r.startswith(
  "flow factory probe: refused git push -q git@github.com:probe-fixture/sandbox.git HEAD:refs/heads/flow-factory-probe-")
  and "(writes to unresolved/unresolved)" in r else r)(d["probes"]["P3"]["parts"]["sandbox_push"]["reason"])')" \
  "sandbox_push's reason is the shim's refusal"
e2e_expect_equal "not_run absent not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P3"]["result"],
  d["probes"]["P3"].get("fallback") or "absent", d["probes"]["P6"]["result"])')" "P3 result, P3 fallback and P6 result"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"
e2e_expect_equal "unresolved/unresolved git push True" "$(_fp_get "$E2E_REPO/$FP_REC" '" | ".join("%s %s %s" % (
  w["repo"], " ".join(w["call"].split(" ")[:2]), w.get("refused")) for w in d["probes"]["P3"]["github_writes"])')" \
  "P3's writes: the refused push alone"
e2e_expect_equal "repo view|auth status" "$(python3 -c 'import json,sys
print("|".join(" ".join(json.loads(l)[:2]) for l in open(sys.argv[1])))' "$E2E_BIN/gh-calls.jsonl")" "the gh calls made"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --writes-only-to "$FP_GW_SANDBOX"
fe_mask_output 'flow-factory-probe-[0-9]{8}T[0-9]{6}Z-[0-9a-f]+' 'flow-factory-probe-<time>-<id>'
e2e_expect_out "PROBES_REFUSED_WRITE=P3 unresolved/unresolved git push -q git@github.com:probe-fixture/sandbox.git"
e2e_expect_no_out "write_outside_sandbox"

_flow_test_begin "github write: a recorded no-go gh auth status stops the writes, and the environment parts are kept (G8, G9)"
_fp_gw_scenario fp-gw-recorded-noauth "the record holds P3 from the environment group with gh auth status no-go: nothing is pushed, and that part is kept"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["probes"]["P3"].update(group="environment", result="no-go", fallback="add the missing variables through extraEnv", parts={"gh_auth_status": {"result": "no-go", "reason": "gh auth status exited 1"}, "signing": {"result": "go", "reason": "ok"}})'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal '{"gh_auth_status": "no-go", "sandbox_draft_pr": "not_run", "sandbox_push": "not_run", "signing": "go"}' "$(_fp_parts P3)" "P3 parts"
e2e_expect_equal "environment no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["group"], d["probes"]["P3"]["result"])')" "P3 group and result"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"

_flow_test_begin "github write: P3's environment parts are kept and decide its result with the sandbox parts (G9)"
_fp_gw_scenario fp-gw-keep-env "the record holds P3 from the environment group with every part go: the sandbox parts join them and P3 is go"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["probes"]["P3"].update(group="environment", parts={"gh_auth_status": {"result": "go", "reason": "ok"}, "worker_token": {"result": "go", "reason": "ok"}})'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal '{"gh_auth_status": "go", "sandbox_draft_pr": "go", "sandbox_push": "go", "worker_token": "go"}' "$(_fp_parts P3)" "P3 parts"
e2e_expect_equal "go environment" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["result"], d["probes"]["P3"]["group"])')" "P3 result and group"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions --writes-only-to "$FP_GW_SANDBOX"
e2e_expect_no_out "parts_mismatch"
e2e_expect_no_out "write_outside_sandbox"

_flow_test_begin "github write: a P6 or sandbox call that gets no answer, or a list call that fails, is not_run, never no-go (G14, G15)"
FP_D="the reviews, the marker comment and gh pr ready get no answer (each sleeps past --call-timeout-seconds 3):"
FP_D+=" P3's push and pull request are go, and each P6 part those calls decide is not_run, none no-go and no"
FP_D+=" fallback; then the lists the lookup reads fail with GitHub's 502: the marker part is not_run naming the list"
FP_D+=" call, and the facts keep gh's error; then git push gets no answer: P3's sandbox parts are not_run naming it,"
FP_D+=" and P6 is not run; nothing is charged; then git push reaches the sandbox and answers after the time limit:"
FP_D+=" the push part is go naming the late answer, and the pull request is opened"
_fp_gw_scenario fp-gw-no-answer "$FP_D" '{"no_answer": ["api --include --method POST", "pr ready"]}'
FP_UNSEEN='{pid: [k for k, v in sorted(d["probes"][pid].get("parts", {}).items()) if v["result"] == "no-go"]
  + (["fallback"] if d["probes"][pid].get("fallback") else []) for pid in ("P3", "P6")}'
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"approve_refused": "not_run", "comment_review": "not_run", "marker_lookup": "not_run", "merge_reads_marker": "not_run", "ready_undo": "not_run", "request_changes_refused": "not_run", "review_association": "not_run"}' \
  "$(_fp_parts P6)" "every P6 part"
e2e_expect_equal '{"environment_checks": "not_run", "sandbox_draft_pr": "go", "sandbox_push": "go"}' "$(_fp_parts P3)" \
  "P3 parts"
e2e_expect_equal '{"P3": [], "P6": []}' "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"
e2e_expect_equal "yes yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % tuple("yes" if t in p[k]["reason"]
  else p[k]["reason"] for k, t in (("comment_review", "no HTTP answer"), ("marker_lookup", "no HTTP answer"),
  ("ready_undo", "did not answer"))))(d["probes"]["P6"]["parts"])')" "what each part names as getting no answer"
e2e_describe "the lists the marker lookup reads fail with GitHub's 502"
printf '{"list_fails": true}\n' > "$E2E_BIN/gh-config.json"
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"],
  "yes" if "gh api repos/probe-fixture/sandbox/issues/7/comments?per_page=100 exited 1" in p["reason"]
  else p["reason"]))(d["probes"]["P6"]["parts"]["marker_lookup"])')" "the marker part names the failed list call"
e2e_expect_equal '{"P3": [], "P6": []}' "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P6"]["evidence"]')/facts.json"
e2e_expect_equal "gh: Bad Gateway (HTTP 502)" "$(_fp_get "$FP_FACTS" 'd["lookup_failures"][0]["error"]')" \
  "gh's error in the facts"
e2e_describe "git push to the sandbox gets no answer"
printf '{}\n' > "$E2E_BIN/gh-config.json"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'push\n' > "$E2E_BIN/git-no-answer"
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s %s" % (
  p["parts"]["sandbox_push"]["result"], "yes" if "did not answer" in p["parts"]["sandbox_push"]["reason"]
  else p["parts"]["sandbox_push"]["reason"], p["parts"]["sandbox_draft_pr"]["result"],
  d["probes"]["P6"]["result"]))(d["probes"]["P3"])')" "the push part, its reason, the pull request part and P6"
e2e_expect_equal '{"P3": [], "P6": []}' "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"
e2e_expect_equal "0" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
e2e_describe "git push reaches the sandbox, and its answer comes after the time limit (G15)"
rm "$E2E_BIN/git-no-answer"
printf 'push\n' > "$E2E_BIN/git-answer-late"
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go yes go" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (
  p["parts"]["sandbox_push"]["result"], "yes" if "did not answer" in p["parts"]["sandbox_push"]["reason"]
  and "the sandbox holds the commit" in p["parts"]["sandbox_push"]["reason"] else p["parts"]["sandbox_push"]["reason"],
  p["parts"]["sandbox_draft_pr"]["result"]))(d["probes"]["P3"])')" "the push part, its reason and the pull request part"
e2e_expect_equal '{"P3": [], "P6": []}' "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"

_flow_test_begin "github write: a sandbox push that exited non-zero is no-go although the ls-remote after it got no answer (G18)"
FP_D="git push to the sandbox exits 128, as for a token that may not push, and the git ls-remote after it gets no"
FP_D+=" answer (it sleeps past --call-timeout-seconds 3): sandbox_push is no-go naming the exit and the ls-remote"
FP_D+=" that did not answer, never not_run, and does not say the sandbox lacks the commit; P3 names its fallback,"
FP_D+=" and P6 is not run"
_fp_gw_scenario fp-gw-push-fails-unlisted "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'push\n' > "$E2E_BIN/git-fail"
printf 'ls-remote\n' > "$E2E_BIN/git-no-answer"
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes no" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (p["result"], "yes" if
  all(t in p["reason"] for t in ("exited 128", "ls-remote", "did not answer")) else p["reason"],
  "yes" if "does not hold" in p["reason"] else "no"))(d["probes"]["P3"]["parts"]["sandbox_push"])')" \
  "the push part, what its reason names, and whether it says the sandbox lacks the commit"
e2e_expect_equal "yes not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % ("yes" if d["probes"]["P3"].get("fallback")
  else "no", d["probes"]["P6"]["result"])')" "P3's fallback and P6's result"
e2e_expect_equal "0" "$(_fp_probe_branches)" "probe branches in the sandbox"

# G19-G21 A server error, a rate limit or a network failure is read as
# GitHub refusing the request: the part is no-go and brings a fallback that
# changes the design, although nothing about GitHub's rules was seen. Only a
# 4xx other than 429, or gh printing GitHub's refusal, is a no-go.
_flow_test_begin "github write: a COMMENT and a marker comment answered 5xx, and gh pr ready failing on the network, are not run, never no-go (G19)"
FP_D="the COMMENT review answers 502, the marker comment 503, and gh pr ready exits 1 printing a network error:"
FP_D+=" comment_review, marker_lookup and ready_undo are not_run, P6 is not no-go and names no fallback"
_fp_gw_scenario fp-gw-server-errors "$FP_D" \
  '{"status_COMMENT": 502, "status_comment": 503, "ready_fails": true, "ready_stderr": "error connecting to api.github.com"}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % tuple(
  d["probes"]["P6"]["parts"][k]["result"] for k in ("comment_review", "marker_lookup", "ready_undo"))')" \
  "comment_review, marker_lookup and ready_undo"
e2e_expect_equal "not no-go, no fallback" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s, %s" % (
  "no-go" if d["probes"]["P6"]["result"] == "no-go" else "not no-go",
  "a fallback" if d["probes"]["P6"].get("fallback") else "no fallback")')" "P6 result and fallback"

_flow_test_begin "github write: gh pr ready and --undo succeeding with the workflow runs unreadable is not run, never go (G20)"
_fp_gw_scenario fp-gw-runs-unreadable "the workflow runs GET fails with 502: ready_undo is not_run, naming that the CI effect was not seen, and every other P6 part is go" \
  '{"runs_fail": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"approve_refused": "go", "comment_review": "go", "marker_lookup": "go", "merge_reads_marker": "go", "ready_undo": "not_run", "request_changes_refused": "go", "review_association": "go"}' \
  "$(_fp_parts P6)" "every P6 part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '("yes" if "effect on CI was not seen" in
  d["probes"]["P6"]["parts"]["ready_undo"]["reason"] else d["probes"]["P6"]["parts"]["ready_undo"]["reason"])')" \
  "ready_undo's reason"

_flow_test_begin "github write: a push that exited 0 whose ls-remote failed is not run, never no-go (G21)"
FP_D="git push to the sandbox exits 0 and the git ls-remote that checks it exits 128: sandbox_push is not_run naming"
FP_D+=" the ls-remote, P3 names no fallback, and the draft pull request is not run"
_fp_gw_scenario fp-gw-listing-fails "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'ls-remote\n' > "$E2E_BIN/git-fail"
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes not_run no" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s %s" % (
  p["parts"]["sandbox_push"]["result"], "yes" if "ls-remote" in p["parts"]["sandbox_push"]["reason"]
  else p["parts"]["sandbox_push"]["reason"], p["parts"]["sandbox_draft_pr"]["result"],
  "yes" if p.get("fallback") else "no"))(d["probes"]["P3"])')" "the push part, its reason, the pull request part and P3's fallback"

FP_D="gh repo view of the approved sandbox gets no answer (it sleeps past --call-timeout-seconds 3): refused with"
FP_D+=" sandbox_unreachable naming the call that did not answer, never sandbox_not_found, and nothing is written"
_fp_gw_scenario fp-gw-view-no-answer "$FP_D" '{"no_answer": ["repo view"]}'
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "5" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "FACTORY_REFUSED=sandbox_unreachable (probe-fixture/sandbox: gh repo view did not answer (timed out after 3 s))"
e2e_expect_no_out "sandbox_not_found"
e2e_expect_equal "no 0" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no) $(_fp_probe_branches)" \
  "a record written, and probe branches in the sandbox"

_flow_test_begin "github write: a call that gets no answer is never followed by a reason saying what it would make was not made (G17)"
FP_D="gh pr create gets no answer (it sleeps past --call-timeout-seconds 3): sandbox_draft_pr is not_run naming it,"
FP_D+=" P6 is not run with a reason that says whether the pull request was opened is unknown, never that it was not"
FP_D+=" opened, and P3's facts say so; then only the COMMENT review gets no answer: the association part says"
FP_D+=" whether a review was posted is unknown, never that none was"
_fp_gw_scenario fp-gw-unknown-after "$FP_D" '{"no_answer": ["pr create"]}'
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["parts"]["sandbox_push"]["result"],
  d["probes"]["P3"]["parts"]["sandbox_draft_pr"]["result"])')" "the push and draft pull request parts"
e2e_expect_equal "not_run yes no" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (p["result"], "yes" if
  "gh pr create --draft did not answer" in p["reason"] and "unknown" in p["reason"] else p["reason"],
  "yes" if "was not opened" in p["reason"] else "no"))(d["probes"]["P6"])')" \
  "P6's result, what its reason names, and whether it says the pull request was not opened"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["evidence"]')/facts.json"
e2e_expect_equal "yes" "$(_fp_get "$FP_FACTS" '("yes" if "did not answer" in (d.get("pull_request_unknown") or "")
  else d)')" "P3's facts say whether the pull request was opened is unknown"
e2e_describe "only the COMMENT review gets no answer"
printf '%s\n' '{"no_answer": ["api --include --method POST repos/probe-fixture/sandbox/pulls/7/reviews -f event=COMMENT"]}' \
  > "$E2E_BIN/gh-config.json"
_fp_gw_run "$FP_GW_SANDBOX" --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes no" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (p["result"], "yes" if
  "unknown" in p["reason"] else p["reason"], "yes" if "no review was posted" in p["reason"]
  else "no"))(d["probes"]["P6"]["parts"]["review_association"])')" \
  "the association part, whether its reason says unknown, and whether it says no review was posted"

_flow_test_begin "environment: an environment run keeps P3's sandbox parts and writes (G9)"
_fp_env_scenario fp-env-keep-sandbox "the record holds P3's sandbox parts and writes from the GitHub write group: probe --environment --only P3 keeps both and drops the not-run environment placeholder"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["probes"]["P3"].update(group="github_write", result="not_run", parts={"environment_checks": {"result": "not_run", "reason": "not yet"}, "sandbox_push": {"result": "go", "reason": "pushed"}, "sandbox_draft_pr": {"result": "go", "reason": "opened"}}, github_writes=[{"repo": "probe-fixture/sandbox", "call": "git push -q https://github.com/probe-fixture/sandbox.git HEAD:refs/heads/flow-factory-probe-x"}, {"repo": "probe-fixture/sandbox", "call": "gh pr create"}]); del d["interpreter"]'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "go go absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P3"]["parts"]["sandbox_push"]["result"], d["probes"]["P3"]["parts"]["sandbox_draft_pr"]["result"], "present" if "environment_checks" in d["probes"]["P3"]["parts"] else "absent")')" "sandbox parts and the placeholder"
e2e_expect_equal "git push|gh pr" "$(_fp_get "$E2E_REPO/$FP_REC" '"|".join(" ".join(w["call"].split(" ")[:2]) for w in d["probes"]["P3"]["github_writes"])')" "P3's sandbox writes"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after

# _fp_p3_keep <name> <description> <env or placeholder> <blocked or raises> —
# P3 recorded with its sandbox parts and three sandbox writes (one of them,
# against the rules, to someone/else) and, with env, two environment parts.
# The seeded record names no interpreter, so the run records its own without
# the terminal a replacement needs (person_channels L19).
# Then probe --environment --only P3 does not finish P3's checks: the
# record's P11 is no-go, or the scratch push-source repository's git config
# cannot be read, so P3 stops part way (E16).
_fp_p3_keep() {
  _fp_env_scenario "$1" "$2"
  mkdir -p "$E2E_REPO/.flow/factory/evidence/P3-1"
  local group=github_write parts='"environment_checks": {"result": "not_run", "reason": "not yet"}' p11=''
  if [ "$3" = env ]; then
    group=environment
    parts='"gh_auth_status": {"result": "go", "reason": "ok"}, "signing": {"result": "go", "reason": "ok"}'
  fi
  [ "$4" = blocked ] && p11="d['probes']['P11'].update(group='environment', result='no-go', reason='no 3.14')"
  _fp_record "$E2E_REPO/$FP_REC" "
d['probes']['P3'].update(group='$group', result='not_run', evidence='evidence/P3-1', parts={$parts,
  'sandbox_push': {'result': 'go', 'reason': 'pushed'}, 'sandbox_draft_pr': {'result': 'go', 'reason': 'opened'}},
  github_writes=[
    {'repo': 'probe-fixture/sandbox', 'call': 'git push -q https://github.com/probe-fixture/sandbox.git HEAD:fp-x'},
    {'repo': 'probe-fixture/sandbox', 'call': 'gh pr create'},
    {'repo': 'someone/else', 'call': 'git push -q https://github.com/someone/else.git HEAD:fp-x'}])
del d['interpreter']
$p11
"
  if [ "$4" = raises ]; then
    printf '[includeIf "gitdir:**/p3/push-source/"]\n\tpath = %s\n' "$E2E_HOME/broken.inc" > "$E2E_HOME/.gitconfig"
    printf '[broken\n' > "$E2E_HOME/broken.inc"
  fi
  _fp_env_run -- --only P3
  rm -f "$E2E_HOME/.gitconfig"
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  e2e_expect_equal "not_run go go" "$(_fp_get "$E2E_REPO/$FP_REC" \
    '" ".join(d["probes"]["P3"][k] if k == "result" else d["probes"]["P3"]["parts"][k]["result"]
              for k in ("result", "sandbox_push", "sandbox_draft_pr"))')" "P3 result and its sandbox parts"
  local why=P11 want='environment_checks=ok' ev='' got
  [ "$4" = raises ] && why=scratch_repo_failed ev=evidence/P3-2
  [ "$3" = env ] && want='gh_auth_status=ok signing=ok'
  got=$(_fp_get "$E2E_REPO/$FP_REC" "' '.join(sorted(k + ('=ok' if v['result'] == 'not_run' and '$why' in v['reason']
    else '=' + v['result'] + ' ' + v['reason']) for k, v in d['probes']['P3']['parts'].items()
    if not k.startswith('sandbox_')))")
  e2e_expect_equal "$want" "$got" "the environment's parts, each not_run naming why"
  e2e_expect_equal "probe-fixture/sandbox git push|probe-fixture/sandbox gh pr|someone/else git push" \
    "$(_fp_get "$E2E_REPO/$FP_REC" '"|".join(w["repo"] + " " + " ".join(w["call"].split(" ")[:2])
                                       for w in d["probes"]["P3"]["github_writes"])')" "P3's kept sandbox writes"
  e2e_expect_equal "$ev ['evidence/P3-1']" "$(_fp_get "$E2E_REPO/$FP_REC" \
    '"%s %s" % (d["probes"]["P3"]["evidence"], d["probes"]["P3"].get("evidence_history"))')" \
    "P3's evidence and the earlier folder it still draws on"
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions \
    --writes-only-to "$FP_SANDBOX"
  e2e_expect_out "PROBES_CHECK_FAIL=write_outside_sandbox P3 someone/else"
  e2e_expect_no_out "parts_mismatch P3"
  _fp_env_after
}

_flow_test_begin "environment: P3 not run on a recorded P11 no-go keeps its sandbox parts and writes (E16)"
FP_D="P3 holds environment and sandbox parts; the record's P11 is no-go: the environment parts are not_run naming"
FP_D+=" P11, the sandbox parts and writes stay, and the earlier folder is listed"
_fp_p3_keep fp-env-p3-blocked-env "$FP_D" env blocked
FP_D="P3 holds the GitHub write group's parts and the placeholder; the record's P11 is no-go: the placeholder is"
FP_D+=" not_run naming P11, the sandbox parts and writes stay"
_fp_p3_keep fp-env-p3-blocked-gw "$FP_D" placeholder blocked

_flow_test_begin "environment: P3 that stops part way keeps its sandbox parts and writes (E16)"
FP_D="P3 holds environment and sandbox parts; the scratch repository's git config is unreadable, so P3 stops: the"
FP_D+=" environment parts are not_run naming the refusal, the sandbox parts and writes stay, and the evidence is"
FP_D+=" the new folder"
_fp_p3_keep fp-env-p3-raises-env "$FP_D" env raises
FP_D="P3 holds the GitHub write group's parts and the placeholder; P3 stops part way: the placeholder is not_run"
FP_D+=" naming the refusal, the sandbox parts and writes stay"
_fp_p3_keep fp-env-p3-raises-gw "$FP_D" placeholder raises

# _fp_sign_cond <name> <description> <includeIf condition> <expected signing
# result> — the global git config includes the signing file only under the
# condition, in which @MAIN@ stands for the main checkout's path and
# @ORIGIN@ for its origin's address; the signer needs the SSH agent. Workers
# commit in linked worktrees of the main checkout, where such a condition
# applies; a new scratch repository is outside it (E7).
_fp_sign_cond() {
  _fp_env_scenario "$1" "$2"
  cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
  : > "$E2E_BIN/signer-needs-agent"
  local cond="${3//@MAIN@/$(cd "$E2E_REPO" && pwd -P)}"
  cond="${cond//@ORIGIN@/$(cd "$E2E_REPO" && command git remote get-url origin)}"
  printf '[includeIf "%s"]\n\tpath = %s\n' "$cond" "$E2E_HOME/signing.inc" > "$E2E_HOME/.gitconfig"
  printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' \
    "$E2E_BIN/signer" > "$E2E_HOME/signing.inc"
  printf 'includeIf condition: %s\n' "$cond" | _e2e_art
  _fp_no_local_signing
  _fp_env_run SSH_AUTH_SOCK="$E2E_DIR/agent.sock" -- --only P3
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  local want="SSH_AUTH_SOCK"
  [ "$4" = go ] && want="not set up"
  e2e_expect_equal "$4 yes" "$(_fp_get "$E2E_REPO/$FP_REC" \
    '(lambda s: "%s %s" % (s["result"], "yes" if "'"$want"'" in s["reason"] else s["reason"]))(
       d["probes"]["P3"]["parts"]["signing"])')" "the signing part and its reason"
  local on=true
  [ "$4" = go ] && on=false
  e2e_expect_equal "$on" "$(_fp_get "$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/$FP_REC" \
    'd["probes"]["P3"]["evidence"]')/facts.json" 'str(d["signing"]["commit_gpgsign"]).lower()')" \
    "commit.gpgsign as the worktree reads it, as a fact"
  e2e_expect_equal "1" "$(cd "$E2E_REPO" && command git worktree list | wc -l | tr -d ' ')" \
    "worktrees of the main checkout after the probe"
  _fp_env_after
}

_flow_test_begin "environment: signing turned on by an includeIf that holds in a worker's worktree is checked (E7)"
FP_D="the global git config includes the signing file under includeIf gitdir: the main checkout's path, which a"
FP_D+=" linked worktree of it matches: the signing part is no-go naming SSH_AUTH_SOCK"
_fp_sign_cond fp-env-sign-gitdir "$FP_D" "gitdir:@MAIN@/" no-go
FP_D="the global git config includes the signing file under includeIf hasconfig:remote.*.url: the main"
FP_D+=" checkout's origin: the signing part is no-go naming SSH_AUTH_SOCK"
_fp_sign_cond fp-env-sign-hasconfig "$FP_D" "hasconfig:remote.*.url:@ORIGIN@" no-go
FP_D="the includeIf gitdir: names another folder: signing is not set up for the main checkout's worktrees, so"
FP_D+=" the part is go"
_fp_sign_cond fp-env-sign-gitdir-other "$FP_D" "gitdir:@MAIN@-elsewhere/" go
_fp_sign_cond fp-env-sign-hasconfig-other "the includeIf hasconfig:remote.*.url: names another address: the part is go" \
  "hasconfig:remote.*.url:https://example.invalid/other.git" go

# Each part carries the keyed_on it was recorded under, so a part kept from
# an earlier run on other tools is stale although its entry was written
# again (R6). _fp_p3_stale <name> <description> <part or entry> — P3's
# sandbox parts recorded under gh 2.79.0, the stamp on each part or only on
# the entry; then an environment run on gh 2.80.0. The seeded record names no
# interpreter, so the run records its own without the terminal a replacement
# needs (person_channels L19).
_fp_p3_stale() {
  _fp_env_scenario "$1" "$2"
  local old='{"gh_version": "gh version 2.79.0 (2026-09-01)", "sandbox": "probe-fixture/sandbox"}' p='' e=''
  if [ "$3" = part ]; then p=", 'keyed_on': $old, 'ran_at': '2026-11-10T09:00:00Z'"
  else e=", keyed_on=$old, ran_at='2026-11-10T09:00:00Z'"; fi
  mkdir -p "$E2E_REPO/.flow/factory"
  _fp_record "$E2E_REPO/$FP_REC" "
d['groups']['github_write'] = {'keyed_on': $old, 'ran_at': '2026-11-10T09:00:00Z'}
d['probes']['P3'].update(group='github_write', result='go', parts={
  'sandbox_push': {'result': 'go', 'reason': 'pushed'$p}, 'sandbox_draft_pr': {'result': 'go', 'reason': 'opened'$p}}$e)
del d['interpreter']
"
  _fp_env_run -- --only P3
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  local sandbox="gh version 2.79.0 (2026-09-01)" said=stale
  if [ "$3" = entry ]; then sandbox=absent said=unstamped; fi
  e2e_expect_equal "$sandbox|gh version 2.80.0 (2026-10-01)" "$(_fp_get "$E2E_REPO/$FP_REC" \
    '"|".join(d["probes"]["P3"]["parts"][k].get("keyed_on", {}).get("gh_version", "absent")
      for k in ("sandbox_push", "gh_auth_status"))')" \
    "the gh version a sandbox part and an environment part were recorded under"
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
  e2e_expect_equal "1" "$E2E_RC" "--verify-record exit status"
  if [ "$said" = stale ]; then
    e2e_expect_line "PROBES_STALE=P3/sandbox_draft_pr gh_version"
    e2e_expect_line "PROBES_STALE=P3/sandbox_push gh_version"
  else
    e2e_expect_line "PROBES_UNSTAMPED=P3/sandbox_draft_pr"
    e2e_expect_line "PROBES_UNSTAMPED=P3/sandbox_push"
    e2e_expect_no_out "PROBES_STALE=P3/sandbox"
  fi
  e2e_expect_no_out "PROBES_STALE=P3/gh_auth_status"
  e2e_expect_no_out "PROBES_STALE=P3 "
  _fp_env_after
}

_flow_test_begin "probe record: P3's sandbox parts recorded under older tools are stale after an environment run, or unstamped (R6, R8)"
FP_D="the sandbox parts carry their own keyed_on with gh 2.79.0; probe --environment --only P3 runs on gh 2.80.0:"
FP_D+=" each sandbox part is stale, the environment parts and the entry are not"
_fp_p3_stale fp-stale-p3-part "$FP_D" part
FP_D="the sandbox parts carry no keyed_on of their own and the entry holds gh 2.79.0: the parts are kept"
FP_D+=" without one, never given the entry's, so each is listed as unstamped after the environment run (R8)"
_fp_p3_stale fp-stale-p3-entry "$FP_D" entry

# Only P13 runs in a launch context, so only P13's result depends on it
# (R7). _fp_lc_run <launchd or cron> — P13 in that context.
_fp_lc_run() {
  _e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT="$1" "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" \
    "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --sandbox "$FP_SANDBOX" \
    --github-api "$(e2e_stub_url api)" --launch-context
  e2e_expect_equal "0" "$E2E_RC" "exit status of P13 in $1 ($E2E_OUT $E2E_ERR)"
}

_flow_test_begin "probe record: P13 in another launch context makes no other environment probe stale (R7)"
for FP_ORDER in "launchd cron" "cron launchd"; do
  FP_A=${FP_ORDER% *} FP_B=${FP_ORDER#* }
  FP_D="P13 under $FP_A, then P11, P3, P7 and P15, then P13 under $FP_B with the same tools: only P13's entry"
  FP_D+=" holds a launch context, it holds $FP_B, and nothing is stale"
  _fp_env_scenario "fp-stale-lc-$FP_A-$FP_B" "$FP_D"
  _fp_approve
  _fp_lc_run "$FP_A"
  _fp_env_run
  e2e_expect_equal "0" "$E2E_RC" "exit status of the environment run ($E2E_OUT $E2E_ERR)"
  _fp_approve
  _fp_lc_run "$FP_B"
  e2e_expect_equal "$FP_B" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P13"]["keyed_on"]["launch_context"]')" \
    "P13's launch context"
  e2e_expect_equal "P13" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(sorted(p for p, e in d["probes"].items()
    if any(k.startswith("launch_context") for k in e.get("keyed_on", {}))))')" "the entries holding a launch context"
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
  e2e_expect_no_out "PROBES_STALE"
  _fp_env_after
done

_flow_test_begin "probe record: a new claude version makes no environment probe but P13 stale (fp-env-group-claude)"
_fp_env_scenario fp-env-group-claude "P11, P3, P7 and P15 recorded on claude 2.1.322; claude becomes 2.1.330 and probe --environment --only P7 records the group under it: P3, P11 and P15 stay current"
# Source: plan 1c B20 step 7; decisions "The environment group leaves
# claude's version out of its compared keys" (design phasing L29). Only P13
# starts claude -p in the environment group, so only its result depends on
# claude's version.
_fp_env_run
e2e_expect_equal "0" "$E2E_RC" "exit status of the environment run ($E2E_OUT $E2E_ERR)"
printf '2.1.330 (Claude Code)\n' > "$E2E_BIN/claude-version"
_fp_env_run -- --only P7
e2e_expect_equal "0" "$E2E_RC" "exit status of the P7 run ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2.1.330 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["claude_version"]')" "the group's claude_version"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_STALE"
e2e_expect_equal "absent absent absent" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join("present" if "claude_version" in d["probes"][p]["keyed_on"] else "absent" for p in ("P3", "P11", "P15"))')" "claude_version in the keyed_on of P3, P11 and P15"
_fp_env_after

# A load or tick skips P13 only when P13's own keyed_on, and each of its
# parts', holds what this context would record (E11). _fp_lc_again <stale
# line --verify-record prints, or none> <claude -p starts after the second
# tick> — run after a launchd P13 and a change to the record: --verify-record
# first, then the second launchd tick, then --verify-record again.
_fp_lc_again() {
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
  if [ "$1" = none ]; then e2e_expect_no_out "PROBES_STALE"; else e2e_expect_line "$1"; fi
  _fp_lc_run launchd
  e2e_expect_equal "$2" "$(_fp_launches)" "claude -p starts after the second tick"
  if [ "$2" = 1 ]; then e2e_expect_out '"current": ["P13"]'; else e2e_expect_out '"current": []'; fi
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
  e2e_expect_no_out "PROBES_STALE"
  e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "yes" if all(isinstance(v.get("keyed_on"), dict)
    for v in [p] + list(p["parts"].values())) else p)(d["probes"]["P13"])')" "P13 and each of its parts carry a keyed_on"
  _fp_env_after
}

_flow_test_begin "environment: a launchd tick runs P13 again when P13's own keyed_on is stale (E11)"
FP_D="P13 under launchd on claude 2.1.322; claude becomes 2.1.330 and probe --environment --only P15 records the group"
FP_D+=" under it; P13 is stale, and the next tick runs it again although the group's keyed_on matches the tick"
_fp_env_scenario fp-env-lc-stale-entry "$FP_D"
_fp_approve
_fp_lc_run launchd
printf '2.1.330 (Claude Code)\n' > "$E2E_BIN/claude-version"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status of the environment run ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2.1.330 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" \
  'd["groups"]["environment"]["keyed_on"]["claude_version"]')" "the group's claude_version"
_fp_lc_again "PROBES_STALE=P13 claude_version" 2

_flow_test_begin "environment: a launchd tick runs P13 again when one of its parts is stale (E11)"
FP_D="P13 under launchd, then its claude_p part's keyed_on is set to claude 2.1.300 while the entry keeps 2.1.322:"
FP_D+=" the part is stale, and the next tick runs P13 again"
_fp_env_scenario fp-env-lc-stale-part "$FP_D"
_fp_approve
_fp_lc_run launchd
_fp_record_edit 'd["probes"]["P13"]["parts"]["claude_p"]["keyed_on"]["claude_version"] = "2.1.300 (Claude Code)"'
_fp_lc_again "PROBES_STALE=P13/claude_p claude_version" 2

_flow_test_begin "environment: a launchd tick runs P13 again when P13 carries no keyed_on of its own, without its paid turn (E11)"
FP_D="P13 under launchd, then its entry and parts lose their keyed_on and ran_at, as one written before they"
FP_D+=" existed: nothing shows it current, so the next tick runs it again and stamps it; an entry with no keyed_on"
FP_D+=" cannot show the same hash and no approval is left, so its claude_p part is not_run approval and claude -p"
FP_D+=" is not started again (decisions O11)"
_fp_env_scenario fp-env-lc-unstamped "$FP_D"
_fp_approve
_fp_lc_run launchd
_fp_record_edit '
for v in [d["probes"]["P13"]] + list(d["probes"]["P13"]["parts"].values()):
    v.pop("keyed_on", None)
    v.pop("ran_at", None)'
_fp_lc_run launchd
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts after the second tick"
e2e_expect_out '"current": []'
e2e_expect_equal "not_run approval" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P13"]["parts"]["claude_p"]["result"], d["probes"]["P13"]["parts"]["claude_p"]["reason"])')" "the claude_p part after the second tick"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "yes" if all(isinstance(v.get("keyed_on"), dict)
  for v in [p] + list(p["parts"].values())) else p)(d["probes"]["P13"])')" "P13 and each of its parts carry a keyed_on"
_fp_env_after

_flow_test_begin "environment: a launchd tick after an environment run on the same tools still finds P13 current (E11)"
FP_D="P13 under launchd, then probe --environment --only P15 on the same tools, which adds sandbox to the group:"
FP_D+=" the next tick lists P13 as current and spends nothing"
_fp_env_scenario fp-env-lc-same-tools "$FP_D"
_fp_approve
_fp_lc_run launchd
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status of the environment run ($E2E_OUT $E2E_ERR)"
FP_SPENT=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_lc_again none 1
e2e_expect_equal "$FP_SPENT" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd after the tick"

# The interactive group, `probe --interactive`: P9 and P14, recorded from the
# person's session. A scenario plays the session: it runs the capture hook the
# probe's scratch plugin installs, with the hook input Claude Code would give
# it, and the steps the probe prints. P14's worker runs in a scratch factory
# (see "The scratch factory of the interactive group" below).
#
# Ways it can be wrong, written down before the checks:
#   I1 the printing call writes a record, or puts its capture plugin anywhere
#      but the default worker area, or changes the plugin's own hooks
#   I2 PreToolUse input without permission_mode is go, or with nothing
#      captured P9 is anything but not_run
#   I3 a wake is go although the person prompted the session between the end
#      of the wait and the session's next step, or the wait did not run in the
#      background
#   I4 a run in one permission mode drops the other mode's parts
#   I5 P9 is go although its auto-mode merge and push ask is built in phase
#      2, or a deferred part names no issue
#   I6 P14's cost per poll is not its dearest turn after the first, priced
#      from the turn's usage and projected to 30 minutes at one poll per 100 s,
#      so a run that would pass $1 per 30 minutes is go; or the first turn,
#      which writes the system prompt to the cache, is charged to every poll;
#      or the second turn, the last turn or the mean of the turns after the
#      first stands for a poll, so one dear poll among cheap ones is hidden;
#      or the part of the bill the turns' usage does not price is left out of
#      the poll's cost, so a run just over the limit is go
#   I7 P14's scratch step prints a launch step when its budget would pass
#      the spend cap
#   I8 a worker that parks without an answer is go
#   I9 a session set up for one permission mode whose hooks report another is
#      go, so tier-gate could not tell the modes apart and P9 would not show
#      it; or a change of mode is reported as a change to the set-up mode
#   I10 --step record run while P14's worker holds its question leaves P14
#      out of its output without saying it is still running, or names an
#      older P14 entry as this run's; or a run whose launcher ended without
#      its result is named as running forever, or charged twice
#   I11 the task notification Claude Code delivers when a background call
#      ends is counted as the person prompting, so a real wake is no-go; or a
#      person's prompt that mentions the tag anywhere but at its start is
#      taken for a notification; or the capture keeps the prompt's text
#   I12 a capture taken before the hook told notifications apart is go or
#      no-go, when the two cannot be told apart
#   I13 a turn Claude Code prints as several events (one per content block)
#      is priced once per event; cache writes are priced at the wrong
#      duration, or the 5-minute price is not used when the usage does not
#      split them
#   I14 the cost part is go when the model has no price, when no turn came
#      after the first, or when the priced turns do not explain the run's
#      total cost: more than 25% under it or more than 25% over it
#   I17 a P14 worker that exits before printing any event is no-go, or is
#      charged otherwise than the launcher charges a run with no result; or a
#      scratch checkout whose git push gets no answer leaves P14 no-go or its
#      reservation charged
#   I18 a P9 part names no evidence folder, or one other than the session's
#      that recorded it: a part kept from an earlier session takes the folder
#      of the session that kept it
#   I21 --step scratch ignores --model, so the worker runs on claude-opus-5-5; or
#      the steps the setup prints leave out the model it was given
#   I22 --step record prints the P9 parts it worked out, not the ones the
#      record holds, so when the record refuses P9's entry and records it
#      not_run in its place, the printed line names parts the record has not

_flow_test_begin "interactive: the printing call sets up the capture plugin and records nothing (I1)"
_fp_runner_scenario fp-int-setup "probe --interactive --mode default prints the session's steps and a capture plugin under the worker area, and writes no record"
_fp_int --mode default
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "INTERACTIVE_RECORD=none"
e2e_expect_line "INTERACTIVE_MODE=default"
e2e_expect_out "INTERACTIVE_STEP=1 "
e2e_expect_out " --permission-mode default --model claude-opus-5-5"
e2e_expect_out "--step wait"
e2e_expect_out "--step woke"
e2e_expect_out "--step scratch"
e2e_expect_no_out "--step p14"
e2e_expect_out "--step record"
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
FP_HAS=no
case "$FP_COPY" in "$(cd "$E2E_DIR" && pwd -P)/state/flow-factory/probe/P9-"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the capture plugin is under XDG_STATE_HOME/flow-factory/probe ($FP_COPY)"
e2e_expect_equal "PostToolUse PostToolUseFailure PreToolUse UserPromptSubmit" "$(_fp_get "$FP_COPY/hooks/hooks.json" '" ".join(sorted(d["hooks"]))')" "the capture plugin's hook events"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"

_flow_test_begin "interactive: P9 records the permission mode and a wake, in each mode (I4, I5, I18)"
_fp_runner_scenario fp-int-p9 "a default-mode session: its hook input carries permission_mode and the background wait wakes it with no prompt between, so both parts are go; with no tier-gate entry for the person commands, tier_gate_by_mode and P9 are not_run; a second session in auto mode adds its parts and keeps the default ones"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session default
_fp_int --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PROBE_INTERACTIVE="
e2e_expect_equal '{"auto_mode_merge_push_asks": "deferred", "background_wake_default": "go", "executor": "not_run", "hook_mode_default": "go", "tier_gate_by_mode": "not_run"}' "$(_fp_parts P9)" "every P9 part"
e2e_expect_equal "not_run None" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["result"], d["probes"]["P9"].get("deferred_to"))')" "P9 result and deferred_to: no tier-gate entry was logged for the person commands"
e2e_expect_equal "none synaptiai/synapti-marketplace#362" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["parts"]["tier_gate_by_mode"].get("deferred_to", "none"), d["probes"]["P9"]["parts"]["auto_mode_merge_push_asks"]["deferred_to"])')" "each deferred part's issue"
e2e_expect_equal "interactive" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["group"]')" "P9 group"
e2e_expect_equal "default" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["interactive"]["keyed_on"]["permission_modes"]')" "keyed_on permission_modes"
e2e_expect_equal "evidence/P9-1 none" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["evidence"], d["probes"]["P9"].get("evidence_history", "none"))')" "P9 evidence and earlier folders after one session"
FP_PART_EV='" ".join("%s=%s" % (k, v.get("evidence")) for k, v in sorted(d["probes"]["P9"]["parts"].items()))'
e2e_expect_equal "auto_mode_merge_push_asks=evidence/P9-1 background_wake_default=evidence/P9-1 executor=evidence/P9-1 \
hook_mode_default=evidence/P9-1 tier_gate_by_mode=evidence/P9-1" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_PART_EV")" "each part's folder after one session"
e2e_describe "the same steps in a session started in auto mode"
_fp_int --mode auto
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session auto
_fp_int --step record
e2e_expect_equal '{"auto_mode_merge_push_asks": "deferred", "background_wake_auto": "go", "background_wake_default": "go", "executor": "not_run", "hook_mode_auto": "go", "hook_mode_default": "go", "tier_gate_by_mode": "not_run"}' "$(_fp_parts P9)" "P9 parts after both modes"
e2e_expect_equal "auto,default" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["interactive"]["keyed_on"]["permission_modes"]')" "keyed_on permission_modes after both"
e2e_expect_equal "evidence/P9-2 ['evidence/P9-1']" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["evidence"], d["probes"]["P9"].get("evidence_history", "none"))')" "P9 evidence and earlier folders after the second session (its default parts came from the first)"
e2e_describe "recording the auto session again lists neither its own folder nor the first one twice"
_fp_int --step record
e2e_expect_equal "evidence/P9-2 ['evidence/P9-1']" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["evidence"], d["probes"]["P9"].get("evidence_history", "none"))')" "P9 evidence and earlier folders after recording the same session again"
e2e_expect_equal "auto_mode_merge_push_asks=evidence/P9-2 background_wake_auto=evidence/P9-2 background_wake_default=evidence/P9-1 \
executor=evidence/P9-2 hook_mode_auto=evidence/P9-2 hook_mode_default=evidence/P9-1 tier_gate_by_mode=evidence/P9-2" \
  "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_PART_EV")" "each part's folder: the default parts keep the first session's"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_no_out "deferred_without_phase P9"
e2e_expect_no_out "parts_mismatch"

_flow_test_begin "interactive: hook input without permission_mode is no-go with the terminal fallback (I2)"
_fp_runner_scenario fp-int-p9-nomode "the session's PreToolUse input has no permission_mode: that part is no-go and P9 names the deny-everywhere fallback"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session ""
_fp_int --step record
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["hook_mode_default"]["result"]')" "hook mode part"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["result"]')" "P9 result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "tier-gate denies the always-ask subcommands in every session" in d["probes"]["P9"].get("fallback", "") else d["probes"]["P9"]')" "P9 fallback"

_flow_test_begin "interactive: a session set up for auto whose hooks report default is not go (I9)"
_fp_runner_scenario fp-int-p9-wrongmode "the session was set up with --mode auto, but every PreToolUse hook input gives permission_mode default: the auto hook-mode part is not_run, names both modes, and P9 is not go"
_fp_int --mode auto
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session default
_fp_int --step record
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["hook_mode_auto"]["result"]')" "hook mode part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "auto" in d["probes"]["P9"]["parts"]["hook_mode_auto"]["reason"] and "default" in d["probes"]["P9"]["parts"]["hook_mode_auto"]["reason"] else d["probes"]["P9"]["parts"]["hook_mode_auto"]["reason"]')" "the reason names both modes"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["result"]')" "P9 result"

# As the session recorded on 2026-11-13 did: set up for default, its wait's
# hook input gave default, and from the task notification's turn on every
# input gave auto. Neither default part was observed throughout.
_flow_test_begin "interactive: a session whose mode changes between the wait and --step woke is not go for its mode (I9)"
_fp_runner_scenario fp-int-p9-mixed "the session was set up for default and its background wait's hook input gives default, but the task notification's turn and the --step woke call give auto: both default parts are not_run, each names both modes and the notification's turn, and P9 is not go"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
FP_FF="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input default "$FP_FF probe --interactive --step wait --seconds 1" true)"
_fp_int --step wait --seconds 1
_fp_capture "$FP_COPY" UserPromptSubmit '{"hook_event_name": "UserPromptSubmit", "permission_mode": "auto", "prompt": "<task-notification><task-id>bk3</task-id><status>completed</status></task-notification>"}'
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input auto "$FP_FF probe --interactive --step woke")"
_fp_int --step woke
_fp_int --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["parts"]["hook_mode_default"]["result"], d["probes"]["P9"]["parts"]["background_wake_default"]["result"])')" "hook mode and wake parts"
e2e_expect_equal "yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join("yes" if all(w in d["probes"]["P9"]["parts"][k]["reason"] for w in ("auto", "default", "notification")) else d["probes"]["P9"]["parts"][k]["reason"] for k in ("hook_mode_default", "background_wake_default"))')" "each reason names both modes and the notification's turn"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["result"]')" "P9 result"

# _fp_p9_turn <name> <description> <wait's mode> <later mode> — a session set
# up for default whose wait call gives one mode and whose notification turn
# and --step woke give the other: the reason names the mode reported first,
# where it was last reported, and the mode after it (I9).
_fp_p9_turn() {
  _fp_runner_scenario "$1" "$2"
  _fp_int --mode default
  FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
  local ff="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
  _fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input "$3" "$ff probe --interactive --step wait --seconds 1" true)"
  _fp_int --step wait --seconds 1
  _fp_capture "$FP_COPY" UserPromptSubmit '{"hook_event_name": "UserPromptSubmit", "permission_mode": "'"$4"'",
    "prompt": "<task-notification><task-id>bk3</task-id></task-notification>"}'
  _fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input "$4" "$ff probe --interactive --step woke")"
  _fp_int --step woke
  _fp_int --step record
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  local said="the session was set up for default, but reported permission_mode $3 up to the background wait's"
  said+=" Bash call, then $4 from the turn the background-task notification started on"
  e2e_expect_equal "$said; default-mode hook input not observed throughout" \
    "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["hook_mode_default"]["reason"]')" \
    "the hook mode part's reason"
  e2e_expect_equal "$said; default-mode wake not observed" \
    "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["background_wake_default"]["reason"]')" \
    "the wake part's reason"
}

_flow_test_begin "interactive: a mode change names the mode reported before it and the one after (I9)"
FP_D="set up for default; the wait gives default, the notification's turn and --step woke give auto: the reason"
FP_D+=" says default up to the wait, then auto"
_fp_p9_turn fp-int-p9-turn-auto "$FP_D" default auto
FP_D="set up for default; the wait gives auto, the notification's turn and --step woke give default: the reason"
FP_D+=" says auto up to the wait, then default, not that the session changed to auto"
_fp_p9_turn fp-int-p9-turn-default "$FP_D" auto default

# Each of P9's parts carries the claude it was recorded under, so the parts
# one mode's session recorded are stale once the other mode's session ran on
# a newer claude (R6).
_flow_test_begin "probe record: a P9 part recorded under an older claude is stale after the other mode's session (R6)"
FP_D="a default-mode session on claude 2.1.322, then an auto-mode session on 2.1.330: the default parts keep"
FP_D+=" 2.1.322 and are stale, the auto parts and the entry are not"
_fp_runner_scenario fp-stale-p9 "$FP_D"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session default
_fp_int --step record
printf '2.1.330 (Claude Code)\n' > "$E2E_BIN/claude-version"
_fp_int --mode auto
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session auto
_fp_int --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2.1.322 (Claude Code)|2.1.330 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"|".join(d["probes"]["P9"]["parts"][k]["keyed_on"]["claude_version"]
            for k in ("hook_mode_default", "hook_mode_auto"))')" \
  "the claude each mode's part was recorded under"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_line "PROBES_STALE=P9/background_wake_default claude_version"
e2e_expect_line "PROBES_STALE=P9/hook_mode_default claude_version"
e2e_expect_no_out "PROBES_STALE=P9/hook_mode_auto"
e2e_expect_no_out "PROBES_STALE=P9 "

_flow_test_begin "probe record: P9 parts kept from before parts carried keyed_on are listed as unstamped, never given the entry's keyed_on (R8)"
# _fp_p9_legacy <name> <description> <entry keyed_on, as Python, or None> —
# P9 recorded with default-mode parts that carry no keyed_on of their own,
# then an auto session on claude 2.1.322.
_fp_p9_legacy() {
  _fp_runner_scenario "$1" "$2"
  mkdir -p "$E2E_REPO/.flow/factory"
  _fp_record "$E2E_REPO/$FP_REC" "
d['groups']['interactive'] = {'keyed_on': {'claude_version': '2.1.300 (Claude Code)'}, 'ran_at': '2026-11-10T09:00:00Z'}
d['probes']['P9'].update(group='interactive', parts={'hook_mode_default': {'result': 'go', 'reason': 'seen'},
  'background_wake_default': {'result': 'go', 'reason': 'woke'}})
k = $3
if k: d['probes']['P9'].update(keyed_on=k, ran_at='2026-11-10T09:00:00Z')
"
  _fp_int --mode auto
  FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
  _fp_session auto
  _fp_int --step record
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
}

FP_D="the default parts carry no keyed_on and the entry was recorded under claude 2.1.300; an auto session on"
FP_D+=" 2.1.322: the default parts are kept without a keyed_on, never given the entry's, and are listed as"
FP_D+=" unstamped, so the record fails until a default session is recorded again"
_fp_p9_legacy fp-stale-p9-legacy "$FP_D" "{'claude_version': '2.1.300 (Claude Code)'}"
e2e_expect_equal "absent absent 2.1.322 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"%s %s %s" % (d["probes"]["P9"]["parts"]["hook_mode_default"].get("keyed_on", "absent"),
                 d["probes"]["P9"]["parts"]["hook_mode_default"].get("ran_at", "absent"),
                 d["probes"]["P9"]["parts"]["hook_mode_auto"]["keyed_on"]["claude_version"])')" \
  "the default part's keyed_on and ran_at, and the auto part's claude_version"
e2e_expect_line "PROBES_UNSTAMPED=P9/background_wake_default"
e2e_expect_line "PROBES_UNSTAMPED=P9/hook_mode_default"
e2e_expect_no_out "PROBES_STALE=P9/hook_mode_default"
e2e_expect_no_out "PROBES_STALE=P9/hook_mode_auto"
e2e_expect_equal "1" "$E2E_RC" "--verify-record exit status"
FP_D="neither the default parts nor the entry carry keyed_on: the parts are kept without one, so they are"
FP_D+=" listed as unstamped rather than compared; the auto parts are stamped"
_fp_p9_legacy fp-stale-p9-unkeyed "$FP_D" None
e2e_expect_equal "absent 2.1.322 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"%s %s" % (d["probes"]["P9"]["parts"]["hook_mode_default"].get("keyed_on", "absent"),
              d["probes"]["P9"]["parts"]["hook_mode_auto"]["keyed_on"]["claude_version"])')" \
  "the default part's and the auto part's keyed_on"
e2e_expect_no_out "PROBES_STALE=P9"
e2e_expect_line "PROBES_UNSTAMPED=P9/background_wake_default"
e2e_expect_line "PROBES_UNSTAMPED=P9/hook_mode_default"
e2e_expect_no_out "PROBES_UNSTAMPED=P9/hook_mode_auto"
e2e_expect_no_line "PROBES_UNSTAMPED=P9"
e2e_expect_equal "1" "$E2E_RC" "--verify-record exit status"

_flow_test_begin "interactive: --step record prints the parts the record holds when the record refuses P9's entry (I22)"
_fp_runner_scenario fp-int-p9-refused "a copy of the plugin whose record schema takes part reasons of at most 10 \
characters, so the record refuses P9's entry and records it not_run with no parts in its place: the \
PROBE_INTERACTIVE line --step record prints names no parts, as the record holds none"
FP_SCHEMA=$(python3 - "$REPO_ROOT/plugins/flow/schemas/v1/factory-probes.schema.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1], encoding="utf-8"))
s["$defs"]["part"]["properties"]["reason"]["maxLength"] = 10
print(json.dumps(s, indent=1))
PY
)
e2e_plugin_copy schemas/v1/factory-probes.schema.json "$FP_SCHEMA"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session default
_fp_int --step record
# Every part's reason is over the limit, and which one the refusal names
# changes from run to run: the artifact names none of them.
fe_mask_output 'P9/parts/[a-z_]+/reason: .* is too long' 'P9/parts/<part>/reason: <reason> is too long'
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_err "PROBE_ENTRY_REFUSED=P9"
e2e_expect_equal "not_run none" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["result"],
  d["probes"]["P9"].get("parts", "none"))')" "P9's result and parts in the record"
e2e_expect_equal "{}" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' \
  | python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin)["parts"]))')" \
  "the parts the PROBE_INTERACTIVE line names"

_flow_test_begin "interactive: a prompt between the wait's end and the next step is not a wake (I3)"
_fp_runner_scenario fp-int-p9-prompt "the person types a prompt after the wait ended and before the session's --step woke: the wake part is no-go with the /loop fallback"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session default "did the <task-notification> arrive?"
_fp_int --step record
e2e_expect_equal "go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["parts"]["hook_mode_default"]["result"], d["probes"]["P9"]["parts"]["background_wake_default"]["result"])')" "hook mode and wake parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "/loop prompt" in d["probes"]["P9"].get("fallback", "") else d["probes"]["P9"]')" "P9 fallback"

_flow_test_begin "interactive: the task notification that ends a background call is not the person prompting (I3, I11)"
_fp_runner_scenario fp-int-p9-notification "between the wait's end and --step woke the only prompt is Claude Code's task notification for the background wait, after a newline: the wake part is go, and the capture holds whether a prompt was a notification but not its text"
_fp_int --mode auto
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_session auto "
<task-notification><task-id>bk7f2</task-id><status>completed</status><summary>wait exited 0</summary></task-notification>"
_fp_int --step record
e2e_expect_equal "go go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["parts"]["hook_mode_auto"]["result"], d["probes"]["P9"]["parts"]["background_wake_auto"]["result"])')" "hook mode and wake parts"
FP_HOOKS="$E2E_REPO/.flow/factory/evidence/P9-1/hooks.jsonl"
e2e_expect_equal "[true]" "$(python3 -c 'import json, sys
print(json.dumps([d["task_notification"] for d in map(json.loads, open(sys.argv[1], encoding="utf-8")) if d["event"] == "UserPromptSubmit"]))' "$FP_HOOKS")" "the captured prompt's task_notification"
e2e_expect_equal "" "$(grep -E 'task-id|bk7f2|"prompt"' "$FP_HOOKS")" "prompt text or a prompt key in the capture"

_flow_test_begin "interactive: a capture that does not tell notifications apart leaves the wake not run (I12)"
_fp_runner_scenario fp-int-p9-oldcapture "the capture's prompt between the wait's end and --step woke has no task_notification field, as an older capture hook wrote it: the wake part is not_run, never go or no-go"
_fp_int --mode auto
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
FP_FF="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input auto "$FP_FF probe --interactive --step wait --seconds 1" true)"
_fp_int --step wait --seconds 1
python3 -c 'import json, sys, time
print(json.dumps({"event": "UserPromptSubmit", "permission_mode": "auto", "tool": None, "command": None,
                  "run_in_background": False, "at": time.time()}))' >> "$E2E_REPO/.flow/factory/evidence/P9-1/hooks.jsonl"
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input auto "$FP_FF probe --interactive --step woke")"
_fp_int --step woke
_fp_int --step record
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["background_wake_auto"]["result"]')" "wake part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "notification" in d["probes"]["P9"]["parts"]["background_wake_auto"]["reason"] else d["probes"]["P9"]["parts"]["background_wake_auto"]["reason"]')" "the reason says notifications cannot be told apart"

_flow_test_begin "interactive: a wait not run in the background cannot show a wake (I3)"
_fp_runner_scenario fp-int-p9-foreground "the wait runs as an ordinary Bash call: the wake part is not_run"
_fp_int --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
FP_FF="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input default "$FP_FF probe --interactive --step wait --seconds 1")"
_fp_int --step wait --seconds 1
_fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input default "$FP_FF probe --interactive --step woke")"
_fp_int --step woke
_fp_int --step record
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["background_wake_default"]["result"]')" "wake part"

_flow_test_begin "interactive: with nothing captured P9 is not run (I2)"
_fp_runner_scenario fp-int-p9-none "the session never loaded the capture plugin: both parts are not_run and so is P9"
_fp_int --mode default
_fp_int --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P9"]["parts"]["hook_mode_default"]["result"], d["probes"]["P9"]["parts"]["background_wake_default"]["result"], d["probes"]["P9"]["result"])')" "hook mode part, wake part and P9"

# An interactive.json with no session mode or evidence directory to record
# into, as phase 0's p14 step left it.
_flow_test_begin "interactive: scratch, wait, woke and record with no session set up are refused (I2)"
_fp_runner_scenario fp-int-nosetup "interactive.json names only phase 0's p14 worker and no session: --step scratch, wait, woke and record each exit 5 with FACTORY_REFUSED=no_interactive_session and write no record"
mkdir -p "$E2E_REPO/.flow/factory"
printf '{"p14": "evidence/P14-1", "p14_pid": 1}\n' > "$E2E_REPO/.flow/factory/interactive.json"
for FP_STEP in scratch wait woke record; do
  _fp_int --step "$FP_STEP" --seconds 1
  e2e_expect_equal "5" "$E2E_RC" "exit status of --step $FP_STEP ($E2E_ERR)"
  e2e_expect_out "FACTORY_REFUSED=no_interactive_session"
done
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"

# The scratch factory of the interactive group (plan 1c B20 steps 4 and 5):
# --step scratch reserves P14's limit, makes a factory of its own with one
# build job and one launch-ready directive, and prints the launch step and
# the session's subcommands; --step record reads what the run left. The
# worker is the worker claude stand-in running claude_platform.py, which
# runs the probe prompt's RUN: lines (the question's add, then the shipped
# await) and repeats a line while it prints WAITING. A scenario plays the
# session with fe_session_stub, from the scratch checkout.
#
# Ways it can be wrong, written down before the checks:
#   IS1 P14 is go while its worker never called the real await, or called a
#       stand-in, or is recorded stand_in
#   IS2 a hold that outlasts the stage timeout is killed by it, or the stage
#       is launched again, and P14 is still go
#   IS3 a lost presence (a heartbeat older than presenceTimeoutSeconds)
#       still gives real_await go
#   IS4 the directive carries no cap, so the launcher gives the run the
#       person's whole build share (20 USD gives 6.16), or the reservation
#       is not made before the launch step is printed, or it stays charged
#       after the run's cost is known, or the step prints a launch step when
#       the cap has no room
#   IS5 the launcher runs from the person's plugin, so the worker gets no
#       probe prompt; or it is not detached from the step's Bash call
#   IS6 the scratch factory's next writes to GitHub or sends the write check
#   IS7 executor is go with no launch step, with a launcher that ended
#       before the call returned, with a subcommand the permission layer
#       refused, or on one mode only
#   IS8 the scratch's worker area, the job's /tmp/ffj- folder or the scratch
#       checkout outlive the record step; or a scratch step whose launch step
#       never ran keeps its reservation, its folders and a launchable
#       directive after a later scratch step in the same mode

# _fp_scratch_scenario <name> <description> — an engine scratch repository
# (fe_new: the worker claude stand-in, srt, security and the gh stand-ins)
# with the epic journal, fe_record's record (every probe go, the worker
# token's fingerprint), the factory enabled, an empty gh world, gh and
# timeout answering --version, and the worker stand-in running
# claude_platform.py: it runs the prompt's RUN: lines, again while one
# prints WAITING, at $0.01 a turn.
_fp_scratch_scenario() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  _fp_epic_journal
  fe_record
  fe_enable
  fe_settings "$(jq -c '.flow.factory.nextBudgetSeconds = 600' "$E2E_HOME/.claude/settings.flow.json")"
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  cp "$FP_FIXTURES/bin/timeout" "$E2E_BIN/"
  printf '__fe_no_hook__\n' > "$E2E_BIN/claude-hooks-only"
  printf 'WAITING\n' > "$E2E_BIN/claude-repeat-while"
  printf '0.01\n' > "$E2E_BIN/claude-cost-per-turn"
  FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
  FP_SM="" FP_LP="" FP_MODE=default FP_TL=$SECONDS
}

# _fp_sset <jq filter> — edit the scratch user settings.
_fp_sset() { fe_settings "$(jq -c "$1" "$E2E_HOME/.claude/settings.flow.json")"; }

# _fp_sint [arguments] — probe --interactive with the scenario's HOME and no
# XDG_STATE_HOME, so the sessions root the scratch step records is the one
# fe_session_stub writes mode records under.
_fp_sint() { e2e_run_bin bin/flow-factory.sh probe --interactive "$@"; }

# _fp_scratch [arguments] — --step scratch; sets FP_SM (the scratch main
# checkout), FP_SF (its F), FP_D (the directive), FP_Q (the question id) and
# FP_CW (the plugin copy's wrapper); returns 1 when no scratch was made.
_fp_scratch() {
  FP_LP=""
  _fp_sint --step scratch "$@"
  FP_SM=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_SCRATCH=//p')
  FP_D=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_DIRECTIVE=//p')
  FP_Q=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_QUESTION=//p')
  [ -n "$FP_Q" ] && fe_mask_back "$FP_Q" '<qid>'
  case "$FP_SM" in ''|none*) FP_SM=""; return 1 ;; esac
  # The scratch folder's name holds a random part (interactive-<hex>-<n>):
  # masked, as a mktemp name is.
  local name rand area io_ok
  name=$(basename "$(dirname "$FP_SM")"); rand=${name#interactive-}; rand=${rand%%-*}
  [ -n "$rand" ] && [ "$rand" != "$name" ] && fe_mask_back "interactive-$rand-" "interactive-<rand>-"
  FP_SF="$FP_SM/.flow/factory"
  FP_CW="$(dirname "$FP_SM")/plugin/bin/flow-factory.sh"
  FP_IO=$(_fp_sjob .io_dir)
  # The worker area's name holds the sha256 of the scratch checkout's path:
  # computed here, the job's io folder expected under it, and masked.
  if [ -n "$FP_IO" ]; then
    area="local_main-$(printf '%s' "$(cd "$FP_SM" && pwd -P)" | _e2e_sha256_stdin | cut -c1-12)"
    case "$FP_IO" in */.local/state/flow-factory/"$area"/jobs/issue-1/io) io_ok=yes ;; *) io_ok="no: $FP_IO" ;; esac
    e2e_expect_equal yes "$io_ok" "the scratch job's io folder is in the worker area named with the sha256 computed here"
    fe_mask_back "$area" "local_main-<hash>"
  fi
  # The job's temp folder, removed at the scenario's end if a failure left
  # it (fe_job lists its own the same way).
  [ -n "$FP_IO" ] && printf '%s\n' "$(fe_job_tmp "$FP_IO")" >> "$E2E_ROOT/fe-tmp-seeded"
  return 0
}

# _fp_ss [stub options] <command...> — the command below session s1's claude
# ancestor (mode FP_MODE), from the scratch checkout.
_fp_ss() {
  local opts=()
  while :; do case "${1:-}" in --bg|--no-mode) opts+=("$1"); shift ;; *) break ;; esac; done
  fe_session_stub ${opts[@]+"${opts[@]}"} s1 "${FP_MODE:-default}" /bin/bash -c 'cd "$1" && shift && exec "$@"' fp-ss "$FP_SM" "$@"
}

# _fp_sjob <jq filter> — of the scratch job's job.json.
_fp_sjob() { jq -r "$1" "$FP_SF/jobs/issue-1/job.json" 2>/dev/null; }
# _fp_spolls [file] — what each of the scratch worker's await calls printed,
# from the scratch job's io poll record (default) or a copy of it.
_fp_spolls() {
  jq -r '.printed' "${1:-$FP_IO/out/await-polls.jsonl}" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'
}
# _fp_npolls — the number of await calls the scratch job's poll record holds.
_fp_npolls() { if [ -f "$FP_IO/out/await-polls.jsonl" ]; then grep -c . "$FP_IO/out/await-polls.jsonl"; else echo 0; fi; }
# _fp_launched — wait for the scratch launcher's lease and register the
# launcher, so the scenario's end stops it.
_fp_launched() {
  local lease="$FP_SF/jobs/issue-1/directives/$FP_D.lease.json"
  fe_wait_for 120 "[ -f '$lease' ]" || return 1
  FP_LP=$(jq -r '.launcher_pid' "$lease")
  _fe_register "$FP_LP"
}
# _fp_sresult — wait for the scratch directive's result and its launcher's end.
_fp_sresult() {
  [ -n "$FP_LP" ] || return 1
  fe_wait_for 240 "[ -f '$FP_SF/jobs/issue-1/results/$FP_D.json' ]" || return 1
  fe_wait_for 60 "! kill -0 $FP_LP 2>/dev/null"
}

# _fp_p14_drive [--no-answer] — the default-mode session against the scratch
# factory: next (the heartbeat), the launch step, wait for the worker's
# question in the clone's store, next (row 67 holds it), then (without
# --no-answer) _fp_answer_scratch.
_fp_p14_drive() {
  [ -n "$FP_SM" ] || return 1
  _fp_ss "$FP_W" next --executor interactive
  e2e_expect_equal 0 "$E2E_RC" "the session's first next ($E2E_ERR)"
  FP_TL=$SECONDS
  _fp_ss "$FP_CW" launch "$FP_D"
  e2e_expect_equal "0 LAUNCHED directive=$FP_D" "$E2E_RC $E2E_OUT" "the launch step ($E2E_ERR)"
  _fp_launched || return 1
  fe_wait_for 180 "[ -f '$(_fp_sjob .worktree)/.flow/questions/$FP_Q.yaml' ]" || return 1
  _fp_ss "$FP_W" next --executor interactive
  e2e_expect_equal 0 "$E2E_RC" "the holding next ($E2E_ERR)"
  [ "${1:-}" = --no-answer ] && return 0
  _fp_answer_scratch
}

# _fp_answer_scratch — question, answer --choice 1 and the next that applies
# it (row 67c), then the run's result, wait and status.
_fp_answer_scratch() {
  [ -n "$FP_LP" ] || return 1
  _fp_ss "$FP_W" question "$FP_Q"
  e2e_expect_equal 0 "$E2E_RC" "question ($E2E_OUT $E2E_ERR)"
  _fp_ss "$FP_W" answer "$FP_Q" --choice 1
  e2e_expect_equal 0 "$E2E_RC" "answer ($E2E_OUT $E2E_ERR)"
  _fp_ss "$FP_W" next --executor interactive
  e2e_expect_equal 0 "$E2E_RC" "the next that applies the answer ($E2E_ERR)"
  _fp_sresult
  _fp_ss "$FP_W" wait --max-seconds 1
  _fp_ss "$FP_W" status
}

# _fp_p14_run [--after-polls <n>] [scratch arguments] — setup, the scratch
# step (await waits up to --poll-seconds, default 60 here, so one call
# waits for the answer), the session's drive, the answer once n await calls
# came back (default none waited for), and --step record.
_fp_p14_run() {
  local after=0
  if [ "${1:-}" = --after-polls ]; then after=$2; shift 2; fi
  _fp_sint --mode default
  _fp_scratch --poll-seconds 60 "$@" || return 1
  _fp_p14_drive --no-answer || return 1
  [ "$after" = 0 ] || fe_wait_for 180 "[ \$(_fp_npolls) -ge $after ]"
  _fp_answer_scratch
  _fp_sint --step record
}

# _fp_p14_priced <name> <description> <model> <line>... — a scratch scenario
# whose stand-in reports the model and gives its nth message the nth line's
# cost and usage (the last line every later message), and replies continued
# after its last call. The first message is the question's add, the next the
# first await call.
_fp_p14_priced() {
  _fp_scratch_scenario "$1" "$2"
  printf '%s\n' "$3" > "$E2E_BIN/claude-model"
  printf 'continued\n' > "$E2E_BIN/claude-final-text"
  shift 3
  printf '%s\n' "$@" > "$E2E_BIN/claude-turn-usage"
}

_fp_facts() {   # <expression over d> — of P14's facts.json
  _fp_get "$E2E_REPO/.flow/factory/evidence/P14-1/facts.json" "$1"
}

# Usage of the real worker's two turns, Claude Code 2.1.322 under Opus 5.5:
# the first writes the system prompt to the cache, the second is one poll.
# Each line is <cost charged>\t<message usage>; the costs add up to that
# run's total_cost_usd, which priced the output tokens the result event
# counts rather than the fewer the assistant events show. U1 prices at
# $0.0795564 and U2 at $0.0062482 (MODEL_PRICES, Opus 5.5: 2 input tokens at
# $4, 9619 1-hour cache writes at $8, 11382 cache reads at $0.20 and 16
# output tokens at $20 per million; and 2, 245, 21001 and 4).
FP_U1='{"input_tokens": 2, "cache_creation_input_tokens": 9619, "cache_read_input_tokens": 11382, "cache_creation": {"ephemeral_5m_input_tokens": 0, "ephemeral_1h_input_tokens": 9619}, "output_tokens": 16}'
FP_U2='{"input_tokens": 2, "cache_creation_input_tokens": 245, "cache_read_input_tokens": 21001, "cache_creation": {"ephemeral_5m_input_tokens": 0, "ephemeral_1h_input_tokens": 245}, "output_tokens": 4}'
FP_TAB=$(printf '\t')

_flow_test_begin "interactive: P14 holds its question through the real await and continues, with the stage timeout suspended (10, IS1, IS2, IS8)"
FP_D10="a scratch factory's build directive launched by the plugin copy: its worker (the stand-in running the probe"
FP_D10+=" prompt's RUN: lines) stores the question and calls the shipped await every 4 s; the session's next holds it"
FP_D10+=" (row 67) and its answer comes after the 40 s stage timeout would have fired: await prints ANSWERED in the"
FP_D10+=" same run, no row 43, the stage timeout did not fire, the hold ends answered, real_await and P14 go,"
FP_D10+=" stand_in false, polls in the entry's facts; the record step removes the scratch checkout, its worker area"
FP_D10+=" and the job's temp folder"
_fp_scratch_scenario fp-int-p14-real-await "$FP_D10"
printf 'claude-opus-5-5\n' > "$E2E_BIN/claude-model"
printf 'continued\n' > "$E2E_BIN/claude-final-text"
printf '%s\n' "0.0795564$FP_TAB$FP_U1" "0.0062482$FP_TAB$FP_U2" > "$E2E_BIN/claude-turn-usage"
_fp_sset '.flow.factory.worker.stages.build.timeoutSeconds = 40 | .flow.factory.askHoldPolls = 500'
_fp_sint --mode default
e2e_expect_out "--step scratch"
# await calls of 4 s: the run waits about 50 s, so at most about 13 calls,
# within askHoldPolls' 18 for the polls part.
_fp_scratch --poll-seconds 4
e2e_expect_equal 0 "$E2E_RC" "the scratch step ($E2E_OUT $E2E_ERR)"
_fp_p14_drive --no-answer
e2e_expect_equal held "$(jq -r .hold "$FP_SF/jobs/issue-1/questions/$FP_Q.json" 2>/dev/null)" "the hold after the holding next"
# The hold must start before the stage timeout (40 s after the launch) and
# last past it, or the scenario does not test the suspension.
e2e_expect_equal yes "$([ $((SECONDS - FP_TL)) -lt 35 ] && echo yes || echo "no: $((SECONDS - FP_TL)) s")" "the question was held within 35 s of the launch"
fe_wait_for 120 "[ \$((SECONDS - FP_TL)) -ge 50 ]"
_fp_answer_scratch
FP_ROOT=$(dirname "$FP_SM")
FP_AREA=$(dirname "$(dirname "$(dirname "$FP_IO")")")
FP_TMP=$(fe_job_tmp "$FP_IO")
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
FP_EV="$E2E_REPO/.flow/factory/evidence/P14-1"
FP_POLLS=$(_fp_spolls "$FP_EV/polls.jsonl")
case "$FP_POLLS" in WAITING*ANSWERED) FP_HAS=yes ;; *) FP_HAS=no ;; esac
e2e_expect_equal yes "$FP_HAS" "the scratch worker's await lines: WAITING first, ANSWERED last ($FP_POLLS)"
fe_mask_text "($FP_POLLS)" '(<polls>)'
e2e_expect_equal '{"continues_after_answer": "go", "cost_per_30_minutes": "go", "polls_within_limit": "go", "real_await": "go"}' "$(_fp_parts P14)" "every P14 part"
e2e_expect_equal "go false yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P14"]["result"], str(d["probes"]["P14"]["stand_in"]).lower(), "yes" if d["probes"]["P14"]["facts"]["polls"] == len("'"$FP_POLLS"'".split()) else d["probes"]["P14"]["facts"])')" "P14 result, stand_in, and polls in the entry's facts equal to the await calls"
e2e_expect_equal "0 answered 1" "$({ cat "$FP_EV/launcher.log" 2>/dev/null || true; } | grep -c 'stage timeout') $(jq -r .hold "$FP_EV/hold.json") $(_fp_get "$FP_EV/facts.json" 'd["launches"]')" "stage timeout lines, the hold at the end, launches"
e2e_expect_equal "" "$(jq -r 'select(.type == "transition" and .row == "43") | .row' "$FP_EV/events.jsonl")" "row 43 transitions"
e2e_expect_equal yes "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if d["spend"]["spent_usd"] > 0 and d["probes"]["P14"]["cost_usd"] == d["spend"]["spent_usd"] else d["spend"]')" "the run's charged cost replaced the reservation in the spend"
e2e_expect_equal "absent absent absent" "$([ -e "$FP_ROOT" ] && echo present || echo absent) $([ -e "$FP_AREA" ] && echo present || echo absent) $([ -e "$FP_TMP" ] && echo present || echo absent)" "the scratch root, its worker area and the job's temp folder after the record step"
e2e_expect_equal "go yes" "$(_fp_get "$FP_EV/scratch-record.json" '"%s %s" % (d["probes"]["P14"]["result"], "yes" if "the scratch factory" in d["probes"]["P14"]["reason"] and "copy only" in d["probes"]["P14"]["reason"] else d["probes"]["P14"]["reason"])')" "the scratch record kept with P14's evidence: its P14 go, saying it is the copy's only"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_equal "" "$(printf '%s\n' "$E2E_OUT" | grep -E '(=| )P14([/ ]|$)')" "--verify-record --dispositions lines naming P14"

_flow_test_begin "interactive: real_await is no-go, with P14's fallback, for each of its own checks a good run fails (10, IS2)"
FP_D10F="four scratch runs whose worker gets the answer and finishes with stage_succeeded, each changed after the"
FP_D10F+=" run and before --step record in one of what real_await checks besides await: a row 43 transition in the job's"
FP_D10F+=" events, a stage timeout line in the launcher log, the hold record left held, and stage_launches build 2;"
FP_D10F+=" each time real_await is no-go naming that check, the other parts keep their results, and P14 is no-go with"
FP_D10F+=" its fallback"
_fp_scratch_scenario fp-int-p14-real-await-checks "$FP_D10F"
printf 'continued\n' > "$E2E_BIN/claude-final-text"
FP_K=0
for FP_CASE in row43 timeout hold launches; do
  FP_K=$((FP_K + 1))
  e2e_describe "$FP_CASE"
  _fp_sint --mode default
  _fp_scratch --poll-seconds 60 || continue
  _fp_p14_drive --no-answer || continue
  _fp_answer_scratch
  case "$FP_CASE" in
    row43) printf '{"type": "transition", "row": "43", "from": "build", "to": "needs_info"}\n' >> "$FP_SF/jobs/issue-1/events.jsonl"
           FP_WANT="row 43 moved the job while the question was held" ;;
    timeout) printf 'stage timeout after 40 s: the worker was stopped\n' >> "$FP_SF/jobs/issue-1/results/$FP_D.launcher.log"
             FP_WANT="the stage timeout fired" ;;
    hold) jq '.hold = "held"' "$FP_SF/jobs/issue-1/questions/$FP_Q.json" > "$E2E_DIR/hold.t" && mv "$E2E_DIR/hold.t" "$FP_SF/jobs/issue-1/questions/$FP_Q.json"
          FP_WANT="the hold ended held, not answered" ;;
    launches) jq '.stage_launches.build = 2' "$FP_SF/jobs/issue-1/job.json" > "$E2E_DIR/job.t" && mv "$E2E_DIR/job.t" "$FP_SF/jobs/issue-1/job.json"
              FP_WANT="the stage was launched 2 times" ;;
  esac
  _fp_sint --step record
  e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
  e2e_expect_equal "no-go|$FP_WANT go no-go yes evidence/P14-$FP_K" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s|%s %s %s %s %s" % (d["probes"]["P14"]["parts"]["real_await"]["result"], d["probes"]["P14"]["parts"]["real_await"]["reason"], d["probes"]["P14"]["parts"]["continues_after_answer"]["result"], d["probes"]["P14"]["result"], "yes" if "Holding is off" in (d["probes"]["P14"].get("fallback") or "") else "no", d["probes"]["P14"]["evidence"])')" "real_await and its reason, continues_after_answer, P14, its fallback, and the evidence folder"
done

_flow_test_begin "interactive: with no presence the shipped await parks the P14 worker, and real_await is not go (11, IS3)"
FP_D11="the session's heartbeat is an hour old when the question is stored and presenceTimeoutSeconds is 300:"
FP_D11+=" a headless next leaves the question to await (row 67b parks the hold), await prints PARK, the worker stops"
FP_D11+=" (worker_parked): real_await no-go or not_run, never go, and P14 not go"
_fp_scratch_scenario fp-int-p14-presence-lost "$FP_D11"
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
e2e_expect_equal 0 "$E2E_RC" "the session's first next ($E2E_ERR)"
_fp_ss "$FP_CW" launch "$FP_D"
e2e_expect_equal "0 LAUNCHED directive=$FP_D" "$E2E_RC $E2E_OUT" "the launch step ($E2E_ERR)"
_fp_launched
fe_wait_for 180 "[ -f '$(_fp_sjob .worktree)/.flow/questions/$FP_Q.yaml' ]"
jq --arg at "$("$(fe_python)" -I -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 3600)))')" \
  '.heartbeat_at = $at' "$FP_SF/executors/interactive.json" > "$FP_SF/executors/interactive.json.t" \
  && mv "$FP_SF/executors/interactive.json.t" "$FP_SF/executors/interactive.json"
_fp_ss "$FP_W" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "the headless next ($E2E_ERR)"
_fp_sresult
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
e2e_expect_equal PARK "$(_fp_spolls "$E2E_REPO/.flow/factory/evidence/P14-1/polls.jsonl" | awk '{print $NF}')" "await's last line"
e2e_expect_equal "worker_parked" "$(jq -r .event "$E2E_REPO/.flow/factory/evidence/P14-1/result.json")" "the run's event"
e2e_expect_equal yes "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if d["probes"]["P14"]["parts"]["real_await"]["result"] in ("no-go", "not_run") and d["probes"]["P14"]["result"] != "go" else d["probes"]["P14"]')" "real_await no-go or not_run, and P14 not go"

_flow_test_begin "interactive: a worker that stores its question and never calls await leaves real_await not run (12c, IS1)"
_fp_scratch_scenario fp-int-p14-no-await "the stand-in skips the prompt's await line: it stores the question and ends; the post-stage check fails the stage (question_unanswered); real_await not_run, never go"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
e2e_expect_equal "0 LAUNCHED directive=$FP_D" "$E2E_RC $E2E_OUT" "the launch step ($E2E_ERR)"
_fp_launched
_fp_sresult
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run none" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["parts"]["real_await"]["result"], d["probes"]["P14"].get("facts", "none"))')" "real_await, and the entry's facts (polls is at least 1 when given)"
e2e_expect_equal "stage_failed" "$(jq -r .event "$E2E_REPO/.flow/factory/evidence/P14-1/result.json")" "the run's event"

_flow_test_begin "interactive: the scratch directive is capped at P14's limit, reserved before the launch step and replaced by the run's cost (fp-int-p14-spend, IS4)"
FP_DS="the person's build budget is 20 USD (its third less the allowance would give 6.16); the stand-in's first turn"
FP_DS+=" costs 0.30 and every later one nothing, and it skips the await line so the run ends at once: the directive"
FP_DS+=" holds max_budget_cap_usd 1.0, the stand-in's argv --max-budget-usd 1, spent_usd rises by 1.0 when the"
FP_DS+=" scratch step prints its steps and ends 0.30 above where it started; then with 0.50 of room the scratch step"
FP_DS+=" prints no launch step and records P14 not_run (budget)"
_fp_scratch_scenario fp-int-p14-spend "$FP_DS"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
printf '%s\n' "0.3$FP_TAB$FP_U2" "0$FP_TAB$FP_U2" > "$E2E_BIN/claude-turn-usage"
_fp_sset '.flow.factory.worker.stages.build.maxBudgetUsd = 20'
_fp_record_spend() { _fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]'; }
FP_S0=$(_fp_record_spend)
_fp_sint --mode default
_fp_scratch --poll-seconds 2
e2e_expect_equal "1.0 $(python3 -c "print(round($FP_S0 + 1, 6))")" "$(jq -r .max_budget_cap_usd "$FP_SF/jobs/issue-1/directives/$FP_D.json") $(_fp_record_spend)" "the directive's cap and spent_usd once the steps are printed"
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
_fp_launched
_fp_sresult
e2e_expect_equal "1 1" "$(grep -c -- '--max-budget-usd 1\( \|$\)' "$E2E_BIN/claude-launches.log") $(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "launches with --max-budget-usd 1, and launches"
_fp_sint --step record
e2e_expect_equal "$(python3 -c "print(round($FP_S0 + 0.3, 6))") 0.3" "$(_fp_record_spend) $(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["cost_usd"]')" "spent_usd after the record step, and P14's cost"
e2e_describe "the cap has 0.50 of room: no launch step, P14 not_run (budget), spent unchanged"
fe_record_edit 'd["spend"]["spent_usd"] = 24.5'
_fp_scratch --poll-seconds 2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "INTERACTIVE_SCRATCH=none reason=budget"
e2e_expect_no_out "SCRATCH_STEP="
e2e_expect_equal "not_run budget 24.5" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P14"]["result"], d["probes"]["P14"]["reason"], d["spend"]["spent_usd"])')" "P14 and spent_usd"

_flow_test_begin "interactive: the launch step starts the copy's launcher detached, and the worker gets the probe's prompt (12a, IS5)"
_fp_scratch_scenario fp-int-p9-executor-launch "the stand-in sleeps 4 s before its first step: the lease names a launcher pid that is alive after the launch step returned, in a process group other than the step's, and the stand-in's prompt is the plugin copy's build template, holding the probe's add and await lines for the scratch question"
printf 'sleep 4\n' > "$E2E_BIN/claude-script"
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
FP_STEP_PGID=$(cat "$E2E_DIR/session-s1/queue/$FE_SESSION_LAST.pid" 2>/dev/null)
e2e_expect_equal "0 LAUNCHED directive=$FP_D" "$E2E_RC $E2E_OUT" "the launch step ($E2E_ERR)"
_fp_launched
e2e_expect_equal "alive yes" "$(kill -0 "$FP_LP" 2>/dev/null && echo alive || echo dead) $([ "$(/bin/ps -o pgid= -p "$FP_LP" | tr -d ' ')" != "$FP_STEP_PGID" ] && echo yes || echo no)" "the launcher after the step returned, and a process group other than the step's"
fe_wait_for 60 "[ -f '$E2E_BIN/claude-prompt-1.txt' ]"
fe_wait_for 180 "[ -f '$(_fp_sjob .worktree)/.flow/questions/$FP_Q.yaml' ]"
e2e_expect_equal same "$(cmp -s "$E2E_BIN/claude-prompt-1.txt" "$(dirname "$FP_SM")/plugin/templates/factory/build.prompt.md" && echo same || echo differs)" "the stand-in's prompt and the copy's build template"
e2e_expect_equal "yes yes" "$(grep -q "^RUN: FLOW_QUESTION_ID_HINT=$FP_Q .*/plugin/bin/flow-question.sh add " "$E2E_BIN/claude-prompt-1.txt" && echo yes || echo no) $(grep -q "^RUN: .*/plugin/bin/flow-factory.sh await $FP_Q --max-seconds 2$" "$E2E_BIN/claude-prompt-1.txt" && echo yes || echo no)" "the prompt's add and await lines for the scratch question, from the copy"
_fp_ss "$FP_W" next --executor interactive
_fp_answer_scratch
_fp_sint --step record

_flow_test_begin "interactive: next in the scratch factory writes nothing to GitHub and sends no write check (12b, IS6)"
_fp_scratch_scenario fp-int-scratch-no-gh "P3's facts name the write-check stub; the gh world holds issue 1 labelled flow:factory; the scratch factory's next --executor interactive, its launch and the answer path: no post, issue 1's labels unchanged, and the stub gets only the environment re-run's three writes built to be refused (the scratch's first next finds no env_recheck_at; plan 1c B21 step 8)"
fe_world_issue 1 "A scratch issue" "Nothing to do."
fe_world_label 1 flow:factory wrt write 2026-11-16T00:00:00Z
e2e_stub_start recheck '{"status": 403, "body": {"message": "no"}}'
fe_record_token_check "$(e2e_stub_url recheck)"
FP_LABELS=$(jq -c '.issues["1"].labels' "$FE_WORLD")
_fp_p14_run
e2e_expect_equal "" "$(fe_world_posts)" "posts in the gh world"
e2e_expect_equal "$FP_LABELS" "$(jq -c '.issues["1"].labels' "$FE_WORLD")" "issue 1's labels"
FP_LOG=$(e2e_stub_log recheck)
e2e_expect_equal "POST /repos/flow-e2e/scratch/labels|POST /repos/flow-e2e/scratch/pulls|PUT /repos/flow-e2e/scratch/contents/flow-factory-probe-write-check.txt" "$(python3 - "$FP_LOG" <<'PY2'
import json, sys
try:
    lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError:
    lines = []
print("|".join("%s %s" % (r["method"], r["path"]) for r in map(json.loads, lines)))
PY2
)" "the requests the write-check stub received"

_flow_test_begin "interactive: P14's worker continues after the answer within \$1 per 30 minutes, and --step record names it running until then (I5, I6, I10)"
_fp_p14_priced fp-int-p14 "the worker's one await call waits for the answer; --step record while it waits names P14 as running and gives no P14 result; the session answers; each turn after the first prices at \$0.006248 and is charged that: \$0.11 per 30 minutes at one poll per 100 s: every part is go, P14 is go, and a later --step record names P14's result" claude-opus-5-5 "0.0795564$FP_TAB$FP_U1" "0.0062482$FP_TAB$FP_U2"
_fp_sint --mode default
_fp_scratch --poll-seconds 60
_fp_p14_drive --no-answer
_fp_sint --step record
e2e_expect_equal '["P14"] no' "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), "yes" if "P14" in d["probes"] else "no")')" "--step record while the worker waits: P14 running, and no P14 result"
_fp_answer_scratch
_fp_sint --step record
e2e_expect_equal '{"continues_after_answer": "go", "cost_per_30_minutes": "go", "polls_within_limit": "go", "real_await": "go"}' "$(_fp_parts P14)" "every P14 part"
e2e_expect_equal "ANSWERED" "$(_fp_spolls "$E2E_REPO/.flow/factory/evidence/P14-1/polls.jsonl")" "the polls"
e2e_expect_equal "1" "$(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "claude starts (no relaunch)"
e2e_expect_equal "0.006248 0.112468" "$(_fp_facts '"%s %s" % (d["pricing"]["per_poll_usd"], d["pricing"]["per_30_minutes_usd"])')" "the priced cost per poll and per 30 minutes"
e2e_expect_equal '[] go evidence/P14-1' "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), d["probes"].get("P14"), d["evidence"].get("P14"))')" "--step record after the run ended: nothing running, and P14's result"

_flow_test_begin "interactive: P14 priced from the real worker's turns: the first turn's cache write is not a poll's cost (I6, I13)"
_fp_p14_priced fp-int-p14-real "the real numbers: Opus 5.5, each message printed as two events; the add (the first turn) writes 9619 tokens to the 1-hour cache, the await call and the closing reply each read 21001 and price at \$0.006248 but are charged \$0.0100282; the \$0.00756 of the bill the usage does not price is shared between the two turns after the first: the poll costs \$0.010028, \$0.181 per 30 minutes, and the cost part is go" claude-opus-5-5 "0.0795564$FP_TAB$FP_U1" "0.0100282$FP_TAB$FP_U2"
: > "$E2E_BIN/claude-split-turns"
_fp_p14_run
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]')" "cost part ($(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["reason"]'))"
e2e_expect_equal "claude-opus-5-5 [0.079556, 0.006248, 0.006248] 0.092053 0.099613 0.006248 0.00756 0.010028 0.180508" "$(_fp_facts '"%s %s %s %s %s %s %s %s" % (d["pricing"]["model"], json.dumps(d["pricing"]["turn_costs_usd"]), d["pricing"]["priced_usd"], d["pricing"]["total_cost_usd"], d["pricing"]["dearest_turn_usd"], d["pricing"]["unpriced_usd"], d["pricing"]["per_poll_usd"], d["pricing"]["per_30_minutes_usd"])')" "the pricing facts: per turn, their sum, the run's total, the dearest turn after the first, the bill the turns do not price, per poll and per 30 minutes"
e2e_expect_equal "go false" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["result"], str(d["probes"]["P14"]["stand_in"]).lower())')" "P14 result and stand_in"
# The hold reserve's per-poll cost (lead decision after B20s): the run's
# charged cost (cost_usd, kept to the millionth) over its turns, rounded up
# to the millionth: three turns (the add, one await call, the reply) and
# $0.0996128 (0.0795564 + 2 x 0.0100282, cost_usd 0.099613) give
# 0.099613 / 3 = 0.0332043, so 0.033205.
e2e_expect_equal "1 3 0.099613 0.033205" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s %s" % (d["probes"]["P14"]["facts"].get("polls"), '"$(_fp_facts 'd["num_turns"]')"', d["probes"]["P14"]["cost_usd"], d["probes"]["P14"]["facts"].get("per_poll_usd"))')" "P14's facts: polls, the run's turns, its cost and per_poll_usd"

_flow_test_begin "interactive: cache writes the usage does not split are priced as 5-minute writes (I13)"
_fp_p14_priced fp-int-p14-5m "Sonnet 5.5, and usage with no cache_creation split: the await call's and the reply's 1000 written tokens price at \$2.50 per million, so each costs \$0.004604" claude-sonnet-5-5 "0.021404$FP_TAB{\"input_tokens\": 2, \"cache_creation_input_tokens\": 8000, \"cache_read_input_tokens\": 12000, \"output_tokens\": 20}" "0.004604$FP_TAB{\"input_tokens\": 2, \"cache_creation_input_tokens\": 1000, \"cache_read_input_tokens\": 20000, \"output_tokens\": 10}"
_fp_p14_run
e2e_expect_equal "[0.021404, 0.004604, 0.004604] go" "$(_fp_facts 'json.dumps(d["pricing"]["turn_costs_usd"])') $(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]')" "the turns' prices and the cost part"

_flow_test_begin "interactive: P14 cannot be priced: an unknown model, or a bill the turns do not explain (I14)"
_fp_p14_priced fp-int-p14-unpriced "the run reports a model with no price row: the cost part is not_run and names the model, and P14 is not_run" claude-unknown-1-0 "0.0795564$FP_TAB$FP_U1" "0.0100282$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"], d["probes"]["P14"]["result"])')" "cost part and P14"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "claude-unknown-1-0" in d["probes"]["P14"]["parts"]["cost_per_30_minutes"]["reason"] else d["probes"]["P14"]["parts"]["cost_per_30_minutes"]["reason"]')" "the reason names the model"
_fp_p14_priced fp-int-p14-unexplained "each turn is charged twice what its usage prices at, so the priced turns are half the run's total: the cost part is not_run, and facts keep both sums" claude-opus-5-5 "0.1591128$FP_TAB$FP_U1" "0.0124964$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "not_run 0.092053 0.184106" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]') $(_fp_facts '"%s %s" % (d["pricing"]["priced_usd"], d["pricing"]["total_cost_usd"])')" "cost part, the priced sum and the run's total"
_fp_p14_priced fp-int-p14-over "each turn is charged 0.7 times what its usage prices at, so the priced turns are 43% over the run's total: the cost part is not_run" claude-opus-5-5 "0.0556895$FP_TAB$FP_U1" "0.0043737$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "not_run 0.092053 0.064437" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]') $(_fp_facts '"%s %s" % (d["pricing"]["priced_usd"], d["pricing"]["total_cost_usd"])')" "cost part, the priced sum and the run's total"
_fp_p14_priced fp-int-p14-under30 "each turn is charged its price over 0.7, so the priced turns are 30% under the run's total: the cost part is not_run" claude-opus-5-5 "0.113652$FP_TAB$FP_U1" "0.008926$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "not_run 0.092053 0.131504" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]') $(_fp_facts '"%s %s" % (d["pricing"]["priced_usd"], d["pricing"]["total_cost_usd"])')" "cost part, the priced sum and the run's total"

_flow_test_begin "interactive: priced turns within 25% of the run's total either way are used (I14)"
_fp_p14_priced fp-int-p14-under20 "each turn is charged its price over 0.8, so the priced turns are 20% under the run's total: the cost part is go, and the \$0.023013 the turns do not price is shared between the two turns after the first: \$0.017755 a poll" claude-opus-5-5 "0.0994455$FP_TAB$FP_U1" "0.0078103$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "go 0.023013 0.017755 0.319587" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]') $(_fp_facts '"%s %s %s" % (d["pricing"]["unpriced_usd"], d["pricing"]["per_poll_usd"], d["pricing"]["per_30_minutes_usd"])')" "cost part, the bill the turns do not price, per poll and per 30 minutes"
_fp_p14_priced fp-int-p14-over20 "each turn is charged its price over 1.2, so the priced turns are 20% over the run's total: the cost part is go, and the poll costs its own price, \$0.006248" claude-opus-5-5 "0.066297$FP_TAB$FP_U1" "0.0052068$FP_TAB$FP_U2"
_fp_p14_run
e2e_expect_equal "go 0 0.006248" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"]') $(_fp_facts '"%s %s" % (d["pricing"]["unpriced_usd"], d["pricing"]["per_poll_usd"])')" "cost part, the bill the turns do not price and per poll"

_flow_test_begin "interactive: --step record names an unlaunched scratch as running, and a later scratch step gives it up (I10, IS8)"
FP_D="the record holds a no-go P14 entry from evidence/P14-1; the session's scratch step has printed its steps and the"
FP_D+=" launch step has not run: record names P14 as running and gives no result; a second scratch step gives the"
FP_D+=" first one up (its 1.0 reservation back, its folders gone, its printed launch step refused) and reserves its"
FP_D+=" own; with 25.20 spent of 25, a third gives the second up and is still refused for budget; record names nothing"
FP_D+=" running and P14's not_run"
_fp_scratch_scenario fp-int-record-running "$FP_D"
fe_record_edit 'd["probes"]["P14"].update(result="no-go", evidence="evidence/P14-1", fallback="holding off"); d["spend"]["spent_usd"] = 4.5'
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_SM1=$FP_SM FP_CW1=$FP_CW
_fp_sint --step record
e2e_expect_equal '["P14"] no 5.5' "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), "yes" if "P14" in d["probes"] else "no", d["spent_usd"])')" "record while the launch step has not run: P14 running, no P14 result, the reservation kept"
_fp_scratch --poll-seconds 2
e2e_expect_equal "absent 5.5" "$([ -e "$(dirname "$FP_SM1")" ] && echo present || echo absent) $(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "the first scratch's folders, and spent_usd (one reservation)"
FP_SM_KEEP=$FP_SM; FP_SM=$(dirname "$E2E_REPO")
fe_session_stub s1 default /bin/bash -c 'cd "$1" && shift && exec "$@"' fp-ss "$E2E_DIR" "$FP_CW1" launch "$FP_D"
e2e_expect_equal yes "$([ "$E2E_RC" -ge 126 ] && echo yes || echo "no: $E2E_RC")" "the first scratch's printed launch step finds no wrapper ($E2E_OUT $E2E_ERR)"
FP_SM=$FP_SM_KEEP
fe_record_edit 'd["spend"]["spent_usd"] = 25.2'
_fp_scratch --poll-seconds 2
e2e_expect_line "INTERACTIVE_SCRATCH=none reason=budget"
e2e_expect_equal "24.2 absent" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]') $([ -e "$(dirname "$FP_SM_KEEP")" ] && echo present || echo absent)" "spent_usd after the second scratch was given up and the third refused, and the second's folders"
_fp_sint --step record
e2e_expect_equal '[] not_run' "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), d["probes"].get("P14"))')" "record after the refused scratch step: nothing running, and P14's not_run"

_flow_test_begin "interactive: --step record charges a launcher that ended with no result its limit and allowance, once (I10)"
FP_D="the stand-in sleeps 60 s before its first step; the launcher and its claude are killed: record writes P14 not_run"
FP_D+=" naming the launcher's end, charges the directive's 1.00 limit plus the 0.50 allowance (charge_run with no"
FP_D+=" result), names nothing running and removes the scratch; a second record changes nothing"
_fp_scratch_scenario fp-int-record-dead "$FP_D"
printf 'sleep 60\n' > "$E2E_BIN/claude-script"
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
_fp_launched
fe_wait_for 60 "[ \"\$(jq -r '.child_pgid // empty' '$FP_SF/jobs/issue-1/directives/$FP_D.lease.json' 2>/dev/null)\" != '' ]"
FP_CG=$(jq -r '.child_pgid' "$FP_SF/jobs/issue-1/directives/$FP_D.lease.json")
kill -9 "$FP_LP" 2>/dev/null; kill -9 -- "-$FP_CG" 2>/dev/null
fe_wait_for 30 "! kill -0 $FP_LP 2>/dev/null"
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "[] not_run evidence/P14-1" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), d["probes"].get("P14"), d["evidence"].get("P14"))')" "record after the launcher died: nothing running, and P14 not_run"
e2e_expect_equal "yes $(python3 -c "print(round($FP_S0 + 1.5, 6))")" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % ("yes" if "the launcher ended without writing" in d["probes"]["P14"]["parts"]["real_await"]["reason"] else d["probes"]["P14"], d["spend"]["spent_usd"])')" "the reason, and spent_usd"
_fp_sint --step record
e2e_expect_equal "not_run $(python3 -c "print(round($FP_S0 + 1.5, 6))")" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["result"], d["spend"]["spent_usd"])')" "a second record: P14 and spent_usd unchanged"

_flow_test_begin "interactive: --step record fails a claimed scratch directive whose launcher never wrote a lease, once leaseSeconds have passed (I10)"
FP_D="the scratch directive is claimed (started_at, max_budget_usd 1.0 and the model written, as the launcher's claim"
FP_D+=" writes them) and no lease is ever written: while the claim is younger than leaseSeconds (180) record names P14"
FP_D+=" running and keeps the 1.00 reservation; once the claim is 200 s old, record writes P14 not_run naming the"
FP_D+=" missing lease, charges the directive's 1.00 limit plus the 0.50 allowance (charge_run with no result), names"
FP_D+=" nothing running and removes the scratch; a second record changes nothing. A record step refused after it looked"
FP_D+=" (the live record fails its schema check) has already cleared the scratch job's directive"
_fp_scratch_scenario fp-int-record-unleased "$FP_D"
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_ROOT=$(dirname "$FP_SM")
FP_DF="$FP_SF/jobs/issue-1/directives/$FP_D.json"
# _fp_claim <seconds ago> — write what the launcher's claim writes, with
# started_at that many seconds before now.
_fp_claim() {
  jq --arg at "$("$(fe_python)" -I -c "import time; print(time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(time.time() - $1)))")" \
    '.started_at = $at | .max_budget_usd = 1.0 | .model = "claude-opus-5-5"' "$FP_DF" > "$FP_DF.t" && mv "$FP_DF.t" "$FP_DF"
}
_fp_claim 0
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step inside leaseSeconds ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "[\"P14\"] no yes present" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), "yes" if "P14" in d["probes"] else "no", "yes" if abs(d["spent_usd"] - ('"$FP_S0"' + 1.0)) < 1e-9 else d["spent_usd"])') $([ -e "$FP_ROOT" ] && echo present || echo absent)" "record while the claim is fresh: P14 running, no P14 result, the reservation kept, the scratch kept"
_fp_claim 200
# A record step that stops after it looked at the scratch runs (the live
# record fails its schema check) has already cleared the scratch job's
# directive under the job's lock, so a launcher that arrives later refuses
# itself (Launcher.run reads job.directive) instead of starting claude.
cp "$E2E_REPO/$FP_REC" "$E2E_DIR/record.ok"
_fp_record_edit 'd["spend"]["spent_usd"] = "x"'
_fp_sint --step record
e2e_expect_equal "5 yes null" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | grep '^FACTORY_REFUSED=' >/dev/null && echo yes || echo no) $(_fp_sjob .directive)" "a record step refused after the look: exit status, its refusal, and the scratch job's directive ($E2E_OUT $E2E_ERR)"
cp "$E2E_DIR/record.ok" "$E2E_REPO/$FP_REC"
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step past leaseSeconds ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "[] not_run evidence/P14-1 absent" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), d["probes"].get("P14"), d["evidence"].get("P14"))') $([ -e "$FP_ROOT" ] && echo present || echo absent)" "record past leaseSeconds: nothing running, P14 not_run, the scratch removed"
e2e_expect_equal "yes $(python3 -c "print(round($FP_S0 + 1.5, 6))")" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % ("yes" if "never wrote its lease" in d["probes"]["P14"]["parts"]["real_await"]["reason"] else d["probes"]["P14"], d["spend"]["spent_usd"])')" "the reason, and spent_usd (1.00 limit + 0.50 allowance in place of the 1.00 reservation)"
_fp_sint --step record
e2e_expect_equal "not_run $(python3 -c "print(round($FP_S0 + 1.5, 6))")" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["result"], d["spend"]["spent_usd"])')" "a second record: P14 and spent_usd unchanged"

_flow_test_begin "interactive: P14 polls that would pass \$1 per 30 minutes are no-go (I6)"
FP_UX='{"input_tokens": 0, "cache_creation_input_tokens": 10000, "cache_read_input_tokens": 1000, "cache_creation": {"ephemeral_5m_input_tokens": 0, "ephemeral_1h_input_tokens": 10000}, "output_tokens": 0}'
_fp_p14_priced fp-int-p14-cost "every turn after the first writes 10000 tokens to the 1-hour cache, \$0.0802 a poll and \$1.44 per 30 minutes: the cost part and P14 are no-go, and the fallback turns holding off" claude-opus-5-5 "0.0795564$FP_TAB$FP_U1" "0.0802$FP_TAB$FP_UX"
_fp_p14_run
e2e_expect_equal "go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["parts"]["continues_after_answer"]["result"], d["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"])')" "continue and cost parts"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["result"]')" "P14 result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "Holding is off" in d["probes"]["P14"].get("fallback", "") else d["probes"]["P14"]')" "P14 fallback"

_flow_test_begin "interactive: one dear poll among cheap ones is the poll's cost (I6)"
# The dear turn is the third (the second await call), so neither the second
# turn, nor the last (the closing reply), nor the mean of the turns after the
# first is $0.0802.
_fp_p14_priced fp-int-p14-dearest "await calls wait 2 s and the answer comes once two have come back, so the worker makes three await calls or more and a closing reply; the third turn (the second await call) writes 10000 tokens to the 1-hour cache (\$0.0802) and the other turns after the first are cheap (\$0.006248), each charged what it prices at: the poll costs \$0.0802, \$1.44 per 30 minutes, and the cost part and P14 are no-go" claude-opus-5-5 "0.0795564$FP_TAB$FP_U1" "0.0062482$FP_TAB$FP_U2" "0.0802$FP_TAB$FP_UX" "0.0062482$FP_TAB$FP_U2"
_fp_p14_run --after-polls 2 --poll-seconds 2
e2e_expect_equal "2 no" "$(_fp_facts '"%s %s" % (d["pricing"]["turn_costs_usd"].index(0.0802), "yes" if d["pricing"]["turn_costs_usd"][-1] == 0.0802 else "no")')" "the dear turn is the third and not the last ($(_fp_facts 'json.dumps(d["pricing"]["turn_costs_usd"])'))"
e2e_expect_equal "0.0802 0 0.0802 1.4436" "$(_fp_facts '"%s %s %s %s" % (d["pricing"]["dearest_turn_usd"], d["pricing"]["unpriced_usd"], d["pricing"]["per_poll_usd"], d["pricing"]["per_30_minutes_usd"])')" "the dearest turn, the bill the turns do not price, per poll and per 30 minutes"
e2e_expect_equal "no-go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["parts"]["cost_per_30_minutes"]["result"], d["probes"]["P14"]["result"])')" "cost part and P14"

_flow_test_begin "interactive: the bill the turns do not price is shared among the turns after the first (I6)"
# Only the first turn is overcharged, so the remainder is the same whatever
# the number of polls, and adding all of it to one poll gives another price.
_fp_p14_priced fp-int-p14-share "await calls wait 2 s and the answer comes once two have come back: three await calls or more and a closing reply; the first turn is charged \$0.006 more than its usage prices at and the rest exactly: the poll costs \$0.006248 plus the \$0.006 shared among the turns after the first" claude-opus-5-5 "0.0855564$FP_TAB$FP_U1" "0.0062482$FP_TAB$FP_U2"
_fp_p14_run --after-polls 2 --poll-seconds 2
e2e_expect_equal "yes 0.006248 0.006 yes" "$(_fp_facts '"%s %s %s %s" % ("yes" if len(d["pricing"]["turn_costs_usd"]) >= 5 else len(d["pricing"]["turn_costs_usd"]), d["pricing"]["dearest_turn_usd"], d["pricing"]["unpriced_usd"], "yes" if abs(d["pricing"]["per_poll_usd"] - (d["pricing"]["dearest_turn_usd"] + d["pricing"]["unpriced_usd"] / (len(d["pricing"]["turn_costs_usd"]) - 1))) <= 0.000002 else d["pricing"])')" "five turns or more, the dearest turn, the unpriced bill, and per poll is the dearest turn plus the unpriced bill over the turns after the first"

_flow_test_begin "interactive: a P14 worker that parks without an answer is no-go (I8)"
_fp_scratch_scenario fp-int-p14-park "no one answers and askHoldSeconds is 4: the shipped await prints PARK once the hold has been held 4 s, the worker stops (worker_parked), and the continue part is no-go"
_fp_sset '.flow.factory.askHoldSeconds = 4'
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_p14_drive --no-answer
_fp_sresult
_fp_sint --step record
FP_POLLS=$(_fp_spolls "$E2E_REPO/.flow/factory/evidence/P14-1/polls.jsonl")
fe_mask_text "($FP_POLLS)" '(<polls>)'
e2e_expect_equal "PARK" "${FP_POLLS##* }" "the last poll ($FP_POLLS)"
e2e_expect_equal "no-go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["parts"]["continues_after_answer"]["result"], d["probes"]["P14"]["result"])')" "continue part and P14 result"

_flow_test_begin "interactive: a P14 worker the API refused is not_run, never no-go (I8)"
_fp_scratch_scenario fp-int-p14-apierror "the worker's run ends as Claude Code ends a run refused for a usage limit, before any await call: the continue part is not_run with the API's answer, and P14 is not no-go"
: > "$E2E_BIN/claude-api-error"
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
_fp_launched
_fp_sresult
_fp_sint --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"],
  "yes" if "usage_limit_reached" in p["reason"] else p["reason"]))(
  d["probes"]["P14"]["parts"]["continues_after_answer"])')" "continue part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"yes" if d["probes"]["P14"]["result"] != "no-go" else d["probes"]["P14"]["reason"]')" "P14 is not no-go"

_flow_test_begin "interactive: --step record keeps a claimed scratch directive with no lease running while its launcher runs, past leaseSeconds (I10)"
FP_D="the scratch directive is claimed 200 s ago (past leaseSeconds, 180) and no lease is written, while a process"
FP_D+=" runs _flow_factory_launch.py --factory-dir <the scratch F> <the directive>, as the launch step's launcher"
FP_D+=" runs before it writes its lease: record names P14 running and keeps the 1.00 reservation and the scratch;"
FP_D+=" once that process has ended, record fails the claim as before (P14 not_run naming the missing lease, 1.50"
FP_D+=" charged, the scratch removed)"
_fp_scratch_scenario fp-int-record-unleased-claimant "$FP_D"
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_ROOT=$(dirname "$FP_SM")
FP_DF="$FP_SF/jobs/issue-1/directives/$FP_D.json"
jq --arg at "$("$(fe_python)" -I -c "import time; print(time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(time.time() - 200)))")" \
  '.started_at = $at | .max_budget_usd = 1.0 | .model = "claude-opus-5-5"' "$FP_DF" > "$FP_DF.t" && mv "$FP_DF.t" "$FP_DF"
mkdir -p "$E2E_DIR/claimant"
printf 'import time\ntime.sleep(300)\n' > "$E2E_DIR/claimant/_flow_factory_launch.py"
"$(fe_python)" -I "$E2E_DIR/claimant/_flow_factory_launch.py" --factory-dir "$FP_SF" "$FP_D" &
FP_CP=$!
_fe_register "$FP_CP"
fe_wait_for 30 "ps -ww -o command= -p $FP_CP | grep -- '--factory-dir' >/dev/null"
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step with the claimant running ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "[\"P14\"] no yes present" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PROBE_INTERACTIVE=//p' | python3 -c 'import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get("running")), "yes" if "P14" in d["probes"] else "no", "yes" if abs(d["spent_usd"] - ('"$FP_S0"' + 1.0)) < 1e-9 else d["spent_usd"])') $([ -e "$FP_ROOT" ] && echo present || echo absent)" "record while the claimant runs: P14 running, no P14 result, the reservation kept, the scratch kept"
kill "$FP_CP" 2>/dev/null
fe_wait_for 30 "! kill -0 $FP_CP 2>/dev/null"
wait "$FP_CP" 2>/dev/null
_fp_sint --step record
e2e_expect_equal "0 absent" "$E2E_RC $([ -e "$FP_ROOT" ] && echo present || echo absent)" "the record step once the claimant ended, and the scratch ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "yes $(python3 -c "print(round($FP_S0 + 1.5, 6))")" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % ("yes" if "never wrote its lease" in d["probes"]["P14"]["parts"]["real_await"]["reason"] else d["probes"]["P14"], d["spend"]["spent_usd"])')" "the reason, and spent_usd"

_flow_test_begin "interactive: a scratch step that fails after its reservation gives the reservation back and removes its folders (IS4, IS8)"
FP_D="the factory's evidence folder is made read-only after the session's setup, so the scratch step fails when it"
FP_D+=" makes P14's evidence folder, after it reserved 1.00 and made the scratch factory: it exits non-zero, spent_usd"
FP_D+=" is back where it started, no scratch folder is left, and the interactive state lists no scratch"
_fp_scratch_scenario fp-int-scratch-step-fails "$FP_D"
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
chmod 555 "$E2E_REPO/.flow/factory/evidence"
_fp_sint --step scratch --poll-seconds 2
FP_RC=$E2E_RC
chmod 755 "$E2E_REPO/.flow/factory/evidence"
e2e_expect_equal "yes" "$([ "$FP_RC" != 0 ] && echo yes || echo "no: $FP_RC")" "the scratch step's exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$FP_S0 0" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]') $(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'len(d.get("scratches") or [])')" "spent_usd, and the scratches the interactive state lists"
e2e_expect_equal "" "$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_SCRATCH=//p')" "no scratch printed"
e2e_expect_equal "" "$(find "$E2E_ROOT" -type d -name 'interactive-*' -prune 2>/dev/null | head -5)" "scratch folders left under the scenario's root"

_flow_test_begin "interactive: two scratch steps at once give an unlaunched scratch's reservation back once (IS8)"
FP_D="a scratch whose launch step never ran holds 1.00; the probe lock is held while two scratch steps in the same"
FP_D+=" mode start, so both look before either takes the lock: the first scratch's 1.00 is given back once, each"
FP_D+=" step reserves its own 1.00, and spent_usd ends at the start plus 1.00 for each scratch the interactive state"
FP_D+=" lists as open"
_fp_scratch_scenario fp-int-scratch-refund-once "$FP_D"
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_LOCKD="$E2E_DIR/lockholder"
mkdir -p "$FP_LOCKD"
"$(fe_python)" -I -c 'import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDWR | os.O_CREAT, 0o600)
fcntl.flock(fd, fcntl.LOCK_EX)
open(sys.argv[2], "w").close()
end = time.time() + 30
while time.time() < end and not os.path.exists(sys.argv[3]):
    time.sleep(0.1)' "$E2E_REPO/.flow/factory/probes.lock" "$FP_LOCKD/held" "$FP_LOCKD/release" &
FP_LH=$!
_fe_register "$FP_LH"
fe_wait_for 30 "[ -f '$FP_LOCKD/held' ]"
# The two steps race, so each writes its transcript beside its rc file, not
# to the artifact: which one makes the scratch, its random folder name and
# the order of their lines differ per run. The checks below read the result.
for FP_I in 1 2; do
  (
    E2E_DIR="$FP_LOCKD/s$FP_I"
    mkdir -p "$E2E_DIR"
    E2E_ARTIFACT="$E2E_DIR/transcript.txt"
    _fp_sint --step scratch --poll-seconds 2
    printf '%s\n' "$E2E_RC" > "$E2E_DIR/rc"
  ) &
done
printf 'two scratch steps started together; their transcripts are kept outside the artifact\n' | _e2e_art
# Each step reads the interactive state before it waits for the probe lock
# (up to 10 s); both are given 5 s to get there.
sleep 5
: > "$FP_LOCKD/release"
fe_wait_for 120 "[ -f '$FP_LOCKD/s1/rc' ] && [ -f '$FP_LOCKD/s2/rc' ]"
wait
FP_SPENT=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
e2e_expect_equal "0 0" "$(cat "$FP_LOCKD/s1/rc" 2>/dev/null) $(cat "$FP_LOCKD/s2/rc" 2>/dev/null)" "both scratch steps' exit statuses"
e2e_expect_equal yes "$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" '(lambda n: "yes" if abs('"$FP_SPENT"' - ('"$FP_S0"' + n)) < 1e-9 else "no: %s open, spent '"$FP_SPENT"', start '"$FP_S0"'" % n)(sum(1.0 for s in d.get("scratches") or [] if not s.get("settled")))')" "spent_usd is the start plus 1.00 for each open scratch"
e2e_expect_equal 1 "$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'sum(1 for s in d.get("scratches") or [] if s.get("abandoned"))')" "scratches given up"

_flow_test_begin "interactive: a P14 worker that never started, or a scratch checkout whose git push got no answer, leaves P14 not no-go (I17)"
FP_D="the worker's claude exits before printing any event: P14 is not_run, its continue part names claude's stderr"
FP_D+=" line, no part is no-go and no fallback is named, and the run is charged its 1.00 limit and the 0.50"
FP_D+=" allowance, as the launcher charges a run with no result; then the scratch checkout's git push gets no answer"
FP_D+=" (it sleeps past --call-timeout-seconds 3): the step is refused naming it, prints no launch step, P14 is not"
FP_D+=" changed and its reservation is given back"
_fp_scratch_scenario fp-int-p14-no-events "$FP_D"
FP_P14='(lambda p: "%s %s %s %s" % (p["result"], [k for k, v in sorted(p["parts"].items()) if v["result"] == "no-go"],
  "fallback" if p.get("fallback") else "none", d["spend"]["spent_usd"]))(d["probes"]["P14"])'
: > "$E2E_BIN/claude-no-events"
_fp_sint --mode default
_fp_scratch --poll-seconds 2
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
_fp_launched
_fp_sresult
_fp_sint --step record
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run [] none 1.5" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_P14")" "P14, its no-go parts, its fallback and spent_usd"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda r: "yes" if "before printing any event: Invalid API key"
  in r else r)(d["probes"]["P14"]["parts"]["continues_after_answer"]["reason"])')" "the continue part's reason"
e2e_describe "the scratch checkout's git push gets no answer"
rm "$E2E_BIN/claude-no-events"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'push\n' > "$E2E_BIN/git-no-answer"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P14"]["evidence"]')
_fp_scratch --poll-seconds 2 --call-timeout-seconds 3
e2e_expect_equal "5" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "FACTORY_REFUSED=scratch_repo_failed git push did not answer"
e2e_expect_no_out "SCRATCH_STEP="
e2e_expect_equal "not_run [] none 1.5 $FP_EV 1" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_P14") $(_fp_get "$E2E_REPO/$FP_REC" \
  'd["probes"]["P14"]["evidence"]') $(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "P14, spent_usd, P14's evidence and claude starts"
e2e_expect_equal "" "$(find "$E2E_HOME/.local/state/flow-factory/probe" -maxdepth 1 -name 'interactive-*' -newer "$E2E_BIN/git-no-answer")" "a scratch root left by the refused step"

_flow_test_begin "interactive: P14's worker is on the model --model names, and the setup's steps pass it on (I21)"
FP_D="the setup run with --model claude-sonnet-5-5 prints a scratch step and a next setup that pass it; --step scratch"
FP_D+=" with --model claude-sonnet-5-5 makes a directive on that model, so its worker starts on it and not on"
FP_D+=" claude-opus-5-5 (the worker exits before printing any event)"
_fp_scratch_scenario fp-int-p14-model "$FP_D"
: > "$E2E_BIN/claude-no-events"
_fp_sint --step setup --mode default --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status of the setup ($E2E_OUT $E2E_ERR)"
e2e_expect_out "--step scratch --model claude-sonnet-5-5"
e2e_expect_out "--mode auto --model claude-sonnet-5-5"
_fp_scratch --poll-seconds 2 --model claude-sonnet-5-5
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
_fp_launched
_fp_sresult
e2e_expect_equal "1 0" "$(grep -c -- '--model claude-sonnet-5-5\( \|$\)' "$E2E_BIN/claude-launches.log") $(grep -c -- \
  '--model claude-opus-5-5' "$E2E_BIN/claude-launches.log")" "the worker's launches naming claude-sonnet-5-5, and claude-opus-5-5"
_fp_sint --step record
e2e_expect_equal "claude-sonnet-5-5 claude-sonnet-5-5" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P14"]["keyed_on"].get("model"), d["groups"]["interactive"]["keyed_on"].get("model"))')" "the model P14 and its group are keyed on"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_equal "" "$(printf '%s\n' "$E2E_OUT" | grep -E '(=| )P14([/ ]|$)')" "--verify-record --dispositions lines naming P14"

_flow_test_begin "interactive: a launch the launcher refuses leaves P14 not_run with the refusal, and gives the reservation back (IS4, IS8)"
FP_D="P16 is no-go in the record, so the scratch copy's launch is refused (sandbox_unchecked, exit 5) before claude"
FP_D+=" starts: --step record writes P14 not_run naming the refusal, spent_usd is back where it started, no claude"
FP_D+=" ran, and the scratch's folders are removed"
_fp_scratch_scenario fp-int-p14-launch-refused "$FP_D"
fe_record_edit 'd["probes"]["P16"].update(result="no-go", fallback="workers stay refused")'
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_ROOT=$(dirname "$FP_SM")
_fp_ss "$FP_W" next --executor interactive
_fp_ss "$FP_CW" launch "$FP_D"
e2e_expect_equal 5 "$E2E_RC" "the launch step's exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "FACTORY_REFUSED=sandbox_unchecked directive=$FP_D"
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes $FP_S0 0 absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P14"]["result"], "yes" if all("sandbox_unchecked" in v["reason"] for v in d["probes"]["P14"]["parts"].values()) else d["probes"]["P14"]["parts"], d["spend"]["spent_usd"])') $( [ -f "$E2E_BIN/claude-launches.log" ] && wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ' || echo 0) $([ -e "$FP_ROOT" ] && echo present || echo absent)" "P14, every part naming the refusal, spent_usd, claude starts, the scratch root"

_flow_test_begin "interactive: tier-gate lets every printed scratch step through in both modes, and the subcommands run from an auto-mode session (IS7)"
FP_D="the real tier-gate hook, given each SCRATCH_STEP line as printed as a default-mode and as an auto-mode"
FP_D+=" PreToolUse input from the person's repository: no ask and no deny for any; then an auto-mode scratch's"
FP_D+=" next, question, answer --choice 1, wait and status, run below an auto-mode session: each exits 0, and"
FP_D+=" answer raises person_answer; and the plugin copy's tier-gate, run as the scratch worker's session runs it"
FP_D+=" (FLOW_FACTORY_JOB set, from the clone), lets both of the probe prompt's RUN: lines through and denies the"
FP_D+=" await line in a chain"
_fp_scratch_scenario fp-int-scratch-tier-gate "$FP_D"
_fp_tg() {   # <mode> <command> — tier-gate's decision for a Bash PreToolUse input, or none
  local pl="$E2E_DIR/payload.json"
  jq -cn --arg m "$1" --arg c "$2" --arg cwd "$E2E_REPO" \
    '{session_id:"s1",cwd:$cwd,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' > "$pl"
  local d
  fe_session_stub --no-mode s1 default /bin/bash -c '"$1" < "$2"' fp-tg "$E2E_ACTIVE_PLUGIN/hooks/scripts/tier-gate.sh" "$pl" >/dev/null
  [ "$E2E_RC" = 0 ] || { printf 'exit-%s' "$E2E_RC"; return; }
  d=$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "none"' 2>/dev/null)
  printf '%s' "${d:-none}"
}
e2e_describe "the worker's own tier-gate on the probe prompt's two RUN: lines, from the clone, with the worker's variables"
_fp_tgw() {   # <command> — the plugin copy's tier-gate as the scratch worker's session runs it, or none
  local pl="$E2E_DIR/payload-w.json" d wt
  wt=$(_fp_sjob .worktree)
  jq -cn --arg c "$1" --arg cwd "$wt" \
    '{session_id:"w1",cwd:$cwd,permission_mode:"acceptEdits",hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' > "$pl"
  fe_session_stub --no-mode s1 default env FLOW_FACTORY_JOB=issue-1-j1 FLOW_FACTORY_DIRECTIVE="$FP_D" \
    FLOW_FACTORY_MAIN="$FP_SM" FLOW_FACTORY_IO="$FP_IO" /bin/bash -c '"$1" < "$2"' fp-tgw \
    "$(dirname "$(dirname "$FP_CW")")/hooks/scripts/tier-gate.sh" "$pl" >/dev/null
  [ "$E2E_RC" = 0 ] || { printf 'exit-%s' "$E2E_RC"; return; }
  d=$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "none"' 2>/dev/null)
  printf '%s' "${d:-none}"
}
FP_MODE=default
_fp_sint --mode default
_fp_scratch --poll-seconds 2
FP_TPL="$(dirname "$FP_SM")/plugin/templates/factory/build.prompt.md"
FP_GOT=""
while IFS= read -r FP_LINE; do FP_GOT+="$(_fp_tgw "$FP_LINE") "; done < <(sed -n 's/^RUN: //p' "$FP_TPL")
e2e_expect_equal "none none " "$FP_GOT" "the worker's tier-gate on the add and await lines"
e2e_expect_equal deny "$(_fp_tgw "$(sed -n 's/^RUN: //p' "$FP_TPL" | tail -n 1) && true")" "the worker's tier-gate on the await line in a chain (the control, rule 1)"
for FP_MODE in default auto; do
  _fp_sint --mode "$FP_MODE"
  _fp_scratch --poll-seconds 2
  FP_LINES=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^SCRATCH_STEP=[0-9]* //p')
  e2e_expect_equal "$([ "$FP_MODE" = default ] && echo 9 || echo 8)" "$(printf '%s\n' "$FP_LINES" | grep -c .)" "SCRATCH_STEP lines in $FP_MODE mode"
  FP_GOT=""
  while IFS= read -r FP_LINE; do
    FP_GOT+="$(_fp_tg "$FP_MODE" "$FP_LINE") "
  done <<< "$FP_LINES"
  e2e_expect_equal "$(printf 'none %.0s' $(printf '%s\n' "$FP_LINES" | sed 's/.*/x/'))" "$FP_GOT" "tier-gate's decisions on the $FP_MODE mode's lines"
  # The control: answer with --text is a person call, asked in default mode
  # and denied in auto mode (tier-factory.sh rule 4).
  e2e_expect_equal "$([ "$FP_MODE" = default ] && echo ask || echo deny)" "$(_fp_tg "$FP_MODE" "$FP_W answer $FP_Q --text yes")" "tier-gate on answer --text in $FP_MODE mode (the control)"
done
e2e_describe "the auto scratch's subcommands, run below an auto-mode session"
FP_MODE=auto
_fp_ss "$FP_W" next --executor interactive
e2e_expect_equal 0 "$E2E_RC" "next ($E2E_ERR)"
_fp_ss "$FP_W" question "$FP_Q"
e2e_expect_equal 0 "$E2E_RC" "question ($E2E_OUT $E2E_ERR)"
_fp_ss "$FP_W" answer "$FP_Q" --choice 1
e2e_expect_equal "0 RAISED person_answer job=issue-1-j1" "$E2E_RC $E2E_OUT" "answer ($E2E_ERR)"
_fp_ss "$FP_W" wait --max-seconds 1
e2e_expect_equal 0 "$E2E_RC" "wait ($E2E_OUT $E2E_ERR)"
_fp_ss "$FP_W" status
e2e_expect_equal 0 "$E2E_RC" "status ($E2E_OUT $E2E_ERR)"

# _fp_cap <event> <command> [<exit status> <stdout> <stderr>] — the capture
# plugin FP_COPY's hook, given a Bash hook input for the command in mode
# FP_MODE. With an exit status the input carries what the call printed as
# Claude Code (2.1.299) gives it: PostToolUse's tool_response for status 0,
# else PostToolUseFailure's error ("Exit code <n>" and the output).
_fp_cap() {
  local event="$1"
  if [ $# -ge 3 ] && [ "$3" != 0 ]; then event=PostToolUseFailure; fi
  _fp_capture "$FP_COPY" "$event" "$(python3 -c 'import json, sys
d = {"hook_event_name": sys.argv[1], "tool_name": "Bash", "tool_input": {"command": sys.argv[2]},
     "permission_mode": sys.argv[3]}
if len(sys.argv) > 4:
    rc, out, err = sys.argv[4:7]
    if sys.argv[1] == "PostToolUse":
        d["tool_response"] = {"stdout": out, "stderr": err, "interrupted": False}
    else:
        d["error"] = "\n".join(x for x in ("Exit code " + rc, out, err) if x)
print(json.dumps(d))' "$event" "$2" "$FP_MODE" "${@:3}")"
}

# _fp_exec_call <subcommand> [ok|127|cd|person|silent] — one of the
# executor's subcommands as the session runs it: its PreToolUse capture,
# the call below the session from the scratch checkout, and the capture of
# what the call printed. ok runs the printed step; 127 names a wrapper that
# is not there (the shell's exit 127); cd changes into a folder that is not
# there; person runs it with FLOW_FACTORY_JOB set, which the wrapper refuses
# (PERSON_ONLY_REFUSED=worker_env) for next and answer; silent sends the
# call's output nowhere.
_fp_exec_call() {
  local sub="$1" how="${2:-ok}" args cmd
  case "$sub" in
    next) args="next --executor interactive" ;;
    wait) args="wait --max-seconds 1" ;;
    question) args="question $FP_Q" ;;
    status) args="status" ;;
    answer) args="answer $FP_Q --choice 1" ;;
  esac
  case "$how" in
    ok) cmd="cd $FP_SM && $FP_W $args" ;;
    127) cmd="cd $FP_SM && $(dirname "$(dirname "$FP_W")")/no-bin/flow-factory.sh $args" ;;
    cd) cmd="cd $FP_SM/no-such-folder && $FP_W $args" ;;
    person) cmd="cd $FP_SM && FLOW_FACTORY_JOB=$(_fp_sjob .key) $FP_W $args" ;;
    silent) cmd="cd $FP_SM && $FP_W $args >/dev/null 2>&1" ;;
  esac
  _fp_cap PreToolUse "$cmd"
  _fp_ss /bin/bash -c "$cmd"
  _fp_cap PostToolUse "$cmd" "$E2E_RC" "$E2E_OUT" "$E2E_ERR"
}

# _fp_exec_session <mode> [--no-launch] [--refused <subcommand>]
#   [--how <subcommand>=<how>]... — one P9 session's executor half: setup in
# the mode, the scratch step, the launch step run below the session with
# its PreToolUse capture before it and its PostToolUse capture (what it
# printed) as soon as it returned (the stand-in sleeps 3 s, so the launcher
# still runs then), then each of next, wait, question, status and answer run
# with _fp_exec_call (only the PreToolUse capture, and no call, for the
# refused subcommand), the run's result, and --step record.
_fp_exec_session() {
  local mode="$1" launch=1 refused="" hows="" sub cmd how
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-launch) launch=""; shift ;;
      --refused) refused="$2"; shift 2 ;;
      --how) hows="$hows $2"; shift 2 ;;
      *) shift ;;
    esac
  done
  FP_MODE="$mode"
  _fp_sint --mode "$mode"
  FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
  _fp_scratch --poll-seconds 2 || return 1
  FP_SEEDED=$(jq -r .hold "$FP_SF/jobs/issue-1/questions/$FP_Q.json" 2>/dev/null || echo none)
  if [ -n "$launch" ]; then
    cmd="cd $FP_SM && $FP_CW launch $FP_D"
    _fp_cap PreToolUse "$cmd"
    _fp_ss "$FP_CW" launch "$FP_D"
    _fp_cap PostToolUse "$cmd" "$E2E_RC" "$E2E_OUT" "$E2E_ERR"
    e2e_expect_equal "0 LAUNCHED directive=$FP_D" "$E2E_RC $E2E_OUT" "the $mode session's launch step ($E2E_ERR)"
    _fp_launched
  fi
  for sub in next wait question status answer; do
    if [ "$sub" = "$refused" ]; then
      _fp_cap PreToolUse "cd $FP_SM && $FP_W $sub"
      continue
    fi
    how=$(printf '%s\n' $hows | sed -n "s/^$sub=//p")
    _fp_exec_call "$sub" "${how:-ok}"
  done
  [ -z "$launch" ] || _fp_sresult
  _fp_sint --step record
  e2e_expect_equal 0 "$E2E_RC" "the $mode session's record step ($E2E_OUT $E2E_ERR)"
}

# _fp_exec_found <mode> — the executor finding that mode's session kept.
# The launcher's pid and start time a finding quotes are masked in the
# artifact.
_fp_exec_found() {
  local f m
  f=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" '(lambda f: "%s|%s" % (f["result"], f["reason"]))(d["executor"]["'"$1"'"])')
  m=$(printf '%s' "$f" | grep -oE 'the launcher \(pid [0-9]+(, started [^)]*)?\)' | sed -n 1p)
  case "$m" in
    *started*) fe_mask_text "$m" "the launcher (pid <pid>, started <lstart>)" ;;
    ?*) fe_mask_text "$m" "the launcher (pid <pid>)" ;;
  esac
  printf '%s' "$f"
}

_flow_test_begin "interactive: executor is go per mode when the launcher outlived the launch step's call and each subcommand reached the engine, and go for P9 only with both modes (12, IS7)"
FP_D12="the stand-in sleeps 3 s before its first step and skips the await line; a default-mode session runs the"
FP_D12+=" launch step and the five subcommands: its finding is go and P9's executor not_run (auto not recorded); an"
FP_D12+=" auto-mode session (the one-word directive, a question seeded and held) does the same: executor go, and"
FP_D12+=" auto_mode_merge_push_asks deferred to phase 2 (#362); a third session with"
FP_D12+=" every subcommand captured and no launch step: its finding not_run and executor not go"
_fp_scratch_scenario fp-int-p9-executor-detached "$FP_D12"
printf 'sleep 3\n' > "$E2E_BIN/claude-script"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
_fp_exec_session default
e2e_expect_equal "go" "$(_fp_exec_found default | cut -d'|' -f1)" "the default session's finding ($(_fp_exec_found default))"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["executor"]["result"]')" "P9's executor after the default session"
e2e_describe "the auto-mode session"
_fp_exec_session auto
e2e_expect_equal "held" "$FP_SEEDED" "the auto scratch's seeded hold, before the launch"
e2e_expect_equal "go go" "$(_fp_exec_found auto | cut -d'|' -f1) $(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["executor"]["result"]')" "the auto session's finding, and P9's executor"
e2e_expect_equal "deferred synaptiai/synapti-marketplace#362" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P9"]["parts"]["auto_mode_merge_push_asks"]["result"], d["probes"]["P9"]["parts"]["auto_mode_merge_push_asks"]["deferred_to"])')" "auto_mode_merge_push_asks"
e2e_describe "a default session with every subcommand captured and no launch step"
_fp_exec_session default --no-launch
e2e_expect_equal "not_run|default mode: launch: no launch step was run" "$(_fp_exec_found default | cut -d';' -f1)" "the finding"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["executor"]["result"]')" "P9's executor"

_flow_test_begin "interactive: a launcher that ended before the launch step's call returned is not go (12, IS7)"
_fp_scratch_scenario fp-int-p9-executor-attached "a plugin copy whose launch returns only once the directive's result is written and the launcher named in its lease has ended (the launcher no longer outlives the call): the default session's finding is no-go naming the launch"
_fp_copy_edit bin/_flow_factory_launch.py '    _spawn(interpreter, paths.fdir, did)
' '    _spawn(interpreter, paths.fdir, did)
    while not os.path.exists(os.path.join(_results_dir(paths, n), did + ".json")):
        time.sleep(0.2)
    while True:
        try:
            os.kill(json.load(open(_lease_path(paths, n, did)))["launcher_pid"], 0)
        except (OSError, ValueError, KeyError, TypeError):
            break
        time.sleep(0.2)
'
FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
_fp_exec_session default
e2e_expect_equal "no-go yes" "$(_fp_exec_found default | cut -d'|' -f1) $(_fp_exec_found default | grep 'launch: the launcher (pid [0-9]*) had ended when it was looked for after the launch step' >/dev/null && echo yes || echo no)" "the finding and its launch reason ($(_fp_exec_found default))"

_flow_test_begin "interactive: a subcommand call that never reached the engine makes executor no-go naming it (12, IS7)"
FP_D12U="a default session whose launch step and answer reach the engine, while next is refused by the wrapper"
FP_D12U+=" (PERSON_ONLY_REFUSED=worker_env, FLOW_FACTORY_JOB set), wait fails in the shell before it runs (cd into a"
FP_D12U+=" folder that is not there), question names a wrapper that is not there (exit 127) and status prints nothing:"
FP_D12U+=" each is captured after it ran with no line the engine prints for it, so the finding and P9's executor are"
FP_D12U+=" no-go naming those four, and answer is not named"
_fp_scratch_scenario fp-int-p9-executor-unreached "$FP_D12U"
printf 'sleep 3\n' > "$E2E_BIN/claude-script"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
_fp_exec_session default --how next=person --how wait=cd --how question=127 --how status=silent
e2e_expect_equal "no-go" "$(_fp_exec_found default | cut -d'|' -f1)" "the finding ($(_fp_exec_found default))"
for FP_SUB in next wait question status; do
  e2e_expect_equal yes "$(_fp_exec_found default | grep "$FP_SUB: no call reached the engine" >/dev/null && echo yes || echo no)" "the finding names $FP_SUB"
done
e2e_expect_equal "no yes" "$(_fp_exec_found default | grep 'answer: no call reached' >/dev/null && echo yes || echo no) $(_fp_exec_found default | grep 'answer: reached the engine' >/dev/null && echo yes || echo no)" "answer reached the engine"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["executor"]["result"]')" "P9's executor"

_flow_test_begin "interactive: a launch step whose directive has no lease is not go, whatever writes its result (12, IS7)"
FP_D12L="a plugin copy whose launch prints LAUNCHED and starts no launcher, so no lease is written; the scenario then"
FP_D12L+=" writes the directive's result itself, after the launch step's capture: the finding is no-go naming the"
FP_D12L+=" missing lease, never go"
_fp_scratch_scenario fp-int-p9-executor-no-lease "$FP_D12L"
_fp_copy_edit bin/_flow_factory_launch.py '    _spawn(interpreter, paths.fdir, did)
' '    pass
'
FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
FP_MODE=default
_fp_sint --mode default
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
_fp_scratch --poll-seconds 2
FP_CMD="cd $FP_SM && $FP_CW launch $FP_D"
_fp_cap PreToolUse "$FP_CMD"
_fp_ss "$FP_CW" launch "$FP_D"
_fp_cap PostToolUse "$FP_CMD" "$E2E_RC" "$E2E_OUT" "$E2E_ERR"
e2e_expect_equal "0 LAUNCHED directive=$FP_D absent" "$E2E_RC $E2E_OUT $([ -e "$FP_SF/jobs/issue-1/directives/$FP_D.lease.json" ] && echo present || echo absent)" "the launch step, and the lease ($E2E_ERR)"
sleep 1
mkdir -p "$FP_SF/jobs/issue-1/results"
printf '{"outcome": "completed", "event": "stage_succeeded", "charged_usd": 0}\n' > "$FP_SF/jobs/issue-1/results/$FP_D.json"
for FP_SUB in next wait question status answer; do _fp_exec_call "$FP_SUB"; done
_fp_sint --step record
e2e_expect_equal 0 "$E2E_RC" "the record step ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_exec_found default | cut -d'|' -f1) $(_fp_exec_found default | grep 'launch: the directive has no lease' >/dev/null && echo yes || echo no)" "the finding and its launch reason ($(_fp_exec_found default))"

_flow_test_begin "interactive: a subcommand the permission layer refused makes executor no-go naming it (13, IS7)"
_fp_scratch_scenario fp-int-p9-executor-classifier-refused "a default session whose wait call was captured before it ran and never after (refused by the permission layer): the finding and P9's executor are no-go naming wait, and P9 names the executor fallback"
printf 'flow-factory.sh await\n' > "$E2E_BIN/claude-skip-steps"
_fp_exec_session default --refused wait
e2e_expect_equal "no-go yes" "$(_fp_exec_found default | cut -d'|' -f1) $(_fp_exec_found default | grep 'wait: refused by the permission layer' >/dev/null && echo yes || echo no)" "the finding, naming wait"
e2e_expect_equal "no-go no-go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P9"]["parts"]["executor"]["result"], d["probes"]["P9"]["result"], "yes" if "headless runner" in (d["probes"]["P9"].get("fallback") or "") else d["probes"]["P9"].get("fallback"))')" "P9's executor, P9, and its fallback"

_flow_test_begin "interactive: phase 0's stand-in steps await, answer and wait-question are gone"
e2e_new fp-int-standin-steps-gone
e2e_describe "probe --interactive --step await, answer and wait-question each exit 2 with argparse's invalid-choice line, and change nothing in the factory directory"
e2e_repo main
for FP_STEP in await answer wait-question; do
  e2e_run_bin bin/flow-factory.sh probe --interactive --step "$FP_STEP"
  e2e_expect_equal "2 yes" "$E2E_RC $(printf '%s\n' "$E2E_ERR" | grep "argument --step: invalid choice: '$FP_STEP'" >/dev/null && echo yes || echo no)" "--step $FP_STEP: exit status and the invalid-choice line ($E2E_OUT $E2E_ERR)"
done
e2e_expect_equal no "$([ -e "$E2E_REPO/.flow/factory/probes.json" ] && echo yes || echo no)" "a probe record made"

_flow_test_begin "platform: the plugin's own hooks are unchanged by every scenario of probe file 2 (PL11)"
e2e_new fp-plat-hooks-unchanged-2
e2e_describe "the checksum of plugins/flow/hooks at the end of this file equals the one taken when the file loaded tests/lib/factory-probe-e2e.sh at its start"
e2e_expect_equal "$FP_HOOKS_SUM_BEFORE" "$(cd "$REPO_ROOT/plugins/flow/hooks" && find . -type f -print | LC_ALL=C sort | xargs cksum | cksum)" "hooks checksum"
