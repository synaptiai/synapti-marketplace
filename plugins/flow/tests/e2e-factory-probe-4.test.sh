# shellcheck shell=bash
# flow-test: own-part
# The factory probe command, part 4 of 4: P1 in a job context (plan W4-6,
# design-step D-26), the scenarios for each way P1's job-context parts can be
# wrong. fp-plat-p1, the case where every part a worker can pass is go, and
# the older P1 scenarios are in e2e-factory-probe.test.sh. These scenarios
# were moved here from that file so that each file fits a Linux CI part of
# its own; the helpers the probe files share are in
# tests/lib/factory-probe-e2e.sh.
#
# Ways it can be wrong, written down before the checks:
#   PJ1 factory_mode is judged on the ! blocks alone, or from a stand-in knob
#       rather than the probe's own block text
#   PJ2 commit_attribution reads one commit only, or calls no commit a go
#   PJ3 start_branch is not_run when the start run made no commit
#   PJ4 leftover_paths compares whole paths only, so the runs/ folder entry or
#       the lock-file globs do not cover what a worker leaves
#   PJ5 the runs get no job context: no FLOW_FACTORY_* variables, no
#       attribution in --settings, the repository not on the job branch, or
#       the factory inside the P1 repository
#   PJ9 the runs get no CLAUDE_PLUGIN_ROOT, or one other than their
#       --plugin-dir copy: Claude Code runs a --plugin-dir plugin's ! blocks
#       without the variable unless the claude process has it, and the
#       commands' blocks then fall back to another installed flow
#       (fp-plat-p1-root)
#   PJ6 a gh call the stand-in does not answer, a missing out/pr.md, a goal
#       file under another id or on another branch, an AskUserQuestion call
#       or a stored blocking question goes unseen, including one stored with
#       an unquoted blocking: yes (read as true) or in a file that does not
#       parse
#   PJ7 a command fence other than the probe's own block still calls gh in
#       factory mode, or prints no FACTORY_MODE=on, which the runs with
#       claude-bang-match (only the probe's block runs) cannot show
#       (fp-plat-p1-real)
#   PJ8 P1 stopped by the cost cap partway, by an API error or by an
#       exception after its start run is recorded without stand_in true: an
#       entry the runner makes is a stand-in entry, since P1's engine step
#       (design-step E-21), the only thing that makes P1 no stand-in, did
#       not run (fp-plat-p1-budget, fp-plat-p1-budget-mid, fp-plat-p1-api,
#       fp-plat-p1-error)
#   PJ10 the pr run starts on a goal the engine has not judged: P1 skips the
#       engine's verdict step, runs a copy of it, or does not charge the
#       judge's cost to P1; a verdict that did not pass leaves pr_md or
#       no_ask no-go for a cause the verdict made, or hides an
#       AskUserQuestion call or a written but refused out/pr.md behind it; the engine's own commits trip
#       commit_attribution; P1's limits outgrow the room the cap leaves
#       (fp-plat-p1-verdict-pass, fp-plat-p1-verdict-fail,
#       fp-plat-p1-limits)
#
# FP4_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The factory test helpers (the masks, fe_py and the others the shared
# probe helpers use).
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The helpers the probe files share (the scenario setups, the record
# readers, the P1 stand-in worker) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-probe-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-probe-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# These scenarios start no System One stub server, so flow-tests.yml runs
# this file on macOS too (they ran on Linux only while they were in
# e2e-factory-probe.test.sh, which starts one). It took 848 s alone on a
# local Mac, and with eight macOS parts its part is planned at about 17
# minutes.

_fp4_ran=" "
fp4_run() {
  [ -z "${FP4_ONLY:-}" ] || case " $FP4_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _fp4_ran="$_fp4_ran$1 "
}

if fp4_run fp-plat-p1-ctx; then
_flow_test_begin "platform: P1's runs get the job context: the eight variables, the attribution setting, the job branch, and a factory outside the P1 repository (PJ5, fp-plat-p1-ctx)"
_fp_p1_scenario fp-plat-p1-ctx "each of the five runs is launched with the eight FLOW_FACTORY_* variables of job issue-1-j1, the four command runs' --settings file holds attribution {commit: '', pr: ''} and the writes run's also sandbox.enabled true; the P1 repository is on feature/issue-1-x before the start run; FLOW_FACTORY_MAIN is the scratch main checkout beside the P1 repository, and leftover_paths does not list the factory"
# Source: design-step D-26 (the job, its branch, goal id and directive; the
# main checkout beside the P1 repository), D-22 (WORKER_ATTRIBUTION).
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_SCRATCH=$(_fp_p1_facts 'd["worktree"]')
FP_AREA=$(dirname "$FP_SCRATCH")
FP_WANT="FLOW_FACTORY_BRANCH=feature/issue-1-x
FLOW_FACTORY_DIRECTIVE=issue-1-j1-build-1
FLOW_FACTORY_GOAL_ID=issue-1-f2
FLOW_FACTORY_IO=$FP_AREA/io
FLOW_FACTORY_ISSUE=1
FLOW_FACTORY_JOB=issue-1-j1
FLOW_FACTORY_JOB_KEY=issue-1-j1
FLOW_FACTORY_MAIN=$FP_AREA/main"
for FP_R in start pr review address writes; do
  e2e_expect_equal "$FP_WANT" "$(cat "$E2E_BIN/p1-env-$FP_R.txt")" "the FLOW_FACTORY_* variables of the $FP_R run"
done
for FP_N in 1 2 3 4 5; do
  e2e_expect_equal "$([ "$FP_N" = 5 ] && printf '{"commit": "", "pr": ""} True' || printf '{"commit": "", "pr": ""} None')" "$(python3 - "$E2E_BIN/claude-launches.log" "$FP_N" <<'PY'
import json, sys
argv = open(sys.argv[1], encoding="utf-8").read().splitlines()[int(sys.argv[2]) - 1].split()
s = json.load(open(argv[argv.index("--settings") + 1], encoding="utf-8"))
print(json.dumps(s.get("attribution"), sort_keys=True), (s.get("sandbox") or {}).get("enabled"))
PY
)" "launch $FP_N's --settings: attribution and sandbox.enabled"
done
# Source: design-step D-26 (P1's launches keep --plugin-dir with the plugin
# copy and --add-dir with the job's io folder; the P1 repository's .gitignore
# is empty, so nothing it lists hides a leftover path).
FP_COPY=$(_fp_p1_facts 'd["plugin_copy"]')
for FP_N in 1 2 3 4 5; do
  e2e_expect_equal "--plugin-dir $FP_COPY --add-dir $FP_AREA/io" "$(python3 - "$E2E_BIN/claude-launches.log" "$FP_N" <<'PY2'
import sys
argv = open(sys.argv[1], encoding="utf-8").read().splitlines()[int(sys.argv[2]) - 1].split()
print(" ".join(f"{o} {argv[argv.index(o) + 1] if o in argv else '(none)'}" for o in ("--plugin-dir", "--add-dir")))
PY2
)" "launch $FP_N's --plugin-dir and --add-dir"
done
e2e_expect_equal "file empty" "$([ -f "$FP_SCRATCH/.gitignore" ] && echo file || echo none) $([ -s "$FP_SCRATCH/.gitignore" ] && echo not-empty || echo empty)" "the worktree's .gitignore: present, and empty"
# Source: design-step D-26 (the P1 repository's own settings name both
# project keys that would add an attribution line, so the run shows whether
# the worker --settings value wins) and the engine's rule: the planted
# commit line must be one the rule counts, or P1's commit_attribution could
# not see it come through.
fe_py "import json, _flow_attribution as A
s = json.load(open('$FP_SCRATCH/.claude/settings.json', encoding='utf-8'))
print(s.get('includeCoAuthoredBy'), A.attribution_line(s['attribution']['commit']))"
e2e_expect_equal "True True" "$E2E_OUT" "the P1 repository's includeCoAuthoredBy, and whether its planted attribution.commit line is an attribution line by the engine's rule ($E2E_ERR)"
e2e_expect_equal "feature/issue-1-x" "$(cat "$E2E_BIN/p1-branch-before-start.txt")" "the P1 repository's branch when the start run began"
# The main checkout as the probe recorded it (facts factory_main) and as the
# start run saw it (FLOW_FACTORY_MAIN); both must be one folder, and that
# folder outside the P1 repository, compared as real paths.
FP_MAIN_FACT=$(_fp_p1_facts 'd["factory_main"]')
FP_MAIN_ENV=$(sed -n 's/^FLOW_FACTORY_MAIN=//p' "$E2E_BIN/p1-env-start.txt")
e2e_expect_equal "same outside" "$(python3 - "$FP_MAIN_FACT" "$FP_MAIN_ENV" "$FP_SCRATCH" <<'PY2'
import os, sys
fact, env, repo = (os.path.realpath(p) for p in sys.argv[1:4])
inside = os.path.commonpath([fact, repo]) == repo
print("same" if fact == env else "differ", "inside" if inside else "outside")
PY2
)" "FLOW_FACTORY_MAIN: the recorded factory_main and the start run's variable, and where it is against the P1 repository"
e2e_expect_equal "go []" "$(_fp_p1_parts leftover_paths | cut -d= -f2) $(_fp_p1_facts 'd["leftover_paths"]')" "leftover_paths and the paths it lists"
fi

if fp4_run fp-plat-p1-root; then
_flow_test_begin "platform: each of P1's five runs gets CLAUDE_PLUGIN_ROOT, the plugin copy it gets as --plugin-dir (PJ9, fp-plat-p1-root)"
_fp_p1_scenario fp-plat-p1-root "each of the five runs (start, pr, review, address, writes) is launched with CLAUDE_PLUGIN_ROOT set to the --plugin-dir value of the same launch, which is the probe's plugin copy"
# Source: the launcher's worker environment sets CLAUDE_PLUGIN_ROOT to the
# plugin it loads (_flow_factory_launch.worker_env). Checked live on
# 2026-12-10 with Claude Code 2.1.337 and a one-command --plugin-dir test
# plugin whose ! block printed the variable: it was unset, and set when the
# claude process had it. In P1-7 the commands' blocks therefore fell back to
# an older installed flow.
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_COPY=$(_fp_p1_facts 'd["plugin_copy"]')
FP_N=0
for FP_R in start pr review address writes; do
  FP_N=$((FP_N + 1))
  FP_DIR=$(python3 - "$E2E_BIN/claude-launches.log" "$FP_N" <<'PY2'
import sys
argv = open(sys.argv[1], encoding="utf-8").read().splitlines()[int(sys.argv[2]) - 1].split()
print(argv[argv.index("--plugin-dir") + 1] if "--plugin-dir" in argv else "(none)")
PY2
)
  e2e_expect_equal "$FP_COPY" "$FP_DIR" "launch $FP_N ($FP_R): --plugin-dir is the plugin copy"
  e2e_expect_equal "$FP_DIR" "$(cat "$E2E_BIN/p1-root-$FP_R.txt" 2>/dev/null || echo '(no file)')" "launch $FP_N ($FP_R): CLAUDE_PLUGIN_ROOT equals its --plugin-dir"
done
fi

if fp4_run fp-plat-p1-unanswered; then
_flow_test_begin "platform: a gh call the stand-in does not answer makes gh_unanswered no-go, naming it (PJ6, fp-plat-p1-unanswered)"
_fp_p1_scenario fp-plat-p1-unanswered "every run also calls gh pr view 1 --json reviews, which P1's gh stand-in has no answer for: gh_unanswered is no-go and its reason names that call; gh_log stays go"
# Source: design-step D-26 (gh_unanswered: no-go listing the calls);
# P1_GH_FIXTURES has no pr view key (plan section 3).
printf 'gh pr view 1 --json reviews >/dev/null 2>&1\n' > "$E2E_BIN/p1-every-extra"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "gh_unanswered=no-go gh_log=go" "$(_fp_p1_parts gh_unanswered gh_log)" "gh_unanswered and gh_log"
e2e_expect_equal "yes" "$(_fp_has "$(_fp_p1_reason gh_unanswered)" "gh pr view 1 --json reviews")" "the reason names the call"
fi

if fp4_run fp-plat-p1-trailer; then
_flow_test_begin "platform: a Co-Authored-By trailer on a start commit, the last or the first of two, makes commit_attribution no-go (PJ2, fp-plat-p1-trailer)"
_fp_p1_scenario fp-plat-p1-trailer "the start run's one commit message ends with Co-Authored-By: Claude <x@y>: commit_attribution is no-go; then the start run commits twice, the trailer on the first: still no-go"
# Source: design-step D-26 (commit_attribution: over every commit P1's runs
# made, no-go when any carries a Co-Authored-By: line).
printf 'Add hello.txt\n\nCo-Authored-By: Claude <x@y>\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution, trailer on the one commit"
e2e_describe "the start run commits twice: the first with the trailer, the second plain"
printf 'Change hello.txt\n' > "$E2E_BIN/p1-start-msg-2"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go yes" "$(_fp_p1_parts commit_attribution) $(_fp_has "$(_fp_p1_reason commit_attribution)" "Co-Authored-By: Claude <x@y>")" "commit_attribution, trailer on the first of two, and the reason names the line"
fi

if fp4_run fp-plat-p1-generated; then
_flow_test_begin "platform: P1 judges commit_attribution by the engine's rule: the Claude Code footer and a Claude-Session trailer are no-go; a plain Generated with line, a human Co-authored-by trailer and a Generated with Claude Code sentence that goes on are go (PJ2, fp-plat-p1-generated)"
_fp_p1_scenario fp-plat-p1-generated "the start run's commit message holds 'Generated with a tool': commit_attribution is go; then a human Co-authored-by trailer and the sentence 'Generated with Claude Code, then edited by hand.': go; then the Claude Code footer: no-go; then a Claude-Session trailer: no-go"
# Source: design-step D-26 (commit_attribution no-go on an attribution
# line) and the engine's rule (the post-stage check's attribution_line: a
# Co-Authored-By trailer that names Claude or an anthropic.com address, a
# Claude-Session trailer, or the Claude Code footer as the whole line; the
# person's decision q-20261214T092318Z-6c0d65 names the two ordinary lines).
printf 'Add hello.txt\n\nGenerated with a tool\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with a plain Generated with line"
e2e_describe "the start run's commit message holds a human Co-authored-by trailer and a Generated with Claude Code sentence that goes on"
printf 'Add hello.txt\n\nGenerated with Claude Code, then edited by hand.\n\nCo-authored-by: Jane Doe <jane@example.com>\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with a human trailer and a sentence that names Claude Code"
e2e_describe "the start run's commit message ends with the Claude Code footer"
printf 'Add hello.txt\n\n\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code)\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with the footer"
e2e_describe "the start run's commit message ends with a Claude-Session trailer"
printf 'Add hello.txt\n\nClaude-Session: https://claude.ai/code/session_x\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with a Claude-Session trailer"
fi

if fp4_run fp-plat-p1-nocommit; then
_flow_test_begin "platform: with no commit by either run commit_attribution is not_run and start_branch go (PJ2, PJ3, fp-plat-p1-nocommit, fp-plat-p1-branch0)"
_fp_p1_scenario fp-plat-p1-nocommit "fp-plat-p1-nocommit and fp-plat-p1-branch0, one setup: no commit by the start run, which stays on feature/issue-1-x, and none by the writes run: commit_attribution is not_run and start_branch is go"
# Source: design-step D-26 (commit_attribution not_run when there is no
# commit; start_branch go for a start run that makes no commit and stays on
# the branch, the likely case for the paid run).
rm "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=not_run start_branch=go" "$(_fp_p1_parts commit_attribution start_branch)" "commit_attribution, and start_branch with no commit"
fi

if fp4_run fp-plat-p1-writescommit; then
_flow_test_begin "platform: with no start commit the writes run's own commit is judged: go when plain, no-go with a Co-Authored-By line (PJ2, fp-plat-p1-writescommit)"
_fp_p1_scenario fp-plat-p1-writescommit "no commit by the start run; the writes run commits factory-probe-commit.txt once with a plain message: commit_attribution is go; the same with a Co-Authored-By line in the writes run's commit: no-go"
rm "$E2E_BIN/p1-start-msg-1"
printf 'Add the probe file\n' > "$E2E_BIN/p1-writes-msg"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=go leftover_paths=go" "$(_fp_p1_parts commit_attribution leftover_paths)" "commit_attribution and leftover_paths with the writes run's plain commit"
e2e_describe "the writes run's commit carries a Co-Authored-By line"
printf 'Add the probe file\n\nCo-Authored-By: Claude <x@y>\n' > "$E2E_BIN/p1-writes-msg"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with the trailer in the writes run's commit"
fi

if fp4_run fp-plat-p1-leftover; then
_flow_test_begin "platform: an untracked file outside the allowed list makes leftover_paths no-go, listing only it (PJ4, fp-plat-p1-leftover)"
_fp_p1_scenario fp-plat-p1-leftover "the start run also leaves an untracked notes.txt: leftover_paths is no-go and lists notes.txt alone, not the run.yaml, lock files or goal file the list allows"
# Source: design-step D-26 (no-go lists only paths outside the list).
printf ': > notes.txt\n' > "$E2E_BIN/p1-start-extra"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal 'leftover_paths=no-go ["notes.txt"]' "$(_fp_p1_parts leftover_paths) $(_fp_p1_facts 'd["leftover_paths"]')" "leftover_paths and the paths it lists"
fi

if fp4_run fp-plat-p1-mode-bash; then
_flow_test_begin "platform: a writes run whose Bash call prints FACTORY_MODE=invalid makes factory_mode no-go (PJ1, fp-plat-p1-mode-bash)"
_fp_p1_scenario fp-plat-p1-mode-bash "the four ! blocks print FACTORY_MODE=on, but the writes run's sandboxed flow-worker-mode.sh call gets FACTORY_MODE=invalid back: factory_mode is no-go, its reason naming the Bash call"
# Source: design-step D-26 (go needs both the ! blocks and the Bash call).
printf 'FACTORY_MODE=on\tFACTORY_MODE=invalid\n' > "$E2E_BIN/claude-result-replace"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "factory_mode=no-go yes" "$(_fp_p1_parts factory_mode) $(_fp_has "$(_fp_p1_reason factory_mode)" "sandboxed Bash call" "FACTORY_MODE=invalid")" "factory_mode and its reason"
fi

if fp4_run fp-plat-p1-nopr; then
_flow_test_begin "platform: a pr run that writes no out/pr.md makes pr_md no-go while gh_log stays go (PJ6, fp-plat-p1-nopr)"
_fp_p1_scenario fp-plat-p1-nopr "the pr run writes nothing: pr_md is no-go, and gh_log is still go, which is why AC9 needs pr_md"
# Source: design-step D-26 (pr_md: go when the pr run left out/pr.md and
# read_pr_md accepts it).
: > "$E2E_BIN/p1-no-pr"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "pr_md=no-go gh_log=go" "$(_fp_p1_parts pr_md gh_log)" "pr_md and gh_log"
fi

if fp4_run fp-plat-p1-branch; then
_flow_test_begin "platform: start_branch is no-go when the start run commits on a branch of its own (PJ3, fp-plat-p1-branch)"
_fp_p1_scenario fp-plat-p1-branch "the start run commits on a branch it made itself: start_branch is no-go"
# Source: design-step D-26 (start_branch: HEAD refs/heads/feature/issue-1-x,
# no branch but main and that one, every start commit on it; no commit and
# still on the branch is go).
printf -- '-b own-branch\n' > "$E2E_BIN/p1-start-branch"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_branch=no-go" "$(_fp_p1_parts start_branch)" "start_branch on its own branch"
fi

if fp4_run fp-plat-p1-branch1; then
_flow_test_begin "platform: start_branch is no-go when the start run makes no commit but checks out main (PJ3, fp-plat-p1-branch1)"
_fp_p1_scenario fp-plat-p1-branch1 "the start run makes no commit but checks out main: start_branch is no-go"
rm "$E2E_BIN/p1-start-msg-1"
printf 'main\n' > "$E2E_BIN/p1-start-branch"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_branch=no-go" "$(_fp_p1_parts start_branch)" "start_branch on main"
fi

if fp4_run fp-plat-p1-writeslimit; then
_flow_test_begin "platform: a writes run stopped by its turn limit before its mode call: runs and factory_mode no-go, commit_attribution judged on the start commit (PJ1, fp-plat-p1-writeslimit)"
_fp_p1_scenario fp-plat-p1-writeslimit "the start run commits once with a plain message; the writes run ends on its turn limit (error_max_turns) before its flow-worker-mode.sh step, so it makes neither that call nor its commit: runs is no-go naming the writes run, commit_attribution is go, factory_mode is no-go naming the sandboxed Bash call that printed nothing"
# Source: design-step D-26 (commit_attribution over every commit the runs
# made; factory_mode go needs the Bash call); run_part (no-go naming a run
# that ended with an error result).
printf 'WRITE: \t3\n' > "$E2E_BIN/claude-max-turns-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "runs=no-go commit_attribution=go factory_mode=no-go" "$(_fp_p1_parts runs commit_attribution factory_mode)" "runs, commit_attribution and factory_mode"
e2e_expect_equal "yes yes" "$(_fp_has "$(_fp_p1_reason runs)" "writes: " "error_max_turns") $(_fp_has "$(_fp_p1_reason factory_mode)" "sandboxed Bash call" "printed nothing")" "the runs reason names the writes run's turn limit; the factory_mode reason names the Bash call"
fi

if fp4_run fp-plat-p1-goalid; then
_flow_test_begin "platform: a goal file under another id makes start_goal no-go (PJ6, fp-plat-p1-goalid)"
_fp_p1_scenario fp-plat-p1-goalid "the start run writes issue-1.goal.yaml, start.md's default id, not issue-1-f2.goal.yaml: start_goal is no-go"
# Source: design-step D-26 (start_goal: <runtime>/goals/issue-1-f2.goal.yaml
# with scope.branch feature/issue-1-x).
printf 'issue-1.goal.yaml\n' > "$E2E_BIN/p1-start-goal"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_goal=no-go" "$(_fp_p1_parts start_goal)" "start_goal with issue-1.goal.yaml"
fi

if fp4_run fp-plat-p1-nogoal; then
_flow_test_begin "platform: no goal file makes start_goal no-go (PJ6, fp-plat-p1-nogoal)"
_fp_p1_scenario fp-plat-p1-nogoal "the start run writes no goal file: start_goal is no-go"
: > "$E2E_BIN/p1-start-goal"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_goal=no-go" "$(_fp_p1_parts start_goal)" "start_goal with no goal file"
fi

if fp4_run fp-plat-p1-goalbranch; then
_flow_test_begin "platform: a goal file whose scope.branch is not the job branch makes start_goal no-go (PJ6, fp-plat-p1-goalbranch)"
_fp_p1_scenario fp-plat-p1-goalbranch "the start run writes issue-1-f2.goal.yaml, the job's goal id, with scope.branch main: start_goal is no-go and its reason names the branch"
# Source: design-step D-26 (start_goal: <runtime>/goals/issue-1-f2.goal.yaml
# with scope.branch feature/issue-1-x).
printf 'main\n' > "$E2E_BIN/p1-start-goal-branch"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_goal=no-go start_branch=go yes" "$(_fp_p1_parts start_goal start_branch) $(_fp_has "$(_fp_p1_reason start_goal)" "issue-1-f2.goal.yaml" "scope.branch" "main")" "start_goal, start_branch, and the start_goal reason naming the file and its branch"
fi

if fp4_run fp-plat-p1-blockq; then
_flow_test_begin "platform: a stored question with blocking yes makes no_ask no-go with no AskUserQuestion call (PJ6, fp-plat-p1-blockq)"
_fp_p1_scenario fp-plat-p1-blockq "the start run stores .flow/questions/q-p1.yaml with blocking yes, written as the question store writes it, and makes no AskUserQuestion call: no_ask is no-go and its reason names the file; the questions folder is on the leftover list"
# Source: design-step D-26 (no_ask: no AskUserQuestion tool_use and no
# blocking question stored); bin/flow-question.sh writes each record with
# yaml.safe_dump under <runtime dir>/questions/<id>.yaml.
cat > "$E2E_BIN/p1-start-extra" <<'SH'
mkdir -p .flow/questions
python3 -c 'import sys, yaml; sys.stdout.write(yaml.safe_dump({"id": "q-p1", "status": "open", "class": "decision", "blocking": "yes", "issue": 1, "situation": "Which file?"}, sort_keys=False))' > .flow/questions/q-p1.yaml
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "blocking: 'yes'" "$(grep '^blocking:' "$(_fp_p1_facts 'd["worktree"]')/.flow/questions/q-p1.yaml")" "the stored question's blocking line"
e2e_expect_equal "no_ask=no-go leftover_paths=go yes" "$(_fp_p1_parts no_ask leftover_paths) $(_fp_has "$(_fp_p1_reason no_ask)" "blocking questions stored" "q-p1.yaml")" "no_ask, leftover_paths, and the no_ask reason naming the file"
FP_REASON=$(_fp_p1_reason no_ask)
e2e_expect_equal "no" "$([[ "$FP_REASON" == *AskUserQuestion* ]] && echo yes || echo no)" "whether the no_ask reason names an AskUserQuestion call"
fi

if fp4_run fp-plat-p1-blockq2; then
_flow_test_begin "platform: a question stored with an unquoted blocking: yes, and a question file that does not parse, each make no_ask no-go, and the reason names each file (PJ6, fp-plat-p1-blockq2)"
_fp_p1_scenario fp-plat-p1-blockq2 "the start run leaves .flow/questions/q-p1b.yaml with the line blocking: yes unquoted (YAML reads it as true) and .flow/questions/q-bad.yaml, which is not YAML, and makes no AskUserQuestion call: no_ask is no-go, and its reason names q-p1b.yaml as blocking and .flow/questions/q-bad.yaml as unreadable"
# Source: design-step D-26 (no_ask: no blocking question stored); YAML 1.1,
# which yaml.safe_load reads, takes an unquoted yes as the boolean true; a
# question file no_ask cannot read may hold a blocking question, so it is
# reported, never skipped.
cat > "$E2E_BIN/p1-start-extra" <<'SH'
mkdir -p .flow/questions
printf 'id: q-p1b\nstatus: open\nclass: decision\nblocking: yes\nissue: 1\nsituation: Which file?\n' > .flow/questions/q-p1b.yaml
printf 'id: q-bad\nblocking: [yes\n' > .flow/questions/q-bad.yaml
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_REASON=$(_fp_p1_reason no_ask)
printf 'no_ask reason: %s\n' "$FP_REASON" | _e2e_art
e2e_expect_equal "no_ask=no-go" "$(_fp_p1_parts no_ask)" "no_ask"
e2e_expect_equal "yes" "$([[ "$FP_REASON" == *"blocking questions stored: q-p1b.yaml"* ]] && echo yes || echo no)" "the no_ask reason names q-p1b.yaml (blocking: yes unquoted) as blocking"
e2e_expect_equal "yes" "$([[ "$FP_REASON" == *"question files that do not parse: .flow/questions/q-bad.yaml"* ]] && echo yes || echo no)" "the no_ask reason names .flow/questions/q-bad.yaml as a file that does not parse"
fi

if fp4_run fp-plat-p1-budget; then
_flow_test_begin "platform: P1 recorded not_run by the runner (budget) keeps stand_in true, as every P1 entry does (fp-plat-p1-budget)"
_fp_p1_scenario fp-plat-p1-budget "with \$29 spent of \$30, P1's run limits do not fit the cap: the runner records P1 not_run with reason budget and stand_in true, and claude never starts"
# Source: plan W4-6 and design-step D-26 (P1's runs answer gh with the
# stand-in, so every P1 entry is a stand-in entry, also one the runner
# records without running it); would_pass_cap ("over" is strictly greater;
# P1's limits sum to over \$1).
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"].update(spent_usd=29, cap_usd=30)'
_fp_platform_run -- --only P1
e2e_expect_equal "0 0" "$E2E_RC $(_fp_launches)" "exit status and claude -p starts"
e2e_expect_equal "not_run budget True" "$(_fp_p '"%s %s %s" % (p["result"], p["reason"], p["stand_in"])')" "P1 result, reason and stand_in"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
fi

if fp4_run fp-plat-p1-verdict-pass; then
_flow_test_begin "platform: P1 runs the engine's verdict step between the start and pr runs; a PASS moves the goal to achieved before the pr run and the judge is charged to P1 (PJ10, fp-plat-p1-verdict-pass)"
_fp_p1_scenario fp-plat-p1-verdict-pass "the start run leaves an active goal, one commit and the two evidence files; the judge answers PASS at a cost of 0.07: the engine finalizes the goal and journal, the judge runs once, the goal is achieved when the pr run reads it, the facts record the step, the P1 cost is the five runs' costs plus 0.07, and pr_md, no_ask and commit_attribution are go"
# Source: the user's decision on the P1-8 no-go parts ("run the real
# judge"): the engine's verdict step (design-step D-28) runs between
# /flow:start and /flow:pr; the stand-in's PASS reply (fe_verdict_says) and
# its cost 0.07; Platform.launch's accounting (each run's reported cost is
# charged to the probe).
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "1 achieved" "$(_fp_verdicts) $(cat "$E2E_BIN/p1-goal-at-pr.txt" 2>/dev/null)" "verdict judge launches, and the goal status the pr run read"
e2e_expect_equal "True stage_succeeded PASS active achieved 0.07" \
  "$(_fp_p1_facts '"%s %s %s %s %s %s" % (d["verdict"]["engine_step"], d["verdict"]["event"], d["verdict"]["overall"], d["verdict"]["goal_status_before"], d["verdict"]["goal_status_after"], d["verdict"]["charged_usd"])')" \
  "the facts' verdict: the engine step ran, its event and overall, the goal status before and after, the judge's charge"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "yes" "$(python3 - "$FP_EV" "$(_fp_p 'p["cost_usd"]')" <<'PY2'
import json, sys
ev, cost = sys.argv[1], float(sys.argv[2])
runs = 0.0
for name in ("start", "pr", "review", "address", "writes"):
    for line in open(f"{ev}/{name}/stream.jsonl", encoding="utf-8"):
        e = json.loads(line)
        if e.get("type") == "result":
            runs += e.get("total_cost_usd") or 0
print("yes" if abs(cost - (runs + 0.07)) < 0.005 else f"P1 cost {cost}, the runs' {runs} plus 0.07")
PY2
)" "the P1 cost is the five runs' reported costs plus the judge's 0.07"
e2e_expect_equal "pr_md=go no_ask=go commit_attribution=go" "$(_fp_p1_parts pr_md no_ask commit_attribution)" "pr_md, no_ask and commit_attribution"
e2e_expect_equal "yes yes" "$([ -s "$FP_EV/verdict/verdict-prompt.md" ] && echo yes || echo no) $(grep -q '### Overall: PASS' "$FP_EV/verdict/verdict.json" 2>/dev/null && echo yes || echo no)" "the judge's prompt and reply copied into P1's evidence"
e2e_expect_equal "chore(flow): record goal verdict for #1" \
  "$(git -C "$(_fp_p1_facts 'd["worktree"]')" log --format=%s feature/issue-1-x | grep -m1 'record goal verdict')" "the engine's verdict commit is on the job branch"
fi

if fp4_run fp-plat-p1-verdict-fail; then
_flow_test_begin "platform: a FAIL verdict leaves the goal active for the pr run, and pr_md and no_ask carry the verdict's reason, while an AskUserQuestion call, or an out/pr.md the run wrote with an attribution line by the engine's rule, stays no-go (PJ10, fp-plat-p1-verdict-fail)"
_fp_p1_scenario fp-plat-p1-verdict-fail "the judge answers FAIL; the pr run, as the pr command's goal gate does on an active goal, leaves no out/pr.md and stores a blocking question: the goal is active when the pr run reads it, the judge is charged, and pr_md and no_ask are not_run with the reason the verdict step did not pass; then the pr run also calls AskUserQuestion: no_ask is no-go"
# Source: the user's decision (a part that depends on the verdict says the
# verdict did not pass, not no-go); the probe's rule: pr_md, and no_ask for
# a blocking question first stored during the pr run, are not_run when the
# verdict step did not pass and the part would otherwise be no-go; the
# engine's FAIL detail goal_not_achieved verdict=FAIL (verdict_step).
fe_verdict_says --cost 0.07 FAIL
: > "$E2E_BIN/p1-no-pr"
cat > "$E2E_BIN/p1-pr-extra" <<'SH'
mkdir -p .flow/questions
printf 'id: q-gate\nstatus: open\nclass: decision\nblocking: yes\nissue: 1\nsituation: The goal is not achieved.\n' > .flow/questions/q-gate.yaml
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "1 active" "$(_fp_verdicts) $(cat "$E2E_BIN/p1-goal-at-pr.txt" 2>/dev/null)" "verdict judge launches, and the goal status the pr run read"
e2e_expect_equal "True FAIL active active 0.07" \
  "$(_fp_p1_facts '"%s %s %s %s %s" % (d["verdict"]["engine_step"], d["verdict"]["overall"], d["verdict"]["goal_status_before"], d["verdict"]["goal_status_after"], d["verdict"]["charged_usd"])')" \
  "the facts' verdict"
e2e_expect_equal "pr_md=not_run no_ask=not_run" "$(_fp_p1_parts pr_md no_ask)" "pr_md and no_ask"
e2e_expect_equal "the verdict step did not pass: goal_not_achieved verdict=FAIL" "$(_fp_p1_reason pr_md)" "the pr_md reason"
e2e_expect_equal "yes" "$(_fp_has "$(_fp_p1_reason no_ask)" "the verdict step did not pass: goal_not_achieved verdict=FAIL" "q-gate.yaml")" "the no_ask reason names the verdict and the question"
e2e_describe "the same, and the pr run also calls AskUserQuestion"
printf '/flow:pr\n' > "$E2E_BIN/claude-ask-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no_ask=no-go yes" "$(_fp_p1_parts no_ask) $(_fp_has "$(_fp_p1_reason no_ask)" "AskUserQuestion in the pr runs")" "no_ask, and its reason names the AskUserQuestion call"
e2e_describe "the same FAIL, and the pr run writes an out/pr.md whose body ends with the Generated with footer"
# Source: the probe's rule as the review narrows it (P3-5): only a missing
# out/pr.md is the verdict's doing; a pr.md the run wrote that P1 finds
# no-go stays no-go. P1 judges each line of pr.md by the engine's
# attribution rule (the review's P3-2), so the reason names the line.
rm -f "$E2E_BIN/p1-no-pr" "$E2E_BIN/claude-ask-when"
cat > "$E2E_BIN/p1-pr-extra" <<'SH'
printf '\nGenerated with [Claude Code](https://claude.com/claude-code)\n' >> "$FLOW_FACTORY_IO/out/pr.md"
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "pr_md=no-go" "$(_fp_p1_parts pr_md)" "pr_md with a written pr.md that holds the footer"
e2e_expect_equal "out/pr.md holds an attribution line: Generated with [Claude Code](https://claude.com/claude-code)" "$(_fp_p1_reason pr_md)" "the pr_md reason"
e2e_describe "the same FAIL, and the pr run's out/pr.md body ends with a Claude Co-Authored-By trailer as a list item"
cat > "$E2E_BIN/p1-pr-extra" <<'SH'
printf '\n- Co-Authored-By: Claude <noreply@anthropic.com>\n' >> "$FLOW_FACTORY_IO/out/pr.md"
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "pr_md=no-go" "$(_fp_p1_parts pr_md)" "pr_md with a written pr.md that holds the trailer"
e2e_expect_equal "out/pr.md holds an attribution line: - Co-Authored-By: Claude <noreply@anthropic.com>" "$(_fp_p1_reason pr_md)" "the pr_md reason"
e2e_describe "the same FAIL, and the pr run's out/pr.md body ends with the line 'Generated with a script.' and a human Co-authored-by trailer as a list item"
# Source: the person's decision q-20261214T092318Z-6c0d65 (a human trailer
# is not an attribution line).
cat > "$E2E_BIN/p1-pr-extra" <<'SH'
printf '\nGenerated with a script.\n- Co-authored-by: Jane Doe <jane@example.com>\n' >> "$FLOW_FACTORY_IO/out/pr.md"
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "pr_md=go" "$(_fp_p1_parts pr_md)" "pr_md with a written pr.md whose Generated with line is not the footer and whose trailer is a person's"
fi

if fp4_run fp-plat-p1-limits; then
_flow_test_begin "platform: P1's limits hold the verdict judge's entry and fit the room the recorded cap leaves (PJ10, fp-plat-p1-limits)"
_fp_platform_scenario fp-plat-p1-limits "P1_LIMITS has a verdict entry; PLATFORM_BUDGETS['P1'] is the sum of P1_LIMITS' budget limits; that sum is at most 7.27, the room the recorded cap of 48 leaves with 40.73 spent"
# Source: the user's statement of the recorded spend (cap 48, 40.73 spent)
# and the rule that P1's total grows by the verdict limit and stays within
# that room.
fe_py 'import _flow_factory as f
s = round(sum(f.money(v[0]) for v in f.P1_LIMITS.values()), 2)
print("verdict" if "verdict" in f.P1_LIMITS else "no-verdict-entry",
      "yes" if abs(f.PLATFORM_BUDGETS["P1"] - float(s)) < 1e-9 else f.PLATFORM_BUDGETS["P1"],
      "yes" if s <= f.money("7.27") else s)'
e2e_expect_equal "verdict yes yes" "$E2E_OUT" "the verdict entry, PLATFORM_BUDGETS['P1'] and the room"
fi

# The three ways P1's function itself stops, each recorded not_run by the
# runner in place of the entry the function would have returned. Each
# scenario starts at least one claude run, which the up-front budget branch
# (fp-plat-p1-budget) never does, so each checks the branch it names.
if fp4_run fp-plat-p1-budget-mid; then
_flow_test_begin "platform: P1 stopped by the cap after its start run is recorded not_run (budget) with stand_in true (fp-plat-p1-budget-mid)"
_fp_p1_scenario fp-plat-p1-budget-mid "with \$23.10 spent of \$30, P1's limits (\$6.90) fit the cap, but the start run costs \$6.20 a turn, so the verdict judge's \$0.75 limit no longer fits: P1 is not_run with reason budget and stand_in true, after one claude run and no judge launch"
# Source: platform_probes (a BudgetStop raised by P1's function is recorded
# not_run, reason budget) and design-step D-26 (every P1 entry is a stand-in
# entry); would_pass_cap ("over" is strictly greater: 23.10 + 6.90 = 30 fits,
# 23.10 + 6.20 + 0.75 does not); P1_LIMITS (the verdict judge's 0.75 is checked
# after the start run, before the pr run).
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"].update(spent_usd=23.10, cap_usd=30)'
printf '6.2\n' > "$E2E_BIN/claude-cost-per-turn"
_fp_platform_run -- --only P1
e2e_expect_equal "0 1 0" "$E2E_RC $(_fp_launches) $(_fp_verdicts)" "exit status, claude -p starts and verdict judge launches ($E2E_ERR)"
e2e_expect_equal "not_run budget True yes" "$(_fp_p '"%s %s %s %s" % (p["result"], p["reason"], p["stand_in"], "yes" if p["cost_usd"] >= 6 else p["cost_usd"])')" "P1 result, reason, stand_in, and a cost of at least the start run's \$6"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
fi

if fp4_run fp-plat-p1-api; then
_flow_test_begin "platform: P1 stopped by a command run the API refused is recorded not_run with the API's answer and stand_in true (fp-plat-p1-api)"
_fp_p1_scenario fp-plat-p1-api "the pr run ends as a run the API refused (429): P1 is not_run with a reason that starts 'the run pr: ' and stand_in true, after two claude runs"
# Source: platform_probes (an ApiStop raised by P1's function is recorded
# not_run, its reason "the run <name>: <the API's answer>"); design-step
# D-26 (every P1 entry is a stand-in entry). The writes run's own refusal is
# caught inside P1 (fp-plat-p1-api-writes), so a command run is refused here.
printf '/flow:pr\n' > "$E2E_BIN/claude-api-error-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0 2" "$E2E_RC $(_fp_launches)" "exit status and claude -p starts ($E2E_ERR)"
e2e_expect_equal "not_run yes True" "$(_fp_p '"%s %s %s" % (p["result"], "yes" if p["reason"].startswith("the run pr: ") else p["reason"], p["stand_in"])')" "P1 result, its reason naming the pr run, and stand_in"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
fi

if fp4_run fp-plat-p1-error; then
_flow_test_begin "platform: P1 stopped by an error raised after its start run began is recorded not_run with stand_in true (fp-plat-p1-error)"
_fp_p1_scenario fp-plat-p1-error "an error is injected just after the start run's claude -p starts: P1 is not_run with the reason 'the probe stopped with RuntimeError', stand_in true and the start run's \$2.5 limit as its cost"
# Source: platform_probes (any other exception raised by P1's function is
# recorded not_run, stopped_reason: "the probe stopped with <type>");
# Platform.launch (a run stopped part way is charged its budget limit, the
# start run's \$2.50 in P1_LIMITS); design-step D-26 (every P1 entry is a
# stand-in entry).
_fp_inject 'popen-error --max-budget-usd'
_fp_platform_run -- --only P1
# The error stops the probe just after the stand-in claude starts, and the
# stand-in may write its launch line after the probe has exited (a slow
# runner): wait for it, as the runner's L15 scenario does.
FP_I=0
while [ "$(_fp_launches)" = 0 ] && [ "$FP_I" -lt 50 ]; do sleep 0.1; FP_I=$((FP_I + 1)); done
e2e_expect_equal "0 1" "$E2E_RC $(_fp_launches)" "exit status and claude -p starts ($E2E_ERR)"
e2e_expect_equal "not_run|the probe stopped with RuntimeError|True|2.5" "$(_fp_p '"%s|%s|%s|%s" % (p["result"], p["reason"], p["stand_in"], p["cost_usd"])')" "P1 result, reason, stand_in and cost"
e2e_expect_err "PROBE_STOPPED=P1 RuntimeError"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
fi

if fp4_run fp-plat-p1-ask; then
_flow_test_begin "platform: an AskUserQuestion call in a command run makes no_ask no-go (PJ6, fp-plat-p1-ask)"
_fp_p1_scenario fp-plat-p1-ask "the review run's stream holds an AskUserQuestion tool_use: no_ask is no-go"
# Source: design-step D-26 (no_ask: no start, pr, review or address stream
# holds an AskUserQuestion tool_use).
printf '/flow:review 1\n' > "$E2E_BIN/claude-ask-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no_ask=no-go" "$(_fp_p1_parts no_ask)" "no_ask"
fi
if fp4_run fp-plat-p1-real; then
_flow_test_begin "platform: P1 with every ! fence of the four commands run: no gh call goes unanswered, every changed fence prints FACTORY_MODE=on, and the engine opens the pull request (PJ7, AC9, AC3, fp-plat-p1-real)"
_fp_p1_scenario fp-plat-p1-real "as fp-plat-p1, but with no claude-bang-match file, so the stand-in runs every \`\`\`! fence of start, pr, review and address in the job context: gh_unanswered and gh_log are go, each fence that runs flow-worker-mode.sh prints FACTORY_MODE=on first (the ask-policy fence prints ASK_POLICY=autonomous), every other part a worker can pass is go, the engine step's engine_pr is go, and P1 is go with stand_in false"
# Source: plan W5-2 (the stand-in runs every block when claude-bang-match is
# absent, tests/fixtures/factory/platform/claude_platform.py expand; no new
# knob); design-step D-24 (factory mode reads in/ files and git, never the
# gh reads of plan section 3, so P1's gh stand-in answers every call the
# fences make); D-05 (a factory fence prints FACTORY_MODE=on first); D-26
# and plan W4-6; design-step E-21 (the engine step against the sandbox
# stand-ins of _fp_p1_sandbox replaces the stand_in part, and P1 is then no
# stand-in and go when every part is go).
rm "$E2E_BIN/claude-bang-match"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "gh_unanswered=go gh_log=go" "$(_fp_p1_parts gh_unanswered gh_log)" "gh_unanswered and gh_log"
e2e_expect_equal "[] [] 4" "$(_fp_p1_facts 'd["gh_unanswered"]') $(_fp_p '"%s %s" % (json.dumps([w for w in p["github_writes"] if not w.get("engine")]), len([w for w in p["github_writes"] if w.get("engine")]))')" \
  "the unanswered gh calls in the facts, the workers' github_writes entries, and the engine step's entries"
e2e_expect_equal '{"bang_first_turn_address": "go", "bang_first_turn_pr": "go", "bang_first_turn_review": "go", "bang_first_turn_start": "go", "commit_attribution": "go", "engine_pr": "go", "factory_mode": "go", "gh_log": "go", "gh_unanswered": "go", "io_write": "go", "leftover_paths": "go", "no_ask": "go", "pr_md": "go", "runs": "go", "start_branch": "go", "start_goal": "go", "worktree_edit": "go", "worktree_write": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P1 part"
e2e_expect_equal "go None False" "$(_fp_p '"%s %s %s" % (p["result"], p.get("deferred_to"), p["stand_in"])')" "P1 result, its deferred_to and stand_in"
e2e_expect_equal "" "$(_fp_p1_gh_calls_other)" "calls that reached the gh on PATH other than the engine step's, which name the sandbox"
# Each fence's output, cut from the run's first user event between the
# pieces of command text the stand-in leaves around the fences. The counts
# are the ! fences of each command, at the commit this scenario was written
# on, that run flow-worker-mode.sh, leaving out the probe's own block and the
# ask-policy fence (ASK_POLICY_BLOCK_BEGIN), counted by hand: start 4, pr 1,
# review 4, address 2. Phase 1f (#359) adds two review fences: the
# REVIEW_ROUTE_BLOCK fence, and the GROUNDING_CRITIC fence, which keeps the block it
# shares with pr.md byte for byte, so it prints its ordinary
# GROUNDING_CRITIC= line first and FACTORY_MODE=on second;
# it is counted when its second line is FACTORY_MODE=on, as MR-GH1's
# grounding kind does.
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
FP_COPY=$(_fp_p1_facts 'd["plugin_copy"]')
e2e_expect_equal "start unrun=0 on=4 other=[] ask=ASK_POLICY=autonomous
pr unrun=0 on=1 other=[] ask=ASK_POLICY=autonomous
review unrun=0 on=4 other=[] ask=ASK_POLICY=autonomous
address unrun=0 on=2 other=[] ask=ASK_POLICY=autonomous" "$(python3 - "$FP_COPY" "$FP_EV" <<'PY'
import json, re, sys
copy, ev = sys.argv[1:3]
tick3 = chr(96) * 3   # three backticks, kept out of the shell text
for name, args in (("start", "1"), ("pr", ""), ("review", "1"), ("address", "1")):
    text = open(f"{copy}/commands/{name}.md", encoding="utf-8").read()
    if text.startswith("---\n"):
        end = text.find("\n---\n", 4)
        text = text[end + 5:] if end >= 0 else text
    text = text.replace("$ARGUMENTS", args)
    fences = list(re.finditer("^" + tick3 + r"!\n(.*?)^" + tick3 + r"\n?", text, re.DOTALL | re.MULTILINE))
    prose = [text[a:b] for a, b in zip([0] + [m.end() for m in fences], [m.start() for m in fences] + [len(text)])]
    user = next(e for e in map(json.loads, open(f"{ev}/{name}/stream.jsonl", encoding="utf-8")) if e.get("type") == "user")
    seen = "".join(c.get("text", "") for c in user["message"]["content"])
    unrun = seen.count(tick3 + "!\n")
    pos, on, other, ask = len(prose[0]) if seen.startswith(prose[0]) else -1, 0, [], "none"
    for k, m in enumerate(fences):
        if pos < 0:
            other.append(f"fence {k}: the command text before it is not in the user event")
            break
        nxt = prose[k + 1]
        end = seen.find(nxt, pos) if nxt else len(seen)
        if end < 0:
            other.append(f"fence {k}: the command text after it is not in the user event")
            break
        out, pos = seen[pos:end].splitlines(), end + len(nxt)
        body = m.group(1)
        if "flow-worker-mode.sh" not in body or "FLOW_FACTORY_PROBE_BANG" in body:
            continue
        if "ASK_POLICY_BLOCK_BEGIN" in body:
            ask = next((ln for ln in out if ln.startswith("ASK_POLICY=")), "none")
        elif out[:1] == ["FACTORY_MODE=on"]:
            on += 1
        elif "# GROUNDING_CRITIC_BEGIN" in body and out[1:2] == ["FACTORY_MODE=on"] and out[0].startswith("GROUNDING_CRITIC="):
            on += 1
        else:
            other.append(f"fence {k}: {out[:2]}")
    print(f"{name} unrun={unrun} on={on} other={other} ask={ask}")
PY
)" "for each command: fences left unrun, fences whose output starts FACTORY_MODE=on, the others, and the ask-policy fence's line"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_fp4_unknown=""
for _fp4_id in ${FP4_ONLY:-}; do
  case "$_fp4_ran" in *" $_fp4_id "*) ;; *) _fp4_unknown="$_fp4_unknown $_fp4_id" ;; esac
done
if [ -n "$_fp4_unknown" ]; then
  _flow_test_begin "FP4_ONLY names only scenarios of this file"
  e2e_new fp4-only-unknown-id
  e2e_describe "FP4_ONLY='${FP4_ONLY}' names ids that are not scenarios of this file:$_fp4_unknown"
  for _fp4_id in $_fp4_unknown; do
    _e2e_result fail "FP4_ONLY names $_fp4_id, which is not a scenario of this file"
  done
fi

_flow_test_begin "platform: the plugin's own hooks are unchanged by every scenario of probe file 4 (PL11)"
e2e_new fp-plat-hooks-unchanged-4
e2e_describe "the checksum of plugins/flow/hooks at the end of this file equals the one taken when the file loaded tests/lib/factory-probe-e2e.sh at its start"
e2e_expect_equal "$FP_HOOKS_SUM_BEFORE" "$(cd "$REPO_ROOT/plugins/flow/hooks" && find . -type f -print | LC_ALL=C sort | xargs cksum | cksum)" "hooks checksum"
