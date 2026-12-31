# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
# Every row of the factory's state table driven through `next` (plan 1a T13,
# AC3): for each row id, a witness from the docs checker (a state and a fact
# assignment under which that row wins), seeded into a scratch factory
# directory so the engine's own `next` raises the witness's event with those
# facts, through the test entry point (E, fe_e). Then the moves outside the
# table, a pair with no winning row, the pass_first rule, a change kept
# pending across a move, the derived-fact precedence, creation row 1, and the
# fence (the shipped `next` evaluates no unbuilt fact).
#
# Ways it can be wrong, written down before the checks:
#   EN1  a row is never driven: an id below the table's full count (its rows
#        plus creation row 1) has no passing scenario
#   EN1b a row that runs a 1b handler lands in its target without the
#        handler's effect: the answer, the re-vouch in the line's fields, the
#        status note, the dropped intent, baseline_pending in the fields, the
#        PR close item, the sent intent or the needs-human notice
#   EN2  a stay row or a self-move is "covered" by its end state alone; so
#        each scenario asserts the transition line of the pass that applied
#        the witness's event, whose event is the witness's event (the first
#        such line in that pass), not the last line of events.jsonl
#   EN3  a witness is derived from the engine: the witnesses come from
#        tests/fixtures/factory/witness.py, which runs docs/flow-factory/
#        check_transitions.py's Checker over the table and reads nothing
#        under bin/
#   EN4  the derived-fact precedence is wrong through `next` (journal RM2):
#        with both the confirm and the pre-push inputs, open_pr's stage
#        success parks as a push intent (row 40) instead of row 21f
#   EN5  a pending change is lost across a move (R16)
#   EN6  a person's cancel beats their merge in the same pass (pass_first)
#   EN7  an off-table move (a resume into a state no parking row records)
#        is not refused with exit 3, or changes job.json
#   EN8  the shipped `next` evaluates an unbuilt fact (R22), even with a seam
#        fixture file and a seam variable planted
#   EN9  creation row 1 cannot be produced, or the shipped engine creates a
#        job without the 1b creation conditions
#   ENC  a fact assignment the dependencies forbid, with no winning row, moves
#        the job instead of being refused (plan 3.7(3))
#
# Seeds. A witness's event is raised by the engine's own rules, not by the
# test: a person or launcher event is a J/pending/<seq>-<event>.json file; a
# stage or judge event also has the job's current directive and its result;
# github_change is job.json pending_changes (and the gh pulls fixture for the
# PR facts); lease_expired is a directive with a lease whose launcher and
# child have ended and whose heartbeat is a day old; launch_due is a stage
# state with no current directive; sync_tick needs nothing beyond the state.
# The facts the pair reads come from job.json, the probe record, the clone,
# a live orphan group, a second job holding the slot, the 1c inputs (a live
# session stub's heartbeat, the pass run as next --executor interactive
# below a default-mode session stub, a hold record, the prepare result's
# terminal_reason; plan 1c B12), the 1e inputs (the gate record in a gate
# stage result; job.gate, with a local bare origin whose job branch and the
# PR head are the clone's HEAD for gate_at_head; the seam's built_inputs for
# prelaunch_protected_failed; design-step E-19), for the rows with the push
# effect (21, 30, 34) a local bare origin, the stage result's head at the
# clone's HEAD and, for row 21, the engine copy J/pr/<did>.md and a gh world
# (design-step E-12, E-15; plan W5-1), and the seam for the
# unbuilt ones. Each
# row's fixture names every unbuilt fact the pair reads
# and sets no default_unbuilt, so a fact the engine reads that the table does
# not list for the pair would block it (SEAM_MISSING) and fail the row, and
# a launch_due raised later in the same pass for another pair is blocked
# instead of starting a process.
#
# Run time. One scenario per row id (173 with row 1), not one per (row,
# state) win (594). Two full runs of this file, on a Mac on 2026-11-17, took
# 765 s and 944 s for the 172 row ids and the other groups, 4 to 5 s per
# scenario; 594 scenarios would take 40 minutes or more, past the 900 s the
# plan allows for adding them. The file prints its run time on stdout at the end.
#
# EN_ONLY=<EN1 ... EN9, ENC>, or several separated by spaces, runs only those
# groups. EN_IDS="<id> <id> ..."
# limits EN1 to those row ids (EN1's count check then fails, as it should).

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

EN_T0=$SECONDS
_en_ran=" "
en_run() {
  [ -z "${EN_ONLY:-}" ] || case " $EN_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _en_ran="$_en_ran$1 "
}
EN_WITNESS="$FE_FIXTURES/witness.py"
EN_TABLE="$REPO_ROOT/plugins/flow/references/factory-transitions.json"

# en_gen <witness.py arguments...> — run the generator with the recorded
# interpreter, isolated, from the scratch root; stdout to a file named by
# the first argument. Returns the generator's exit status.
en_gen() {
  local out="$E2E_ROOT/witness-$1.out"
  ( cd "$E2E_ROOT" && "$(fe_python)" -I "$EN_WITNESS" "$@" ) > "$out" 2> "$out.err"
}

# en_events [n] — the job's events.jsonl, one compact line each.
en_events() { jq -c . "$EN_F/jobs/issue-${1:-7}/events.jsonl" 2>/dev/null; }
# en_line <n> <pass> <event> — the first transition line of that pass whose
# event is the given one.
en_line() {
  jq -c --arg p "$2" --arg e "$3" 'select(.type == "transition" and .pass == $p and .event == $e)' \
    "$EN_F/jobs/issue-$1/events.jsonl" 2>/dev/null | head -n 1
}
en_pass() { jq -r '"p\(.pass_seq)"' "$EN_F/state.json" 2>/dev/null; }
en_job() { jq -r "$2" "$EN_F/jobs/issue-$1/job.json" 2>/dev/null; }
en_launches() { if [ -f "$E2E_BIN/claude-launches.log" ]; then wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' '; else echo 0; fi; }

# nx7's sleeper (e2e-factory-engine-next.test.sh): `sleep 120` in a session
# of its own, registered for _fe_cleanup; prints its pid.
en_sleeper() {
  local pid
  pid=$(_fe_in_scratch "$(fe_python)" -I -c 'import subprocess; print(subprocess.Popen(["sleep", "120"], start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).pid)')
  _fe_register "$pid"
  printf '%s' "$pid"
}

# en_dead_pid — the pid of a `sleep 0` that has ended and been reaped.
en_dead_pid() {
  local pid
  sleep 0 & pid=$!
  wait "$pid" 2>/dev/null
  printf '%s' "$pid"
}

# en_scenario_start [record edits] — the scratch main checkout, a probe
# record, the factory enabled; sets EN_F.
en_scenario_start() {
  e2e_repo main
  fe_record "${1:-}"
  fe_enable
  EN_F=$(fe_factory_dir)
}

# en_world <seed.world json> <issue> — the gh stand-in's world for the issue
# (plan 2.7): labelled by a triager before the vouch, and, by the witness's
# flags, an outsider's body edit, a trusted and an untrusted NI-1 reply, a
# close by an outsider, a label removal by a maintainer, an open blocker, and
# the assignment and label of the pending intent already on the issue.
en_world() {
  local w="$1" n="$2" body="The service needs a port setting."
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  if [ "$(jq -r .blocker_open <<<"$w")" = true ]; then
    body="$body
Blocked by #3"
    fe_world_issue 3 "A blocker" "Still open."
  fi
  fe_world_issue "$n" "Add a port setting" "$body"
  fe_world_label "$n" flow:factory triager triage 2026-11-15T23:00:00Z
  if [ "$(jq -r .untrusted_edit <<<"$w")" = true ]; then
    fe_world_perm outsider read
    fe_world_edit "issue:$n" outsider 2026-11-16T01:00:00Z
  fi
  [ "$(jq -r .trusted_reply <<<"$w")" = true ] && fe_world_comment "$n" 201 maintainer write 2026-11-16T01:00:00Z "NI-1: use port 8080"
  [ "$(jq -r .untrusted_reply <<<"$w")" = true ] && fe_world_comment "$n" 202 outsider read 2026-11-16T01:10:00Z "NI-1: use port 9090"
  [ "$(jq -r .untrusted_close <<<"$w")" = true ] && fe_world_close "$n" outsider read 2026-11-16T01:20:00Z
  [ "$(jq -r .cancel <<<"$w")" = true ] && fe_world_label "$n" flow:factory maintainer write 2026-11-16T01:30:00Z unlabeled
  if [ "$(jq -r .observed <<<"$w")" = true ]; then
    jq --arg n "$n" '.issues[$n].assignees = ["flow-e2e-engine"] | .issues[$n].labels += ["flow:in-progress"]' "$FE_WORLD" > "$FE_WORLD.t" \
      && mv "$FE_WORLD.t" "$FE_WORLD"
  fi
  return 0
}

# en_intent <kind> <issue> — record the job's pending intent through the
# GitHub writes module under the job lock, as row 40 does, and set job.json
# pending_intent.
en_intent() {
  fe_py "import _flow_factory_jobs as jobs, _flow_factory_github as G
p = jobs.resolve()
kind, n = '$1', $2
with jobs.job_lock(p, n, timeout=5):
    job = jobs.read_job(p, n)
    if kind == 'assign_label':
        argv, key, body = G.literal_assign_label('flow-e2e/scratch', n, 'flow-e2e-engine', 'flow:in-progress'), ['issueAssign', 'issueUpdate'], None
    else:
        argv, key, body = G.literal_comment('flow-e2e/scratch', n), ['issueUpdate'], 'A notice for the head before the push.'
    iid = G.record_job_intent(p, job, '40', kind, argv, body, key, True, state='waiting_operator', repo='flow-e2e/scratch')
    job['pending_intent'] = {'id': iid, 'kind': kind, 'key': key}
    jobs.write_job(p, job)
print('intent=' + iid)"
  printf 'pending intent: %s\n' "$E2E_OUT" | _e2e_art
}

# en_seed <witness json> — seed the witness's job (and what its facts need)
# into F, and write its seam fixture to $E2E_DIR/fixture.json. Expects
# en_scenario_start to have run.
en_seed() {
  local w="$1" n s j did wt pid start jobfile now_seq pend
  n=$(jq -r .issue <<<"$w"); s=$(jq -r .state <<<"$w")
  j="$EN_F/jobs/issue-$n"
  jobfile="$E2E_DIR/seed-job-$n.json"
  jq -c .seed.job <<<"$w" > "$jobfile"
  if [ "$(jq -r .seed.orphan <<<"$w")" = true ]; then
    pid=$(en_sleeper); start=$(_fe_lstart "$pid")
    fe_mask_pid "$pid" orphan
    jq -c --argjson p "$pid" --arg st "$start" --arg stage "$s" \
      '.orphan_groups = [{"pgid": $p, "start": $st, "stage": $stage, "recorded_at": "2026-11-16T00:00:00Z"}]' \
      "$jobfile" > "$jobfile.t" && mv "$jobfile.t" "$jobfile"
  fi
  fe_job "$n" "$s" "d.update(json.load(open('$jobfile')))"
  if [ "$(jq -r '.seed.world // empty' <<<"$w")" != "" ]; then
    en_world "$(jq -c .seed.world <<<"$w")" "$n"
  fi
  if [ "$(jq -c '.seed.tiers // {}' <<<"$w")" != "{}" ]; then
    e2e_user_settings "$(jq -c --argjson t "$(jq -c .seed.tiers <<<"$w")" '.tiers = ((.tiers // {}) + $t)' "$E2E_HOME/.claude/settings.flow.json")"
  fi
  if [ "$(jq -r '.seed.pending_intent // empty' <<<"$w")" != "" ]; then
    en_intent "$(jq -r .seed.pending_intent.kind <<<"$w")" "$n"
  fi
  if [ "$(jq -r '.seed.question // empty' <<<"$w")" != "" ]; then
    mkdir -p "$j/questions"
    jq -n --arg k "issue-$n-j1" '{job: $k, id: "NI-1", text: "Which port?", round: 1}' > "$j/questions/NI-1.json"
  fi
  if [ "$(jq -r '.seed.issue_md // false' <<<"$w")" = true ]; then
    mkdir -p "$j/in-copies"
    printf '<<<UNTRUSTED_ISSUE_TITLE>>>\n> Add a port setting\n<<<END_UNTRUSTED_ISSUE_TITLE>>>\n\nOther comments: none\n' > "$j/in-copies/issue.md"
  fi
  if [ "$(jq -r '.seed.judge_launch // empty' <<<"$w")" != "" ]; then
    fe_judge_says "$(jq -c .seed.judge_launch <<<"$w")"
  fi
  if [ "$(jq -r .seed.slot <<<"$w")" = other_job ]; then
    fe_job 99 needs_human "d['holds_slot'] = True; d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
  fi
  if [ "$(jq -r .seed.clone <<<"$w")" = true ]; then
    fe_job_clone "$n"
    wt=$(en_job "$n" .worktree)
    if [ "$(jq -r .seed.dirty <<<"$w")" = true ]; then
      printf 'dirty\n' > "$wt/fe-dirty.txt"
    fi
    if [ "$(jq -r .seed.config_change <<<"$w")" = true ]; then
      _fe_in_scratch git -C "$wt" config filter.fe.clean true
    fi
  fi
  # Plan W3-2 (witness.py seed_1d): the spec check's risk file, and for
  # build_criteria_changed true a journal commit with a marked criteria item
  # on the clone's HEAD, judged by a verdict whose criteria_commit is the
  # commit before it.
  EN_VERDICT=null
  if [ "$(jq -r '.seed.spec_risk_file // empty' <<<"$w")" != "" ]; then
    mkdir -p "$j/spec"
    jq -n --arg c "$(jq -r .seed.spec_risk_file <<<"$w")" '{check: $c, intake: "low"}' > "$j/spec/risk.json"
  fi
  if [ "$(jq -r '.seed.criteria_commit // false' <<<"$w")" = true ]; then
    wt=$(en_job "$n" .worktree)
    EN_BASE=$(_fe_in_scratch git -C "$wt" rev-parse HEAD)
    mkdir -p "$wt/.decisions"
    printf '# Issue %s\n\n## Factory criteria\n\n<!-- flow-factory job=issue-%s-j1 -->\n- [ ] the criterion holds\n' "$n" "$n" > "$wt/.decisions/issue-$n.md"
    _fe_in_scratch sh -c 'cd "$1" && git add -A && git -c commit.gpgsign=false commit -q -m criteria' _ "$wt" \
      || _e2e_result fail "en_seed: the criteria commit in job $n's clone"
    EN_VERDICT=$(jq -cn --arg b "$EN_BASE" --arg h "$(_fe_in_scratch git -C "$wt" rev-parse HEAD)" '{overall: "PASS",
      detail: "", charged_usd: null, criteria_changed: true, criteria_commit: $b, judged_head: $b, commit: $h,
      goal_sha256: ("0" * 64)}')
  fi
  # Design-step E-10 (witness.py seed_1e): gate_at_head true reads the
  # clone's HEAD in the main checkout, the job branch fetched from origin and
  # the PR head the sync read, each equal to job.gate.head_sha. So: a local
  # bare origin whose job branch is the clone's HEAD H, and job.gate (a pass
  # at H), job.head_sha and the PR fixture's head all set to H.
  EN_PRJ=$(jq -c '.seed.pr_fixture.json // empty' <<<"$w")
  if [ "$(jq -r '.seed.gate_at_head // false' <<<"$w")" = true ]; then
    wt=$(en_job "$n" .worktree)
    fe_origin_local
    EN_GH=$(_fe_in_scratch git -C "$wt" rev-parse HEAD)
    _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$wt" "+HEAD:refs/heads/$(en_job "$n" .branch)" \
      || _e2e_result fail "en_seed: job $n's clone HEAD to the bare origin's job branch"
    jq --arg h "$EN_GH" --arg r "$j/round-0/gate-$EN_GH.json" '.gate = {head_sha: $h, base_sha: $h, round: 0,
      result: "pass", record: $r} | .head_sha = $h' "$j/job.json" > "$j/job.json.t" && mv "$j/job.json.t" "$j/job.json"
    [ -n "$EN_PRJ" ] && EN_PRJ=$(jq -c --arg h "$EN_GH" '.head.sha = $h' <<<"$EN_PRJ")
    printf 'gate_at_head seed: the bare origin job branch, job.gate, job.head_sha and the PR head at the clone HEAD\n' | _e2e_art
  fi
  if [ -n "$EN_PRJ" ]; then
    fe_gh "$(jq -r .seed.pr_fixture.key <<<"$w")" "$EN_PRJ"
  fi
  # Plan W5-1 (witness.py seed_1e): a row with the push effect pushes the
  # clone's HEAD to a local bare origin, and its stage result's head is that
  # commit (design-step E-12: else push_head_not_stage_head).
  EN_HEAD=""
  if [ "$(jq -r '.seed.push // false' <<<"$w")" = true ]; then
    fe_origin_local
    EN_HEAD=$(_fe_in_scratch git -C "$(en_job "$n" .worktree)" rev-parse HEAD)
    printf 'push seed: a local bare origin, and the stage result head at the clone HEAD\n' | _e2e_art
  fi
  did=$(jq -r '.seed.directive.id // empty' <<<"$w")
  # Plan W5-1 (witness.py seed_1e, design-step F-12): a row that posts the
  # stage's markers needs the job's PR in the world, at the result's head so
  # the sync sees no foreign head, and the engine copies of the stage's out
  # files as check_review_out leaves them under J/review/<did>/; a review's
  # ledger entry also reads the launch's J/round-<k>/route.env.
  if [ -n "$(jq -r '.seed.posts // empty' <<<"$w")" ]; then
    fe_world_pull 12 "$(en_job "$n" .branch)" flow-e2e-engine write "Closes #$n"
    if [ -n "$EN_HEAD" ]; then
      _fe_world "PR 12 at the result head" --arg h "$EN_HEAD" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
    fi
    mkdir -p "$j/review/$did"
    if [ "$(jq -r .seed.posts <<<"$w")" = review ]; then
      printf 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n' > "$j/review/$did/review-body.md"
      printf 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' > "$j/review/$did/resolution-marker.md"
      EN_ROUND=$(en_job "$n" '.round // 0')
      mkdir -p "$j/round-$EN_ROUND"
      printf 'ROUTE_RISK=low\nROUTE_SURFACES=\nROUTE_CATEGORIES=\nSECURITY_RUNS=1\nINTEGRATION=off\nCRITIC=off\nROUTE_HEAD=%s\nROUTE_BASIS=gate_record\n' "${EN_HEAD:-$(en_job "$n" .head_sha)}" > "$j/round-$EN_ROUND/route.env"
    else
      printf 'Fixed.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' > "$j/review/$did/resolution.md"
    fi
    printf 'posts seed: PR 12 in the world, the %s copies and route.env\n' "$(jq -r .seed.posts <<<"$w")" | _e2e_art
  fi
  # Row 21 reads the PR text from the engine copy J/pr/<did>.md (design-step
  # E-15 Copy), which the launcher writes beside a real open_pr result.
  if [ "$(jq -r '.seed.pr_copy // false' <<<"$w")" = true ]; then
    mkdir -p "$j/pr"
    printf '<!-- factory-pr job=issue-%s-j1 -->\n# Add a port setting\n\nAdd the port setting.\n\nCloses #%s\n' "$n" "$n" > "$j/pr/$did.md"
  fi
  if [ -n "$did" ]; then
    fe_directive "$did" "$(jq -r '.seed.directive | "d[\"kind\"] = \"\(.kind)\"; d[\"max_budget_usd\"] = \(.max_budget_usd)" + (if .kind == "worker" then "" else "; d[\"session_id\"] = None; d[\"prompt_template\"] = None; d[\"timeout_seconds\"] = None; d[\"allowed_tools\"] = None" end)' <<<"$w")"
  fi
  if [ "$(jq -r '.seed.result // empty' <<<"$w")" != "" ]; then
    mkdir -p "$j/results"
    jq -n --arg d "$did" --argjson r "$(jq -c .seed.result <<<"$w")" '{directive: $d, outcome: $r.outcome,
      written_at: "2026-11-16T00:00:00Z", event: $r.event, session_id: null, num_turns: null,
      api_error_status: null, is_error: null, permission_denials: null, terminal_reason: ($r.terminal_reason // null),
      charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null}
      + (if $r.judge then {judge: $r.judge} else {} end)
      + (if $r.parked_qid then {parked_qid: $r.parked_qid} else {} end)
      + (if $r.gate then {gate: $r.gate} else {} end)
      + (if $v != null then {verdict: $v} else {} end)
      + (if $hd != "" then {head: $hd} else {} end)' --argjson v "$EN_VERDICT" --arg hd "$EN_HEAD" > "$j/results/$did.json"
  fi
  if [ "$(jq -r .seed.lease <<<"$w")" = true ]; then
    pid=$(en_dead_pid)
    jq -n --arg d "$did" --arg k "$(jq -r .seed.directive.kind <<<"$w")" --argjson p "$pid" '{directive: $d, kind: $k,
      host: "fe-host", launcher_pid: $p, launcher_start: "Mon Nov 16 00:00:00 2026",
      started_at: "2026-11-16T00:00:00Z", heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p,
      child_start: "Mon Nov 16 00:00:00 2026", revoked_at: null}' > "$j/directives/$did.lease.json"
  fi
  pend=$(jq -c '.seed.pending // empty' <<<"$w")
  if [ -n "$pend" ] && [ "$(jq -r '.seed.approve_head // false' <<<"$w")" = true ]; then
    # A gate-origin approval names the clone's HEAD (design-step D-18).
    pend=$(jq -c --arg h "$(_fe_in_scratch git -C "$(en_job "$n" .worktree)" rev-parse HEAD)" '.args.head = $h' <<<"$pend")
  fi
  if [ -n "$pend" ]; then
    mkdir -p "$j/pending"
    now_seq=$(printf '%020d' 1)
    jq -n --argjson p "$pend" '{event: $p.event, args: $p.args, channel: $p.channel,
      caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: $p.facts,
      raised_at: "2026-11-16T00:00:00Z"}' > "$j/pending/$now_seq-$(jq -r .event <<<"$pend").json"
  fi
  # Plan 1c B12 (seed_1c): the hold record of the answered worker question,
  # as the engine owns it (decisions Q6), seeded by hand, held from now (the
  # engine's count parks a hold past askHoldSeconds before the answer).
  if [ "$(jq -r '.seed.hold // empty' <<<"$w")" != "" ]; then
    mkdir -p "$j/questions"
    jq -n --arg k "issue-$n-j1" --argjson h "$(jq -c .seed.hold <<<"$w")" '{job: $k, id: $h.qid,
      text: "Which port?", round: null, stage: $h.stage, directive: $h.directive, hold: "held",
      held_since: (now | strftime("%Y-%m-%dT%H:%M:%SZ")), polls: 1, poll_bytes: 0, answer_event: null}' > "$j/questions/$(jq -r .seed.hold.qid <<<"$w").json"
    # The same question in the clone's store, stored by flow-question.sh
    # with the recorded interpreter first on PATH (row 67c answers it there).
    wt=$(en_job "$n" .worktree)
    _fe_in_scratch sh -c 'cd "$1" && PATH="$2:$PATH" FLOW_QUESTION_ID_HINT="$3" exec "$4" add --situation "Which port?" \
        --tried "read the config" --option 5100 --option 5110 --recommendation 5100 --blocking yes --risk low \
        --command "e2e EN1" --class decision --issue "$5"' en-ask "$wt" "$(dirname "$(fe_python)")" \
      "$(jq -r .seed.hold.qid <<<"$w")" "$E2E_ACTIVE_PLUGIN/bin/flow-question.sh" "$n" > /dev/null \
      || _e2e_result fail "flow-question.sh add in job $n's clone"
  fi
  # A present interactive executor: a live session stub's heartbeat, written
  # by the engine's own writer below it, from the mode record the stub writes
  # just before.
  if [ "$(jq -r '.seed.heartbeat // false' <<<"$w")" = true ]; then
    fe_session_stub en default "$(fe_python)" -E -c "import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import _flow_factory_jobs as jobs, _flow_factory_executor as fexec
print('heartbeat', fexec.write_heartbeat(jobs.resolve(create=False)) is not None)" "$E2E_ACTIVE_PLUGIN/bin"
    e2e_expect_line "heartbeat True"
  fi
  jq -c .fixture <<<"$w" > "$E2E_DIR/fixture.json"
  printf 'witness: %s\n' "$w" | _e2e_art
}

# en_next <witness json> — the witness's pass: E's next, headless, or
# interactive below a default-mode session stub when the witness needs
# executor_can_confirm true (plan 1c B12, seed_1c).
en_next() {
  if [ "$(jq -r '.seed.session // empty' <<<"$1")" = default ]; then
    _fe_py_cmd fe_e "$E2E_DIR/fixture.json" next --executor interactive || return 1
    fe_session_stub en default "${FE_CMD[@]}"
  else
    fe_e "$E2E_DIR/fixture.json" next --executor headless
  fi
}

# en_worker_plugin <stage> — a plugin copy whose first-launch prompt for the
# stage is a stand-in RUN line in place of the shipped slash command (1d ships
# every stage's template), and the worker stand-in giving a success, for the
# one witness whose row starts a real worker launch.
en_worker_plugin() {
  e2e_plugin_copy "templates/factory/$1.prompt.md" 'RUN: true'
  fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
}

# en_expect_witness <witness json> <pass id> — the checks every row
# scenario makes after its pass (EN1, EN2).
en_expect_witness() {
  local w="$1" p="$2" n s e row to stay line got
  n=$(jq -r .issue <<<"$w"); s=$(jq -r .state <<<"$w"); e=$(jq -r .event <<<"$w")
  row=$(jq -r .expect.row <<<"$w"); to=$(jq -r '.expect.to // empty' <<<"$w"); stay=$(jq -r '.expect.stay // false' <<<"$w")
  line=$(en_line "$n" "$p" "$e")
  e2e_expect_equal "$row" "$(jq -r '.row // "none"' <<<"${line:-{\}}")" "row of the first $e transition line of pass $p"
  e2e_expect_equal "$s" "$(jq -r '.from // "none"' <<<"${line:-{\}}")" "its from"
  if [ "$stay" = true ]; then
    e2e_expect_equal "true null" "$(jq -r '"\(.stay) \(.to)"' <<<"${line:-{\}}")" "its stay and to (a stay row)"
  else
    e2e_expect_equal "false $to" "$(jq -r '"\(.stay) \(.to)"' <<<"${line:-{\}}")" "its stay and to"
    e2e_expect_equal "$to" "$(en_job "$n" .state)" "job.json state after the pass"
    if [ "$(jq -r '.expect.holds_slot // empty' <<<"$w")" = false ]; then
      e2e_expect_equal false "$(en_job "$n" .holds_slot)" "holds_slot on entry to $to (T:conventions.slots)"
    fi
  fi
  got=$(printf '%s\n' "$E2E_ERR" | grep -c "^SEAM_MISSING=.* state=$s event=$e\$")
  e2e_expect_equal 0 "$got" "SEAM_MISSING lines for the witness pair"
}

# en_expect_effects <witness json> <pass id> — the 1b caller and job handler
# effects of the witness's row, read from the row's effect texts in the table
# (plan B14 test plan: each of the rows that run a 1b handler asserts its
# handler's effect: the outbox item, the field in the line's fields, or the
# answer). Only a row that applied is checked.
en_expect_effects() {
  local w="$1" p="$2" n id e line effects j item hd
  n=$(jq -r .issue <<<"$w"); id=$(jq -r .id <<<"$w"); e=$(jq -r .event <<<"$w")
  j="$EN_F/jobs/issue-$n"
  line=$(en_line "$n" "$p" "$e")
  [ -n "$line" ] || return 0
  effects=$(jq -c --arg id "$id" '[.rows[] | select(.id == $id) | .effects[]] | .[0:]' "$EN_TABLE")
  # Source: T:8a, 9a, 44v, 44u, 44w, 44x, 44q ("record the answer"), and
  # journal wave 3 for row 44: the stored answer's qid and text (witness
  # PERSON_ARGS) are in the answers file.
  if jq -e 'any(.[]; test("^record the answer($| in the job)"))' <<<"$effects" >/dev/null || [ "$id" = 44 ]; then
    e2e_expect_equal '[{"qid":"NI-1","text":"use port 8080"}]' "$(jq -c 'map({qid, text})' "$j/answers.json" 2>/dev/null)" "row $id: the answer in answers.json"
  fi
  # Source: T:8 ("record the answer comment ids in events.jsonl").
  if jq -e 'any(.[]; test("^record the answer comment ids"))' <<<"$effects" >/dev/null; then
    e2e_expect_equal 1 "$(jq -c 'select(.type == "answer_comments")' "$j/events.jsonl" | grep -c .)" "row $id: one answer_comments line"
  fi
  # Source: T:8r, 9r, 44c, 44d, 47, 44r ("re-vouch"): vouch_at = now, carried
  # in the line's fields (plan 2.2).
  if jq -e 'any(.[]; test("^re-vouch"))' <<<"$effects" >/dev/null; then
    # vouch_at is the time of the pass: compared here, masked in the artifact.
    fe_mask_found "$(en_job "$n" .vouch_at)"
    e2e_expect_equal "moved $(en_job "$n" .vouch_at)" "$(jq -r 'if .fields.vouch_at == "2026-11-16T00:00:00Z" or .fields.vouch_at == null then "kept" else "moved" end + " " + (.fields.vouch_at // "none")' <<<"$line")" "row $id: vouch_at moved, in the line's fields"
  fi
  # Source: the rows whose refusal text plan B13's table hands to refuse_note
  # (8t, 44t, 41n, 44u, 44z, 45z, 45v, 45w): a status note recorded in the
  # outbox for the row.
  if case " 8t 44t 41n 44u 44z 45z 45v 45w " in *" $id "*) true ;; *) false ;; esac; then
    e2e_expect_equal 1 "$(cat "$j/outbox/"*.json 2>/dev/null | jq -r --arg r "$id" 'select(.row == $r and .kind == "comment") | .id' | grep -c .)" "row $id: one status note in the outbox"
  fi
  # Source: T:50, 51w, 51bw, 52wp, 53uw ("drop the pending intent"), plan 2.2
  # "Dropped items": the seeded pending intent gets an intent_dropped line
  # and its item is dropped.
  if jq -e 'any(.[]; test("drop the pending intent"))' <<<"$effects" >/dev/null && [ "$(jq -r '.seed.pending_intent // empty' <<<"$w")" != "" ]; then
    item="issue-$n-j1-40-1"
    e2e_expect_equal "1 dropped" "$(jq -c --arg i "$item" 'select(.type == "intent_dropped" and .id == $i)' "$j/events.jsonl" | grep -c .) $(jq -r .status "$j/outbox/$item.json" 2>/dev/null)" "row $id: the pending intent dropped"
  fi
  # Source: the rows with "set baseline_pending" (B13 baseline handler): the
  # line's fields carry baseline_pending true.
  if jq -e 'any(.[]; . == "set baseline_pending")' <<<"$effects" >/dev/null; then
    e2e_expect_equal true "$(jq -r '.fields.baseline_pending' <<<"$line")" "row $id: baseline_pending in the line's fields"
  fi
  # Source: T:19, 42, 48, 53, 53b ("close ... PR through the outbox"): one
  # pr_close item when the job has a PR, none without.
  if jq -e 'any(.[]; test("PR through the outbox"))' <<<"$effects" >/dev/null; then
    e2e_expect_equal "$(if [ "$(jq -r '.seed.job.pr // empty' <<<"$w")" != "" ]; then echo 1; else echo 0; fi)" "$(cat "$j/outbox/"*.json 2>/dev/null | jq -r --arg r "$id" 'select(.row == $r and .kind == "pr_close") | .id' | grep -c .)" "row $id: pr_close items"
  fi
  # Source: T:41, 41e, 41k (run, or record the observed effect of, the
  # pending intent; plan 2.2: the item becomes sent).
  case "$id" in 41|41e|41k)
    e2e_expect_equal sent "$(jq -r .status "$j/outbox/issue-$n-j1-40-1.json" 2>/dev/null)" "row $id: the pending intent's item is sent" ;;
  esac
  # Source: design-step E-12 and E-15 (plan W5-1): a row with the push effect
  # (T:21, 30, 34) pushes the clone's HEAD to the bare origin's job branch and
  # records it as head_sha; row 21 also writes the draft PR and records it
  # (one pr_recorded line, job.pr set).
  if jq -e 'any(.[]; . == "push")' <<<"$effects" >/dev/null && [ "$e" = stage_succeeded ]; then
    hd=$(_fe_in_scratch git -C "$(en_job "$n" .worktree)" rev-parse HEAD)
    e2e_expect_equal "$hd $hd" "$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse -q --verify "refs/heads/$(en_job "$n" .branch)") $(en_job "$n" .head_sha)" "row $id: the bare origin's job branch and head_sha are the clone HEAD"
    if [ "$id" = 21 ]; then
      e2e_expect_equal "1 true" "$(jq -c 'select(.type == "pr_recorded")' "$j/events.jsonl" | grep -c .) $(jq -r '.pr != null' "$j/job.json")" "row 21: one pr_recorded line and job.pr set"
    fi
  fi
  # Source: plan B14 step 8: on entry to needs_human, one needs-human notice
  # recorded for the row; plan 1c B14: with reason question (rows 43, 43qr)
  # also one question notice, posted alongside it.
  if [ "$(jq -r '.expect.to // empty' <<<"$w")" = needs_human ]; then
    if jq -e 'any(.[]; . == "reason question")' <<<"$effects" >/dev/null; then
      e2e_expect_equal 2 "$(cat "$j/outbox/"*.json 2>/dev/null | jq -r --arg r "$id" 'select(.row == $r and .kind == "comment" and .state_at_write == "needs_human") | .id' | grep -c .)" "row $id: the needs-human and the question notice"
      e2e_expect_equal 1 "$(cat "$j/outbox/"*.body.md 2>/dev/null | grep -c 'asked a question it cannot go on without')" "row $id: one question notice body"
    else
      e2e_expect_equal 1 "$(cat "$j/outbox/"*.json 2>/dev/null | jq -r --arg r "$id" 'select(.row == $r and .kind == "comment" and .state_at_write == "needs_human") | .id' | grep -c .)" "row $id: one needs-human notice"
    fi
  fi
}

EN_FAILS_BEFORE=0
en_mark() { EN_FAILS_BEFORE=$FLOW_TEST_FAIL; }
en_passed() { [ "$FLOW_TEST_FAIL" = "$EN_FAILS_BEFORE" ]; }

# ---------------------------------------------------------------- EN1, EN2, EN3
if en_run EN1; then
_flow_test_begin "every row of the table, through next, lands in its target (EN1, EN2, EN3)"
EN_ROWS_OUT="$E2E_ROOT/witness-rows.out"
en_gen rows
EN_GEN_RC=$?
e2e_new en1-generate
e2e_describe "witness.py rows: one witness per row id from the docs checker"
printf 'generator exit status: %s\n%s\n' "$EN_GEN_RC" "$(cat "$EN_ROWS_OUT.err")" | _e2e_art
e2e_expect_equal 0 "$EN_GEN_RC" "witness.py rows exit status"
EN_COVER=$(tail -n 1 "$EN_ROWS_OUT")
printf '%s\n' "$EN_COVER" | _e2e_art
# Source: the table itself (its row ids), read with jq here, and the checker
# (its wins), counted by the generator.
EN_TABLE_IDS=$(jq '[.rows[].id] | unique | length' "$EN_TABLE")
EN_WINS_IDS=$(sed -n 's/^coverage ids \([0-9]*\)\/\([0-9]*\) .*/\1 \2/p' <<<"$EN_COVER")
e2e_expect_equal "$EN_TABLE_IDS $EN_TABLE_IDS" "$EN_WINS_IDS" "the generator's witnessed ids and the table's row ids"
e2e_expect_equal 0 "$(grep -c '_flow_factory\|plugins/flow/bin' "$EN_WITNESS")" "witness.py names nothing under bin/ (EN3)"

EN_COVERED=""
EN_SUMMARY="$E2E_ROOT/en1-summary.txt"
: > "$EN_SUMMARY"
while IFS= read -r EN_W; do
  case "$EN_W" in '{'*) ;; *) continue ;; esac
  EN_ID=$(jq -r .id <<<"$EN_W")
  if [ -n "${EN_IDS:-}" ]; then
    case " $EN_IDS " in *" $EN_ID "*) ;; *) continue ;; esac
  fi
  en_mark
  fe_new "en1-row-$EN_ID"
  # Source: docs/flow-factory/check_transitions.py's Checker over the table
  # (the witness's row wins its pair under its assignment); plan T13 seeds.
  e2e_describe "row $EN_ID: $(jq -r '"\(.state) \(.event) -> \(.to_text)"' <<<"$EN_W")"
  en_scenario_start "$(jq -r 'if .seed.stale_probes then "d[\"groups\"][\"platform\"][\"keyed_on\"][\"claude_version\"] = \"2.1.300 (Claude Code)\"" else "" end' <<<"$EN_W")"
  en_seed "$EN_W"
  EN_WL=$(jq -r .seed.worker_launch <<<"$EN_W")
  [ "$EN_WL" = true ] && en_worker_plugin "$(jq -r .state <<<"$EN_W")"
  en_next "$EN_W"
  e2e_expect_equal 0 "$E2E_RC" "next exit status ($(printf '%s' "$E2E_OUT$E2E_ERR" | tr '\n' ' ' | cut -c1-300))"
  en_expect_witness "$EN_W" "$(en_pass)"
  en_expect_effects "$EN_W" "$(en_pass)"
  EN_JL=$(jq -r '.seed.judge_launch // empty' <<<"$EN_W")
  if [ -n "$EN_JL" ]; then
    # Plan B14 step 11: row 66i launches the intake judge for real; its
    # result holds the judge reply.
    EN_D=$(en_job 7 .directive)
    e2e_expect_equal "judge intake" "$(jq -r '"\(.kind) \(.stage)"' "$EN_F/jobs/issue-7/directives/$EN_D.json" 2>/dev/null)" "a judge directive was created"
    fe_wait_for 45 "[ -f '$EN_F/jobs/issue-7/results/$EN_D.json' ]"
    e2e_expect_equal ACCEPT "$(jq -r '.judge.decision' "$EN_F/jobs/issue-7/results/$EN_D.json" 2>/dev/null)" "the result holds the judge reply"
    e2e_expect_equal 1 "$(en_launches)" "claude launches (the judge)"
  elif [ "$EN_WL" = true ]; then
    EN_D=$(en_job 7 .directive)
    e2e_expect_equal 1 "$(jq -r '"\(.kind == "worker")"' "$EN_F/jobs/issue-7/directives/$EN_D.json" 2>/dev/null | grep -c true)" "a worker directive was created"
    fe_wait_for 45 "[ -f '$EN_F/jobs/issue-7/results/$EN_D.json' ]"
    EN_LP=$(jq -r '.launcher_pid // empty' "$EN_F/jobs/issue-7/directives/$EN_D.lease.json" 2>/dev/null)
    [ -n "$EN_LP" ] && fe_wait_for 15 "! kill -0 $EN_LP 2>/dev/null"
    e2e_expect_equal 1 "$(en_launches)" "claude launches"
  else
    e2e_expect_equal 0 "$(en_launches)" "claude launches (no worker launch for this row)"
  fi
  EN_BODY=$(jq -r '.seed.bodies | keys[0] // empty' <<<"$EN_W")
  if [ -n "$EN_BODY" ]; then
    EN_D=$(en_job 7 .directive)
    e2e_expect_equal "${EN_BODY%%:*}" "$(jq -r .kind "$EN_F/jobs/issue-7/directives/$EN_D.json" 2>/dev/null)" "the directive's kind"
    e2e_expect_equal 1 "$(find "$EN_F/jobs/issue-7/results" -name "$EN_D.json" 2>/dev/null | wc -l | tr -d ' ')" "the body's result written inline (plan 2.11 kind 4)"
  fi
  fe_art_state 7
  if en_passed; then
    EN_COVERED="$EN_COVERED $EN_ID"
    printf '%s %s %s -> %s\n' "$EN_ID" "$(jq -r .state <<<"$EN_W")" "$(jq -r .event <<<"$EN_W")" \
      "$(jq -r 'if .expect.stay then "stay" else .expect.to end' <<<"$EN_W")" >> "$EN_SUMMARY"
  fi
done < "$EN_ROWS_OUT"
fi

# ---------------------------------------------------------------- EN9 (row 1)
if en_run EN1 || en_run EN9; then
_flow_test_begin "creation row 1: created when the conditions hold, through E and through the shipped wrapper (EN9, AC1)"
en_mark
# en9_world <label actor> <role> — a world with issue 9 open and labelled
# flow:factory at 2026-11-16T10:00:00Z by the actor.
en9_world() {
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 9 "Issue nine" "Do the thing."
  fe_world_label 9 flow:factory "$1" "$2" 2026-11-16T10:00:00Z
}
EN_ISSUES_KEY='api_--paginate_--slurp_repos_flow-e2e_scratch_issues?labels=flow:factory&state=open&per_page=100'
# gh api --paginate --slurp prints a list of pages.
EN_ISSUE9='[[{"number": 9, "state": "open", "labels": [{"name": "flow:factory"}], "updated_at": "2026-11-16T10:00:00Z"}]]'
fe_new en9a-row-1-created
# Source: T:creation row 1 (an open issue with the queue label, labelled by
# triage access or higher, no open job, no non-factory closing PR by write
# access -> queued); plan 2.2 (vouch_at and vouch_event_id from the label
# event, base from the repository's default_branch, B14 step 2); plan 5.3
# Fact inputs (creation_allowed from B4's creation_conditions, no seam).
e2e_describe "an open issue 9 labelled flow:factory by triager (triage) at 10:00 and no job; the ordinary seam, which gives no creation input"
en_scenario_start
en9_world triager triage
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "issue-9-j1 queued 2026-11-16T10:00:00Z main" "$(en_job 9 '"\(.key) \(.state) \(.vouch_at) \(.base)"')" "job issue-9-j1 key, state, vouch_at, base"
e2e_expect_equal "$(jq -r '.events["9"][0].id' "$FE_WORLD")" "$(en_job 9 .vouch_event_id)" "vouch_event_id is the label event's id"
e2e_expect_equal "created 1 queued" "$(jq -r 'select(.type == "created") | "\(.type) \(.row) \(.to)"' "$EN_F/jobs/issue-9/events.jsonl" 2>/dev/null)" "the created event"
fe_art_state 9

fe_new en9s-sync-gh-fails
# Source: plan 2.18 (a sync that cannot read GitHub says so); the issues call
# fails as an expired token does.
e2e_describe "the creation scan's gh call exits 1 with HTTP 401 Bad credentials"
en_scenario_start
fe_gh "$EN_ISSUES_KEY" 'fail 1 HTTP 401: Bad credentials (https://api.github.com/repos/flow-e2e/scratch/issues)'
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^{"status":"PAUSED sync_failed gh exited 1: HTTP 401: Bad credentials')" "the sync_failed status line"
e2e_expect_equal null "$(jq -r '.last_sync_at' "$EN_F/state.json" 2>/dev/null)" "state.json last_sync_at"

fe_new en9l-sync-label-encoded
# Source: RFC 3986 (a space is %20 and & is %26 in a query value); the label
# setting goes into the issues query as one value.
e2e_describe "flow.factory.label is 'my label&x'; the issues call names it encoded and is paged"
en_scenario_start
e2e_user_settings "$(jq -c '.flow.factory.label = "my label&x"' "$E2E_HOME/.claude/settings.flow.json")"
fe_e ordinary.json next --executor headless
e2e_expect_equal 1 "$(grep -cF 'api --paginate --slurp repos/flow-e2e/scratch/issues?labels=my%20label%26x&state=open&per_page=100' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)" "the issues call with the label encoded"

fe_new en9b-row-1-not-allowed
# Source: T:creation row 1 (the label actor needs triage access or higher;
# a non-factory PR closing the issue by write access blocks queueing).
e2e_describe "the same issue labelled by reader (read access); then labelled by triager with an open PR 40 closing #9 by maintainer (write) from a non-factory branch"
en_scenario_start
e2e_user_settings "$(jq -c '.flow.factory.syncIntervalSeconds = 0' "$E2E_HOME/.claude/settings.flow.json")"
en9_world reader read
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal no "$([ -e "$EN_F/jobs/issue-9" ] && echo yes || echo no)" "a job folder for issue 9 (label by read access)"
en9_world triager triage
fe_world_pull 40 fix-nine maintainer write "Closes #9"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status with the PR ($E2E_ERR)"
e2e_expect_equal no "$([ -e "$EN_F/jobs/issue-9" ] && echo yes || echo no)" "a job folder for issue 9 (a closing PR by write access)"

fe_new en9c-row-1-shipped
# Source: plan 1.3 (1b makes creation_allowed built, so the shipped engine
# creates the job; outside E no seam is read); T:creation row 1.
e2e_describe "the issue labelled by triager, through the shipped wrapper, enabled"
en_scenario_start
en9_world triager triage
e2e_run_bin bin/flow-factory.sh next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "issue-9-j1 queued" "$(en_job 9 '"\(.key) \(.state)"')" "job issue-9-j1 created by the shipped engine"
e2e_expect_no_out "BLOCKED_UNBUILT job=issue-9-j1"
en_passed && EN_COVERED="${EN_COVERED:-} 1"
fi

# ---------------------------------------------------------------- EN1 count
if en_run EN1; then
_flow_test_begin "every row id of the table is driven (EN1)"
e2e_new en1-coverage
# Source: the table's row ids plus creation row 1, counted here with jq.
EN_ALL=$(jq '([.rows[].id] + [.creation[].id]) | unique | length' "$EN_TABLE")
EN_N=$(printf '%s\n' $EN_COVERED | grep -c .)
EN_MISSING=$(comm -23 <(jq -r '([.rows[].id] + [.creation[].id]) | unique | .[]' "$EN_TABLE" | sort) \
  <(printf '%s\n' $EN_COVERED | sort))
e2e_describe "the ids whose scenario passed, against the table's ids"
{
  printf 'ids %s/%s %s\n' "$EN_N" "$EN_ALL" "$(sed -n 's/^coverage ids [0-9/]* //p' <<<"${EN_COVER:-}")"
  cat "$EN_SUMMARY" 2>/dev/null
  printf '1 none issue_labelled -> queued\n'
} | _e2e_art
e2e_expect_equal "$EN_ALL" "$EN_N" "row ids driven to their target (missing: $(printf '%s' "$EN_MISSING" | tr '\n' ' '))"
printf 'en1: ids %s/%s\n' "$EN_N" "$EN_ALL"
fi

# ---------------------------------------------------------------- EN4
if en_run EN4; then
_flow_test_begin "derived precedence through next: the pre-push failure wins over the confirm park (EN4, RM2)"
fe_new en4-rm2
# Source: journal RM2; T:21f (open_pr stage_succeeded, prepush_protected_failed
# true, precedence 44, needs_human, no push) and T:40 (blocking_write_confirm,
# precedence 45); plan 2.11 choose() step 4 (the pre-push check comes first).
e2e_describe "open_pr with a stage success; derived inputs: push and PR create or edit resolve to confirm, and the pre-push check fails"
en_gen row 21f open_pr
EN_W=$(cat "$E2E_ROOT/witness-row.out")
en_scenario_start
en_seed "$EN_W"
# Plan B14 step 0: the confirm input comes from the tier keys (push and
# prCreate at confirm in the user settings), the pre-push input from the seam.
e2e_user_settings "$(jq -c '.tiers = ((.tiers // {}) + {"push": "confirm", "prCreate": "confirm"})' "$E2E_HOME/.claude/settings.flow.json")"
jq -c '.derived_inputs = {"prepush_fails": true}' "$E2E_DIR/fixture.json" > "$E2E_DIR/fixture.t" \
  && mv "$E2E_DIR/fixture.t" "$E2E_DIR/fixture.json"
fe_e "$E2E_DIR/fixture.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
EN_L=$(en_line 7 "$(en_pass)" stage_succeeded)
e2e_expect_equal "21f needs_human" "$(jq -r '"\(.row) \(.to)"' <<<"${EN_L:-{\}}")" "row and target"
e2e_expect_equal needs_human "$(en_job 7 .state)" "job.json state"
# Plan B14 step 8: entering needs_human records the needs-human notice and
# the label; nothing else, and no push intent.
e2e_expect_equal "comment label_add" "$(cat "$EN_F/jobs/issue-7/outbox/"*.json 2>/dev/null | jq -rs 'map(.kind) | sort | join(" ")')" "outbox items (the two notices, no push intent)"
fe_art_state 7
fi

# ---------------------------------------------------------------- EN5
if en_run EN5; then
_flow_test_begin "a pending change survives a move and applies in the new state (EN5, R16)"
fe_new en5-pending-across-move
# Source: T:conventions.event_order (a change seen in the same pass as a move
# is applied in a later pass, in the job's new state); e2e_tests L30; the
# table's expectation cancel_signal_cancels.
e2e_describe "needs_spec_approval with a pending person_approve_spec and pending_changes [cancel_signal]; a world where a maintainer removed the queue label after the vouch, so cancel_signal is true (plan B14 step 0: from the issue reads, not the seam); two passes"
en_gen rows
EN_W=$(grep '^{' "$E2E_ROOT/witness-rows.out" | jq -c 'select(.event == "person_approve_spec" and .expect.stay != true)' | head -n 1)
EN_TO=$(jq -r .expect.to <<<"$EN_W")
en_scenario_start
en_seed "$(jq -c '.seed.job.pending_changes = ["cancel_signal"] | .seed.job.vouch_at = "2026-11-16T00:00:00Z"
  | .seed.world = {"cancel": true, "untrusted_edit": false, "trusted_reply": false, "untrusted_reply": false,
                   "untrusted_close": false, "blocker_open": false, "observed": false}' <<<"$EN_W")"
e2e_user_settings "$(jq -c '.flow.factory.syncIntervalSeconds = 0' "$E2E_HOME/.claude/settings.flow.json")"
jq -c '.default_unbuilt = false' "$E2E_DIR/fixture.json" > "$E2E_DIR/fixture.t" \
  && mv "$E2E_DIR/fixture.t" "$E2E_DIR/fixture.json"
fe_e "$E2E_DIR/fixture.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
EN_P1=$(en_pass)
e2e_expect_equal "$(jq -r .expect.row <<<"$EN_W") $EN_TO" "$(jq -r '"\(.row) \(.to)"' <<<"$(en_line 7 "$EN_P1" person_approve_spec)")" "pass 1: the approval's row and target"
e2e_expect_equal '["cancel_signal"]' "$(en_job 7 '.pending_changes | tostring')" "pass 1: cancel_signal still pending"
e2e_expect_equal "" "$(en_line 7 "$EN_P1" github_change)" "pass 1: no github_change line"
fe_e "$E2E_DIR/fixture.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
e2e_expect_equal "$EN_TO cancelled" "$(jq -r '"\(.from) \(.to)"' <<<"$(en_line 7 "$(en_pass)" github_change)")" "pass 2: the change applies from the new state"
e2e_expect_equal cancelled "$(en_job 7 .state)" "job.json state"
fe_art_state 7
fi

# ---------------------------------------------------------------- EN6
if en_run EN6; then
_flow_test_begin "a person's cancel and a merge in the same pass: the merge wins (EN6, pass_first)"
fe_new en6-pass-first
# Source: T:pass_first (github_change with pr_merged_by_person true applies
# row 54 before every event of event_order); e2e_tests L21.
e2e_describe "build with PR 12; a pending person_cancel; the sync shows the PR merged"
en_gen row 54 build
EN_W=$(cat "$E2E_ROOT/witness-row.out")
en_scenario_start
en_seed "$EN_W"
mkdir -p "$EN_F/jobs/issue-7/pending"
jq -n '{event: "person_cancel", args: {}, channel: "terminal", caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
  facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' > "$EN_F/jobs/issue-7/pending/00000000000000000001-person_cancel.json"
jq -c '.default_unbuilt = false' "$E2E_DIR/fixture.json" > "$E2E_DIR/fixture.t" && mv "$E2E_DIR/fixture.t" "$E2E_DIR/fixture.json"
fe_e "$E2E_DIR/fixture.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "54 merged" "$(jq -r 'select(.type == "transition") | "\(.row) \(.to)"' "$EN_F/jobs/issue-7/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" "every transition of the pass"
e2e_expect_equal merged "$(en_job 7 .state)" "job.json state"
fe_art_state 7
fi

# ---------------------------------------------------------------- EN7
if en_run EN7; then
_flow_test_begin "an off-table move is refused with exit 3 and changes nothing (EN7)"
fe_new en7-off-table
# Source: plan 3.7(2) and 2.6 (TRANSITION_REFUSED=<from>-><to>: resume_state
# not recorded by a parking row, exit 3); T:41b's resume list has no ready.
e2e_describe "waiting_operator with reason tier_confirm and resume_state ready, and the seeds of row 41b's witness"
en_gen row 41b waiting_operator
EN_W=$(cat "$E2E_ROOT/witness-row.out")
e2e_expect_equal no "$(jq -r '.rows[] | select(.id == "41b") | .resume | index("ready") | if . == null then "no" else "yes" end' "$EN_TABLE")" "ready is in row 41b's resume list"
en_scenario_start
en_seed "$(jq -c '.seed.job.reason = "tier_confirm" | .seed.job.resume_state = "ready"' <<<"$EN_W")"
EN_E=$(jq -r .event <<<"$EN_W")
EN_SHA=$(_e2e_sha256 "$EN_F/jobs/issue-7/job.json")
fe_e "$E2E_DIR/fixture.json" next --executor headless
e2e_expect_equal 3 "$E2E_RC" "next exit status"
e2e_expect_line '{"status":"TRANSITION_REFUSED=waiting_operator->ready: resume_state not recorded by a parking row"}'
e2e_expect_equal "TRANSITION_REFUSED=waiting_operator->ready: resume_state not recorded by a parking row" \
  "$(jq -r 'select(.type == "refused") | .line' "$EN_F/jobs/issue-7/events.jsonl" 2>/dev/null)" "the refused event's line"
e2e_expect_equal "" "$(en_line 7 "$(en_pass)" "$EN_E")" "no transition line"
fe_mask_text "$EN_SHA" '<job.json sha256>'
e2e_expect_equal "$EN_SHA" "$(_e2e_sha256 "$EN_F/jobs/issue-7/job.json")" "job.json sha256"
fe_art_state 7
fi

# ---------------------------------------------------------------- ENC
if en_run ENC; then
_flow_test_begin "a fact assignment the dependencies forbid, with no winning row, is refused (ENC, plan 3.7(3))"
en_gen contradictions
EN_C_RC=$?
EN_C_OUT="$E2E_ROOT/witness-contradictions.out"
e2e_new enc-search
e2e_describe "witness.py contradictions: per (state, event) pair, an assignment the dependencies forbid with no top row and no agreeing no_move_ok"
printf 'generator exit status: %s\n%s\n' "$EN_C_RC" "$(cat "$EN_C_OUT")" | _e2e_art
e2e_expect_equal 0 "$EN_C_RC" "witness.py contradictions exit status"
if [ "$(tail -n 1 "$EN_C_OUT")" = "contradictions 0" ]; then
  printf 'no reachable contradiction in this table\n' | _e2e_art
fi
while IFS= read -r EN_W; do
  case "$EN_W" in '{'*) ;; *) continue ;; esac
  EN_N=$(jq -r .issue <<<"$EN_W")
  fe_new "enc-$(jq -r '"\(.state)-\(.event)"' <<<"$EN_W")"
  # Source: plan 2.6 and 3.7(3) (TRANSITION_REFUSED=<state>->?: no row wins
  # for event <event>, exit 3, nothing moves); the checker's rows and
  # no_move_ok entries for the pair.
  e2e_describe "$(jq -r '"\(.state) \(.event) under \(.assignment | tostring)"' <<<"$EN_W")"
  en_scenario_start
  en_seed "$EN_W"
  EN_S=$(jq -r .state <<<"$EN_W"); EN_E=$(jq -r .event <<<"$EN_W")
  fe_e "$E2E_DIR/fixture.json" next --executor headless
  e2e_expect_equal 3 "$E2E_RC" "next exit status ($(printf '%s' "$E2E_ERR" | tr '\n' ' ' | cut -c1-200))"
  e2e_expect_line "{\"status\":\"$(jq -r .expect.refused <<<"$EN_W")\"}"
  e2e_expect_equal "" "$(en_line "$EN_N" "$(en_pass)" "$EN_E")" "no $EN_E transition line"
  e2e_expect_equal "$EN_S" "$(en_job "$EN_N" .state)" "job.json state"
  e2e_expect_equal 0 "$(en_launches)" "claude launches"
  fe_art_state "$EN_N"
done < "$EN_C_OUT"
fi

# ---------------------------------------------------------------- EN8
if en_run EN8; then
_flow_test_begin "the fence: the shipped next evaluates no unbuilt fact, with a seam planted (EN8, R22)"
fe_new en8-fence
# Source: plan 2.11 (fence; Blocked on the first unbuilt fact in sorted order
# of facts_read; the provider list) and plan 3.3; the fact and its phase are
# computed by witness.py from the table and the plan's 1a provider list.
e2e_describe "shipped flow-factory.sh next, enabled; F/seam.json holds a fixture and FLOW_FACTORY_SEAM names it; job 7 due in build"
en_gen fence build launch_due
EN_FENCE=$(cat "$E2E_ROOT/witness-fence.out")
e2e_expect_equal "cost_cap_reached 1g" "$EN_FENCE" "the first unbuilt fact of (build, launch_due) and its phase, from the table"
en_scenario_start
fe_job 7 build "d['build_started'] = True"
fe_job_clone 7
printf '%s\n' '{"default_unbuilt": false, "bodies": {"worker:build": "succeeded"}}' > "$EN_F/seam.json"
e2e_run_bin "FLOW_FACTORY_SEAM=$EN_F/seam.json" "FLOW_FACTORY_FIXTURES=$EN_F/seam.json" bin/flow-factory.sh next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
EN_LINE="BLOCKED_UNBUILT job=issue-7-j1 state=build event=launch_due fact=${EN_FENCE% *} phase=${EN_FENCE#* }"
e2e_expect_line "{\"status\":\"$EN_LINE\"}"
e2e_expect_equal build "$(en_job 7 .state)" "job.json state"
e2e_expect_equal "null" "$(en_job 7 .directive)" "job.json directive"
e2e_expect_equal 0 "$(find "$EN_F/jobs/issue-7/directives" -name '*.json' 2>/dev/null | wc -l | tr -d ' ')" "directive files"
e2e_expect_equal 0 "$(jq -c 'select(.type == "transition")' "$EN_F/jobs/issue-7/events.jsonl" 2>/dev/null | wc -l | tr -d ' ')" "transition lines"
e2e_expect_equal "build launch_due ${EN_FENCE% *} ${EN_FENCE#* }" \
  "$(jq -r 'select(.type == "blocked_unbuilt") | "\(.state) \(.event) \(.fact) \(.phase)"' "$EN_F/jobs/issue-7/events.jsonl" 2>/dev/null)" "the blocked_unbuilt event"
e2e_expect_equal 0 "$(en_launches)" "claude launches"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status exit status ($E2E_ERR)"
e2e_expect_line "$EN_LINE"
fe_art_state 7
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_en_unknown=""
for _en_id in ${EN_ONLY:-}; do
  case "$_en_ran" in *" $_en_id "*) ;; *) _en_unknown="$_en_unknown $_en_id" ;; esac
done
if [ -n "$_en_unknown" ]; then
  _flow_test_begin "EN_ONLY names only scenarios of this file"
  e2e_new en-only-unknown-id
  e2e_describe "EN_ONLY='${EN_ONLY}' names ids that are not scenarios of this file:$_en_unknown"
  for _en_id in $_en_unknown; do
    _e2e_result fail "EN_ONLY names $_en_id, which is not a scenario of this file"
  done
fi

printf 'e2e-factory-engine: %s s\n' "$((SECONDS - EN_T0))"
