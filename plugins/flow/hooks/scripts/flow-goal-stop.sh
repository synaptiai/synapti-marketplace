#!/usr/bin/env bash
# [flow] Stop hook: FlowGoal enforcement.
#
# Fires after every conversation turn. Three modes (read from cascade key
# flow.goals.stopHookEnforcement; default: warn):
#
#   warn (default)   — the stop is ALWAYS allowed. When the active goal lacks
#                      evidence the hook emits {"decision":"approve"} whose
#                      reason starts with "FLOW_GOAL_INCOMPLETE — stop ALLOWED
#                      (stopHookEnforcement=warn)" and prints the same text to
#                      stderr so the user sees it. No model call, unless
#                      systemOne.uses["goal.warn-evidence"] is shadow or on
#                      (_warn_s1 below).
#   block            — same deterministic check, but emits {"decision":"block"}
#                      so the reason is injected as the next-turn prompt and the
#                      agent keeps working. Blocks on failing ACs, path
#                      violations, and ACs with no verification_command.
#                      Verification commands execute only when the goal is
#                      trusted (bin/flow-goal-trust.sh) or
#                      flow.goals.executeVerificationCommands is true; an
#                      untrusted goal's not-executed ACs are reported but never
#                      block on their own (that would be a permanent block).
#                      Consecutive blocks for one (session, goal) are capped at
#                      flow.goals.failAfterStuckTurns (default 3): once the cap
#                      is reached the stop is approved with FLOW_GOAL_BLOCK_CAP.
#   evaluator-loop   — delegate to flow-goal-evaluator.sh which spawns a
#                      Haiku subprocess to judge progress. Opt-in; ~$0.001/turn.
#
# In a flow factory worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or
# FLOW_FACTORY_IO set and not empty) the mode is warn whatever the setting
# says. The engine's verdict step, run outside the worker after the stage,
# decides the worker's goal, so the stop is always allowed, the evaluator is
# never called, and nothing here writes the goal. The checks run no goal
# command there either (FLOW_CHECKS_NO_EXEC in _run_report).
#
# The Stop hook is NOT a full reasoning engine. It checks file-backed state
# and emits structured JSON. The active reasoning happens in /flow:goal
# evaluate (manual) or in flow-goal-evaluator.sh (opt-in evaluator-loop).
#
# Stop hook input (stdin JSON): session_id, transcript_path, stop_hook_active,
# cwd. session_id keys the block counter; stop_hook_active (true when a Stop
# hook already blocked this turn) tells the counter whether a block is
# consecutive.
#
# Block counter state: <state dir>/sessions/ (<state dir>: cascade-resolve.sh --state-dir)
# <session_id>/stop-blocks.json — {"goal_id","count","updated_at"}.

set -uo pipefail
# An exported CDPATH makes cd print the directory it found, which turns a
# captured `cd X && pwd` into two lines.
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }
# Keep the repository out of PYTHONPATH before python3 starts: the interpreter
# imports sitecustomize from each element at startup. An isolated python3 (-I:
# it reads neither PYTHONPATH nor the working directory) keeps only elements
# that are directories outside the repository and not at or above the working
# directory, comparing directories by identity, not by how the path is spelled;
# tests/syspath-guard.test.sh has the reasons. FLOW_USER_PYTHONPATH keeps the
# original for commands run for the user.
[ -n "${FLOW_USER_PYTHONPATH+x}" ] || export FLOW_USER_PYTHONPATH="${PYTHONPATH-}" FLOW_USER_PYTHONPATH_SET="${PYTHONPATH+1}" FLOW_USER_PYTHONSAFEPATH="${PYTHONSAFEPATH-}" FLOW_USER_PYTHONSAFEPATH_SET="${PYTHONSAFEPATH+1}"
_flow_pp=""; if [ -n "${PYTHONPATH-}" ]; then _flow_pp=$(python3 -I -c 'exec("import os, sys\ndef ids(p):\n    out = set()\n    while True:\n        try:\n            st = os.stat(p)\n        except OSError:\n            return out\n        out.add((st.st_dev, st.st_ino))\n        q = os.path.dirname(p)\n        if q == p:\n            return out\n        p = q\ntry:\n    cwd = os.getcwd()\nexcept OSError:\n    sys.exit(0)\ntop = d = cwd\nwhile True:\n    if os.path.lexists(os.path.join(d, \".git\")):\n        top = d\n        break\n    q = os.path.dirname(d)\n    if q == d:\n        break\n    d = q\nst = os.stat(top)\ntop_id = (st.st_dev, st.st_ino)\nup = ids(cwd)\nkeep = []\nfor e in os.environ.get(\"PYTHONPATH\", \"\").split(\":\"):\n    if not e.startswith(\"/\"):\n        continue\n    r = os.path.realpath(e)\n    if \":\" in r or chr(10) in r or not os.path.isdir(r):\n        continue\n    try:\n        st = os.stat(r)\n    except OSError:\n        continue\n    if (st.st_dev, st.st_ino) in up or top_id in ids(r):\n        continue\n    keep.append(r)\nsys.stdout.buffer.write(os.fsencode(\":\".join(keep)))")' 2>/dev/null) || _flow_pp=""; fi
if [ -n "$_flow_pp" ]; then export PYTHONPATH="$_flow_pp"; else unset PYTHONPATH; fi
export PYTHONSAFEPATH=1

# Graceful degradation. Without these tools, we can't safely evaluate the
# state — exit 0 with a no-op decision so the stop completes normally. Emit
# a one-line stderr notice on first miss per session so users aren't blind to
# the degradation (silent skip masks misconfigured environments).
_flow_warned_once() {
  # Under the user's home as cascade-resolve.sh --user-home gives it: a HOME
  # the repository sets does not move the marker. No home: warn every time.
  local home
  home=$("${BASH:-bash}" "${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}/bin/cascade-resolve.sh" --user-home 2>/dev/null) || home=""
  case "$home" in /*) ;; *) return 1 ;; esac
  local sentinel="${home}/.claude/flow-degraded-${1}"
  [ -e "$sentinel" ] && return 0
  mkdir -p "$(dirname "$sentinel")" 2>/dev/null && : > "$sentinel" 2>/dev/null
  return 1
}
command -v jq      >/dev/null 2>&1 || { _flow_warned_once jq      || echo "flow: jq unavailable — FlowGoal enforcement disabled" >&2; echo '{"decision":"approve","reason":"jq unavailable"}'; exit 0; }
command -v python3 >/dev/null 2>&1 || { _flow_warned_once python3 || echo "flow: python3 unavailable — FlowGoal enforcement disabled" >&2; echo '{"decision":"approve","reason":"python3 unavailable"}'; exit 0; }
# When Flow removed a PYTHONPATH entry, a PyYAML found only there is gone:
# say so, rather than only "install it".
_flow_pp_note=""
# The cleaned value names kept elements by their resolved path, so compare how
# many elements each has, not their text.
_flow_n() { [ -n "$1" ] || { echo 0; return; }; printf '%s:' "$1" | LC_ALL=C tr -cd ':' | wc -c | tr -d ' '; }
if [ "$(_flow_n "${FLOW_USER_PYTHONPATH-}")" != "$(_flow_n "${PYTHONPATH-}")" ]; then _flow_pp_note="; Flow uses only PYTHONPATH entries that are directories outside the repository and not at or above the working directory"; fi
python3 -c "import os, sys; sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and not (os.path.isdir(p) and os.access(os.curdir, os.X_OK) and os.path.samefile(p, os.curdir))]; import yaml" >/dev/null 2>&1 || { _flow_warned_once pyyaml || echo "flow: PyYAML unavailable (pip install pyyaml${_flow_pp_note}) — FlowGoal enforcement disabled" >&2; echo '{"decision":"approve","reason":"PyYAML unavailable"}'; exit 0; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-${SCRIPT_DIR}/../..}"
# System One for warn mode (goal.warn-evidence); see _warn_s1 below.
# shellcheck source=lib/goal-s1.sh
. "$SCRIPT_DIR/lib/goal-s1.sh" 2>/dev/null || _goal_s1_mode() { printf off; }

# Recursion guard — short-circuit when this hook fires inside the
# evaluator-loop's judge subprocess. The active-mode script sets this env
# var before invoking `claude --print`; without this guard we'd fork-bomb
# (judge → its Stop hook → judge → ...).
if [ "${CLAUDE_HOOK_GOAL_JUDGE_MODE:-}" = "true" ]; then
  echo '{"decision":"approve","reason":"judge mode"}'
  exit 0
fi

# Resolve mode from settings cascade. cascade-resolve.sh warns on stderr and
# skips a settings file it cannot parse; every caller discards that warning with
# 2>/dev/null, which is harmless where the default is the safer answer. Here it
# is not: the default is `warn`, so a project whose settings.flow.json asks for
# `block` silently drops to `warn` when that file is corrupt — the enforcement
# the project asked for, off, with nothing said. Keep the warning and surface it.
_CASCADE_OUT=$("${PLUGIN_ROOT}/bin/cascade-resolve.sh" --default "warn" '.flow.goals.stopHookEnforcement // empty' 2>&1)
# The resolved value goes to stdout, the skip notices to stderr with a WARN
# prefix. Merging and splitting on that prefix keeps both without a temp file
# in a hook that fires on every stop.
MODE=$(printf '%s\n' "$_CASCADE_OUT" | grep -v 'WARN:' | head -1)
CASCADE_WARN=$(printf '%s\n' "$_CASCADE_OUT" | grep 'WARN:' | head -3)
[ -z "$MODE" ] && MODE="warn"
if [ -n "$CASCADE_WARN" ]; then
  # Not fatal: the cascade still resolved something. But the user is told, so a
  # settings file that stopped being read does not look like a setting nobody set.
  printf 'flow-goal-stop.sh: settings could not be fully read, enforcement mode resolved to %s — %s\n' \
    "$MODE" "$(printf '%s' "$CASCADE_WARN" | tr '\n' ' ')" >&2
fi
# A factory worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or
# FLOW_FACTORY_IO set and not empty) takes warn mode whatever the cascade
# says: the engine's verdict step decides the goal after the stage, so the
# stop is allowed and neither this hook nor flow-goal-evaluator.sh writes it.
if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then
  MODE="warn"
fi

# Read Stop event payload. We tolerate missing fields — the hook fires in
# many shapes (compact replays, harness tests, etc.).
EVENT=$(cat 2>/dev/null || echo '{}')
STOP_ACTIVE=$(echo "$EVENT" | jq -r '.stop_hook_active // false' 2>/dev/null)
SESSION_ID=$(echo "$EVENT" | jq -r '.session_id // "unknown"' 2>/dev/null)
# Sanitize SESSION_ID before it becomes a path segment: [A-Za-z0-9_-], max 64.
SESSION_ID=$(printf '%s' "$SESSION_ID" | tr -cd 'A-Za-z0-9_-' | head -c 64)
[ -z "$SESSION_ID" ] && SESSION_ID="anon"

# Find the active goal (lifecycle.status == active) whose scope.branch is the
# current branch. Goal files are committed, so a branch can carry active goals
# for other issues (merged in from main, say): the hook judges only the one
# that owns this branch, and with none it does nothing. The selection is
# bin/flow-active-goal.sh --branch-strict, the lookup the evaluator and the
# merge gate use, not a second copy of the rule. With no branch to go by
# (detached HEAD) it is the most recently modified active goal. RT is the
# runtime directory (flow.runtime.stateDir, bin/flow-runtime-dir.sh, default
# .flow), resolved once here and passed to the lookup and the evaluator.
#
# Never through a symlink. A repository can commit the runtime directory or
# its goals, or a goal file, as a symlink to something outside the checkout,
# and a goal read through it belongs to the link's target: the hook would
# block or approve on it. The lookup refuses it (exit 2) and the refusal is
# reported, the goal treated as absent.
RT=$("${BASH:-bash}" "${PLUGIN_ROOT}/bin/flow-runtime-dir.sh") || RT=""
[ -n "$RT" ] || RT=".flow"
# lib/goal-s1.sh passes it to flow-s1.sh.
_GOAL_S1_RT="$RT"
ACTIVE_GOAL=$("${BASH:-bash}" "${PLUGIN_ROOT}/bin/flow-active-goal.sh" --path --branch-strict --runtime-dir "$RT" 2>/dev/null)
_GOAL_LOOKUP_EXIT=$?
_GOAL_LOOKUP_MSG=""
if [ "$_GOAL_LOOKUP_EXIT" -gt 1 ]; then
  # The lookup says why on stderr, which the call above discards. Its first
  # line is asked for again here, only when there is something to say.
  _GOAL_LOOKUP_MSG=$({ "${BASH:-bash}" "${PLUGIN_ROOT}/bin/flow-active-goal.sh" --path --branch-strict --runtime-dir "$RT" >/dev/null; } 2>&1 | head -1 | LC_ALL=C tr '\000-\037\177' ' ')
  _GOAL_LOOKUP_MSG=${_GOAL_LOOKUP_MSG#flow-active-goal.sh: }
fi
case "$_GOAL_LOOKUP_EXIT" in
  0) ;;
  1) ACTIVE_GOAL="" ;;
  2)
    # Refused (a symlink on the way to a goal), or the lookup could not run
    # (python3 or PyYAML missing): either way no goal of this repository is
    # read.
    ACTIVE_GOAL="!refused:${_GOAL_LOOKUP_MSG:-the goal lookup could not run, so no goal is read}" ;;
  3)
    ACTIVE_GOAL="!degenerate:${_GOAL_LOOKUP_MSG:-more than one active goal owns the current branch}" ;;
  4)
    # "<path> could not be read: <why>" — the hook names the path.
    _GOAL_LOOKUP_MSG=${_GOAL_LOOKUP_MSG%% could not be read*}
    ACTIVE_GOAL="!unreadable:${_GOAL_LOOKUP_MSG:-a goal file}" ;;
  *)
    ACTIVE_GOAL="!unreadable:the goal lookup (exit $_GOAL_LOOKUP_EXIT${_GOAL_LOOKUP_MSG:+: $_GOAL_LOOKUP_MSG})" ;;
esac

# A goal file that could not be read is not "no active flow goal" — the hook
# cannot tell whether the one it could not parse was the active one.
case "${ACTIVE_GOAL}" in
  '!refused:'*)
    # Refused, not unreadable: the goal is not this repository's, so there is
    # no active goal here. Said on stderr, which reaches the user, and in the
    # reason.
    REFUSAL=${ACTIVE_GOAL#\!refused:}
    printf 'flow-goal-stop.sh: %s\n' "$REFUSAL" >&2
    jq -nc --arg r "no active flow goal: $REFUSAL" '{decision:"approve", reason:$r}'
    exit 0
    ;;
  '!degenerate:'*)
    # Two active goals own this branch: the hook cannot tell which one it is
    # to judge, so it judges neither and says so.
    DEGENERATE=${ACTIVE_GOAL#\!degenerate:}
    REASON="FLOW_GOAL_UNCHECKED — stop ALLOWED; ${DEGENERATE}; run /flow:goal history and clear the extra goal"
    printf '%s\n' "$REASON" >&2
    jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
    exit 0
    ;;
  '!unreadable:'*)
    UNREADABLE_GOAL=${ACTIVE_GOAL#\!unreadable:}
    REASON="FLOW_GOAL_UNCHECKED — stop ALLOWED; ${UNREADABLE_GOAL} could not be read, so whether a goal is active is unknown"
    printf '%s\n' "$REASON" >&2
    jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
    exit 0
    ;;
esac

# Fast-path: no $RT/goals, or no active goal owns this branch — be silent.
if [ -z "${ACTIVE_GOAL}" ]; then
  echo '{"decision":"approve","reason":"no active flow goal"}'
  exit 0
fi

GOAL_NAME=$(basename "${ACTIVE_GOAL}" .goal.yaml)

# ---------------------------------------------------------------------------
# Consecutive-block counter (block mode only). One file per session; the
# goal id is stored inside so a goal switch resets the count.
# Per-user state is kept where cascade-resolve.sh --state-dir says: FLOW_STATE_DIR
# only when the user, not the repository, chose it.
STATE_DIR=$("${BASH:-bash}" "${PLUGIN_ROOT}/bin/cascade-resolve.sh" --state-dir) || STATE_DIR=""
# When the resolver gives nothing, keep no state rather than guess from HOME,
# which a repository can set.
[ -n "$STATE_DIR" ] || STATE_DIR="/nonexistent/.claude/flow-state"
BLOCKS_DIR="${STATE_DIR}/sessions/${SESSION_ID}"
BLOCKS_FILE="${BLOCKS_DIR}/stop-blocks.json"

# Prints the count recorded for the active goal (0 when absent, malformed,
# a symlink, or recorded for another goal).
_read_block_count() {
  local count
  if [ -L "$BLOCKS_FILE" ] || [ ! -f "$BLOCKS_FILE" ]; then
    echo 0
    return
  fi
  count=$(jq -r --arg g "$GOAL_NAME" 'if .goal_id == $g then (.count // 0) else 0 end' "$BLOCKS_FILE" 2>/dev/null)
  case "$count" in ''|*[!0-9]*) count=0 ;; esac
  echo "$count"
}

# Writes the count for the active goal. Best-effort: a failed write leaves
# the previous count in place, which only means the cap fires later.
_write_block_count() {
  local count="$1" tmp
  if [ -L "$BLOCKS_FILE" ]; then
    echo "flow-goal-stop: refusing — $BLOCKS_FILE is a symlink (block counter not updated)" >&2
    return
  fi
  mkdir -p "$BLOCKS_DIR" 2>/dev/null && chmod 0700 "$STATE_DIR" "$BLOCKS_DIR" 2>/dev/null
  tmp=$(mktemp "${BLOCKS_DIR}/.stop-blocks.XXXXXX" 2>/dev/null) || return
  if jq -nc --arg g "$GOAL_NAME" --argjson c "$count" --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
       '{goal_id:$g, count:$c, updated_at:$t}' > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$BLOCKS_FILE" 2>/dev/null || rm -f "$tmp"
  else
    rm -f "$tmp"
  fi
}

# ---------------------------------------------------------------------------
# Deterministic report. Shared by warn, block, and the unknown-mode fallback.
_run_report() {
  # The checks script prints {"error": ...} AND exits non-zero when it cannot
  # read the goal, so `|| echo '{}'` left TWO json documents in REPORT: every
  # extractor below then came back empty, the count coerced to 0, and both
  # callers reported "goal evidence complete" about a goal nobody could read.
  # Keep the exit, and let the callers say what actually happened.
  REPORT_ERROR=""
  # A factory worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or
  # FLOW_FACTORY_IO set) can write the goal and the trust
  # ledger, and this hook runs outside its sandbox: the checks report each
  # command not_executed there (plan 1c B8 step 8).
  if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then
    REPORT=$(FLOW_CHECKS_NO_EXEC=1 "${PLUGIN_ROOT}/hooks/scripts/flow-run-deterministic-checks.sh" "${ACTIVE_GOAL}" 2>/dev/null); REPORT_EXIT=$?
  else
    REPORT=$(FLOW_CHECKS_NO_EXEC= "${PLUGIN_ROOT}/hooks/scripts/flow-run-deterministic-checks.sh" "${ACTIVE_GOAL}" 2>/dev/null); REPORT_EXIT=$?
  fi
  if [ "$REPORT_EXIT" -ne 0 ]; then
    REPORT_ERROR=$(printf '%s' "$REPORT" | jq -r '.error // empty' 2>/dev/null)
    [ -n "$REPORT_ERROR" ] || REPORT_ERROR="the deterministic checks exited ${REPORT_EXIT}"
    REPORT='{}'
  fi
  # Every incomplete id; warn mode may take some out (_warn_s1) before the cut
  # to 5 that the message shows.
  INCOMPLETE_ALL=$(echo "$REPORT" | jq -r '.incomplete_acs[]?' 2>/dev/null)
  INCOMPLETE=$(printf '%s\n' "$INCOMPLETE_ALL" | sed '/^$/d' | head -5)
  FAILING=$(echo "$REPORT"    | jq -r '.failing[]?'        2>/dev/null | head -5)
  PATH_VIOLATIONS=$(echo "$REPORT" | jq -r '.path_violations[]?' 2>/dev/null | head -5)
  NOT_EXECUTED_COUNT=$(echo "$REPORT" | jq -r '.not_executed | length' 2>/dev/null)
  case "$NOT_EXECUTED_COUNT" in ''|*[!0-9]*) NOT_EXECUTED_COUNT=0 ;; esac
  # Incomplete ACs that are NOT merely "not executed": no verification_command
  # at all, or the command could not be launched. These block in block mode.
  BLOCKING_INCOMPLETE=$(echo "$REPORT" | jq -r '(.not_executed // []) as $ne | .incomplete_acs[]? | select(. as $id | $ne | index($id) | not)' 2>/dev/null | head -5)
  TRUSTED=$(echo "$REPORT" | jq -r '.trusted // false' 2>/dev/null)
}

# Composes the multi-line reason. Every attacker-influenceable value
# (GOAL_NAME from the filename, AC ids from the goal YAML, filenames from
# `git diff --name-only`) is passed via argv — NEVER interpolated into the
# Python source — so quote characters in an AC id cannot inject code.
#   $1 header line, $2 incomplete ids, $3 failing ids, $4 path violations,
#   $5 not-executed count, $6 trusted (true|false), $7 trailing sentence,
#   $8 criteria System One found supported by recorded evidence (warn mode, on)
_compose_reason() {
  python3 - "$GOAL_NAME" "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$ACTIVE_GOAL" "$PLUGIN_ROOT" "${8:-}" <<'PYEOF'
import sys
goal_name, header, inc, fail, viol, ne_count, trusted, trailer, goal_path, plugin_root, supported = sys.argv[1:12]
inc, fail, viol = inc.strip(), fail.strip(), viol.strip()
parts = [header, f'Active goal: {goal_name}']
if inc:
    parts.append('Missing evidence for: ' + ', '.join(inc.split()))
if supported:
    parts.append('Supported by recorded evidence (System One; not a verdict): ' + supported)
if fail:
    parts.append('Failing acceptance criteria: ' + ', '.join(fail.split()))
if viol:
    parts.append('Path-boundary violations: ' + ', '.join(viol.splitlines()))
if ne_count.isdigit() and int(ne_count) > 0 and trusted != 'true':
    parts.append(
        f'{ne_count} acceptance criteria not executed because goal {goal_name} is not trusted '
        f'(flow.goals.executeVerificationCommands is false). To trust it: '
        f'{plugin_root}/bin/flow-goal-trust.sh record --goal-file {goal_path}'
    )
parts.append(f'Next action: /flow:goal evaluate {goal_name}')
if trailer:
    parts.append(trailer)
print('\n'.join(parts))
PYEOF
}

ENFORCE_HINT='To enforce, set flow.goals.stopHookEnforcement to block.'

# _warn_s1 — System One for warn mode (systemOne.uses["goal.warn-evidence"]).
# For each criterion with no verification command whose recorded evidence
# includes a deterministic sidecar, ask whether that evidence shows the
# criterion holds. In on mode a criterion leaves INCOMPLETE when its call
# answered (flow-s1.sh exits 0 only at a confidence at or above the site
# threshold) and p >= 0.5, and is then named in SUPPORTED; in shadow mode the
# answers are only recorded. Nothing is asked about a goal that is not in the
# trust ledger, or without a run whose directory passes the check every flow
# writer applies, and nothing here writes to the goal. flow-s1.sh's
# stderr is discarded, so off, shadow and no answer print what warn mode
# printed before.
SUPPORTED=""
_warn_s1() {
  local mode run_id n cov id ref indices=() keep supported_idx goal goal_ref
  # The cheap check first: most goals have no command-less criterion, and
  # resolving the mode runs the settings resolver.
  [ "$(printf '%s' "$REPORT" | jq -r '(.no_command // []) | length' 2>/dev/null)" -gt 0 ] 2>/dev/null || return 0
  # A goal that is not in the trust ledger is never asked about.
  [ "$TRUSTED" = true ] || return 0
  mode=$(_goal_s1_mode "$PLUGIN_ROOT" goal.warn-evidence)
  [ "$mode" = on ] || [ "$mode" = shadow ] || return 0
  run_id=$(python3 - "$ACTIVE_GOAL" "$PLUGIN_ROOT/bin" <<'PYEOF' 2>/dev/null
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]
import os, sys, yaml
sys.path.insert(0, sys.argv[2])
from _flow_cli import open_regular
with open_regular(sys.argv[1]) as f:
    data = yaml.safe_load(f) or {}
run_id = (data.get("scope") or {}).get("run_id") or ""
print(run_id if isinstance(run_id, str) else "")
PYEOF
)
  # A run id flow-s1.sh takes, and a run directory that exists and is reached
  # through no symlink (checked, never created).
  (LC_ALL=C; [[ "$run_id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]) || return 0
  case "$run_id" in *..*) return 0 ;; esac
  [ -d "$RT/runs/$run_id" ] || return 0
  "${PLUGIN_ROOT}/bin/flow-mkdir.sh" --check -- "$RT/runs/$run_id" >/dev/null 2>&1 || return 0
  trap '_goal_s1_cleanup' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  _goal_s1_prepare "$PLUGIN_ROOT" "$ACTIVE_GOAL" "$REPORT" "$RT/runs/$run_id" || return 0
  goal=$(printf '%s' "$GOAL_NAME" | LC_ALL=C tr -c 'A-Za-z0-9_-' '?' | cut -c1-64)
  goal_ref=$(printf '%s' "$GOAL_NAME" | LC_ALL=C tr -c 'A-Za-z0-9_-' '_' | cut -c1-64)
  while IFS=$'\t' read -r n cov id ref; do
    case "$n" in ''|*[!0-9]*) continue ;; esac
    # No evidence, or only another model's opinion: not asked, still reported.
    case "$cov" in deterministic|mixed) ;; *) continue ;; esac
    printf 'missing-evidence goal=%s criterion=%s' "$goal" "$id" > "$_GOAL_S1_DIR/$n.current"
    printf 'goal:%s/%s' "$goal_ref" "$ref" > "$_GOAL_S1_DIR/$n.ref"
    indices+=("$n")
  done < "$_GOAL_S1_DIR/manifest"
  [ "${#indices[@]}" -gt 0 ] || return 0
  _goal_s1_ask_all "$PLUGIN_ROOT" goal.warn-evidence "$run_id" "${indices[@]}"
  [ "$mode" = on ] || return 0
  keep=$(_goal_s1_results evidence_supports | jq -c '[.[] | select(.answer != null and .answer.p >= 0.5)]' 2>/dev/null)
  [ -n "$keep" ] && [ "$keep" != "[]" ] || return 0
  SUPPORTED=$(jq -r '[.[].id] | join(", ")' <<<"$keep")
  supported_idx=$(jq -c '[.[].n]' <<<"$keep")
  # The supported criteria leave the full list first; the message's cut to 5
  # comes after, so a sixth criterion is shown once one before it is gone.
  INCOMPLETE=$(printf '%s' "$REPORT" | jq -r --argjson idx "$supported_idx" \
    '[(.no_command // [])[$idx[]]] as $s | (.incomplete_acs // []) - $s | .[]' 2>/dev/null | head -5)
}

# Warn-mode body, parameterised by the header so the unknown-mode fallback
# can reuse it. The stop is always allowed; the text goes to stdout JSON
# AND stderr (the JSON reason alone never reaches the user's terminal).
_warn_mode() {
  local header="$1"
  _run_report
  [ -n "${REPORT_ERROR}" ] || _warn_s1
  if [ -n "${REPORT_ERROR}" ]; then
    # Not "complete" — unknown. Saying complete here is worse than saying
    # nothing, because the user reads it as a check that ran and passed.
    REASON="FLOW_GOAL_UNCHECKED — stop ALLOWED; the goal could not be checked: ${REPORT_ERROR}"
    printf '%s\n' "$REASON" >&2
    jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
  elif [ -n "${INCOMPLETE}" ] || [ -n "${FAILING}" ] || [ -n "${PATH_VIOLATIONS}" ]; then
    REASON=$(_compose_reason "$header" "$INCOMPLETE" "$FAILING" "$PATH_VIOLATIONS" "$NOT_EXECUTED_COUNT" "$TRUSTED" "$ENFORCE_HINT" "$SUPPORTED")
    printf '%s\n' "$REASON" >&2
    jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
  elif [ -n "${SUPPORTED}" ]; then
    # Every criterion that was missing evidence is supported by its recorded
    # evidence, as System One reads it. That is not a verdict: the goal is
    # still for /flow:goal evaluate to decide, and nothing says "complete".
    jq -nc --arg r "FLOW_GOAL_EVIDENCE_RECORDED — stop ALLOWED; recorded evidence supports ${SUPPORTED} (System One, not a verdict); run /flow:goal evaluate ${GOAL_NAME}" \
      '{decision:"approve", reason:$r}'
  else
    echo '{"decision":"approve","reason":"goal evidence complete; ready for /flow:goal evaluate"}'
  fi
}

case "${MODE}" in
  warn)
    _warn_mode 'FLOW_GOAL_INCOMPLETE — stop ALLOWED (stopHookEnforcement=warn)'
    exit 0
    ;;
  block)
    _run_report
    CAP=$("${PLUGIN_ROOT}/bin/cascade-resolve.sh" --default "3" '.flow.goals.failAfterStuckTurns // empty' 2>/dev/null)
    case "$CAP" in ''|*[!0-9]*|0) CAP=3 ;; esac

    # A goal that could not be checked is not a goal with nothing blockable.
    # stopHookEnforcement=block asks for a stop to be refused while the evidence
    # is incomplete, and evidence nobody could read is not complete evidence.
    # The consecutive-block cap below bounds this, so an unreadable goal cannot
    # trap the session.
    if [ -n "${REPORT_ERROR}" ] || [ -n "${FAILING}" ] || [ -n "${PATH_VIOLATIONS}" ] || [ -n "${BLOCKING_INCOMPLETE}" ]; then
      # A block is consecutive only when Claude Code tells us a Stop hook
      # already blocked this turn; otherwise the chain restarts at zero.
      PRIOR=0
      [ "$STOP_ACTIVE" = "true" ] && PRIOR=$(_read_block_count)
      if [ "$PRIOR" -ge "$CAP" ]; then
        REASON="FLOW_GOAL_BLOCK_CAP — stop ALLOWED after ${PRIOR} consecutive blocks; run /flow:goal evaluate ${GOAL_NAME}"
        printf '%s\n' "$REASON" >&2
        _write_block_count 0
        jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
        exit 0
      fi
      COUNT=$((PRIOR + 1))
      if [ -n "${REPORT_ERROR}" ]; then
        REASON="FLOW_GOAL_UNCHECKED — stop BLOCKED (stopHookEnforcement=block; block ${COUNT} of ${CAP}); the goal could not be checked: ${REPORT_ERROR}"
      else
        REASON=$(_compose_reason "FLOW_GOAL_INCOMPLETE — stop BLOCKED (stopHookEnforcement=block; block ${COUNT} of ${CAP})" \
          "$BLOCKING_INCOMPLETE" "$FAILING" "$PATH_VIOLATIONS" "$NOT_EXECUTED_COUNT" "$TRUSTED" "")
      fi
      printf '%s\n' "$REASON" >&2
      _write_block_count "$COUNT"
      jq -nc --arg r "$REASON" '{decision:"block", reason:$r}'
      exit 0
    fi

    # Nothing blockable. Any approve breaks the consecutive chain.
    _write_block_count 0
    if [ "$NOT_EXECUTED_COUNT" -gt 0 ]; then
      REASON=$(_compose_reason "FLOW_GOAL_UNVERIFIED — stop ALLOWED (stopHookEnforcement=block; untrusted goal, verification commands not executed)" \
        "" "" "" "$NOT_EXECUTED_COUNT" "$TRUSTED" "")
      printf '%s\n' "$REASON" >&2
      jq -nc --arg r "$REASON" '{decision:"approve", reason:$r}'
    else
      echo '{"decision":"approve","reason":"goal evidence complete; ready for /flow:goal evaluate"}'
    fi
    exit 0
    ;;
  evaluator-loop)
    # Delegate to the active-mode script. It owns recursion guarding,
    # throttling, budget enforcement, and judge subprocess invocation.
    if [ ! -x "${PLUGIN_ROOT}/hooks/scripts/flow-goal-evaluator.sh" ]; then
      echo '{"decision":"approve","reason":"evaluator-loop mode requested but flow-goal-evaluator.sh is not executable"}'
      exit 0
    fi
    # Invoke without `exec` inside the pipe — `exec` on the right side of a
    # pipe runs in a subshell and is a no-op; if the evaluator fails to start
    # or crashes before emitting JSON, capture the failure and emit a safe
    # approve with a diagnostic reason rather than silently exiting empty.
    #
    # The evaluator's stderr goes to this hook's stderr, never into stdout:
    # Claude Code reads stdout as the decision only when it starts with `{`, so
    # one diagnostic line ahead of the JSON turned every block or approve on
    # that turn into ignored plain text.
    EVAL_ERR=$(mktemp -t flow-goal-eval-err.XXXXXX 2>/dev/null) || EVAL_ERR=/dev/null
    EVAL_OUT=$(mktemp -t flow-goal-eval-out.XXXXXX 2>/dev/null) || EVAL_OUT=""
    EVAL_PID=""
    # The judge and the System One calls can run for minutes. The evaluator
    # runs in the background and the hook waits for it, because a signal to a
    # hook that runs it inside $(...) is handled only after it exits: a TERM
    # or INT to the hook now stops the evaluator, whose own EXIT trap stops
    # the Haiku judge call or the System One calls in progress, waits for
    # them and removes their files; the hook waits for that before it exits.
    # The hook's files are removed either way.
    _eval_files_rm() {
      [ "$EVAL_ERR" = /dev/null ] || rm -f "$EVAL_ERR"
      [ -z "$EVAL_OUT" ] || rm -f "$EVAL_OUT"
    }
    _eval_stop() {
      if [ -n "$EVAL_PID" ]; then
        kill -TERM "$EVAL_PID" 2>/dev/null
        wait "$EVAL_PID" 2>/dev/null
      fi
    }
    trap '_eval_files_rm' EXIT
    trap '_eval_stop; exit 130' INT
    trap '_eval_stop; exit 143' TERM
    if [ -n "$EVAL_OUT" ]; then
      printf '%s' "$EVENT" | "${PLUGIN_ROOT}/hooks/scripts/flow-goal-evaluator.sh" --runtime-dir "$RT" > "$EVAL_OUT" 2>"$EVAL_ERR" &
      EVAL_PID=$!
      wait "$EVAL_PID"
      EVAL_RC=$?
      EVAL_PID=""
      EVAL_OUTPUT=$(cat "$EVAL_OUT" 2>/dev/null)
      rm -f "$EVAL_OUT"
    else
      # No file to hold the output: run it as before, which a signal reaches
      # only once it exits.
      EVAL_OUTPUT=$(printf '%s' "$EVENT" | "${PLUGIN_ROOT}/hooks/scripts/flow-goal-evaluator.sh" --runtime-dir "$RT" 2>"$EVAL_ERR")
      EVAL_RC=$?
    fi
    if [ "$EVAL_ERR" != /dev/null ]; then
      cat "$EVAL_ERR" >&2
      EVAL_ERR_TEXT=$(head -c 500 "$EVAL_ERR")
      rm -f "$EVAL_ERR"
    else
      EVAL_ERR_TEXT=""
    fi
    if [ $EVAL_RC -ne 0 ] || [ -z "$EVAL_OUTPUT" ]; then
      jq -nc --arg r "evaluator-loop hook failed (rc=$EVAL_RC): $EVAL_OUTPUT $EVAL_ERR_TEXT" '{decision:"approve",reason:$r}'
      exit 0
    fi
    printf '%s' "$EVAL_OUTPUT"
    exit 0
    ;;
  *)
    # Fail-loud-but-not-fatal: emit stderr diagnostic AND fall through to
    # warn mode so a single-character typo in settings doesn't silently
    # disable enforcement. The header keeps the FLOW_GOAL_CONFIG_FALLBACK_WARN
    # marker and is as honest as warn mode: the stop is allowed.
    echo "flow-goal-stop: unknown stopHookEnforcement value '${MODE}' — valid: warn|block|evaluator-loop. Falling back to 'warn' mode." >&2
    _warn_mode 'FLOW_GOAL_INCOMPLETE — stop ALLOWED (stopHookEnforcement=warn; FLOW_GOAL_CONFIG_FALLBACK_WARN: unknown value treated as warn)'
    exit 0
    ;;
esac
