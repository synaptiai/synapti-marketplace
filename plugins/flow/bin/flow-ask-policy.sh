#!/usr/bin/env bash
# [flow] Print the ask policy: whether flow asks a person for a default, or
# takes its recommendation and records it.
#
#   attended    the default: every question flow's commands may ask is asked
#   autonomous  `autonomous: true` in the settings cascade: a question that
#               only asks for a default is not asked; the agent takes its
#               recommendation and records it (references/ask-policy.md).
#               Questions only a person can answer, a product or scope
#               decision or a permission, are still asked. Also printed in a
#               factory worker whose job context is valid (below).
#   halt        printed only in a factory worker whose job context is not
#               valid: the command stops; no person is there to ask.
#
# In a factory worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or
# FLOW_FACTORY_IO set and not empty, the list _flow_factory_caller.WORKER_VARS)
# the settings cascade is not read, so a clone's `autonomous: false` cannot
# make a worker attended: the script runs `flow-factory.sh context --mode`
# from its own folder and prints autonomous when that prints exactly
# FACTORY_MODE=on, and halt for anything else (an invalid context, no
# output, a wrapper that cannot start), exit 0 both (design-step D-04).
#
# Read by the preflight of /flow:start, /flow:pr, /flow:address, /flow:review,
# /flow:commit, /flow:resolve, /flow:merge, /flow:setup, /flow:goal and
# /flow:resume (ASK_POLICY=...) and, outside a factory worker, by the
# PreToolUse hook on AskUserQuestion (hooks/scripts/ask-policy.sh), so both
# read one rule. In a worker the hook calls nothing and denies every question.
#
# Usage: flow-ask-policy.sh
# Output: attended | autonomous | halt, one line
# Exit: 0 printed; 2 the settings could not be read (cascade-resolve.sh missing
#       or failing), with the reason on stderr and nothing on stdout. A caller
#       that asks a person treats that as attended: someone is there to answer.
#       Exit 2 cannot happen in a factory worker.

set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then
  MODE=$("$SCRIPT_DIR/flow-factory.sh" context --mode 2>/dev/null < /dev/null) || MODE=""
  if [ "$MODE" = "FACTORY_MODE=on" ]; then
    printf '%s\n' autonomous
  else
    printf '%s\n' halt
  fi
  exit 0
fi
CASCADE="$SCRIPT_DIR/cascade-resolve.sh"
if [ ! -x "$CASCADE" ]; then
  echo "flow-ask-policy.sh: cascade-resolve.sh missing or not executable at $CASCADE" >&2
  exit 2
fi
# A bare `.autonomous`, not `// false`: jq's `//` reads false as null, so an
# explicit project-level false would fall through to a user-level true.
VALUE=$("$CASCADE" --default false '.autonomous' 2>/dev/null); rc=$?
if [ "$rc" -ne 0 ]; then
  echo "flow-ask-policy.sh: the settings could not be read (cascade-resolve.sh exited $rc)" >&2
  exit 2
fi
case "$VALUE" in
  true) printf '%s\n' autonomous ;;
  *) printf '%s\n' attended ;;
esac
