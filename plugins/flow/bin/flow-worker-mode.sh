#!/usr/bin/env bash
# [flow] Print the factory mode of this process: exactly one line
# FACTORY_MODE=on, FACTORY_MODE=off or FACTORY_MODE=invalid, exit 0.
#
# Usage: flow-worker-mode.sh            (takes no argument; any argument exits 2)
#
# Its whole work is to run `flow-factory.sh context --mode` from this folder
# (design-step D-27). Callers: the command fences that branch on factory mode
# and the fallback of each ASK_POLICY_BLOCK, when flow-ask-policy.sh cannot
# answer. It exists so that fence text never names the factory's wrapper:
# tier-gate's factory rule 1 (hooks/scripts/lib/tier-factory.sh) denies, in a
# worker, any Bash command that names it unless the whole command is one of
# the two worker forms, and any such name makes the hook load its factory
# rules for an ordinary session too. This script's name holds none of the
# names tier-gate looks for, and the hook does not read what it runs.
#
# Exits: 0 — the mode line printed; 2 — called with an argument (a usage line
# on stderr, nothing on stdout).

set -u
unset CDPATH
if [ "$#" -ne 0 ]; then
  printf '%s\n' "flow-worker-mode.sh: usage: flow-worker-mode.sh (takes no argument)" >&2
  exit 2
fi
exec "$(cd "$(dirname -- "$0")" && pwd)/flow-factory.sh" context --mode
