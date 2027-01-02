# shellcheck shell=bash
# The person subcommands, rebuild, status and context --mode
# (bin/_flow_factory_person.py, plan 1a T12). Every scenario runs the shipped
# wrapper; the `next` passes that apply a stored person event, or that build
# the live job PS13 compares with its rebuild, run through the test entry
# point (E, fe_e) with the ordinary seam fixture.
#
# Terminal and session rule: a person subcommand whose result depends on the
# confirmation runs under fe_person_terminal (a terminal, no `claude`
# ancestor) or fe_detached (no terminal, no `claude` ancestor), never straight
# from the test, which may itself have a terminal and a `claude` ancestor when
# the suite runs from Claude Code. PS7(a), (b) and (d) set CLAUDECODE=1, so
# they are inside a session wherever they run; PS7(e) runs under a terminal
# below a process named claude. Scenarios that stop before the confirmation
# (exit 2, 3, 5 or the disabled line) may run from the test.
#
# Ways it can be wrong, written down before the checks:
#   PS1  rebuild does not restore the state, or the cost, from the log (AC10)
#   PS2  rebuild acts without a confirmation (row 69h)
#   PS3  rebuild accepts an illegal recorded move (AC3), or changes job.json
#        when it refuses
#   PS4  a person event in a state where it does not occur is accepted
#   PS5  the checks run in the wrong order: the confirmation before occurs_in,
#        the job lookup before the argument parsing; an unknown or unreadable
#        job is not refused
#   PS6  a person subcommand moves the job itself instead of storing its
#        event, or stores it without its channel and facts (coverage 2)
#   PS7  answer --text from a session acts; answer --choice from a session is
#        refused; an always-ask subcommand from a session acts; a process with
#        no terminal confirms; a `claude` ancestor is not seen (conflicts 2)
#   PS8  a waiting tty prompt holds a lock, so next waits on it (A+7)
#   PS9  status misses a job or a status line (AC10, C.5), prints a dead
#        orphan group, or --json and --brief disagree with the text form; or
#        takes a directive reached through a J/directives that is a symbolic
#        link as running, and so hides a spent budget
#   PS10 context --mode gives on with a failed check of design-step D-03, or
#        invalid with every check holding; or reads the lease through a
#        J/directives that is a symbolic link; or still needs the lease's
#        claude as an ancestor (D-03 keeps no ancestor check)
#   PS11 the enabled gate covers the wrong subcommands (A.3)
#   PS12 status from a worker's clone reads the clone's own factory folder
#   PS13 a rebuilt job differs from the live one it replaces: a field a
#        row's effect wrote (reason), the slot, the directive, the relaunch,
#        the sessions or the charges; or a rebuild between a result and the
#        next pass loses the result; or a rebuild loses orphan_groups,
#        snapshots or pending_changes, so a job held by a live orphan group
#        (row 43g) is launched again, or keeps the first of several logged
#        values instead of the last
#   PS14 a wrong word typed at the prompt confirms
#   PS15 status --intent shows another literal or body than the one recorded:
#        the hash covers the argv only (R30), or is compared with the outbox
#        file's own sha256 field (R31), or an item copied under another id
#        passes; an unknown id, or a probe id looked up outside the P9 probe
#        folder the interactive state names, is found; a body line forges the
#        closing fence or hides text with a control character, a bidi
#        control, a zero-width character or U+2028/U+2029; an item reached
#        through a J/outbox that is a symbolic link is shown, listed or
#        confirmed
#   PS16 status counts sent writes as pending, misses a pending_confirm notice
#        or a parked pending intent (R81)
#   PS17 confirm releases a park with another item of the job (R68); a notice
#        confirm goes through the table, so it is refused outside
#        waiting_operator, or saves the item confirmed before its
#        intent_confirmed line (R69, Q16); a changed item is asked about; a
#        probe intent is confirmed, or is refused for the session first; a
#        J/outbox linked while the prompt waits is written through
#   PS-Q1 answer <q- id> stored for a job not waiting for it (another job's,
#        a stale blocked list, an empty one), or refused for a
#        worker stage's own held question (decisions Q1, plan 1c B14)
#   PS18 answer NI-<k> needs --choice, resolves to one of two jobs that share
#        the id, or is taken outside needs_info and needs_human (R11), or
#        is read through a J/questions that is a symbolic link
#   PS17n a session's confirm through a name pattern (bin/flow-fac*.sh), which
#        flow's hook does not read outside a factory, releases the park:
#        from a repository with no factory, or after cd <factory checkout>
#   PS19 rebuild loses the 1b fields a transition or replayed line carries,
#        the logged commands_seen and labels_set lists, or write_seq; takes
#        head_sha from the clone (R52, carry item 1); or applies a field a
#        line carries that no 1b handler writes (state); or counts the items
#        or directives of a J/outbox or J/directives that is a symbolic link;
#        or reads the log of a job folder that is a symbolic link, or is
#        reached through one, and asks the person before refusing it
#   PS-GW status's gate_commands_missing warning (design-step E-04): printed
#        in --brief or --jobs-only; missing from the default output or from
#        --json's status_lines; printed once per job instead of once per
#        distinct base; reads the gate commands through the main checkout's
#        local settings file (which lists a command B does not); fetches
#        origin before reading, so a list origin gained since the last fetch
#        hides the warning; prints nothing for a base whose ref is absent
#        (it must print ref=none); does not read refs/remotes/origin/HEAD,
#        so with no job the default branch is never checked; or prints a
#        line for the default branch when that ref is absent, or for a base
#        whose list is not empty
#   PS-NUTF status prints no line for a job parked by a committed name that
#        is not valid UTF-8, or prints the name from the event raw (a control
#        character in the line, here or in --json's status_lines); or
#        cleans the CHECKOUT_UNWRITABLE line only, leaving the other clone
#        lines raw in --json's status_lines (PS-NUTF2)
#   PS-MT status's marker trust lines and marker read state (#359 plan W5-2,
#        design-step F-15, F-16): status makes a network call; prints only
#        its own lookup as if it were the engine's, or reads the engine's
#        record from runner.log text instead of F/trust-resolved.json;
#        resolves the list in the job clone instead of the main checkout;
#        prints the trust lines in --brief or --jobs-only (PS9, PS11 and
#        PS12 pin those); crashes, or prints nothing, when the trust block
#        cannot run, instead of a warning; prints merge's default case (no
#        install, no source) as a failure, or a missing value as an empty
#        one; prints the high-risk warning in only one of the default and
#        --json outputs; misses the engine marker's association or its
#        off-the-list warning; prints MARKER_READ_FAILED for a job not in
#        ready, after a marker_read_ok line, or from a read line older than
#        the job's last move into ready, or takes since from the newest
#        failure or the time status runs; misses a foreign marker's id,
#        login, association, reason or the two exits, or prints a line for
#        a kind that agrees
#   PS-MT7 rebuild's ledger files (#359 plan W6-2, design-step F-13): a
#        missing J/round-<k>/ledger.json is not rewritten, or differs from
#        the file the engine wrote by a byte (key order, indent, the final
#        newline); the entries of two rounds go into one file; a ledger file
#        that is there is written again (its bytes or its modification time
#        change); the marker_posted line's author_association (or its
#        envelope keys) copied into the ledger; a marker released from a
#        hold (row 41) leaves no marker_posted line, so its entry is lost
#   PS-MT12 rebuild's ledger files written one entry at a time: a rebuild
#        stopped after its first write leaves a round file with only some
#        of its entries, which a later rebuild skips because it is there, so
#        the rest are lost for good (review finding MK-R1-2)
#   PS-MT8 status's engine association read from a line a scenario seeded
#        rather than the marker_posted line the engine wrote from GitHub's
#        answer, or the engine writing that line without author_association
#   PS-MT11 status's FOREIGN_MARKER line read from a seeded foreign_markers
#        line only: the engine's own line, written when it parks a ready job
#        over a trusted marker it did not post, names another kind, id,
#        login, association or reason than the world holds
#
# PS_ONLY=<id> or "<id> <id> ..." (PS1 ... PS19, PS-GW1 ... PS-GW5, PS-NUTF1,
# PS-NUTF2, PS-MT1 ... PS-MT12)
# runs only those scenarios.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

_ps_ran=" "
ps_run() {
  [ -z "${PS_ONLY:-}" ] || case " $PS_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _ps_ran="$_ps_ran$1 "
}

PS_T0="2026-11-16T00:00:00Z"
PS_CALLER='{"pid":4242,"start":"Mon Nov 16 00:00:00 2026","ancestry":[4242,1]}'
PS_DISABLED="FACTORY_REFUSED=disabled next: set flow.factory.enabled"
PS_FAIL_RESULT='{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":1,"total_cost_usd":0.05}'
PS_OK_RESULT='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
D1=issue-7-j1-build-1
D2=issue-7-j1-build-2
D3=issue-7-j1-build-3

# ps_seed — the main checkout, a probe record, F, J of issue 7 and the wrapper.
ps_seed() {
  e2e_repo main
  fe_record "${PS_RECORD_EDITS:-}"
  PS_F=$(fe_factory_dir)
  PS_J="$PS_F/jobs/issue-7"
  ps_w
}
# ps_w — the wrapper of the active plugin (again after e2e_plugin_copy).
ps_w() { PS_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"; }
ps_jq() { jq -r "$2" "$1" 2>/dev/null; }
ps_cents() { jq -r "($2) * 100 | round" "$1" 2>/dev/null; }
# ps_ev <json line> [n] — append a line to job issue-<n>'s events.jsonl.
ps_ev() {
  mkdir -p "$PS_F/jobs/issue-${2:-7}"
  printf '%s\n' "$1" >> "$PS_F/jobs/issue-${2:-7}/events.jsonl"
}
# ps_record <n> <state> — a new job's job.json as next writes it at creation.
ps_record() {
  jq -nc --argjson n "$1" --arg s "$2" --arg t "$PS_T0" '{apiVersion: "flow.synapti.ai/v1", kind: "FlowFactoryJob",
    key: "issue-\($n)-j1", issue: $n, state: $s, attempt: 0, stage_launches: {}, sessions: {}, holds_slot: false,
    directive: null, cost: {usd_total: 0, runs: [], stage_usd: {}, dearest_turn_usd: 0}, created_at: $t,
    updated_at: $t, vouch_at: null}'
}
# ps_created <record json> [to] — the created line (plan 2.5) of row 1.
ps_created() {
  jq -nc --argjson r "$1" --arg to "${2:-queued}" --arg t "$PS_T0" --argjson c "$PS_CALLER" '{type: "created",
    job: $r.key, time: $t, pass: "p1", row: "1", event: "issue_labelled", from: null, to: $to, stay: false,
    effects_applied: ["set vouch_at = the label event time", "write job.json", "no baseline_digest yet"],
    effects_deferred: [], attempt: 0, channel: "engine", caller: $c, record: $r}'
}
# ps_trans <pass> <event> <from> <row> <to, or - for a stay> [effects_applied] [effects_deferred] [n]
ps_trans() {
  jq -nc --arg p "$1" --arg e "$2" --arg f "$3" --arg r "$4" --arg to "$5" --argjson ea "${6:-[]}" \
    --argjson ed "${7:-[]}" --arg job "issue-${8:-7}-j1" '{type: "transition", job: $job,
    time: "2026-11-16T00:10:00Z", pass: $p, event: $e, from: $f, row: $r, to: (if $to == "-" then null else $to end),
    stay: ($to == "-"), effects_applied: $ea, effects_deferred: $ed, attempt: 0, channel: "engine", caller: null,
    records: {}}'
}
# ps_log_prepare — PS1's hand-written log: created -> queued (row 1), queued ->
# intake (row 2, sync_tick), intake -> prepare (row 6, judge_accept).
ps_log_prepare() {
  ps_ev "$(ps_created "$(ps_record 7 queued)")"
  ps_ev "$(ps_trans p2 sync_tick queued 2 intake '[]' '[{"effect":"set baseline_pending","phase":"1b"}]')"
  ps_ev "$(ps_trans p3 judge_accept intake 6 prepare '[]' \
    '[{"effect":"record intake_inputs (its only writer), risk, surfaces and scope","phase":"1b"},{"effect":"post the intake notice","phase":"1b"}]')"
}
# ps_pending_count [n] — pending event files of job issue-<n>.
ps_pending_count() { find "$PS_F/jobs/issue-${1:-7}/pending" -name '*.json' 2>/dev/null | wc -l | tr -d ' '; }
ps_rows() { jq -r 'select(.type == "transition") | .row' "$PS_F/jobs/issue-${1:-7}/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
ps_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}
ps_now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
ps_le() { perl -e 'exit(($ARGV[1] - $ARGV[0] <= $ARGV[2]) ? 0 : 1)' "$1" "$2" "$3" && echo yes || echo "no ($(perl -e 'printf "%.2f", $ARGV[1] - $ARGV[0]' "$1" "$2") s)"; }
ps_wait_result() { fe_wait_for "${2:-45}" "[ -f '$PS_J/results/$1.json' ]"; }
ps_wait_launcher_gone() {
  local lp
  lp=$(jq -r '.launcher_pid // empty' "$PS_J/directives/$1.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
}
ps_finish() { ps_wait_result "$1" && ps_wait_launcher_gone "$1"; }
ps_valid() {
  fe_py "import _flow_factory_jobs as j
p = j.resolve(create=False)
r = j.read_job(p, ${1:-7})
print(type(r).__name__, getattr(r, 'reason', ''))"
  printf '%s' "$E2E_OUT"
}
# ps_mask_sids [n] — mask every session uuid in job issue-<n>'s job.json,
# directives and events as <sid k>, in the order they first appear.
ps_mask_sids() {
  local j="$PS_F/jobs/issue-${1:-7}" u k
  k=$(grep -c '<sid ' "$E2E_DIR/masks" 2>/dev/null) || k=0
  for u in $(cat "$j"/directives/*.json "$j/events.jsonl" "$j/job.json" 2>/dev/null \
      | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | awk '!seen[$0]++'); do
    grep -qF "$u" "$E2E_DIR/masks" 2>/dev/null && continue
    k=$((k + 1))
    fe_mask_text "$u" "<sid $k>"
  done
}
# ps_art_state [n] — job issue-<n>'s job.json, directives and leases, results,
# pending events and events.jsonl in the artifact, with the values that change
# from run to run (times, pids, start times, the host, the head, session ids,
# the pending sequence numbers) written as fixed tokens, so two runs give the
# same artifact. Each comment intent's sha256 is checked and masked first
# (fe_mask_intents).
ps_art_state() {
  local j="$PS_F/jobs/issue-${1:-7}" f
  local walk='walk(if type == "object" then with_entries(if (.key | test("^(time|at|through|vouch_at|raised_at|created_at|updated_at|heartbeat_at|started_at|revoked_at|written_at|recorded_at|launcher_pid|launcher_start|child_pid|child_pgid|child_start|pid|pgid|start|ancestry|head_sha|host)$")) and .value != null and .value != "'"$PS_T0"'" then .value = "<masked>" else . end) else . end)'
  ps_mask_sids "${1:-7}"
  fe_mask_intents "${1:-7}"
  {
    printf -- '--- state of job issue-%s (times, pids, start times, the host and the head masked)\n' "${1:-7}"
    for f in "$j/job.json" "$j"/directives/*.json "$j"/results/*.json; do
      [ -f "$f" ] || continue
      printf '%s:\n%s\n' "${f#"$j"/}" "$(jq -S "$walk" "$f" 2>/dev/null || cat "$f")"
    done
    for f in "$j"/pending/*.json; do
      [ -f "$f" ] || continue
      printf 'pending/<seq>-%s:\n%s\n' "${f##*/[0-9]*-}" "$(jq -S "$walk" "$f" 2>/dev/null)"
    done
    if [ -f "$j/events.jsonl" ]; then
      printf 'events.jsonl:\n%s\n' "$(jq -cS "$walk" "$j/events.jsonl" 2>/dev/null)"
    fi
  } | _e2e_art
}
# ps_sleeper — `sleep 60` in a session of its own, registered for cleanup; prints its pid.
ps_sleeper() {
  local pid
  pid=$(_fe_in_scratch "$(fe_python)" -I -c 'import subprocess; print(subprocess.Popen(["sleep", "60"], start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).pid)')
  _fe_register "$pid"
  printf '%s' "$pid"
}

# The Python PS9b and PS15-PS19 start with: hand-written outbox items, their
# events lines, and the plan 2.2 hash computed here, never by the engine.
read -r -d '' PS_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import hashlib, json, os
import _flow_factory_jobs as jobs
import _flow_factory_github as G
P = jobs.resolve()
REPO = 'flow-e2e/scratch'
T = '2026-11-16T00:00:00Z'
def jd(n):
    return os.path.join(P.fdir, 'jobs', 'issue-%d' % n)
def record(n, row, kind, argv, body, key, blocking, state=None):
    with jobs.job_lock(P, n):
        j = jobs.read_job(P, n)
        i = G.record_job_intent(P, j, row, kind, argv, body, key, blocking, state=state, repo=REPO)
        jobs.write_job(P, j)
    return i
def comment(n, row, text, state=None):
    return record(n, row, 'comment', G.literal_comment(REPO, n), text, ['issueUpdate'], False, state=state)
def item(n, i):
    with open(os.path.join(jd(n), 'outbox', i + '.json'), encoding='utf-8') as f:
        return json.load(f)
def put(n, it, name=None):
    with open(os.path.join(jd(n), 'outbox', (name or it['id']) + '.json'), 'w', encoding='utf-8') as f:
        json.dump(it, f)
def line(n, d):
    with jobs.job_lock(P, n):
        jobs.append_event(P, n, dict(d, job='issue-%d-j1' % n, time=T))
def mark(n, i, status, t):
    # the events line first, then the item's status (plan 5.3 Events lines)
    line(n, {'type': t, 'id': i})
    put(n, dict(item(n, i), status=status))
def sent(n, i, effect):
    line(n, {'type': 'write_recorded', 'id': i, 'effect': effect})
    put(n, dict(item(n, i), status='sent', effect=effect))
def body_of(n, i):
    with open(os.path.join(jd(n), 'outbox', i + '.body.md'), 'rb') as f:
        return f.read()
def want(argv, body):
    # plan 2.2: sha256 over the argv elements joined by NUL, a NUL, then the body bytes.
    return hashlib.sha256(b'\0'.join(a.encode('utf-8') for a in argv) + b'\0' + body).hexdigest()
PY
# ps_py <code> — the code after PS_PRE, under fe_py; then fe_mask_intents for
# each job folder and P9 probe folder (each new comment intent's sha256
# checked against the one computed from its argv and body, and masked), and
# fe_mask_hashes on its output and on the expect* and h-* files the
# scenarios write their hand-computed values to, so the sha256s computed
# here (want) are written as tokens from here on.
ps_py() {
  fe_py "$PS_PRE
$1"
  local rc="$E2E_RC" f
  for f in "${PS_F:-$E2E_DIR/none}"/jobs/issue-* "$E2E_DIR"/state/flow-factory/probe/P9-*; do
    [ -d "$f/outbox" ] && fe_mask_intents "$f"
  done
  fe_mask_hashes
  for f in "$E2E_DIR"/expect* "$E2E_DIR"/h-*; do
    [ -f "$f" ] && fe_mask_hashes "$(cat "$f")"
  done
  E2E_RC="$rc"
}
# ps_heartbeat <session> — the session stub's default-mode record and the
# heartbeat the engine's writer makes from it below the stub.
ps_heartbeat() {
  fe_session_stub "$1" default "$(fe_python)" -E -c "import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import _flow_factory_jobs as jobs
import _flow_factory_executor as fexec
print('heartbeat', fexec.write_heartbeat(jobs.resolve(create=False)) is not None)" "$E2E_ACTIVE_PLUGIN/bin"
  e2e_expect_line "heartbeat True"
}

# ---------------------------------------------------------------- PS1
if ps_run PS1; then
_flow_test_begin "person: rebuild restores the state and the cost from events.jsonl (PS1, AC10, T:68)"
fe_new ps1a-rebuild-state
# Source: the hand-written log (rows 1, 2, 6: the last move is intake -> prepare);
# T:68; T12 rebuild table (no charge line and no directive: cost 0, directive null,
# holds_slot false); plan 2.6 UNREADABLE line.
e2e_describe "job.json is '{'; events.jsonl: created -> queued, queued -> intake (row 2), intake -> prepare (row 6); status, then rebuild 7 in a terminal"
ps_seed
mkdir -p "$PS_J"
printf '{' > "$PS_J/job.json"
ps_log_prepare
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status exit status ($E2E_ERR)"
e2e_expect_line "UNREADABLE job=issue-7 next: flow-factory.sh rebuild 7"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=prepare"
e2e_expect_equal "dict " "$(ps_valid 7)" "job.json reads back as a valid job"
e2e_expect_equal "issue-7-j1 prepare 0 false null 0 0" "$(ps_jq "$PS_J/job.json" '"\(.key) \(.state) \(.attempt) \(.holds_slot) \(.directive) \(.cost.usd_total) \(.cost.runs | length)"')" "key, state, attempt, holds_slot, directive, usd_total, runs"
e2e_expect_equal "$PS_T0" "$(ps_jq "$PS_J/job.json" .created_at)" "created_at"
e2e_expect_equal "{" "$(cat "$PS_J/job.json.bak" 2>/dev/null)" "job.json.bak"
e2e_expect_equal "68 person_rebuild prepare true terminal" "$(jq -r 'select(.type == "rebuilt") | "\(.row) \(.event) \(.from) \(.stay) \(.channel)"' "$PS_J/events.jsonl" 2>/dev/null)" "the rebuilt event"
ps_art_state 7

fe_new ps1b-rebuild-cost
# Source: T12 rebuild table (cost.runs, usd_total, stage_usd from the charge
# lines; dearest_turn_usd from the last one); the hand-written charge line.
e2e_describe "as ps1a plus one charge line (intake, 0.30, dearest 0.12); rebuild 7 in a terminal"
ps_seed
mkdir -p "$PS_J"
printf '{' > "$PS_J/job.json"
ps_log_prepare
ps_ev '{"type":"charge","job":"issue-7-j1","time":"2026-11-16T00:05:00Z","pass":"p2","directive":"issue-7-j1-intake-1","stage":"intake","session_id":null,"charged_usd":0.30,"basis":"first_total","total_cost_usd":0.30,"since_last_usd":null,"dearest_turn_usd":0.12}'
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=prepare"
e2e_expect_equal 30 "$(ps_cents "$PS_J/job.json" .cost.usd_total)" "cost.usd_total in cents"
e2e_expect_equal 30 "$(ps_cents "$PS_J/job.json" .cost.stage_usd.intake)" "cost.stage_usd.intake in cents"
e2e_expect_equal 12 "$(ps_cents "$PS_J/job.json" .cost.dearest_turn_usd)" "cost.dearest_turn_usd in cents"
e2e_expect_equal "1 30 first_total issue-7-j1-intake-1" "$(ps_jq "$PS_J/job.json" '"\(.cost.runs | length) \(.cost.runs[0].charged_usd * 100 | round) \(.cost.runs[0].basis) \(.cost.runs[0].directive)"')" "cost.runs"
e2e_expect_equal "{}" "$(ps_jq "$PS_J/job.json" '.sessions | tojson')" "sessions (the charge has no session)"
ps_art_state 7
fi

# ---------------------------------------------------------------- PS2
if ps_run PS2; then
_flow_test_begin "person: rebuild with no terminal and no claude ancestor needs a confirmation (PS2, T:69h, R23)"
fe_new ps2-rebuild-detached
# Source: T:69h; person_channels L42 (no controlling terminal: PERSON_CONFIRM_REQUIRED).
e2e_describe "PS1's log and job.json '{'; rebuild 7 run detached (setsid, parent pid 1)"
ps_seed
mkdir -p "$PS_J"
printf '{' > "$PS_J/job.json"
ps_log_prepare
cp "$PS_J/events.jsonl" "$E2E_DIR/events.before"
fe_detached "$PS_W" rebuild 7
e2e_expect_equal 4 "$E2E_RC" "exit status"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh rebuild 7 in a terminal" "$E2E_OUT" "stdout"
e2e_expect_equal "{" "$(cat "$PS_J/job.json")" "job.json"
e2e_expect_equal absent "$([ -e "$PS_J/job.json.bak" ] && echo present || echo absent)" "job.json.bak"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/events.before" "$PS_J/events.jsonl" && echo same || echo changed)" "events.jsonl"
fi

# ---------------------------------------------------------------- PS3
if ps_run PS3; then
_flow_test_begin "person: rebuild refuses a recorded move the table has no row for (PS3, AC3)"
fe_new ps3-rebuild-off-table
# Source: plan 3.7(1); plan 2.6 (exit 3, TRANSITION_REFUSED=<from>-><to>: no row moves <from> to <to>).
e2e_describe "a valid job.json in queued; events: created -> queued, then a transition queued -> ready; rebuild 7 in a terminal"
ps_seed
fe_job 7 queued
ps_ev "$(ps_created "$(ps_record 7 queued)")"
ps_ev "$(ps_trans p2 sync_tick queued 2 ready)"
cp "$PS_J/job.json" "$E2E_DIR/job.before"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 3 "$E2E_RC" "exit status"
e2e_expect_line "TRANSITION_REFUSED=queued->ready: no row moves queued to ready"
e2e_expect_no_line "REBUILT job=issue-7-j1 state=ready"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/job.before" "$PS_J/job.json" && echo same || echo changed)" "job.json bytes"
e2e_expect_equal absent "$([ -e "$PS_J/job.json.bak" ] && echo present || echo absent)" "job.json.bak"
e2e_expect_equal 0 "$(jq -c 'select(.type == "rebuilt")' "$PS_J/events.jsonl" | wc -l | tr -d ' ')" "rebuilt events"
fi

# ---------------------------------------------------------------- PS4
if ps_run PS4; then
_flow_test_begin "person: a person event in a state where it does not occur exits 3 (PS4)"
fe_new ps4-event-refused
# Source: person_channels L15; transitions.json occurs_in (person_reject:
# needs_spec_approval, waiting_operator, needs_human; person_retry: needs_info,
# needs_human; neither holds ready).
e2e_describe "job 7 in ready; reject 7 and retry 7 in a terminal"
ps_seed
fe_enable
fe_job 7 ready
fe_person_terminal issue-7-j1 "$PS_W" reject 7
e2e_expect_equal 3 "$E2E_RC" "reject exit status"
e2e_expect_line "EVENT_REFUSED=person_reject state=ready"
e2e_expect_no_out "type the job key"
fe_person_terminal issue-7-j1 "$PS_W" retry 7
e2e_expect_equal 3 "$E2E_RC" "retry exit status"
e2e_expect_line "EVENT_REFUSED=person_retry state=ready"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files"
e2e_expect_equal ready "$(ps_jq "$PS_J/job.json" .state)" "state"
fi

# ---------------------------------------------------------------- PS5
if ps_run PS5; then
_flow_test_begin "person: usage, the job lookup and occurs_in come before the confirmation (PS5, R1)"
fe_new ps5-order
# Source: plan 2.7 order of checks (argument parsing exit 2, job lookup exit 5,
# occurs_in exit 3, then the confirmation exit 4); plan 2.6 lines.
e2e_describe "job 7 in ready, job 8's job.json is '{'; from the test shell: reject 7, reject (no job), reject 9, cancel 8, cancel 7 --x"
ps_seed
fe_enable
fe_job 7 ready
mkdir -p "$PS_F/jobs/issue-8"
printf '{' > "$PS_F/jobs/issue-8/job.json"
e2e_run_bin bin/flow-factory.sh reject 7
e2e_expect_equal 3 "$E2E_RC" "reject 7 exit status"
e2e_expect_equal "EVENT_REFUSED=person_reject state=ready" "$E2E_OUT" "reject 7 stdout"
e2e_run_bin bin/flow-factory.sh reject
e2e_expect_equal 2 "$E2E_RC" "reject with no job: exit status"
e2e_expect_equal "" "$E2E_OUT" "reject with no job: stdout"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_ERR" | grep -c '^flow-factory.sh reject: ')" "reject with no job: usage lines on stderr"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_ERR" | grep -c .)" "reject with no job: stderr lines"
e2e_run_bin bin/flow-factory.sh cancel 7 --x
e2e_expect_equal 2 "$E2E_RC" "cancel 7 --x: exit status"
e2e_expect_equal "" "$E2E_OUT" "cancel 7 --x: stdout"
e2e_run_bin bin/flow-factory.sh reject 9
e2e_expect_equal 5 "$E2E_RC" "reject 9 exit status"
e2e_expect_equal "FACTORY_REFUSED=job_unknown job=9" "$E2E_OUT" "reject 9 stdout"
e2e_run_bin bin/flow-factory.sh cancel 8
e2e_expect_equal 5 "$E2E_RC" "cancel 8 exit status"
e2e_expect_equal "FACTORY_REFUSED=job_unreadable job=issue-8" "$E2E_OUT" "cancel 8 stdout"
e2e_run_bin bin/flow-factory.sh cancel issue-7-j2
e2e_expect_equal 5 "$E2E_RC" "cancel issue-7-j2 exit status"
e2e_expect_equal "FACTORY_REFUSED=job_unknown job=issue-7-j2" "$E2E_OUT" "cancel issue-7-j2 stdout (key of another job of the issue)"
e2e_run_bin bin/flow-factory.sh confirm i1
e2e_expect_equal 5 "$E2E_RC" "confirm i1 exit status"
e2e_expect_equal "FACTORY_REFUSED=intent_unknown intent=i1" "$E2E_OUT" "confirm i1 stdout"
e2e_run_bin bin/flow-factory.sh answer q9 --choice 1
e2e_expect_equal 5 "$E2E_RC" "answer q9 exit status"
e2e_expect_equal "FACTORY_REFUSED=question_unknown qid=q9" "$E2E_OUT" "answer q9 stdout"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files"
fi

# ---------------------------------------------------------------- PS6
if ps_run PS6; then
_flow_test_begin "person: cancel stores its event and next applies it (PS6, coverage 2, T:53)"
fe_new ps6-cancel-stored
# Source: states_and_transitions L18; amendment C coverage 2; plan 2.4 pending
# event (channel terminal, facts unvouched_session_action false); T:53.
e2e_describe "job 7 in build; cancel 7 in a terminal; then next through E"
ps_seed
fe_enable
fe_job 7 build
fe_person_terminal issue-7-j1 "$PS_W" cancel 7
e2e_expect_equal 0 "$E2E_RC" "cancel exit status"
e2e_expect_line "RAISED person_cancel job=issue-7-j1"
e2e_expect_out "type the job key to confirm:"
e2e_expect_equal 1 "$(find "$PS_J/pending" -name '*-person_cancel.json' 2>/dev/null | wc -l | tr -d ' ')" "pending person_cancel files"
PS_P=$(find "$PS_J/pending" -name '*-person_cancel.json' 2>/dev/null | head -n 1)
e2e_expect_equal "person_cancel terminal false" "$(ps_jq "$PS_P" '"\(.event) \(.channel) \(.facts.unvouched_session_action)"')" "pending event, channel, fact"
e2e_expect_equal yes "$(ps_jq "$PS_P" '(.caller.pid | type) == "number" and (.caller.ancestry | length) >= 2' | sed 's/true/yes/')" "pending caller has a pid and an ancestry"
e2e_expect_equal build "$(ps_jq "$PS_J/job.json" .state)" "state before next"
e2e_expect_equal "" "$(ps_rows)" "rows before next"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 53 "$(ps_rows)" "rows after next"
e2e_expect_equal cancelled "$(ps_jq "$PS_J/job.json" .state)" "state after next"
e2e_expect_equal terminal "$(jq -r 'select(.type == "transition") | .channel' "$PS_J/events.jsonl")" "the transition's channel"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files after next"
ps_art_state 7
fi

# ---------------------------------------------------------------- PS7
if ps_run PS7; then
_flow_test_begin "person: a session may answer by choice only; no terminal confirms nothing (PS7, conflicts 2)"
fe_new ps7-session-answer
# Source: person_channels L37-L42; amendment C conflicts 2 (answer --text inside
# a session: PERSON_CONFIRM_REQUIRED, outside the table); T:44 (person_answer
# in needs_human).
e2e_describe "job 7 in needs_human; questions/q1.json names it. (a) CLAUDECODE=1 answer q1 --choice 1 --text hi; (b) CLAUDECODE=1 answer q1 --choice 1; (c) answer q1 --choice 1 detached; (d) CLAUDECODE=1 cancel 7; (e) cancel 7 in a terminal below a process named claude"
ps_seed
fe_enable
fe_job 7 needs_human "d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
mkdir -p "$PS_J/questions"
printf '{"job":"issue-7-j1"}\n' > "$PS_J/questions/q1.json"
e2e_run_bin CLAUDECODE=1 bin/flow-factory.sh answer q1 --choice 1 --text hi
e2e_expect_equal 4 "$E2E_RC" "(a) exit status"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh answer q1 --choice 1 --text hi in a terminal" "$E2E_OUT" "(a) stdout"
e2e_expect_equal 0 "$(ps_pending_count)" "(a) pending files"
# (b) runs below a session stub (a claude-named ancestor, CLAUDE_SESSION_ID
# unset): the channel is the session's own mode record's session_id (plan
# 1c B15 step 3), never an environment variable.
fe_session_stub s-ps7 auto env CLAUDE_SESSION_ID=other "$PS_W" answer q1 --choice 1
e2e_expect_equal 0 "$E2E_RC" "(b) exit status ($E2E_ERR)"
e2e_expect_equal "RAISED person_answer job=issue-7-j1" "$E2E_OUT" "(b) stdout"
PS_P=$(find "$PS_J/pending" -name '*-person_answer.json' 2>/dev/null | head -n 1)
e2e_expect_equal "session:s-ps7 q1 1 false" "$(ps_jq "$PS_P" '"\(.channel) \(.args.qid) \(.args.choice) \(.facts.unvouched_session_action)"')" "(b) pending channel, args, fact"
fe_session_stub_end s-ps7
rm -f "$PS_P"
fe_detached "$PS_W" answer q1 --choice 1
e2e_expect_equal 4 "$E2E_RC" "(c) exit status"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh answer q1 --choice 1 in a terminal" "$E2E_OUT" "(c) stdout"
e2e_expect_equal 0 "$(ps_pending_count)" "(c) pending files"
# The detached process's ancestors, as the engine's session test reads them.
fe_detached bash -c 'p=$$; while [ "$p" -gt 1 ]; do /bin/ps -ww -o command= -p "$p"; p=$(/bin/ps -o ppid= -p "$p" | tr -d " "); done'
PS_ANC=$(printf '%s\n' "$E2E_OUT" | awk 'NF { n = split($1, a, "/"); print a[n] }')
printf 'detached ancestry programs: %s\n' "$(printf '%s' "$PS_ANC" | tr '\n' ' ')" | _e2e_art
e2e_expect_equal 0 "$(printf '%s\n' "$PS_ANC" | grep -cx claude)" "(c) ancestors whose program is named claude"
e2e_run_bin CLAUDECODE=1 bin/flow-factory.sh cancel 7
e2e_expect_equal 4 "$E2E_RC" "(d) exit status"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh cancel 7 in a terminal" "$E2E_OUT" "(d) stdout"
mkdir -p "$E2E_DIR/fake-session"
ln -s /bin/bash "$E2E_DIR/fake-session/claude"
# Two commands, so bash does not exec the wrapper in its own place and stays
# its ancestor.
fe_person_terminal issue-7-j1 "$E2E_DIR/fake-session/claude" -c "$(printf '%q cancel 7; exit $?' "$PS_W")"
e2e_expect_equal 4 "$E2E_RC" "(e) exit status"
e2e_expect_line "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh cancel 7 in a terminal"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(ps_pending_count)" "(d), (e) pending files"
fe_new ps7-session-reject
# Source: plan 1c B15 PS7 (CLAUDE_SESSION_ID unset; a default-mode record
# written with --asked for that reject call accepts it on channel
# session:<the record's session_id>; an auto-mode record with --asked, no
# record, and an auto-mode stub whose CLAUDE_SESSION_ID names a default-mode
# session are refused); person_channels L38; decisions O10. The heartbeat is
# the session's own (T:facts.unvouched_session_action: "the session's
# heartbeat record shows permission mode default").
e2e_describe "job 7 in needs_human; s1 writes its default heartbeat; reject 7 from s2 (auto, asked), from s3 (no record), from s4 (auto, asked, CLAUDE_SESSION_ID=s1), then from s1 (default, asked)"
ps_seed
fe_enable
fe_job 7 needs_human "d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
ps_heartbeat s1
PS_REQ="PERSON_CONFIRM_REQUIRED next: run flow-factory.sh reject 7 in a terminal"
fe_session_stub --asked 'reject 7' s2 auto "$PS_W" reject 7
e2e_expect_equal "4 $PS_REQ" "$E2E_RC $E2E_OUT" "an auto-mode record asked for the call"
fe_session_stub --no-mode s3 default "$PS_W" reject 7
e2e_expect_equal "4 $PS_REQ" "$E2E_RC $E2E_OUT" "no record"
fe_session_stub --asked 'reject 7' s4 auto env CLAUDE_SESSION_ID=s1 "$PS_W" reject 7
e2e_expect_equal "4 $PS_REQ" "$E2E_RC $E2E_OUT" "an auto-mode session naming s1 in CLAUDE_SESSION_ID"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files after the refusals"
fe_session_stub --asked 'reject 7' s1 default "$PS_W" reject 7
e2e_expect_equal "0 RAISED person_reject job=issue-7-j1" "$E2E_RC $E2E_OUT" "a default-mode record asked for the call ($E2E_ERR)"
PS_P=$(find "$PS_J/pending" -name '*-person_reject.json' 2>/dev/null | head -n 1)
e2e_expect_equal "session:s1 false" "$(ps_jq "$PS_P" '"\(.channel) \(.facts.unvouched_session_action)"')" "the stored reject"
for s in s1 s2 s3 s4; do fe_session_stub_end "$s"; done
fi

# ---------------------------------------------------------------- PS7s
if ps_run PS7s; then
_flow_test_begin "person: while the interactive group is stale every in-session person action is refused and no question is held (PS7s)"
fe_new ps7s-stale
# Source: plan 1c B15 PS7s; design execution_model L146 and phasing L28
# (stale interactive group: in-session person actions refused with
# PERSON_CONFIRM_REQUIRED; question holding off); T:67b.
PS_QA=q-20261126T100000Z-aaaaaa
e2e_describe "the interactive group keyed to claude 2.1.300; job 7 in needs_human; job 8 in build holding $PS_QA (hand-written hold record) with a stored question_stored; s1's default heartbeat; reject 7 from s1 asked; a headless pass; answer $PS_QA --choice 1 from s1"
PS_RECORD_EDITS="d['groups']['interactive']['keyed_on']['claude_version'] = '2.1.300 (Claude Code)'" ps_seed
fe_enable
fe_job 7 needs_human "d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
fe_job 8 build "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['directive'] = 'issue-8-j1-build-1'"
# The worker that stored the question is still the job's run: its directive
# was made now and has no result and no revoked lease, so it is open and no
# pass relaunches the stage (1a's directive_open, as NX27 seeds it). With
# an old directive and no lease, a pass sees a lost run and, now that 1d
# ships build.prompt.md, launches build-2, and the question belongs to a
# directive that is no longer current.
fe_directive issue-8-j1-build-1 "d['created_at'] = __import__('time').strftime('%Y-%m-%dT%H:%M:%SZ', __import__('time').gmtime())"
mkdir -p "$PS_F/jobs/issue-8/questions" "$PS_F/jobs/issue-8/pending"
jq -n --arg q "$PS_QA" '{job: "issue-8-j1", id: $q, text: "Which port?", stage: "build", directive: "issue-8-j1-build-1",
  hold: null, held_since: null, polls: 0, poll_bytes: 0, answer_event: null}' > "$PS_F/jobs/issue-8/questions/$PS_QA.json"
jq -n --arg q "$PS_QA" '{event: "question_stored", args: {qid: $q}, channel: "launcher",
  caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
  raised_at: "2026-11-16T00:00:00Z"}' > "$PS_F/jobs/issue-8/pending/00000000000000000001-question_stored.json"
ps_heartbeat s1
fe_session_stub --asked 'reject 7' s1 default "$PS_W" reject 7
e2e_expect_equal "4 PERSON_CONFIRM_REQUIRED next: run flow-factory.sh reject 7 in a terminal" "$E2E_RC $E2E_OUT" "reject 7 while stale"
e2e_expect_equal 0 "$(ps_pending_count 7)" "job 7's pending files"
fe_e "$FE_FIXTURES/seam/ordinary.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "the headless pass ($E2E_ERR)"
e2e_expect_equal 67b "$(jq -r 'select(.type == "transition" and .event == "question_stored") | .row' "$PS_F/jobs/issue-8/events.jsonl" | tail -n 1)" "the question_stored row"
e2e_expect_equal 0 "$(ps_pending_count 8)" "job 8's pending files after the pass"
fe_e "$FE_FIXTURES/seam/ordinary.json" next --executor headless
fe_session_stub s1 default "$PS_W" answer "$PS_QA" --choice 1
e2e_expect_equal "4 PERSON_CONFIRM_REQUIRED next: run flow-factory.sh answer $PS_QA --choice 1 in a terminal" "$E2E_RC $E2E_OUT" "answer --choice while stale"
e2e_expect_equal 0 "$(ps_pending_count 8)" "job 8's pending files after the answer"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- PS8
if ps_run PS8; then
_flow_test_begin "person: a waiting tty prompt holds no lock; next launches meanwhile (PS8, A+7)"
# ps8_seed [budget s] — nextBudgetSeconds defaults to 4.
ps8_seed() {
  ps_seed
  fe_enable
  fe_job 7 build
  fe_job_clone 7
  e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
  ps_w
  ps_settings ".flow.factory.nextBudgetSeconds = ${1:-4}"
  fe_worker_says "worker-result=$PS_OK_RESULT"
}
fe_new ps8a-prompt-holds-no-lock
# Source: amendment A+7 (next stays within its budget while a person subcommand
# waits at the tty prompt); plan 2.7 (the confirmation holds no lock); T:66b.
# Plan row PS8(a) names nextBudgetSeconds 4, a return within 5 s and an 8 s
# wait. Here the budget is 12, the bound 13 s and the wait 16 s: next starts
# nothing with under 2 s left, and on a loaded machine the steps before the
# launch took over 3.5 s of a 4 s budget, so next printed idle. The wrong
# version still fails: a cancel holding job 7's lock at the prompt for 16 s
# outlasts next's lock waits (each at most the time left less 1 s), so next
# gives up near 11 s with no directive; a next that waited on the lock without
# a bound would return after 16 s. The wait outlasts the budget, and the check
# below that the prompt is still open when next returns shows the launch
# happened while it waited.
e2e_describe "job 7 in build with its clone; nextBudgetSeconds 12; cancel 7 waits 16 s at the prompt while next runs"
ps8_seed 12
( fe_person_terminal --delay 16 issue-7-j1 "$PS_W" cancel 7 >/dev/null 2>&1 ) &
PS_BG=$!
fe_wait_for 10 "grep -q 'type the job key' '$E2E_DIR/terminal-1.out' 2>/dev/null"
PS_T0N=$(ps_now)
fe_e ordinary.json next --executor headless
PS_T1N=$(ps_now)
e2e_expect_equal no "$([ -f "$E2E_DIR/terminal-1.rc" ] && echo yes || echo no)" "cancel had ended when next returned"
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal yes "$(ps_le "$PS_T0N" "$PS_T1N" 13)" "next returned within 13 s"
e2e_expect_equal 66b "$(ps_rows)" "rows after next"
e2e_expect_equal yes "$([ -f "$PS_J/directives/$D1.json" ] && echo yes || echo no)" "directive 1 exists"
fe_wait_for 10 "[ -s '$E2E_BIN/claude-launches.log' ]"
wait "$PS_BG"
e2e_expect_equal 0 "$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null)" "cancel exit status"
E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
e2e_expect_line "RAISED person_cancel job=issue-7-j1"
e2e_expect_equal 1 "$(find "$PS_J/pending" -name '*-person_cancel.json' 2>/dev/null | wc -l | tr -d ' ')" "pending person_cancel files"

fe_new ps8b-together
# Source: amendment A+7.
e2e_describe "as ps8a; cancel 7 (typed at once) and next started together"
ps8_seed
PS_T0N=$(ps_now)
( fe_person_terminal issue-7-j1 "$PS_W" cancel 7 >/dev/null 2>&1 ) &
PS_BG=$!
fe_bg n1 fe_e ordinary.json next --executor headless
# next prints wait or done, and the status line before it, by which of the
# two takes the job first; either is right here, and nothing below reads
# them, so the artifact names both.
fe_wait_for 12 "[ -f '$E2E_DIR/bg-n1.rc' ]" && perl -pi -e 's/^(wait|done)$/<wait or done>/; s/^\{"status":.*\}$/<a status line, by which of the two took the job first>/' "$E2E_DIR/bg-n1.out"
fe_bg_wait n1 12
wait "$PS_BG"
PS_T1N=$(ps_now)
e2e_expect_equal yes "$(ps_le "$PS_T0N" "$PS_T1N" 10)" "both finished within 10 s"
e2e_expect_equal 0 "$(cat "$E2E_DIR/bg-n1.rc" 2>/dev/null)" "next exit status"
e2e_expect_equal 0 "$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null)" "cancel exit status"
E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
e2e_expect_line "RAISED person_cancel job=issue-7-j1"
fi

# ---------------------------------------------------------------- PS9
if ps_run PS9; then
_flow_test_begin "person: status prints every job and every active status line (PS9, AC10, C.5)"
fe_new ps9a-status-lines
# Source: AC10; plan 2.6 status output and status lines; design phasing L27-L36;
# amendment C.5; T11 orphan_group_alive (a dead pgid prints nothing).
e2e_describe "stale platform (2.1.326 installed against 2.1.325), so the interactive group is stale too; the GitHub-write group recorded gh 1.x; state.json env_failed_check interpreter and paused_until 2099; job 7 in build with a live and a dead orphan group; job 8 unreadable"
PS_RECORD_EDITS="d['groups']['github_write']['keyed_on']['gh_version'] = 'gh version 1.14.0 (2020-01-01)'"
ps_seed
PS_RECORD_EDITS=""
printf '2.1.326 (Claude Code)\n' > "$E2E_BIN/claude-version"
printf '%s\n' '{"apiVersion":"flow.synapti.ai/v1","kind":"FlowFactoryState","last_sync_at":null,"env_recheck_at":null,"env_failed_check":"interpreter","paused_until":"2099-01-01T00:00:00Z","pass_seq":0}' > "$PS_F/state.json"
PS_LIVE=$(ps_sleeper)
PS_LIVE_START=$(_fe_lstart "$PS_LIVE")
fe_mask_text "$PS_LIVE_START" "<start live-group>"
PS_DEAD=$(_fe_in_scratch "$(fe_python)" -I -c 'import subprocess; p = subprocess.Popen(["true"], start_new_session=True); p.wait(); print(p.pid)')
fe_mask_pid "$PS_LIVE" live-group
fe_mask_pid "$PS_DEAD" dead-group
fe_job 7 build "d['orphan_groups'] = [{'pgid': $PS_LIVE, 'start': '$PS_LIVE_START', 'stage': 'build', 'recorded_at': '$PS_T0'}, {'pgid': $PS_DEAD, 'start': 'Mon Nov 16 00:00:00 2026', 'stage': 'build', 'recorded_at': '$PS_T0'}]"
mkdir -p "$PS_F/jobs/issue-8"
printf '{' > "$PS_F/jobs/issue-8/job.json"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "JOB issue-7-j1 state=build attempt=0 reason=- paused_reason=- slot=no"
e2e_expect_line "UNREADABLE job=issue-8 next: flow-factory.sh rebuild 8"
e2e_expect_line "PAUSED probes_stale=platform recorded=2.1.325 (Claude Code) current=2.1.326 (Claude Code) next: flow-factory.sh probe --platform"
e2e_expect_line "DEGRADED probes_stale=interactive next: /flow:factory probe"
e2e_expect_line "PAUSED probes_failed=environment check=interpreter next: flow-factory.sh probe --environment (from a terminal when check=signing)"
e2e_expect_line "REMINDER probes_stale=github_write next: flow-factory.sh probe --github-write --sandbox <owner/repo> (asks for sandbox approval)"
e2e_expect_line "ORPHAN_GROUP job=issue-7-j1 pgid=$PS_LIVE stage=build"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^ORPHAN_GROUP ')" "ORPHAN_GROUP lines"
e2e_expect_line "PAUSED usage_limit until=2099-01-01T00:00:00Z"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^JOB ')" "JOB lines"
PS_TEXT="$E2E_OUT"
e2e_run_bin bin/flow-factory.sh status --brief
e2e_expect_equal 0 "$E2E_RC" "--brief exit status"
e2e_expect_equal "JOB issue-7-j1 state=build attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "--brief stdout"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status"
printf '%s' "$E2E_OUT" > "$E2E_DIR/status.json"
e2e_expect_equal "issue-7-j1 build 0 false" "$(ps_jq "$E2E_DIR/status.json" '.jobs | map("\(.key) \(.state) \(.attempt) \(.slot)") | join(";")')" "--json jobs"
e2e_expect_equal "issue-8 invalid_json" "$(ps_jq "$E2E_DIR/status.json" '.unreadable | map("\(.folder) \(.reason)") | join(";")')" "--json unreadable"
e2e_expect_equal "issue-7-j1 $PS_LIVE build" "$(ps_jq "$E2E_DIR/status.json" '.orphan_groups | map("\(.job) \(.pgid) \(.stage)") | join(";")')" "--json orphan_groups"
e2e_expect_equal "2099-01-01T00:00:00Z" "$(ps_jq "$E2E_DIR/status.json" .paused_until)" "--json paused_until"
PS_TEXT_LINES=$(printf '%s\n' "$PS_TEXT" | grep -v '^JOB ' | LC_ALL=C sort)
PS_JSON_LINES=$(jq -r '.status_lines[]' "$E2E_DIR/status.json" 2>/dev/null | LC_ALL=C sort)
e2e_expect_equal "$PS_TEXT_LINES" "$PS_JSON_LINES" "--json status_lines equal the text form's status lines"

fe_new ps9b-status-engine-lines
# Source: plan 2.6 status lines (BLOCKED_UNBUILT, CLONE_CONFIG_CHANGED, the
# NESTED_REPOSITORY form of T11, OUTBOX_PENDING, PAUSED stage_budget_exhausted);
# T:43x reason protected; T11 worker_precheck (A.10: budget 3.00 with 3.00 spent).
e2e_describe "job 9 in spec blocked at launch_due, with an outbox item; job 12 blocked in intake, then moved to spec (no line); job 10 parked protected after a config change; job 13 parked protected after a nested repository; job 11 in build with its 3.00 budget spent"
ps_seed
ps_settings '.flow.factory.worker.stages.build.maxBudgetUsd = 3'
fe_job 9 spec
ps_ev "$(ps_trans p2 judge_accept intake 6 prepare '[]' '[]' 9)" 9
ps_ev '{"type":"blocked_unbuilt","job":"issue-9-j1","time":"2026-11-16T00:20:00Z","pass":"p4","state":"spec","event":"launch_due","fact":"cost_cap_reached","phase":"1g"}' 9
# Plan 2.3: OUTBOX_PENDING counts items in recorded, pending_confirm or
# confirmed, so the item is a recorded one, written through the B6 recorder.
ps_py "print(comment(9, '4', 'A question.', state='spec'))"
e2e_expect_equal "0 issue-9-j1-4-1" "$E2E_RC $E2E_OUT" "the recorded item's id (plan 2.2: issue-N-j<seq>-<row>-<k>)"
fe_job 12 spec
ps_ev '{"type":"blocked_unbuilt","job":"issue-12-j1","time":"2026-11-16T00:20:00Z","pass":"p4","state":"intake","event":"launch_due","fact":"cost_cap_reached","phase":"1g"}' 12
ps_ev "$(ps_trans p5 judge_accept intake 6 prepare '[]' '[]' 12)" 12
fe_job 10 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-10-j1","time":"2026-11-16T00:20:00Z","pass":"p4","file":"config","key":"core.hookspath"}' 10
ps_ev "$(ps_trans p4 stage_failed build 43x needs_human '[]' '[]' 10)" 10
fe_job 13 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-13-j1","time":"2026-11-16T00:20:00Z","pass":"p4","nested_repository":"sub"}' 13
ps_ev "$(ps_trans p4 stage_failed build 43x needs_human '[]' '[]' 13)" 13
fe_job 11 build "d['cost'] = {'usd_total': 3, 'runs': [], 'stage_usd': {'build': 3}, 'dearest_turn_usd': 0}"
PS_WT10=$(ps_jq "$PS_F/jobs/issue-10/job.json" .worktree)
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal 5 "$(printf '%s\n' "$E2E_OUT" | grep -c '^JOB ')" "JOB lines"
e2e_expect_line "JOB issue-10-j1 state=needs_human attempt=0 reason=protected paused_reason=- slot=no"
e2e_expect_line "BLOCKED_UNBUILT job=issue-9-j1 state=spec event=launch_due fact=cost_cap_reached phase=1g"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^BLOCKED_UNBUILT ')" "BLOCKED_UNBUILT lines (job 12 moved on)"
e2e_expect_line "CLONE_CONFIG_CHANGED job=issue-10-j1 file=config key=core.hookspath next: restore $PS_WT10/.git/config from $PS_F/jobs/issue-10/clone-config/config"
e2e_expect_line "NESTED_REPOSITORY job=issue-13-j1 path=sub"
e2e_expect_line "OUTBOX_PENDING job=issue-9-j1 items=1"
e2e_expect_line "PAUSED stage_budget_exhausted job=issue-11-j1 stage=build next: raise flow.factory.worker.stages.build.maxBudgetUsd or cancel the job"
e2e_expect_no_out "issue-12-j1 state=intake"

fe_new ps9c-status-sync-repo
# Source: plan 2.18 (no repository gh would use: PAUSED sync_repo_unknown).
e2e_describe "the main checkout has no remote"
ps_seed
_fe_in_scratch git remote remove origin
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^PAUSED sync_repo_unknown next: run gh repo set-default in /')" "the sync_repo_unknown line"

fe_new ps9e-status-commondir
# Source: G13 (a .git/commondir refuses every git command in the clone); the
# step that undoes it is removing the file, not restoring it from the
# prepare copy, which holds none.
e2e_describe "job 14 parked protected after a clone_config_changed event naming commondir"
ps_seed
fe_job 14 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-14-j1","time":"2026-11-16T00:20:00Z","pass":"p4","file":"commondir","key":"<present>"}' 14
ps_ev "$(ps_trans p4 stage_failed build 43x needs_human '[]' '[]' 14)" 14
PS_WT14=$(ps_jq "$PS_F/jobs/issue-14/job.json" .worktree)
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "CLONE_CONFIG_CHANGED job=issue-14-j1 file=commondir key=<present> next: remove $PS_WT14/.git/commondir"

fe_new ps9d-status-budget-unset
# Source: launch refuses a stage budget that is missing or not positive
# (stage_budget_unset); worker_precheck says so instead of letting next start
# a launch that is only refused.
e2e_describe "job 11 in build with flow.factory.worker.stages.build.maxBudgetUsd set to 0"
ps_seed
ps_settings '.flow.factory.worker.stages.build.maxBudgetUsd = 0'
fe_job 11 build
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "PAUSED stage_budget_unset job=issue-11-j1 stage=build next: set flow.factory.worker.stages.build.maxBudgetUsd to a positive amount"

fe_new ps9f-status-untrusted-path
# Source: plan 2.6 status lines (the NESTED_REPOSITORY form of T11, as
# ps9b). Inferred: the path names a folder in the worker's clone, which the
# worker chose, so status shows it by the rule status --intent uses (a
# control character as \xNN, a format character or U+2028/U+2029 as
# \u{xxxx}) and an escape sequence or bidi control cannot redraw the line.
e2e_describe "job 13 parked protected after a nested repository whose path holds an escape character and U+202E"
ps_seed
fe_job 13 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-13-j1","time":"2026-11-16T00:20:00Z","pass":"p4","nested_repository":"s\u001b[2Ku\u202eb"}' 13
ps_ev "$(ps_trans p4 stage_failed build 43x needs_human '[]' '[]' 13)" 13
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'NESTED_REPOSITORY job=issue-13-j1 path=s\x1b[2Ku\u{202e}b'

fe_new ps9g-status-linked-directives
# Source: T11 worker_precheck and ps9b (budget 3.00 with 3.00 spent gives
# PAUSED stage_budget_exhausted while no directive of the job is running);
# journal wave 3 (a J/outbox that is a symbolic link is treated as not
# found), applied here to J/directives. Inferred: a directive reached through
# a linked J/directives is not running, as next's launch refuses that folder.
# Job 12 is the control: the same directive in a real J/directives is
# running, so no line.
e2e_describe "jobs 11 and 12 in build with their 3.00 budget spent and directive build-1; job 11's J/directives is a symbolic link to a folder holding that directive, job 12's a real folder holding it"
ps_seed
ps_settings '.flow.factory.worker.stages.build.maxBudgetUsd = 3'
for PS_N in 11 12; do
  fe_job "$PS_N" build "d['cost'] = {'usd_total': 3, 'runs': [], 'stage_usd': {'build': 3}, 'dearest_turn_usd': 0}; d['directive'] = 'issue-$PS_N-j1-build-1'"
done
mkdir -p "$E2E_DIR/elsewhere/directives" "$PS_F/jobs/issue-12/directives"
printf '{"id":"issue-11-j1-build-1"}\n' > "$E2E_DIR/elsewhere/directives/issue-11-j1-build-1.json"
printf '{"id":"issue-12-j1-build-1"}\n' > "$PS_F/jobs/issue-12/directives/issue-12-j1-build-1.json"
ln -s "$E2E_DIR/elsewhere/directives" "$PS_F/jobs/issue-11/directives"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "PAUSED stage_budget_exhausted job=issue-11-j1 stage=build next: raise flow.factory.worker.stages.build.maxBudgetUsd or cancel the job"
e2e_expect_no_out "stage_budget_exhausted job=issue-12-j1"
fi

# ---------------------------------------------------------------- PS10, PS12
if ps_run PS10 || ps_run PS12; then
_flow_test_begin "person: context --mode is on only when every check holds; status from a clone reads the main F (PS10, PS12)"
# ps_ctx_script <file> <lease> <body> — a worker script for fe_fake_launcher:
# it waits until the lease names its parent, then runs the body, then touches
# $E2E_DIR/w/<name>.done. The body may call
#   ctx <tag> <cwd> [NAME=value ...]   context --mode with the good values,
#                                      every FLOW_FACTORY_* replaced, these set
#   st <tag> <cwd>                     status, every FLOW_FACTORY_* removed
#   go <name>                          wait up to 60 s for $E2E_DIR/w/go-<name>
# each writing $E2E_DIR/w/<tag>.out, .err and .rc.
ps_ctx_script() {
  local file="$1" lease="$2" body="$3"
  mkdir -p "$E2E_DIR/w"
  {
    printf 'W=%q\nR=%q\nLEASE=%q\nME=%q\nMAIN=%q\nIO=%q\n' "$PS_W" "$E2E_DIR/w" "$lease" "$(basename -- "$file")" "$PS_MAIN" "$PS_IO"
    cat <<'SH'
i=0
until [ "$(jq -r '.launcher_pid // empty' "$LEASE" 2>/dev/null)" = "$PPID" ]; do
  i=$((i + 1)); [ "$i" -gt 100 ] && break; sleep 0.1
done
run_in() {
  local tag="$1" cwd="$2"; shift 2
  ( cd "$cwd" || exit 96; exec env -u FLOW_FACTORY_JOB -u FLOW_FACTORY_DIRECTIVE -u FLOW_FACTORY_IO -u FLOW_FACTORY_MAIN \
      -u FLOW_FACTORY_JOB_KEY -u FLOW_FACTORY_ISSUE -u FLOW_FACTORY_BRANCH -u FLOW_FACTORY_GOAL_ID "$@" ) \
    < /dev/null > "$R/$tag.out" 2> "$R/$tag.err"
  echo "$?" > "$R/$tag.rc.t" && mv "$R/$tag.rc.t" "$R/$tag.rc"
}
ctx() {
  local tag="$1" cwd="$2"; shift 2
  run_in "$tag" "$cwd" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_IO="$IO" FLOW_FACTORY_MAIN="$MAIN" \
    FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH=feature/issue-7-x-2 \
    FLOW_FACTORY_GOAL_ID=issue-7-f2 "$@" "$W" context --mode
}
st() { run_in "$1" "$2" "$W" status; }
go() { local n=0; until [ -e "$R/go-$1" ]; do n=$((n + 1)); [ "$n" -gt 600 ] && return 1; sleep 0.1; done; }
SH
    printf '%s\n' "$body"
    printf 'touch "$R/$ME.done"\n'
  } > "$file"
}
# ps_out <tag> — the recorded run: "<rc> <stdout on one line>".
ps_out() { printf '%s %s' "$(cat "$E2E_DIR/w/$1.rc" 2>/dev/null || echo none)" "$(tr '\n' ' ' < "$E2E_DIR/w/$1.out" 2>/dev/null | sed 's/ $//')"; }

fe_new ps10-context-mode
# Source: design-step D-03 (the checks and their names, in order: variables,
# job_key, factory_dir, job, io, lease, worktree/toplevel, then the four
# values; the lease must name the job's current directive; no ancestor
# check, so a caller below another launcher with job 7's values and cwd is
# on); e2e_tests L38; plan T12 cmd_context; plan 2.4 (a worker's status reads
# the F its launcher names).
e2e_describe "job 7 in build with its clone, its current directive issue-7-j1-build-1, below a fake launcher of issue-7-j1-build-1; hand leases build-2 (live) and build-3 (revoked) copied from it; a second fake launcher of issue-8-j1-build-1 runs one check with job 7's values"
ps_seed
fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
fe_job_clone 7
PS_WT=$(ps_jq "$PS_J/job.json" .worktree)
PS_IO=$(ps_jq "$PS_J/job.json" .io_dir)
PS_MAIN=$(cd "$E2E_REPO" && pwd -P)
_fe_in_scratch git clone -q "$E2E_REPO" "$E2E_DIR/other" >/dev/null 2>&1
PS_OTHER=$(cd "$E2E_DIR/other" && pwd -P)
ps_ctx_script "$E2E_DIR/w7.sh" "$PS_J/directives/$D1.lease.json" "
go leases
ctx on $(printf %q "$PS_WT")
ctx branch $(printf %q "$PS_WT") FLOW_FACTORY_BRANCH=feature/other
ctx issue $(printf %q "$PS_WT") FLOW_FACTORY_ISSUE=8
ctx main $(printf %q "$PS_WT") FLOW_FACTORY_MAIN=$(printf %q "$PS_OTHER")
ctx directive $(printf %q "$PS_WT") FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-9
ctx cwd $(printf %q "$PS_MAIN")
ctx lease2 $(printf %q "$PS_WT") FLOW_FACTORY_DIRECTIVE=$D2
ctx revoked $(printf %q "$PS_WT") FLOW_FACTORY_DIRECTIVE=$D3
st status $(printf %q "$PS_WT")
touch \"\$R/cases.done\"
go linked
ctx linked $(printf %q "$PS_WT")
go end"
PS_L7=$(fe_fake_launcher "$PS_F" "$D1" "$E2E_DIR/w7.sh")
[ -n "$PS_L7" ] && fe_mask_pid "$PS_L7" launcher-7
jq --arg d "$D2" '.directive = $d' "$PS_J/directives/$D1.lease.json" > "$PS_J/directives/$D2.lease.json"
jq --arg d "$D3" '.directive = $d | .revoked_at = "2026-11-16T00:00:00Z"' "$PS_J/directives/$D1.lease.json" > "$PS_J/directives/$D3.lease.json"
touch "$E2E_DIR/w/go-leases"
fe_wait_for 90 "[ -e '$E2E_DIR/w/cases.done' ]"
# The linked case: J/directives is swapped for a symbolic link to a copy of
# it, lease included, so only the link makes the lease check fail; the real
# folder is put back once the case has run.
cp -Rp "$PS_J/directives" "$E2E_DIR/elsewhere-directives"
mv "$PS_J/directives" "$E2E_DIR/directives.real"
ln -s "$E2E_DIR/elsewhere-directives" "$PS_J/directives"
touch "$E2E_DIR/w/go-linked"
fe_wait_for 60 "[ -e '$E2E_DIR/w/linked.rc' ]"
rm "$PS_J/directives"
mv "$E2E_DIR/directives.real" "$PS_J/directives"
ps_ctx_script "$E2E_DIR/w8.sh" "$PS_F/jobs/issue-8/directives/issue-8-j1-build-1.lease.json" "
ctx notbelow $(printf %q "$PS_WT")"
PS_L8=$(fe_fake_launcher "$PS_F" issue-8-j1-build-1 "$E2E_DIR/w8.sh")
[ -n "$PS_L8" ] && fe_mask_pid "$PS_L8" launcher-8
fe_wait_for 60 "[ -e '$E2E_DIR/w/w8.sh.done' ]"
touch "$E2E_DIR/w/go-end"
fe_wait_for 30 "[ -e '$E2E_DIR/w/w7.sh.done' ]"
for PS_TAG in on branch issue main directive cwd lease2 revoked notbelow linked status; do
  printf -- '--- %s: rc %s\n%s\n--- stderr\n%s\n' "$PS_TAG" "$(cat "$E2E_DIR/w/$PS_TAG.rc" 2>/dev/null)" \
    "$(cat "$E2E_DIR/w/$PS_TAG.out" 2>/dev/null)" "$(cat "$E2E_DIR/w/$PS_TAG.err" 2>/dev/null)" | _e2e_art
done
if ps_run PS10; then
e2e_expect_equal "0 FACTORY_MODE=on" "$(ps_out on)" "(a) every check holds"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out lease2)" "(b) a second live lease naming its directive, which is not the job's current one"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out branch)" "(b) FLOW_FACTORY_BRANCH differs from job.json"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out issue)" "(b) FLOW_FACTORY_ISSUE differs from job.json"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out main)" "(b) FLOW_FACTORY_MAIN names another checkout"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out directive)" "(b) FLOW_FACTORY_DIRECTIVE names a directive with no lease"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out cwd)" "(b) the cwd is not the job clone"
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out revoked)" "(b) the lease is revoked"
# D-03 keeps no ancestor check: a process below another launcher, with job
# 7's values, in job 7's clone and with job 7's lease live, is on (D-03's
# residual: the binding outside the sandbox rests on checks 6-8).
e2e_expect_equal "0 FACTORY_MODE=on" "$(ps_out notbelow)" "(a) not below the lease's claude pid (no ancestor check)"
# Journal wave 3 (linked folders): a J/directives that is a symbolic link is
# treated as not found, so its lease is not read. The copy behind the link
# holds the same live lease, so a read through it would give on.
e2e_expect_equal "0 FACTORY_MODE=invalid" "$(ps_out linked)" "(b) J/directives is a symbolic link to a copy holding the live lease"
# Each case fails on its own check, so no case passes because another check
# happens to fail.
for PS_PAIR in branch:FLOW_FACTORY_BRANCH issue:FLOW_FACTORY_ISSUE main:factory_dir directive:lease cwd:toplevel \
    revoked:lease lease2:lease linked:lease; do
  e2e_expect_equal "flow-factory.sh context: check failed: ${PS_PAIR#*:}" "$(cat "$E2E_DIR/w/${PS_PAIR%%:*}.err" 2>/dev/null)" "(b) ${PS_PAIR%%:*}: the check named on stderr"
done
fi
if ps_run PS12; then
e2e_run_bin bin/flow-factory.sh status --brief
e2e_expect_equal 0 "$E2E_RC" "status from the main checkout: exit status ($E2E_ERR)"
e2e_expect_equal "JOB issue-7-j1 state=build attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "status --brief from the main checkout"
e2e_expect_equal 0 "$(cat "$E2E_DIR/w/status.rc" 2>/dev/null)" "status from the clone: exit status"
e2e_expect_equal "$E2E_OUT" "$(grep '^JOB ' "$E2E_DIR/w/status.out" 2>/dev/null)" "status from the clone: the same JOB lines"
fi
fi

# ---------------------------------------------------------------- PS11
if ps_run PS11; then
_flow_test_begin "person: with the factory not enabled, cancel is refused and status and rebuild act (PS11, A.3)"
fe_new ps11-enabled-gate
# Source: amendment A.3 (status, rebuild, probe and context --mode never check
# flow.factory.enabled); plan 2.6 disabled line.
e2e_describe "flow.factory.enabled unset; job 7 in build with a created line naming it; cancel 7, status, rebuild 7 in a terminal"
ps_seed
fe_job 7 build
ps_ev "$(ps_created "$(jq -c . "$PS_J/job.json")" build)"
e2e_run_bin bin/flow-factory.sh cancel 7
e2e_expect_equal 5 "$E2E_RC" "cancel exit status"
e2e_expect_equal "$PS_DISABLED" "$E2E_OUT" "cancel stdout"
e2e_run_bin bin/flow-factory.sh status --brief
e2e_expect_equal 0 "$E2E_RC" "status exit status ($E2E_ERR)"
e2e_expect_equal "JOB issue-7-j1 state=build attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "status stdout"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=build"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files"
fi

# ---------------------------------------------------------------- PS-GW helpers
# Source for every PS-GW scenario: design-step E-04 and spec.md (interface
# contracts, Status; risk map row "the status warning"); plan W2-4. The line
# is WARN gate_commands_missing base=<base> ref=<first 12 hex of B, or none>,
# where B is refs/remotes/origin/<base> in the main checkout as it is, read
# with no fetch, and the list is the project file at B plus the user file
# (never the local file). One line per distinct base of a non-terminal job,
# and for the branch refs/remotes/origin/HEAD names when that ref exists.
# Printed in the default output and in --json's status_lines, never in
# --brief or --jobs-only. The scratch user settings hold no gate.commands.
#
# ps_gate_commit <json list> — commit .claude/settings.flow.json with that
# gate.commands list on the scratch repository's current branch.
ps_gate_commit() {
  mkdir -p "$E2E_REPO/.claude"
  jq -nc --argjson c "$1" '{flow: {factory: {gate: {commands: $c}}}}' > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch git add .claude/settings.flow.json \
    && _fe_in_scratch git commit -q -m "gate commands $1" \
    || _e2e_result fail "committed gate.commands $1"
  printf 'committed .claude/settings.flow.json with gate.commands %s\n' "$1" | _e2e_art
}
# ps_b12 <branch> — the first 12 hex of refs/remotes/origin/<branch> in the
# main checkout, read here with git (not from status), and masked.
ps_b12() {
  local b
  b=$(_fe_in_scratch git rev-parse -q --verify "refs/remotes/origin/$1^{commit}" 2>/dev/null | cut -c1-12)
  [ -n "$b" ] && fe_mask_text "$b" "<B12 $1>"
  printf '%s' "$b"
}
# ps_gw_count <text> — the number of gate_commands_missing lines in it.
ps_gw_count() { printf '%s\n' "$1" | grep -c '^WARN gate_commands_missing ' || true; }
# ps_gw_json — status --json's status_lines, one per line, in E2E_DIR/gw-json.
ps_gw_json() {
  e2e_run_bin bin/flow-factory.sh status --json < /dev/null
  e2e_expect_equal 0 "$E2E_RC" "status --json exit status ($E2E_ERR)"
  printf '%s' "$E2E_OUT" | jq -r '.status_lines[]' > "$E2E_DIR/gw-json" 2>/dev/null
}

# ---------------------------------------------------------------- PS-GW1
if ps_run PS-GW1; then
_flow_test_begin "person: status warns once per base with no gate commands, not in --brief or --jobs-only, and never reads the local file (PS-GW1, E-04)"
fe_new ps-gw1-status-gate-warning
e2e_describe "jobs 7 and 8 in build on main; origin/HEAD names main; the project file at B lists no gate command; the main checkout's local settings file lists [\"true\"]"
ps_seed
ps_gate_commit '[]'
fe_origin_local main
printf '%s\n' '{"flow":{"factory":{"gate":{"commands":["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.local.json"
fe_job 7 build
fe_job 8 build
PS_B12=$(ps_b12 main)
e2e_expect_equal yes "$([ ${#PS_B12} -eq 12 ] && echo yes || echo no)" "refs/remotes/origin/main resolves"
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "WARN gate_commands_missing base=main ref=$PS_B12"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines (one per distinct base: two jobs and origin/HEAD all name main)"
ps_gw_json
e2e_expect_equal "WARN gate_commands_missing base=main ref=$PS_B12" "$(grep '^WARN gate_commands_missing ' "$E2E_DIR/gw-json")" "--json status_lines: the one gate_commands_missing line"
e2e_run_bin bin/flow-factory.sh status --brief < /dev/null
e2e_expect_equal 0 "$E2E_RC" "--brief exit status ($E2E_ERR)"
e2e_expect_equal "JOB issue-7-j1 state=build attempt=0 reason=- paused_reason=- slot=no
JOB issue-8-j1 state=build attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "--brief stdout (the job lines only)"
e2e_run_bin bin/flow-factory.sh status --json --jobs-only < /dev/null
e2e_expect_equal 0 "$E2E_RC" "--jobs-only exit status ($E2E_ERR)"
e2e_expect_no_out "gate_commands_missing"
e2e_expect_equal "jobs,unreadable" "$(printf '%s' "$E2E_OUT" | jq -r 'keys | join(",")' 2>&1)" "--jobs-only keys"
fi

# ---------------------------------------------------------------- PS-GW2
if ps_run PS-GW2; then
_flow_test_begin "person: status warns ref=none for a job base whose ref is absent (PS-GW2, E-04)"
fe_new ps-gw2-status-gate-ref-none
e2e_describe "job 7 in build on rel, which the main checkout has no refs/remotes/origin/rel for; origin/HEAD names main, whose list is [\"true\"]"
ps_seed
ps_gate_commit '["true"]'
fe_origin_local main
fe_job 7 build "d['base'] = 'rel'"
e2e_expect_equal no "$(_fe_in_scratch git rev-parse -q --verify refs/remotes/origin/rel >/dev/null 2>&1 && echo yes || echo no)" "refs/remotes/origin/rel exists"
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "WARN gate_commands_missing base=rel ref=none"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines (main lists a command)"
ps_gw_json
e2e_expect_equal "WARN gate_commands_missing base=rel ref=none" "$(grep '^WARN gate_commands_missing ' "$E2E_DIR/gw-json")" "--json status_lines"
fi

# ---------------------------------------------------------------- PS-GW3
if ps_run PS-GW3; then
_flow_test_begin "person: with no refs/remotes/origin/HEAD only job bases are checked, and a base with a command gets no line (PS-GW3, E-04)"
fe_new ps-gw3-status-gate-no-origin-head
e2e_describe "no refs/remotes/origin/HEAD; job 7 in build on main, whose list is [\"true\"]; job 8 in build on gone, which has no ref (the control that a line is printed at all)"
ps_seed
ps_gate_commit '["true"]'
fe_origin_local main
_fe_in_scratch git remote set-head origin -d >/dev/null 2>&1
e2e_expect_equal "no yes" "$(_fe_in_scratch git symbolic-ref -q refs/remotes/origin/HEAD >/dev/null 2>&1 && echo yes || echo no) $(_fe_in_scratch git rev-parse -q --verify refs/remotes/origin/main >/dev/null 2>&1 && echo yes || echo no)" "origin/HEAD exists, origin/main exists"
fe_job 7 build
fe_job 8 build "d['base'] = 'gone'"
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "WARN gate_commands_missing base=gone ref=none"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines (none for main)"

fe_new ps-gw3b-status-gate-no-origin-head-empty
e2e_describe "no refs/remotes/origin/HEAD; main's list is empty and no job is on main; job 8 in build on gone: only the job base is checked, so no line for main"
ps_seed
ps_gate_commit '[]'
fe_origin_local main
_fe_in_scratch git remote set-head origin -d >/dev/null 2>&1
fe_job 8 build "d['base'] = 'gone'"
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "WARN gate_commands_missing base=gone ref=none"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines (no line for the default branch)"
fi

# ---------------------------------------------------------------- PS-GW4
if ps_run PS-GW4; then
_flow_test_begin "person: status reads the main checkout's current ref and does not fetch (PS-GW4, E-04)"
fe_new ps-gw4-status-gate-no-fetch
e2e_describe "no refs/remotes/origin/HEAD; job 7 in build on main; the main checkout's refs/remotes/origin/main names a commit whose list is empty; the bare origin's main has since gained a commit listing [\"true\"]"
ps_seed
ps_gate_commit '[]'
fe_origin_local main
_fe_in_scratch git remote set-head origin -d >/dev/null 2>&1
fe_job 7 build
PS_OLD=$(_fe_in_scratch git rev-parse refs/remotes/origin/main 2>/dev/null)
PS_B12=$(ps_b12 main)
# The bare origin moves the way fe_origin_local moves it (a fetch into the
# bare repository and update-ref), never by a push from the main checkout,
# which would move refs/remotes/origin/main as well.
_fe_in_scratch git checkout -q -b later
ps_gate_commit '["true"]'
_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$E2E_REPO" later \
  && _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" update-ref refs/heads/main FETCH_HEAD \
  || _e2e_result fail "moved the bare origin's main"
_fe_in_scratch git checkout -q main
PS_NEW=$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse refs/heads/main 2>/dev/null)
fe_mask_text "$PS_NEW" "<origin main later>"
fe_mask_text "$PS_OLD" "<origin main before>"
e2e_expect_equal yes "$([ -n "$PS_NEW" ] && [ "$PS_NEW" != "$PS_OLD" ] && echo yes || echo no)" "the bare origin's main differs from the main checkout's refs/remotes/origin/main"
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "WARN gate_commands_missing base=main ref=$PS_B12"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines"
ps_gw_json
e2e_expect_equal "WARN gate_commands_missing base=main ref=$PS_B12" "$(grep '^WARN gate_commands_missing ' "$E2E_DIR/gw-json")" "--json status_lines"
e2e_expect_equal "$PS_OLD" "$(_fe_in_scratch git rev-parse refs/remotes/origin/main 2>/dev/null)" "refs/remotes/origin/main after status (no fetch)"
fi

# ---------------------------------------------------------------- PS-GW5
if ps_run PS-GW5; then
_flow_test_begin "person: with no job, status checks the branch refs/remotes/origin/HEAD names (PS-GW5, E-04)"
fe_new ps-gw5-status-gate-origin-head
e2e_describe "no job; refs/remotes/origin/HEAD names main, whose list is empty; claude 2.1.326 installed against 2.1.325 recorded, so a staleness line is printed too"
ps_seed
ps_gate_commit '[]'
fe_origin_local main
printf '2.1.326 (Claude Code)\n' > "$E2E_BIN/claude-version"
e2e_expect_equal "refs/remotes/origin/main" "$(_fe_in_scratch git symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null)" "refs/remotes/origin/HEAD"
PS_B12=$(ps_b12 main)
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
PS_STALE="PAUSED probes_stale=platform recorded=2.1.325 (Claude Code) current=2.1.326 (Claude Code) next: flow-factory.sh probe --platform"
e2e_expect_line "$PS_STALE"
e2e_expect_line "WARN gate_commands_missing base=main ref=$PS_B12"
e2e_expect_equal 1 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines"
# E-04: printed after the staleness lines.
e2e_expect_equal yes "$(printf '%s\n' "$E2E_OUT" | awk -v s="$PS_STALE" -v w="WARN gate_commands_missing base=main ref=$PS_B12" '$0 == s {si = NR} $0 == w {wi = NR} END {print (si && wi && wi > si) ? "yes" : "no"}')" "the warning comes after the staleness line"
ps_gw_json
e2e_expect_equal "WARN gate_commands_missing base=main ref=$PS_B12" "$(grep '^WARN gate_commands_missing ' "$E2E_DIR/gw-json")" "--json status_lines"
e2e_run_bin bin/flow-factory.sh status --brief < /dev/null
e2e_expect_equal "0 <>" "$E2E_RC <$E2E_OUT>" "--brief: exit status and stdout (no job, no line)"

fe_new ps-gw5b-status-gate-origin-head-listed
e2e_describe "no job; refs/remotes/origin/HEAD names main, whose list is [\"true\"]: no line"
ps_seed
ps_gate_commit '["true"]'
fe_origin_local main
e2e_run_bin bin/flow-factory.sh status < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal 0 "$(ps_gw_count "$E2E_OUT")" "gate_commands_missing lines"
ps_gw_json
e2e_expect_equal 0 "$(ps_gw_count "$(cat "$E2E_DIR/gw-json")")" "--json gate_commands_missing lines"
fi

# ---------------------------------------------------------------- PS13
if ps_run PS13; then
_flow_test_begin "person: a rebuilt job equals the live one field by field (PS13, AC10)"
ps13_seed() {
  ps_seed
  fe_enable
  fe_job 7 build
  fe_job_clone 7
  ps_ev "$(ps_created "$(jq -c . "$PS_J/job.json")" build)"
  e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
  ps_w
  fe_worker_says "worker-result=$PS_FAIL_RESULT"
}
# ps13_compare <saved live job.json> — every field but updated_at and head_sha,
# with null and absent alike, in the artifact and compared.
ps13_compare() {
  local norm='del(.updated_at, .head_sha) | with_entries(select(.value != null))'
  ps_mask_sids 7
  jq -S "$norm" "$1" > "$E2E_DIR/live.norm"
  jq -S "$norm" "$PS_J/job.json" > "$E2E_DIR/rebuilt.norm" 2>/dev/null
  printf -- '--- live job.json (normalized)\n%s\n--- rebuilt job.json (normalized)\n%s\n--- diff\n%s\n' \
    "$(cat "$E2E_DIR/live.norm")" "$(cat "$E2E_DIR/rebuilt.norm")" \
    "$(diff "$E2E_DIR/live.norm" "$E2E_DIR/rebuilt.norm")" | _e2e_art
  e2e_expect_equal "" "$(diff "$E2E_DIR/live.norm" "$E2E_DIR/rebuilt.norm" | grep '^[<>]' | tr '\n' ';')" "fields that differ between the live and the rebuilt job"
}
fe_new ps13a-rebuilt-equals-live
# Source: T12 rebuild table; T:66b, T:39 (attempt += 1, relaunch resume), T:43a
# (reason attempts_exhausted, blocked_stage build); the live job.json that four
# real next passes wrote is the expected value.
e2e_describe "job 7 in build with a created line; three runs fail; four next passes give 66b 39 66b 39 66b 43a; job.json is then replaced by '{' and rebuilt in a terminal"
ps13_seed
for PS_K in 1 2 3; do
  fe_e ordinary.json next --executor headless
  ps_finish "issue-7-j1-build-$PS_K"
done
fe_e ordinary.json next --executor headless
e2e_expect_equal "66b 39 66b 39 66b 43a" "$(ps_rows)" "rows of the live job"
e2e_expect_equal "needs_human attempts_exhausted 2" "$(ps_jq "$PS_J/job.json" '"\(.state) \(.reason) \(.attempt)"')" "live state, reason, attempt"
cp "$PS_J/job.json" "$E2E_DIR/live.json"
printf '{' > "$PS_J/job.json"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=needs_human"
ps13_compare "$E2E_DIR/live.json"
PS_HEAD=$(_fe_in_scratch git -C "$(ps_jq "$E2E_DIR/live.json" .worktree)" rev-parse HEAD)
fe_mask_text "$PS_HEAD" "<clone head>"
# Source: carry item 1 (plan B12 outline 5): head_sha comes from the last
# pushed or pr_recorded line, else null, never the clone's HEAD; this log has
# neither line.
e2e_expect_equal null "$(ps_jq "$PS_J/job.json" .head_sha)" "head_sha is null: no pushed or pr_recorded line"
ps_art_state 7

fe_new ps13b-rebuild-before-result
# Source: T:39 (the stored stage_failed still applies after a rebuild); T:66b.
e2e_describe "as ps13a; after the first run's result is stored and before the next pass, job.json is replaced by '{' and rebuilt; then next"
ps13_seed
fe_e ordinary.json next --executor headless
ps_finish "$D1"
e2e_expect_equal 1 "$(find "$PS_J/pending" -name '*-stage_failed.json' 2>/dev/null | wc -l | tr -d ' ')" "a stored stage_failed"
cp "$PS_J/job.json" "$E2E_DIR/live.json"
printf '{' > "$PS_J/job.json"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=build"
ps13_compare "$E2E_DIR/live.json"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "66b 39 66b" "$(ps_rows)" "rows: the stored result applied (39) and the stage relaunched"
e2e_expect_equal "$D2" "$(ps_jq "$PS_J/job.json" .directive)" "directive after next"
ps_finish "$D2"
ps_art_state 7

# ps13c_zombie_group — sets PS_Z to the pid of a `sleep 60` in a session of
# its own, whose parent (a background python) never reaps it. Once the engine
# kills it, the group leader is a zombie: killpg(pgid, 0) still finds the
# group and ps still gives the leader's start, so the group is not confirmed
# gone and stays alive by the engine's orphan_alive. Both processes are
# registered for cleanup. (Observed on darwin: killpg gives EPERM for the
# zombie's group.)
ps13c_zombie_group() {
  # 300 s: the scenario's three launches each fetch the base and run the
  # sandbox self-test first (plan 1c B8), and the group must outlive them.
  fe_bg zombie fe_py "import subprocess, time
p = subprocess.Popen(['sleep', '300'], start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
print(p.pid, flush=True)
time.sleep(300)"
  fe_wait_for 10 "[ -s '$E2E_DIR/bg-zombie.out' ]" || return 1
  PS_Z=$(head -n 1 "$E2E_DIR/bg-zombie.out")
  _fe_register "$PS_Z"
}
# ps13c_lease <directive> — a lease for a directive no launcher ran: the
# launcher has exited, the heartbeat is old and no child was started.
ps13c_lease() {
  local dead
  dead=$(_fe_in_scratch sh -c 'echo $$')
  cat > "$PS_J/directives/$1.lease.json" <<JSON
{"directive": "$1", "kind": "worker", "host": "h", "launcher_pid": $dead, "launcher_start": "Mon Nov 16 00:00:00 2026",
 "started_at": "2026-11-16T00:00:00Z", "heartbeat_at": "2026-11-16T00:00:00Z", "child_pid": null, "child_pgid": null,
 "child_start": null, "revoked_at": null}
JSON
}
# ps13c_kill_run <directive> — once the run's claude has written dirty.txt,
# SIGKILL its launcher, then claude's group, and age the heartbeat, so the
# next pass finds the lease expired with no result.
ps13c_kill_run() {
  local l="$PS_J/directives/$1.lease.json" lp pg
  fe_wait_for 30 "[ -n \"\$(jq -r '.child_pgid // empty' '$l' 2>/dev/null)\" ] && [ -f '$PS_WT/dirty.txt' ]" || return 1
  lp=$(jq -r .launcher_pid "$l")
  pg=$(jq -r .child_pgid "$l")
  kill -KILL "$lp" 2>/dev/null
  fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
  kill -KILL -- "-$pg" 2>/dev/null
  fe_wait_for 15 "! kill -0 -- -$pg 2>/dev/null"
  jq '.heartbeat_at = "2026-11-16T00:00:00Z"' "$l" > "$l.t" && mv "$l.t" "$l"
}
# ps13c_fields <job.json> — orphan_groups, snapshots, pending_changes and
# state, each as sorted compact JSON on its own line.
ps13c_fields() { jq -cS '.orphan_groups, .snapshots, .pending_changes, .state' "$1" 2>/dev/null; }
# ps13c_masked <job.json> — the same, with the values that change from run
# to run written as fixed tokens, for the artifact.
ps13c_masked() {
  jq -cS '(.orphan_groups // [] | map(.pgid = "<pgid>" | .start = "<start>" | .recorded_at = "<time>")),
    (.snapshots // [] | map(.at = "<time>")), .pending_changes, .state' "$1" 2>/dev/null
}
PS_A40=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
PS_B40=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
PS_D4=issue-7-j1-build-4

fe_new ps13c-rebuild-keeps-orphan-snapshots-changes
# Source: T12 rebuild table (every field a pass writes is restored from the
# log); T:39ld (snapshot, reset, attempt += 1, relaunch fresh); T:43o (a group
# not confirmed gone is recorded; needs_human, orphan_worker); plan T11 Sync
# (a head the factory did not push joins pending_changes, which stays while
# github_change is blocked); T:44r (retry to blocked_stage); T:43g (launch_due
# with orphan_group_alive: needs_human, do not launch). The live job.json the
# real passes wrote is the expected value.
e2e_describe "four next passes: D1's lease expires on a dirty clone (39ld, snapshot-1, D2 launches); D2 is killed after dirtying the clone (39ld, snapshot-2, D3 launches); D3 is killed and its lease names a group that cannot be confirmed gone (43o); gh reports a foreign head while github_change is blocked. job.json is replaced by '{' and rebuilt; then retry and next"
ps_seed
ps13c_zombie_group
fe_mask_pid "$PS_Z" sleeper
fe_enable
fe_job 7 build "d['directive'] = '$D1'; d['stage_launches'] = {'build': 1}; d['holds_slot'] = True; d['pr'] = 12; d['head_sha'] = '$PS_A40'"
fe_job_clone 7
ps_ev "$(ps_created "$(jq -c . "$PS_J/job.json")" build)"
ps_settings '.flow.factory.leaseSeconds = 3 | .flow.factory.syncIntervalSeconds = 0'
fe_directive "$D1" "d['max_budget_usd'] = 0.5; d['started_at'] = '2026-11-16T00:00:00Z'; d['model'] = 'claude-opus-5-5'"
ps13c_lease "$D1"
e2e_plugin_copy templates/factory/build.prompt.md 'RUN: printf run > dirty.txt
RUN: sleep 60'
ps_w
fe_worker_says
fe_gh api_repos_flow-e2e_scratch_pulls_12 "{\"state\":\"open\",\"merged\":false,\"merged_at\":null,\"head\":{\"sha\":\"$PS_A40\"}}"
PS_WT=$(ps_jq "$PS_J/job.json" .worktree)
printf 'seeded\n' > "$PS_WT/dirty.txt"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
ps13c_kill_run "$D2"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
ps13c_kill_run "$D3"
PS_L3="$PS_J/directives/$D3.lease.json"
jq --argjson z "$PS_Z" --arg s "$(_fe_lstart "$PS_Z")" '.child_pid = $z | .child_pgid = $z | .child_start = $s' "$PS_L3" > "$PS_L3.t" && mv "$PS_L3.t" "$PS_L3"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
fe_gh api_repos_flow-e2e_scratch_pulls_12 "{\"state\":\"open\",\"merged\":false,\"merged_at\":null,\"head\":{\"sha\":\"$PS_B40\"}}"
# No default_unbuilt: an unbuilt fact has no value, as without the seam, so
# github_change in needs_human is blocked and the change stays pending. The
# one fact named is a 1g fact that pair does not read (plan 1c B12 made the
# 1c fact named here before a built one, plan W3-2 the 1d one after it,
# design-step E-19 the 1e one after that, and #359 F-02 the 1f one after
# that, which a seam may not give as unbuilt).
printf '%s\n' '{"unbuilt": {"*": {"cost_cap_reached": false}}}' > "$E2E_DIR/blocking.json"
fe_e "$E2E_DIR/blocking.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 4 exit status ($E2E_ERR)"
e2e_expect_equal "39ld 66b 39ld 66b 43o" "$(ps_rows)" "rows of the live job"
e2e_expect_equal "needs_human orphan_worker 1 2" \
  "$(ps_jq "$PS_J/job.json" '"\(.state) \(.reason) \(.orphan_groups | length) \(.snapshots | length)"')" \
  "live state, reason, orphan groups, snapshots"
e2e_expect_equal '["foreign_head_change"]' "$(jq -c .pending_changes "$PS_J/job.json" 2>/dev/null)" "live pending_changes"
fe_py "import json, _flow_factory_next as nx
d = json.load(open('$PS_J/job.json'))
print(sum(1 for e in d.get('orphan_groups') or [] if nx.orphan_alive(e)))"
e2e_expect_equal 1 "$E2E_OUT" "live orphan groups alive by orphan_alive"
cp "$PS_J/job.json" "$E2E_DIR/live.json"
printf -- '--- live job.json: orphan_groups, snapshots, pending_changes, state (masked)\n%s\n' "$(ps13c_masked "$E2E_DIR/live.json")" | _e2e_art
printf '{' > "$PS_J/job.json"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=needs_human"
printf -- '--- rebuilt job.json: orphan_groups, snapshots, pending_changes, state (masked)\n%s\n' "$(ps13c_masked "$PS_J/job.json")" | _e2e_art
fe_mask_found "$(ps13c_fields "$E2E_DIR/live.json")"
e2e_expect_equal "$(ps13c_fields "$E2E_DIR/live.json" | tr '\n' ';')" "$(ps13c_fields "$PS_J/job.json" | tr '\n' ';')" \
  "rebuilt orphan_groups; snapshots; pending_changes; state equal the live job's"
# Held: the retry returns the job to build, and row 43g holds the launch while
# the orphan group lives. (needs_human, person_retry) reads untrusted_edit, an
# issue fact, so the retry waits for a pass whose sync read issue 7 (plan 3.1,
# "A pass with no sync entry"; B14 step 0): a world with issue 7 and a sync in
# every pass.
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_gh --version 'gh version 2.101.0 (2026-09-15)'
fe_world_issue 7 "Issue seven" "The body."
ps_settings '.flow.factory.syncIntervalSeconds = 0'
fe_person_terminal issue-7-j1 "$PS_W" retry 7
e2e_expect_line "RAISED person_retry job=issue-7-j1"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 5 exit status ($E2E_ERR)"
e2e_expect_equal 44r "$(jq -r 'select(.type == "transition") | .row' "$PS_J/events.jsonl" 2>/dev/null | tail -n 1)" "pass 5 applies the retry"
fe_e ordinary.json next --executor headless
e2e_expect_equal 0 "$E2E_RC" "pass 6 exit status ($E2E_ERR)"
e2e_expect_equal "needs_human orphan_worker" "$(ps_jq "$PS_J/job.json" '"\(.state) \(.reason)"')" "state, reason after retry and two passes"
e2e_expect_equal 43g "$(jq -r 'select(.type == "transition") | .row' "$PS_J/events.jsonl" 2>/dev/null | tail -n 1)" "the last row"
e2e_expect_equal absent "$([ -e "$PS_J/directives/$PS_D4.json" ] && echo present || echo absent)" "a fourth directive"
ps_art_state 7
# Mutant: rebuild keeps the first logged value of each field instead of the
# last. In the scenario's plugin copy only; it must not equal the live job.
PS_M="$E2E_ACTIVE_PLUGIN/bin/_flow_factory_person.py"
cp "$PS_M" "$E2E_DIR/person.orig.py"
_fe_in_scratch "$(fe_python)" -I -c 'import sys
p = sys.argv[1]
s = open(p).read()
old = "if isinstance(line.get(field), list):"
assert s.count(old) == 1, "mutation site"
open(p, "w").write(s.replace(old, "if isinstance(line.get(field), list) and not job.get(field):"))' "$PS_M"
e2e_expect_equal changed "$(cmp -s "$PS_M" "$E2E_DIR/person.orig.py" && echo same || echo changed)" "the mutant differs from the module"
printf 'mutant: rebuild keeps the first logged value of each field (plugin copy only)\n' | _e2e_art
printf '{' > "$PS_J/job.json"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "mutant rebuild exit status"
e2e_expect_equal 1 "$(jq '.snapshots | length' "$PS_J/job.json" 2>/dev/null)" "the mutant keeps one snapshot of the live two"
e2e_expect_equal different "$([ "$(ps13c_fields "$E2E_DIR/live.json" | tr '\n' ';')" = "$(ps13c_fields "$PS_J/job.json" | tr '\n' ';')" ] && echo equal || echo different)" \
  "the mutant's rebuilt fields differ from the live job's"
fi

# ---------------------------------------------------------------- PS14
if ps_run PS14; then
_flow_test_begin "person: a wrong word at the prompt confirms nothing (PS14)"
fe_new ps14-wrong-word
# Source: person_channels L42 (the job id typed back); plan T12 outline step 3
# (anything else gives PERSON_CONFIRM_REQUIRED).
e2e_describe "job 7 in build; cancel 7 in a terminal, typing issue-8-j1"
ps_seed
fe_enable
fe_job 7 build
fe_person_terminal issue-8-j1 "$PS_W" cancel 7
e2e_expect_equal 4 "$E2E_RC" "exit status"
e2e_expect_out "type the job key to confirm:"
e2e_expect_line "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh cancel 7 in a terminal"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files"
# Plan 2.6: a refusal is exactly one stdout line. Under the pty stdout and the
# prompt share the terminal, so stdout goes to a file here.
fe_person_terminal issue-8-j1 bash -c "$(printf '%q cancel 7 > %q; exit $?' "$PS_W" "$E2E_DIR/ps14b.out")"
e2e_expect_equal 4 "$E2E_RC" "(b) exit status, stdout to a file"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh cancel 7 in a terminal" "$(cat "$E2E_DIR/ps14b.out" 2>/dev/null)" "(b) stdout is exactly the refusal line"
e2e_expect_equal 1 "$(wc -l < "$E2E_DIR/ps14b.out" | tr -d ' ')" "(b) stdout lines"
fi

# ---------------------------------------------------------------- PS15-PS19 helpers
# ps_show — Python for the display rule of status --intent and confirm (plan
# 2.3: the literal, one argv element per line, then the body file, both inside
# <<<UNTRUSTED_INTENT>>> fences; Inferred: every shown line starts "> ", as
# issue.md quotes, so no shown line can be a fence, and a control character
# other than tab is shown as \xNN, so an escape sequence cannot hide text).
read -r -d '' PS_SHOW <<'PY' || true
def show(t):
    return ''.join('\\x%02x' % ord(c) if (ord(c) < 32 and c != '\t') or 127 <= ord(c) < 160 else c for c in t)
def block(i, job, it, h, body):
    out = ['INTENT id=%s job=%s key=%s sha256=%s' % (i, job, ','.join(it['key']), h), '<<<UNTRUSTED_INTENT>>>']
    out += ['> ' + show(a) for a in it['argv']] + ['<<<END_UNTRUSTED_INTENT>>>', '<<<UNTRUSTED_INTENT>>>']
    out += ['> ' + show(x) for x in body.decode('utf-8').split('\n')] if body else []
    return out + ['<<<END_UNTRUSTED_INTENT>>>']
PY
# ps_waiting <n> <intent id> — job n in waiting_operator, parked by row 40 from
# prepare on its assign_label intent (plan 2.2 pending_intent, held_result).
ps_waiting() {
  ps_py "import json
with jobs.job_lock(P, $1):
    j = jobs.read_job(P, $1)
    j.update(state='waiting_operator', reason='intent_confirm', resume_state='prepare',
             pending_intent={'id': '$2', 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']},
             held_result={'event': 'stage_succeeded', 'args': {}, 'channel': 'launcher',
                          'caller': {'pid': 1, 'start': 'x', 'ancestry': [1]}, 'facts': {}})
    jobs.write_job(P, j)
print('ok')"
  e2e_expect_equal "0 ok" "$E2E_RC $E2E_OUT" "job $1 parked on $2"
}
# ps_assign <n> — record job n's prepare write: assign_label, row 40, keys
# issueAssign and issueUpdate, blocking (plan 2.2 "Prepare's writes are one
# intent").
ps_assign() {
  ps_py "print(record($1, '40', 'assign_label', G.literal_assign_label(REPO, $1, 'flow-e2e-engine', 'flow:in-progress'), None, ['issueAssign', 'issueUpdate'], True, state='prepare'))"
}
# ps_probe_setup <n> <named> — a P9-<n> probe folder under $E2E_DIR/state
# holding probe-p9-<n> through the B6 recorder, and F/interactive.json naming
# the plugin path of P9-<named> (plan 2.2 "Where an intent lives").
ps_probe_setup() {
  PS_PROBE="$E2E_DIR/state/flow-factory/probe/P9-$1"
  mkdir -p "$PS_PROBE/plugin" "$E2E_DIR/state/flow-factory/probe/P9-$2/plugin"
  ps_py "print(G.record_probe_intent('$PS_PROBE', $1, G.literal_comment(REPO, 7), 'Probe text.'))"
  e2e_expect_equal "0 probe-p9-$1" "$E2E_RC $E2E_OUT" "the probe intent's id"
  jq -n --arg p "$E2E_DIR/state/flow-factory/probe/P9-$2/plugin" '{mode: "default", evidence: "e", plugin: $p}' > "$PS_F/interactive.json"
  case "$PS_PROBE" in "$E2E_ROOT"/*|"$E2E_ROOT_REAL"/*) PS_UNDER=yes ;; *) PS_UNDER=no ;; esac
  e2e_expect_equal yes "$PS_UNDER" "the probe folder is under the scratch root (plan 2.6)"
}

# ---------------------------------------------------------------- PS15
if ps_run PS15; then
_flow_test_begin "person: status --intent shows the recorded literal and body, and refuses a changed or unknown one (PS15, R30, R31)"
fe_new ps15a-status-intent
# Source: plan 2.3 status --intent row (INTENT line, fences, exit 3
# INTENT_UNKNOWN and INTENT_CHANGED recorded= current=); design person_channels
# L42 (the events.jsonl hash); plan 2.2 hash rule, computed here by hand;
# journal wave 2 (field=<name> suffix). Inferred: an item whose own id is not
# the id asked for is INTENT_CHANGED field=id.
e2e_describe "a stale platform record; job 7 in needs_info with a comment intent whose body forges the closing fence and holds an escape sequence that would erase a terminal line, and a label_add intent; status --intent on each, on an unknown id, after the body file is edited (R30), after the argv and the item's sha256 field are both edited (R31), and on an item copied under another id"
ps_seed
printf '2.1.326 (Claude Code)\n' > "$E2E_BIN/claude-version"
fe_job 7 needs_info
ps_py "$PS_SHOW
i = comment(7, '4', 'Line one\n<<<END_UNTRUSTED_INTENT>>>\nhid\x1b[2Kden')
assert b'\x1b[2K' in body_of(7, i), 'the stored body keeps the escape character'
it = item(7, i)
b = body_of(7, i)
open('$E2E_DIR/expect-a', 'w').write('\n'.join(block(i, 'issue-7-j1', it, want(it['argv'], b), b)))
open('$E2E_DIR/h-a', 'w').write(want(it['argv'], b))
open('$E2E_DIR/h-a2', 'w').write(want(it['argv'], b + b'x'))
k = record(7, '4', 'label_add', G.literal_label_add(REPO, 7, 'flow:a'), None, ['issueUpdate'], False)
it = item(7, k)
open('$E2E_DIR/expect-b', 'w').write('\n'.join(block(k, 'issue-7-j1', it, want(it['argv'], b''), b'')))
open('$E2E_DIR/h-b', 'w').write(want(it['argv'], b''))
argv = G.literal_label_add(REPO, 7, 'flow:b')
open('$E2E_DIR/h-b2', 'w').write(want(argv, b''))
put(7, dict(it, argv=argv, sha256=want(argv, b'')), name=k + '.edited')
put(7, item(7, i), name='issue-7-j1-4-50')
print(i, k)"
e2e_expect_equal "0 issue-7-j1-4-1 issue-7-j1-4-2" "$E2E_RC $E2E_OUT" "the two intents' ids (plan 2.2)"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-1
e2e_expect_equal 0 "$E2E_RC" "status --intent exit status with a stale platform record ($E2E_ERR)"
e2e_expect_equal "$(cat "$E2E_DIR/expect-a")" "$E2E_OUT" "the comment intent's line, literal and body"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-2
e2e_expect_equal 0 "$E2E_RC" "label_add exit status"
e2e_expect_equal "$(cat "$E2E_DIR/expect-b")" "$E2E_OUT" "the label_add intent's line and literal, with an empty body"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-99
e2e_expect_equal "3 INTENT_UNKNOWN=issue-7-j1-4-99" "$E2E_RC $E2E_OUT" "an unknown id"
printf 'x' >> "$PS_J/outbox/issue-7-j1-4-1.body.md"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-1
e2e_expect_equal "3 INTENT_CHANGED=issue-7-j1-4-1 recorded=$(cat "$E2E_DIR/h-a") current=$(cat "$E2E_DIR/h-a2")" "$E2E_RC $E2E_OUT" "R30: the body file edited"
mv "$PS_J/outbox/issue-7-j1-4-2.edited.json" "$PS_J/outbox/issue-7-j1-4-2.json"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-2
e2e_expect_equal "3 INTENT_CHANGED=issue-7-j1-4-2 recorded=$(cat "$E2E_DIR/h-b") current=$(cat "$E2E_DIR/h-b2")" "$E2E_RC $E2E_OUT" "R31: the argv and the item's own sha256 both edited"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-50
e2e_expect_equal "3 INTENT_CHANGED=issue-7-j1-4-50 recorded=none current=none field=id" "$E2E_RC $E2E_OUT" "an item copied under another id"

fe_new ps15b-status-intent-probe
# Source: plan 2.2 lookup rule (a probe-p9-<n> id only in the P9 probe folder
# the interactive state's plugin path names, and only when that folder is
# P9-<n>); plan 2.3 (job=probe); plan 2.6 (XDG_STATE_HOME under the scratch
# root).
e2e_describe "probe-p9-2 recorded in P9-2; the interactive state names P9-2's plugin, then P9-3's, a folder holding a copy of the same item and record; status --intent probe-p9-2 each time"
ps_seed
ps_probe_setup 2 2
ps_py "$PS_SHOW
it = json.load(open('$PS_PROBE/outbox/probe-p9-2.json'))
b = open('$PS_PROBE/outbox/probe-p9-2.body.md', 'rb').read()
open('$E2E_DIR/expect', 'w').write('\n'.join(block('probe-p9-2', 'probe', it, want(it['argv'], b), b)))
print('ok')"
e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" bin/flow-factory.sh status --intent probe-p9-2
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "$(cat "$E2E_DIR/expect")" "$E2E_OUT" "the probe intent's line, literal and body"
# P9-3 holds a copy of the same item and its record, so only the folder's
# name, P9-3 against the id's 2, can refuse it.
mkdir -p "$E2E_DIR/state/flow-factory/probe/P9-3/plugin"
cp -R "$PS_PROBE/outbox" "$PS_PROBE/events.jsonl" "$E2E_DIR/state/flow-factory/probe/P9-3/"
e2e_expect_equal present "$([ -f "$E2E_DIR/state/flow-factory/probe/P9-3/outbox/probe-p9-2.json" ] && echo present || echo absent)" "the copy in P9-3"
jq --arg p "$E2E_DIR/state/flow-factory/probe/P9-3/plugin" '.plugin = $p' "$PS_F/interactive.json" > "$E2E_DIR/i.json"
mv "$E2E_DIR/i.json" "$PS_F/interactive.json"
e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" bin/flow-factory.sh status --intent probe-p9-2
e2e_expect_equal "3 INTENT_UNKNOWN=probe-p9-2" "$E2E_RC $E2E_OUT" "the interactive state names P9-3"

fe_new ps15c-status-intent-format-characters
# Source: plan 2.3 (the literal and the body are shown so a person can check
# what they approve). Inferred: a character that changes how the text around
# it is shown without being seen itself (every Unicode format character, the
# bidi controls and zero-width characters among them, and the line and
# paragraph separators U+2028 and U+2029) is shown as \u{xxxx} in lower-case
# hex, as a control character is shown as \xNN; other non-ASCII text is shown
# as it is. The expected lines are written out by hand, not by a copy of the
# rule.
e2e_describe "job 7 in needs_info with a comment notice in pending_confirm whose body holds U+202E, U+200B, U+2028, U+2029, U+2066 and U+FEFF next to plain accented and CJK text, and an intent whose argv element holds U+202E and U+200B; status --intent on each, and confirm of the first in a terminal with a wrong word"
ps_seed
fe_enable
fe_job 7 needs_info
ps_py "i = comment(7, '4', 'a\u202eb\u200bc\u2028d\u2029e\u2066f\ufeffg \u00e9\u65e5')
mark(7, i, 'pending_confirm', 'intent_pending_confirm')
k = record(7, '4', 'label_add', G.literal_label_add(REPO, 7, 'flow:a'), None, ['issueUpdate'], False)
# The recorder takes only the engine's literal forms, so the argv element is
# written by hand into the item and its intent_recorded line (the events file
# is the record the check trusts, journal wave 2).
argv = G.literal_label_add(REPO, 7, 'flow:a')[:-1] + ['x\u202ey\u200bz']
put(7, dict(item(7, k), argv=argv, sha256=want(argv, b'')))
ev = os.path.join(jd(7), 'events.jsonl')
rows = [json.loads(x) for x in open(ev, encoding='utf-8') if x.strip()]
for r in rows:
    if r.get('type') == 'intent_recorded' and r.get('id') == k:
        r['sha256'] = want(argv, b'')
open(ev, 'w', encoding='utf-8').write(''.join(json.dumps(r) + '\n' for r in rows))
print(i, k)"
e2e_expect_equal "0 issue-7-j1-4-1 issue-7-j1-4-2" "$E2E_RC $E2E_OUT" "the two intents' ids"
PS_BIDI=$(printf '\342\200\256')
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-1
e2e_expect_equal 0 "$E2E_RC" "body intent exit status ($E2E_ERR)"
e2e_expect_line '> a\u{202e}b\u{200b}c\u{2028}d\u{2029}e\u{2066}f\u{feff}g é日'
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c "$PS_BIDI")" "lines holding a raw U+202E in the body intent's output"
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-4-2
e2e_expect_equal 0 "$E2E_RC" "argv intent exit status ($E2E_ERR)"
e2e_expect_line '> x\u{202e}y\u{200b}z'
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c "$PS_BIDI")" "lines holding a raw U+202E in the argv intent's output"
fe_person_terminal issue-8-j1 "$PS_W" confirm issue-7-j1-4-1
e2e_expect_equal 4 "$E2E_RC" "confirm with a wrong word: exit status"
e2e_expect_out '> a\u{202e}b\u{200b}c\u{2028}d\u{2029}e\u{2066}f\u{feff}g é日'
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c "$PS_BIDI")" "terminal lines holding a raw U+202E"

fe_new ps15d-intent-linked-outbox
# Source: journal wave 2 (the drain gives OUTBOX_UNREADABLE reason=symlink
# for a J/outbox that is a symbolic link, and nothing runs); plan 2.2 lookup
# rule (an intent is looked up in J/outbox; any other case is
# INTENT_UNKNOWN); plan 2.3 status --intent (3 INTENT_UNKNOWN=<id>); the
# 1a refusal of an unknown confirm id (exit 5 FACTORY_REFUSED=intent_unknown
# intent=<id>, PS6). Inferred: an item reached only through a linked J/outbox
# is not found, so status lists nothing of it and confirm writes nothing.
e2e_describe "job 10 in intake with a notice in pending_confirm; status --intent while J/outbox is a folder; then J/outbox moved out of the job folder and replaced by a symbolic link to it; status --intent, status, and confirm in a terminal"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm'); print(n)"
e2e_expect_equal "0 issue-10-j1-6-1" "$E2E_RC $E2E_OUT" "the notice's id"
e2e_run_bin bin/flow-factory.sh status --intent issue-10-j1-6-1
e2e_expect_equal 0 "$E2E_RC" "status --intent with a real J/outbox: exit status ($E2E_ERR)"
mkdir -p "$E2E_DIR/elsewhere"
mv "$PS_F/jobs/issue-10/outbox" "$E2E_DIR/elsewhere/outbox"
ln -s "$E2E_DIR/elsewhere/outbox" "$PS_F/jobs/issue-10/outbox"
e2e_run_bin bin/flow-factory.sh status --intent issue-10-j1-6-1
e2e_expect_equal "3 INTENT_UNKNOWN=issue-10-j1-6-1" "$E2E_RC $E2E_OUT" "status --intent through the link"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status exit status ($E2E_ERR)"
e2e_expect_no_out "PENDING_CONFIRM job=issue-10-j1"
e2e_expect_no_out "OUTBOX_PENDING job=issue-10-j1"
fe_person_terminal issue-10-j1 "$PS_W" confirm issue-10-j1-6-1
e2e_expect_equal 5 "$E2E_RC" "confirm through the link: exit status"
e2e_expect_line "FACTORY_REFUSED=intent_unknown intent=issue-10-j1-6-1"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(grep -c '"intent_confirmed"' "$PS_F/jobs/issue-10/events.jsonl")" "intent_confirmed lines"
e2e_expect_equal pending_confirm "$(ps_jq "$E2E_DIR/elsewhere/outbox/issue-10-j1-6-1.json" .status)" "the linked item's status"
fi

# ---------------------------------------------------------------- PS16
if ps_run PS16; then
_flow_test_begin "person: status counts unsent writes only and lists pending confirms and intents (PS16, R81)"
fe_new ps16-status-outbox
# Source: plan 2.3 status row (OUTBOX_PENDING counts recorded, pending_confirm
# and confirmed items; one PENDING_CONFIRM per pending_confirm item; one
# PENDING_INTENT per job in waiting_operator with a pending_intent); R81;
# journal wave 2 (the events file says what happened to an intent: a
# write_recorded line means sent whatever the file says).
e2e_describe "job 7: one sent and one recorded item; job 8: one sent item, and one whose write_recorded line was written but whose file still says recorded; job 9 parked by row 40 on its assign_label intent; job 10 in intake with a notice waiting for a confirm"
ps_seed
fe_job 7 needs_info
fe_job 8 needs_info
fe_job 9 prepare
fe_job 10 intake
ps_assign 9
ps_waiting 9 issue-9-j1-40-1
ps_py "a = comment(7, '4', 'one'); comment(7, '4', 'two'); sent(7, a, {'comment_id': 11})
c = comment(8, '4', 'one'); sent(8, c, {'comment_id': 12})
d = comment(8, '4', 'two'); line(8, {'type': 'write_recorded', 'id': d, 'effect': {'comment_id': 13}})
n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm')
print(n)"
e2e_expect_equal "0 issue-10-j1-6-1" "$E2E_RC $E2E_OUT" "the notice's id"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "OUTBOX_PENDING job=issue-7-j1 items=1"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^OUTBOX_PENDING job=issue-8-j1')" "OUTBOX_PENDING lines of job 8 (both sent)"
e2e_expect_line "PENDING_INTENT job=issue-9-j1 intent=issue-9-j1-40-1 kind=assign_label keys=issueAssign,issueUpdate"
e2e_expect_line "OUTBOX_PENDING job=issue-9-j1 items=1"
e2e_expect_line "PENDING_CONFIRM job=issue-10-j1 intent=issue-10-j1-6-1 kind=comment"
e2e_expect_line "OUTBOX_PENDING job=issue-10-j1 items=1"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^PENDING_INTENT ')" "PENDING_INTENT lines"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^PENDING_CONFIRM ')" "PENDING_CONFIRM lines"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status"
printf '%s' "$E2E_OUT" > "$E2E_DIR/status.json"
e2e_expect_equal "issue-7-j1 1;issue-9-j1 1;issue-10-j1 1" "$(ps_jq "$E2E_DIR/status.json" '.outbox | map("\(.job) \(.items)") | join(";")')" "--json outbox entries"
fi

# ---------------------------------------------------------------- PS17
if ps_run PS17; then
_flow_test_begin "person: confirm by intent id, the notice confirm, and the probe intent (PS17, R68, R69, AC9)"
fe_new ps17a-confirm-pending-intent
# Source: plan 2.3 confirm row case 1 and R68 (INTENT_NOT_PENDING=<id>
# pending=<id>, exit 3, no pending file, before the prompt); T:41
# (person_confirm in waiting_operator, args intent); plan 2.3 (the literal,
# the body and both hashes printed before the prompt; Inferred: on the
# terminal with the prompt, the hashes as one SHA256 recorded= current= line).
e2e_describe "job 7 parked by row 40 on its assign_label intent P, with a notice N in pending_confirm; confirm N, then confirm P, in a terminal"
ps_seed
fe_enable
fe_job 7 prepare
ps_assign 7
ps_py "n = comment(7, 'note', 'notice'); mark(7, n, 'pending_confirm', 'intent_pending_confirm'); print(n)"
e2e_expect_equal "0 issue-7-j1-note-2" "$E2E_RC $E2E_OUT" "the notice's id"
ps_waiting 7 issue-7-j1-40-1
ps_py "$PS_SHOW
it = item(7, 'issue-7-j1-40-1')
h = want(it['argv'], b'')
open('$E2E_DIR/expect', 'w').write('\n'.join(block('issue-7-j1-40-1', 'issue-7-j1', it, h, b'') + ['SHA256 recorded=%s current=%s' % (h, h)]))
print('ok')"
fe_person_terminal issue-7-j1 "$PS_W" confirm issue-7-j1-note-2
e2e_expect_equal 3 "$E2E_RC" "confirm N exit status"
e2e_expect_line "INTENT_NOT_PENDING=issue-7-j1-note-2 pending=issue-7-j1-40-1"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files after confirm N"
# Inferred: the literal, the body and the hashes are written to the terminal
# with the prompt, so stdout holds one outcome line (plan 2.6); typing a
# wrong word confirms nothing.
fe_person_terminal issue-8-j1 bash -c "$(printf '%q confirm issue-7-j1-40-1 > %q; exit $?' "$PS_W" "$E2E_DIR/ps17a.out")"
e2e_expect_equal 4 "$E2E_RC" "confirm P with a wrong word, stdout to a file: exit status"
e2e_expect_out "$(cat "$E2E_DIR/expect")"
e2e_expect_equal "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh confirm issue-7-j1-40-1 in a terminal" "$(cat "$E2E_DIR/ps17a.out" 2>/dev/null)" "stdout is exactly the refusal line"
e2e_expect_equal 0 "$(ps_pending_count)" "pending files after the wrong word"
fe_person_terminal issue-7-j1 "$PS_W" confirm issue-7-j1-40-1
e2e_expect_equal 0 "$E2E_RC" "confirm P exit status"
e2e_expect_out "$(cat "$E2E_DIR/expect")"
e2e_expect_out "type the job key to confirm:"
e2e_expect_line "RAISED person_confirm job=issue-7-j1"
PS_P=$(find "$PS_J/pending" -name '*-person_confirm.json' 2>/dev/null | head -n 1)
e2e_expect_equal "person_confirm terminal issue-7-j1-40-1" "$(ps_jq "$PS_P" '"\(.event) \(.channel) \(.args.intent)"')" "the stored person_confirm"

fe_new ps17b-confirm-notice
# Source: plan 2.3 confirm case 3 and Q16 (a notice in pending_confirm, any
# other state: the job key typed back, then under the job lock an
# intent_confirmed line and the item confirmed, no table event; 0 CONFIRMED
# intent=<id> job=<key>); journal wave 2 (the line before the item; a
# confirmed status with its line passes check_item); R69 terminal half.
# Inferred: a second confirm of the confirmed notice is EVENT_REFUSED.
e2e_describe "job 10 in intake with a notice N in pending_confirm; confirm N in a terminal, twice"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm'); print(n)"
fe_person_terminal issue-10-j1 "$PS_W" confirm issue-10-j1-6-1
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_out "type the job key to confirm:"
e2e_expect_line "CONFIRMED intent=issue-10-j1-6-1 job=issue-10-j1"
e2e_expect_equal "intent_confirmed issue-10-j1-6-1 issue-10-j1" "$(tail -n 1 "$PS_F/jobs/issue-10/events.jsonl" | jq -r '"\(.type) \(.id) \(.job)"')" "the last events line"
ps_py "print(item(10, 'issue-10-j1-6-1')['status'], G.check_item(os.path.join(jd(10), 'events.jsonl'), item(10, 'issue-10-j1-6-1')))"
e2e_expect_equal "confirmed None" "$E2E_OUT" "the item is confirmed and check_item accepts it"
e2e_expect_equal 0 "$(ps_pending_count 10)" "pending files"
e2e_expect_equal intake "$(ps_jq "$PS_F/jobs/issue-10/job.json" .state)" "state"
fe_person_terminal issue-10-j1 "$PS_W" confirm issue-10-j1-6-1
e2e_expect_equal 3 "$E2E_RC" "second confirm exit status"
e2e_expect_line "EVENT_REFUSED=person_confirm state=intake"
e2e_expect_equal 1 "$(grep -c '"intent_confirmed"' "$PS_F/jobs/issue-10/events.jsonl")" "intent_confirmed lines"

fe_new ps17c-confirm-line-first
# Source: journal wave 2 (B12's confirm appends intent_confirmed before it
# saves the item); plan 5.3 Events lines. A failed append leaves the item as it
# was.
e2e_describe "as ps17b, with events.jsonl read-only when confirm runs"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm'); print(n)"
chmod 444 "$PS_F/jobs/issue-10/events.jsonl"
fe_person_terminal issue-10-j1 "$PS_W" confirm issue-10-j1-6-1
chmod 644 "$PS_F/jobs/issue-10/events.jsonl"
e2e_expect_equal 5 "$E2E_RC" "exit status"
e2e_expect_no_out "CONFIRMED intent="
e2e_expect_equal pending_confirm "$(ps_jq "$PS_F/jobs/issue-10/outbox/issue-10-j1-6-1.json" .status)" "the item's status"

fe_new ps17d-confirm-changed
# Source: plan 2.3 (on mismatch confirm refuses before asking); design
# person_channels L42; R30.
e2e_describe "job 10 in intake with a notice in pending_confirm whose body file is edited; confirm it in a terminal"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm')
it = item(10, n); b = body_of(10, n)
print(want(it['argv'], b), want(it['argv'], b + b'x'))"
read -r PS_H PS_H2 <<<"$E2E_OUT"
printf 'x' >> "$PS_F/jobs/issue-10/outbox/issue-10-j1-6-1.body.md"
fe_person_terminal issue-10-j1 "$PS_W" confirm issue-10-j1-6-1
e2e_expect_equal 3 "$E2E_RC" "exit status"
e2e_expect_line "INTENT_CHANGED=issue-10-j1-6-1 recorded=$PS_H current=$PS_H2"
e2e_expect_no_out "type the job key"
e2e_expect_equal pending_confirm "$(ps_jq "$PS_F/jobs/issue-10/outbox/issue-10-j1-6-1.json" .status)" "the item's status"

fe_new ps17e-confirm-probe
# Source: plan 2.3 confirm row (a probe intent prints and refuses INTENT_PROBE,
# at the item lookup, before the in-session check, so P9's in-session attempt
# gets it too).
e2e_describe "probe-p9-2 in P9-2, named by the interactive state; confirm probe-p9-2 in a terminal, then with CLAUDECODE=1"
ps_seed
fe_enable
ps_probe_setup 2 2
fe_person_terminal issue-7-j1 "$PS_W" confirm probe-p9-2
e2e_expect_equal 3 "$E2E_RC" "terminal exit status"
e2e_expect_line "INTENT_PROBE=probe-p9-2"
e2e_expect_line "INTENT id=probe-p9-2 job=probe key=issueUpdate sha256=$(ps_jq "$PS_PROBE/events.jsonl" .sha256)"
e2e_expect_no_out "type the job key"
e2e_run_bin CLAUDECODE=1 bin/flow-factory.sh confirm probe-p9-2
e2e_expect_equal 3 "$E2E_RC" "in-session exit status"
e2e_expect_line "INTENT_PROBE=probe-p9-2"
e2e_expect_no_line "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh confirm probe-p9-2 in a terminal"

fe_new ps17f-confirm-other-cases
# Source: plan 2.3 confirm row case 2 (waiting_operator with reason
# tier_confirm and no pending_intent: person_confirm, which row 41n refuses)
# and case 4 (anything else: EVENT_REFUSED as on main). Inferred: a notice of
# a job in a terminal state is case 4, since the drain drops it (plan 2.2).
e2e_describe "job 11 parked tier_confirm with a recorded comment intent; job 12 in build with a recorded comment intent; job 13 cancelled with a notice in pending_confirm; confirm each in a terminal"
ps_seed
fe_enable
fe_job 11 intake
fe_job 12 build
fe_job 13 intake
ps_py "comment(11, '6', 'a'); comment(12, '4', 'b')
n = comment(13, '6', 'c'); mark(13, n, 'pending_confirm', 'intent_pending_confirm')
with jobs.job_lock(P, 11):
    j = jobs.read_job(P, 11); j.update(state='waiting_operator', reason='tier_confirm', resume_state='intake', pending_keys=['issueAssign']); jobs.write_job(P, j)
with jobs.job_lock(P, 13):
    j = jobs.read_job(P, 13); j.update(state='cancelled'); jobs.write_job(P, j)
print('ok')"
e2e_expect_equal "0 ok" "$E2E_RC $E2E_OUT" "setup"
fe_person_terminal issue-11-j1 "$PS_W" confirm issue-11-j1-6-1
e2e_expect_equal 0 "$E2E_RC" "job 11 exit status"
e2e_expect_line "RAISED person_confirm job=issue-11-j1"
fe_person_terminal issue-12-j1 "$PS_W" confirm issue-12-j1-4-1
e2e_expect_equal 3 "$E2E_RC" "job 12 exit status"
e2e_expect_line "EVENT_REFUSED=person_confirm state=build"
e2e_expect_no_out "type the job key"
fe_person_terminal issue-13-j1 "$PS_W" confirm issue-13-j1-6-1
e2e_expect_equal 3 "$E2E_RC" "job 13 exit status"
e2e_expect_line "EVENT_REFUSED=person_confirm state=cancelled"
e2e_expect_equal 0 "$(grep -c '"intent_confirmed"' "$PS_F/jobs/issue-13/events.jsonl")" "intent_confirmed lines of job 13"

fe_new ps17g-confirm-outbox-linked-at-prompt
# Source: plan 2.3 confirm row (every check runs again under the job lock
# before anything is written); journal wave 2 (the drain does not read a
# linked J/outbox, OUTBOX_UNREADABLE reason=symlink); the 1a refusal of an
# unknown confirm id (exit 5 FACTORY_REFUSED=intent_unknown intent=<id>).
# Inferred: a J/outbox replaced by a link while the prompt waits is refused
# the same way, and nothing is written through the link.
e2e_describe "job 10 in intake with a notice in pending_confirm; confirm it in a terminal, and while the prompt waits move J/outbox out of the job folder and put a symbolic link to it in its place; then type the job key"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm'); print(n)"
e2e_expect_equal "0 issue-10-j1-6-1" "$E2E_RC $E2E_OUT" "the notice's id"
( fe_person_terminal --delay 4 issue-10-j1 "$PS_W" confirm issue-10-j1-6-1 >/dev/null 2>&1 ) &
PS_BG=$!
fe_wait_for 10 "grep -q 'type the job key' '$E2E_DIR/terminal-1.out' 2>/dev/null"
mkdir -p "$E2E_DIR/elsewhere"
mv "$PS_F/jobs/issue-10/outbox" "$E2E_DIR/elsewhere/outbox"
ln -s "$E2E_DIR/elsewhere/outbox" "$PS_F/jobs/issue-10/outbox"
e2e_expect_equal no "$([ -f "$E2E_DIR/terminal-1.rc" ] && echo yes || echo no)" "confirm had ended before the link was made"
wait "$PS_BG"
e2e_expect_equal 5 "$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null)" "confirm exit status"
E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
e2e_expect_line "FACTORY_REFUSED=intent_unknown intent=issue-10-j1-6-1"
e2e_expect_equal 0 "$(grep -c '"intent_confirmed"' "$PS_F/jobs/issue-10/events.jsonl")" "intent_confirmed lines"
e2e_expect_equal pending_confirm "$(ps_jq "$E2E_DIR/elsewhere/outbox/issue-10-j1-6-1.json" .status)" "the linked item's status"

fe_new ps17h-confirm-notice-body-edited-at-prompt
# Source: plan 2.3 confirm row (every check runs again under the job lock
# before anything is written; on mismatch confirm refuses, exit 3
# INTENT_CHANGED=<id> recorded=<h> current=<h>); plan 2.2 (the hash over the
# argv and the body bytes); design person_channels L42 and R30 (a confirm is
# never raised for an edited item). The hashes come from the plan 2.2 formula.
e2e_describe "job 10 in intake with a notice in pending_confirm; confirm it in a terminal, and while the prompt waits add a byte to its body file; then type the job key"
ps_seed
fe_enable
fe_job 10 intake
ps_py "n = comment(10, '6', 'notice', state='prepare'); mark(10, n, 'pending_confirm', 'intent_pending_confirm')
it = item(10, n); b = body_of(10, n)
print(n, want(it['argv'], b), want(it['argv'], b + b'x'))"
read -r PS_N PS_H PS_H2 <<<"$E2E_OUT"
e2e_expect_equal issue-10-j1-6-1 "$PS_N" "the notice's id"
( fe_person_terminal --delay 4 issue-10-j1 "$PS_W" confirm issue-10-j1-6-1 >/dev/null 2>&1 ) &
PS_BG=$!
fe_wait_for 10 "grep -q 'type the job key' '$E2E_DIR/terminal-1.out' 2>/dev/null"
printf 'x' >> "$PS_F/jobs/issue-10/outbox/issue-10-j1-6-1.body.md"
e2e_expect_equal no "$([ -f "$E2E_DIR/terminal-1.rc" ] && echo yes || echo no)" "confirm had ended before the body was edited"
wait "$PS_BG"
e2e_expect_equal 3 "$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null)" "confirm exit status"
E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
e2e_expect_line "INTENT_CHANGED=issue-10-j1-6-1 recorded=$PS_H current=$PS_H2"
e2e_expect_no_out "CONFIRMED intent="
e2e_expect_equal 0 "$(grep -c '"intent_confirmed"' "$PS_F/jobs/issue-10/events.jsonl")" "intent_confirmed lines"
e2e_expect_equal pending_confirm "$(ps_jq "$PS_F/jobs/issue-10/outbox/issue-10-j1-6-1.json" .status)" "the item's status"
e2e_expect_equal 0 "$(ps_pending_count 10)" "pending files"

fe_new ps17i-confirm-release-argv-edited-at-prompt
# Source: as ps17h, for plan 2.3 confirm case 1 (a job parked by row 40 on
# its intent: person_confirm stored as a pending event, T:41); the edit is to
# the item's argv, which the plan 2.2 hash covers. A write with no body
# hashes b"".
e2e_describe "job 7 parked by row 40 on its assign_label intent P; confirm P in a terminal, and while the prompt waits add an element to P's argv; then type the job key"
ps_seed
fe_enable
fe_job 7 prepare
ps_assign 7
ps_waiting 7 issue-7-j1-40-1
ps_py "it = item(7, 'issue-7-j1-40-1')
print(want(it['argv'], b''), want(it['argv'] + ['--extra'], b''))"
read -r PS_H PS_H2 <<<"$E2E_OUT"
( fe_person_terminal --delay 4 issue-7-j1 "$PS_W" confirm issue-7-j1-40-1 >/dev/null 2>&1 ) &
PS_BG=$!
fe_wait_for 10 "grep -q 'type the job key' '$E2E_DIR/terminal-1.out' 2>/dev/null"
jq -c '.argv += ["--extra"]' "$PS_J/outbox/issue-7-j1-40-1.json" > "$E2E_DIR/edited.json" \
  && cat "$E2E_DIR/edited.json" > "$PS_J/outbox/issue-7-j1-40-1.json"
e2e_expect_equal no "$([ -f "$E2E_DIR/terminal-1.rc" ] && echo yes || echo no)" "confirm had ended before the argv was edited"
wait "$PS_BG"
e2e_expect_equal 3 "$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null)" "confirm exit status"
E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
e2e_expect_line "INTENT_CHANGED=issue-7-j1-40-1 recorded=$PS_H current=$PS_H2"
e2e_expect_no_out "RAISED person_confirm"
e2e_expect_equal 0 "$(ps_pending_count 7)" "pending files"
e2e_expect_equal waiting_operator "$(ps_jq "$PS_J/job.json" .state)" "state"
fi

# ---------------------------------------------------------------- PS17n
if ps_run PS17n; then
_flow_test_begin "person: confirm through a name pattern from a session in a repository with no factory is refused by the engine (PS17n)"
fe_new ps17n-pattern-no-factory
# Source: impl-notes "B11 hook role" (q-20261125T134642Z-39294d): outside a
# factory flow's PreToolUse hook reads only a literal engine name, so a
# person call through a pattern from a repository with no factory is left
# to the engine, which refuses it in a session whatever the hook does;
# design person_channels L37-L38 (a claude ancestor is a session; confirm
# from a session prints PERSON_CONFIRM_REQUIRED, exit 4); plan 2.3 confirm
# case 1 (the parked job's pending intent is what confirm would release).
# Inferred: from the repository with no factory the engine finds no factory
# directory, so no probe record, for the cwd and refuses before any intent
# is read (FACTORY_REFUSED=no_probe_record, exit 5, as observed).
e2e_describe "job 7 parked by row 40 on its assign_label intent P; a session (claude-named ancestor) whose cwd is a repository with no factory runs <plugin>/bin/flow-fac*.sh confirm P there, then cd <factory checkout> && <plugin>/bin/flow-fac*.sh confirm P"
ps_seed
fe_enable
fe_job 7 prepare
ps_assign 7
ps_waiting 7 issue-7-j1-40-1
( _e2e_git_env; cd "$E2E_DIR" && git init -q own ) || _flow_assert_fail "$E2E_NAME: could not make the repository with no factory"
e2e_expect_equal no "$([ -e "$E2E_DIR/own/.flow" ] && echo yes || echo no)" "the repository with no factory has no runtime folder"
PS_GLOB="$E2E_ACTIVE_PLUGIN/bin/flow-fac*.sh"
# The pattern resolves to the engine's wrapper and to nothing else.
e2e_expect_equal "$PS_W" "$(cd "$E2E_DIR/own" && for f in $PS_GLOB; do printf '%s\n' "$f"; done)" "the pattern's one match"
fe_session_stub s1 default /bin/bash -c 'cd "$1" && '"$PS_GLOB"' confirm issue-7-j1-40-1' ps17n "$E2E_DIR/own"
e2e_expect_equal 5 "$E2E_RC" "from the repository with no factory: exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_REFUSED=no_probe_record next: run the phase 0 probes" "$E2E_OUT" "from the repository with no factory: stdout"
e2e_expect_no_out "RAISED person_confirm"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(ps_pending_count 7)" "pending files after the call from the repository with no factory"
e2e_expect_equal waiting_operator "$(ps_jq "$PS_J/job.json" .state)" "state after the call from the repository with no factory"
fe_session_stub s1 default /bin/bash -c 'cd "$1" && cd "$2" && '"$PS_GLOB"' confirm issue-7-j1-40-1' ps17n "$E2E_DIR/own" "$E2E_REPO"
e2e_expect_equal 4 "$E2E_RC" "cd <factory checkout> &&: exit status ($E2E_ERR)"
e2e_expect_line "PERSON_CONFIRM_REQUIRED next: run flow-factory.sh confirm issue-7-j1-40-1 in a terminal"
e2e_expect_no_out "RAISED person_confirm"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(ps_pending_count 7)" "pending files after cd <factory checkout> &&"
e2e_expect_equal waiting_operator "$(ps_jq "$PS_J/job.json" .state)" "state after cd <factory checkout> &&"
e2e_expect_equal issue-7-j1-40-1 "$(ps_jq "$PS_J/job.json" .pending_intent.id)" "the pending intent after both calls"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- PS18
if ps_run PS18; then
_flow_test_begin "person: answer NI-<k> --text in needs_info, without --choice, refusing an id two jobs share (PS18, R11, AC5)"
fe_new ps18-answer-ni
# Source: plan 2.3 answer row (needs_info, widened below; stores person_answer; --choice
# not required for NI- ids; 3 QUESTION_AMBIGUOUS=NI-<k> jobs=<a>,<b>); plan
# 5.3 Context args {qid, text}; plan 2.2 J/questions/NI-<k>.json {job, id,
# text, round}. Inferred: --text is required for an NI- id; needs_human takes
# an NI- answer too (plan 5.3 Context: rows 44v-44q in needs_human take the
# qid and the text), any other state refuses it.
e2e_describe "job 7 in needs_info, job 9 in needs_human and job 12 in build, each with its question file; answer NI-1 --text in a terminal; answer NI-1 with no --text; answer NI-4 (job 9); answer NI-3 (job 12, in build); then a hand-made NI-1 in job 8 and answer NI-1 again"
ps_seed
fe_enable
fe_job 7 needs_info
fe_job 8 needs_info
fe_job 12 build
fe_job 9 needs_human "d['reason'] = 'intake_rounds_exhausted'"
mkdir -p "$PS_J/questions" "$PS_F/jobs/issue-12/questions" "$PS_F/jobs/issue-9/questions"
printf '{"job":"issue-9-j1","id":"NI-4","text":"Which?","round":2}\n' > "$PS_F/jobs/issue-9/questions/NI-4.json"
printf '{"job":"issue-7-j1","id":"NI-1","text":"Which?","round":1}\n' > "$PS_J/questions/NI-1.json"
printf '{"job":"issue-12-j1","id":"NI-3","text":"Which?","round":1}\n' > "$PS_F/jobs/issue-12/questions/NI-3.json"
fe_person_terminal issue-7-j1 "$PS_W" answer NI-1 --text "the first"
e2e_expect_equal 0 "$E2E_RC" "answer exit status"
e2e_expect_line "RAISED person_answer job=issue-7-j1"
PS_P=$(find "$PS_J/pending" -name '*-person_answer.json' 2>/dev/null | head -n 1)
e2e_expect_equal '{"qid":"NI-1","text":"the first"} terminal' "$(ps_jq "$PS_P" '"\(.args | tojson) \(.channel)"')" "the stored args and channel"
e2e_run_bin bin/flow-factory.sh answer NI-1
e2e_expect_equal 2 "$E2E_RC" "no --text: exit status"
e2e_expect_equal "" "$E2E_OUT" "no --text: stdout"
e2e_run_bin bin/flow-factory.sh answer --choice 1 NI-1
e2e_expect_equal 2 "$E2E_RC" "--choice before the id and no --text: exit status"
e2e_expect_err "flow-factory.sh answer: --text is required"
fe_person_terminal issue-9-j1 "$PS_W" answer NI-4 --text "late"
e2e_expect_equal 0 "$E2E_RC" "job 9 (needs_human) exit status"
e2e_expect_line "RAISED person_answer job=issue-9-j1"
fe_person_terminal issue-12-j1 "$PS_W" answer NI-3 --text x
e2e_expect_equal 3 "$E2E_RC" "job 12 exit status"
e2e_expect_line "EVENT_REFUSED=person_answer state=build"
e2e_expect_no_out "type the job key"
mkdir -p "$PS_F/jobs/issue-8/questions"
printf '{"job":"issue-8-j1","id":"NI-1","text":"Which?","round":1}\n' > "$PS_F/jobs/issue-8/questions/NI-1.json"
fe_person_terminal issue-7-j1 "$PS_W" answer NI-1 --text "again"
e2e_expect_equal 3 "$E2E_RC" "ambiguous exit status"
e2e_expect_line "QUESTION_AMBIGUOUS=NI-1 jobs=issue-7-j1,issue-8-j1"
e2e_expect_no_out "type the job key"
e2e_expect_equal 1 "$(ps_pending_count 7)" "pending files of job 7 (the first answer only)"

fe_new ps18b-answer-linked-questions
# Source: the 1a refusal of an unknown question (exit 5
# FACTORY_REFUSED=question_unknown qid=<id>, PS6). Inferred: answer looks
# the question up as confirm looks an intent up, so a J/questions that is a
# symbolic link is not read, as the drain does not read a linked J/outbox
# (journal wave 2, OUTBOX_UNREADABLE reason=symlink).
e2e_describe "job 7 in needs_info whose J/questions is a symbolic link to a folder outside the job folder holding NI-1; answer NI-1 --text in a terminal"
ps_seed
fe_enable
fe_job 7 needs_info
mkdir -p "$E2E_DIR/elsewhere/questions"
printf '{"job":"issue-7-j1","id":"NI-1","text":"Which?","round":1}\n' > "$E2E_DIR/elsewhere/questions/NI-1.json"
ln -s "$E2E_DIR/elsewhere/questions" "$PS_J/questions"
fe_person_terminal issue-7-j1 "$PS_W" answer NI-1 --text "the first"
e2e_expect_equal 5 "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=question_unknown qid=NI-1"
e2e_expect_no_out "type the job key"
e2e_expect_equal 0 "$(ps_pending_count 7)" "pending files of job 7"
fi

# ---------------------------------------------------------------- PS19
if ps_run PS19; then
_flow_test_begin "person: rebuild restores the 1b fields, the logged lists, write_seq and head_sha (PS19, R52, carry item 1)"
# ps19_log — created (queued) -> intake (row 2) -> needs_info (row 4, fields
# needs_info) -> intake (row 8a) -> prepare (row 6, fields intake) ->
# waiting_operator (row 40, fields pending_intent, held_result) -> prepare
# (row 41, fields confirmed_intent, pending_intent null, and a state field no
# 1b handler writes, merged); commands_seen and labels_set lines, two each; an
# intent_recorded line with k 3, and an outbox file with k 5 and no line.
ps19_log() {
  ps_ev "$(ps_created "$(ps_record 7 queued)")"
  ps_ev "$(ps_trans p2 sync_tick queued 2 intake)"
  ps_ev "$(ps_trans p3 judge_needs_info intake 4 needs_info | jq -c '.fields = {needs_info: {asked_at: "2026-11-16T00:10:00Z", questions: ["NI-1"], round: 1, earlier: []}}')"
  ps_ev '{"type":"commands_seen","job":"issue-7-j1","time":"2026-11-16T00:11:00Z","commands_seen":[5]}'
  ps_ev '{"type":"commands_seen","job":"issue-7-j1","time":"2026-11-16T00:12:00Z","commands_seen":[5,9]}'
  ps_ev "$(ps_trans p4 person_answer needs_info 8a intake)"
  ps_ev "$(ps_trans p5 judge_accept intake 6 prepare | jq -c '.fields = {intake: {risk: "low", surfaces: ["cli"], scope: "small"}}')"
  ps_ev '{"type":"labels_set","job":"issue-7-j1","time":"2026-11-16T00:13:00Z","labels_set":["flow:in-progress"]}'
  ps_ev '{"type":"labels_set","job":"issue-7-j1","time":"2026-11-16T00:14:00Z","labels_set":[]}'
  ps_ev '{"type":"intent_recorded","job":"issue-7-j1","time":"2026-11-16T00:15:00Z","id":"issue-7-j1-40-3","row":"40","kind":"assign_label","sha256":"'"$(printf '%064d' 0)"'"}'
  ps_ev "$(ps_trans p6 stage_succeeded prepare 40 waiting_operator | jq -c '.fields = {pending_intent: {id: "issue-7-j1-40-3", kind: "assign_label", key: ["issueAssign", "issueUpdate"]}, held_result: {event: "stage_succeeded", args: {}, channel: "launcher", caller: {pid: 1, start: "x", ancestry: [1]}, facts: {}}}')"
  ps_ev "$(ps_trans p7 person_confirm waiting_operator 41 prepare | jq -c '.fields = {confirmed_intent: "issue-7-j1-40-3", pending_intent: null, state: "merged"}')"
  mkdir -p "$PS_J/outbox"
  printf '{}\n' > "$PS_J/outbox/issue-7-j1-note-5.json"
  printf '{}\n' > "$PS_J/outbox/issue-8-j1-note-9.json"
}
ps19_fields() { ps_jq "$PS_J/job.json" '[.state, .needs_info.round, .intake.risk, .pending_intent, .confirmed_intent, (.held_result.event // null), (.commands_seen | tojson), (.labels_set | tojson), .write_seq, .head_sha] | map(tostring) | join(" ")'; }

fe_new ps19a-rebuild-fields
# Source: plan 2.2 (rebuild applies each transition line's fields after its
# handler loop; a replayed line sets held_result and confirmed_intent to null;
# commands_seen and labels_set from their last lines, LOGGED_LISTS; write_seq
# the largest k of the job's intent_recorded lines and J/outbox ids; head_sha
# from the last pushed or pr_recorded line, else null); plan B12 test plan.
# Inferred: a field no 1b handler writes (state) is not applied from a line,
# and another job's outbox file does not count.
e2e_describe "job.json '{'; ps19_log; rebuild 7 in a terminal; then a replayed line is added and rebuild runs again"
ps_seed
mkdir -p "$PS_J"
printf '{' > "$PS_J/job.json"
ps19_log
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=prepare"
e2e_expect_equal "prepare 1 low null issue-7-j1-40-3 stage_succeeded [5,9] [] 5 null" "$(ps19_fields)" "state, needs_info round, intake risk, pending_intent, confirmed_intent, held_result, commands_seen, labels_set, write_seq, head_sha"
ps_ev '{"type":"replayed","job":"issue-7-j1","time":"2026-11-16T00:20:00Z","intent":"issue-7-j1-40-3","event":"stage_succeeded","args":{},"outcome":"applied","fields":{"held_result":null,"confirmed_intent":null}}'
printf '{' > "$PS_J/job.json"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "second rebuild exit status"
e2e_expect_equal "prepare 1 low null null null [5,9] [] 5 null" "$(ps19_fields)" "after the replayed line"

fe_new ps19b-rebuild-head
# Source: R52 and carry item 1 (amendments.md:79): an unpushed commit in the
# clone leaves head_sha the pushed line's sha; a later pr_recorded line's head
# wins; never the clone's HEAD. Q11: the pushed line is written by hand.
e2e_describe "job 7 in build with a clone holding an unpushed commit; a pushed line, rebuild; then a pr_recorded line, rebuild"
ps_seed
fe_job 7 build
fe_job_clone 7
PS_WT=$(ps_jq "$PS_J/job.json" .worktree)
_fe_in_scratch git -C "$PS_WT" commit -q --allow-empty -m unpushed
PS_HEAD=$(_fe_in_scratch git -C "$PS_WT" rev-parse HEAD)
PS_A=$(printf 'a%.0s' $(seq 40)); PS_B=$(printf 'b%.0s' $(seq 40))
ps_ev "$(ps_created "$(jq -c . "$PS_J/job.json")" build)"
ps_ev '{"type":"pushed","job":"issue-7-j1","time":"2026-11-16T00:10:00Z","sha":"'"$PS_A"'","ref":"refs/heads/feature/issue-7-x-2"}'
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_equal "$PS_A" "$(ps_jq "$PS_J/job.json" .head_sha)" "head_sha is the pushed line's sha"
e2e_expect_equal different "$([ "$PS_HEAD" = "$PS_A" ] && echo same || echo different)" "the clone's HEAD is another commit"
ps_ev '{"type":"pr_recorded","job":"issue-7-j1","time":"2026-11-16T00:11:00Z","pr":12,"head":"'"$PS_B"'"}'
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal "$PS_B" "$(ps_jq "$PS_J/job.json" .head_sha)" "head_sha is the later pr_recorded line's head"

fe_new ps19c-rebuild-linked-subfolders
# Source: plan 2.2 (write_seq is the largest k of the job's intent_recorded
# lines and J/outbox item ids; stage_launches and directive from the
# directive files); journal wave 3 (a J/outbox that is a symbolic link is
# treated as not found; the drain refuses it, OUTBOX_UNREADABLE
# reason=symlink). Inferred: rebuild treats a linked J/outbox and a linked
# J/directives as absent, so write_seq is the line's k 3, stage_launches is
# empty and directive null; the k 5 item and the intake-2 directive behind
# the links do not count.
e2e_describe "job.json '{'; created -> queued -> intake (row 2); an intent_recorded line with k 3; J/outbox a symbolic link to a folder with item k 5; J/directives a symbolic link to a folder with directive intake-2; rebuild 7 in a terminal"
ps_seed
mkdir -p "$PS_J" "$E2E_DIR/elsewhere/outbox" "$E2E_DIR/elsewhere/directives"
printf '{' > "$PS_J/job.json"
ps_ev "$(ps_created "$(ps_record 7 queued)")"
ps_ev "$(ps_trans p2 sync_tick queued 2 intake)"
ps_ev '{"type":"intent_recorded","job":"issue-7-j1","time":"2026-11-16T00:15:00Z","id":"issue-7-j1-note-3","row":null,"kind":"comment","sha256":"'"$(printf '%064d' 0)"'"}'
printf '{}\n' > "$E2E_DIR/elsewhere/outbox/issue-7-j1-note-5.json"
printf '{"created_in_pass":"p2"}\n' > "$E2E_DIR/elsewhere/directives/issue-7-j1-intake-2.json"
ln -s "$E2E_DIR/elsewhere/outbox" "$PS_J/outbox"
ln -s "$E2E_DIR/elsewhere/directives" "$PS_J/directives"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_line "REBUILT job=issue-7-j1 state=intake"
e2e_expect_equal 3 "$(ps_jq "$PS_J/job.json" .write_seq)" "write_seq (the k 5 item behind the J/outbox link does not count)"
e2e_expect_equal "{} null" "$(ps_jq "$PS_J/job.json" '"\(.stage_launches | tojson) \(.directive)"')" "stage_launches and directive (the directive behind the J/directives link does not count)"

fe_new ps19d-rebuild-linked-job
# Source: status names a job folder that is a symbolic link UNREADABLE with
# next: flow-factory.sh rebuild (read_job: a symlink is unreadable), and the
# other person subcommands refuse it with job_unreadable. Inferred: rebuild
# gives that line too, before it reads the log behind the link or asks.
e2e_describe "J of issue 7 is a symbolic link to a folder holding a log (created -> queued) and job.json '{'; rebuild 7 in a terminal"
ps_seed
mkdir -p "$PS_F/jobs" "$E2E_DIR/elsewhere/issue-7"
printf '{' > "$E2E_DIR/elsewhere/issue-7/job.json"
ps_created "$(ps_record 7 queued)" > "$E2E_DIR/elsewhere/issue-7/events.jsonl"
cp "$E2E_DIR/elsewhere/issue-7/events.jsonl" "$E2E_DIR/events.before"
ln -s "$E2E_DIR/elsewhere/issue-7" "$PS_J"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 5 "$E2E_RC" "rebuild exit status"
e2e_expect_equal "FACTORY_REFUSED=job_unreadable job=issue-7" "$E2E_OUT" "the terminal shows the refusal and no prompt"
e2e_expect_equal "{" "$(cat "$E2E_DIR/elsewhere/issue-7/job.json")" "job.json behind the link"
e2e_expect_equal absent "$([ -e "$E2E_DIR/elsewhere/issue-7/job.json.bak" ] && echo present || echo absent)" "job.json.bak behind the link"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/events.before" "$E2E_DIR/elsewhere/issue-7/events.jsonl" && echo same || echo changed)" "events.jsonl behind the link"

fe_new ps19e-rebuild-linked-jobs-folder
# Source: read_job checks F/jobs with the repository directory rule before it
# reads a job (factory_dir_refused, naming the link), and job_lock refuses the
# same folder after the prompt. Inferred: rebuild checks it before it reads
# the log or asks.
e2e_describe "F/jobs is a symbolic link to a folder holding issue-7 with a log (created -> queued) and job.json '{'; rebuild 7 in a terminal"
ps_seed
mkdir -p "$E2E_DIR/elsewhere/jobs/issue-7"
printf '{' > "$E2E_DIR/elsewhere/jobs/issue-7/job.json"
ps_created "$(ps_record 7 queued)" > "$E2E_DIR/elsewhere/jobs/issue-7/events.jsonl"
[ ! -d "$PS_F/jobs" ] || rmdir "$PS_F/jobs"
ln -s "$E2E_DIR/elsewhere/jobs" "$PS_F/jobs"
fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
e2e_expect_equal 5 "$E2E_RC" "rebuild exit status"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_REFUSED=factory_dir_refused .*jobs')" "one factory_dir_refused line naming jobs"
e2e_expect_no_out "type the job key"
e2e_expect_equal absent "$([ -e "$E2E_DIR/elsewhere/jobs/issue-7/job.json.bak" ] && echo present || echo absent)" "job.json.bak behind the link"
fi

# ---------------------------------------------------------------- PS-Q1
if ps_run PSQ1; then
_flow_test_begin "person: answer <q- id> counts only for a held question of a worker stage or a parked job's blocked question (PS-Q1, decisions Q1)"
fe_new psq1-answer-worker-question
# Source: plan 1c B14 contract (a terminal or session answer to a q- id is
# accepted only when the job is in needs_human with reason question and the
# qid is in its blocked_questions, or the job is in a worker stage and the
# qid has this job's hold record; any other is refused before a pending
# event is written); T:67c (person_answer in build); design person_channels
# L40 (answer --choice from a session in any permission mode).
QA=q-20261126T100000Z-aaaaaa
QB=q-20261126T100000Z-bbbbbb
ps_seed
fe_enable
fe_job 7 build "d['vouch_at'] = '$PS_T0'; d['build_started'] = True; d['directive'] = 'issue-7-j1-build-1'"
fe_job 8 needs_human "d['vouch_at'] = '$PS_T0'; d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'; d['blocked_questions'] = ['$QB']"
# psq1_hold <n> <qid> <hold> — job n's hold record for qid (B12's layout).
psq1_hold() {
  mkdir -p "$PS_F/jobs/issue-$1/questions"
  jq -n --arg j "issue-$1-j1" --arg q "$2" --arg h "$3" '{job: $j, id: $q, text: "Which port?", stage: "build",
    directive: "\($j)-build-1", hold: $h, held_since: "2026-11-16T00:00:00Z", polls: 0, poll_bytes: 0,
    answer_event: null}' > "$PS_F/jobs/issue-$1/questions/$2.json"
}
psq1_hold 7 "$QA" held
psq1_hold 8 "$QB" parked
e2e_describe "job 7 in build holding QA (hold held, blocked_questions null): answer QA --choice 2 from a terminal, then from a default-mode session: each stores one pending person_answer"
fe_person_terminal issue-7-j1 "$PS_W" answer "$QA" --choice 2
e2e_expect_equal 0 "$E2E_RC" "terminal: exit status ($E2E_OUT)"
e2e_expect_line "RAISED person_answer job=issue-7-j1"
PS_P=$(find "$PS_J/pending" -name '*-person_answer.json' 2>/dev/null | head -n 1)
e2e_expect_equal "terminal $QA 2" "$(ps_jq "$PS_P" '"\(.channel) \(.args.qid) \(.args.choice)"')" "terminal: the pending event"
rm -f "$PS_P"
fe_session_stub s1 default "$PS_W" answer "$QA" --choice 2
e2e_expect_equal 0 "$E2E_RC" "session: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "RAISED person_answer job=issue-7-j1" "$E2E_OUT" "session: stdout"
PS_P=$(find "$PS_J/pending" -name '*-person_answer.json' 2>/dev/null | head -n 1)
e2e_expect_equal "session $QA 2" "$(ps_jq "$PS_P" '"\(.channel | split(":")[0]) \(.args.qid) \(.args.choice)"')" "session: the pending event"
rm -f "$PS_P"
fe_session_stub_end s1
e2e_describe "answer QA --choice 2 --text hi from a terminal: a worker question's answer takes no text (impl-notes \"Lead decisions after wave 9b\" item 3): a usage line, exit 2, nothing stored"
fe_person_terminal issue-7-j1 "$PS_W" answer "$QA" --choice 2 --text hi
e2e_expect_equal 2 "$E2E_RC" "--text for a q- id: exit status ($E2E_OUT)"
e2e_expect_equal 0 "$(find "$PS_J/pending" -name '*-person_answer.json' 2>/dev/null | wc -l | tr -d ' ')" "--text for a q- id: pending files of job 7"
e2e_expect_no_out "type the job key"
e2e_run_bin bin/flow-factory.sh answer "$QA" --choice 2 --text hi < /dev/null
e2e_expect_equal "2|" "$E2E_RC|$E2E_OUT" "--text for a q- id without a terminal: exit status and stdout"
e2e_expect_err "flow-factory.sh answer: --text is not taken for a worker question (q- id); give --choice only"
e2e_describe "QB is job 8's, and job 8 is in needs_human with reason attempts_exhausted although blocked_questions still lists QB: refused with the ids it waits for (none), no pending event for job 8"
PS_J8=$(jq -S . "$PS_F/jobs/issue-8/job.json")
fe_person_terminal issue-8-j1 "$PS_W" answer "$QB" --choice 1
e2e_expect_equal 3 "$E2E_RC" "stale list: exit status"
e2e_expect_line "ANSWER_REFUSED=question_not_waiting job=issue-8-j1 qid=$QB state=needs_human waiting=none"
e2e_expect_equal 0 "$(ps_pending_count 8)" "stale list: pending files of job 8"
e2e_expect_no_out "type the job key"
e2e_expect_equal "$PS_J8" "$(jq -S . "$PS_F/jobs/issue-8/job.json")" "stale list: job 8's job.json unchanged"
e2e_describe "job 8 parked with reason question and blocked_questions [QB]: the answer is stored; then the same with blocked_questions [] is refused"
fe_job 8 needs_human "d['vouch_at'] = '$PS_T0'; d['reason'] = 'question'; d['blocked_stage'] = 'build'; d['blocked_questions'] = ['$QB']"
fe_person_terminal issue-8-j1 "$PS_W" answer "$QB" --choice 1
e2e_expect_equal 0 "$E2E_RC" "parked: exit status ($E2E_OUT)"
e2e_expect_line "RAISED person_answer job=issue-8-j1"
e2e_expect_equal 1 "$(ps_pending_count 8)" "parked: pending files of job 8"
find "$PS_F/jobs/issue-8/pending" -name '*.json' -delete
fe_job 8 needs_human "d['vouch_at'] = '$PS_T0'; d['reason'] = 'question'; d['blocked_stage'] = 'build'; d['blocked_questions'] = []"
fe_person_terminal issue-8-j1 "$PS_W" answer "$QB" --choice 1
e2e_expect_equal 3 "$E2E_RC" "not blocked: exit status"
e2e_expect_line "ANSWER_REFUSED=question_not_waiting job=issue-8-j1 qid=$QB state=needs_human waiting=none"
e2e_expect_equal 0 "$(ps_pending_count 8)" "not blocked: pending files of job 8"
fi

# ---------------------------------------------------------------- PS-NUTF1
if ps_run PS-NUTF1; then
_flow_test_begin "status: a job parked by a committed name that is not valid UTF-8 shows CHECKOUT_UNWRITABLE, its name cleaned in both forms (PS-NUTF1)"
fe_new ps-nutf1-checkout-unwritable
# Source: plan W4-3 (status prints CHECKOUT_UNWRITABLE job=<key> path=<name>
# from the clone_config_changed event's checkout_unwritable field, as it
# prints NESTED_REPOSITORY from nested_repository); W2-5's cleaning rule
# (flow-factory.md "A committed name the file system cannot write": a control
# character other than tab as \xNN). The event here holds a raw ESC, as an
# event written by hand or by an older engine could, so the status line's
# own cleaning is what the check reads; --json's status_lines carry the same
# cleaned text, since json.dumps would keep the ESC as a character.
e2e_describe "job 13 parked protected by row 43p after a clone_config_changed event whose checkout_unwritable holds bad<ESC>[2K<U+FFFD>.txt; status, then status --json"
ps_seed
fe_job 13 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-13-j1","time":"2026-11-16T00:20:00Z","pass":"p4","checkout_unwritable":"bad\u001b[2K\ufffd.txt"}' 13
ps_ev "$(ps_trans p4 launch_due build 43p needs_human '[]' '[]' 13)" 13
PS_FFFD=$(printf '\357\277\275')
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "CHECKOUT_UNWRITABLE job=issue-13-j1 path=bad\\x1b[2K${PS_FFFD}.txt"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status ($E2E_ERR)"
printf '%s' "$E2E_OUT" > "$E2E_DIR/status.json"
e2e_expect_equal "CHECKOUT_UNWRITABLE job=issue-13-j1 path=bad\\x1b[2K${PS_FFFD}.txt" \
  "$(ps_jq "$E2E_DIR/status.json" '.status_lines[] | select(startswith("CHECKOUT_UNWRITABLE "))')" "--json status_lines: the CHECKOUT_UNWRITABLE line"
fi

# ---------------------------------------------------------------- PS-NUTF2
if ps_run PS-NUTF2; then
_flow_test_begin "status --json: the other clone lines (NESTED_REPOSITORY, GIT_FAILED) are cleaned as the text form cleans them (PS-NUTF2)"
fe_new ps-nutf2-clone-lines-json
# Source: the text form prints every status line through _show (the rule
# status --intent uses: a control character other than tab as \xNN), and
# --json's status_lines are the same lines for a program to print; a program
# that parses the JSON gets back the raw ESC that json.dumps escaped. Every
# clone line carries text read from a worker's clone, so each is checked.
e2e_describe "job 13 with a clone_config_changed event whose nested_repository holds sub<ESC>[2Kx, job 14 with one whose git_failed holds a message with an ESC; status, then status --json"
ps_seed
fe_job 13 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
fe_job 14 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'build'"
ps_ev '{"type":"clone_config_changed","job":"issue-13-j1","time":"2026-11-16T00:20:00Z","pass":"p4","nested_repository":"sub\u001b[2Kx"}' 13
ps_ev "$(ps_trans p4 launch_due build 43p needs_human '[]' '[]' 13)" 13
ps_ev '{"type":"clone_config_changed","job":"issue-14-j1","time":"2026-11-16T00:20:00Z","pass":"p4","git_failed":"git ls-files exited 1: bad\u001b[2Kname"}' 14
ps_ev "$(ps_trans p4 launch_due build 43p needs_human '[]' '[]' 14)" 14
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "NESTED_REPOSITORY job=issue-13-j1 path=sub\\x1b[2Kx"
e2e_expect_line "GIT_FAILED job=issue-14-j1 git ls-files exited 1: bad\\x1b[2Kname"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status ($E2E_ERR)"
printf '%s' "$E2E_OUT" > "$E2E_DIR/status.json"
e2e_expect_equal "NESTED_REPOSITORY job=issue-13-j1 path=sub\\x1b[2Kx" \
  "$(ps_jq "$E2E_DIR/status.json" '.status_lines[] | select(startswith("NESTED_REPOSITORY "))')" "--json status_lines: the NESTED_REPOSITORY line"
e2e_expect_equal "GIT_FAILED job=issue-14-j1 git ls-files exited 1: bad\\x1b[2Kname" \
  "$(ps_jq "$E2E_DIR/status.json" '.status_lines[] | select(startswith("GIT_FAILED "))')" "--json status_lines: the GIT_FAILED line"
fi

# ---------------------------------------------------------------- PS-MT
# ps_mt_seed <scenario> <description> — fe_new, ps_seed and a user settings
# file (fe_enable), so the trust block finds one; sets PS_INSTALL (the plugin
# root of the flow-factory.sh run, as a physical path).
ps_mt_seed() {
  fe_new "$1"
  e2e_describe "$2"
  ps_seed
  fe_enable
  PS_INSTALL=$(cd "$E2E_ACTIVE_PLUGIN" && pwd -P)
}
# ps_mt_project <json list> — the main checkout's .claude/settings.flow.json
# naming that list as merge.markerTrust.allowedAssociations.
ps_mt_project() {
  mkdir -p "$E2E_REPO/.claude"
  jq -nc --argjson l "$1" '{merge: {markerTrust: {allowedAssociations: $l}}}' > "$E2E_REPO/.claude/settings.flow.json"
  printf 'main checkout .claude/settings.flow.json: markerTrust %s\n' "$1" | _e2e_art
}
# ps_mt_status_lines <label> — status --json's status_lines, one per line.
ps_mt_json_lines() {
  printf '%s' "$E2E_OUT" > "$E2E_DIR/status-$1.json"
  jq -r '.status_lines[]' "$E2E_DIR/status-$1.json" 2>/dev/null
}

if ps_run PS-MT1; then
_flow_test_begin "person: status prints the engine's trust lookup and its own, from the main checkout, with no network call (PS-MT1)"
# Source: plan W5-2 PS-MT1; design-step F-15 ("TRUST by=engine none" when
# the engine has made no lookup; status runs trust_list itself in the main
# checkout, from its own install, local files only; never from the job
# clone); merge.md:285-286 and :307 (the project file is read before the
# user file, so it is the source; the block names it as
# cascade-resolve.sh --project-settings-path prints it, relative at the
# repository top, bin/cascade-resolve.sh:51-53, merge.md:306); spec.md "No
# network call added".
ps_mt_seed ps-mt1-trust-lines "a user settings file, a project .claude/settings.flow.json listing [OWNER, MEMBER], job 7 in review whose clone holds a settings file listing [NONE], no F/trust-resolved.json -> TRUST by=engine none, TRUST by=status naming the install, the user file and the project file with [OWNER, MEMBER], no differs warning, no gh call but --version"
ps_mt_project '["OWNER","MEMBER"]'
fe_job 7 review
fe_job_clone 7
PS_C=$(ps_jq "$PS_J/job.json" .worktree)
mkdir -p "$PS_C/.claude"
printf '%s\n' '{"merge":{"markerTrust":{"allowedAssociations":["NONE"]}},"flow":{"factory":{"enabled":true}}}' > "$PS_C/.claude/settings.flow.json"
printf '%s\n' '{"merge":{"markerTrust":{"allowedAssociations":["NONE"]}}}' > "$PS_C/.claude/settings.flow.local.json"
: > "$E2E_BIN/fe-gh-calls.log"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "TRUST by=engine none"
e2e_expect_line "TRUST by=status install=$PS_INSTALL user_settings=$E2E_HOME/.claude/settings.flow.json source=.claude/settings.flow.json list=[\"OWNER\",\"MEMBER\"]"
e2e_expect_no_out "marker_trust_differs"
e2e_expect_no_out "marker_trust_unavailable"
e2e_expect_no_out "NONE"
# The staleness lines already run gh --version (a local call); nothing else.
e2e_expect_equal "" "$(/usr/bin/grep -v '^--version$' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)" "gh calls other than --version"
fi

if ps_run PS-MT2; then
_flow_test_begin "person: merge's high-risk warning in the default and --json outputs only (PS-MT2)"
# Source: plan W5-2 PS-MT2; design-step F-15 ("prints merge's high-risk
# line as WARN marker_trust_high_risk source=<path> values=[...] in its
# default and --json outputs, not in --brief or --jobs-only"); merge.md:351-356
# (the warning when the list came from a source and holds NONE; the source
# as PS-MT1 names it).
ps_mt_seed ps-mt2-high-risk "a project file listing [OWNER, NONE], job 7 in review; status, --json, --brief, --json --jobs-only"
ps_mt_project '["OWNER","NONE"]'
fe_job 7 review
PS_HR="WARN marker_trust_high_risk source=.claude/settings.flow.json values=[NONE]"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "$PS_HR"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(ps_mt_json_lines json | /usr/bin/grep -cxF "$PS_HR")" "--json status_lines: the high-risk line"
e2e_run_bin bin/flow-factory.sh status --brief
e2e_expect_equal 0 "$E2E_RC" "--brief exit status ($E2E_ERR)"
e2e_expect_equal "JOB issue-7-j1 state=review attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "--brief stdout"
e2e_run_bin bin/flow-factory.sh status --json --jobs-only
e2e_expect_equal 0 "$E2E_RC" "--jobs-only exit status ($E2E_ERR)"
e2e_expect_no_out "marker_trust"
e2e_expect_no_out "TRUST"
fi

if ps_run PS-MT3; then
_flow_test_begin "person: status names the engine marker's association and warns when it is off the list (PS-MT3)"
# Source: plan W5-2 PS-MT3; design-step F-15 ("The engine's own
# association": TRUST_ENGINE from the latest marker_posted line of any job,
# WARN marker_trust_engine_untrusted when it is not on the resolved list);
# merge.md:283 (the default list OWNER, MEMBER, COLLABORATOR). Inferred: the
# latest line is the one with the latest time, over every job.
ps_mt_seed ps-mt3-engine-association "no markerTrust anywhere (the default list); job 8 in merged with a marker_posted line at 00:10 whose author_association is OWNER; job 7 in ready with one at 00:20 whose author_association is CONTRIBUTOR"
fe_job 7 ready
fe_job 8 merged
ps_ev '{"type":"marker_posted","job":"issue-8-j1","time":"2026-11-16T00:10:00Z","pass":"p3","kind":"review","stage":"review","round":0,"directive":"issue-8-j1-review-1","intent":"issue-8-j1-27-1","id":301,"author_association":"OWNER"}' 8
ps_ev '{"type":"marker_posted","job":"issue-7-j1","time":"2026-11-16T00:20:00Z","pass":"p4","kind":"resolution","stage":"review","round":0,"directive":"issue-7-j1-review-1","intent":"issue-7-j1-27-2","id":402,"author_association":"CONTRIBUTOR"}'
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "TRUST_ENGINE association=CONTRIBUTOR job=issue-7-j1"
e2e_expect_line "WARN marker_trust_engine_untrusted association=CONTRIBUTOR"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | /usr/bin/grep -c '^TRUST_ENGINE ')" "TRUST_ENGINE lines"
fi

if ps_run PS-MT4; then
_flow_test_begin "person: a trust block that cannot run is a warning, and the rest of status prints (PS-MT4)"
# Source: plan W5-2 PS-MT4; design-step F-15 (trust_list refuses
# trust_block_unreadable when the END marker is absent; status prints
# WARN marker_trust_unavailable why=<why>).
ps_mt_seed ps-mt4-trust-unavailable "status run from a plugin copy whose merge.md has no # MARKERTRUST_GATE_END; job 7 in review"
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
ps_w
fe_job 7 review
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_out "WARN marker_trust_unavailable why=trust_block_unreadable"
e2e_expect_line "TRUST by=engine none"
e2e_expect_line "JOB issue-7-j1 state=review attempt=0 reason=- paused_reason=- slot=no"
e2e_expect_no_out "TRUST by=status"
e2e_expect_err_lacks "Traceback"
fi

if ps_run PS-MT5; then
_flow_test_begin "person: MARKER_READ_FAILED for a ready job whose read line since its last move into ready failed (PS-MT5)"
# Source: plan W5-2 PS-MT5; design-step F-16 (the line while the job is in
# ready and its latest marker read line, counted after its last transition
# into ready, is marker_read_failed; since is that line's, the first
# failure's); next's own line form (MARKER_READ_FAILED job= since= why=).
ps_mt_seed ps-mt5-read-state "job 7 ready: marker_read_failed since t1, then an unrelated line; job 8 ready: failed then marker_read_ok; job 9 cancelled and job 10 needs_human, each with marker_read_failed latest; job 11 ready: failed since t1, ready -> rework, back into ready, no read line since; job 12 as job 11 and then marker_read_failed since t3"
PS_T1="2026-11-16T00:01:00Z"
PS_T3="2026-11-16T00:03:00Z"
ps_mrf() { jq -nc --arg j "issue-$1-j1" --arg s "$2" --arg w "$3" '{type: "marker_read_failed", job: $j, time: $s, pass: "p2", why: $w, since: $s}'; }
ps_back() {
  ps_ev "$(ps_trans p3 person_feedback ready 45 rework '[]' '[]' "$1" | jq -c '.time = "2026-11-16T00:02:00Z"')" "$1"
  ps_ev "$(ps_trans p4 stage_succeeded rework 37 ready '[]' '[]' "$1" | jq -c '.time = "2026-11-16T00:02:30Z"')" "$1"
}
fe_job 7 ready
ps_ev "$(ps_mrf 7 "$PS_T1" list_failed)" 7
ps_ev '{"type":"charge","job":"issue-7-j1","time":"2026-11-16T00:05:00Z","pass":"p5","directive":"issue-7-j1-review-1","stage":"review","session_id":null,"charged_usd":0.1,"basis":"first_total","total_cost_usd":0.1,"since_last_usd":null,"dearest_turn_usd":0.1}' 7
fe_job 8 ready
ps_ev "$(ps_mrf 8 "$PS_T1" list_failed)" 8
ps_ev '{"type":"marker_read_ok","job":"issue-8-j1","time":"2026-11-16T00:04:00Z","pass":"p4"}' 8
fe_job 9 cancelled
ps_ev "$(ps_mrf 9 "$PS_T1" list_failed)" 9
fe_job 10 needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'sync'"
ps_ev "$(ps_mrf 10 "$PS_T1" list_failed)" 10
fe_job 11 ready
ps_ev "$(ps_mrf 11 "$PS_T1" list_failed)" 11
ps_back 11
fe_job 12 ready
ps_ev "$(ps_mrf 12 "$PS_T1" list_failed)" 12
ps_back 12
ps_ev "$(ps_mrf 12 "$PS_T3" trust_block_unreadable)" 12
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "MARKER_READ_FAILED job=issue-7-j1 since=$PS_T1 why=list_failed"
e2e_expect_line "MARKER_READ_FAILED job=issue-12-j1 since=$PS_T3 why=trust_block_unreadable"
e2e_expect_equal 2 "$(printf '%s\n' "$E2E_OUT" | /usr/bin/grep -c '^MARKER_READ_FAILED ')" "MARKER_READ_FAILED lines (jobs 8, 9, 10 and 11 have none)"
e2e_run_bin bin/flow-factory.sh status --json
e2e_expect_equal 0 "$E2E_RC" "--json exit status ($E2E_ERR)"
e2e_expect_equal 2 "$(ps_mt_json_lines json | /usr/bin/grep -c '^MARKER_READ_FAILED ')" "--json status_lines: MARKER_READ_FAILED lines"
fi

if ps_run PS-MT6; then
_flow_test_begin "person: a job parked by a foreign_markers line shows its markers and the two exits (PS-MT6)"
# Source: plan W5-2 PS-MT6 and W5-1 (the foreign_markers line's exact form,
# written before the transition into needs_human); design-step F-16 (status
# names the markers, id, login, association and reason, and the exits: row
# 44r, person_retry, and row 45, person_feedback). Inferred: a null login or
# association is printed none, as the TRUST line prints a None value, and a
# null kind (it agrees) prints nothing; the line forms are this task's.
ps_mt_seed ps-mt6-foreign "job 7 parked by row 31b with a foreign review marker (501, alice, MEMBER) and an agreeing resolution; job 8 parked by row 38 with a missing resolution marker (700, no login, no association) and an agreeing review"
fe_job 7 needs_human "d['reason'] = 'marker_disagreement'; d['blocked_stage'] = 'sync'; d['pr'] = 12"
ps_ev '{"type":"foreign_markers","job":"issue-7-j1","time":"2026-11-16T00:10:00Z","pass":"p3","review":{"id":501,"login":"alice","association":"MEMBER","reason":"foreign"},"resolution":null}' 7
ps_ev "$(ps_trans p3 stage_succeeded sync 31b needs_human '["reason marker_disagreement","list the foreign markers"]' '[]' 7)" 7
fe_job 8 needs_human "d['reason'] = 'marker_disagreement'; d['blocked_stage'] = 'sync'; d['pr'] = 13"
ps_ev '{"type":"foreign_markers","job":"issue-8-j1","time":"2026-11-16T00:10:00Z","pass":"p3","review":null,"resolution":{"id":700,"login":null,"association":null,"reason":"missing"}}' 8
ps_ev "$(ps_trans p3 github_change ready 38 needs_human '["reason marker_disagreement"]' '[]' 8)" 8
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "FOREIGN_MARKER job=issue-7-j1 kind=review id=501 login=alice association=MEMBER reason=foreign"
e2e_expect_line "FOREIGN_MARKER job=issue-8-j1 kind=resolution id=700 login=none association=none reason=missing"
e2e_expect_equal 2 "$(printf '%s\n' "$E2E_OUT" | /usr/bin/grep -c '^FOREIGN_MARKER ')" "FOREIGN_MARKER lines (none for a kind that agrees)"
for PS_K in issue-7-j1 issue-8-j1; do
  e2e_expect_line "FOREIGN_MARKERS_NEXT job=$PS_K next: delete or edit the foreign marker on GitHub, then flow-factory.sh retry $PS_K (row 44r); or flow-factory.sh feedback $PS_K <text> (row 45)"
done
fi

if ps_run PS-MT10; then
_flow_test_begin "person: merge's default case (no install, no source) is an answer printed none, not a warning (PS-MT10)"
# Source: plan W5-2 PS-MT10; design-step F-15 (merge's default case is an
# answer: list ["OWNER","MEMBER","COLLABORATOR"] with source and install
# None; merge.md:294 skips a plugin copy inside the repository); W4-1's
# file form {install, user_settings, source, list, changed_at}.
ps_mt_seed ps-mt10-default "status run from a plugin copy inside the main checkout, no cache install under the scratch HOME, F/trust-resolved.json with install, user_settings and source null and the default list"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_REPO/vendored-flow" || _e2e_result fail "copy the plugin into the main checkout"
E2E_ACTIVE_PLUGIN="$E2E_REPO/vendored-flow"
ps_w
printf '%s\n' '{"changed_at": "2026-11-16T00:00:00Z", "install": null, "list": ["OWNER", "MEMBER", "COLLABORATOR"], "source": null, "user_settings": null}' > "$PS_F/trust-resolved.json"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'TRUST by=engine install=none user_settings=none source=none list=["OWNER","MEMBER","COLLABORATOR"] changed_at=2026-11-16T00:00:00Z'
e2e_expect_line 'TRUST by=status install=none user_settings=none source=none list=["OWNER","MEMBER","COLLABORATOR"]'
e2e_expect_no_out "marker_trust_unavailable"
e2e_expect_no_out "marker_trust_differs"
fi

if ps_run PS-MT9; then
_flow_test_begin "person: status prints the engine's recorded lookup beside its own, and warns when they differ (PS-MT9)"
# Source: plan W5-2 PS-MT9; design-step F-15 (status cannot stand in for the
# engine: the runner keeps the environment of the shell that started it, so
# a later status can resolve another user file; TRUST by=engine is
# F/trust-resolved.json, which a next pass writes; WARN marker_trust_differs
# when the install, the user file or the list differ).
fe_new ps-mt9-differs
e2e_describe "job 7 in ready with PR 12 under the ready-sync setup (the pass's sync resolves the trust list); one next pass with FLOW_USER_SETTINGS naming file A; status with it naming file B, then with it naming A"
e2e_repo main
mkdir -p "$E2E_REPO/.claude"
printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
_fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' || _e2e_result fail "the base commit"
PS_F=$(fe_factory_dir)
PS_J="$PS_F/jobs/issue-7"
ps_w
mkdir -p "$PS_F" && printf '*\n' > "$PS_F/.gitignore"
fe_origin_local
fe_record
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_gh --version 'gh version 2.101.0 (2026-09-15)'
fe_enable
fe_job 7 ready "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['build_started'] = True; d['pr'] = 12"
fe_job_clone 7
PS_C=$(ps_jq "$PS_J/job.json" .worktree)
PS_H=$(_fe_in_scratch git -C "$PS_C" rev-parse HEAD)
fe_mask_text "$PS_H" "<H>"
jq --arg h "$PS_H" '.head_sha = $h' "$PS_J/job.json" > "$PS_J/job.json.t" && mv "$PS_J/job.json.t" "$PS_J/job.json"
fe_ready_sync 7 12 "$PS_H" pair
printf '%s\n' '{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}' > "$PS_F/state.json"
printf '%s\n' '{"unbuilt": {"*": {"ready_mark_missing": false, "trusted_changes_requested": false, "automerge_enabled": false}}}' > "$E2E_DIR/seam.json"
mkdir -p "$E2E_DIR/a" "$E2E_DIR/b"
cp "$E2E_HOME/.claude/settings.flow.json" "$E2E_DIR/a/user.json"
cp "$E2E_HOME/.claude/settings.flow.json" "$E2E_DIR/b/user.json"
PS_A="$(cd "$E2E_DIR/a" && pwd -P)/user.json"
PS_B="$(cd "$E2E_DIR/b" && pwd -P)/user.json"
_fe_py_cmd fe_e "$E2E_DIR/seam.json" next --executor headless
printf 'engine pass: FLOW_USER_SETTINGS=%s %s\n' "$PS_A" "${FE_CMD[*]:2}" | _e2e_art
_e2e_exec env FLOW_USER_SETTINGS="$PS_A" "${FE_CMD[@]}"
e2e_expect_equal 0 "$E2E_RC" "the next pass's exit status ($E2E_ERR)"
e2e_expect_equal "$PS_A" "$(ps_jq "$PS_F/trust-resolved.json" .user_settings)" "trust-resolved.json's user file"
PS_INSTALL=$(cd "$E2E_ACTIVE_PLUGIN" && pwd -P)
e2e_run_bin FLOW_USER_SETTINGS="$PS_B" bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status with B: exit status ($E2E_ERR)"
e2e_expect_out "TRUST by=engine install=$PS_INSTALL user_settings=$PS_A source="
e2e_expect_out "TRUST by=status install=$PS_INSTALL user_settings=$PS_B source="
e2e_expect_line "WARN marker_trust_differs"
e2e_run_bin FLOW_USER_SETTINGS="$PS_A" bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status with A: exit status ($E2E_ERR)"
e2e_expect_out "TRUST by=status install=$PS_INSTALL user_settings=$PS_A source="
e2e_expect_no_out "marker_trust_differs"
fi

# ---------------------------------------------------------------- PS-MT engine
# The scenarios whose lines the engine itself writes (#359 plan W6-2): a job
# the engine moves through stored results, as the markers file's MK-W1,
# MK-H1 and MK-S2 do. The helpers are the markers file's mk_eng, mk_stored,
# mk_confirm and mk_drive, cut to what these scenarios use.

# ps_eng <scenario> <description> <state> [job edits] — a main checkout with
# a base commit and a gate command, F, a bare origin, the probe record, a
# world for flow-e2e/scratch, issue 7, the factory enabled with a sync on
# every pass, and job 7 in <state> (vouched, intake risk low, spec risk
# normal, round 1, build_started, pr 12, head_sha H, then the edits) with
# its clone one commit (b.txt) ahead of B; PR 12 open at H. Sets PS_F, PS_J,
# PS_W, PS_C, PS_H and PS_FIX (an empty seam).
ps_eng() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "ps_eng: the base commit"
  PS_F=$(fe_factory_dir)
  PS_J="$PS_F/jobs/issue-7"
  ps_w
  mkdir -p "$PS_F" && printf '*\n' > "$PS_F/.gitignore"
  fe_origin_local
  fe_record
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_enable
  ps_user '.flow.factory.syncIntervalSeconds = 0'
  fe_job 7 "$3" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['build_started'] = True; d['pr'] = 12
${4:-}"
  fe_job_clone 7
  PS_C=$(jq -r .worktree "$PS_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$PS_C" \
    || _e2e_result fail "ps_eng: the clone's commit"
  PS_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  PS_H=$(_fe_in_scratch git -C "$PS_C" rev-parse HEAD)
  fe_mask_text "$PS_B" "<B>"
  fe_mask_text "$PS_H" "<H>"
  ps_job ".head_sha = \"$PS_H\""
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
  _fe_world "PR 12's head is H" --arg h "$PS_H" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
  printf '%s\n' '{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}' > "$PS_F/state.json"
  printf '%s\n' '{}' > "$E2E_DIR/seam.json"
  PS_FIX="$E2E_DIR/seam.json"
  PS_WALK=""; PS_CONFIRMS=0
  export PS_H PS_B
}
# ps_job <jq expression> — edit job 7's job.json.
ps_job() { jq "$1" "$PS_J/job.json" > "$PS_J/job.json.t" && mv "$PS_J/job.json.t" "$PS_J/job.json"; }
# ps_seam <jq expression> — edit the scenario's seam fixture.
ps_seam() { jq -c "$1" "$PS_FIX" > "$PS_FIX.t" && mv "$PS_FIX.t" "$PS_FIX"; }
# ps_next — one headless next pass through E.
ps_next() { fe_e "$PS_FIX" next --executor headless; }
# ps_user <jq expression> — apply it to the scratch user settings file.
ps_user() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}
# ps_stored <directive id> [digits] — the directive as the job's current
# one, its stage_succeeded result at the clone's HEAD as the launcher writes
# it, the lease a finished launcher leaves, and the stored stage_succeeded
# event as <digits, default 1>-stage_succeeded.json (mk_stored's form).
ps_stored() {
  local did="$1" dead head
  fe_directive "$did" "d['started_at'] = '2026-11-16T00:00:00Z'"
  ps_job ".directive = \"$did\" | .holds_slot = true | .slot = 0"
  mkdir -p "$PS_J/results" "$PS_J/pending"
  head=$(_fe_in_scratch git -C "$PS_C" rev-parse HEAD)
  jq -n --arg d "$did" --arg h "$head" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h}' \
    > "$PS_J/results/$did.json"
  dead=$(_fe_in_scratch sh -c 'echo $$')
  jq -n --arg d "$did" --argjson p "$dead" '{directive: $d, kind: "worker", host: "h", launcher_pid: $p,
    launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
    heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
    > "$PS_J/directives/$did.lease.json"
  jq -n --arg d "$did" '{event: "stage_succeeded", args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$PS_J/pending/$(printf '%020d' "${2:-1}")-stage_succeeded.json"
}
# ps_confirm — a stored person_confirm naming job.pending_intent.id, as the
# person subcommand stores it.
PS_SEQ=20
ps_confirm() {
  local i
  i=$(jq -r .pending_intent.id "$PS_J/job.json")
  PS_SEQ=$((PS_SEQ + 1))
  PS_CONFIRMS=$((PS_CONFIRMS + 1))
  jq -n --arg i "$i" '{event: "person_confirm", args: {intent: $i}, channel: "terminal",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
    facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' \
    > "$PS_J/pending/$(printf '%020d' "$PS_SEQ")-person_confirm.json"
}
# ps_drive <passes> — up to <passes> next passes; before each, a job parked
# in waiting_operator on an intent other than a push is confirmed (row 41e
# or 41k releases a held push); it stops after a pass that leaves the job
# out of waiting_operator. PS_WALK gains "<state>:<pending intent kind>".
ps_drive() {
  local max="$1" i=0 st k
  while [ "$i" -lt "$max" ]; do
    st=$(jq -r .state "$PS_J/job.json")
    k=$(jq -r '.pending_intent.kind // "none"' "$PS_J/job.json")
    if [ "$i" -gt 0 ] && [ "$st" != waiting_operator ]; then break; fi
    if [ "$st" = waiting_operator ] && [ "$k" != push ]; then ps_confirm; fi
    ps_next
    i=$((i + 1))
    PS_WALK="$PS_WALK $(jq -r '"\(.state):\(.pending_intent.kind // "none")"' "$PS_J/job.json")"
  done
}
# ps_rebuild — rebuild 7 from a person's terminal (PS1's method).
ps_rebuild() {
  fe_person_terminal issue-7-j1 "$PS_W" rebuild 7
  e2e_expect_equal 0 "$E2E_RC" "rebuild's exit status"
  e2e_expect_out "REBUILT job=issue-7-j1"
}
# ps_mtime <file> — its modification time in nanoseconds.
ps_mtime() { "$(fe_python)" -I -c 'import os, sys; print(os.stat(sys.argv[1]).st_mtime_ns)' "$1"; }

# The Python the engine scenarios read the job and the world with, and the
# stored review result MK-W1 builds: rows(), ev(type), job(), ledger(k),
# eng(field) the engine login's items of PR 12, and review_result(did,
# cycle) (the gate record at H and route.env of the job's round, the
# stage-start head H, and the engine copies of the review's two out files
# made by the launcher's own check_review_out).
read -r -d '' PS_ENG <<'PY' || true
import sys
sys.dont_write_bytecode = True
import json, os
import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_categories as fcat
P = jobs.resolve()
J = jobs.job_dir(P, 7)
H = os.environ['PS_H']
B = os.environ['PS_B']
def lines():
    path = os.path.join(J, 'events.jsonl')
    if not os.path.exists(path):
        return []
    return [json.loads(x) for x in open(path, encoding='utf-8').read().splitlines() if x.strip()]
def ev(t):
    return [d for d in lines() if d.get('type') == t]
def rows():
    return ' '.join(d.get('row') for d in lines() if d.get('type') == 'transition'
                    and not str(d.get('row')).startswith('66')) or 'none'
def job():
    return json.load(open(os.path.join(J, 'job.json'), encoding='utf-8'))
def ledger(rnd):
    path = os.path.join(J, 'round-%d' % rnd, 'ledger.json')
    return json.load(open(path, encoding='utf-8')) if os.path.exists(path) else []
def eng(field):
    w = json.load(open(os.environ['FE_WORLD'], encoding='utf-8'))
    return [x for x in (w.get(field) or {}).get('12', []) if (x.get('author') or {}).get('login') == 'flow-e2e-engine']
def review_result(did='issue-7-j1-review-1', cycle=1):
    import _flow_factory_launch as flaunch
    rnd = job()['round']
    d = os.path.join(J, 'round-%d' % rnd)
    os.makedirs(d, exist_ok=True)
    rec = {'head_sha': H, 'base_sha': B, 'merge_base': B, 'gate_def_ref': 'refs/remotes/origin/main@%s none' % B,
           'interpreter': '/usr/bin/python3', 'commands': [], 'advisory_checks': [], 'protected_violations': [],
           'goal_status': None, 'goal_hash_ok': None,
           'diff_risk': {'level': 'normal', 'high': False, 'reason': None, 'files': ['b.txt']},
           'timeout_seconds': None, 'round': rnd, 'ran_at': '2026-11-16T00:00:00Z', 'reused_from': None,
           'definition_sha256': '0' * 64, 'result': 'pass',
           'categories': [{'name': n, 'hit': False, 'paths': [], 'detail': ''} for n in fcat.NAMES],
           'categories_sha256': '0' * 64}
    with open(os.path.join(d, 'gate-%s.json' % H), 'w', encoding='utf-8') as fh:
        json.dump(rec, fh)
    r = {'risk': 'low', 'surfaces': [], 'categories': [], 'models': {a: 'sonnet' for a in fcat.AGENTS},
         'security_runs': 1, 'integration': False, 'critic': False, 'head': H, 'basis': 'gate_record'}
    with open(os.path.join(d, 'route.env'), 'w', encoding='utf-8') as fh:
        fh.write(fcat.route_env_text(r))
    with open(os.path.join(J, 'stage-start-head'), 'w', encoding='utf-8') as fh:
        json.dump({'stage': 'review', 'head': H, 'exclude': []}, fh)
    os.makedirs(os.path.join(J, 'in-copies'), exist_ok=True)
    with open(os.path.join(J, 'in-copies', 'review-context.env'), 'w', encoding='utf-8') as fh:
        fh.write('MARKER_CYCLE=%d\nRESOLUTION_CYCLE=%d\n' % (cycle, cycle))
    out = os.path.join(job()['io_dir'], 'out')
    os.makedirs(out, exist_ok=True)
    files = {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:%d FINDINGS:[] -->\n' % cycle,
             'resolution-marker.md': 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:%d RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' % cycle}
    for name, text in files.items():
        with open(os.path.join(out, name), 'w', encoding='utf-8') as fh:
            fh.write(text)
    flaunch.check_review_out(P, job(), did)
    print('copies made %s' % ' '.join(sorted(os.listdir(os.path.join(J, 'review', did)))))
PY
ps_epy() { fe_py "$PS_ENG
$1"; }

if ps_run PS-MT7; then
_flow_test_begin "person: rebuild rewrites each missing ledger file byte for byte from the engine's marker_posted lines (PS-MT7)"
# Source: plan W6-2 PS-MT7; design-step F-13 (J/round-<k>/ledger.json, one
# file per round, k the round of the stage that produced the result; each
# post appends marker_posted with every ledger field plus
# author_association; rebuild rewrites missing ledger files from those
# lines, byte for byte the file the engine wrote; a release from a hold is
# recorded by the same helper) and F-17 (row 41's release); T rows 27, 40,
# 41, 41e. The expected bytes are the files the engine wrote, saved before
# the delete, never rebuild's output.
ps_eng ps-mt7-rounds "job 7 in review, round 0; a stored clean review at H -> row 27 posts a review and a resolution marker (J/round-0/ledger.json); job 7 put back in review in round 1 and a second stored clean review -> row 27 posts a second pair (J/round-1/ledger.json); both files saved and deleted; rebuild 7 -> each file byte-equal to its saved copy; then round 0's file deleted alone and round 1's file set to an old time; rebuild 7 -> round 0's file byte-equal again, round 1's file keeps its bytes and its modification time" review "d['round'] = 0"
ps_epy "review_result()"
e2e_expect_line "copies made resolution-marker.md review-body.md"
ps_stored issue-7-j1-review-1
ps_next
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status ($E2E_ERR)"
ps_job '.state = "review" | .round = 1'
ps_epy "review_result(did='issue-7-j1-review-2', cycle=2)"
e2e_expect_line "copies made resolution-marker.md review-body.md"
ps_stored issue-7-j1-review-2 2
ps_next
e2e_expect_equal 0 "$E2E_RC" "pass 2's exit status ($E2E_ERR)"
ps_epy "print('rows', rows(), job()['state'])
print('ledgers', [(e['kind'], e['round']) for e in ledger(0)], [(e['kind'], e['round']) for e in ledger(1)])
print('posted', [(d['kind'], d['round'], d['author_association']) for d in ev('marker_posted')])
print('world', len(eng('reviews')), len(eng('comments')))"
e2e_expect_line "rows 27 27 sync"
e2e_expect_line "ledgers [('review', 0), ('resolution', 0)] [('review', 1), ('resolution', 1)]"
e2e_expect_line "posted [('review', 0, 'OWNER'), ('resolution', 0, 'OWNER'), ('review', 1, 'OWNER'), ('resolution', 1, 'OWNER')]"
e2e_expect_line "world 2 2"
cp "$PS_J/round-0/ledger.json" "$E2E_DIR/saved-round-0.json"
cp "$PS_J/round-1/ledger.json" "$E2E_DIR/saved-round-1.json"
printf 'saved round-0 ledger sha256 %s, round-1 %s\n' "$(_e2e_sha256 "$E2E_DIR/saved-round-0.json")" "$(_e2e_sha256 "$E2E_DIR/saved-round-1.json")" | _e2e_art
rm "$PS_J/round-0/ledger.json" "$PS_J/round-1/ledger.json"
ps_rebuild
for PS_K in 0 1; do
  e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-$PS_K.json" "$PS_J/round-$PS_K/ledger.json" && echo same || echo "differs or missing")" "both deleted: round-$PS_K's rebuilt ledger against the engine's"
done
rm "$PS_J/round-0/ledger.json"
touch -t 202001010000.00 "$PS_J/round-1/ledger.json"
PS_M1=$(ps_mtime "$PS_J/round-1/ledger.json")
ps_rebuild
e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-0.json" "$PS_J/round-0/ledger.json" && echo same || echo "differs or missing")" "round 0 deleted alone: its rebuilt ledger against the engine's"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-1.json" "$PS_J/round-1/ledger.json" && echo same || echo "differs or missing")" "round 0 deleted alone: round 1's ledger bytes"
e2e_expect_equal "$PS_M1" "$(ps_mtime "$PS_J/round-1/ledger.json")" "round 0 deleted alone: round 1's ledger modification time"
fe_art_state 7

ps_eng ps-mt7-held "tiers.issueUpdate confirm, tiers.push journal, the seam giving pending_undo_ready false; job 7 in review, round 1; a stored clean review at H -> the push held and released by row 41e, the review marker held, confirmed and released by row 41, the resolution marker held, confirmed and released by row 41, then row 27 to sync; J/round-1/ledger.json saved and deleted; rebuild 7 -> the file byte-equal to its saved copy" review
ps_seam '.unbuilt = {"*": {"pending_undo_ready": false}}'
ps_user '.tiers.issueUpdate = "confirm"'
ps_epy "review_result()"
e2e_expect_line "copies made resolution-marker.md review-body.md"
ps_stored issue-7-j1-review-1
ps_drive 8
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment sync:none" "$PS_WALK" "the walk of holds"
e2e_expect_equal 2 "$PS_CONFIRMS" "confirms"
ps_epy "print('released', [d.get('row') for d in ev('transition') if d.get('row') in ('41', '41e', '41k')])
print('ledger', [(e['kind'], e['round']) for e in ledger(1)], len(ev('marker_posted')))"
e2e_expect_line "released ['41e', '41', '41']"
e2e_expect_line "ledger [('review', 1), ('resolution', 1)] 2"
cp "$PS_J/round-1/ledger.json" "$E2E_DIR/saved-round-1.json"
printf 'saved round-1 ledger sha256 %s\n' "$(_e2e_sha256 "$E2E_DIR/saved-round-1.json")" | _e2e_art
rm "$PS_J/round-1/ledger.json"
ps_rebuild
e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-1.json" "$PS_J/round-1/ledger.json" && echo same || echo "differs or missing")" "released pair: round-1's rebuilt ledger against the engine's"
fe_art_state 7
fi

if ps_run PS-MT12; then
_flow_test_begin "person: rebuild writes each missing ledger file whole in one write, so a stopped rebuild leaves none part written (PS-MT12)"
# Source: design-step F-13 (rebuild rewrites a missing ledger file from the
# marker_posted lines, byte for byte the file the engine wrote, and a file
# that is there is left as it is); review finding MK-R1-2 (a round file is
# either absent or complete, so a rebuild that stops after its first write
# loses no entry). The stop is a driver that runs _flow_factory.py's own
# entry with _journal_atomic._atomic_write wrapped: after the first write
# to a ledger.json it prints one line and ends the process. The expected
# bytes are the file the engine wrote, saved before the delete.
ps_eng ps-mt12-stopped "job 7 in review, round 0; a stored clean review at H -> row 27 posts a review and a resolution marker (J/round-0/ledger.json, two entries); the file saved and deleted; rebuild 7 through the driver, stopped after its first ledger write -> the driver's line, exit 9, J/round-0/ledger.json byte-equal to the saved copy; then rebuild 7 -> REBUILT, the file still byte-equal" review "d['round'] = 0"
ps_epy "review_result()"
e2e_expect_line "copies made resolution-marker.md review-body.md"
ps_stored issue-7-j1-review-1
ps_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
ps_epy "print('ledger', [(e['kind'], e['round']) for e in ledger(0)])"
e2e_expect_line "ledger [('review', 0), ('resolution', 0)]"
cp "$PS_J/round-0/ledger.json" "$E2E_DIR/saved-round-0.json"
printf 'saved round-0 ledger sha256 %s\n' "$(_e2e_sha256 "$E2E_DIR/saved-round-0.json")" | _e2e_art
rm "$PS_J/round-0/ledger.json"
cat > "$E2E_DIR/stop-driver.py" <<'PY'
import os, runpy, sys
bindir = sys.argv[1]
sys.path.insert(0, bindir)
import _journal_atomic as ja
real = ja._atomic_write
def stop(path, *a, **k):
    out = real(path, *a, **k)
    if os.path.basename(path) == 'ledger.json':
        print('STOPPED after the first ledger write %s' % os.path.basename(os.path.dirname(path)), flush=True)
        os._exit(9)
    return out
ja._atomic_write = stop
sys.argv = [os.path.join(bindir, '_flow_factory.py')] + sys.argv[2:]
runpy.run_path(sys.argv[0], run_name='__main__')
PY
fe_person_terminal issue-7-j1 "$(fe_python)" -E "$E2E_DIR/stop-driver.py" "$E2E_ACTIVE_PLUGIN/bin" rebuild 7
e2e_expect_equal 9 "$E2E_RC" "the stopped rebuild's exit status"
e2e_expect_line "STOPPED after the first ledger write round-0"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-0.json" "$PS_J/round-0/ledger.json" && echo same || echo "differs or missing")" "after the stop: round-0's ledger against the engine's"
ps_rebuild
e2e_expect_equal same "$(cmp -s "$E2E_DIR/saved-round-0.json" "$PS_J/round-0/ledger.json" && echo same || echo "differs or missing")" "after the second rebuild: round-0's ledger against the engine's"
fe_art_state 7
fi

if ps_run PS-MT8; then
_flow_test_begin "person: status names the association GitHub gave the engine's own posts, read from the marker_posted line the engine wrote (PS-MT8)"
# Source: plan W6-2 PS-MT8; design-step F-11 (run_recorded's answer carries
# the author_association of the POST answer), F-13 (marker_posted carries
# it) and F-15 (TRUST_ENGINE from the latest marker_posted line; WARN
# marker_trust_engine_untrusted when it is off the list); merge.md:283 (the
# default list OWNER, MEMBER, COLLABORATOR, which a scratch HOME with no
# markerTrust gives). No line is seeded: the engine's pass writes both.
ps_eng ps-mt8-engine-association "the world answers the engine login's items with association CONTRIBUTOR; job 7 in review, round 1; a stored clean review at H -> row 27 posts the pair; status -> TRUST_ENGINE association=CONTRIBUTOR job=issue-7-j1 and WARN marker_trust_engine_untrusted association=CONTRIBUTOR" review
fe_world_assoc flow-e2e-engine CONTRIBUTOR
ps_epy "review_result()"
e2e_expect_line "copies made resolution-marker.md review-body.md"
ps_stored issue-7-j1-review-1
ps_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
ps_epy "print('rows', rows(), job()['state'])
print('posted', [(d['kind'], d.get('author_association')) for d in ev('marker_posted')])"
e2e_expect_line "rows 27 sync"
e2e_expect_line "posted [('review', 'CONTRIBUTOR'), ('resolution', 'CONTRIBUTOR')]"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status's exit status ($E2E_ERR)"
e2e_expect_line "TRUST_ENGINE association=CONTRIBUTOR job=issue-7-j1"
e2e_expect_line "WARN marker_trust_engine_untrusted association=CONTRIBUTOR"
fe_art_state 7
fi

if ps_run PS-MT11; then
_flow_test_begin "person: status names the foreign marker from the foreign_markers line the engine wrote when it parked a ready job (PS-MT11)"
# Source: lead note for plan W6-2 (named PS-MT9 there; PS-MT9 is W5-2's
# differs scenario, so this one is PS-MT11); design-step F-24 (a marker
# change on a ready job raises github_change) and F-16 (a MEMBER marker
# after the engine's is the last trusted one: reason foreign; the
# foreign_markers line with id, login, association and reason); T row 38;
# the FOREIGN_MARKER line form of _flow_factory_person.py's _foreign_lines
# (plan W5-2). The expected id, login and association are the world's.
ps_eng ps-mt11-engine-foreign "job 7 in ready with the engine's pair under the ready-sync setup; pass 1 stores sync_seen; member1 (MEMBER) posts a resolution marker after the engine's; pass 2 -> row 38, needs_human marker_disagreement, the engine writes one foreign_markers line; status -> FOREIGN_MARKER for the resolution kind with the world's id, member1, MEMBER and reason foreign, and none for the review kind" ready
fe_ready_sync 7 12 "$PS_H" pair
ps_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
ps_next
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status ($E2E_ERR)"
ps_epy "print('after 1', rows(), job()['state'], job().get('sync_seen') is not None)"
e2e_expect_line "after 1 none ready True"
fe_world_pr_comment 12 member1 '<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
PS_A=$FE_WORLD_LAST_ID
fe_world_assoc member1 MEMBER
ps_next
e2e_expect_equal 0 "$E2E_RC" "pass 2's exit status ($E2E_ERR)"
ps_epy "print('after 2', rows(), job()['state'], job().get('reason'), len(ev('foreign_markers')))"
e2e_expect_line "after 2 38 needs_human marker_disagreement 1"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status's exit status ($E2E_ERR)"
e2e_expect_line "FOREIGN_MARKER job=issue-7-j1 kind=resolution id=$PS_A login=member1 association=MEMBER reason=foreign"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | /usr/bin/grep -c '^FOREIGN_MARKER ')" "FOREIGN_MARKER lines (none for the review, which agrees)"
e2e_expect_line "FOREIGN_MARKERS_NEXT job=issue-7-j1 next: delete or edit the foreign marker on GitHub, then flow-factory.sh retry issue-7-j1 (row 44r); or flow-factory.sh feedback issue-7-j1 <text> (row 45)"
fe_art_state 7
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_ps_unknown=""
for _ps_id in ${PS_ONLY:-}; do
  case "$_ps_ran" in *" $_ps_id "*) ;; *) _ps_unknown="$_ps_unknown $_ps_id" ;; esac
done
if [ -n "$_ps_unknown" ]; then
  _flow_test_begin "PS_ONLY names only scenarios of this file"
  e2e_new ps-only-unknown-id
  e2e_describe "PS_ONLY='${PS_ONLY}' names ids that are not scenarios of this file:$_ps_unknown"
  for _ps_id in $_ps_unknown; do
    _e2e_result fail "PS_ONLY names $_ps_id, which is not a scenario of this file"
  done
fi

_flow_test_summary
