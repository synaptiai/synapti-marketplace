---
description: "Read interrupted FlowRun state and propose the next safe action. Use /flow:resume (no args) for the most-recent active run, or /flow:resume <run-id> for a specific run. Informational only — never auto-executes the next phase. The user decides whether to continue."
allowed-tools: Bash, Read, AskUserQuestion
---

# /flow:resume — pick up an interrupted FlowRun

`<runtime dir>` below is the runtime directory (`flow.runtime.stateDir`, default `.flow`) the pre-flight block prints as `RUNTIME_DIR=`.

When a session ends mid-workflow (interrupted, paused, blocked), `<runtime dir>/runs/<id>/run.yaml` persists with `state.status: active` (or `blocked`). This command reads that state and tells the user where to resume — without making the resume decision for them.

## Required Skills

- `run-state-management` — for reading the run document and computing next-action hints.

```!
# Inline the Required Skills above so their rules are in context before the
# first phase runs (commands cannot preload skills from frontmatter). Ambient
# skills load whole; dispatched skills (context: fork / agent:) load their
# `## Contract` section and run in full when this command invokes
# Skill(<name>). Output per `references/command-output-format.md`.
"$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/flow-load-skills.sh" run-state-management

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

```bash
# A non-zero exit means the setting could not be read (cascade-resolve.sh
# says why on stderr): that is not the same as false, so say so and stop.
__cr_rc=0
ENABLED=$("$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/cascade-resolve.sh" \
  --default "true" '.flow.runtime.enabled') || __cr_rc=$?
if [ "$__cr_rc" -ne 0 ]; then
  printf '%s\n' "flow.runtime.enabled could not be read (cascade-resolve.sh exited $__cr_rc; its message is above), so /flow:resume stops here." >&2
  exit 1
fi
if [ "$ENABLED" != "true" ]; then
  printf '%s\n' "flow.runtime.enabled is false — /flow:resume requires the runtime layer." >&2
  exit 0
fi

# Runs are under the runtime directory, flow.runtime.stateDir (default
# .flow), printed as RUNTIME_DIR. No run is read through a symlink: a
# repository can commit that directory or its runs as a link to a directory
# outside the checkout, and a run read there belongs to the target of the link. flow-mkdir.sh --check is the rule
# every flow writer applies below the repository. A check that cannot run
# (exit 3: python3 missing) says nothing about the runs, so it is reported as
# such, not as runs that do not exist.
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
RT=$("$FLOW_ROOT/bin/flow-runtime-dir.sh") || RT=""
[ -n "$RT" ] || RT=".flow"
printf '%s\n' "RUNTIME_DIR=$RT"
RUNS_RC=0
RUNS_ERR=$("$FLOW_ROOT/bin/flow-mkdir.sh" --check -- "$RT/runs" 2>&1) || RUNS_RC=$?
RUNS_ERR=${RUNS_ERR#flow-mkdir.sh: }
# A Windows python3 ends the line in \r\n, which $(...) keeps the \r of.
RUNS_ERR=${RUNS_ERR%$'\r'}
if [ "$RUNS_RC" -eq 2 ]; then
  printf '%s\n' "${RUNS_ERR%"; nothing is written under it"}; runs are not read through it" >&2
  printf '%s\n' "No FlowRuns exist ($RT/runs/ is not read through a symlink). Start one via /flow:start, /flow:debug, etc."
  exit 0
elif [ "$RUNS_RC" -ne 0 ]; then
  printf '%s\n' "Cannot tell whether FlowRuns exist: $(printf '%s' "$RUNS_ERR" | head -1 | LC_ALL=C tr -d '\n' | LC_ALL=C tr '\000-\037\177' ' ')."
  exit 0
fi
if [ ! -d "$RT/runs" ]; then
  printf '%s\n' "No FlowRuns exist ($RT/runs/ not found). Start one via /flow:start, /flow:debug, etc."
  exit 0
fi
```

## Workflow

### Step 1: Identify the run

If `$ARGUMENTS` is supplied: use it as the run-id directly. Verify `<runtime dir>/runs/<id>/run.yaml` exists; error if not.

If no arguments: find the most-recently-modified `run.yaml` with `state.status` in `{active, blocked}`.

```bash
# RESUME_SCAN_BLOCK_BEGIN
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
RUN_ID="$ARGUMENTS"  # bare form so Claude Code substitutes it (a default-operator form would NOT be substituted); empty when no arg passed
RUN_SCAN_STATE=""
if [ -z "$RUN_ID" ]; then
  # A run.yaml the scan cannot read is not a run in a terminal status. Skipping
  # the unreadable ones and then announcing "All runs are in terminal status"
  # asserts about every skipped file the one thing the scan never established.
  #
  # A run reached through a symlinked runtime directory (flow.runtime.stateDir,
  # default .flow), runs or run directory, or a run.yaml that is a symlink,
  # belongs to the target of the link: it is not read, it is named on stderr,
  # and it counts as absent, not as unreadable. Each run directory is checked
  # from the repository top, so a symlinked runtime directory or runs refuses
  # every run under it.
  FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
  RT=$("$FLOW_ROOT/bin/flow-runtime-dir.sh") || RT=""
  [ -n "$RT" ] || RT=".flow"
  RUN_SCAN=$(python3 - "$FLOW_ROOT/bin" "$RT" <<'PYEOF'
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]
import os, glob, sys
sys.path.insert(0, sys.argv[1])
import yaml
from _journal_atomic import JournalAtomicError, ensure_repo_dir

RUNS_NOTE = "runs are not read through it"


def refused(path):
    try:
        ensure_repo_dir(path)
    except JournalAtomicError as exc:
        print("%s; %s" % (exc.summary, RUNS_NOTE), file=sys.stderr)
        return True
    return False


def one_line(v):
    return " ".join(str(v).splitlines()).strip()[:200]


candidates = []
unreadable = []
for run_yaml in sorted(glob.glob(os.path.join(glob.escape(os.path.join(sys.argv[2], "runs")), "*", "run.yaml"))):
    if refused(os.path.dirname(run_yaml)):
        continue
    if os.path.islink(run_yaml):
        print("refusing — %s is a symlink; %s" % (run_yaml, RUNS_NOTE), file=sys.stderr)
        continue
    try:
        with open(run_yaml, encoding="utf-8") as f:
            data = yaml.safe_load(f)
        if data is None:
            data = {}
        if not isinstance(data, dict):
            raise ValueError("the run is not a mapping")
        state = data.get("state")
        if state is None:
            state = {}
        if not isinstance(state, dict):
            raise ValueError("state is not a mapping")
        if state.get("status") in ("active", "blocked"):
            metadata = data.get("metadata")
            if metadata is None:
                metadata = {}
            if not isinstance(metadata, dict):
                raise ValueError("metadata is not a mapping")
            run_id = metadata.get("id")
            # A run that is active but carries no id cannot be resumed and
            # cannot be named. Appended as a blank candidate it emptied RUN_ID,
            # and the caller then said every run had reached a terminal status.
            if not run_id:
                raise ValueError("the run is active but carries no metadata.id")
            candidates.append((os.path.getmtime(run_yaml), str(run_id)))
    except Exception as exc:
        unreadable.append("RUN_UNREADABLE=%s — %s" % (run_yaml, one_line(exc)))

for line in unreadable:
    print(line)
if candidates:
    candidates.sort(reverse=True)
    print("STATE=ok")
    print("RUN_ID=%s" % candidates[0][1])
elif unreadable:
    print("STATE=unavailable")
    print("REASON=%d run file(s) could not be read, so whether every run has finished is unknown" % len(unreadable))
else:
    print("STATE=none")
PYEOF
  ); RUN_SCAN_EXIT=$?
  # A scan that died (python3 or PyYAML missing, interpreter killed) prints
  # nothing at all, which reads exactly like "every run has finished".
  if [ "$RUN_SCAN_EXIT" -ne 0 ] || [ "$(printf '%s\n' "$RUN_SCAN" | grep -c '^STATE=')" != "1" ]; then
    RUN_SCAN="STATE=unavailable
REASON=the run scan did not complete (exit $RUN_SCAN_EXIT), so whether every run has finished is unknown"
  fi
  printf '%s\n' "$RUN_SCAN"
  RUN_SCAN_STATE=$(printf '%s\n' "$RUN_SCAN" | sed -n 's/^STATE=//p' | head -1)
  RUN_ID=$(printf '%s\n' "$RUN_SCAN" | sed -n 's/^RUN_ID=//p')
fi

if [ -z "$RUN_ID" ]; then
  if [ "$RUN_SCAN_STATE" = "unavailable" ]; then
    printf '%s\n' "No resumable FlowRun was identified, and the run files named above could not be read — whether they are in a terminal status is unknown."
  else
    printf '%s\n' "No active or blocked FlowRuns found. All runs are in terminal status."
  fi
  exit 0
fi
# RESUME_SCAN_BLOCK_END
```

### Step 2: Read the run document

```bash
# Not read through a symlink: a run reached through a symlinked runtime
# directory, runs or run directory, or a run.yaml that is one, belongs to the
# target of the link, and is treated as a run that is not there.
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
RT=$("$FLOW_ROOT/bin/flow-runtime-dir.sh") || RT=""
[ -n "$RT" ] || RT=".flow"
RUN_DIR="$RT/runs/$RUN_ID"
RUN_YAML="$RUN_DIR/run.yaml"
RUN_DIR_RC=0
RUN_DIR_ERR=$("$FLOW_ROOT/bin/flow-mkdir.sh" --check -- "$RUN_DIR" 2>&1) || RUN_DIR_RC=$?
RUN_DIR_ERR=${RUN_DIR_ERR#flow-mkdir.sh: }
# A Windows python3 ends the line in \r\n, which $(...) keeps the \r of.
RUN_DIR_ERR=${RUN_DIR_ERR%$'\r'}
if [ "$RUN_DIR_RC" -eq 2 ]; then
  printf '%s\n' "${RUN_DIR_ERR%"; nothing is written under it"}; runs are not read through it" >&2
  exit 1
elif [ "$RUN_DIR_RC" -ne 0 ]; then
  # Not a refusal: the check did not run (exit 3), so the run is not read.
  printf '%s\n' "$(printf '%s' "$RUN_DIR_ERR" | head -1 | LC_ALL=C tr -d '\n' | LC_ALL=C tr '\000-\037\177' ' '); run $RUN_ID is not read" >&2
  exit 1
fi
if [ -L "$RUN_YAML" ]; then
  printf '%s\n' "refusing — $RUN_YAML is a symlink; runs are not read through it" >&2
  exit 1
fi
if [ ! -f "$RUN_YAML" ]; then
  printf '%s\n' "Run not found: $RUN_YAML" >&2
  exit 1
fi
```

### Step 3: Compute the resume report

Extract from `run.yaml`:
- `metadata.workflow` — which flow command was running
- `metadata.goal` — linked FlowGoal (if any)
- `state.status` — active or blocked
- `state.current_phase` — last phase the run was in
- `state.current_activity` — the activity that was either in progress or just completed
- `state.completed_activities[]` — what's already done
- `state.blocked_reason` (when blocked) — why the run paused

Read the last 5 lines of `events.jsonl` for additional context, unless `events.jsonl` is a symlink: then read none, and say that it is not read through the link.

Read the linked goal (if any): `<runtime dir>/goals/<metadata.goal>.goal.yaml`, at the repository top wherever below it the working directory is (`bin/flow-runtime-dir.sh --goals` prints that directory as a path from the working directory). Show AC pass/fail state. Read none through a symlink: when `bin/flow-mkdir.sh --check <runtime dir>/goals` refuses, or the goal file is itself a symlink, say so and show no goal — a repository can commit `<runtime dir>` as a link to a directory outside the checkout, and a goal read there belongs to the link's target.

### Step 3.2: Open questions

A question stored for this run, or for the issue of its goal, that nobody has answered is what the run waits on: show it before suggesting anything.

```bash
# RESUME_QUESTIONS_BLOCK_BEGIN
# RUN_ID is the run from Step 1; GOAL_ID is metadata.goal from run.yaml, or
# empty. A goal named issue-N gives the issue whose questions are listed too.
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
printf '%s\n' "### Open Questions"
Q_ISSUE=$(printf '%s' "${GOAL_ID:-}" | sed -n 's/^issue-\([0-9][0-9]*\)$/\1/p')
Q_RC=0
Q_LIST=$("$FLOW_ROOT/bin/flow-question.sh" list --status open --run "$RUN_ID" 2>/dev/null) || Q_RC=$?
if [ -n "$Q_ISSUE" ] && [ "$Q_RC" -eq 0 ]; then
  Q_MORE=$("$FLOW_ROOT/bin/flow-question.sh" list --status open --issue "$Q_ISSUE" 2>/dev/null) || Q_RC=$?
  Q_LIST=$(printf '%s\n%s\n' "$Q_LIST" "$Q_MORE" | sed '/^$/d' | sort -u)
fi
if [ "$Q_RC" -ne 0 ]; then
  printf '%s\n' "STATE=unavailable" "REASON=flow-question.sh exited $Q_RC"
elif [ -z "$Q_LIST" ]; then
  printf '%s\n' "STATE=none"
else
  # Read before any question is shown: in a factory worker whose job
  # context is not valid the policy is halt, and the block stops here.
  Q_POLICY=$("$FLOW_ROOT/bin/flow-ask-policy.sh" 2>/dev/null) || {
    if [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then Q_POLICY=attended
    elif [ "$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null < /dev/null)" = FACTORY_MODE=on ]; then Q_POLICY=autonomous
    else Q_POLICY=halt; fi
  }
  if [ "$Q_POLICY" = halt ]; then
    printf '%s\n' "ASK_POLICY=halt" "factory context invalid; stopping"
    exit 0
  fi
  printf '%s\n' "STATE=open"
  printf '%s\n' "$Q_LIST" | sed 's/^/QUESTION=/'
  # How each one is asked: with the class it was stored with, under the ask
  # policy of this session (references/ask-policy.md). A default is not asked
  # under the autonomous policy; a record with no class is never lifted past
  # it, so it is shown and left open.
  printf '%s\n' "$Q_LIST" | while IFS='|' read -r Q_ID Q_STATE Q_CLASS Q_REST; do
    case "$Q_CLASS" in
      decision|permission) Q_HOW="flow:$Q_CLASS" ;;
      default) if [ "$Q_POLICY" = autonomous ]; then Q_HOW=take-recommendation; else Q_HOW=ask; fi ;;
      *) if [ "$Q_POLICY" = autonomous ]; then Q_HOW=leave-open; else Q_HOW=ask; fi ;;
    esac
    printf '%s\n' "ASK=$Q_ID|$Q_HOW"
  done
fi
# RESUME_QUESTIONS_BLOCK_END
```

`ASK_POLICY=halt`: stop the command here and print the reason line; run no further step.

[ask: decision] [ask: permission] [ask: default] With `STATE=open`, show each question in the report (Step 4) with `bin/flow-question.sh get <id> --prompt`, and make the next safe action answering the blocking one, the way its `ASK=<id>|<how>` line says, which is the class it was stored with: `flow:decision` or `flow:permission` — ask it with `AskUserQuestion` when the session can, passing that as `metadata.source`; `ask` (a default, or a record with no class, while attended) — ask it with no `metadata`; `take-recommendation` (a default under `ASK_POLICY=autonomous`) — do not ask: record option 1 with `bin/flow-question.sh answer <id> --choice 1 --by recommendation --journal` and list it in the summary; `leave-open` (a record with no class under `ASK_POLICY=autonomous`) — do not ask and do not answer it: show it as waiting for a person. Record an answer the person gave with `bin/flow-question.sh answer <id> --choice <n> --journal`.

### Step 3.5: Detect unlinked working-tree changes

Flow records its own artifacts under `<runtime dir>/` and the decision journal in its journal directory (`journal.dir` as `bin/journal-dir.sh` resolves it, default `.decisions/`). **Any other tracked change in the working tree is "unlinked"** — most likely unrelated human work that `/flow:resume` must not silently fold into a continuation.

```!
# Treat any porcelain entry whose path is NOT under the runtime directory
# (flow.runtime.stateDir, default .flow) or the journal directory as unlinked. The journal directory is the one every flow writer
# uses (bin/journal-dir.sh), relative to the repository top; an absolute one is
# never matched, so a change there counts as unlinked.
FLOW_JD_HELPER="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/journal-dir.sh"
FLOW_JOURNAL_DIR=".decisions"
[ -x "$FLOW_JD_HELPER" ] && FLOW_JOURNAL_DIR=$("$FLOW_JD_HELPER")
[ -n "$FLOW_JOURNAL_DIR" ] || FLOW_JOURNAL_DIR=".decisions"
FLOW_JOURNAL_DIR=${FLOW_JOURNAL_DIR%/}
case "$FLOW_JOURNAL_DIR" in ./*) FLOW_JOURNAL_DIR=${FLOW_JOURNAL_DIR#./} ;; esac
FLOW_RT=$("${FLOW_JD_HELPER%/journal-dir.sh}/flow-runtime-dir.sh" 2>/dev/null) || FLOW_RT=""
FLOW_RT=${FLOW_RT#./}
[ -n "$FLOW_RT" ] || FLOW_RT=".flow"
# Conservative by design (simple prefix test rather than diffing
# against the run recorded paths): better to ask once too often than to
# absorb a human unrelated edits into a resumed workflow.
#
# Capture git is exit code separately: a git failure (not a repo, git missing)
# must NOT be read as "clean tree" — that would silently skip the guard. The
# rename-arrow strip is gated to R/C status lines so a file literally named
# `x -> <runtime dir>/y` cannot masquerade as a flow-owned path and slip the filter.
# Capture git output and exit code BEFORE piping, so a git failure is not masked
# by awk exit status (the pipeline runs in a subshell where PIPESTATUS would
# not survive the command-substitution assignment).
PORCELAIN=$(git -c core.quotePath=false status --porcelain 2>/dev/null); GIT_EXIT=$?
UNLINKED=$(printf '%s\n' "$PORCELAIN" | FLOW_JD="$FLOW_JOURNAL_DIR/" FLOW_RT="$FLOW_RT/" awk '
  NF == 0 { next }
  { st = substr($(0), 1, 2); path = substr($(0), 4) }
  st ~ /^[RC]/ { n = index(path, " -> "); if (n) path = substr(path, n + 4) }  # rename/copy dest
  { sub(/^"/, "", path); sub(/"$/, "", path) }                                 # unquote special-char paths
  index(path, ENVIRON["FLOW_RT"]) != 1 && index(path, ENVIRON["FLOW_JD"]) != 1 { print path }
')
if [ "$GIT_EXIT" -ne 0 ]; then
  printf '%s\n' "FLOW_RESUME_UNLINKED=unknown"
  printf '%s\n' "FLOW_RESUME_UNLINKED_REASON=git status failed (exit $GIT_EXIT) — cannot assess unlinked changes"
elif [ -n "$UNLINKED" ]; then
  printf '%s\n' "FLOW_RESUME_UNLINKED=1"
  printf '%s\n' "$UNLINKED" | sed 's/^/  /'
else
  printf '%s\n' "FLOW_RESUME_UNLINKED=0"
fi
true
```

[ask: decision] When `FLOW_RESUME_UNLINKED=unknown`, treat it like `1` for safety: surface that the working tree could not be assessed and ask before suggesting continuation. When `FLOW_RESUME_UNLINKED=1`, you MUST surface the listed paths and **ask before suggesting continuation** — do not jump to the Step 5 next-action suggestion. Use `AskUserQuestion` (with `metadata: {"source": "flow:decision"}`):

> Uncommitted changes exist that aren't linked to FlowRun `<RUN_ID>` (they're outside `<runtime dir>/` and the journal directory):
> `<the listed paths>`
>
> Options:
> 1. These belong to this run — continue (proceed to the resume suggestion)
> 2. These are unrelated work — I'll handle them separately (stop here; do not suggest continuation)
> 3. Cancel

Remain informational-only: even on Option 1, `/flow:resume` never auto-executes the next phase — it only unlocks the Step 5 suggestion. When `FLOW_RESUME_UNLINKED=0`, proceed normally.

### Step 4: Format the resume report

```
FlowRun: <RUN_ID>
Workflow: <metadata.workflow>
Status: <state.status>
Started: <metadata.created_at>

Current phase: <state.current_phase>
Current activity: <state.current_activity>

Completed activities (<N>):
  001-preflight_issue_start (passed)
  002-fetch_issue_context (passed)
  003-specification_capture (passed)
  ...

Linked FlowGoal: <metadata.goal>
  Outcome: <objective.outcome>
  AC state: <count> pass, <count> evidence_collected, <count> pending

Recent events:
  <last 5 lines from events.jsonl>

Blocked reason (when applicable): <state.blocked_reason>

Open questions (when Step 3.2 printed STATE=open):
  <id> (blocking: <yes|soft|no>) — <situation>

Next safe action:
  <suggestion based on workflow + current_phase>
```

### Step 5: Next-action suggestion

Map `(workflow, current_phase, has_goal)` to a suggested next command:

| Workflow | Current phase | Has active goal | Suggested next |
|---|---|---|---|
| `start-issue` | `explore`, `plan` | yes | Continue: `/flow:start <issue>` re-enters at the same phase |
| `start-issue` | `code`, `verify` | yes | Resume coding; run `/flow:goal evaluate <goal-id>` after next change |
| `debug` | `reproduce`, `diagnose` | (any) | Continue: `/flow:debug` re-enters |
| `address-pr` | (any) | yes | `/flow:address <PR>` re-enters |
| `merge-pr` | `confirm` | yes | `/flow:merge <PR>` — requires the AskUserQuestion confirmation |
| (any) | (any) | no | Start a new goal: `/flow:goal create <kind>` first if needed |

When the run is `blocked` with a `blocked_reason`, the suggestion includes resolving the blocker first.

### Step 6: Optional AskUserQuestion

[ask: default] If the user explicitly wants to act on the resume rather than just inspect, offer the suggested next command via AskUserQuestion. Otherwise just print the report and exit. Under `ASK_POLICY=autonomous`, do not ask: print the suggested next command and stop; `/flow:resume` never runs it, record it with `--type default-taken` ([`references/ask-policy.md`](../references/ask-policy.md)), and list it in the summary.

## Anti-patterns

- ❌ Auto-executing the next phase. /flow:resume is informational; the user decides whether to continue.
- ❌ Suggesting continuation when unlinked working-tree changes exist (changes outside `<runtime dir>/` and the journal directory) without asking first. Flow must not absorb unrelated human work into a resumed run.
- ❌ Resuming a `blocked` run without surfacing the blocker. If the blocker is "needs CI to pass," running the next phase before CI passes will fail again.
- ❌ Resuming a run whose linked goal is `cancelled` or `failed`. Surface the goal's terminal state and recommend creating a new goal.
- ❌ Reading `events.jsonl` lines without tolerating partial reads. Per the helper's design, the last line may be incomplete if a writer was killed mid-line.

## Critical references

- `plugins/flow/skills/run-state-management/SKILL.md` — owns run state mutations.
- `plugins/flow/schemas/v1/run.schema.json` — run document schema.
- `plugins/flow/bin/flow-record-activity.sh` — activity writer (called by run-state-management).
- `plugins/flow/references/flow-runtime-state.md` — user-facing runtime layer doc.

## Tier Classification

| Action | Tier | Behavior |
|---|---|---|
| Read `<runtime dir>/runs/*/run.yaml` to identify active/blocked runs | 1 | Autonomous, read-only |
| Read `git status --porcelain` to detect unlinked working-tree changes | 1 | Autonomous, read-only |
| Read linked `<runtime dir>/goals/<id>.goal.yaml` for goal context | 1 | Autonomous, read-only |
| Read last N lines of `events.jsonl` for recent activity | 1 | Autonomous, read-only |
| Format and print resume report | 1 | Autonomous, output-only |
| Optional AskUserQuestion offering the suggested next command | n/a | Asks only if the user explicitly wants to act; outcome is the user's choice to invoke the next command (`/flow:resume` itself never auto-executes) |

`/flow:resume` is purely informational. It cannot modify run state, transition lifecycles, or invoke workflow phases — those happen only when the user explicitly invokes the suggested next command.
