#!/usr/bin/env bash
# [flow] Tell a person's command whether issue N has a live factory job
# (design-step D-21, the off-mode live-job guard).
#
# Usage: flow-live-job.sh <N>     (N a positive integer; any other argument
#                                  shape exits 2)
#
# It runs `flow-factory.sh status --json --issue <N> --jobs-only` from this
# folder as a child, with the caller's working directory (which decides the
# factory the wrapper finds, and whether it refuses job_clone). --jobs-only
# prints the two job lists and computes none of the status lines, so no
# claude --version or gh --version runs in a person's command. It prints at
# most one line on stdout:
#   (nothing)                     the issue has no job, or its job is in a
#                                 terminal state (merged, rejected, cancelled)
#   factory job <key> is in <state>; cancel it or act through the factory
#                                 the issue's job is live; the caller stops
#   factory: unavailable (<reason>)
#                                 this script's folder could not be found
#                                 (plugin_unreadable), jq is not on PATH
#                                 (jq_missing next: install jq), status was
#                                 refused (<reason> is the text after
#                                 FACTORY_REFUSED=), exited otherwise
#                                 (status_failed exit=<n>), printed output
#                                 that is not its JSON
#                                 (status_output_unreadable), or the job file
#                                 could not be read (job_unreadable); the
#                                 caller goes on
#
# Callers: commands/start.md's preflight fence (the issue number), the PR
# context fence of commands/review.md and the Phase 1 fence of
# commands/address.md (each with the pull request's linked issue), when
# flow.factory.enabled is true in the user settings and the factory mode is
# off. A `factory job ` line stops that command. Its name, unlike
# the wrapper's, holds none of the names tier-gate looks for, and the hook
# reads only the Bash command text, not what this script runs (D-27).
#
# Exits: 0 — in every case above; 2 — called with another argument shape (a
# usage line on stderr, nothing on stdout).

set -u
unset CDPATH
usage() {
  printf '%s\n' "flow-live-job.sh: usage: flow-live-job.sh <issue number>" >&2
  exit 2
}
[ "$#" -eq 1 ] || usage
case "$1" in
  '' | 0* | *[!0-9]*) usage ;;
esac
n="$1"

unavailable() {
  printf 'factory: unavailable (%s)\n' "$1"
  exit 0
}

here=$(cd "$(dirname -- "$0")" && pwd) || unavailable plugin_unreadable
command -v jq >/dev/null 2>&1 || unavailable "jq_missing next: install jq"
out=$("$here/flow-factory.sh" status --json --issue "$n" --jobs-only < /dev/null 2>/dev/null)
rc=$?
if [ "$rc" -ne 0 ]; then
  first=${out%%$'\n'*}
  case "$first" in
    FACTORY_REFUSED=?*) unavailable "${first#FACTORY_REFUSED=}" ;;
  esac
  unavailable "status_failed exit=$rc"
fi
# One tab-separated line: what the issue's entries say. status --issue has
# already limited both lists to the job in folder issue-<N>, whatever its
# job.json's own issue field says, so the lists are read as they are.
# Terminal states: references/factory-transitions.json, the states of kind
# terminal (_flow_factory_jobs.TERMINAL_STATES).
line=$(printf '%s' "$out" | jq -r '
  if (.jobs | type) != "array" or (.unreadable | type) != "array" then "bad"
  elif (.unreadable | length) > 0 then "unreadable"
  elif (.jobs | length) > 1 then "bad"
  else .jobs[0] as $j
    | if $j == null then "none"
      elif ($j.key | type) != "string" or ($j.state | type) != "string" then "bad"
      elif ["merged", "rejected", "cancelled"] | map(. == $j.state) | any then "none"
      else "live\t\($j.key)\t\($j.state)" end
  end' 2>/dev/null) || unavailable status_output_unreadable
case "$line" in
  *$'\n'*) unavailable status_output_unreadable ;;
  none) exit 0 ;;
  unreadable) unavailable job_unreadable ;;
  live$'\t'*$'\t'*)
    rest=${line#live$'\t'}
    printf 'factory job %s is in %s; cancel it or act through the factory\n' "${rest%%$'\t'*}" "${rest#*$'\t'}"
    exit 0 ;;
  *) unavailable status_output_unreadable ;;
esac
