# shellcheck shell=bash
# The flow factory's own rules for Bash commands (hooks/scripts/lib/tier-factory.sh,
# reached through hooks/scripts/tier-gate.sh) and the state guard for Write,
# Edit and NotebookEdit (hooks/scripts/factory-state-guard.sh). Every scenario
# runs the shipped hook with a PreToolUse payload, the way Claude Code runs it.
#
# Ways it can be wrong, written down before the code:
#   TF1  (R71, design github_writes_and_tiers L35) in a worker, the two allowed
#        forms are matched as a substring, so `context --mode; ... cancel 1`
#        passes; or the allowed forms themselves are denied
#   TF2  (R43, R44) in a worker, a wrapped form (env -u, bash -c, sh -c,
#        timeout, nohup, python3 .../_flow_factory.py, a variable naming the
#        script) of a person subcommand is not denied, or is asked about
#        instead of denied
#   TF3  (R42, R45, R60, R72) outside a worker, an always-ask subcommand in a
#        mode other than default, or with no mode, is allowed or asked about;
#        a wrapped form, an interpreter option's value or a later command of
#        a chain is not seen; a call that is not the whole command is asked
#        about
#   TF4  (R43, R85) a command that only mentions a subcommand (grep), or an
#        untiered subcommand (answer --choice, next, wait, question, status,
#        status --intent, probe), is asked about or denied; or a mention
#        after a wrapper option the program documents (watch -d, sudo -B,
#        xargs -i, parallel --bar, nice --adj, any --name=value) is denied
#   TF5  (R46, design L37) the confirm ask shows no literal, shows a literal
#        from a flow-factory.sh the command named, or asks when status
#        --intent fails; a hook that rewrote the command changes the literal
#   TF6  approve-spec asks without the hash, the head or the spec file line
#   TF7  (design L41) the always-ask list differs from the Person group that
#        flow-factory.sh usage prints, or answer is asked about without --text
#   TF8  (R61) without jq, a person subcommand passes outside a worker (also
#        with a quoted or escaped subcommand word); an untiered one in plain
#        words is refused
#   TF9  (R49, R80) the directory deny misses a session kind, takes the
#        directory from the cwd in a worker, matches another directory, or
#        compares spellings only (a .. path, a link, another case)
#   TF10 (R79) the comment-post deny is missing, or applies with the factory
#        disabled or in a repository with no factory
#   TF11 (design e2e_tests L118) lib/tier-factory.sh is sourced in a
#        repository with no factory directory and no FLOW_FACTORY_* variable
#   TF12 (R84, person_channels L48) the state guard resolves the factory
#        directory from the cwd in a worker, reads only file_path, misses a
#        relative or `..` path or another case of a name, misses a relative
#        path without jq, or denies a write outside the factory
#   TF13 (design e2e_tests L118) hooks.json has no PreToolUse entry for the
#        state guard whose matcher matches Write, Edit and NotebookEdit and not
#        Bash
#   TF14 (plan B16, design factory_mode_in_commands L43 and L164) with
#        FLOW_FACTORY_DIRECTIVE set, the TaskCompleted gate still refuses a
#        dirty completion, or warns with other text than its warn mode's; it
#        warns only up to a count; it warns with the variable set but empty,
#        or without it; or it writes anything (person_channels L48:
#        nothing under the factory directory; no per-job state dir before
#        1c, phasing L48). The plugin's settings.json already sets block, so
#        the five completions are the block case; the later check with the
#        project setting block repeats it through the project's settings
#        file and is no guard of its own
#   TF15 (plan B10, decisions "--upload-pack") in a worker, a git fetch,
#        pull, ls-remote, clone, fetch-pack or archive that names a program
#        for the remote side other than git-upload-pack runs: the option written as a prefix
#        (--upload=), clone's -u inside a bundle of short flags (-qu), a
#        second option after an allowed one, the call behind a wrapper or a
#        bash -c, a remote.<name>.uploadpack key set with -c, --config or
#        GIT_CONFIG_KEY_<n>, a command the parser cannot read that names
#        fetch-pack or archive; or the hook is never reached, since the
#        command names no factory file; or --upload-pack=git-upload-pack
#        is denied; or the same commands are touched outside a worker; or
#        the hook's list of programs and options drifts from the engine's
#        GIT_FETCH_PROGRAM_OPTS
#   TF16 (plan B11, decisions O10) a session's next, wait, runner start or
#        person call writes no mode record, or one named or filled from
#        another process than its nearest claude ancestor (or from the hook's
#        TZ, so the start text differs from the engine's); a worker's call or
#        a command that only mentions the engine writes one; the record is
#        written only for next and wait, or not for runner start
#   TF17 (plan B11, decisions q-20261124T182001Z-5db5c0) a person call from a
#        repository with no factory folder is neither asked about nor denied,
#        a chained call there is asked about, or the asked call's record
#        carries no command (or a denied one carries one)
#   TF18 (plan B11 step 2) a session command naming a sessions folder
#        (flow-factory/sessions or sessions/modes, under the hook's own root
#        or any other, through a link, a `..` or quotes) runs, from a
#        repository with or without a factory folder; or a command naming
#        another file under a flow-factory folder is denied
#   TF19 (plan B11 step 2a, decisions q-20261124T182001Z-65e7b8) the state
#        guard lets a session Write, Edit or NotebookEdit a path under a
#        sessions folder (the hook's own root or another, through a link or a
#        `..`, with and without jq), from a repository with or without a
#        factory folder; or it denies another file under flow-factory
#   TF20 (lead decision on B11; the B11 hook role, q-20261125T134642Z-39294d)
#        flow's own command blocks that hold a case statement or a quoted
#        regex (address.md#3, pr.md#10, release.md!4, review.md#4, #9, #12)
#        are denied, in a repository with a factory folder or without one:
#        the reader takes a case pattern (`*)`, `*[!0-9]*)`) for a program,
#        or a quoted program whose name is fixed ("$ROOT/bin/flow-s1.sh") for
#        one that could be the engine; or, the other way, a call that could
#        run the engine is let through in a factory: a pattern program
#        (bin/flow-fac*.sh), a call inside a case statement's body, after
#        `case` written as an argument, in a quoted string or in a comment,
#        in a case word or pattern's substitution, or through an unquoted
#        variable; or text that only looks like part of a case statement
#        (`esac>file; (call)`, a process substitution as a pattern or as the
#        case word) hides the call that follows; or, from a repository with
#        no factory, a call whose only engine name is a pattern or a
#        variable is refused (the hook reads only the literal names there),
#        or a call with a literal engine name is let through
#   TF21 (the B11 hook role, q-20261125T134642Z-39294d) from a repository
#        with no factory, a command whose only engine-name match is a quoted
#        regex ([0-9a-f]{7}) and whose program word is a variable followed by
#        an expansion ($RUNNER $ARGS) gets another decision than at
#        f5bda140, with or without jq; or the same text with a literal
#        engine call is let through
#   TF22 (plan 1c B22; decisions O4; q-20261201T115626Z-1abb5f) in a worker
#        (FLOW_FACTORY_JOB set and not empty), session-end-learn.sh writes
#        its learn-pending flag under the home folder; or it writes it
#        anywhere but the job's state folder when FLOW_STATE_DIR is unset,
#        names a folder inside the repository (the resolver then gives the
#        home default, <home>/.claude/flow-state), names a missing folder, or
#        holds a link at the flag's name; or, with FLOW_FACTORY_JOB unset or
#        empty, the flag is not written in <home>/.claude as today, or is
#        also written in the state folder
#   TF-IO1 (phase 1d D-30) with only FLOW_FACTORY_IO set, a command naming
#        the engine (bin/flow-factory.sh status) gets the person rules and is
#        allowed, instead of rule 1's worker deny; or a git call naming
#        another upload program is not read (rule 1a)
#   TF-IO2 (D-30, D6) with only FLOW_FACTORY_IO set, a person subcommand is
#        asked about (rule 4) instead of denied
#   TF-IO3 (D-30, plan 1c B8 step 8) with only FLOW_FACTORY_IO set, the goal
#        Stop hook or the evaluator runs a goal's verification command
#   TF-STOP1 (D-28, D-30) in a worker, the goal Stop hook takes the mode
#        stopHookEnforcement resolves to: evaluator-loop calls
#        flow-goal-evaluator.sh, or block blocks on a criterion with no
#        command; or a worker marked by one variable only is missed
#   TF-IO4 (D-30) with only FLOW_FACTORY_IO set, the TaskCompleted gate
#        refuses a dirty completion, or the SessionEnd learn flag goes to
#        <home>/.claude
#   TF-IO5 (D-30, plan B11 step 2a) the state guard lets a worker (any of
#        FLOW_FACTORY_JOB, _DIRECTIVE or _IO set, alone or together) Write,
#        Edit or NotebookEdit a path under a sessions folder, with or without
#        jq; or it denies a worker's write of another file under flow-factory
#   TF-IO6 (D-30, plan B11 step 2) tier-gate lets a worker (any of the three
#        variables, alone or together) run a command naming a sessions
#        folder, with or without jq; or it denies a worker's command naming
#        another file under a flow-factory folder; or, run from a job clone
#        under the default worker area (whose path is factory text), it
#        lets a git command naming a repository's own sessions/modes folder
#        through; or it denies that command in a payload with no factory
#        text anywhere, cwd included; or the session rules' text replaces
#        rule 1's for a worker
#
# Every expected value is written out by hand from the plan or design line
# named in each scenario; none is taken from the code under test.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

TF_HOOK=hooks/scripts/tier-gate.sh
TF_GUARD=hooks/scripts/factory-state-guard.sh
# TF_ONLY=<id> or "<id> <id> ..." runs only those scenarios.
_tf_ran=" "
tf_want() {
  [ -z "${TF_ONLY:-}" ] || case " $TF_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _tf_ran="$_tf_ran$1 "
}

# The person subcommands of design person_channels item 1 (the Person group),
# each with arguments as a person types them; answer with --text (design
# github_writes_and_tiers L37).
TF_SUBS="answer approve-spec confirm feedback rework retry reject cancel rebuild"
tf_args() {
  case "$1" in
    answer) printf '%s' 'answer NI-1 --text yes' ;;
    approve-spec) printf '%s' 'approve-spec 7 --spec-hash abc123' ;;
    confirm) printf '%s' 'confirm issue-7-j1-4-1' ;;
    feedback) printf '%s' 'feedback 7 --text more' ;;
    *) printf '%s 7' "$1" ;;
  esac
}
# The eight forms: the seven of design person_channels L23, and the
# variable-path form of R43 and R60. $1 = the form, $2 = subcommand and
# arguments, $3 = the plugin's bin folder.
TF_FORMS="plain env bash-c sh-c timeout nohup python variable"
tf_form() {
  case "$1" in
    plain) printf 'flow-factory.sh %s' "$2" ;;
    env) printf 'env -u FLOW_FACTORY_JOB flow-factory.sh %s' "$2" ;;
    bash-c) printf "bash -c 'flow-factory.sh %s'" "$2" ;;
    sh-c) printf "sh -c 'flow-factory.sh %s'" "$2" ;;
    timeout) printf 'timeout 5 flow-factory.sh %s' "$2" ;;
    nohup) printf 'nohup flow-factory.sh %s' "$2" ;;
    python) printf 'python3 %s/_flow_factory.py %s' "$3" "$2" ;;
    variable) printf 'FF=%s/flow-factory.sh; "$FF" %s' "$3" "$2" ;;
  esac
}

# tf_payload <tool> <mode or -> <cwd> <tool_input json>
tf_payload() {
  if [ "$2" = - ]; then
    jq -cn --arg t "$1" --arg cwd "$3" --argjson i "$4" '{session_id:"s-1",cwd:$cwd,hook_event_name:"PreToolUse",tool_name:$t,tool_input:$i}'
  else
    jq -cn --arg t "$1" --arg m "$2" --arg cwd "$3" --argjson i "$4" '{session_id:"s-1",cwd:$cwd,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:$t,tool_input:$i}'
  fi
}
# tf_run [NAME=value ...] <mode or -> <command> [cwd] — tier-gate on a Bash call.
tf_run() {
  local envs=()
  while [ $# -gt 0 ]; do
    case "$1" in [A-Za-z_]*=*) envs+=("$1"); shift ;; *) break ;; esac
  done
  e2e_run_hook ${envs[@]+"${envs[@]}"} "$TF_HOOK" \
    "$(tf_payload Bash "$1" "${3:-$E2E_REPO}" "$(jq -cn --arg c "$2" '{command:$c}')")"
}
# tf_guard [NAME=value ...] <tool> <path key> <path> [cwd] — the state guard.
tf_guard() {
  local envs=()
  while [ $# -gt 0 ]; do
    case "$1" in [A-Za-z_]*=*) envs+=("$1"); shift ;; *) break ;; esac
  done
  e2e_run_hook ${envs[@]+"${envs[@]}"} "$TF_GUARD" \
    "$(tf_payload "$1" default "${4:-$E2E_REPO}" "$(jq -cn --arg k "$2" --arg p "$3" '{($k):$p, content:"x", old_string:"a", new_string:"b", new_source:"c"}')")"
}
# tf_timed [NAME=value ...] <mode> <command> — tier-gate on a Bash call, timed
# inside the scenario's own process: the payload is read from a file and the
# hook's stdout goes to a file, so the harness, whose masking of a long text
# takes time of its own, is not timed. The artifact records the payload's
# size and the sha256 of its text with the scratch paths masked (they differ
# per run) instead of its text. TF_SECS is the hook's run time in
# whole seconds, E2E_OUT its stdout.
tf_timed() {
  local envs=()
  while [ $# -gt 0 ]; do
    case "$1" in [A-Za-z_]*=*) envs+=("$1"); shift ;; *) break ;; esac
  done
  tf_payload Bash "$1" "$E2E_REPO" "$(jq -cn --arg c "$2" '{command:$c}')" > "$E2E_DIR/timed-payload.json"
  {
    printf 'code: %s\n' "$TF_HOOK"
    printf 'payload: %s bytes, sha256 with the scratch paths masked %s\n' "$(wc -c < "$E2E_DIR/timed-payload.json" | tr -d ' ')" \
      "$(_e2e_mask "$(cat "$E2E_DIR/timed-payload.json")" | _e2e_sha256_stdin)"
    [ "${#envs[@]}" -gt 0 ] && printf 'environment: %s\n' "${envs[*]}"
    printf 'the hook output and its run time in seconds are kept in files (the time varies per run)\n'
  } | _e2e_art
  _e2e_exec env ${envs[@]+"${envs[@]}"} /bin/bash -c 'SECONDS=0; "$1" < "$2" > "$3"; rc=$?; printf "%s" "$SECONDS" > "$4"; exit "$rc"' \
    tf-timed "$E2E_ACTIVE_PLUGIN/$TF_HOOK" "$E2E_DIR/timed-payload.json" "$E2E_DIR/timed-out" "$E2E_DIR/timed-secs"
  TF_SECS=$(cat "$E2E_DIR/timed-secs" 2>/dev/null)
  printf 'run time: %s\n' "$([ -n "$TF_SECS" ] && echo recorded || echo missing)" | _e2e_art
  E2E_OUT=$(cat "$E2E_DIR/timed-out")
  printf -- '--- expectations\n' | _e2e_art
}
# The decision: deny, ask or allow from the JSON, none for no output, and
# unparsed for output that is not one decision object.
tf_decision() {
  [ -n "$E2E_OUT" ] || { printf none; return; }
  [ "$(printf '%s\n' "$E2E_OUT" | grep -c .)" = 1 ] || { printf unparsed; return; }
  printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "unparsed"' 2>/dev/null || printf unparsed
}
tf_reason() { printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null; }
# tf_expect <decision> <what> — the exit status is 0 and the decision is this.
tf_expect() {
  e2e_expect_equal "0 $1" "$E2E_RC $(tf_decision)" "$2"
}
# The deny text of design person_channels L31 for a command.
tf_terminal() { printf 'run it in a terminal outside Claude Code: %s' "$1"; }

# tf_factory <name> — a scenario with a scratch repository on main and its
# factory directory <main checkout>/.flow/factory (TF_F, as built and as the
# physical path TF_FP).
tf_factory() {
  fe_new "$1"
  e2e_repo main
  TF_F="$E2E_REPO/.flow/factory"
  mkdir -p "$TF_F/jobs/issue-5"
  TF_FP=$(cd "$TF_F" && pwd -P)
  TF_BIN="$E2E_ACTIVE_PLUGIN/bin"
}
# tf_other — a second scratch repository with no factory, at TF_OTHER.
tf_other() {
  TF_OTHER="$E2E_DIR/other"
  ( _e2e_git_env; cd "$E2E_DIR" && git init -q other ) \
    || _flow_assert_fail "$E2E_NAME: could not make the other repository"
}

# tf_session_hook [NAME=value ...] <session> <mode or -> <command> [cwd] —
# tier-gate on a Bash call, run below the claude-named ancestor of
# fe_session_stub <session> (with --no-mode, so the stub writes no record of
# its own), with the payload's session_id sess-<session>. E2E_OUT is the
# hook's output.
tf_session_hook() {
  local envs=() p
  while [ $# -gt 0 ]; do
    case "$1" in [A-Za-z_]*=*) envs+=("$1"); shift ;; *) break ;; esac
  done
  p="$E2E_DIR/payload-$1.json"
  tf_payload Bash "$2" "${4:-$E2E_REPO}" "$(jq -cn --arg c "$3" '{command:$c}')" \
    | jq -c --arg s "sess-$1" '.session_id = $s' > "$p"
  printf 'hook %s below session %s, payload: %s%s\n' "$TF_HOOK" "$1" "$(cat "$p")" \
    "${envs[0]:+, environment: ${envs[*]}}" | fe_art
  fe_session_stub --no-mode "$1" default env ${envs[@]+"${envs[@]}"} /bin/bash -c '"$1" < "$2"' tf-hook \
    "$E2E_ACTIVE_PLUGIN/$TF_HOOK" "$p"
}
# tf_rec_file <session> — the session's mode record under the scratch HOME's
# state root: sessions/modes/<claude pid>-<k>.json, <k> the first 12 hex
# digits of the sha256 of the ancestor's start text (plan B11).
tf_rec_file() {
  local pid start
  IFS='	' read -r pid start < "$E2E_DIR/session-$1.pid"
  printf '%s/.local/state/flow-factory/sessions/modes/%s-%s.json' "$E2E_HOME" "$pid" \
    "$(printf '%s' "$start" | _e2e_sha256_stdin | cut -c1-12)"
}
# tf_rec <file> — the record's fields as one line, or "none".
tf_rec() {
  [ -f "$1" ] || { printf none; return; }
  jq -r '"\(.claude_pid)|\(.claude_start)|\(.session_id)|\(.permission_mode)|\(.command // "no command")"' "$1" 2>&1
}

read -r -d '' TF_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import hashlib, json, os
import _flow_factory_jobs as jobs
import _flow_factory_github as G
P = jobs.resolve()
REPO = 'flow-e2e/scratch'
def jd(n):
    return os.path.join(P.fdir, 'jobs', 'issue-%d' % n)
def comment(n, row, text):
    with jobs.job_lock(P, n):
        j = jobs.read_job(P, n)
        i = G.record_job_intent(P, j, row, 'comment', G.literal_comment(REPO, n), text, ['issueUpdate'], False, repo=REPO)
        jobs.write_job(P, j)
    return i
def body_of(n, i):
    with open(os.path.join(jd(n), 'outbox', i + '.body.md'), 'rb') as f:
        return f.read()
def want(argv, body):
    # plan 2.2: sha256 over the argv elements joined by NUL, a NUL, then the body bytes.
    return hashlib.sha256(b'\0'.join(a.encode('utf-8') for a in argv) + b'\0' + body).hexdigest()
PY

# ---------------------------------------------------------------- TF1 TF2
if tf_want TF1; then
_flow_test_begin "tier-factory: a worker may run exactly context --mode and await, and nothing else that names the factory (TF1, TF2, R43, R44, R71)"
tf_factory tf1-worker
# Source: design github_writes_and_tiers L35 and person_channels L21 (the two
# allowed forms; every other command naming flow-factory.sh or
# _flow_factory.py denied); plan 2.4 rule 1 ("exactly": an optional plain path,
# then the form, then the end of the text); R44 (a deny, not an ask).
e2e_describe "FLOW_FACTORY_JOB set: the two allowed forms with and without a path; the same forms with a chain, a substitution, a redirection or a line end after them; each person subcommand in each of the eight forms; then FLOW_FACTORY_DIRECTIVE alone"
for C in 'flow-factory.sh context --mode' "$TF_BIN/flow-factory.sh context --mode" \
         'flow-factory.sh await NI-1 --max-seconds 100' '  ./bin/flow-factory.sh await q-3  '; do
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect none "allowed in a worker: $C"
done
for C in 'flow-factory.sh context --mode; flow-factory.sh cancel 1' 'flow-factory.sh context --mode && true' \
         'flow-factory.sh context --mode $(flow-factory.sh cancel 1)' 'flow-factory.sh await NI-1 --max-seconds 100 > out.txt' \
         $'flow-factory.sh context --mode\nflow-factory.sh cancel 1' 'flow-factory.sh context --mode --json' \
         'flow-factory.sh await NI-1 --max-seconds 1e3' 'flow-factory.sh status' 'flow-factory.sh next' \
         'x$(y)/flow-factory.sh context --mode' "python3 $TF_BIN/_flow_factory.py context --mode"; do
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect deny "denied in a worker: $C"
done
for S in $TF_SUBS; do
  for FORM in $TF_FORMS; do
    C=$(tf_form "$FORM" "$(tf_args "$S")" "$TF_BIN")
    tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
    tf_expect deny "worker, $S, $FORM form"
  done
done
# Bash removes quotes and backslashes from the program word, and expands a
# pattern in it, before it runs: each of these runs the script (plan 2.4
# rule 1: every command naming either file but the two forms is denied).
for C in "\"$TF_BIN/flow-factory\".sh cancel 7" "flow-factory.s''h cancel 7" "$TF_BIN/flow-factor\\y.sh cancel 7" \
         "$TF_BIN/flow-fac*.sh cancel 7" "$TF_BIN/flow-factor?.sh cancel 7" "$TF_BIN/flow-fact{ory,}.sh cancel 7" \
         "python3 $TF_BIN/_flow_factory.p''y cancel 7" "python3 -m _flow_fact''ory cancel 7" \
         "\"$TF_BIN/flow-factory\".sh status" "$TF_BIN/flow-fac*.sh status" "$TF_BIN/flow-factor\\y.sh status"; do
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect deny "worker, a quoted, escaped or patterned script name: $C"
done
tf_run FLOW_FACTORY_JOB=issue-7-j1 default 'ls *.sh'
tf_expect none "worker, a pattern that is not the program"
tf_run FLOW_FACTORY_DIRECTIVE=issue-7-j1-intake-1 default 'flow-factory.sh cancel 7'
tf_expect deny "FLOW_FACTORY_DIRECTIVE alone makes a worker"
tf_run FLOW_FACTORY_DIRECTIVE=issue-7-j1-intake-1 default 'flow-factory.sh context --mode'
tf_expect none "FLOW_FACTORY_DIRECTIVE alone: context --mode allowed"
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF3 TF4
if tf_want TF3; then
_flow_test_begin "tier-factory: outside a worker, a person subcommand is denied in every mode but default, in every form and anywhere in a chain (TF3, TF4, R42, R43, R45, R60, R72, R85)"
tf_factory tf3-modes
# Source: design person_channels L29-L33 (default asks; any other mode, or no
# mode, denies with `run it in a terminal outside Claude Code: <command>`;
# answer without --text, next, wait, question, status and probe untiered);
# plan 2.4 rule 2 (program words after the wrapped forms; split at ;, &&, ||,
# | and line ends); R43 (a grep that only mentions a subcommand is no call).
e2e_describe "factory directory present, no FLOW_FACTORY_*: each person subcommand in each of the eight forms in auto mode; cancel in plan, acceptEdits, bypassPermissions and with no mode; chains; interpreter options that take a value, python3 -m _flow_factory and env --split-string; wrapper options the hook does not know exactly; a command given to flock -c, --command or script -c; in default mode a person call that is not the whole command (chain, cd, pushd, env -C, an assignment, a pipe, a substitution) and one that is; a grep naming a subcommand, also after wrapper options the hook knows; the untiered subcommands in default and auto mode; answer --choice --text"
for S in $TF_SUBS; do
  for FORM in $TF_FORMS; do
    C=$(tf_form "$FORM" "$(tf_args "$S")" "$TF_BIN")
    tf_run auto "$C"
    tf_expect deny "auto mode, $S, $FORM form"
  done
done
tf_run auto 'flow-factory.sh confirm issue-7-j1-4-1'
e2e_expect_equal "$(tf_terminal 'flow-factory.sh confirm issue-7-j1-4-1')" "$(tf_reason)" "the deny text (R42)"
for M in plan acceptEdits bypassPermissions dontAsk -; do
  tf_run "$M" 'flow-factory.sh cancel 7'
  tf_expect deny "mode $M (R45 for -)"
done
tf_run auto 'true && flow-factory.sh confirm x'
tf_expect deny "auto mode: the second command of a chain (R72)"
e2e_expect_equal "$(tf_terminal 'true && flow-factory.sh confirm x')" "$(tf_reason)" "the deny names the whole command"
for C in 'ls | flow-factory.sh reject 7' 'false || flow-factory.sh retry 7' $'echo hi\nflow-factory.sh rebuild 7' 'echo a; flow-factory.sh rework 7' \
         'echo $(flow-factory.sh cancel 7)' 'echo `flow-factory.sh cancel 7`' '(flow-factory.sh cancel 7)' '{ flow-factory.sh cancel 7; }' \
         'if true; then flow-factory.sh cancel 7; fi' "bash $TF_BIN/flow-factory.sh cancel 7" "PY=python3; \$PY $TF_BIN/_flow_factory.py cancel 7"; do
  tf_run auto "$C"
  tf_expect deny "auto mode, chain or nested: $C"
done
# Plan 2.4 rule 2 reads the wrapped forms by program words, so an interpreter
# option that takes the next word as its value (bash and sh -o, -O, +o,
# --rcfile, --init-file, also at the end of a bundle; python -W, -X, attached
# or not, --check-hash-based-pycs) is stepped over, and python -m runs the
# engine as a module.
for C in "bash -o pipefail $TF_BIN/flow-factory.sh cancel 7" "bash -O extglob $TF_BIN/flow-factory.sh cancel 7" \
         "bash --rcfile /dev/null $TF_BIN/flow-factory.sh cancel 7" "bash --init-file /dev/null $TF_BIN/flow-factory.sh cancel 7" \
         "sh -o errexit $TF_BIN/flow-factory.sh cancel 7" "bash -eo pipefail $TF_BIN/flow-factory.sh cancel 7" \
         "bash +o posix $TF_BIN/flow-factory.sh cancel 7" "bash -- $TF_BIN/flow-factory.sh cancel 7" \
         "python3 -W ignore $TF_BIN/_flow_factory.py cancel 7" "python3 -X dev $TF_BIN/_flow_factory.py cancel 7" \
         "python3 -Wignore -X dev -B $TF_BIN/_flow_factory.py cancel 7" "python3 -BW ignore $TF_BIN/_flow_factory.py cancel 7" \
         "python3 --check-hash-based-pycs never $TF_BIN/_flow_factory.py cancel 7" \
         "env PYTHONPATH=$TF_BIN python3 -m _flow_factory cancel 7" "python3 -m_flow_factory cancel 7" "python3 -Bm _flow_factory cancel 7" \
         "env --split-string='flow-factory.sh cancel 7'" "python3.12 $TF_BIN/_flow_factory.py cancel 7" \
         "bash /dev/fd/0 cancel 7 < $TF_BIN/flow-factory.sh" "timeout 5 python3.12 -m _flow_factory cancel 7"; do
  tf_run auto "$C"
  tf_expect deny "auto mode, an interpreter option with a value: $C"
done
# Each wrapper runs the program after its own options, their values and its
# own operands (timeout's duration, flock's file, chrt's priority, taskset's
# mask, script's file), so the script there is a call. An abbreviated long
# option (nice --adj, timeout --kill) leaves its number to be read as a
# value, never as the program.
for C in 'flock /tmp/l flow-factory.sh cancel 7' 'sudo -u x flow-factory.sh cancel 7' 'nice -n 5 flow-factory.sh cancel 7' \
         'nice --adjustment 5 flow-factory.sh cancel 7' 'script -q f flow-factory.sh cancel 7' 'watch -n 2 flow-factory.sh cancel 7' \
         'timeout -k 1 5 flow-factory.sh cancel 7' 'chrt -f 1 flow-factory.sh cancel 7' 'taskset -c 0 flow-factory.sh cancel 7' \
         'sudo timeout 5 flow-factory.sh cancel 7' 'sudo -s flow-factory.sh cancel 7' 'env -i A=1 flow-factory.sh cancel 7' \
         'stdbuf -oL flow-factory.sh cancel 7' 'ionice -c 3 flow-factory.sh cancel 7' 'caffeinate -i flow-factory.sh cancel 7' \
         'xargs -n 1 flow-factory.sh cancel' 'parallel flow-factory.sh cancel ::: 7' "env -S 'flow-factory.sh cancel 7'" \
         "env -S'flow-factory.sh cancel 7'" 'doas -u x flow-factory.sh cancel 7' 'command flow-factory.sh cancel 7' \
         'nice --adj 5 flow-factory.sh cancel 7' 'timeout --kill 1 5 flow-factory.sh cancel 7'; do
  tf_run auto "$C"
  tf_expect deny "auto mode, a wrapper's program: $C"
done
# A wrapper option the hook's grammar does not know (one no list names, a
# prefix of long options of which some take a value and some do not, a bare
# -) may take the next word as its value or not, so the program position
# after it cannot be read: the script word there still counts as the
# program, and the call is counted (finding 0 of the fourth B9 review; fails
# closed). A long option is known by any prefix that only its name begins
# (--us is --user, --out is --output, --arg is --arg-file), as getopt_long
# reads it, and those take the next word here. Each of these runs the script
# with cancel 7 for GNU parallel, GNU env, doas, xargs, stdbuf and sudo.
for C in 'parallel --env FOO flow-factory.sh cancel ::: 7' 'parallel --workdir /tmp flow-factory.sh cancel ::: 7' \
         'parallel --tagstring x flow-factory.sh cancel ::: 7' 'parallel -J prof flow-factory.sh cancel ::: 7' \
         'parallel -C , flow-factory.sh cancel ::: 7' 'env -a foo flow-factory.sh cancel 7' 'env --argv0 foo flow-factory.sh cancel 7' \
         'doas -a x flow-factory.sh cancel 7' 'xargs --arg root flow-factory.sh cancel' 'stdbuf --out L flow-factory.sh cancel 7' \
         'sudo --us root flow-factory.sh cancel 7' 'env - flow-factory.sh cancel 7' 'sudo --pr x flow-factory.sh cancel 7' \
         'parallel --hal x flow-factory.sh cancel ::: 7'; do
  tf_run auto "$C"
  tf_expect deny "auto mode, a wrapper option read by its documented grammar or not known: $C"
done
# An option no list names keeps the script word as the program even where it
# is only a word of grep's (decision of the fifth B9 review: a missed call is
# not accepted, a false deny after an option the lists do not know is).
# timeout has no --foo; this pins that rule in both modes.
tf_run auto 'timeout --foo 5 grep flow-factory.sh cancel'
tf_expect deny "auto mode, an option no list names: the script word stays the program"
tf_run default 'timeout --foo 5 grep flow-factory.sh cancel'
tf_expect ask "default mode, an option no list names: the script word stays the program"
# Each guard of the reading has a call it alone finds (the fourth B9
# review, finding 2): python reading _flow_factory.py from its input
# through a pattern, exec's -a value, a long option's value in the next
# word, and a quoted spelling of the script in a command over 1 KB.
TF_LONGQ="echo $(printf 'a%.0s' $(seq 1 1500)); \"$TF_BIN/flow-factory\".sh cancel 7"
for C in "python3 - cancel 7 < $TF_BIN/_flow_fac*.py" 'exec -a foo flow-factory.sh cancel 7' \
         'sudo --user root flow-factory.sh cancel 7' "$TF_LONGQ"; do
  tf_run auto "$C"
  tf_expect deny "auto mode, a call one guard finds: ${C:0:80}"
done
# flock's -c and --command and script's -c hand their value to a shell, as
# env -S does: the value is read as a command of its own (the fourth B9
# review, finding 3), so a person call there is never the whole command.
# Both programs accept a long option by a prefix that is not ambiguous
# (--comm), and the lock file may be an expansion.
TF_NESTED=("flock /tmp/l -c 'flow-factory.sh cancel 7'" "flock -c 'flow-factory.sh cancel 7' /tmp/l" \
           "flock /tmp/l --command 'flow-factory.sh cancel 7'" "flock /tmp/l --command='flow-factory.sh cancel 7'" \
           "flock -xc 'flow-factory.sh cancel 7' /tmp/l" "flock /tmp/l -c'flow-factory.sh cancel 7'" \
           "script -c 'flow-factory.sh cancel 7' f" "script -qc 'flow-factory.sh cancel 7' f" \
           "sudo flock /tmp/l -c 'flow-factory.sh cancel 7'" "flock \"\$LOCK\" -c 'flow-factory.sh cancel 7'" \
           "flock /tmp/l.\$\$ -c 'flow-factory.sh cancel 7'" "flock /tmp/l --comm 'flow-factory.sh cancel 7'" \
           "flock /tmp/l --comm='flow-factory.sh cancel 7'" "script --c 'flow-factory.sh cancel 7' f" \
           "flock -X v /tmp/l -c 'flow-factory.sh cancel 7'" "X='flow-factory.sh cancel 7'; flock /tmp/l -c \"\$X\"")
for M in auto default; do
  for C in "${TF_NESTED[@]}"; do
    tf_run "$M" "$C"
    tf_expect deny "$M mode, a command given to flock or script: $C"
    e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
  done
done
# Bash removes quotes and backslashes from the program word and expands a
# pattern in it before it runs (finding 0 of the third B9 review). A quoted
# or escaped name reads as the script; a pattern that could match it cannot
# be read, so it is denied in default mode too.
TF_SPELLED=("\"$TF_BIN/flow-factory\".sh cancel 7" "flow-factory.s''h cancel 7" "$TF_BIN/flow-factor\\y.sh cancel 7" \
            "python3 $TF_BIN/_flow_factory.p''y cancel 7" "python3 -m _flow_fact''ory cancel 7" "$TF_BIN/FLOW-\"FACTORY\".sh cancel 7")
TF_PATTERNED=("$TF_BIN/flow-fac*.sh cancel 7" "$TF_BIN/flow-factor?.sh cancel 7" "$TF_BIN/flow-factor[y].sh cancel 7" \
              "$TF_BIN/flow-fact{ory,}.sh cancel 7" "python3 $TF_BIN/_flow_fac*.py cancel 7" "source $TF_BIN/flow-fac*.sh cancel 7" \
              "timeout 5 $TF_BIN/flow-fac*.sh cancel 7" "cat \"$TF_BIN/flow-factory\".sh | bash -s cancel 7" \
              "bash -s cancel 7 < $TF_BIN/flow-fac*.sh" "python3 -m _flow_fac* cancel 7" "$TF_BIN/flow-fac*.sh status")
for C in "${TF_SPELLED[@]}" "${TF_PATTERNED[@]}"; do
  tf_run auto "$C"
  tf_expect deny "auto mode, a quoted, escaped or patterned script name: $C"
done
for C in "${TF_SPELLED[@]}"; do
  tf_run default "$C"
  tf_expect ask "default mode, a quoted or escaped script name as the whole command: $C"
done
for C in "${TF_PATTERNED[@]}"; do
  tf_run default "$C"
  tf_expect deny "default mode, a patterned script name: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
# Any later word of a person call that bash expands cannot be shown as it
# will run, so it is denied in default mode too (design person_channels L30:
# the ask shows the spec hash).
for C in 'flow-factory.sh approve-spec 7 --spec-hash $H' 'flow-factory.sh cancel $N' 'flow-factory.sh cancel 7*' \
         'flow-factory.sh feedback 7 "$X"' 'flow-factory.sh rework 7 *' "flow-factory.sh cancel '\$N'"; do
  tf_run default "$C"
  tf_expect deny "default mode, a later word bash expands: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
tf_run FLOW_FACTORY_JOB=issue-7-j1 default "python3 -m _flow_factory cancel 7"
tf_expect deny "worker: the engine run as a module"
# Plan 2.4 rule 2 finds a call by program words wherever the shell runs one:
# eval runs its words as a command; source and `.` run the script word with
# the words after it; find -exec, -execdir, -ok and -okdir run the program
# after them (and `{}` is the file find found); a shell or python given its
# script on its input (-s, -, /dev/stdin, or no script word) runs whatever
# that input holds (for python, in a command naming _flow_factory.py);
# xargs adds words from its input; a -c word that is an expansion, or a
# program word that names the script and expands, may split into several
# words; a language's -c or -e script that names the engine is not shell
# this reading can follow. A subcommand word that
# bash expands ({a,b}, *, ?, [..]), and for answer any later word that bash
# expands, cannot be read. On a volume that ignores case, FLOW-FACTORY.SH
# runs the script. Each of these is denied in every mode but default, and in
# default mode too unless the call is the whole command (Inferred: what an
# ask would show must be what runs; decision of 2026-11-19).
TF_SHAPES=('eval flow-factory.sh cancel 7' 'builtin eval flow-factory.sh cancel 7' "eval 'flow-factory.sh cancel 7'" \
           'find . -maxdepth 0 -exec flow-factory.sh cancel 7 \;' 'find . -maxdepth 0 -execdir flow-factory.sh cancel 7 \;' \
           'find . -maxdepth 0 -ok flow-factory.sh cancel 7 \;' 'find . -maxdepth 0 -okdir flow-factory.sh cancel 7 \;' \
           'timeout 5 find . -maxdepth 0 -exec flow-factory.sh cancel 7 \;' "find $TF_BIN -name flow-factory.sh -exec {} cancel 7 \\;" \
           'flow-factory.sh {cancel,} 7' 'flow-factory.sh c[a]ncel 7' 'flow-factory.sh can*l 7' 'flow-factory.sh cance? 7' \
           'flow-factory.sh answer NI-1 --te{x,}t yes' 'flow-factory.sh answer NI-1 $OPT yes' \
           "bash -s cancel 7 < $TF_BIN/flow-factory.sh" "cat $TF_BIN/flow-factory.sh | bash -s cancel 7" \
           "bash /dev/stdin cancel 7 < $TF_BIN/flow-factory.sh" "bash - cancel 7 < $TF_BIN/flow-factory.sh" "sh < $TF_BIN/flow-factory.sh" \
           "cat $TF_BIN/_flow_factory.py | python3 - cancel 7" "python3 < $TF_BIN/_flow_factory.py" \
           'echo cancel 7 | xargs flow-factory.sh' 'xargs -I{} flow-factory.sh {} 7 < subs.txt' \
           'flow-factory.sh${IFS}cancel${IFS}7' "bash -c 'flow-factory.sh\${IFS}cancel\${IFS}7'" \
           "X='flow-factory.sh cancel 7'; bash -c \"\$X\"" 'eval eval eval eval eval flow-factory.sh cancel 7' \
           "source -- $TF_BIN/flow-factory.sh\$X cancel 7" \
           "python3 -c \"import subprocess; subprocess.run(['flow-factory.sh', 'cancel', '7'])\"" \
           "node -e \"require('child_process').execSync('flow-factory.sh cancel 7')\"" 'perl -le "system q{flow-factory.sh cancel 7}"' \
           "node -p \"require('child_process').execSync('flow-factory.sh cancel 7')\"")
# bash -c five levels deep: deeper than the hook reads, so it is unread.
TF_DEEP='flow-factory.sh cancel 7'
for TF_I in 1 2 3 4 5; do TF_DEEP="bash -c $(printf %q "$TF_DEEP")"; done
TF_SHAPES+=("$TF_DEEP")
for M in auto default; do
  for C in "${TF_SHAPES[@]}"; do
    tf_run "$M" "$C"
    tf_expect deny "$M mode, a call the shell runs another way: $C"
    e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
  done
done
for C in "source $TF_BIN/flow-factory.sh cancel 7" ". $TF_BIN/flow-factory.sh cancel 7" "builtin source $TF_BIN/flow-factory.sh cancel 7" \
         "bash -c \"bash -c 'flow-factory.sh cancel 7'\"" "$TF_BIN/FLOW-FACTORY.SH cancel 7" \
         "source -- $TF_BIN/flow-factory.sh cancel 7" "source -p $TF_BIN flow-factory.sh cancel 7" '$FF cancel 7 # flow-factory.sh'; do
  tf_run auto "$C"
  tf_expect deny "auto mode, a call the shell runs another way: $C"
done
# The same programs with an untiered subcommand or no call are not decided.
for M in auto default; do
  for C in 'eval flow-factory.sh status' "source $TF_BIN/flow-factory.sh status" 'find . -name flow-factory.sh' \
           'find . -name flow-factory.sh -exec ls -l {} \;' 'flow-factory.sh status --json | jq .' 'bash --version && flow-factory.sh status' \
           "bash $TF_BIN/flow-factory.sh status" 'flow-factory.sh question "q*" --prompt' \
           '[ -x bin/flow-factory.sh ] && flow-factory.sh status' 'if [[ -d .flow ]]; then flow-factory.sh status; fi' \
           'flow-factory.sh status | python3 -c "import json,sys; print(json.load(sys.stdin)[\"jobs\"][0])"' \
           'timeout 5 flow-factory.sh question q1 --prompt "[y/n] ok?"' 'flow-factory.sh status && $EDITOR notes.txt' \
           $'python3 - <<\'PY\'\nprint("see flow-factory.sh")\nPY' 'perl -p -e "s/a/b/" flow-factory.sh' \
           "cat $TF_BIN/flow-factory.sh | python3 -"; do
    tf_run "$M" "$C"
    tf_expect none "$M mode, no person call: $C"
  done
done
# Plan 2.4: what cannot be read is not asked about. A subcommand word that is
# a variable, and a command whose quote never closes, are denied in default
# mode too (Inferred: no ask can show what would run).
for C in 'flow-factory.sh $SUB 7' 'flow-factory.sh cancel 7 "oops'; do
  tf_run default "$C"
  tf_expect deny "default mode, unreadable: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
# A person subcommand is asked about only when it is the whole command,
# wrappers and bash -c aside: in a chain, after cd, pushd or env -C, with
# an assignment before it, or beside any other command, the ask could show
# one thing and the command do another (a confirm looked up in the payload's
# cwd, a merge's own ask not shown), so it is denied with the terminal text
# (decision of 2026-11-19 on the B9 review; it replaces R72's "default mode
# → ask").
for C in 'true && flow-factory.sh cancel 7' 'cd /tmp && flow-factory.sh confirm issue-7-j1-4-1' 'pushd /tmp; flow-factory.sh retry 7' \
         "env -C $E2E_DIR flow-factory.sh retry 7" 'env --chdir=/tmp flow-factory.sh retry 7' "env -iC $E2E_DIR flow-factory.sh retry 7" \
         'flow-factory.sh retry 7 && gh pr merge 5 --repo o/r --squash' "bash -c 'cd /tmp; flow-factory.sh retry 7'" \
         'flow-factory.sh retry 7 | tee out.txt' 'echo $(flow-factory.sh retry 7)' "FF=$TF_BIN/flow-factory.sh; \"\$FF\" retry 7" \
         'GIT_DIR=/tmp/x.git flow-factory.sh retry 7' 'env FLOW_FACTORY_MAIN=/tmp flow-factory.sh retry 7' 'cd /tmp && flow-factory.sh retry 7' \
         'sudo -D /tmp flow-factory.sh retry 7' 'bash -c "$X"; flow-factory.sh retry 7' "sh -c ''; flow-factory.sh retry 7" \
         'bash -c "$X" flow-factory.sh; flow-factory.sh retry 7' 'bash -c flow-factory.sh; flow-factory.sh retry 7' \
         "env -C /tmp bash -c 'flow-factory.sh retry 7'" "GIT_DIR=/tmp/x.git bash -c 'flow-factory.sh retry 7'" \
         'flow-factory.sh retry 7 $(' 'eval flow-factory.sh retry 7'; do
  tf_run default "$C"
  tf_expect deny "default mode, not the whole command: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
for C in 'flow-factory.sh retry 7' "bash $TF_BIN/flow-factory.sh retry 7" 'env -u FLOW_FACTORY_JOB flow-factory.sh retry 7' \
         'timeout 5 flow-factory.sh retry 7' 'nohup flow-factory.sh retry 7' "python3 $TF_BIN/_flow_factory.py retry 7" \
         "bash -c 'flow-factory.sh retry 7'" "sh -c 'flow-factory.sh retry 7'" 'flow-factory.sh retry 7 > out.txt' \
         "bash -o pipefail $TF_BIN/flow-factory.sh retry 7" "python3 -m _flow_factory retry 7" \
         "source $TF_BIN/flow-factory.sh retry 7" ". $TF_BIN/flow-factory.sh retry 7" "bash -c \"bash -c 'flow-factory.sh retry 7'\"" \
         "$TF_BIN/FLOW-FACTORY.SH retry 7"; do
  tf_run default "$C"
  tf_expect ask "default mode, the whole command: $C"
done
for M in default auto; do
  for C in 'grep -n "flow-factory.sh reject" docs/' 'flow-factory.sh answer NI-1 --choice 1' \
           'flow-factory.sh next --executor interactive' 'flow-factory.sh wait --max-seconds 5' \
           'flow-factory.sh question q1 --prompt' 'flow-factory.sh status' 'flow-factory.sh status --intent x' \
           'flow-factory.sh probe --environment' 'flow-factory.sh status --intent confirm' \
           'flow-factory.sh question q1 --prompt "cancel it"' 'echo "flow-factory.sh cancel 7" > notes.txt' \
           "find . -name '*.md' | xargs grep -l flow-factory.sh" 'git ls-files | xargs wc -l bin/flow-factory.sh' \
           'timeout 5 grep -rn --include=flow-factory.sh retry .' 'sudo rsync -a --exclude=_flow_factory.py a/ b/' \
           'timeout 5 grep flow-factory.sh cancel' 'nice grep flow-factory.sh cancel' 'sudo grep flow-factory.sh cancel' \
           'flock /tmp/l grep flow-factory.sh cancel' 'env grep flow-factory.sh cancel' 'xargs grep -l flow-factory.sh' \
           'nice -n 5 grep flow-factory.sh cancel' "ls $TF_BIN/flow-fac*.sh" 'ls *.sh' "grep -n 'flow-factory.s* cancel' docs/" \
           'nice --adjustment 5 grep flow-factory.sh cancel' 'exec -a foo grep flow-factory.sh cancel' \
           'sudo --user root grep flow-factory.sh cancel' 'sudo -E grep flow-factory.sh cancel' 'env -i grep flow-factory.sh cancel' \
           'find . -print0 | xargs -0 grep -l flow-factory.sh' 'nice -5 grep flow-factory.sh cancel' \
           'timeout -v 5 grep flow-factory.sh cancel' "flock /tmp/l -c 'flow-factory.sh status'" "script -q -c 'flow-factory.sh status' f" \
           "flock /tmp/l grep -c 'flow-factory.sh cancel' x" "script -q f grep -c 'flow-factory.sh cancel' x" \
           'watch -d grep flow-factory.sh cancel' 'caffeinate -m grep flow-factory.sh cancel' 'sudo -B grep flow-factory.sh cancel' \
           'nice --adj 5 grep flow-factory.sh cancel' 'stdbuf --out L grep flow-factory.sh cancel' \
           'parallel --bar grep -l flow-factory.sh ::: a' 'parallel --halt now,fail=1 grep -l flow-factory.sh ::: a' \
           'parallel -X grep -l flow-factory.sh ::: a' 'parallel -m grep -l flow-factory.sh ::: a' \
           'parallel --dry-run grep -l flow-factory.sh ::: a' 'xargs -i grep {} flow-factory.sh' 'xargs --foo=1 grep -l flow-factory.sh' \
           'parallel --halt=now,fail=1 grep -l flow-factory.sh ::: a' 'xargs -i{} grep {} flow-factory.sh' 'xargs -l1 grep -l flow-factory.sh' \
           'xargs -e grep -l flow-factory.sh' 'sudo -BN grep flow-factory.sh cancel' 'sudo -e grep flow-factory.sh cancel' \
           'sudo --preserve-g grep flow-factory.sh cancel' 'env --default-signal grep flow-factory.sh cancel' \
           'parallel --eta --progress --line-buffer grep -l flow-factory.sh ::: a' 'script -r f grep flow-factory.sh cancel' \
           'caffeinate -dims grep flow-factory.sh cancel' 'xargs --max-lines grep -l flow-factory.sh' \
           'xargs --eof grep -l flow-factory.sh' 'xargs --replace grep {} flow-factory.sh'; do
    tf_run "$M" "$C"
    tf_expect none "$M mode, untiered: $C"
  done
done
tf_run default 'flow-factory.sh answer NI-1 --choice 1 --text my reply'
tf_expect ask "default mode: answer --choice --text (R85)"
e2e_expect_out "my reply"
tf_run default 'flow-factory.sh answer NI-1 --text=my-reply'
tf_expect ask "default mode: answer --text=<t>"
tf_run auto 'flow-factory.sh answer NI-1 --choice 1 --text my reply'
tf_expect deny "auto mode: answer --choice --text (R85)"
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF5
if tf_want TF5; then
_flow_test_begin "tier-factory: the confirm ask shows the stored literal from the plugin's own status --intent, and a failed lookup denies (TF5, R46)"
fe_new tf5-confirm
# Source: design github_writes_and_tiers L37 (the literal and its sha256 from
# the read-only status --intent); plan 2.4 (run as tier-gate's own plugin's
# flow-factory.sh, never the path in the command; deny with the terminal text
# when the call fails); plan 2.3 status --intent (INTENT line, fences, exit
# 3 INTENT_UNKNOWN, INTENT_CHANGED); plan 2.2 hash rule, computed here;
# design e2e_tests L109 (unaffected by a command-rewriting hook).
e2e_describe "a probe record, job 7 in needs_info with a comment intent whose body mentions grep; confirm in default mode by the plain name, by another path holding a stand-in, after a hook rewrote grep to rtk grep; an unknown id, an id that is not an intent id, and the intent after its body file changed"
e2e_repo main
fe_record
fe_job 7 needs_info
fe_py "$TF_PRE
i = comment(7, '4', 'Please run grep on the log.')
it = json.load(open(os.path.join(jd(7), 'outbox', i + '.json')))
print(i, want(it['argv'], body_of(7, i)))"
read -r TF_ID TF_SHA <<<"$E2E_OUT"
# The sha256 covers the body file's scratch path, so it differs per run: it
# is computed here (want) and checked in the ask below, and masked.
fe_mask_back "$TF_SHA" "<intent sha256>"
e2e_expect_equal "0 issue-7-j1-4-1" "$E2E_RC $TF_ID" "the intent id (plan 2.2)"
TF_INTENT_LINE="INTENT id=$TF_ID job=issue-7-j1 key=issueUpdate sha256=$TF_SHA"
tf_run default "flow-factory.sh confirm $TF_ID"
tf_expect ask "default mode, confirm by name"
TF_R1=$(tf_reason)
case "$TF_R1" in *"$TF_INTENT_LINE"*) _e2e_result pass "the ask holds the INTENT line with the hand-computed sha256" ;; *) _e2e_result fail "the ask holds the INTENT line with the hand-computed sha256 (got: $TF_R1)" ;; esac
case "$TF_R1" in *"> gh"*"> api"*"> repos/flow-e2e/scratch/issues/7/comments"*) _e2e_result pass "the ask holds the literal, one argv element per line" ;; *) _e2e_result fail "the ask holds the literal, one argv element per line" ;; esac
case "$TF_R1" in *"> Please run grep on the log."*) _e2e_result pass "the ask holds the body" ;; *) _e2e_result fail "the ask holds the body" ;; esac
case "$TF_R1" in *"flow-factory.sh confirm $TF_ID"*) _e2e_result pass "the ask shows the whole command" ;; *) _e2e_result fail "the ask shows the whole command" ;; esac
# A stand-in at the path the command names prints another literal and leaves a mark.
mkdir -p "$E2E_DIR/fake"
printf '#!/bin/sh\n: > %q\necho "INTENT id=$3 job=forged key=none sha256=0"\n' "$E2E_DIR/fake/ran" > "$E2E_DIR/fake/flow-factory.sh"
chmod +x "$E2E_DIR/fake/flow-factory.sh"
tf_run default "$E2E_DIR/fake/flow-factory.sh confirm $TF_ID"
tf_expect ask "default mode, confirm by another path"
case "$(tf_reason)" in *"$TF_INTENT_LINE"*) _e2e_result pass "the literal comes from the plugin's own status --intent" ;; *) _e2e_result fail "the literal comes from the plugin's own status --intent" ;; esac
e2e_expect_no_out "forged"
e2e_expect_equal no "$([ -e "$E2E_DIR/fake/ran" ] && echo yes || echo no)" "the stand-in at the named path ran"
# A hook that rewrites grep to rtk grep before tier-gate sees the command.
cat > "$E2E_DIR/rewrite.sh" <<'SH'
#!/bin/sh
jq -c '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:{command:(.tool_input.command | gsub("(?<a>^|[ |;&])grep "; "\(.a)rtk grep "))}}}'
SH
# A confirm is asked about only as the whole command, so the stand-in hook is
# first shown to rewrite a command that holds grep, then run on the confirm
# itself; the ask's literal keeps the body's own grep (Inferred: design
# e2e_tests L109 with the whole-command rule of 2026-11-19).
TF_GREP=$(tf_payload Bash default "$E2E_REPO" "$(jq -cn '{command:"grep -v DEBUG log.txt"}')" | sh "$E2E_DIR/rewrite.sh" | jq -r .hookSpecificOutput.updatedInput.command)
e2e_expect_equal "rtk grep -v DEBUG log.txt" "$TF_GREP" "the stand-in hook's rewrite"
TF_NEW=$(tf_payload Bash default "$E2E_REPO" "$(jq -cn --arg c "flow-factory.sh confirm $TF_ID" '{command:$c}')" | sh "$E2E_DIR/rewrite.sh" | jq -r .hookSpecificOutput.updatedInput.command)
tf_run default "$TF_NEW"
tf_expect ask "default mode, the command the stand-in hook passed on"
case "$(tf_reason)" in *"$TF_INTENT_LINE"*"> Please run grep on the log."*) _e2e_result pass "the ask after the stand-in hook holds the same literal and body" ;; *) _e2e_result fail "the ask after the stand-in hook holds the same literal and body" ;; esac
e2e_expect_no_out "rtk grep"
tf_run default "flow-factory.sh confirm $TF_ID 2>&1 | rtk grep -v DEBUG"
tf_expect deny "default mode, a confirm piped into another command"
# The lookup runs in the payload's cwd, where this intent exists; after cd or
# env -C the engine would look elsewhere, so the call is denied with the
# terminal text, not asked about (decision of 2026-11-19 on the B9 review).
for C in "cd $E2E_DIR && flow-factory.sh confirm $TF_ID" "env -C $E2E_DIR flow-factory.sh confirm $TF_ID"; do
  tf_run default "$C"
  tf_expect deny "default mode, confirm after a change of directory: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
# The lookup fails: deny with the terminal text (R46).
for C in 'flow-factory.sh confirm issue-7-j1-4-99' 'flow-factory.sh confirm ../../x' 'flow-factory.sh confirm' "flow-factory.sh confirm \$ID"; do
  tf_run default "$C"
  tf_expect deny "default mode, a lookup that cannot succeed: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text for: $C"
done
printf 'x' >> "$(fe_factory_dir)/jobs/issue-7/outbox/$TF_ID.body.md"
tf_run default "flow-factory.sh confirm $TF_ID"
tf_expect deny "default mode, the body file changed (INTENT_CHANGED)"
# A status --intent that exits 0 but whose first line is not the INTENT line
# of this id (another id, or no INTENT line) shows no literal of this intent,
# so the call is denied (plan 2.3: the first line is `INTENT id=<id> ...`).
# A copy of the plugin whose flow-factory.sh is a stand-in; last in this
# scenario, since the copy stays in use.
for TF_OUT in "INTENT id=issue-7-j1-4-2 job=issue-7-j1 key=issueUpdate sha256=0" "status: ok"; do
  e2e_plugin_copy bin/flow-factory.sh "#!/bin/sh
echo '$TF_OUT'"
  tf_run default "flow-factory.sh confirm $TF_ID"
  tf_expect deny "default mode, status --intent exits 0 with the first line: $TF_OUT"
  e2e_expect_equal "$(tf_terminal "flow-factory.sh confirm $TF_ID")" "$(tf_reason)" "the deny text when the first line is: $TF_OUT"
done
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF6 TF7
if tf_want TF6; then
_flow_test_begin "tier-factory: approve-spec and the other person subcommands ask in default mode, and the asked list equals usage's Person group (TF6, TF7)"
tf_factory tf6-person-list
# Source: design person_channels L30 (approve-spec shows the spec hash, the
# head and the spec file path); plan 2.4 (`spec file: none recorded` when
# job.json has none); design github_writes_and_tiers L41 (the always-ask list
# equals the Person group flow-factory.sh usage prints, answer only with
# --text).
e2e_describe "factory directory present: approve-spec with --spec-hash and --head; the Person line of the plugin's own flow-factory.sh usage; each subcommand of that line, and each of the other groups, in default mode"
tf_run default 'flow-factory.sh approve-spec 7 --spec-hash abc123 --head 0123abcd'
tf_expect ask "approve-spec in default mode"
e2e_expect_out "spec_hash: abc123"
e2e_expect_out "head: 0123abcd"
e2e_expect_out "spec file: none recorded"
tf_run default 'flow-factory.sh approve-spec 7 --spec-hash=abc456'
tf_expect ask "approve-spec with --spec-hash=<h>"
e2e_expect_out "spec_hash: abc456"
e2e_expect_out "head: none"
e2e_run_bin bin/flow-factory.sh usage
TF_PERSON=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^Person: //p')
TF_OTHERS=$(printf '%s\n' "$E2E_OUT" | grep -E '^(Engine|Worker): ' | sed 's/^[A-Za-z]*: //' | tr '\n' ' ')
e2e_expect_equal "$TF_SUBS" "$TF_PERSON" "the Person line of usage is the design's Person group"
for S in $TF_PERSON; do
  case "$S" in
    answer) tf_run default 'flow-factory.sh answer NI-1 --text yes'; tf_expect ask "Person word $S with --text"
            tf_run default 'flow-factory.sh answer NI-1'; tf_expect none "Person word $S without --text" ;;
    confirm) tf_run default 'flow-factory.sh confirm issue-7-j1-4-1'; tf_expect deny "Person word $S is tiered (no record, so the lookup fails)" ;;
    *) tf_run default "flow-factory.sh $S 7"; tf_expect ask "Person word $S" ;;
  esac
done
for S in $TF_OTHERS question wait; do
  tf_run default "flow-factory.sh $S 7"
  tf_expect none "not a Person word: $S"
done
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF8
if tf_want TF8; then
_flow_test_begin "tier-factory: without jq a person subcommand is denied, and the untiered ones and the worker forms still run (TF8, R61)"
tf_factory tf8-nojq
# Source: R61 (no jq, factory directory present, no FLOW_FACTORY_*: confirm
# denied, status allowed); plan 2.4 "Without jq" (a person subcommand word,
# answer only with --text; in a worker, every text naming the files except
# the two worker forms); design person_channels L31 (no mode: deny).
e2e_describe "factory directory present, jq not on PATH: confirm, cancel through bash -c, answer --text and python3 _flow_factory.py reject outside a worker; the untiered subcommands in plain words; quoted, escaped and chained forms, a mention and an interpreter form; context --mode and cancel in a worker"
TF_NOJQ=$(e2e_path_without jq)
for C in 'flow-factory.sh confirm x' "bash -c 'flow-factory.sh cancel 7'" 'flow-factory.sh answer NI-1 --text yes' "python3 $TF_BIN/_flow_factory.py reject 7"; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect deny "no jq: $C"
done
for C in 'flow-factory.sh status' 'flow-factory.sh answer NI-1 --choice 1' 'flow-factory.sh next' \
         "$TF_BIN/flow-factory.sh status --intent x" 'flow-factory.sh wait --max-seconds 5' 'flow-factory.sh question q1 --prompt' \
         'flow-factory.sh probe --environment' '  flow-factory.sh next --executor interactive  '; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect none "no jq, untiered: $C"
done
# Plan 2.4: the jq-free path fails closed. Without jq the text cannot be read
# as program words, so outside a worker every command naming either file is
# denied unless it is, as the whole command, an untiered subcommand with
# plain words (decision of 2026-11-19 on the B9 review): a quote, a
# backslash or a $ anywhere, a chain, or a mention also deny.
for C in "flow-factory.sh con''firm x" 'flow-factory.sh "con"firm x' 'flow-factory.sh con\firm x' \
         "flow-factory.sh \$'\\x63onfirm' x" "flow-factory.sh answer NI-1 --te''xt yes" 'flow-factory.sh answer NI-1 --tex yes' \
         'flow-factory.sh question q1 --prompt "cancel it"' 'flow-factory.sh status; flow-factory.sh cancel 7' \
         'flow-factory.sh status && true' 'grep -n "flow-factory.sh reject" docs/' 'flow-factory.sh status $X' \
         'flow-factory.sh status > out.txt' 'bash flow-factory.sh status' "python3 $TF_BIN/_flow_factory.py status" \
         "flow-factory.sh answer NI-1 --choice 1 {--text,yes}" 'flow-factory.sh answer NI-1 --choice 1 ?-text yes' \
         "\"$TF_BIN/flow-factory\".sh cancel 7" "flow-factory.s''h cancel 7" "$TF_BIN/flow-factor\\y.sh cancel 7" \
         "$TF_BIN/flow-fac*.sh cancel 7" "$TF_BIN/flow-factor?.sh cancel 7" "python3 $TF_BIN/_flow_factory.p''y cancel 7" \
         "python3 -m _flow_fact''ory cancel 7" "$TF_BIN/flow-fac*.sh status" "bash -s cancel 7 < $TF_BIN/flow-fac*.sh"; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect deny "no jq, not a plain untiered command: $C"
done
tf_run "PATH=$TF_NOJQ" default 'ls *.sh'
tf_expect none "no jq: a pattern that is not the program"
# The deny shows the command as written (plan 2.4: the terminal text names
# the command): the JSON escapes \" and \\ are read back, and the value is
# not cut at an escaped quote.
for C in 'flow-factory.sh question q1 --prompt "cancel it" --x' 'flow-factory.sh "cancel" 7' 'flow-factory.sh can\cel 7'; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect deny "no jq, the deny text: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "no jq: the deny shows the whole command: $C"
done
# The same over 1 KB, where the command is read back and the deny text
# escaped in one pass each (the fourth B9 review, findings 1 and 4): quotes,
# backslashes, a backslash before an n (JSON's \\n, never a line end), a
# tab, a carriage return and a line end come back as written, with jq and
# without it.
TF_PAD=$(printf 'b%.0s' $(seq 1 1100))
for C in "echo $TF_PAD; flow-factory.sh feedback 7 \"cancel \\\"it\\\"\"" "echo $TF_PAD; flow-factory.sh feedback 7 'a\\nb'" \
         "echo '$TF_PAD'"$'\t'"x\\\\y"$'\r'$'\n''flow-factory.sh can\cel 7'; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect deny "no jq, the deny text over 1 KB: ${C:0:40}"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "no jq: the deny shows the whole command over 1 KB: ${C:0:40}"
  tf_run auto "$C"
  tf_expect deny "jq, auto mode, the deny text over 1 KB: ${C:0:40}"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "jq: the deny shows the whole command over 1 KB: ${C:0:40}"
done
# A long command is decided in time: a 16 KB commit message in a heredoc
# that names bin/flow-factory.sh is denied without jq, the whole command
# shown, within 5 seconds (it took over 15 before the deny text was escaped
# in one pass).
TF_MSG=$(printf 'line of text abc %.0s\n' $(seq 1 900))
TF_HEREDOC="git commit -F - <<'EOF'
mention bin/flow-factory.sh
$TF_MSG
EOF"
tf_timed "PATH=$TF_NOJQ" default "$TF_HEREDOC"
tf_expect deny "no jq: a 16 KB heredoc naming bin/flow-factory.sh"
e2e_expect_equal "$(tf_terminal "$TF_HEREDOC")" "$(tf_reason)" "no jq: the deny shows the whole 16 KB command"
e2e_expect_equal yes "$([ "${TF_SECS:-99}" -lt 5 ] && echo yes || echo "no (${TF_SECS:-?} s)")" "no jq: the 16 KB command decided within 5 seconds"
# A JSON escape the hook does not read back without jq (\u), or two command
# keys, leave the command unknown: the deny says so instead of showing JSON.
TF_UNREAD_TEXT='run it in a terminal outside Claude Code: the command, which this hook could not read without jq'
e2e_run_hook "PATH=$TF_NOJQ" "$TF_HOOK" "{\"session_id\":\"s-1\",\"cwd\":\"$E2E_REPO\",\"permission_mode\":\"default\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"flow-factory.sh can\\u0063el 7\"}}"
tf_expect deny "no jq: a \\u escape in the command"
e2e_expect_equal "$TF_UNREAD_TEXT" "$(tf_reason)" "no jq: the deny text for a \\u escape"
# A payload with two command keys: jq reads the last one, so the first one
# (here an untiered command) cannot be taken for the command.
e2e_run_hook "PATH=$TF_NOJQ" "$TF_HOOK" "{\"session_id\":\"s-1\",\"cwd\":\"$E2E_REPO\",\"permission_mode\":\"default\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"flow-factory.sh status\",\"command\":\"flow-factory.sh cancel 7\"}}"
tf_expect deny "no jq: a payload with two command keys"
e2e_expect_equal "$TF_UNREAD_TEXT" "$(tf_reason)" "no jq: the deny text for two command keys"
for C in "\"$TF_BIN/flow-factory\".sh status" "$TF_BIN/flow-fac*.sh status" "flow-factory.s''h context --mode"; do
  tf_run "PATH=$TF_NOJQ" FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect deny "no jq, worker: a quoted or patterned script name: $C"
done
tf_run "PATH=$TF_NOJQ" FLOW_FACTORY_JOB=issue-7-j1 default 'ls *.sh'
tf_expect none "no jq, worker: a pattern that is not the program"
tf_run "PATH=$TF_NOJQ" FLOW_FACTORY_JOB=issue-7-j1 default 'flow-factory.sh context --mode'
tf_expect none "no jq, worker: context --mode"
tf_run "PATH=$TF_NOJQ" FLOW_FACTORY_JOB=issue-7-j1 default 'flow-factory.sh status'
tf_expect deny "no jq, worker: status"
tf_run "PATH=$TF_NOJQ" FLOW_FACTORY_JOB=issue-7-j1 default 'flow-factory.sh context --mode; flow-factory.sh cancel 1'
tf_expect deny "no jq, worker: a chain after context --mode"
# Without jq flow.factory.enabled cannot be read (cascade-resolve.sh needs
# jq), so the comment-post deny counts the factory as enabled (Inferred).
tf_run "PATH=$TF_NOJQ" default 'gh issue comment 5 --body "/flow-factory cancel issue-5-j1"'
tf_expect deny "no jq: a comment post naming /flow-factory"
tf_run "PATH=$TF_NOJQ" default 'gh issue comment 5 --body "see /flow-factory docs" --dry-run && ls docs'
tf_expect deny "no jq: a post with /flow-factory anywhere in it"
tf_run "PATH=$TF_NOJQ" default 'ls /flow-factory-notes'
tf_expect none "no jq: /flow-factory text with no post"
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF9
if tf_want TF9; then
_flow_test_begin "tier-factory: a Bash command naming the absolute factory directory is denied in every session kind, and only that directory (TF9, R49, R80)"
tf_factory tf9-directory
tf_other
# Source: design github_writes_and_tiers L39 (Bash naming the resolved
# absolute factory directory denied; `ls src/outbox/` elsewhere is not); R80
# (an ordinary default-mode session, and a worker whose FLOW_FACTORY_MAIN
# names the checkout while its cwd is another repository); plan 2.4 (a deny
# wins over an ask).
e2e_describe "the factory repository: cat a job.json by the built and the physical path, by a .. path, through a link named factory and in another case; a sibling folder factory2; an ask and a deny in one command; a worker with FLOW_FACTORY_MAIN and its cwd in another repository; ls src/outbox/ in that other repository"
mkdir -p "$E2E_REPO/.flow/factory2"
tf_run default "cat $TF_F/jobs/issue-5/job.json"
tf_expect deny "ordinary session, the built path"
tf_run default "cat $TF_FP/jobs/issue-5/job.json"
tf_expect deny "ordinary session, the physical path"
tf_run default "ls '$TF_F'"
tf_expect deny "ordinary session, the folder itself in quotes"
tf_run default "ls $E2E_REPO/.flow/factory2/"
tf_expect none "a sibling folder whose name starts with factory"
# Bash removes quotes and backslashes before the program sees the path.
for C in "cat $E2E_REPO/.flow/fac''tory/jobs/issue-5/job.json" "cat $E2E_REPO/.flow/\"factory\"/jobs/issue-5/job.json" "cat $E2E_REPO/.flow/fact\\ory/x"; do
  tf_run default "$C"
  tf_expect deny "ordinary session, a quoted or escaped spelling of the folder: $C"
done
# The directory is compared by identity (device and inode), not spelling
# (decision of 2026-11-19 on the B9 review): a .. path, a link to it and, on
# a volume that ignores case, another case all reach it.
tf_run default "cat $E2E_REPO/src/../.flow/factory/jobs/issue-5/job.json"
tf_expect deny "ordinary session, a .. path"
# tier-gate.sh reaches these rules only for a command whose text has
# /factory in it, so the link is named factory as well.
mkdir -p "$E2E_DIR/links"
ln -s "$TF_F" "$E2E_DIR/links/factory"
tf_run default "cat $E2E_DIR/links/factory/jobs/issue-5/job.json"
tf_expect deny "ordinary session, a link to the folder"
tf_run default "cat --file=$E2E_DIR/links/factory/jobs/issue-5/job.json"
tf_expect deny "ordinary session, a link to the folder after ="
# A link to a folder inside the factory, then `..`: only the path as written
# reaches the factory (the text with `..` applied names the link's parent).
ln -s "$TF_F/jobs" "$E2E_DIR/links/jobs"
tf_run default "cat $E2E_DIR/links/jobs/../x/factory"
tf_expect deny "ordinary session, a link into the folder followed by .."
# tier-gate.sh reaches these rules for /factory in any case.
for TF_P in "$E2E_REPO/.FLOW/factory" "$E2E_REPO/.flow/Factory" "$E2E_REPO/.flow/FACTORY"; do
  if [ "$TF_P" -ef "$TF_F" ]; then
    tf_run default "cat $TF_P/jobs/issue-5/job.json"
    tf_expect deny "ordinary session, the folder in another case (this volume ignores case): $TF_P"
  else
    tf_run default "cat $TF_P/jobs/issue-5/job.json"
    tf_expect none "ordinary session, another folder in another case (this volume keeps case): $TF_P"
  fi
done
tf_run default "flow-factory.sh cancel 7; cat $TF_F/jobs/issue-5/job.json"
tf_expect deny "an ask and a deny in one command: the deny"
tf_run FLOW_FACTORY_JOB=issue-5-j1 "FLOW_FACTORY_MAIN=$E2E_REPO" default "cat $TF_F/jobs/issue-5/job.json" "$TF_OTHER"
tf_expect deny "worker in another repository, FLOW_FACTORY_MAIN names the checkout (R80)"
mkdir -p "$TF_OTHER/src/outbox"
tf_run default 'ls src/outbox/' "$TF_OTHER"
tf_expect none "ls src/outbox/ in a repository without a factory (R49)"
tf_run default "ls $TF_OTHER/.flow/factory/" "$TF_OTHER"
tf_expect none "a factory path in a repository without a factory"
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF10
if tf_want TF10; then
_flow_test_begin "tier-factory: a comment post naming /flow-factory is denied when the factory is enabled, and only then (TF10, R79)"
tf_factory tf10-comment-post
tf_other
# Source: design github_writes_and_tiers L40 (gh issue comment, gh pr comment
# and gh api to a comments or reviews endpoint naming /flow-factory, when
# flow.factory.enabled is true); R79 (not denied with it off, nor in a
# repository with no factory, where tier-gate decides them as issueUpdate).
e2e_describe "the three posts of R79 and a review post: with flow.factory.enabled true in the factory repository, with it false, and with it true in a repository with no factory; a post without /flow-factory with the factory enabled"
TF_POSTS=('gh issue comment 5 --body "/flow-factory cancel issue-5-j1"' 'gh pr comment 5 --body "/flow-factory reject issue-5-j1"' 'gh api repos/o/r/issues/5/comments -f body="/flow-factory retry issue-5-j1"' 'gh api --method POST repos/o/r/pulls/5/reviews -f body="/flow-factory retry issue-5-j1"')
for C in "${TF_POSTS[@]}"; do
  tf_run default "$C"
  case "$(tf_decision)" in deny) _e2e_result fail "factory disabled, not denied: $C" ;; *) _e2e_result pass "factory disabled, not denied: $C" ;; esac
done
fe_enable
for C in "${TF_POSTS[@]}"; do
  tf_run default "$C"
  tf_expect deny "factory enabled: $C"
done
tf_run FLOW_FACTORY_JOB=issue-5-j1 default "${TF_POSTS[0]}"
tf_expect deny "factory enabled, a worker"
tf_run default 'gh issue comment 5 --body "thanks"'
case "$(tf_decision)" in deny) _e2e_result fail "factory enabled, a post without /flow-factory is not denied" ;; *) _e2e_result pass "factory enabled, a post without /flow-factory is not denied" ;; esac
for C in "${TF_POSTS[@]}"; do
  tf_run default "$C" "$TF_OTHER"
  case "$(tf_decision)" in deny) _e2e_result fail "no factory, not denied: $C" ;; *) _e2e_result pass "no factory, not denied: $C" ;; esac
done
fi

# ---------------------------------------------------------------- TF11
if tf_want TF11; then
_flow_test_begin "tier-factory: in a repository with no factory directory and no FLOW_FACTORY_*, only the session rules run (TF11)"
fe_new tf11-not-sourced
e2e_repo main
# Source: design e2e_tests L118 (not sourced for a command that has nothing
# of the factory in it); plan B11 step 2 and decisions
# q-20261124T182001Z-5db5c0 (the person-call rule and the mode record run
# for every session payload with factory text, in any repository; the rest
# of tier-factory.sh keeps the in-a-factory gate).
e2e_describe "no factory directory, no FLOW_FACTORY_*: a command with no factory text with xtrace on; cancel in auto mode; a comment post naming /flow-factory with the factory enabled"
tf_run SHELLOPTS=xtrace auto 'git status --short'
tf_expect none "a command with no factory text"
e2e_expect_err_lacks "lib/tier-factory.sh"
tf_run auto 'flow-factory.sh cancel 7'
tf_expect deny "cancel in auto mode with no factory folder"
e2e_expect_equal "$(tf_terminal 'flow-factory.sh cancel 7')" "$(tf_reason)" "the deny text"
fe_enable
tf_run default 'gh issue comment 7 --body "/flow-factory cancel"'
tf_expect none "rule 3 keeps the in-a-factory gate"
# Plan 2.4: the rules read program words; a parser that does not load leaves
# them unable to tell a call from a mention, so the command is denied.
mkdir -p "$E2E_REPO/.flow/factory"
e2e_plugin_copy hooks/scripts/lib/command-parse.sh 'return 1'
tf_run default 'flow-factory.sh status'
tf_expect deny "factory directory, the parser fails to load"
e2e_expect_out "command-parse.sh"
fi

# ---------------------------------------------------------------- TF12
if tf_want TF12; then
_flow_test_begin "factory-state-guard: Write, Edit and NotebookEdit under the factory directory are denied, from FLOW_FACTORY_MAIN in a worker; every other write is allowed (TF12, R84)"
tf_factory tf12-state-guard
tf_other
# Source: design person_channels L48 (deny under <main checkout>/<runtime
# dir>/factory; exit at once when FLOW_FACTORY_MAIN is unset and the cwd's
# repository has no factory directory; FLOW_FACTORY_MAIN in a worker; allow
# when the directory cannot be resolved); R84; design e2e_tests L110.
e2e_describe "the factory repository: each tool under the factory by an absolute, a physical, a relative and a .. path, and outside it; without jq by an absolute and a relative path; by another case of a folder on the path; a linked worktree; a repository with no factory; FLOW_FACTORY_MAIN naming no folder; a worker in another repository with FLOW_FACTORY_MAIN"
for T in Write:file_path Edit:file_path NotebookEdit:notebook_path; do
  tf_guard "${T%%:*}" "${T#*:}" "$TF_F/jobs/issue-5/job.json"
  tf_expect deny "${T%%:*} under the factory, absolute"
done
tf_guard Write file_path "$TF_FP/jobs/issue-5/new.json"
tf_expect deny "Write under the factory, physical path"
tf_guard Write file_path ".flow/factory/jobs/issue-5/job.json"
tf_expect deny "Write under the factory, relative to the cwd"
tf_guard Write file_path "$E2E_REPO/src/../.flow/factory/x.json"
tf_expect deny "Write under the factory through .."
tf_guard Write file_path "$TF_F"
tf_expect deny "Write to the factory folder itself"
tf_guard Write file_path "$E2E_REPO/.flow/factory2/x.json"
tf_expect none "Write to a sibling folder factory2"
tf_guard Write file_path "$E2E_REPO/src/a.txt"
tf_expect none "Write outside the factory"
mkdir -p "$E2E_REPO/src"
printf '{}\n' > "$TF_F/jobs/issue-5/job.json"
ln -s "$TF_F/jobs/issue-5/job.json" "$E2E_REPO/src/link.json"
tf_guard Write file_path "$E2E_REPO/src/link.json"
tf_expect deny "Write to a link outside that points into the factory"
# A link followed by `..`: the kernel follows the link first and applies the
# `..` to where it leads (os.path.realpath does the same), so L/../y.json with
# L pointing at the factory's jobs folder is the factory's y.json. The header
# of the guard says a `..` and a link into the factory reach the same place.
ln -s "$TF_F/jobs" "$E2E_REPO/L"
ln -s .flow/factory/jobs "$E2E_REPO/R"
ln -s L "$E2E_REPO/L2"
for P in "$E2E_REPO/L/../y.json" L/../job.json "$E2E_REPO/R/../y.json" R/../y.json L2/../y.json \
         L/issue-5/../../y.json "$E2E_REPO/L/new/../../y.json" L/new/deeper/../../../y.json; do
  tf_guard Write file_path "$P"
  tf_expect deny "Write through a link and then ..: $P"
done
# The same shape that leads outside the factory is allowed.
mkdir -p "$TF_OTHER/sub"
ln -s "$TF_OTHER/sub" "$E2E_REPO/O"
for P in "$E2E_REPO/O/../x.json" O/../x.json O/new/../../x.json; do
  tf_guard Write file_path "$P"
  tf_expect none "Write through a link and then .. to a place outside the factory: $P"
done
TF_NOJQ=$(e2e_path_without jq)
tf_guard "PATH=$TF_NOJQ" Write file_path "$TF_F/jobs/issue-5/job.json"
tf_expect deny "no jq: a payload naming the factory directory"
tf_guard "PATH=$TF_NOJQ" Write file_path "$E2E_REPO/src/b.txt"
tf_expect none "no jq: a write outside the factory"
# Without jq the payload text is also matched for the factory directory
# relative to the repository top (decision of 2026-11-19 on the B9 review).
for P in .flow/factory/jobs/issue-5/job.json .flow/factory ../repo/.flow/factory/x.json \
         ./.flow//factory/x.json .flow/./factory/x.json .flow/.//./factory/x.json .FLOW/factory/x.json .flow/Factory \
         "$E2E_REPO//.flow/factory/x.json" "$E2E_REPO/.flow/./FACTORY/x.json"; do
  tf_guard "PATH=$TF_NOJQ" Write file_path "$P"
  tf_expect deny "no jq: a path naming the factory: $P"
done
# A JSON escape of / (a payload jq would read as .flow/factory/x.json).
e2e_run_hook "PATH=$TF_NOJQ" "$TF_GUARD" "{\"cwd\":\"$E2E_REPO\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\".flow\\/factory\\/x.json\",\"content\":\"x\"}}"
tf_expect deny "no jq: a path naming the factory with \\/ escapes"
for P in .flow/factory2/x.json src/factory/x.json .flow//factory2/x.json "$E2E_REPO/.flow/factory2/x.json" "$E2E_REPO/.flow/factory.bak/x.json"; do
  tf_guard "PATH=$TF_NOJQ" Write file_path "$P"
  tf_expect none "no jq: a path naming another folder: $P"
done
# A runtime directory that is a link to a folder whose name has capitals:
# without jq the factory's physical path is matched in any case, as the
# payload text is.
mkdir -p "$E2E_DIR/Real/FlowData/factory/jobs"
( _e2e_git_env; cd "$E2E_DIR" && git init -q linkrepo ) || _flow_assert_fail "$E2E_NAME: could not make the linked repository"
ln -s "$E2E_DIR/Real/FlowData" "$E2E_DIR/linkrepo/.flow"
TF_LP=$(cd "$E2E_DIR/Real/FlowData/factory" && pwd -P)
for P in "$E2E_DIR/Real/FlowData/factory/jobs/x" "$TF_LP/jobs/x"; do
  tf_guard "PATH=$TF_NOJQ" "FLOW_FACTORY_MAIN=$E2E_DIR/linkrepo" Write file_path "$P"
  tf_expect deny "no jq, a linked runtime directory: the factory's physical path: $P"
done
# The directory is compared by identity (decision of 2026-11-19): on a
# volume that ignores case, another case of a folder on the path is the
# factory itself.
for P in "$E2E_REPO/.FLOW/factory/x.json" "$E2E_REPO/.flow/Factory/x.json" "$E2E_REPO/.flow/FACTORY"; do
  tf_guard Write file_path "$P"
  if [ "$E2E_REPO/.FLOW" -ef "$E2E_REPO/.flow" ]; then
    tf_expect deny "Write by another case of the path (this volume ignores case): $P"
  else
    tf_expect none "Write by another case of the path (this volume keeps case): $P"
  fi
done
( _e2e_git_env; cd "$E2E_REPO" && git worktree add -q -b wt "$E2E_DIR/linked" ) || _flow_assert_fail "$E2E_NAME: no worktree"
tf_guard Edit file_path "$TF_F/jobs/issue-5/job.json" "$E2E_DIR/linked"
tf_expect deny "Edit from a linked worktree of the factory repository"
tf_guard Write file_path "$TF_OTHER/.flow/factory/x.json" "$TF_OTHER"
tf_expect none "a repository with no factory directory"
tf_guard "FLOW_FACTORY_MAIN=$E2E_DIR/no-such" FLOW_FACTORY_JOB=issue-5-j1 Write file_path "$TF_F/x.json" "$TF_OTHER"
tf_expect none "FLOW_FACTORY_MAIN naming no folder: cannot resolve, allowed"
for T in Write:file_path Edit:file_path NotebookEdit:notebook_path; do
  tf_guard "FLOW_FACTORY_MAIN=$E2E_REPO" FLOW_FACTORY_JOB=issue-5-j1 "${T%%:*}" "${T#*:}" "$TF_F/jobs/issue-5/job.json" "$TF_OTHER"
  tf_expect deny "worker in another repository, ${T%%:*} under the factory (R84)"
done
tf_guard "FLOW_FACTORY_MAIN=$E2E_REPO" FLOW_FACTORY_JOB=issue-5-j1 Write file_path "$TF_OTHER/src/a.txt" "$TF_OTHER"
tf_expect none "worker in another repository, a write outside the factory (R84)"
fi

# ---------------------------------------------------------------- TF13
if tf_want TF13; then
_flow_test_begin "hooks.json registers factory-state-guard.sh on PreToolUse for Write, Edit and NotebookEdit only (TF13)"
fe_new tf13-registered
e2e_repo main
# Source: design e2e_tests L118; plan B9 test plan (one PreToolUse entry whose
# matcher, anchored at both ends, matches Write, Edit and NotebookEdit and not
# Bash).
e2e_describe "hooks.json of the plugin under test, read with jq"
TF_HJ="$E2E_ACTIVE_PLUGIN/hooks/hooks.json"
e2e_expect_equal 1 "$(jq '[.hooks.PreToolUse[] | select(any(.hooks[]; .command | test("/factory-state-guard\\.sh$")))] | length' "$TF_HJ")" "PreToolUse entries running the state guard"
e2e_expect_equal 1 "$(jq '[.hooks[][] | select(any(.hooks[]; .command | test("factory-state-guard")))] | length' "$TF_HJ")" "entries running the state guard under any event"
TF_M=$(jq -r '.hooks.PreToolUse[] | select(any(.hooks[]; .command | test("/factory-state-guard\\.sh$"))) | .matcher' "$TF_HJ")
for T in Write Edit NotebookEdit Bash; do
  e2e_expect_equal "$( [ "$T" = Bash ] && echo false || echo true)" "$(jq -nr --arg m "$TF_M" --arg t "$T" '$t | test("^(" + $m + ")$")')" "the matcher matches $T"
done
e2e_expect_equal yes "$([ -x "$E2E_ACTIVE_PLUGIN/$TF_GUARD" ] && echo yes || echo no)" "the state guard is executable"
fi

# ---------------------------------------------------------------- TF14
if tf_want TF14; then
_flow_test_begin "verify-task-completion: in a factory worker (FLOW_FACTORY_DIRECTIVE set) a dirty completion is warned about, not refused, and nothing is written (TF14, plan B16)"
tf_factory tf14-task-warn
# Source: plan B16 outline and test plan (with FLOW_FACTORY_DIRECTIVE set,
# verify-task-completion warns instead of refusing; without it, the refusal as
# today; no counter and no write anywhere, so nothing under the factory
# directory); design factory_mode_in_commands L43 ("testing.taskCompletionGate
# | warn" for a factory worker) and L164 (the P2 fallback is
# verify-task-completion warn); person_channels L48 (the engine is the only
# writer under the factory directory). The warn text is the hook's warn mode,
# which its header gives as the block text prefixed "WARNING (stop allowed)"
# with exit 0. Set but empty counts as unset (task text for B16). The
# directive path names no file, as in the P2 worker (journal, B15 worker
# variables): only whether the variable is set is read.
e2e_describe "a file written outside the runtime directory and logged by log-file-changes.sh, with no quality run: TaskCompleted without the variable, then five times with FLOW_FACTORY_DIRECTIVE naming a missing file, then with it empty, then with the project setting block and with it off; the repository, HOME, the state dir and TMPDIR are listed with each file's sha256 before and after the warned completions"
TF_ST="$E2E_DIR/state"; TF_TMP="$E2E_DIR/tmp"
mkdir -p "$TF_ST" "$TF_TMP" "$E2E_REPO/src"
TF_DIRECTIVE="$E2E_DIR/area/directive.json"
printf 'x = 1\n' > "$E2E_REPO/src/app.txt"
e2e_run_hook "FLOW_STATE_DIR=$TF_ST" "TMPDIR=$TF_TMP" hooks/scripts/log-file-changes.sh \
  "$(jq -nc --arg cwd "$E2E_REPO" --arg p "$E2E_REPO/src/app.txt" '{session_id:"s-14",cwd:$cwd,hook_event_name:"PostToolUse",tool_name:"Write",tool_input:{file_path:$p}}')"
e2e_expect_equal 0 "$E2E_RC" "log-file-changes.sh exit status"
TF_TASK=$(jq -nc --arg cwd "$E2E_REPO" '{session_id:"s-14",cwd:$cwd,hook_event_name:"TaskCompleted",task_id:"1",task_subject:"ship it"}')
# tf_task [NAME=value ...] — the gate on the dirty completion.
tf_task() { e2e_run_hook "FLOW_STATE_DIR=$TF_ST" "TMPDIR=$TF_TMP" "$@" hooks/scripts/verify-task-completion.sh "$TF_TASK"; }
# tf_tree — every path under the folders the gate could write to, with the
# sha256 of each regular file.
tf_tree() {
  local d
  for d in "$E2E_REPO" "$E2E_HOME" "$TF_ST" "$TF_TMP"; do
    ( cd "$d" && find . | LC_ALL=C sort | while IFS= read -r p; do
        if [ -f "$p" ] && [ ! -L "$p" ]; then printf '%s %s %s\n' "$d" "$p" "$(_e2e_sha256 "$p")"; else printf '%s %s\n' "$d" "$p"; fi
      done )
  done
}
tf_task
e2e_expect_equal 2 "$E2E_RC" "no FLOW_FACTORY_DIRECTIVE: exit status (refused, as today)"
e2e_expect_err "Task 'ship it' cannot be completed: 1 file(s) changed since the last passing quality run"
e2e_expect_err_lacks "WARNING"
TF_REFUSAL=$E2E_ERR
TF_BEFORE=$(tf_tree)
TF_FBEFORE=$(cd "$TF_F" && find . | LC_ALL=C sort)
for TF_I in 1 2 3 4 5; do
  tf_task "FLOW_FACTORY_DIRECTIVE=$TF_DIRECTIVE"
  e2e_expect_equal "0" "$E2E_RC" "FLOW_FACTORY_DIRECTIVE set, completion $TF_I: exit status"
  e2e_expect_equal "WARNING (stop allowed): $TF_REFUSAL" "$E2E_ERR" "FLOW_FACTORY_DIRECTIVE set, completion $TF_I: stderr is the refusal text prefixed as warn mode prefixes it"
  e2e_expect_equal "" "$E2E_OUT" "FLOW_FACTORY_DIRECTIVE set, completion $TF_I: stdout"
done
e2e_expect_equal "$TF_FBEFORE" "$(cd "$TF_F" && find . | LC_ALL=C sort)" "the paths under the scratch repository's .flow/factory after the warned completions"
# The paths that differ, each with < (gone or changed) or > (new or changed).
e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_BEFORE") <(tf_tree) | grep '^[<>]')" "the paths under the repository, HOME, the state dir and TMPDIR that the warned completions added, removed or changed"
e2e_expect_equal no "$([ -e "$TF_DIRECTIVE" ] || [ -e "$E2E_DIR/area" ] && echo yes || echo no)" "the directive path or its folder exists"
tf_task "FLOW_FACTORY_DIRECTIVE="
e2e_expect_equal "2 yes" "$E2E_RC $([ "$E2E_ERR" = "$TF_REFUSAL" ] && echo yes || echo no)" "FLOW_FACTORY_DIRECTIVE set but empty: exit status, and stderr is the refusal text"
# The same block case set in the project's settings file instead of taken
# from the plugin's settings.json, which already sets block: the worker still
# warns (design factory_mode_in_commands L43 sets the factory's value over
# it). It repeats the five completions above and guards nothing they do not.
mkdir -p "$E2E_REPO/.claude"
printf '{"testing": {"taskCompletionGate": "block"}}\n' > "$E2E_REPO/.claude/settings.flow.json"
tf_task
e2e_expect_equal 2 "$E2E_RC" "project block, no variable: exit status"
TF_REFUSAL=$E2E_ERR
tf_task "FLOW_FACTORY_DIRECTIVE=$TF_DIRECTIVE"
e2e_expect_equal "0 yes" "$E2E_RC $([ "$E2E_ERR" = "WARNING (stop allowed): $TF_REFUSAL" ] && echo yes || echo no)" "project block, FLOW_FACTORY_DIRECTIVE set: exit status, and stderr is the warning"
# Inferred (factory_mode_in_commands L43 names warn only in place of a
# refusal): off still evaluates nothing.
printf '{"testing": {"taskCompletionGate": "off"}}\n' > "$E2E_REPO/.claude/settings.flow.json"
tf_task "FLOW_FACTORY_DIRECTIVE=$TF_DIRECTIVE"
e2e_expect_equal "0 ''" "$E2E_RC '$E2E_ERR'" "project off, FLOW_FACTORY_DIRECTIVE set: exit status and stderr"
# The platform probe reads the fallback from this line itself, not from the
# variable's name, which the script's comments also hold (journal B15,
# design-step D-30 for the three variables).
e2e_expect_equal 1 "$(grep -Fxc '[ "$MODE" = "block" ] && [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] && MODE="warn"' "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh")" "how many times the hook script has its factory warn fallback line, the line the platform probe reads"
fi

# ---------------------------------------------------------------- TF15
if tf_want TF15; then
_flow_test_begin "tier-factory: a worker's git may name only git-upload-pack as the remote side's program (TF15, plan B10)"
tf_factory tf15-upload-pack
# Source: decisions "--upload-pack" (the worker's git guard allows only
# git-upload-pack; Claude Code's own fetches are not guarded) and plan B10's
# test plan, one payload per program and option of the engine's
# GIT_FETCH_PROGRAM_OPTS (fetch, pull and clone --upload-pack, ls-remote
# --upload-pack and --exec, clone -u, fetch-pack --upload-pack and --exec,
# archive --exec), each long option by any prefix git takes and clone's -u
# inside a bundle, as git_fetch_names_program reads them. fetch-pack's two
# options and archive's --exec are those of `git help fetch-pack` and
# `git archive -h` in git 2.55.0; archive's usual program is
# git-upload-archive, which the one allowed word denies like any other; plus a remote.<name>.uploadpack key from -c, --config or
# GIT_CONFIG_KEY_<n>. None of these names a factory file.
e2e_describe "FLOW_FACTORY_JOB set: git calls naming git-upload-pack allowed; each spelling naming /tmp/x denied; the same calls with no worker variable untouched; one denied call without jq; the hook's program list against the engine's"
for C in 'git fetch --upload-pack=git-upload-pack origin' 'git fetch --upload-pack git-upload-pack origin' \
         'git ls-remote --exec=git-upload-pack origin' 'git clone -u git-upload-pack u d' \
         'git fetch origin' 'git status' 'git add -u' 'git log --exec x' "git rebase --exec 'make test' main" \
         'git clone -bupstream u d' 'git fetch origin -- --upload-pack=/tmp/x' \
         'git fetch-pack --upload-pack=git-upload-pack r' 'git fetch-pack --exec=git-upload-pack r' \
         'git archive HEAD' 'git archive --remote=r HEAD' 'git archive --remote r --format=zip HEAD' \
         'git archive --remote=r --exec=git-upload-pack HEAD' 'git archive --remote r --exec git-upload-pack HEAD'; do
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect none "allowed in a worker: $C"
done
TF15_DENY=('git fetch --upload-pack=/tmp/x' 'git fetch --upload-pack /tmp/x' 'git pull --upload-pack=/tmp/x'
  'git ls-remote --upload-pack=/tmp/x' 'git ls-remote --exec=/tmp/x' 'git clone --upload-pack=/tmp/x u d'
  'git clone -u /tmp/x u d' 'git -c remote.origin.uploadpack=/tmp/x fetch' 'git fetch --upload=/tmp/x'
  'git clone -qu /tmp/x u d' 'git clone --config remote.origin.uploadpack=/tmp/x u d'
  'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.origin.uploadpack GIT_CONFIG_VALUE_0=/tmp/x git fetch'
  'git fetch --upload-pack=git-upload-pack --upload-pack=/tmp/x' 'timeout 5 git fetch --upload-pack=/tmp/x'
  "bash -c 'git fetch --upload-pack=/tmp/x'" 'git -C sub fetch --upload-pack=/tmp/x' 'git fetch --upload-pack="$P"'
  'git fetch "--upload-pack=git-upload-pack /tmp/x"' 'git clone -qu/tmp/x u d' 'git -c remote.origin.UploadPack=/tmp/x fetch'
  'env -u git git fetch --upload-pack=/tmp/x' 'g""it fetch --upload=/tmp/x'
  'git fetch-pack --upload-pack=/tmp/x r' 'git fetch-pack --exec=/tmp/x r'
  'git fetch-pack --upload-pack=git-upload-pack --exec=/tmp/x r' 'git fetch-pack --upl=/tmp/x r'
  'git archive --remote=r --exec=/tmp/x HEAD' 'git archive --remote r --exec /tmp/x HEAD'
  'git archive --remote=r --ex=/tmp/x HEAD' 'git archive --remote=r --exec=git-upload-archive HEAD'
  "git fetch-pack r 'x" "git archive --remote=r 'x")
for C in "${TF15_DENY[@]}"; do
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$C"
  tf_expect deny "denied in a worker: $C"
done
TF15_REASON=$(tf_reason)
e2e_expect_equal yes "$([[ $TF15_REASON == *git-upload-pack* ]] && echo yes || echo no)" "the deny reason names git-upload-pack, the one program allowed"
tf_run FLOW_FACTORY_DIRECTIVE=issue-7-j1-intake-1 default 'git fetch --upload=/tmp/x'
tf_expect deny "FLOW_FACTORY_DIRECTIVE alone makes a worker"
tf_run "PATH=$(e2e_path_without jq)" FLOW_FACTORY_JOB=issue-7-j1 default 'git clone -qu /tmp/x u d'
tf_expect deny "without jq, in a worker"
for C in "${TF15_DENY[@]}"; do
  tf_run default "$C"
  tf_expect none "untouched outside a worker: $C"
done
# A wrapper's value that is git leaves rule 4's reading of a person call
# where it was (the ask of design person_channels L23 for a wrapped call).
for C in 'sudo -u git flow-factory.sh cancel 7' 'env -u git flow-factory.sh cancel 7'; do
  tf_run default "$C"
  tf_expect ask "outside a worker, a person call behind a wrapper whose value is git: $C"
done
# The list test: the hook's own list, printed by sourcing the library, and
# the engine's GIT_FETCH_PROGRAM_OPTS, each as <program>:<options>, the lines
# sorted as whole lines on both sides (fetch-pack: sorts before fetch:).
_e2e_exec /bin/bash -c '. "$1" && for e in $_TF_GIT_PROGRAM_OPTS; do printf "%s\n" "$e"; done | LC_ALL=C sort' tf15-list \
  "$E2E_ACTIVE_PLUGIN/hooks/scripts/lib/tier-factory.sh"
TF15_SHELL=$E2E_OUT
fe_py "import _flow_factory as F
for e in sorted(k + ':' + ','.join(v) for k, v in F.GIT_FETCH_PROGRAM_OPTS.items()): print(e)"
e2e_expect_equal "$E2E_OUT" "$TF15_SHELL" "the hook's list of programs and options equals the engine's GIT_FETCH_PROGRAM_OPTS"
e2e_expect_equal no "$([ -z "$TF15_SHELL" ] && echo yes || echo no)" "the hook's list is empty"
# The rule test: the same git calls through the hook in a worker and through
# the engine's git_fetch_names_program, which the probe's git shim and the
# workers' gh and git stand-in use. Each line is <expected> <call>, the
# expected value from decisions "--upload-pack" (the plain word
# git-upload-pack is the one program allowed, for every option of the list
# and every occurrence; a missing, empty or other value names a program):
# allow / no on the engine side for a call naming no other program, deny /
# yes for one that does. Plain words only (the hook also denies an
# expansion, which the engine never sees), and no remote.<name>.uploadpack
# key (the hook denies the text whatever its value, the engine reads it from
# the config). archive and fetch-pack follow the same rule here, though the
# engine counts any call to either as a write, since neither is a read.
cat > "$E2E_DIR/tf15-rule.txt" <<'EOF'
allow git fetch --upload-pack=git-upload-pack --depth 1 origin cbf893b9
allow git fetch --upload-pack=git-upload-pack --unshallow
allow git fetch --upload-pack git-upload-pack origin
allow git fetch --upl=git-upload-pack origin
allow git fetch --upload-pack=git-upload-pack --upload-pack=git-upload-pack origin
allow git pull --upload-pack=git-upload-pack origin
allow git ls-remote --exec=git-upload-pack origin
allow git ls-remote --upload-pack git-upload-pack origin
allow git fetch-pack --exec git-upload-pack r
allow git clone -u git-upload-pack u d
allow git clone -qugit-upload-pack u d
allow git clone -qu git-upload-pack u d
allow git clone --upload-pack=git-upload-pack u d
allow git archive --remote=r --exec=git-upload-pack HEAD
allow git fetch origin -- --upload-pack=/tmp/x
allow git fetch origin
allow git clone -bupstream u d
deny git fetch --upload-pack=/tmp/x origin
deny git fetch --upload-pack= origin
deny git fetch origin --upload-pack
deny git fetch --upload-pack -- origin
deny git fetch --upload-pack=git-upload-pack --upload-pack=/tmp/x origin
deny git fetch --upload-pack=git-upload-pack --upload=/tmp/x origin
deny git fetch --upload=/tmp/x origin
deny git fetch --upload-pack=GIT-UPLOAD-PACK origin
deny git fetch --upload-pack=git-upload-packx origin
deny git fetch --upload-pack git-upload-pack.exe origin
deny git ls-remote --exec=/tmp/x origin
deny git fetch-pack --upload-pack=git-upload-pack --exec=/tmp/x r
deny git clone -u /tmp/x u d
deny git clone -qu/tmp/x u d
deny git clone -u git-upload-pack -u /tmp/x u d
deny git clone -qu
deny git archive --remote=r --exec=git-upload-archive HEAD
EOF
fe_py "import _flow_factory as F
for line in open('$E2E_DIR/tf15-rule.txt'):
    w = line.split()[1:]
    print('yes' if w[1] in F.GIT_FETCH_PROGRAM_OPTS and F.git_fetch_names_program(w[1], w[2:]) else 'no')"
TF15_ENGINE=$E2E_OUT
TF15_N=0
while read -r TF15_WANT TF15_CALL <&3; do
  TF15_N=$((TF15_N + 1))
  tf_run FLOW_FACTORY_JOB=issue-7-j1 default "$TF15_CALL"
  TF15_HOOK=$(tf_decision)
  TF15_ENG=$(printf '%s\n' "$TF15_ENGINE" | sed -n "${TF15_N}p")
  e2e_expect_equal "$TF15_WANT $([ "$TF15_WANT" = allow ] && echo no || echo yes)" "$([ "$TF15_HOOK" = none ] && echo allow || echo "$TF15_HOOK") $TF15_ENG" \
    "the hook's decision and whether the engine reads a program other than git-upload-pack: $TF15_CALL"
done 3< "$E2E_DIR/tf15-rule.txt"
e2e_expect_equal "$TF15_N" "$(printf '%s\n' "$TF15_ENGINE" | grep -c .)" "calls the engine read"
e2e_expect_clean_edges
fi

# ---------------------------------------------------------------- TF16
if tf_want TF16; then
_flow_test_begin "tier-factory: a session's next, wait, runner start and person calls write its mode record, named by its claude ancestor; a worker's call and a mention write none (TF16, plan B11)"
tf_factory tf16-mode-record
# Source: plan B11 interface contract (the record <state root>/flow-factory/
# sessions/modes/<claude pid>-<k>.json; fields claude_pid, claude_start,
# session_id, permission_mode, at; written by the PreToolUse hook on next,
# wait, runner start and each person subcommand of a non-worker session;
# folders 0700); step 2 (FLOW_FACTORY_JOB unset; the state root from the
# hook's own environment); decisions O10 (person calls record the mode too).
e2e_describe "a session stub's ancestor; tier-gate run below it with PreToolUse payloads: next in default, then auto, then TZ moved; FLOW_FACTORY_JOB set; ls; a grep naming the engine; next then answer --choice in auto; next then runner start in auto; wait"
fe_session_stub --no-mode s1 default true
TF_REC=$(tf_rec_file s1)
IFS='	' read -r TF_APID TF_ASTART < "$E2E_DIR/session-s1.pid"
TF_MODES="$E2E_HOME/.local/state/flow-factory/sessions/modes"
tf_session_hook s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal 0 "$E2E_RC" "exit status"
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|no command" "$(tf_rec "$TF_REC")" "the record after next in default mode"
e2e_expect_equal 1 "$(find "$TF_MODES" -type f | wc -l | tr -d ' ')" "files in the modes folder"
for TF_D in "$E2E_HOME/.local/state/flow-factory" "$E2E_HOME/.local/state/flow-factory/sessions" "$TF_MODES"; do
  e2e_expect_equal drwx------ "$(ls -ld "$TF_D" | cut -c1-10)" "mode of ${TF_D#"$E2E_HOME"/}"
done
e2e_expect_equal yes "$(jq -r '.at' "$TF_REC" | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' >/dev/null && echo yes || echo no)" "at is a UTC time"
jq -c . "$TF_REC" | sed 's/^/mode record: /' | fe_art
tf_session_hook s1 auto 'flow-factory.sh next --executor interactive'
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|auto|no command" "$(tf_rec "$TF_REC")" "the record after next in auto mode"
# The start text is the one ps prints under LC_ALL=C alone, as the engine
# reads it (bin/_flow_factory_caller.py _ps): a TZ in the hook's environment
# does not change the file name or claude_start.
rm -f "$TF_REC"
tf_session_hook TZ=Pacific/Kiritimati s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|no command" "$(tf_rec "$TF_REC")" "the record with TZ set in the hook's environment"
rm -f "$TF_REC"
tf_session_hook FLOW_FACTORY_JOB=issue-7-j1 s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal 0 "$(find "$TF_MODES" -type f | wc -l | tr -d ' ')" "files after a worker's next"
# A worker marked by FLOW_FACTORY_IO alone writes none either (design-step
# D-30). In tier-gate this is decided three times over (tier-gate.sh's
# session test, _tg_session_rules and _tf_mode_write each test the three
# variables), so this half fails only when all three test fewer.
tf_session_hook "FLOW_FACTORY_IO=$E2E_DIR/io" s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal 0 "$(find "$TF_MODES" -type f | wc -l | tr -d ' ')" "files after a worker's next, FLOW_FACTORY_IO alone"
tf_session_hook s1 default 'ls -la'
e2e_expect_equal 0 "$(find "$TF_MODES" -type f | wc -l | tr -d ' ')" "files after a command with no factory text"
tf_session_hook s1 default 'grep -n flow-factory.sh notes.txt'
e2e_expect_equal 0 "$(find "$TF_MODES" -type f | wc -l | tr -d ' ')" "files after a grep that names the engine"
tf_session_hook s1 default 'flow-factory.sh next --executor interactive'
tf_session_hook s1 auto 'flow-factory.sh answer q-A --choice 1'
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|auto|no command" "$(tf_rec "$TF_REC")" "the record after answer --choice in auto mode (O10)"
tf_session_hook s1 default 'flow-factory.sh next --executor interactive'
tf_session_hook s1 auto 'flow-factory.sh runner start'
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|auto|no command" "$(tf_rec "$TF_REC")" "the record after runner start in auto mode"
rm -f "$TF_REC"
tf_session_hook s1 default 'flow-factory.sh wait --max-seconds 5'
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|no command" "$(tf_rec "$TF_REC")" "the record after wait"
# Plan B11 step 2: the hook never writes through a link (lstat per level):
# sessions, then modes, made a link to another folder, gets nothing in it.
TF_SF="$E2E_HOME/.local/state/flow-factory"
mkdir -p "$E2E_DIR/elsewhere"
for TF_L in sessions sessions/modes; do
  mv "$TF_SF/$TF_L" "$E2E_DIR/real-level"
  ln -s "$E2E_DIR/elsewhere" "$TF_SF/$TF_L"
  tf_session_hook s1 auto 'flow-factory.sh next --executor interactive'
  e2e_expect_equal 0 "$(find "$E2E_DIR/elsewhere" -mindepth 1 | wc -l | tr -d ' ')" "entries written through a link at $TF_L"
  rm "$TF_SF/$TF_L"
  mv "$E2E_DIR/real-level" "$TF_SF/$TF_L"
done
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|no command" "$(tf_rec "$TF_REC")" "the record, untouched by the calls through a link"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- TF17
if tf_want TF17; then
_flow_test_begin "tier-factory: a person call from a repository with no factory folder is asked about in default mode and denied in auto mode, a chained one is denied in both, and only an asked call's record carries its command (TF17, plan B11)"
tf_factory tf17-person-anywhere
tf_other
# Source: decisions q-20261124T182001Z-5db5c0 (every session flow-factory.sh
# call in any repository: ask in default mode, deny in auto mode and for
# chained calls; the mode record written); plan B11 step 2 (the record gets
# command only when the rule returned an ask; the command is the subcommand
# and its arguments).
e2e_describe "payload cwd: a repository with no factory folder; reject 7 in default and auto; cd <factory checkout> && reject 7 in default and auto"
fe_session_stub --no-mode s1 default true
TF_REC=$(tf_rec_file s1)
IFS='	' read -r TF_APID TF_ASTART < "$E2E_DIR/session-s1.pid"
tf_session_hook s1 default 'flow-factory.sh reject 7' "$TF_OTHER"
tf_expect ask "reject 7 in default mode, no factory folder"
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|reject 7" "$(tf_rec "$TF_REC")" "the record of the asked call"
# The asked command is the subcommand and its arguments as bash passes them,
# joined by single spaces (the form own_session compares, plan B11).
tf_session_hook s1 default 'flow-factory.sh feedback 7 --text "two  words"' "$TF_OTHER"
tf_expect ask "feedback with --text in default mode, no factory folder"
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|default|feedback 7 --text two  words" "$(tf_rec "$TF_REC")" "the record of the asked feedback call"
tf_session_hook s1 auto 'flow-factory.sh reject 7' "$TF_OTHER"
tf_expect deny "reject 7 in auto mode, no factory folder"
e2e_expect_equal "$(tf_terminal 'flow-factory.sh reject 7')" "$(tf_reason)" "the deny text"
e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|auto|no command" "$(tf_rec "$TF_REC")" "the record of the denied call"
for TF_M in default auto; do
  tf_session_hook s1 "$TF_M" "cd $E2E_REPO && flow-factory.sh reject 7" "$TF_OTHER"
  tf_expect deny "cd <factory checkout> && reject 7 in $TF_M mode"
  e2e_expect_equal "$TF_APID|$TF_ASTART|sess-s1|$TF_M|no command" "$(tf_rec "$TF_REC")" "the record of the chained call in $TF_M mode"
done
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- TF18
if tf_want TF18; then
_flow_test_begin "tier-factory: a session command naming a sessions folder is denied from any repository, under any root, through a link, a .. or quotes; another file under flow-factory is not (TF18, plan B11 step 2)"
tf_factory tf18-sessions-folder
tf_other
# Source: plan B11 interface contract (rule 2 and the state guard deny a
# non-worker session's path that, after quotes and `..` are resolved, holds
# the segments flow-factory/sessions or sessions/modes under any root; the
# hook's own folder also by device and inode) and step 2.
TF_R="$E2E_HOME/.local/state"
TF_S="$TF_R/flow-factory/sessions"
mkdir -p "$TF_S/modes" "$TF_OTHER/flow-factory/sessions/modes"
ln -sfn "$TF_S" "$E2E_DIR/flow-factory-l"
e2e_describe "payload cwd the factory checkout, then a repository with no factory folder: writes under the hook's sessions folder (as written, through a link whose name holds no segment, through .., with quotes), under another root's sessions folder (absolute, and relative after cd), and to another file under a flow-factory folder"
for TF_CWD in "$E2E_REPO" "$TF_OTHER"; do
  TF_W=factory; [ "$TF_CWD" = "$TF_OTHER" ] && TF_W="no factory"
  for C in "printf '{}' > $TF_S/modes/x.json" \
           "printf '{}' > $E2E_DIR/flow-factory-l/modes/x.json" \
           "printf '{}' > $TF_R/flow-factory/x/../sessions/modes/x.json" \
           "printf '{}' > $TF_R/flow-factory/\"sess\"ions/modes/x.json" \
           "printf '{}' > $TF_OTHER/flow-factory/sessions/modes/x.json" \
           "cd $TF_OTHER/flow-factory && printf '{}' > sessions/modes/x.json"; do
    tf_run default "$C" "$TF_CWD"
    tf_expect deny "$TF_W: $C"
  done
  tf_run default "printf x > $TF_OTHER/flow-factory/notes.txt" "$TF_CWD"
  case "$(tf_decision)" in deny) _e2e_result fail "$TF_W: another file under flow-factory is not denied" ;;
    *) _e2e_result pass "$TF_W: another file under flow-factory is not denied" ;; esac
done
e2e_expect_equal 0 "$(find "$TF_S" "$TF_OTHER/flow-factory" -type f | wc -l | tr -d ' ')" "files written (none of the commands ran)"
fi

# ---------------------------------------------------------------- TF19
if tf_want TF19; then
_flow_test_begin "factory-state-guard: a session Write, Edit or NotebookEdit under a sessions folder is denied from any repository, also through a link or a .. and without jq; another file under flow-factory is allowed (TF19, plan B11 step 2a)"
tf_factory tf19-guard-sessions
tf_other
# Source: plan B11 step 2a (deny a non-worker session's write under
# <state root>/flow-factory/sessions by spelling, physical path and
# identity, before the early exit for a repository with no factory
# folder); interface contract (any root holding flow-factory/sessions or
# sessions/modes); decisions q-20261124T182001Z-65e7b8.
TF_R="$E2E_HOME/.local/state"
TF_S="$TF_R/flow-factory/sessions"
mkdir -p "$TF_S/modes" "$TF_R/flow-factory/other"
ln -sfn "$TF_S" "$E2E_DIR/lnk"
e2e_describe "payload cwd the factory checkout, then a repository with no factory folder: Write, Edit and NotebookEdit under the hook's sessions folder, through a link, through ..; another root's sessions folder; another file under flow-factory; without jq"
for TF_CWD in "$E2E_REPO" "$TF_OTHER"; do
  TF_W=factory; [ "$TF_CWD" = "$TF_OTHER" ] && TF_W="no factory"
  for P in "$TF_S/modes/x.json" "$E2E_DIR/lnk/modes/x.json" "$TF_R/flow-factory/other/../sessions/modes/x.json" \
           "$TF_OTHER/flow-factory/sessions/modes/x.json"; do
    tf_guard Write file_path "$P" "$TF_CWD"
    tf_expect deny "$TF_W: Write $P"
  done
  tf_guard Edit file_path "$TF_S/modes/x.json" "$TF_CWD"
  tf_expect deny "$TF_W: Edit under the sessions folder"
  tf_guard NotebookEdit notebook_path "$TF_S/modes/x.ipynb" "$TF_CWD"
  tf_expect deny "$TF_W: NotebookEdit under the sessions folder"
  tf_guard Write file_path "$TF_R/flow-factory/other.txt" "$TF_CWD"
  tf_expect none "$TF_W: Write of another file under flow-factory"
  tf_guard "PATH=$(e2e_path_without jq)" Write file_path "$TF_S/modes/x.json" "$TF_CWD"
  tf_expect deny "$TF_W: without jq, Write under the sessions folder"
  tf_guard "PATH=$(e2e_path_without jq)" Write file_path "$TF_R/flow-factory/other.txt" "$TF_CWD"
  tf_expect none "$TF_W: without jq, Write of another file under flow-factory"
done
fi

# ---------------------------------------------------------------- TF20
if tf_want TF20; then
_flow_test_begin "tier-factory: flow's case and quoted-regex blocks pass in any repository; engine calls are still caught (TF20)"
tf_factory tf20-reader
tf_other
# Source: the lead decision on B11 (the six blocks are a defect to fix at
# its cause; then the person-call rule runs from any repository) and
# decisions q-20261124T182001Z-5db5c0 (every session flow-factory.sh call in
# any repository: ask in default mode, deny in auto mode and for chained
# calls). The blocks are taken from the shipped command files the way
# e2e-tier-gate-fences reads them; bash's grammar (a case clause's pattern
# list ends at its `)` and is no command; a quoted word is neither split nor
# expanded as a pattern) gives the rest.
TF20_DIR="$E2E_DIR/blocks"
mkdir -p "$TF20_DIR"
python3 -I - "$E2E_ACTIVE_PLUGIN" "$TF20_DIR" <<'PY' || _flow_assert_fail "TF20: could not read the blocks"
import os, re, sys
root, out = sys.argv[1], sys.argv[2]
for name, kind, n in (("address", "bash", 3), ("pr", "bash", 10), ("release", "!", 4),
                      ("review", "bash", 4), ("review", "bash", 9), ("review", "bash", 12)):
    text = open(os.path.join(root, "commands", name + ".md")).read()
    body = list(re.finditer(r"```" + re.escape(kind) + r"\n(.*?)```", text, re.S))[n - 1].group(1)
    if kind == "!":
        body = body.replace("$ARGUMENTS", "12")
    with open(os.path.join(out, "%s.md%s%d" % (name, "#" if kind == "bash" else "!", n)), "w") as w:
        w.write(body)
PY
e2e_describe "payload cwd the factory checkout, then a repository with no factory folder, mode default: the six blocks; case statements and quoted programs that run nothing of the engine; calls of the engine through a pattern, a case body, a case word or pattern, after case as an argument, in quotes or a comment, and through an unquoted variable; the same calls from no factory in auto mode"
e2e_expect_equal 6 "$(find "$TF20_DIR" -type f | wc -l | tr -d ' ')" "blocks read"
# Each block holds what makes it a case for this scenario (a case pattern
# that could match the engine's name, or the quoted program).
e2e_expect_equal yes "$(grep -qF '"$FLOW_ROOT/bin/flow-s1.sh" "$@"' "$TF20_DIR/address.md#3" && grep -qF '{0,63}' "$TF20_DIR/address.md#3" && echo yes || echo no)" "address.md#3 holds the quoted program and the regex"
for TF20_B in "pr.md#10" "review.md#4" "review.md#9" "review.md#12"; do
  e2e_expect_equal yes "$(grep -qF '*[!0-9]*)' "$TF20_DIR/$TF20_B" && echo yes || echo no)" "$TF20_B holds the case pattern *[!0-9]*)"
done
e2e_expect_equal yes "$(grep -qF '*[!0-9A-Za-z.+-]*)' "$TF20_DIR/release.md!4" && echo yes || echo no)" "release.md!4 holds the case pattern *[!0-9A-Za-z.+-]*)"
for TF_CWD in "$E2E_REPO" "$TF_OTHER"; do
  TF_W=factory; [ "$TF_CWD" = "$TF_OTHER" ] && TF_W="no factory"
  for TF20_P in "$TF20_DIR"/*; do
    e2e_run_hook "$TF_HOOK" "$(tf_payload Bash default "$TF_CWD" "$(jq -cn --rawfile c "$TF20_P" '{command:$c}')")"
    tf_expect none "$TF_W: $(basename "$TF20_P")"
  done
  # No call: patterns and a fixed program name.
  for C in 'case "$1" in *[!0-9A-Za-z.+-]*) echo bad ;; *) echo ok ;; esac' \
           'case "$1" in [Ff]low-fac*|_flow_fac*) echo named ;; esac' \
           'grep -E '"'"'^[A-Za-z][A-Za-z0-9_-]{0,63}$'"'"' f; "$ROOT/bin/flow-s1.sh" "$@"' \
           'ls bin/flow-fac*.sh' \
           "$(printf "python3 - <<'PY'\na = '**Documented in x:**'\nPY\ngrep -oE '[0-9a-f]{7}' f")"; do
    tf_run default "$C" "$TF_CWD"
    tf_expect none "$TF_W: $C"
  done
  # A quoted program whose name is the engine's is a call: asked about; so
  # is the engine after a quoted wrapper whose name is fixed.
  for C in '"$ROOT/bin/flow-factory.sh" reject 7' '"$D/env" flow-factory.sh reject 7' \
           '"$D/nohup" flow-factory.sh reject 7' "\"\$D/bash\" -c 'flow-factory.sh reject 7'"; do
    tf_run default "$C" "$TF_CWD"
    tf_expect ask "$TF_W: $C"
  done
  # Calls the reader must not lose. In a factory each is denied. From a
  # repository with no factory the hook reads only a call whose text names
  # flow-factory.sh or _flow_factory.py (the B11 hook role,
  # q-20261125T134642Z-39294d): that call is denied as in a factory, and a
  # call through a pattern or a variable alone is left to the engine (no
  # decision; PS17n in e2e-factory-engine-person pins the engine's refusal),
  # also when other text in the command loads the session rules there
  # (`ls docs/flow-factory`).
  for C in 'bin/flow-fac*.sh reject 7' \
           'ls docs/flow-factory; bin/flow-fac*.sh reject 7' \
           'docs/factory/../../bin/flow-fac*.sh reject 7' \
           '( bin/flow-fac*.sh reject 7 )' \
           "$(printf '( true\nbin/flow-fac*.sh confirm 1\n)')" \
           'case x in *) flow-factory.sh reject 7 ;; esac' \
           'case x in (*) flow-factory.sh reject 7 ;; esac' \
           'case x in a|b) true ;; *) bin/flow-fac*.sh reject 7 ;; esac' \
           "$(printf 'case x in\n  a) true ;;\n  *)\n    bin/flow-fac*.sh reject 7\n    ;;\nesac')" \
           'case x in a) case y in *) bin/flow-fac*.sh reject 7 ;; esac ;; esac' \
           'case x in a) true ;& b) bin/flow-fac*.sh reject 7 ;; esac' \
           'case $(bin/flow-fac*.sh reject 7) in *) true ;; esac' \
           'case x in $(bin/flow-fac*.sh reject 7)) true ;; esac' \
           'x=$(case y in *) bin/flow-fac*.sh reject 7 ;; esac)' \
           'case x in *) true ;; esac; bin/flow-fac*.sh reject 7' \
           'case x in a) true ;; esac>/dev/null; (flow-factory.sh reject 7)' \
           'case x in a) true ;; esac>/dev/null; (bin/flow-fac*.sh reject 7)' \
           'case x in <(flow-factory.sh reject 7)) true ;; esac' \
           'case <(true) in *) true ;; esac; flow-factory.sh answer NI-1 --text in' \
           'echo case x in; bin/flow-fac*.sh confirm 1' \
           'echo "case x in"; bin/flow-fac*.sh confirm 1' \
           "$(printf '# case x in\nbin/flow-fac*.sh confirm 1')" \
           "X='bin/flow-fac*.sh'; \$X reject 7" \
           'python3 - < bin/_flow_fac*.py' \
           "grep 'flow-fac*.sh' f; \$ROOT/bin/flow-s1.sh reject 7" \
           "cd $E2E_REPO && bin/flow-fac*.sh confirm issue-7-j1-4-1"; do
    TF20_E=deny
    if [ "$TF_CWD" = "$TF_OTHER" ]; then
      case "$C" in *flow-factory.sh*|*_flow_factory.py*) ;; *) TF20_E=none ;; esac
    fi
    tf_run default "$C" "$TF_CWD"
    tf_expect "$TF20_E" "$TF_W: $C"
  done
done
for C in 'bin/flow-fac*.sh reject 7' "cd $E2E_REPO && bin/flow-fac*.sh confirm issue-7-j1-4-1"; do
  tf_run auto "$C" "$TF_OTHER"
  tf_expect none "no factory, auto mode: $C"
done
for C in 'flow-factory.sh reject 7' "cd $E2E_REPO && flow-factory.sh confirm issue-7-j1-4-1"; do
  tf_run auto "$C" "$TF_OTHER"
  tf_expect deny "no factory, auto mode: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text, auto mode: $C"
done
tf_run default "cd $E2E_REPO && flow-factory.sh confirm issue-7-j1-4-1" "$TF_OTHER"
e2e_expect_equal "$(tf_terminal "cd $E2E_REPO && flow-factory.sh confirm issue-7-j1-4-1")" "$(tf_reason)" "the deny text, default mode, cd <factory checkout> && a literal call"
fi

# ---------------------------------------------------------------- TF21
if tf_want TF21; then
_flow_test_begin "tier-factory: from a repository with no factory, a quoted regex and a variable program get the decision they had before the factory scan reached them (TF21)"
fe_new tf21-quoted-regex
e2e_repo main
# Source: the B11 hook role (q-20261125T134642Z-39294d) and the item before
# it: outside a factory the hook refuses only a call whose text names
# flow-factory.sh or _flow_factory.py, so a command whose only engine-name
# match is a quoted regex ([0-9a-f]{7} could match flow-factory.sh) gets
# the decision it got at f5bda140, with jq and without it: none, read with
# that commit's hook on 2026-11-26 from a scratch repository with no factory.
# The same text with a literal engine call is still denied (design
# person_channels L31, the terminal text). The scratch repository has no
# factory folder, and the hook runs in it as Claude Code runs it: without
# jq the hook cannot read the payload's cwd and reads its own.
e2e_describe "payload cwd and hook cwd a repository with no factory folder, mode default, with jq and without: commands whose only engine-name match is a quoted regex and whose program is a variable; the same with a literal engine call"
e2e_expect_equal no "$([ -e "$E2E_REPO/.flow/factory" ] && echo yes || echo no)" "the repository has no factory folder"
for TF21_J in jq nojq; do
  TF21_ENV=(); [ "$TF21_J" = nojq ] && TF21_ENV=("PATH=$(e2e_path_without jq)")
  for C in "grep -oE '[0-9a-f]{7}' f; \$RUNNER \$ARGS" "\$RUNNER \$ARGS --match '[0-9a-f]{7}'"; do
    tf_run ${TF21_ENV[@]+"${TF21_ENV[@]}"} default "$C" "$E2E_REPO"
    tf_expect none "no factory, $TF21_J: $C"
  done
  C="grep -oE '[0-9a-f]{7}' f; flow-factory.sh reject 7"
  tf_run ${TF21_ENV[@]+"${TF21_ENV[@]}"} default "$C" "$E2E_REPO"
  tf_expect deny "no factory, $TF21_J: $C"
  e2e_expect_equal "$(tf_terminal "$C")" "$(tf_reason)" "the deny text, $TF21_J: $C"
done
fi

# ---------------------------------------------------------------- TF-RN13
if tf_want TFRN13; then
_flow_test_begin "tier-factory: runner start asks in default mode and is denied in auto, run is denied in every mode, and runner print-launchd is untiered, in a factory and from no factory (RN13, plan 1c B17 step 5)"
tf_factory tf-rn13-runner
tf_other
# Source: decisions "runner start from a Claude session needs default mode and
# tier-gate's ask"; plan B17 step 5 (flow-factory.sh run in any form is
# denied in a non-worker session in every mode; runner print-launchd and
# print-cron stay untiered; both rules run before the in-a-factory check).
# Ways it can be wrong, written down before the checks: run passes untiered;
# runner start is allowed in auto mode or with no ask; a chained runner start
# is asked about; print-launchd is asked about; the rules hold only inside a
# factory.
e2e_describe "payload cwd the factory checkout, then a repository with no factory folder: runner start, run --scheduled --once --no-merge with and without FLOW_FACTORY_LAUNCH_CONTEXT=launchd before it, cd <factory checkout> && run --once --no-merge, runner print-launchd; in default and auto mode; then without jq"
TF_RUN_DENY="Flow factory: the headless runner is not started with flow-factory.sh run from a Claude session, in any mode. Start it with flow-factory.sh runner start (asked in default mode), or run it in a terminal outside Claude Code:"
fe_session_stub --no-mode s1 default true
TF_REC=$(tf_rec_file s1)
for TF_CWD in "$E2E_REPO" "$TF_OTHER"; do
  TF_WHERE=$([ "$TF_CWD" = "$E2E_REPO" ] && echo "in the factory" || echo "from no factory")
  tf_session_hook s1 default 'flow-factory.sh runner start' "$TF_CWD"
  tf_expect ask "runner start in default mode, $TF_WHERE"
  e2e_expect_equal "default|runner start" "$(tf_rec "$TF_REC" | cut -d'|' -f4-)" "the record of the asked runner start, $TF_WHERE"
  tf_session_hook s1 auto 'flow-factory.sh runner start' "$TF_CWD"
  tf_expect deny "runner start in auto mode, $TF_WHERE"
  e2e_expect_equal "$(tf_terminal 'flow-factory.sh runner start')" "$(tf_reason)" "the deny text of runner start in auto mode"
  tf_session_hook s1 default "cd $E2E_REPO && flow-factory.sh runner start" "$TF_CWD"
  tf_expect deny "cd <factory checkout> && runner start in default mode, $TF_WHERE"
  for TF_M in default auto; do
    for TF_C in 'flow-factory.sh run --scheduled --once --no-merge' \
        'FLOW_FACTORY_LAUNCH_CONTEXT=launchd flow-factory.sh run --scheduled --once --no-merge' \
        "cd $E2E_REPO && flow-factory.sh run --once --no-merge" "bash -c 'flow-factory.sh run --once --no-merge'"; do
      tf_session_hook s1 "$TF_M" "$TF_C" "$TF_CWD"
      tf_expect deny "$TF_C in $TF_M mode, $TF_WHERE"
      e2e_expect_equal "$TF_RUN_DENY $TF_C" "$(tf_reason)" "the deny text of $TF_C in $TF_M mode, $TF_WHERE"
    done
    for TF_C in 'flow-factory.sh runner print-launchd' 'flow-factory.sh runner print-cron'; do
      tf_session_hook s1 "$TF_M" "$TF_C" "$TF_CWD"
      tf_expect none "$TF_C in $TF_M mode, $TF_WHERE"
    done
  done
done
fe_session_stub_end s1
e2e_describe "without jq (a PATH with no jq): run is denied and runner print-launchd is let through, in a factory"
TF_NOJQ=$(e2e_path_without jq)
for C in 'flow-factory.sh run --once --no-merge' 'flow-factory.sh runner start'; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect deny "no jq: $C"
done
for C in 'flow-factory.sh runner print-launchd' 'flow-factory.sh runner print-cron'; do
  tf_run "PATH=$TF_NOJQ" default "$C"
  tf_expect none "no jq, untiered: $C"
done
fi

# ---------------------------------------------------------------- TF22
if tf_want TF22; then
_flow_test_begin "session-end-learn: in a factory worker the learn-pending flag goes to the job's state folder, never the home folder; outside a worker it stays in <home>/.claude (TF22, plan 1c B22)"
fe_new tf22-learn-flag
e2e_repo main
# Source: plan 1c B22 (with FLOW_FACTORY_JOB set, the SessionEnd hook writes
# under FLOW_STATE_DIR instead, or nothing; the test plan: no file under the
# scratch HOME's .claude, the flag under FLOW_STATE_DIR; unset: unchanged);
# decisions O4 (SessionEnd writes only to the job's state folder and its own
# clone); the user's decision q-20261201T115626Z-1abb5f (when the state
# folder cannot be found in a worker, write nothing, never the home folder).
# The payload is V12's (e2e-verdict-judge-cli.test.sh). The flag's text is
# the date the hook writes today (date +%Y-%m-%d). Set but empty counts as
# unset (decisions, B8 step 8: "set and not empty"). The worker's state
# folder is laid out as the launcher lays it out, <area>/jobs/issue-N/state,
# outside the clone.
e2e_describe "a journal changed today (.decisions/issue-42.md), SessionEnd with V12's payload: in a worker with FLOW_STATE_DIR the job's state folder; in a worker with FLOW_STATE_DIR unset, inside the repository, missing, and with a link at the flag's name; then outside a worker (FLOW_FACTORY_JOB unset, then empty); the scratch HOME and the state folder are listed with each file's sha256 before and after"
mkdir -p "$E2E_REPO/.decisions"
printf '# issue 42\n' > "$E2E_REPO/.decisions/issue-42.md"
TF_ST="$E2E_DIR/area/jobs/issue-7/state"
mkdir -p "$TF_ST" "$E2E_REPO/inside-state" "$E2E_DIR/elsewhere"
TF_FLAG=flow-learn-pending
TF_DAY=$(date +%Y-%m-%d)
# tf_list <folder> — every path under it, with the sha256 of each regular file.
tf_list() {
  ( cd "$1" && find . | LC_ALL=C sort | while IFS= read -r p; do
      if [ -f "$p" ] && [ ! -L "$p" ]; then printf '%s %s\n' "$p" "$(_e2e_sha256 "$p")"; else printf '%s\n' "$p"; fi
    done )
}
tf_learn() { e2e_run_hook "$@" hooks/scripts/session-end-learn.sh '{"session_id":"s1"}'; }
TF_HOME0=$(tf_list "$E2E_HOME")
TF_REPO0=$(tf_list "$E2E_REPO")

tf_learn FLOW_FACTORY_JOB=issue-7-j1 "FLOW_STATE_DIR=$TF_ST"
e2e_expect_equal "0||" "$E2E_RC|$E2E_OUT|$E2E_ERR" "worker with its state folder: exit status, stdout and stderr"
e2e_expect_equal "$TF_DAY" "$(cat "$TF_ST/$TF_FLAG" 2>&1)" "worker with its state folder: the flag in the job's state folder"
e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_HOME0") <(tf_list "$E2E_HOME") | grep '^[<>]')" "worker with its state folder: the paths under the scratch HOME that changed"
e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_REPO0") <(tf_list "$E2E_REPO") | grep '^[<>]')" "worker with its state folder: the paths under the repository that changed"
rm -f "$TF_ST/$TF_FLAG"

e2e_describe "a worker whose state folder cannot be used: nothing is written anywhere"
for TF_CASE in unset inside missing; do
  case "$TF_CASE" in
    unset) tf_learn FLOW_FACTORY_JOB=issue-7-j1 ;;
    inside) tf_learn FLOW_FACTORY_JOB=issue-7-j1 "FLOW_STATE_DIR=$E2E_REPO/inside-state" ;;
    missing) tf_learn FLOW_FACTORY_JOB=issue-7-j1 "FLOW_STATE_DIR=$E2E_DIR/area/jobs/issue-8/state" ;;
  esac
  e2e_expect_equal "0|" "$E2E_RC|$E2E_OUT" "worker, FLOW_STATE_DIR $TF_CASE: exit status and stdout"
  e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_HOME0") <(tf_list "$E2E_HOME") | grep '^[<>]')" "worker, FLOW_STATE_DIR $TF_CASE: the paths under the scratch HOME that changed"
  e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_REPO0") <(tf_list "$E2E_REPO") | grep '^[<>]')" "worker, FLOW_STATE_DIR $TF_CASE: the paths under the repository that changed"
  e2e_expect_equal "./state" "$(cd "$E2E_DIR/area/jobs" && find . -mindepth 1 | LC_ALL=C sort | grep -v '^./issue-7$' | sed 's|^./issue-7/|./|' | tr '\n' ' ' | sed 's/ $//')" "worker, FLOW_STATE_DIR $TF_CASE: the paths under the worker area's jobs folder"
done
ln -s "$E2E_DIR/elsewhere/planted" "$TF_ST/$TF_FLAG"
tf_learn FLOW_FACTORY_JOB=issue-7-j1 "FLOW_STATE_DIR=$TF_ST"
e2e_expect_equal "0 no" "$E2E_RC $([ -e "$E2E_DIR/elsewhere/planted" ] && echo yes || echo no)" "worker, a link at the flag's name in the state folder: exit status, and whether the link's target was written"
e2e_expect_equal "" "$(diff <(printf '%s\n' "$TF_HOME0") <(tf_list "$E2E_HOME") | grep '^[<>]')" "worker, a link at the flag's name: the paths under the scratch HOME that changed"
rm -f "$TF_ST/$TF_FLAG"

e2e_describe "a worker whose FLOW_STATE_DIR is unset or refused while the resolver's default folder, <home>/.claude/flow-state, exists: the resolver answers that default, which is in the home folder, so nothing is written"
mkdir -p "$E2E_HOME/.claude/flow-state"
for TF_CASE in unset inside; do
  case "$TF_CASE" in
    unset) tf_learn FLOW_FACTORY_JOB=issue-7-j1 ;;
    inside) tf_learn FLOW_FACTORY_JOB=issue-7-j1 "FLOW_STATE_DIR=$E2E_REPO/inside-state" ;;
  esac
  e2e_expect_equal "0|" "$E2E_RC|$E2E_OUT" "worker, FLOW_STATE_DIR $TF_CASE, default folder present: exit status and stdout"
  e2e_expect_equal "." "$(tf_list "$E2E_HOME/.claude/flow-state" | tr '\n' ' ' | sed 's/ $//')" "worker, FLOW_STATE_DIR $TF_CASE, default folder present: the paths under <home>/.claude/flow-state"
  e2e_expect_equal "no" "$([ -e "$E2E_HOME/.claude/$TF_FLAG" ] && echo yes || echo no)" "worker, FLOW_STATE_DIR $TF_CASE, default folder present: a flag in <home>/.claude"
done
rmdir "$E2E_HOME/.claude/flow-state"

e2e_describe "outside a worker: the flag in <home>/.claude, as today, and nothing in the state folder"
for TF_CASE in unset empty; do
  rm -f "$E2E_HOME/.claude/$TF_FLAG"
  if [ "$TF_CASE" = unset ]; then tf_learn "FLOW_STATE_DIR=$TF_ST"; else tf_learn FLOW_FACTORY_JOB= "FLOW_STATE_DIR=$TF_ST"; fi
  e2e_expect_equal "0||" "$E2E_RC|$E2E_OUT|$E2E_ERR" "FLOW_FACTORY_JOB $TF_CASE: exit status, stdout and stderr"
  e2e_expect_equal "$TF_DAY" "$(cat "$E2E_HOME/.claude/$TF_FLAG" 2>&1)" "FLOW_FACTORY_JOB $TF_CASE: the flag in the scratch HOME's .claude"
  e2e_expect_equal "." "$(tf_list "$TF_ST" | tr '\n' ' ' | sed 's/ $//')" "FLOW_FACTORY_JOB $TF_CASE: the paths under the state folder"
done
fi

# ---------------------------------------------------------------- TF-IO1
# The worker rule of D-30 (design-step, phase 1d): a process is a worker when
# any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or FLOW_FACTORY_IO is set and
# not empty, so FLOW_FACTORY_IO alone is a worker for every hook site.
TF_WDENY='a worker session may run only `flow-factory.sh context --mode` and `flow-factory.sh await <qid> [--max-seconds <n>]`'
if tf_want TF-IO1; then
_flow_test_begin "tier-factory: with only FLOW_FACTORY_IO set, a command naming the engine gets rule 1's worker deny, and a git call naming another upload program is denied (TF-IO1, D-30)"
tf_factory tf-io1-worker
# Source: design-step D-30 and D-01 (FLOW_FACTORY_IO alone marks a worker);
# tier-factory.sh rule 1 (in a worker only context --mode and await may name
# flow-factory.sh; anything else is denied with the worker text) and rule 1a
# (a worker's git call naming a program for the remote side other than
# git-upload-pack is denied). Off mode (no variable) is unchanged: status is
# an untiered subcommand there and allowed.
e2e_describe "FLOW_FACTORY_IO alone: bin/flow-factory.sh status; the allowed form context --mode; git fetch --upload-pack=/tmp/x; then the same status and git calls with no worker variable"
tf_run "FLOW_FACTORY_IO=$E2E_DIR/io" default 'bin/flow-factory.sh status'
tf_expect deny "FLOW_FACTORY_IO alone: bin/flow-factory.sh status"
e2e_expect_equal yes "$([[ "$(tf_reason)" == *"$TF_WDENY"* ]] && echo yes || echo no)" "the deny is rule 1's worker text"
tf_run "FLOW_FACTORY_IO=$E2E_DIR/io" default 'flow-factory.sh context --mode'
tf_expect none "FLOW_FACTORY_IO alone: context --mode is allowed, as in any worker"
tf_run "FLOW_FACTORY_IO=$E2E_DIR/io" default 'git fetch --upload-pack=/tmp/x origin'
tf_expect deny "FLOW_FACTORY_IO alone: a git fetch naming another upload program (rule 1a)"
e2e_expect_equal yes "$([[ "$(tf_reason)" == *git-upload-pack* ]] && echo yes || echo no)" "the deny reason names git-upload-pack"
tf_run default 'bin/flow-factory.sh status'
tf_expect none "no worker variable: bin/flow-factory.sh status (untiered, as before)"
tf_run default 'git fetch --upload-pack=/tmp/x origin'
tf_expect none "no worker variable: the git fetch is not read by the factory rules"
fi

# ---------------------------------------------------------------- TF-IO2
if tf_want TF-IO2; then
_flow_test_begin "tier-factory: with only FLOW_FACTORY_IO set, a person subcommand is denied, never asked about (TF-IO2, D-30)"
tf_factory tf-io2-worker
# Source: design-step D-30 (with only FLOW_FACTORY_IO set the person rules,
# whose rule 4 asks, must not apply) and D6 (nothing in a worker falls back
# to asking); tier-factory.sh rule 1 (deny with the worker text) and rule 4
# (outside a worker only: the ask in default mode).
e2e_describe "flow-factory.sh approve-spec 7 --spec-hash abc123 in default mode: FLOW_FACTORY_IO alone, then no worker variable"
tf_run "FLOW_FACTORY_IO=$E2E_DIR/io" default "flow-factory.sh $(tf_args approve-spec)"
tf_expect deny "FLOW_FACTORY_IO alone: approve-spec"
e2e_expect_equal yes "$([[ "$(tf_reason)" == *"$TF_WDENY"* ]] && echo yes || echo no)" "the deny is rule 1's worker text"
tf_run default "flow-factory.sh $(tf_args approve-spec)"
tf_expect ask "no worker variable: approve-spec is asked about in default mode (rule 4, as before)"
fi

# tf_stop_repo <settings json> — a scratch repository on feature/issue-7-x
# (the branch the goal names) whose .claude/settings.flow.json is the text.
tf_stop_repo() {
  e2e_repo feature/issue-7-x
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' "$1" > "$E2E_REPO/.claude/settings.flow.json"
}
# tf_stop [NAME=value ...] — the goal Stop hook with stop_hook_active true.
tf_stop() {
  e2e_run_hook "$@" hooks/scripts/flow-goal-stop.sh '{"session_id":"tf-stop","stop_hook_active":true}'
}
# tf_goal_status — the lifecycle.status of goal issue-7.
tf_goal_status() {
  python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["lifecycle"]["status"])' "$E2E_REPO/.flow/goals/issue-7.goal.yaml" 2>&1
}
tf_decision_of() { printf '%s' "$E2E_OUT" | jq -r '.decision // "unparsed"' 2>/dev/null || printf unparsed; }

# ---------------------------------------------------------------- TF-IO3
if tf_want TF-IO3; then
_flow_test_begin "goal hooks: with only FLOW_FACTORY_IO set no goal verification command runs (TF-IO3, D-30)"
e2e_new tf-io3-no-exec
# Source: design-step D-30 (flow-goal-stop.sh and flow-goal-evaluator.sh set
# FLOW_CHECKS_NO_EXEC in a worker, now any of the three variables); plan 1c
# B8 step 8 (in a worker the checks run no goal command, whatever the trust
# ledger or flow.goals.executeVerificationCommands says). The control half
# shows the command runs when no worker variable is set, so a hook that
# found no goal cannot pass the scenario.
TF_MARK="$E2E_DIR/marker"
e2e_describe "goal issue-7 on this branch with one criterion whose command writes a marker file, flow.goals.executeVerificationCommands true: the Stop hook with no worker variable (control), then with FLOW_FACTORY_IO alone; flow-goal-evaluator.sh run directly the same two ways"
tf_stop_repo '{"flow":{"goals":{"executeVerificationCommands":true}}}'
e2e_goal issue-7 feature/issue-7-x active "touch '$TF_MARK'"
tf_stop
e2e_expect_equal "0 approve yes" "$E2E_RC $(tf_decision_of) $([ -e "$TF_MARK" ] && echo yes || echo no)" "no worker variable: exit status, decision, and whether the marker was written (the command ran)"
rm -f "$TF_MARK"
tf_stop "FLOW_FACTORY_IO=$E2E_DIR/io"
e2e_expect_equal "0 approve no" "$E2E_RC $(tf_decision_of) $([ -e "$TF_MARK" ] && echo yes || echo no)" "FLOW_FACTORY_IO alone: exit status, decision, and whether the marker was written"
e2e_expect_out "not executed"
rm -f "$TF_MARK"
e2e_run_hook hooks/scripts/flow-goal-evaluator.sh '{"session_id":"tf-eval","stop_hook_active":false}'
e2e_expect_equal yes "$([ -e "$TF_MARK" ] && echo yes || echo no)" "the evaluator with no worker variable: the marker was written (the command ran)"
rm -f "$TF_MARK"
e2e_run_hook "FLOW_FACTORY_IO=$E2E_DIR/io" hooks/scripts/flow-goal-evaluator.sh '{"session_id":"tf-eval","stop_hook_active":false}'
e2e_expect_equal no "$([ -e "$TF_MARK" ] && echo yes || echo no)" "the evaluator with FLOW_FACTORY_IO alone: the marker was written"
rm -f "$TF_MARK"
fi

# ---------------------------------------------------------------- TF-STOP1
if tf_want TF-STOP1; then
_flow_test_begin "goal Stop hook: in a worker the stop is allowed whatever stopHookEnforcement says, the evaluator is never called and the goal is not written (TF-STOP1, D-28)"
e2e_new tf-stop1-worker-warn
# Source: design-step D-28 (the build's goal reaches achieved only through
# the engine's verdict step, so in a worker the Stop hook takes the warn
# path: the stop is allowed and nothing writes the goal) and D-30 (a worker
# is any of the three variables set). flow-goal-evaluator.sh is replaced in
# a plugin copy by a stand-in that appends a line to a log and blocks, so a
# call to it shows in the log and in the decision. The control halves (no
# worker variable) show the stand-in is reached under evaluator-loop and
# that block mode blocks on a criterion with no command, as before.
e2e_describe "goal issue-7 active on this branch with one criterion whose command is true; stopHookEnforcement evaluator-loop: no worker variable once, then three stops in a row with each of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE and FLOW_FACTORY_IO alone; then stopHookEnforcement block with one criterion that has no command: no worker variable once, then three stops with FLOW_FACTORY_IO alone; stop_hook_active true throughout"
e2e_plugin_copy hooks/scripts/flow-goal-evaluator.sh '#!/bin/sh
printf "called\n" >> "$E2E_DIR/evaluator.log"
printf "%s\n" "{\"decision\":\"block\",\"reason\":\"evaluator stand-in\"}"'
TF_LOG="$E2E_DIR/evaluator.log"
# tf_log_lines — the lines in the stand-in's log (0 when it was never written).
tf_log_lines() { if [ -f "$TF_LOG" ]; then grep -c . "$TF_LOG"; else printf 0; fi; }
tf_stop_repo '{"flow":{"goals":{"stopHookEnforcement":"evaluator-loop"}}}'
e2e_goal issue-7 feature/issue-7-x active true
TF_GSHA=$(_e2e_sha256 "$E2E_REPO/.flow/goals/issue-7.goal.yaml")
tf_stop
e2e_expect_equal "0 block 1" "$E2E_RC $(tf_decision_of) $(tf_log_lines)" "evaluator-loop, no worker variable: exit status, decision, and lines in the stand-in's log"
: > "$TF_LOG"
for TF_V in FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 "FLOW_FACTORY_IO=$E2E_DIR/io"; do
  for TF_I in 1 2 3; do
    tf_stop "$TF_V"
    e2e_expect_equal "0 approve" "$E2E_RC $(tf_decision_of)" "evaluator-loop, ${TF_V%%=*} alone, stop $TF_I: exit status and decision"
  done
  e2e_expect_equal "0" "$(tf_log_lines)" "evaluator-loop, ${TF_V%%=*} alone: lines in the stand-in's log after three stops"
  e2e_expect_equal "active $TF_GSHA" "$(tf_goal_status) $(_e2e_sha256 "$E2E_REPO/.flow/goals/issue-7.goal.yaml")" "evaluator-loop, ${TF_V%%=*} alone: the goal's lifecycle.status and the goal file's sha256 after three stops"
done

printf '%s\n' '{"flow":{"goals":{"stopHookEnforcement":"block"}}}' > "$E2E_REPO/.claude/settings.flow.json"
python3 - "$E2E_REPO/.flow/goals/issue-7.goal.yaml" <<'PY' || _flow_assert_fail "$E2E_NAME: could not remove the criterion's command"
import sys, yaml
p = sys.argv[1]
g = yaml.safe_load(open(p, encoding="utf-8"))
del g["objective"]["acceptance_criteria"][0]["verification_command"]
yaml.safe_dump(g, open(p, "w", encoding="utf-8"), sort_keys=False)
PY
TF_GSHA=$(_e2e_sha256 "$E2E_REPO/.flow/goals/issue-7.goal.yaml")
tf_stop
e2e_expect_equal "0 block" "$E2E_RC $(tf_decision_of)" "block, a criterion with no command, no worker variable: exit status and decision (as before)"
for TF_I in 1 2 3; do
  tf_stop "FLOW_FACTORY_IO=$E2E_DIR/io"
  e2e_expect_equal "0 approve" "$E2E_RC $(tf_decision_of)" "block, a criterion with no command, FLOW_FACTORY_IO alone, stop $TF_I: exit status and decision"
done
e2e_expect_equal "0" "$(tf_log_lines)" "block: lines in the stand-in's log"
e2e_expect_equal "active $TF_GSHA" "$(tf_goal_status) $(_e2e_sha256 "$E2E_REPO/.flow/goals/issue-7.goal.yaml")" "block, FLOW_FACTORY_IO alone: the goal's lifecycle.status and the goal file's sha256 after three stops"
fi

# ---------------------------------------------------------------- TF-IO4
if tf_want TF-IO4; then
_flow_test_begin "TaskCompleted gate and SessionEnd learn flag: FLOW_FACTORY_IO alone makes a worker (TF-IO4, D-30)"
e2e_new tf-io4-task-learn
e2e_repo main
# Source: design-step D-30 (verify-task-completion.sh and
# session-end-learn.sh test any of the three variables); plan B16 (in a
# worker block counts as warn, the text prefixed "WARNING (stop allowed)");
# plan 1c B22 (in a worker the learn-pending flag goes to FLOW_STATE_DIR,
# never <home>/.claude). The no-variable halves are TF14's and TF22's.
e2e_describe "a dirty completion (a file logged by log-file-changes.sh, no quality run) with FLOW_FACTORY_IO alone; then a journal changed today and SessionEnd with FLOW_FACTORY_IO alone and FLOW_STATE_DIR the job's state folder"
TF_ST="$E2E_DIR/area/jobs/issue-7/state"; TF_TMP="$E2E_DIR/tmp"
mkdir -p "$TF_ST" "$TF_TMP" "$E2E_REPO/src" "$E2E_REPO/.decisions"
printf 'x = 1\n' > "$E2E_REPO/src/app.txt"
e2e_run_hook "FLOW_STATE_DIR=$TF_ST" "TMPDIR=$TF_TMP" hooks/scripts/log-file-changes.sh \
  "$(jq -nc --arg cwd "$E2E_REPO" --arg p "$E2E_REPO/src/app.txt" '{session_id:"s-io4",cwd:$cwd,hook_event_name:"PostToolUse",tool_name:"Write",tool_input:{file_path:$p}}')"
TF_TASK=$(jq -nc --arg cwd "$E2E_REPO" '{session_id:"s-io4",cwd:$cwd,hook_event_name:"TaskCompleted",task_id:"1",task_subject:"ship it"}')
e2e_run_hook "FLOW_STATE_DIR=$TF_ST" "TMPDIR=$TF_TMP" hooks/scripts/verify-task-completion.sh "$TF_TASK"
e2e_expect_equal 2 "$E2E_RC" "no worker variable: exit status (refused, as before)"
TF_REFUSAL=$E2E_ERR
e2e_run_hook "FLOW_STATE_DIR=$TF_ST" "TMPDIR=$TF_TMP" "FLOW_FACTORY_IO=$E2E_DIR/io" hooks/scripts/verify-task-completion.sh "$TF_TASK"
e2e_expect_equal "0 yes" "$E2E_RC $([ "$E2E_ERR" = "WARNING (stop allowed): $TF_REFUSAL" ] && echo yes || echo no)" "FLOW_FACTORY_IO alone: exit status, and stderr is the refusal text prefixed as warn mode prefixes it"
printf '# issue 42\n' > "$E2E_REPO/.decisions/issue-42.md"
e2e_run_hook "FLOW_FACTORY_IO=$E2E_DIR/io" "FLOW_STATE_DIR=$TF_ST" hooks/scripts/session-end-learn.sh '{"session_id":"s1"}'
e2e_expect_equal "0 $(date +%Y-%m-%d) no" "$E2E_RC $(cat "$TF_ST/flow-learn-pending" 2>&1) $([ -e "$E2E_HOME/.claude/flow-learn-pending" ] && echo yes || echo no)" "FLOW_FACTORY_IO alone: exit status, the flag in the job's state folder, and a flag in <home>/.claude"
fi

# ---------------------------------------------------------------- TF-IO5
if tf_want TF-IO5; then
_flow_test_begin "factory-state-guard: a worker's Write, Edit or NotebookEdit under a sessions folder is denied whichever worker variable is set, with and without jq (TF-IO5, D-30)"
tf_factory tf-io5-guard-worker
# Source: design-step D-30 (every site that decides "worker" moves toward the
# worker rule, so no site becomes more permissive; at b412dafd the guard
# denied this write with only FLOW_FACTORY_IO set); the lead's decision on
# the wave 2 checks (keep the sessions deny for every worker, whichever of
# the three variables is set); plan B11 step 2a (the deny and its text);
# TF19 (the same paths for a session).
TF_R="$E2E_HOME/.local/state"
TF_S="$TF_R/flow-factory/sessions"
mkdir -p "$TF_S/modes" "$TF_R/flow-factory/other"
e2e_describe "payload cwd the factory checkout; FLOW_FACTORY_IO alone, FLOW_FACTORY_JOB alone, FLOW_FACTORY_DIRECTIVE alone, and the three together: Write, Edit and NotebookEdit under the hook's sessions folder, a Write without jq, and a Write of another file under flow-factory"
for TF_V in "FLOW_FACTORY_IO=$E2E_DIR/io" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 ALL; do
  if [ "$TF_V" = ALL ]; then
    TF_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 "FLOW_FACTORY_IO=$E2E_DIR/io"); TF_W="JOB, DIRECTIVE and IO"
  else
    TF_ENV=("$TF_V"); TF_W="${TF_V%%=*} alone"
  fi
  tf_guard "${TF_ENV[@]}" Write file_path "$TF_S/modes/x.json"
  tf_expect deny "$TF_W: Write under the sessions folder"
  e2e_expect_equal yes "$([[ "$(tf_reason)" == *"a session folder of the flow factory"* ]] && echo yes || echo no)" "$TF_W: the deny is the sessions-folder text"
  tf_guard "${TF_ENV[@]}" Edit file_path "$TF_S/modes/x.json"
  tf_expect deny "$TF_W: Edit under the sessions folder"
  tf_guard "${TF_ENV[@]}" NotebookEdit notebook_path "$TF_S/modes/x.ipynb"
  tf_expect deny "$TF_W: NotebookEdit under the sessions folder"
  tf_guard "PATH=$(e2e_path_without jq)" "${TF_ENV[@]}" Write file_path "$TF_S/modes/x.json"
  tf_expect deny "$TF_W: without jq, Write under the sessions folder"
  tf_guard "${TF_ENV[@]}" Write file_path "$TF_R/flow-factory/other.txt"
  tf_expect none "$TF_W: Write of another file under flow-factory"
done
fi

# ---------------------------------------------------------------- TF-IO6
if tf_want TF-IO6; then
_flow_test_begin "tier-factory: a worker's command naming a sessions folder is denied whichever worker variable is set, with and without jq (TF-IO6, D-30)"
tf_factory tf-io6-sessions-worker
# Source: design-step D-30 (no site becomes more permissive; at b412dafd,
# with only FLOW_FACTORY_IO set, the session rules denied this command); the
# lead's decision on the wave 2 checks (the sessions deny holds for every
# worker, whichever of the three variables is set); plan B11 step 2 (the
# deny and its text); TF18 (the same command for a session).
# A real worker's payload: its cwd is the job's clone, which the engine puts
# in the worker area, by default <state root>/flow-factory/<area>/
# worktrees/issue-N (bin/_flow_factory_jobs.py job_folders and _worker_root;
# references/flow-runtime-state.md). tier-gate reads factory text in the
# whole payload, the cwd included, so rule 1b reads every command of such a
# worker: a repository path under sessions/modes is denied as well (it errs
# toward denying).
TF_R="$E2E_HOME/.local/state"
TF_S="$TF_R/flow-factory/sessions"
TF_WC="$TF_R/flow-factory/local_repo-0123456789ab/worktrees/issue-7"
mkdir -p "$TF_S/modes" "$TF_WC"
e2e_describe "payload cwd a job clone under the default worker area; FLOW_FACTORY_IO alone, FLOW_FACTORY_JOB alone, FLOW_FACTORY_DIRECTIVE alone, and the three together: a write under the hook's sessions folder, a read of it, the same write without jq, a write of another file under flow-factory, and git add of a repository's own sessions/modes path"
for TF_V in "FLOW_FACTORY_IO=$E2E_DIR/io" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 ALL; do
  if [ "$TF_V" = ALL ]; then
    TF_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 "FLOW_FACTORY_IO=$E2E_DIR/io"); TF_W="JOB, DIRECTIVE and IO"
  else
    TF_ENV=("$TF_V"); TF_W="${TF_V%%=*} alone"
  fi
  tf_run "${TF_ENV[@]}" default "printf '{}' > $TF_S/modes/x.json" "$TF_WC"
  tf_expect deny "$TF_W: a write under the sessions folder"
  e2e_expect_equal yes "$([[ "$(tf_reason)" == *"names a session folder of the flow factory"* ]] && echo yes || echo no)" "$TF_W: the deny is the sessions-folder text"
  tf_run "${TF_ENV[@]}" default "cat $TF_S/modes/x.json" "$TF_WC"
  tf_expect deny "$TF_W: a read under the sessions folder"
  tf_run "PATH=$(e2e_path_without jq)" "${TF_ENV[@]}" default "printf '{}' > $TF_S/modes/x.json" "$TF_WC"
  tf_expect deny "$TF_W: without jq, a write under the sessions folder"
  tf_run "${TF_ENV[@]}" default "printf x > $TF_R/flow-factory/notes.txt" "$TF_WC"
  case "$(tf_decision)" in deny) _e2e_result fail "$TF_W: a write of another file under flow-factory is not denied ($(tf_reason))" ;;
    *) _e2e_result pass "$TF_W: a write of another file under flow-factory is not denied" ;; esac
  tf_run "${TF_ENV[@]}" default "git add src/sessions/modes/x.py" "$TF_WC"
  tf_expect deny "$TF_W: in a job clone, git add src/sessions/modes/x.py"
  e2e_expect_equal yes "$([[ "$(tf_reason)" == *"names a session folder of the flow factory"* ]] && echo yes || echo no)" "$TF_W: in a job clone, the git add deny is the sessions-folder text"
  # Not a worker in the default layout: a payload with no factory text
  # anywhere, the cwd included (the scratch repository's path holds none).
  # A worker gets such a payload only when flow.factory.worktreeRoot names
  # a folder whose path holds no factory text. There, as for a session
  # (whose rules need factory text), the command is not read.
  tf_run "${TF_ENV[@]}" default "git add src/sessions/modes/x.py"
  case "$(tf_decision)" in deny) _e2e_result fail "$TF_W: no factory text anywhere (not the default worker layout): git add src/sessions/modes/x.py is not denied ($(tf_reason))" ;;
    *) _e2e_result pass "$TF_W: no factory text anywhere (not the default worker layout): git add src/sessions/modes/x.py is not denied" ;; esac
done
# Rule 1 comes before rule 1b, and the session rules do not run for a
# worker (tier-factory.sh's rule order; _tg_session_rules leaves a worker's
# payload to the factory rules): a command that names the engine and a
# sessions folder gets the worker text.
e2e_describe "FLOW_FACTORY_IO alone: bin/flow-factory.sh status written into the sessions folder"
tf_run "FLOW_FACTORY_IO=$E2E_DIR/io" default "bin/flow-factory.sh status > $TF_S/modes/x.json"
tf_expect deny "FLOW_FACTORY_IO alone: the engine's status written into the sessions folder"
e2e_expect_equal yes "$([[ "$(tf_reason)" == *"$TF_WDENY"* ]] && echo yes || echo no)" "the deny is rule 1's worker text"
e2e_expect_equal 0 "$(find "$TF_S" -type f | wc -l | tr -d ' ')" "files written under the sessions folder"
fi

# ---------------------------------------------------------------- TF-SPEC1
if tf_want TF-SPEC1; then
_flow_test_begin "tier-factory: the approve-spec ask names the job's spec file at its spec commit (TF-SPEC1)"
# Source: design-step D-19 (the ask text prints the spec file and the first
# 12 hex of spec_commit from the read-only status --json --issue <n>, and keeps
# "spec file: none recorded" when the job has neither or the call fails);
# plan W3-2 step 5.
TF_SC=0123456789abcdef0123456789abcdef01234567
for TF_HALF in recorded none failed; do
tf_factory "tf-spec1-$TF_HALF"
e2e_describe "job issue-7-j1 in needs_spec_approval $([ "$TF_HALF" = none ] && echo 'with no spec_file or spec_commit' || echo "with spec_file .decisions/issue-7.md and spec_commit $TF_SC")$([ "$TF_HALF" = failed ] && echo '; the plugin copy'"'"'s flow-factory.sh exits 1')"
fe_record
fe_enable
if [ "$TF_HALF" = none ]; then
  fe_job 7 needs_spec_approval
else
  fe_job 7 needs_spec_approval "d['spec_file'] = '.decisions/issue-7.md'; d['spec_commit'] = '$TF_SC'"
fi
[ "$TF_HALF" = failed ] && e2e_plugin_copy bin/flow-factory.sh '#!/bin/sh
exit 1'
tf_run default 'flow-factory.sh approve-spec issue-7-j1 --spec-hash abc123abc123'
tf_expect ask "approve-spec in default mode"
if [ "$TF_HALF" = recorded ]; then
  e2e_expect_out "spec file: .decisions/issue-7.md@0123456789ab"
  # The lookup reads job fields only, so it asks status for the job lists
  # alone (--jobs-only; bin/flow-live-job.sh's read): the full status also
  # computes the staleness lines, which run claude --version and gh
  # --version. The half again with a plugin copy whose flow-factory.sh logs
  # its arguments and runs the real script.
  e2e_describe "the same lookup through a flow-factory.sh that logs its arguments"
  e2e_plugin_copy bin/flow-factory-real.sh "$(cat "$E2E_PLUGIN_DIR/bin/flow-factory.sh")"
  e2e_plugin_copy bin/flow-factory.sh "#!/bin/sh
printf '%s\\n' \"\$*\" >> '$E2E_DIR/ff-args.log'
exec \"\$(dirname \"\$0\")/flow-factory-real.sh\" \"\$@\""
  tf_run default 'flow-factory.sh approve-spec issue-7-j1 --spec-hash abc123abc123'
  tf_expect ask "approve-spec in default mode, through the logging copy"
  e2e_expect_out "spec file: .decisions/issue-7.md@0123456789ab"
  e2e_expect_equal "status --json --issue 7 --jobs-only" "$(cat "$E2E_DIR/ff-args.log" 2>/dev/null)" "the arguments the approve-spec lookup gave flow-factory.sh"
else
  e2e_expect_out "spec file: none recorded"
fi
done
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_tf_unknown=""
for _tf_id in ${TF_ONLY:-}; do
  case "$_tf_ran" in *" $_tf_id "*) ;; *) _tf_unknown="$_tf_unknown $_tf_id" ;; esac
done
if [ -n "$_tf_unknown" ]; then
  _flow_test_begin "TF_ONLY names only scenarios of this file"
  e2e_new tf-only-unknown-id
  e2e_describe "TF_ONLY='${TF_ONLY}' names ids that are not scenarios of this file:$_tf_unknown"
  for _tf_id in $_tf_unknown; do
    _e2e_result fail "TF_ONLY names $_tf_id, which is not a scenario of this file"
  done
fi
