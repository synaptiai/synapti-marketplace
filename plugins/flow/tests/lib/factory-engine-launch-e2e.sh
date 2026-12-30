# shellcheck shell=bash
# Helpers for the factory launcher test files (e2e-factory-engine-launch.test.sh
# and e2e-factory-engine-launch-2.test.sh), sourced after tests/lib/e2e.sh and
# tests/lib/factory-e2e.sh: the scenario setups (la_seed, la_review_seed), the
# launch and wait drivers, the readers of the worker stand-in's argv,
# environment and output, and the values they read. Each file keeps its own
# LA_ONLY filter (la_run) and its own end checks.

LA_ID=issue-7-j1-build-1

# la_plugin [<build template text>] — run this scenario against a plugin copy
# holding templates/factory/build.prompt.md with that text (none when the
# argument is absent).
la_plugin() {
  if [ "$#" -gt 0 ]; then
    e2e_plugin_copy templates/factory/build.prompt.md "$1"
  else
    E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
    e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_ACTIVE_PLUGIN" || _flow_assert_fail "$E2E_NAME: cannot copy the plugin"
    # The plugin ships build.prompt.md from phase 1d (design-step D-23); the
    # copy drops it.
    rm -f "$E2E_ACTIVE_PLUGIN/templates/factory/build.prompt.md"
    printf 'plugin for this scenario: a copy without templates/factory/build.prompt.md\n' | _e2e_art
  fi
}

# la_settings <jq expression> — apply it to the scratch user settings.
la_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}

# la_seed [job edits] [directive edits] — the scenario's main checkout, probe
# record (LA_RECORD_EDITS), enabled factory, job issue-7-j1 in build whose
# current directive is LA_ID, its clone, and the directive. A job the edits
# put in review or rework also gets J/in-copies/review-context.env
# (la_review_context).
la_seed() {
  e2e_repo main
  fe_record "${LA_RECORD_EDITS:-}"
  fe_enable
  fe_job 7 build "d['directive'] = '$LA_ID'
${1:-}"
  fe_job_clone 7
  fe_directive "$LA_ID" "${2:-}"
  LA_F=$(fe_factory_dir)
  LA_J="$LA_F/jobs/issue-7"
  case "$(jq -r .state "$LA_J/job.json")" in review|rework) la_review_context "$LA_J" ;; esac
}

# la_review_context <job folder> [marker cycle] [resolution cycle] — write
# <job folder>/in-copies/review-context.env with the ten keys of
# references/flow-factory.md (cycles 1 by default). A review or rework stage's
# end reads MARKER_CYCLE or RESOLUTION_CYCLE from it (#359 design-step F-09),
# and a launch made directly by a test never passes through the launch step
# of `next` that writes it; the launcher copies it to in/, where the worker
# stand-in reads the same values.
la_review_context() {
  mkdir -p "$1/in-copies"
  printf '%s\n' PR_NUM=12 PR_HEAD_OID=1111111111111111111111111111111111111111 PR_BASE_REF=main \
    PR_BASE_OID=2222222222222222222222222222222222222222 LINKED_ISSUE=7 REVIEW_MODE=self REVIEW_CYCLE=1 \
    ROUTE_CYCLE=1 "MARKER_CYCLE=${2:-1}" "RESOLUTION_CYCLE=${3:-1}" > "$1/in-copies/review-context.env"
}

# la_next_directive <id> [edits] — another directive of the job, made current.
la_next_directive() {
  fe_directive "$1" "${2:-}"
  jq --arg d "$1" '.directive = $d' "$LA_J/job.json" > "$LA_J/job.json.t" && mv "$LA_J/job.json.t" "$LA_J/job.json"
}

la_launch() { e2e_run_bin bin/flow-factory.sh launch "${1:-$LA_ID}"; }

# la_build_ok — after la_seed, for a scenario whose build run must end in
# stage_succeeded (phase 1d, plan W2-2 step 6): the job's marked spec
# sections committed in its clone (fe_seed_spec) and a PASS from the verdict
# judge stand-in, which charges nothing; the worker stand-in's default build
# outputs give the commit, the active goal and the two evidence files.
la_build_ok() {
  fe_seed_spec "$(jq -r .worktree "$LA_J/job.json")" issue-7-j1
  fe_verdict_says PASS
}

# la_wait [id] [seconds] — wait for the result (or a shell pending-report
# line), then for the launcher named in the lease to be gone.
la_wait() {
  local id="${1:-$LA_ID}" lp
  fe_wait_for "${2:-60}" "[ -f '$LA_J/results/$id.json' ] || [ -s '$LA_J/directives/$id.pending-report.jsonl' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$LA_J/directives/$id.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 10 "! kill -0 $lp 2>/dev/null"
  fe_art_state 7
}

# la_arg_after <n> <flag> — the argument after <flag> in claude-argv-<n>.txt.
la_arg_after() { awk -v f="$2" 'p { print; exit } $0 == f { p = 1 }' "$E2E_BIN/claude-argv-$1.txt" 2>/dev/null; }
la_has_arg() { grep -qxF -- "$2" "$E2E_BIN/claude-argv-$1.txt" 2>/dev/null && echo yes || echo no; }

# la_rules <n> — the rules after --disallowedTools in start n's argv, one per
# line, up to the next -- flag.
la_rules() { awk '$0 == "--disallowedTools" { p = 1; next } p && /^--/ { exit } p' "$E2E_BIN/claude-argv-$1.txt" 2>/dev/null; }
la_rule() { la_rules "$1" | grep -xF -- "$2" >/dev/null && echo yes || echo no; }
# la_runtime — the runtime folder relative to the main checkout (F is
# <main>/<runtime folder>/factory).
la_runtime() { "$(fe_python)" -I -c 'import os, sys; print(os.path.relpath(os.path.dirname(os.path.realpath(sys.argv[1])), os.path.realpath(sys.argv[2])))' "$LA_F" "$E2E_REPO"; }
# The plugin's default protected set, design-step E-05, in its order; the
# goals pattern is added by the caller with la_runtime.
LA_DEFAULT_RULES='Edit(.claude/**)
Edit(.mcp.json)
Edit(**/CLAUDE.md)
Edit(**/CLAUDE.local.md)
Edit(AGENTS.md)
Edit(.flow/workflows/**)
Edit(.flow/triggers/**)
Edit(.github/workflows/**)
Edit(.github/actions/**)
Edit(CODEOWNERS)
Edit(.github/CODEOWNERS)
Edit(docs/CODEOWNERS)'
# The Bash rules of design execution_model L78, in DISALLOWED_BASH's order.
LA_BASH_RULES='Bash(git push:*)
Bash(gh api:*)
Bash(gh issue create:*)
Bash(gh issue comment:*)
Bash(gh issue edit:*)
Bash(gh issue close:*)
Bash(gh pr create:*)
Bash(gh pr comment:*)
Bash(gh pr review:*)
Bash(gh pr edit:*)
Bash(gh pr ready:*)
Bash(gh pr close:*)
Bash(gh pr merge:*)
Bash(gh pr checkout:*)'

# la_jq <file> <expression> — one value of a JSON file, as jq prints it.
la_jq() { jq -r "$2" "$1" 2>/dev/null; }
la_cents() { jq -r "($2) * 100 | round" "$1" 2>/dev/null; }

la_env_has() { grep -q "^$2=" "$E2E_BIN/claude-env-$1.txt" 2>/dev/null && echo yes || echo no; }
la_env_value() { sed -n "s/^$2=//p" "$E2E_BIN/claude-env-$1.txt" 2>/dev/null | head -n 1; }

# la_block <n> — the n-th start's output in claude-script.out, without its
# `--- start` line.
la_block() { awk -v n="$1" '$0 == "--- start" { k++; next } k == n' "$E2E_BIN/claude-script.out" 2>/dev/null; }

la_launches() { if [ -f "$E2E_BIN/claude-launches.log" ]; then wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' '; else echo 0; fi; }

# la_note_script — worker-script lines that write, for the directive
# running, the clone's git status to $E2E_DIR/status-<id>.txt and
# in/snapshot.md (or the word absent) to $E2E_DIR/note-<id>.txt. The worker
# stand-in runs it in place of the platform stand-in, which would run the
# slash command's whole command file.
la_note_script() {
  printf '%s\n' "git status --porcelain > $E2E_DIR/status-\$FLOW_FACTORY_DIRECTIVE.txt" \
    "if [ -e \"\$FLOW_FACTORY_IO/in/snapshot.md\" ]; then cat \"\$FLOW_FACTORY_IO/in/snapshot.md\"; else echo absent; fi > $E2E_DIR/note-\$FLOW_FACTORY_DIRECTIVE.txt"
}

# la_expect_template_prompt <template> <sed expression> <n> — the prompt of
# start n is the shipped template with the sed expression applied, byte for
# byte (the expected text comes from the shipped file, not the launcher).
la_expect_template_prompt() {
  sed "$2" "$E2E_PLUGIN_DIR/templates/factory/$1" > "$E2E_DIR/want-prompt-$3.txt"
  e2e_expect_equal "" "$(cmp "$E2E_DIR/want-prompt-$3.txt" "$E2E_BIN/claude-stdin-$3.txt" 2>&1)" "the prompt of start $3 is $1 filled, byte for byte"
}

# la_parse_arg <command.md> <variable> <n> — run the argument parse of the
# shipped command file (the lines from `_RAW="$ARGUMENTS"` to the first
# `esac` of the fence that holds it) with $ARGUMENTS replaced, as Claude Code
# replaces it, by the text of start n's prompt after the command word and its
# space, with the prompt's trailing line end trimmed (Claude Code trims the
# argument string; a trailing LF left in would itself fail the digits test).
# Prints the variable's value to E2E_OUT.
la_parse_arg() {
  e2e_fence "$E2E_PLUGIN_DIR/commands/$1" '_RAW="$ARGUMENTS"' \
    | awk 'index($0, "_RAW=\"$ARGUMENTS\"") == 1 { p = 1 } p { print } p && /^esac/ { exit }' > "$E2E_DIR/parse.sh.raw"
  python3 - "$E2E_DIR/parse.sh.raw" "$E2E_BIN/claude-stdin-$3.txt" "$2" > "$E2E_DIR/parse.sh" <<'LAPARSE'
import sys
code = open(sys.argv[1], encoding="utf-8").read()
prompt = open(sys.argv[2], encoding="utf-8").read().rstrip("\n")
arg = prompt.split(" ", 1)[1] if " " in prompt else ""
sys.stdout.write(code.replace("$ARGUMENTS", arg) + 'printf "%s" "$' + sys.argv[3] + '"\n')
LAPARSE
  { printf 'argument parse of %s run on start %s prompt:\n' "$1" "$3"; cat "$E2E_DIR/parse.sh"; } | _e2e_art
  E2E_OUT=$(bash "$E2E_DIR/parse.sh" 2>&1)
  printf '%s=%s\n' "$2" "$E2E_OUT" | _e2e_art
}

LA_SUCCESS='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'

# sb_refused <reason> — the launch refused with that reason, no worker run,
# no attempt counted, a launch_not_started event naming it.
sb_refused() {
  e2e_expect_equal 5 "$E2E_RC" "launch exit status"
  e2e_expect_equal "$1" "$(la_jq "$LA_J/directives/${2:-$LA_ID}.json" .not_started_reason)" "not_started_reason"
  e2e_expect_equal 0 "$(la_launches)" "claude launches"
  e2e_expect_equal 0 "$(la_jq "$LA_J/job.json" .attempt)" "job attempt"
  e2e_expect_equal yes "$(jq -r --arg r "$1" 'select(.type == "launch_not_started" and .reason == $r) | "yes"' \
    "$LA_J/events.jsonl" 2>/dev/null | head -n 1)" "launch_not_started event with reason $1"
}
# sb_clone_commit <path> <content> [message] — commit a file in the job clone.
sb_clone_commit() {
  local wt
  wt=$(la_jq "$LA_J/job.json" .worktree)
  mkdir -p "$(dirname "$wt/$1")"
  printf '%s\n' "$2" > "$wt/$1"
  ( cd "$wt" && git add -f -- "$1" && git commit -q -m "${3:-add $1}" )
}

LA_RV=issue-7-j1-review-1

# la_review_seed [job edits] — la_seed with job issue-7-j1 in review whose
# current directive is LA_RV, and a plugin copy whose review template is
# `/flow:review {pr}`.
la_review_seed() {
  la_seed "d['state'] = 'review'; d['directive'] = '$LA_RV'
${1:-}"
  fe_directive "$LA_RV"
  e2e_plugin_copy templates/factory/review.prompt.md '/flow:review {pr}'
}
