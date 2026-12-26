# shellcheck shell=bash
# End-to-end: autonomous mode is enforced by a hook, not left to the model's
# memory of a setting (#339).
#
# The hook scenarios feed hooks/scripts/ask-policy.sh the PreToolUse payload
# Claude Code sends for an AskUserQuestion call; the preflight scenarios run
# ASK_POLICY_BLOCK from each pipeline command and from /flow:merge, /flow:setup,
# /flow:goal and /flow:resume; the tag scan reads every place in commands/ and
# skills/ that names AskUserQuestion, asks the user or escalates; the store
# scenario runs the skill-loading fence of each command that escalates. The
# artifact for each scenario is written to $FLOW_E2E_ARTIFACT_DIR.
#
# Ways it can be wrong, written down before the scenarios:
#   A1 with autonomous: true, a question that declares no class reaches the
#      person
#   A2 with autonomous: true, a decision or permission question is denied
#   A3 with autonomous: false (attended), any question is denied
#   A4 settings that cannot be read deny a question (nobody is told, and a
#      person who is there cannot answer)
#   A5 the hook reads the settings of the directory it was started in, not
#      the repository the session works in, so a session in a subdirectory
#      is attended whatever the repository says
#   A6 a pipeline preflight, or the preflight of /flow:merge, /flow:setup,
#      /flow:goal or /flow:resume, does not print the policy, or prints the
#      wrong one; in a factory worker whose job context is invalid it prints
#      no stop line after ASK_POLICY=halt, or in a valid one it is not
#      autonomous (design-step D-05)
#   A7 a place in commands/ or skills/ that tells the agent to ask carries no
#      class, so nobody can tell whether autonomous mode may drop it; or the
#      scan sees only lines that name AskUserQuestion, so a place that says
#      "escalate" or "ask the user" without naming the tool (the terminal-goal
#      escalation of /flow:start, whose recommendation is git rm of an
#      achieved goal) goes untagged and is denied as a default
#   A8 the default-taken record the reference names cannot be written
#   A9 a decision or permission place outside the six preflight commands does
#      not say which metadata.source to pass, so under autonomous: true the
#      hook denies it as a default (a terminal goal transition taken for the
#      person)
#   A10 a command that escalates never tells the agent to store the question
#      (bin/flow-question.sh add before asking, answer after), so storing
#      rests on the model choosing to read references/escalation-format.md
#      and /flow:status and /flow:resume show nothing for a run that waits
#   A11 in a factory worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE,
#      FLOW_FACTORY_IO set; design-step D-01) the policy is read from the
#      settings cascade, so a clone's autonomous: false makes a worker
#      attended, or a process with only FLOW_FACTORY_IO set is not taken for
#      a worker (D-04); or the hook lets a question through to a session no
#      person is at: when the context is invalid, when the source is
#      flow:decision, when jq is missing, when the policy script fails; or it
#      runs the wrapper or the policy script to choose its answer (D-05)

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

HOOK=hooks/scripts/ask-policy.sh
DENY='"permissionDecision":"deny"'

# _q <source or ""> — an AskUserQuestion payload, with metadata.source when given.
_q() {
  jq -cn --arg s "$1" --arg cwd "${2:-$E2E_REPO}" '{session_id:"e2e-339",cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"AskUserQuestion",
    tool_input:({questions:[{question:"Include the two cleanup files?",header:"Files",multiSelect:false,
      options:[{label:"Include (Recommended)",description:"commit them as improve:"},{label:"Exclude",description:"leave them unstaged"}]}]}
      + (if $s == "" then {} else {metadata:{source:$s}} end))}'
}

# _policy_repo <true|false|unset> — the scratch repository, with autonomous set
# in its committed settings unless "unset".
_policy_repo() {
  e2e_repo feature/issue-339-e2e
  if [ "$1" != unset ]; then
    mkdir -p "$E2E_REPO/.claude"
    printf '{"autonomous":%s}\n' "$1" > "$E2E_REPO/.claude/settings.flow.json"
  fi
}

# _hook_case <name> <autonomous> <source> <deny|allow> <purpose>
_hook_case() {
  _flow_test_begin "$1"
  e2e_new "$1"
  e2e_describe "$5"
  _policy_repo "$2"
  e2e_run_hook "$HOOK" "$(_q "$3")"
  e2e_expect_equal 0 "$E2E_RC" "the hook's exit status"
  case "$4" in
    deny)
      e2e_expect_out "$DENY"
      e2e_expect_out "Take your recommended option"
      e2e_expect_out "--type default-taken" ;;
    allow) e2e_expect_no_out "$DENY" ;;
  esac
  e2e_expect_clean_edges
}

_hook_case ask-auto-default true "" deny "autonomous: true, a question that declares no class (a default): denied, with what to do instead (A1)"
_hook_case ask-auto-other-source true "other:thing" deny "autonomous: true, a source that is not flow's two classes: denied (A1)"
_hook_case ask-auto-decision true flow:decision allow "autonomous: true, a decision question: allowed (A2)"
_hook_case ask-auto-permission true flow:permission allow "autonomous: true, a permission question: allowed (A2)"
_hook_case ask-attended-default false "" allow "autonomous: false, a question that declares no class: allowed (A3)"
_hook_case ask-attended-unset unset "" allow "autonomous not set anywhere (attended by default): allowed (A3)"
_hook_case ask-attended-decision false flow:decision allow "autonomous: false, a decision question: allowed (A3)"

_flow_test_begin "ask-unreadable-settings"
e2e_new ask-unreadable-settings
e2e_describe "autonomous: true, but the policy helper cannot read the settings (cascade-resolve.sh removed from a plugin copy): the question is allowed (A4)"
_policy_repo true
E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_ACTIVE_PLUGIN" && rm -f "$E2E_ACTIVE_PLUGIN/bin/cascade-resolve.sh"
printf 'plugin for this scenario: a copy without bin/cascade-resolve.sh\n' | _e2e_art
e2e_run_hook "$HOOK" "$(_q "")"
e2e_expect_equal 0 "$E2E_RC" "the hook's exit status"
e2e_expect_no_out "$DENY"
e2e_expect_clean_edges

_flow_test_begin "ask-auto-subdir"
e2e_new ask-auto-subdir
e2e_describe "autonomous: true in the repository; the session works in sub/deeper (the payload's cwd): a default question is still denied (A5)"
_policy_repo true
mkdir -p "$E2E_REPO/sub/deeper"
e2e_run_hook "$HOOK" "$(_q "" "$E2E_REPO/sub/deeper")"
e2e_expect_out "$DENY"
e2e_expect_clean_edges

# --- the preflight of each pipeline command (A6) ------------------------------
for cmd in start pr address review commit resolve merge setup goal resume; do
  for v in true false; do
    want=attended; [ "$v" = true ] && want=autonomous
    _flow_test_begin "ask-preflight-$cmd-$want"
    e2e_new "ask-preflight-$cmd-$want"
    e2e_describe "/flow:$cmd preflight with autonomous: $v prints ASK_POLICY=$want (A6)"
    _policy_repo "$v"
    e2e_run_block "commands/$cmd.md" ASK_POLICY_BLOCK
    e2e_expect_line "### Ask Policy"
    e2e_expect_line "ASK_POLICY=$want"
    e2e_expect_clean_edges
  done
done

# --- every place that asks or escalates carries its class (A7) ---------------
# A place is a line that names AskUserQuestion, tells the agent to ask the
# user (ask the user, ask whether, ask (`flow:decision`), explicit
# confirmation), names an ask class as its source (`flow:decision`,
# `flow:permission`, `flow:default`) or tells it to escalate (escalate, a
# six-field or Proactive-Autonomy escalation): many of them never name the
# tool, and an untagged one is denied under autonomous: true like a default.
# The frontmatter, a code fence (```!, ```bash, ```json, ```yaml or any other
# language), a table row, a heading and an entry of a References or Required
# Skills list are not places. A plain ``` or ```text fence holds the
# pseudocode of a step, and a ```markdown fence the text a command writes, so
# their lines are scanned as prose is. Every other such line must carry one
# of the tags.
_untagged() {
  ( cd "$1" && awk '
    FNR == 1 { fence = 0; code = 0; fm = 0 }
    FNR == 1 && /^---$/ { fm = 1; next }
    fm == 1 { if (/^---$/) fm = 0; next }
    /^[ \t]*```/ {
      if (fence) { fence = 0; code = 0; next }
      fence = 1; lang = $0; sub(/^[ \t]*```/, "", lang); sub(/[ \t].*$/, "", lang)
      code = (lang != "" && lang != "text" && lang != "markdown")
      next }
    code { next }
    !fence && (/^[ \t]*\|/ || /^#/) { next }
    !fence && /^[ \t]*- (\[`|`)(references\/|[a-z0-9-]+`)/ { next }
    /\[ask: (decision|permission|default|none)\]/ { next }
    /AskUserQuestion|[Aa]sks? the user|[Aa]sk whether|[Aa]sk \(`?flow:|explicit confirmation|[Ee]scalate([^a-z]|$)|six-field escalation|Proactive-Autonomy escalation|`flow:(decision|permission|default)`/ {
      print FILENAME ":" FNR ":" $0 }' commands/*.md skills/*/SKILL.md ) || true
}
_flow_test_begin "ask-tags"
e2e_new ask-tags
e2e_describe "every line in commands/ and skills/ that names AskUserQuestion, asks the user or escalates carries [ask: decision|permission|default|none] (A7)"
e2e_repo feature/issue-339-e2e
e2e_expect_equal "" "$(_untagged "$E2E_PLUGIN_DIR")" "untagged places"
# The scan can fail: a copy with one tag removed is reported.
e2e_plugin_copy commands/explain.md "$(sed 's/\[ask: decision\] //' "$E2E_PLUGIN_DIR/commands/explain.md")"
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c 'commands/explain.md')" "untagged places in a copy with the explain.md tag removed"
# It also reports places that never name the tool: the terminal-goal
# escalation of /flow:start, the escalation of a finding /flow:review cannot
# settle, and a skill line that says to ask the user.
sed 's/^- \[ask: permission\] \*\*`terminal`\*\*/- **`terminal`**/' "$E2E_PLUGIN_DIR/commands/start.md" > "$E2E_ACTIVE_PLUGIN/commands/start.md"
sed 's/^   - \[ask: decision\] No test or command can reproduce/   - No test or command can reproduce/' "$E2E_PLUGIN_DIR/commands/review.md" > "$E2E_ACTIVE_PLUGIN/commands/review.md"
sed 's/^\[ask: decision\] No agents/No agents/' "$E2E_PLUGIN_DIR/skills/capability-discovery/SKILL.md" > "$E2E_ACTIVE_PLUGIN/skills/capability-discovery/SKILL.md"
printf 'and, in the same copy, the tags removed from the terminal-goal line of commands/start.md, the unsettled-finding line of commands/review.md and the "No agents" line of skills/capability-discovery/SKILL.md\n' | _e2e_art
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/start.md:[0-9]*:- \*\*`terminal`\*\*')" "the terminal-goal escalation reported in a copy without its tag"
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/review.md:[0-9]*:   - No test or command can reproduce')" "the unsettled-finding escalation reported in a copy without its tag"
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^skills/capability-discovery/SKILL.md:[0-9]*:No agents')" "the skill line that asks the user reported in a copy without its tag"
# And places in a plain ``` or ```text fence, and one that says ask
# (`flow:decision`): the iteration-ceiling escalation in the pseudocode of
# /flow:start, the terminal-transition question in the ```text fence of
# /flow:goal and the Stop Conditions line of skills/autonomous-workflow.
sed 's/^       - \[ask: decision\] Approaching `closedLoop.maxDebugIterations`/       - Approaching `closedLoop.maxDebugIterations`/' "$E2E_ACTIVE_PLUGIN/commands/start.md" > "$E2E_DIR/start.md" && mv "$E2E_DIR/start.md" "$E2E_ACTIVE_PLUGIN/commands/start.md"
sed 's/^\[ask: permission\] AskUserQuestion (with `metadata: {"source": "flow:permission"}`): "FlowGoal/AskUserQuestion (with `metadata: {"source": "flow:permission"}`): "FlowGoal/' "$E2E_PLUGIN_DIR/commands/goal.md" > "$E2E_ACTIVE_PLUGIN/commands/goal.md"
sed 's/^\[ask: decision\] Plan >10 tasks/Plan >10 tasks/' "$E2E_PLUGIN_DIR/skills/autonomous-workflow/SKILL.md" > "$E2E_ACTIVE_PLUGIN/skills/autonomous-workflow/SKILL.md"
printf 'and the tags removed from the maxDebugIterations line in the plain fence of commands/start.md, the AskUserQuestion line in the text fence of commands/goal.md and the Stop Conditions line of skills/autonomous-workflow/SKILL.md\n' | _e2e_art
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/start.md:[0-9]*:       - Approaching `closedLoop.maxDebugIterations`')" "the escalation in a plain fence reported in a copy without its tag"
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/goal.md:[0-9]*:AskUserQuestion (with `metadata: {"source": "flow:permission"}`): "FlowGoal')" "the question in a text fence reported in a copy without its tag"
e2e_expect_equal 1 "$(_untagged "$E2E_ACTIVE_PLUGIN" | grep -c '^skills/autonomous-workflow/SKILL.md:[0-9]*:Plan >10 tasks')" "the ask (flow:decision) line reported in a copy without its tag"
# Every place that asks is one the scan finds: with every tag removed from
# every command and skill, it reports each line whose first tag is decision,
# permission or default. An [ask: none] line may describe the policy without
# being a place, so it need not be reported.
TAGGED=$(cd "$E2E_PLUGIN_DIR" && awk 'match($0, /\[ask: (decision|permission|default|none)\]/) && substr($0, RSTART, RLENGTH) != "[ask: none]" {
  print FILENAME ":" FNR }' commands/*.md skills/*/SKILL.md | LC_ALL=C sort)
for f in "$E2E_PLUGIN_DIR"/commands/*.md "$E2E_PLUGIN_DIR"/skills/*/SKILL.md; do
  rel=${f#"$E2E_PLUGIN_DIR"/}
  sed -E 's/\[ask: (decision|permission|default|none)\] ?//g' "$f" > "$E2E_ACTIVE_PLUGIN/$rel"
done
printf 'and then every [ask: ...] tag removed from every command and skill; %s lines had decision, permission or default as their first tag\n' "$(printf '%s\n' "$TAGGED" | grep -c .)" | _e2e_art
e2e_expect_equal "" "$(printf '%s\n' "$TAGGED" | grep . | LC_ALL=C comm -23 - <(_untagged "$E2E_ACTIVE_PLUGIN" | cut -d: -f1,2 | LC_ALL=C sort))" "asking places not reported in a copy without any tag"
# Every default place says what to do under the autonomous policy.
e2e_expect_equal "" "$(cd "$E2E_PLUGIN_DIR" && grep -n '\[ask: default\]' commands/*.md skills/*/SKILL.md | grep -v '\[ask: none\]' | grep -v 'ASK_POLICY=autonomous' | grep -v '^commands/[a-z]*.md:[0-9]*:Which questions reach the person' || true)" "default places without their autonomous instruction"
e2e_expect_clean_edges

# --- every decision and permission place names its metadata.source (A9) -----
# A line whose first tag is [ask: decision] names flow:decision, one whose
# first tag is [ask: permission] names flow:permission, unless its file has the
# preflight paragraph that names both for every place below it.
_unsourced() {
  ( cd "$1" && grep -n '\[ask: \(decision\|permission\)\]' commands/*.md skills/*/SKILL.md ) |
    while IFS= read -r hit; do
      file=${hit%%:*}; text=${hit#*:}; text=${text#*:}
      class=$(printf '%s' "$text" | grep -o '\[ask: [a-z]*\]' | head -1 | sed 's/\[ask: \(.*\)\]/\1/')
      case "$class" in decision|permission) ;; *) continue ;; esac
      printf '%s' "$text" | grep "flow:$class" >/dev/null && continue
      grep -q '^Which questions reach the person .*{"source": "flow:decision"}.*{"source": "flow:permission"}' "$1/$file" && continue
      printf '%s\n' "$hit"
    done
}
_flow_test_begin "ask-sources"
e2e_new ask-sources
e2e_describe "every [ask: decision] and [ask: permission] place in commands/ and skills/ names the metadata.source to pass, on its line or in its command's preflight paragraph (A9)"
e2e_repo feature/issue-339-e2e
e2e_expect_equal "" "$(_unsourced "$E2E_PLUGIN_DIR")" "decision and permission places without their metadata.source"
# The scan can fail: a copy of goal.md without its sources, and a copy of
# start.md without its preflight paragraph, are reported.
e2e_plugin_copy commands/goal.md "$(sed 's/flow:permission/flow:other/g; s/flow:decision/flow:other/g' "$E2E_PLUGIN_DIR/commands/goal.md")"
e2e_expect_equal 1 "$([ "$(_unsourced "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/goal.md:')" -ge 4 ] && echo 1 || echo 0)" "goal.md places reported in a copy without their sources"
grep -v '^Which questions reach the person' "$E2E_PLUGIN_DIR/commands/start.md" > "$E2E_ACTIVE_PLUGIN/commands/start.md"
printf 'and commands/start.md without its "Which questions reach the person" paragraph\n' | _e2e_art
e2e_expect_equal 1 "$([ "$(_unsourced "$E2E_ACTIVE_PLUGIN" | grep -c '^commands/start.md:')" -ge 4 ] && echo 1 || echo 0)" "start.md places reported in a copy without its preflight paragraph"
e2e_expect_clean_edges

# --- the default-taken record (A8) -------------------------------------------
_flow_test_begin "ask-default-taken-record"
e2e_new ask-default-taken-record
e2e_describe "the journal record references/ask-policy.md names is written"
_policy_repo true
e2e_run_bin bin/journal-record.sh --issue 339 --type default-taken \
  --metadata site="commit: Phase 2" --metadata question="Include the two cleanup files?" --metadata choice="Include"
e2e_expect_equal 0 "$E2E_RC" "journal-record.sh exit status"
e2e_expect_file_has .decisions/issue-339.md "type: default-taken"
e2e_expect_file_has .decisions/issue-339.md "choice: Include"
e2e_expect_clean_edges

# --- every command that escalates says to store the question (A10) -----------
# A command escalates when its prose, outside fenced code, names
# references/escalation-format.md. What it tells the agent is its body plus
# what its skill-loading fence prints (the skills it inlines, where the shared
# rule lives); both together must name the store before the question and the
# answer after.
# _store_missing — set STORE_MISSING to each escalating command of the active
# plugin that does not.
_store_missing() {
  local md text
  STORE_MISSING=""
  for md in $(cd "$E2E_ACTIVE_PLUGIN" && for f in commands/*.md; do
      # awk decides alone: grep -q would close the pipe early, and under
      # pipefail the SIGPIPE awk then gets would drop a long command.
      awk '/^[ \t]*```/ { f = !f; next } !f && /escalation-format\.md/ { hit = 1 } END { exit !hit }' "$f" &&
        printf '%s\n' "$f"
    done); do
    text=$(cat "$E2E_ACTIVE_PLUGIN/$md")
    if grep -q 'flow-load-skills.sh' "$E2E_ACTIVE_PLUGIN/$md"; then
      e2e_run_fence "$E2E_ACTIVE_PLUGIN/$md" 'flow-load-skills.sh'
      text="$text$E2E_OUT"
    fi
    case "$text" in
      *'flow-question.sh add --journal --class'*'answer <id> --choice'*) ;;
      *) STORE_MISSING="$STORE_MISSING$md " ;;
    esac
  done
}
_flow_test_begin "ask-store-instruction"
e2e_new ask-store-instruction
e2e_describe "every command whose prose names references/escalation-format.md tells the agent, in its body or the skills its fence inlines, to store the question with flow-question.sh add before asking and record the answer after (A10)"
e2e_repo feature/issue-340-e2e
_store_missing
e2e_expect_equal "" "$STORE_MISSING" "escalating commands that never say to store the question"
# The check can fail: with the rule taken out of llm-operator-principles, the
# commands that inline it are reported.
e2e_plugin_copy skills/llm-operator-principles/SKILL.md "$(grep -v 'Every escalation is stored' "$E2E_PLUGIN_DIR/skills/llm-operator-principles/SKILL.md")"
_store_missing
for md in start pr address review commit merge; do  # the six that inline llm-operator-principles
  e2e_expect_equal 1 "$(printf '%s\n' $STORE_MISSING | grep -c "^commands/$md.md$")" "commands/$md.md reported without the rule"
done
e2e_expect_clean_edges

# --- in a factory worker (A11) -------------------------------------------------
# Expected values: design-step D-01 (a worker is any of FLOW_FACTORY_JOB,
# FLOW_FACTORY_DIRECTIVE, FLOW_FACTORY_IO set and not empty), D-04
# (flow-ask-policy.sh in a worker prints autonomous only when context --mode
# prints exactly FACTORY_MODE=on, else halt, exit 0 both, and never reads the
# cascade) and D-05 (the hook, in a worker, denies every question with one
# fixed text written by printf, before the jq check, and calls nothing).
AP_REASON='flow ask policy: factory worker. No person is at this session. If the command printed ASK_POLICY=halt, stop. Otherwise store a blocking question with bin/flow-question.sh add --issue <N> --blocking yes and wait with flow-factory.sh await <qid>; take the recommended option for any other question.'

# The seeding of e2e-factory-mode.test.sh FM-CTX2 (fm_at, fm_lease, fm_job,
# fm_seed, fm_ctx), copied: job 7 in build with its clone, its current
# directive issue-7-j1-build-1 and a live lease, so context --mode run from
# the clone with the job's eight worker variables prints FACTORY_MODE=on.
ap_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
ap_wt() { printf '%s/area/worktrees/issue-%s' "$E2E_DIR" "$1"; }
ap_io() { printf '%s/area/jobs/issue-%s/io' "$(cd "$E2E_DIR" && pwd -P)" "$1"; }
ap_seed() {
  local at
  e2e_repo main
  fe_record
  AP_F=$(fe_factory_dir)
  AP_MAIN="$E2E_REPO"
  fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
  fe_job_clone 7
  fe_directive issue-7-j1-build-1
  at=$(ap_at 0)
  mkdir -p "$AP_F/jobs/issue-7/directives"
  jq -n --arg at "$at" '{directive: "issue-7-j1-build-1", kind: "worker", host: "h", launcher_pid: 999999,
      launcher_start: "Thu Jan  1 00:00:00 1970", started_at: $at, heartbeat_at: $at, child_pid: null,
      child_pgid: null, child_start: null, revoked_at: null}' \
    > "$AP_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
  printf 'lease: job 7, heartbeat now\n' | _e2e_art
}
# ap_vars — job 7's eight worker variables as the launcher sets them;
# FLOW_FACTORY_MAIN is the main checkout ap_seed made in this scenario, else
# the scenario's repository.
ap_vars() {
  local main="$E2E_REPO"
  case "${AP_MAIN:-}" in "$E2E_DIR"/*) main="$AP_MAIN" ;; esac
  printf '%s\n' FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 \
    "FLOW_FACTORY_IO=$(ap_io 7)" "FLOW_FACTORY_MAIN=$main" FLOW_FACTORY_JOB_KEY=issue-7-j1 \
    FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2
}
# ap_in <cwd> <e2e_run_bin or e2e_run_hook> <arguments...> — run with <cwd>
# (scratch spelling) as the working directory.
ap_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  "$@"
  E2E_REPO="$keep"
}
# ap_expect_worker_deny — exit 0, stdout one JSON line: a PreToolUse deny
# whose reason is exactly D-05's fixed text.
ap_expect_worker_deny() {
  e2e_expect_equal 0 "$E2E_RC" "the hook's exit status"
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c .)" "stdout lines"
  e2e_expect_equal "PreToolUse deny" "$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput | "\(.hookEventName) \(.permissionDecision)"' 2>/dev/null)" "the hook's decision"
  e2e_expect_equal "$AP_REASON" "$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason' 2>/dev/null)" "the deny reason (D-05's fixed text)"
}

# --- the preflights in a factory worker (A6) ---------------------------------
# Expected values: design-step D-05 (in a worker the block prints
# ASK_POLICY=halt and then the line `factory context invalid; stopping` when
# the job context is not valid, and ASK_POLICY=autonomous with no stop line
# when it is; the project settings are not read in a worker, D-04).
for cmd in start pr address review commit resolve merge setup goal resume; do
  _flow_test_begin "ask-preflight-$cmd-halt"
  e2e_new "ask-preflight-$cmd-halt"
  e2e_describe "/flow:$cmd preflight with job 7's worker variables set and no factory (context invalid), autonomous: true in the project settings: ASK_POLICY=halt, then the stop line, and nothing else (A6, D-05)"
  _policy_repo true
  # shellcheck disable=SC2046
  e2e_run_block $(ap_vars) "commands/$cmd.md" ASK_POLICY_BLOCK
  e2e_expect_equal "### Ask Policy
ASK_POLICY=halt
factory context invalid; stopping" "$E2E_OUT" "the block's stdout"
  e2e_expect_clean_edges

  _flow_test_begin "ask-preflight-$cmd-worker-autonomous"
  fe_new "ask-preflight-$cmd-worker-autonomous"
  e2e_describe "/flow:$cmd preflight from job 7's clone with a valid job context and its eight worker variables, autonomous: false in the clone's settings: ASK_POLICY=autonomous and no stop line (A6, D-04, D-05)"
  ap_seed
  mkdir -p "$(ap_wt 7)/.claude"
  printf '{"autonomous":false}\n' > "$(ap_wt 7)/.claude/settings.flow.json"
  # shellcheck disable=SC2046
  ap_in "$(ap_wt 7)" e2e_run_block $(ap_vars) "commands/$cmd.md" ASK_POLICY_BLOCK
  e2e_expect_equal "### Ask Policy
ASK_POLICY=autonomous" "$E2E_OUT" "the block's stdout"
  e2e_expect_clean_edges
done

# AP-W1
_flow_test_begin "ask-worker-valid-autonomous"
fe_new ask-worker-valid-autonomous
e2e_describe "AP-W1: a valid job context (job 7, from its clone, with its eight worker variables); the clone's project settings say autonomous: false: flow-ask-policy.sh prints autonomous, exit 0 (D-04: the cascade is not read in a worker) (A11)"
ap_seed
mkdir -p "$(ap_wt 7)/.claude"
printf '{"autonomous":false}\n' > "$(ap_wt 7)/.claude/settings.flow.json"
printf 'settings in the clone: {"autonomous":false}\n' | _e2e_art
# shellcheck disable=SC2046
ap_in "$(ap_wt 7)" e2e_run_bin $(ap_vars) bin/flow-ask-policy.sh
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal autonomous "$E2E_OUT" "the policy"
e2e_describe "AP-W1 control: the same clone with no worker variable reads the cascade: attended"
ap_in "$(ap_wt 7)" e2e_run_bin bin/flow-ask-policy.sh
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal attended "$E2E_OUT" "the policy"
e2e_expect_clean_edges

# AP-W2
_flow_test_begin "ask-worker-io-only-halt"
e2e_new ask-worker-io-only-halt
e2e_describe "AP-W2: only FLOW_FACTORY_IO set, no factory: flow-ask-policy.sh prints halt, exit 0 (D-01, D-04; risk row 1: a policy that tests JOB and DIRECTIVE only reads the cascade)"
_policy_repo unset
e2e_run_bin FLOW_FACTORY_IO="$E2E_DIR/io" bin/flow-ask-policy.sh
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal halt "$E2E_OUT" "the policy"
e2e_describe "AP-W2: the same with autonomous: true in the project settings: still halt (the cascade is not read)"
mkdir -p "$E2E_REPO/.claude"
printf '{"autonomous":true}\n' > "$E2E_REPO/.claude/settings.flow.json"
e2e_run_bin FLOW_FACTORY_IO="$E2E_DIR/io" bin/flow-ask-policy.sh
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal halt "$E2E_OUT" "the policy"
e2e_expect_clean_edges

# AP-W3
_flow_test_begin "ask-worker-hook-invalid"
e2e_new ask-worker-hook-invalid
e2e_describe "AP-W3: the hook with job 7's worker variables set but no factory (context invalid), autonomous: false: every question is denied with D-05's text, whatever its source (A11)"
_policy_repo false
for AP_SRC in flow:decision flow:permission ""; do
  e2e_describe "AP-W3: source '${AP_SRC}'"
  # shellcheck disable=SC2046
  e2e_run_hook $(ap_vars) "$HOOK" "$(_q "$AP_SRC")"
  ap_expect_worker_deny
done
e2e_expect_clean_edges

# AP-W4
_flow_test_begin "ask-worker-hook-valid"
fe_new ask-worker-hook-valid
e2e_describe "AP-W4: the hook from job 7's clone with a valid job context, source flow:decision: denied with the same fixed text (D-05) (A11)"
ap_seed
# shellcheck disable=SC2046
ap_in "$(ap_wt 7)" e2e_run_hook $(ap_vars) "$HOOK" "$(_q flow:decision "$(ap_wt 7)")"
ap_expect_worker_deny
e2e_expect_clean_edges

# AP-W5
_flow_test_begin "ask-worker-hook-no-jq"
e2e_new ask-worker-hook-no-jq
e2e_describe "AP-W5: the hook with job 7's worker variables set and a PATH holding only bash (no jq): a deny JSON line, exit 0 (D-05: printf, before the jq check) (A11)"
_policy_repo unset
AP_ONLY_BASH="$E2E_DIR/only-bash"
mkdir -p "$AP_ONLY_BASH"
ln -s "$(command -v bash)" "$AP_ONLY_BASH/bash"
e2e_expect_equal "bash" "$(ls "$AP_ONLY_BASH")" "the PATH folder holds only bash"
# shellcheck disable=SC2046
e2e_run_hook PATH="$AP_ONLY_BASH" $(ap_vars) "$HOOK" "$(_q "")"
ap_expect_worker_deny
e2e_expect_clean_edges

# AP-W6
_flow_test_begin "ask-worker-hook-policy-fails"
e2e_new ask-worker-hook-policy-fails
e2e_describe "AP-W6: the hook with job 7's worker variables set, flow-ask-policy.sh replaced in a plugin copy by exit 2: denied (A11)"
_policy_repo unset
e2e_plugin_copy bin/flow-ask-policy.sh '#!/bin/sh
exit 2'
# shellcheck disable=SC2046
e2e_run_hook $(ap_vars) "$HOOK" "$(_q "")"
ap_expect_worker_deny
e2e_expect_clean_edges

# AP-W7
_flow_test_begin "ask-worker-hook-calls-nothing"
e2e_new ask-worker-hook-calls-nothing
e2e_describe "AP-W7: the hook with job 7's worker variables set; flow-factory.sh and flow-ask-policy.sh each replaced in a plugin copy by a script that appends to a log (and answers on / autonomous): denied with the fixed text and the log stays empty (D-05: the hook calls nothing in a worker) (A11)"
_policy_repo unset
AP_LOG="$E2E_DIR/calls.log"
: > "$AP_LOG"
# The stand-ins log to $E2E_DIR/calls.log: _e2e_exec exports E2E_DIR.
e2e_plugin_copy bin/flow-factory.sh '#!/bin/sh
printf "flow-factory.sh %s\n" "$*" >> "$E2E_DIR/calls.log"
printf "FACTORY_MODE=on\n"'
e2e_plugin_copy bin/flow-ask-policy.sh '#!/bin/sh
printf "flow-ask-policy.sh %s\n" "$*" >> "$E2E_DIR/calls.log"
printf "autonomous\n"'
# shellcheck disable=SC2046
e2e_run_hook $(ap_vars) "$HOOK" "$(_q "")"
ap_expect_worker_deny
e2e_expect_equal "" "$(cat "$AP_LOG")" "calls the hook made to the wrapper or the policy script"
e2e_describe "AP-W7 control: with no worker variable the same hook runs the policy script, so the log can record a call"
: > "$AP_LOG"
e2e_run_hook "$HOOK" "$(_q "")"
e2e_expect_equal "flow-ask-policy.sh " "$(cat "$AP_LOG")" "calls the hook made outside a worker"
e2e_expect_clean_edges
