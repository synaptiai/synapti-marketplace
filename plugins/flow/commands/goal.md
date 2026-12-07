---
description: "Manage FlowGoal completion contracts — create, inspect, evaluate, pause/resume/clear, history. Use when starting a goal-driven task, when checking active-goal state, or when finalizing the verdict after evidence is collected. Captures acceptance criteria with verification commands, runs deterministic checks, and runs the goal judge (bin/flow-judge.sh, the claude CLI with no tools) for fuzzy criteria."
argument-hint: "[subcommand] [args]"
allowed-tools: Bash, Read, Write, Edit, AskUserQuestion, Skill, Agent
---

# /flow:goal — FlowGoal lifecycle management

Project-local replacement for the session-only Claude Code `/goal` built-in. Flow cannot invoke `/goal` from plugin code — instead this command writes durable `<runtime dir>/goals/<id>.goal.yaml` artifacts (`<runtime dir>` is the runtime directory, `flow.runtime.stateDir`, default `.flow`, which the scan block below prints as `RUNTIME_DIR=`) that the Stop hook (`flow-goal-stop.sh`), evaluator, and `/flow:status` all read.

## Required Skills

Invoke these skills as part of the subcommand workflows below:

- `goal-contract-capture` — every `create` subcommand
- `goal-evaluator` — every `evaluate` subcommand
- `goal-lifecycle` — every state-transition subcommand (pause, resume, clear, after evaluate)
- `goal-evidence-ledger` — when evaluator captures new evidence sidecars

```!
# Inline the Required Skills above so their rules are in context before the
# first phase runs (commands cannot preload skills from frontmatter). Ambient
# skills load whole; dispatched skills (context: fork / agent:) load their
# `## Contract` section and run in full when this command invokes
# Skill(<name>). Output per `references/command-output-format.md`.
"$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/flow-load-skills.sh" goal-contract-capture goal-evaluator goal-lifecycle goal-evidence-ledger

true
```

## Ask Policy

Which questions reach the person ([`references/ask-policy.md`](../references/ask-policy.md)). Every place below that asks carries a tag. Under `ASK_POLICY=autonomous` (`autonomous: true`), an `[ask: default]` place does not ask: take its recommended option, record it with `bin/journal-record.sh --type default-taken`, and list it in the summary. `[ask: decision]` and `[ask: permission]` places ask under either policy, with `metadata: {"source": "flow:decision"}` or `{"source": "flow:permission"}` in the `AskUserQuestion` input; the `ask-policy.sh` hook denies any other question while the policy is autonomous.

```!
# ASK_POLICY_BLOCK_BEGIN
printf '%s\n' "### Ask Policy"
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
# Settings that cannot be read leave the policy attended: a person is there.
# In a factory worker nobody is: autonomous only for a valid job context.
ASK_POLICY=$("$FLOW_ROOT/bin/flow-ask-policy.sh" 2>/dev/null) || {
  if [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then ASK_POLICY=attended
  elif [ "$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null < /dev/null)" = FACTORY_MODE=on ]; then ASK_POLICY=autonomous
  else ASK_POLICY=halt; fi
}
printf '%s\n' "ASK_POLICY=$ASK_POLICY"
if [ "$ASK_POLICY" = halt ]; then printf '%s\n' "factory context invalid; stopping"; fi
# ASK_POLICY_BLOCK_END
true
```

`ASK_POLICY=halt`: stop the command here and print the reason line; run no further step.

## Pre-flight

Before any subcommand:

```bash
# Resolve flow.goals.enabled (default true)
# A non-zero exit means the setting could not be read (cascade-resolve.sh
# says why on stderr): that is not the same as false, so say so and stop.
__cr_rc=0
ENABLED=$("$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/cascade-resolve.sh" \
  --default "true" '.flow.goals.enabled') || __cr_rc=$?
if [ "$__cr_rc" -ne 0 ]; then
  printf '%s\n' "flow.goals.enabled could not be read (cascade-resolve.sh exited $__cr_rc; its message is above), so /flow:goal stops here." >&2
  exit 1
fi
if [ "$ENABLED" != "true" ]; then
  printf '%s\n' "flow.goals.enabled is false — /flow:goal is disabled in this project's settings cascade." >&2
  exit 0
fi

# Resolve stopHookEnforcement (warn | block | evaluator-loop)
STOP_MODE=$("$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/cascade-resolve.sh" \
  --default "warn" '.flow.goals.stopHookEnforcement // empty')
```

## Subcommands

### `/flow:goal` — default (no arguments)

Equivalent to `/flow:goal status`. Shows the active goal for the current branch: the one whose `scope.branch` is the branch checked out, as `bin/flow-active-goal.sh --branch-strict` picks it. A goal active on another branch is never shown in its place; the output counts those instead, and `/flow:goal history --status active` lists them. On a detached HEAD, where there is no branch to match, it shows the most recently modified active goal.

### `/flow:goal status`

Read-only summary of the active goal:

```bash
# GOAL_SCAN_BLOCK_BEGIN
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
# A goal file the scan cannot read is not a goal that is not there. Swallowing
# the unreadable ones printed "No active FlowGoal" over a directory that may
# well hold an active goal, and invited the user to create the goal already on
# disk. Every file that failed to read is named on its own line, and the scan
# then says it does not know rather than answering "none".
#
# Goals are under the runtime directory, flow.runtime.stateDir (default
# .flow), printed as RUNTIME_DIR. No goal is read through a symlink. A
# repository can commit that directory or its goals, or a goal file, as a
# symlink to something outside the checkout,
# and a goal read through it belongs to the target of the link. ensure_repo_dir() in
# bin/_journal_atomic.py is the rule every flow writer applies: a refused
# directory is said on stderr and the scan answers STATE=none, and a goal file
# that is a symlink is named as not read.
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
RT=$("$FLOW_ROOT/bin/flow-runtime-dir.sh") || RT=""
[ -n "$RT" ] || RT=".flow"
GOAL_SCAN=$(python3 - "$FLOW_ROOT/bin" "$RT" <<'PYEOF'
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]
import os, sys, glob
sys.path.insert(0, sys.argv[1])
import yaml
from _journal_atomic import JournalAtomicError, RepoDirRefused, ensure_repo_dir
from _repo_dir import from_repo_top

READ_NOTE = "goals are not read through it"
# The goals are at the repository top, wherever below the top this runs: the
# directory bin/flow-goal-record.sh writes and bin/flow-active-goal.sh reads.
GOALS_DIR = from_repo_top(os.path.join(sys.argv[2], "goals"))
try:
    ensure_repo_dir(GOALS_DIR)
except RepoDirRefused as exc:
    print("%s; %s" % (exc.summary, READ_NOTE), file=sys.stderr)
    print("STATE=none")
    sys.exit(0)
except JournalAtomicError as exc:
    # Not a refusal: the check could not be done, so whether a goal is active
    # is unknown.
    print("STATE=unavailable")
    print("REASON=%s, so whether a goal is active is unknown" % " ".join(str(exc).split()))
    sys.exit(0)


def one_line(v):
    return " ".join(str(v).splitlines()).strip()[:200]


active_count = 0
unreadable = []
for path in sorted(glob.glob(os.path.join(glob.escape(GOALS_DIR), "*.goal.yaml"))):
    if os.path.islink(path):
        unreadable.append("GOAL_UNREADABLE=%s — it is a symlink; %s" % (path, READ_NOTE))
        continue
    try:
        with open(path, encoding="utf-8") as f:
            data = yaml.safe_load(f)
        if data is None:
            data = {}
        if not isinstance(data, dict):
            raise ValueError("the goal is not a mapping")
        lifecycle = data.get('lifecycle')
        # `lifecycle:` with nothing under it parses as None, and a .get default
        # does not fire on a key that is present and null — .get('status') on
        # that None raised, and the raise was swallowed as "not active".
        if lifecycle is None:
            lifecycle = {}
        if not isinstance(lifecycle, dict):
            raise ValueError("lifecycle is not a mapping")
        # Every file is read: which unreadable goals get reported does not
        # depend on filename order. Which active goal is shown is decided
        # below, by branch, by bin/flow-active-goal.sh.
        if lifecycle.get('status') == 'active':
            active_count += 1
    except Exception as exc:
        unreadable.append("GOAL_UNREADABLE=%s — %s" % (path, one_line(exc)))

for line in unreadable:
    print(line)
if active_count:
    print("STATE=ok")
    print("ACTIVE_COUNT=%d" % active_count)
elif unreadable:
    print("STATE=unavailable")
    print("REASON=%d goal file(s) could not be read, so whether one of them is active is unknown" % len(unreadable))
else:
    print("STATE=none")
PYEOF
); GOAL_SCAN_EXIT=$?
# A scan that died (python3 or PyYAML missing, interpreter killed) prints
# nothing at all, which reads exactly like "there is no active goal".
if [ "$GOAL_SCAN_EXIT" -ne 0 ] || [ "$(printf '%s\n' "$GOAL_SCAN" | grep -c '^STATE=')" != "1" ]; then
  GOAL_SCAN="STATE=unavailable
REASON=the goal scan did not complete (exit $GOAL_SCAN_EXIT), so whether a goal is active is unknown"
fi
# The scan found at least one readable active goal. The one shown is the one
# bin/flow-active-goal.sh --branch-strict picks: the active goal whose
# scope.branch is the current branch. A known branch that owns none gets none,
# never another branch's goal; with no branch (detached HEAD) it is the most
# recently modified active goal.
ACTIVE_GOAL=""
GOAL_BRANCH=$(git branch --show-current 2>/dev/null)
if [ "$(printf '%s\n' "$GOAL_SCAN" | sed -n 's/^STATE=//p')" = "ok" ]; then
  ACTIVE_COUNT=$(printf '%s\n' "$GOAL_SCAN" | sed -n 's/^ACTIVE_COUNT=//p')
  GOAL_UNREADABLE_LINES=$(printf '%s\n' "$GOAL_SCAN" | grep '^GOAL_UNREADABLE=')
  ACTIVE_GOAL=$("$FLOW_ROOT/bin/flow-active-goal.sh" --branch-strict --path --runtime-dir "$RT" 2>/dev/null); GOAL_PICK_EXIT=$?
  GOAL_PICK_ERR=""
  if [ "$GOAL_PICK_EXIT" -ne 0 ] && [ "$GOAL_PICK_EXIT" -ne 1 ]; then
    # The helper says why on stderr; its first line is asked for again here.
    GOAL_PICK_ERR=$({ "$FLOW_ROOT/bin/flow-active-goal.sh" --branch-strict --path --runtime-dir "$RT" >/dev/null; } 2>&1 | head -1 | LC_ALL=C tr -d '\n' | LC_ALL=C tr '\000-\037\177' ' ')
    GOAL_PICK_ERR=${GOAL_PICK_ERR#flow-active-goal.sh: }
  fi
  case "$GOAL_PICK_EXIT" in
    0)
      GOAL_SCAN="STATE=ok
ACTIVE_GOAL=$ACTIVE_GOAL" ;;
    1)
      ACTIVE_GOAL=""
      GOAL_SCAN="STATE=none
OTHER_BRANCH_ACTIVE=$ACTIVE_COUNT" ;;
    3)
      ACTIVE_GOAL=""
      GOAL_SCAN="STATE=degenerate
REASON=${GOAL_PICK_ERR#degenerate state — }" ;;
    *)
      ACTIVE_GOAL=""
      GOAL_SCAN="STATE=unavailable
REASON=flow-active-goal.sh exited $GOAL_PICK_EXIT${GOAL_PICK_ERR:+: $GOAL_PICK_ERR}, so which goal is active on this branch is unknown" ;;
  esac
  [ -n "$GOAL_UNREADABLE_LINES" ] && GOAL_SCAN=$(printf '%s\n%s' "$GOAL_UNREADABLE_LINES" "$GOAL_SCAN")
fi
printf '%s\n' "$GOAL_SCAN"
printf '%s\n' "BRANCH=${GOAL_BRANCH:-\"(unknown — detached HEAD or not a repository)\"}"
printf '%s\n' "RUNTIME_DIR=$RT"
# GOAL_SCAN_BLOCK_END
```

Render the scan:

- `STATE=none` — print `No active FlowGoal on <BRANCH>. Use /flow:goal create to start one.` When `OTHER_BRANCH_ACTIVE=<n>` follows, add `<n> active goal(s) on other branches; /flow:goal history --status active lists them.`
- `STATE=degenerate` — print `Several active goals on <BRANCH>: <REASON>`, and suggest `/flow:goal history --status active` and `/flow:goal clear <id>` for the extras. Show none of them as the active goal.
- `STATE=unavailable` — print `Cannot tell whether a FlowGoal is active: <REASON>`, then one line per `GOAL_UNREADABLE=<path> — <reason>` so the user sees which file could not be read. Do NOT offer `/flow:goal create`: one of the files named may already hold an active goal.
- `STATE=ok` — read the path from `ACTIVE_GOAL=` and format as below. Any `GOAL_UNREADABLE=` lines still print above it.

If active goal exists, format:

```
Active FlowGoal:   <id>
Outcome:           <objective.outcome>
Lifecycle:         <lifecycle.status> (turns: <turns_evaluated>/<max_iterations>)

Acceptance criteria:
  <id> <status>  <text> (evidence: <evidence_ref or 'pending'>)
  ...

Last evaluation:   <last_evaluation.at> — <last_evaluation.result>
Reason:            <last_evaluation.reason>
Delta:             <made_progress | unchanged | regressed>  (from <runtime dir>/runs/<run-id>/last-verdict.json — see references/flow-goals.md § Verdict delta semantics)

Stop hook mode:    <stopHookEnforcement value>
Next safe action:  /flow:goal evaluate <id>
```

Every subcommand reads the goals at the repository top, wherever below it the working directory is: `bin/flow-runtime-dir.sh --goals` prints that directory as a path from the working directory (relative at the top), the directory `bin/flow-goal-record.sh` writes, and `<runtime dir>/goals` in this file means it. No subcommand reads a goal through a symlink. The scan above refuses a symlinked `<runtime dir>` or `<runtime dir>/goals` on stderr and answers `STATE=none`, and names a goal file that is a symlink as not read; `inspect`, `history` and the `create` pre-flight follow the same rule (`bin/flow-mkdir.sh --check <runtime dir>/goals`, then no goal file that is a symlink). Run files are read the same way: the delta in `status` and the events in `inspect` come from `<runtime dir>/runs/<run-id>/` only when `bin/flow-mkdir.sh --check <runtime dir>/runs/<run-id>` passes and neither `last-verdict.json` nor `events.jsonl` is itself a symlink; otherwise say the run file is not read through a symlink and show none. A repository can commit `<runtime dir>` as a link to a directory outside the checkout, and a goal read there belongs to the link's target.

### `/flow:goal create <kind> [id]`

Where `<kind>` is one of `issue | pr-review | pr-address | adhoc`. Dispatches to `goal-contract-capture` skill with the right invocation reason.

Examples:
- `/flow:goal create issue` — captures the issue from current branch (`feature/issue-{N}-...`), id defaults to `issue-{N}`
- `/flow:goal create issue 42` — explicit issue number
- `/flow:goal create pr-review 123` — captures review goal for PR #123
- `/flow:goal create pr-address 123` — captures address goal for PR #123
- [ask: decision] `/flow:goal create adhoc <id>` — user-supplied outcome via AskUserQuestion (with `metadata: {"source": "flow:decision"}`)

Workflow:
1. Resolve `<id>` from `<kind>` + branch state.
2. Pre-flight check: when `<runtime dir>/goals/<id>.goal.yaml` already exists, continue only if its `lifecycle.status` is `failed` or `cancelled`: the new goal replaces it. Refuse a goal in progress (clear it first with `/flow:goal clear <id>`, which cancels it), an `achieved` goal (it never changes: remove its file first or give the new goal another id), and a goal whose `lifecycle.status` cannot be read. `bin/flow-goal-record.sh --create` refuses the same goals.
3. Invoke `Skill(goal-contract-capture)` with the inputs documented in its SKILL.md.
4. After the skill writes the YAML, transition `lifecycle: draft → active` via `Skill(goal-lifecycle)`.
5. Print: `Created <runtime dir>/goals/<id>.goal.yaml (status: active).`

### `/flow:goal inspect <id>`

Read-only deep dump:
- Print the goal's full YAML frontmatter
- Print the last 3 entries from `<runtime dir>/runs/<run-id>/events.jsonl` filtered to events about this goal
- Print the transition log (lifecycle history) from the linked journal artifacts

### `/flow:goal evaluate <id>`

Invoke `Skill(goal-evaluator)` with `trigger=command`. Its Step 5 block runs the judge: give the Bash tool a `timeout` of (`flow.goals.judge.timeoutSeconds`, default 60, + 60) × 1000 milliseconds, at most 600000, so the tool does not stop the block before the judge reaches its own limit. The skill runs deterministic checks, optionally runs the goal judge, and transitions lifecycle. This is the primary user-facing way to advance a goal's state. The judge (Step 5) runs through `bin/flow-judge.sh --judge goal`, the helper the Stop hook runs in evaluator-loop mode: the claude CLI with every tool disallowed, the input assembled by `bin/_flow_evidence_bundle.py`, the body of `agents/goal-evaluator-judge.md` as its instructions, and the model set by `flow.goals.judge.model` (default `haiku`). It needs the `claude` CLI and `timeout` or `gtimeout` (GNU coreutils; on macOS `brew install coreutils`): without them the helper exits 4 and Step 5 reports `JUDGE_STATE=unavailable` with `the judge could not start (exit 4)`, and the flow-judge line on stderr names which is missing.

After the skill produces a verdict, **the command (not the skill) persists it via `bin/flow-record-verdict.sh`**. The skill returns the structured verdict in-memory; the command is the single owner of the write. See `skills/goal-evaluator/SKILL.md` Step 8 for the current contract.

```bash
# After Skill(goal-evaluator) returns the structured verdict, write it
# to a temp JSON file and invoke the helper. The skill does NOT write —
# this command is the canonical caller. The Stop-hook evaluator-loop is
# the OTHER caller (it computes its own verdict via the judge subprocess
# and calls the same helper). Two callers, one helper, one write per turn.
TMP=$(mktemp -t flow-verdict.XXXXXX.json)
trap 'rm -f "$TMP"' EXIT
jq -n \
  --arg v "<verdict>" \
  --argjson c <confidence> \
  --arg d "<delta>" \
  --arg r "<reason>" \
  --arg h "<next_step_hint>" \
  '{verdict:$v, confidence:$c, delta:$d, reason:$r, next_step_hint:$h, source:"command"}' > "$TMP"
"$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/flow-record-verdict.sh" \
  --run-id "<run-id-from-goal.scope.run_id>" \
  --verdict-file "$TMP" \
  || printf '%s\n' "command: last-verdict.json write failed; next turn's delta will be 'unchanged'" >&2
```

Skipping the write breaks delta computation for the next turn (everything becomes "unchanged"). Helper failure is **non-fatal** — surface to stderr via the `||` clause, never abort the command's lifecycle update.

**Terminal-transition Tier 3 confirmation**:

[ask: permission] When `Skill(goal-evaluator)` returns a `proposed_transition` to `achieved` or `failed`, the command (NOT the skill) is responsible for writing the terminal lifecycle status — gated by AskUserQuestion (with `metadata: {"source": "flow:permission"}`). The skill leaves the goal at its current non-terminal status; this step finalizes (or rejects) the transition.

```text
[ask: permission] AskUserQuestion (with `metadata: {"source": "flow:permission"}`): "FlowGoal $GOAL_ID evaluation produced verdict: <achieved|failed>.
                  Confirm transition to terminal status '<proposed_to>'?
                  Reason: <proposed_reason>"

Options:
  1. Confirm — write the terminal lifecycle status now (recommended when the verdict matches your expectations)
  2. Re-evaluate — invoke /flow:goal evaluate again (use when you expect more progress on the next run)
  3. Cancel — keep the goal at its current non-terminal status (use when the verdict feels premature or you want to pause)
```

On **Confirm**, write the lifecycle update:

```bash
LIFE_TMP=$(mktemp -t flow-lifecycle.XXXXXX.yaml)
trap 'rm -f "$LIFE_TMP"' EXIT
# The block must be nested under `lifecycle:` — the recorder refuses a bare
# `status:` — and `last_evaluation.result` speaks its own vocabulary
# (pass | incomplete | fail | needs_human_review | blocked), which is not the
# lifecycle status being written here.
#
# Built with `jq --arg`, not a heredoc: a reason carrying a double quote or a
# newline would otherwise produce a document the recorder rejects, and a `$(...)`
# in any interpolated value would run in this shell. YAML accepts JSON, so the
# emitted document needs no separate quoting to be a valid goal fragment.
jq -n \
  --arg status "$PROPOSED_TO" \
  --arg result "$VERDICT_RESULT" \
  --arg reason "$PROPOSED_REASON" \
  --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{lifecycle: {status: $status, last_evaluation: {result: $result, reason: $reason, at: $at}}}' \
  > "$LIFE_TMP"
"$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/flow-goal-record.sh" --update-lifecycle \
  --goal-id "$GOAL_ID" \
  --lifecycle-file "$LIFE_TMP" \
  --from-status "$CURRENT_FROM_STATUS"
```

`${VERDICT_RESULT}` is the evaluation's own result, not the transition being made: a transition to `achieved` writes `result: pass`, and one to `failed` writes `result: fail`.

On **Re-evaluate**, recursively invoke `/flow:goal evaluate $GOAL_ID` for another pass.

On **Cancel**, exit cleanly. The goal stays at its current non-terminal status; the verdict has been persisted to `last-verdict.json` (so next-turn delta is correct) but lifecycle is unchanged.

[ask: none] For **non-terminal transitions** (`active`, `blocked`, `waiting_for_user`, `waiting_for_ci`), the skill writes lifecycle itself per Step 6 of `goal-evaluator/SKILL.md` — no AskUserQuestion is needed for these reversible states.

Print the resulting verdict + per-AC table. If lifecycle transitioned to `achieved`, print celebration. If `failed`, print the failing AC + suggested next action.

**When the deterministic-check report lists any AC under `not_executed`** (the deterministic-checks runner skipped its command because the goal is not trusted and `flow.goals.executeVerificationCommands` defaults to `false`; the goal file itself does not record this), append this hint to the printed output:

> Set `flow.goals.executeVerificationCommands: true` in `.claude/settings.flow.json` to let the Stop hook auto-run each AC's `verification_command` during evaluator-loop and deterministic-check passes. This setting governs the deterministic-checks runner (`hooks/scripts/flow-run-deterministic-checks.sh`) the Stop hook and `/flow:start`'s end-of-VERIFY evaluation use, and `/flow:start` still never moves a goal outside the trust ledger to `achieved`; `/flow:goal evaluate` always executes verification commands when present, so the hint applies only to ACs whose last evaluation came from a Stop hook pass.

### `/flow:goal pause <id>`

Transition `active → waiting_for_user` via `Skill(goal-lifecycle)`. Use when stepping away mid-flow and the Stop hook should fall silent. A paused goal keeps `/flow:merge` blocked until it is resumed and achieved.

[ask: default] Reason for the lifecycle transition is collected via AskUserQuestion if not provided as `--reason "..."`. Under `ASK_POLICY=autonomous`, do not ask: write the reason yourself from what the session was doing, record it with `--type default-taken` ([`references/ask-policy.md`](../references/ask-policy.md)), and list it in the summary.

### `/flow:goal resume <id>`

Transition `{waiting_for_user, waiting_for_ci, blocked} → active` via `Skill(goal-lifecycle)`. Used after the external condition is resolved (CI green, user responded, blocker fixed).

### `/flow:goal clear <id>`

Transition `<any non-terminal> → cancelled` via `Skill(goal-lifecycle)`. The goal YAML stays in `<runtime dir>/goals/` with its terminal status until it is removed (below); the `goal-evaluation` artifact `goal-lifecycle` writes to the decision journal keeps the record of the cancellation.

A cancelled goal keeps `/flow:merge` blocked while its file is on the branch: the merge gate blocks a pull request whose branch carries a goal that is not `achieved`, cancelled and failed included, even next to an achieved goal with another id on the same branch. When the branch still ships the goal's work, finish it under a new goal with the same id (`/flow:goal create` or `/flow:start` replaces the cancelled goal), or under another id and remove the cancelled goal's file. When the branch no longer ships the work, remove the file.

[ask: permission] Confirmation via AskUserQuestion (with `metadata: {"source": "flow:permission"}`) is mandatory (Tier 3 action: cancels potentially in-flight work).

### `/flow:goal history`

List all `<runtime dir>/goals/*.goal.yaml` files with one line per goal:

```
<id>  <status>  <outcome (truncated)>  <created_at>
```

Filter via flag:
- `--status <enum>` — only goals in the given lifecycle status
- `--linked <issue|pr>` — only goals linked to a specific issue or PR

## Stop hook interaction

This command does NOT directly invoke the Stop hook. The Stop hook (`hooks/scripts/flow-goal-stop.sh`) fires on every conversation turn and reads the `<runtime dir>/goals/` directory independently. If the user runs `/flow:goal pause` or `/flow:goal clear`, the Stop hook silences itself on the next turn because no active goal owns the current branch (active goals on other branches are never judged).

When `flow.goals.stopHookEnforcement: evaluator-loop`, the Stop hook evaluates the active goal after every turn, with throttling and budget enforcement: it runs the deterministic checks and, when criteria without a command remain, runs the same judge `/flow:goal evaluate` runs, through the same helper. It cannot ask, so it never writes `achieved`; run `/flow:goal evaluate <id>` to finalize.

## Critical references

- `plugins/flow/skills/goal-contract-capture/SKILL.md` — contract authoring
- `plugins/flow/skills/goal-evaluator/SKILL.md` — evaluation loop
- `plugins/flow/skills/goal-lifecycle/SKILL.md` — state transitions
- `plugins/flow/agents/goal-evaluator-judge.md` — the goal judge's instructions (its body is the system prompt `bin/flow-judge.sh --judge goal` gives the claude CLI)
- `plugins/flow/references/flow-goals.md` — user-facing FlowGoal model doc
- `plugins/flow/references/stop-hook-goal-enforcement.md` — Stop hook architecture
- `plugins/flow/schemas/v1/goal.schema.json` — the schema goals validate against

## Tier Classification

| Action | Tier | Behavior |
|---|---|---|
| `/flow:goal` (default) / `status` — read goal yaml, render summary | 1 | Autonomous, read-only |
| `/flow:goal inspect <id>` — full YAML + events + transition log | 1 | Autonomous, read-only |
| `/flow:goal history` — list all goals with filters | 1 | Autonomous, read-only |
| `/flow:goal create <kind>` — invoke `Skill(goal-contract-capture)`, write `<runtime dir>/goals/<id>.goal.yaml`, transition draft→active | 1 | Autonomous, local file writes (the goal YAML, the lifecycle transition and its `goal-created` journal artifact) |
| `/flow:goal evaluate <id>` — non-terminal verdict — invoke `Skill(goal-evaluator)`, persist verdict, update lifecycle | 1 | Autonomous |
| `/flow:goal evaluate <id>` — terminal verdict (`achieved` / `failed`) | 3 | **Confirm** via AskUserQuestion (see "Terminal-transition Tier 3 confirmation" above) |
| `/flow:goal pause <id>` — active → waiting_for_user | 1 | Autonomous; reason via AskUserQuestion if not `--reason` |
| `/flow:goal resume <id>` — waiting → active | 1 | Autonomous |
| `/flow:goal clear <id>` — non-terminal → cancelled | 3 | **Confirm** via AskUserQuestion (irreversible) |
