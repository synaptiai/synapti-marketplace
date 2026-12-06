#!/bin/bash
# [flow] SessionEnd hook: Flag pending learning analysis
# Lightweight — only marks pending, does NOT run full analysis (too slow for session end).
#
# Two signals set the flag:
#   1. Journal activity — a `.decisions/*.md` modified in the last 24 hours.
#      Detected by file mtime rather than grepping for today's date string.
#      The previous grep approach false-matched dates that appeared inside
#      journal *content* (e.g. due-date references in older entries) rather
#      than only matching entries actually written today. `find -mtime -1` is
#      portable across BSD (macOS) and GNU find.
#   2. Transcript corrections — the session that just ended contains at least
#      one candidate user correction per bin/flow-mine-corrections.sh (only
#      when learning.sources includes "transcripts"). The transcript is the
#      one named by the SessionEnd payload's transcript_path; when that is
#      absent, the miner falls back to the newest transcript in the project's
#      <config>/projects/<slug>/ dir, where <config> is $CLAUDE_CONFIG_DIR when
#      you set it, or ~/.claude (bin/flow-mine-corrections.sh lists every root
#      it probes).
#
# The flag is <user home>/.claude/flow-learn-pending. In a flow factory worker
# (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or FLOW_FACTORY_IO set and
# not empty) it is written in the job's state folder
# instead, FLOW_STATE_DIR as bin/cascade-resolve.sh --state-dir accepts it, so
# a worker never writes in the person's home folder. When that folder cannot
# be used there (FLOW_STATE_DIR unset or refused, the folder missing, or a
# link at the flag's name), nothing is written.
#
# SessionEnd hooks have a ~1.5 s budget. The transcript scan is capped with
# `timeout 1` when coreutils timeout is available and is skipped silently on
# timeout or any error — this hook never blocks session end.

set -euo pipefail
# An exported CDPATH makes cd print the directory it found, which turns a
# captured `cd X && pwd` into two lines.
unset CDPATH
# Inside a judge's session (bin/flow-judge.sh runs the judge with
# CLAUDE_HOOK_GOAL_JUDGE_MODE=true, no tools, in a per-user directory) this
# hook has nothing to do: the session is not the user's work.
if [ "${CLAUDE_HOOK_GOAL_JUDGE_MODE:-}" = "true" ]; then exit 0; fi
export PYTHONSAFEPATH=1

# Graceful: if jq unavailable, skip learning
command -v jq &>/dev/null || exit 0

# Read the SessionEnd payload (JSON on stdin). transcript_path is the only
# field consumed; reading the whole payload also prevents SIGPIPE on the
# writer side.
INPUT=$(cat)
: "${INPUT:=}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-${SCRIPT_DIR}/../..}"

# Determine learning.* via bin/cascade-resolve.sh and the journal directory
# via bin/journal-dir.sh. Gracefully fall back to defaults when the helper is
# unreachable.
HELPER="${PLUGIN_ROOT}/bin/cascade-resolve.sh"
MINER="${PLUGIN_ROOT}/bin/flow-mine-corrections.sh"
JOURNAL_DIR=".decisions"
LEARNING_ENABLED="true"
LEARN_SOURCES='["journal","transcripts"]'
TRANSCRIPT_DIR_SETTING=""
# The user's home as the resolver gives it: a HOME the repository sets does
# not move the pending flag or what `~` in learning.transcriptDir means.
USER_HOME=""
[ -x "$HELPER" ] && { USER_HOME=$("${BASH:-bash}" "$HELPER" --user-home 2>/dev/null) || USER_HOME=""; }
case "$USER_HOME" in /*) ;; *) USER_HOME=/nonexistent ;; esac
if [ -x "$HELPER" ]; then
  # The journal directory as every journal writer resolves it. `|| true`
  # because this runs under `set -e`, and a hook never fails the event it
  # follows.
  JOURNAL_DIR=$("${PLUGIN_ROOT}/bin/journal-dir.sh" 2>/dev/null) || true
  [ -n "$JOURNAL_DIR" ] || JOURNAL_DIR=".decisions"
  # Bare expression on purpose: `// empty` swallows an explicit `false`, so a
  # project that disabled learning would fall through to the plugin default.
  LEARNING_ENABLED=$("$HELPER" --default "true" '.learning.enabled' 2>/dev/null)
  LEARN_SOURCES=$("$HELPER" --compact --default '["journal","transcripts"]' '.learning.sources // empty' 2>/dev/null)
  # Only the user settings file and the plugin default may name the
  # transcript directory: a repository setting could point the miner at
  # transcripts it ships. The resolver refuses (exit 2) when it sits inside
  # the repository itself, as when the plugin is loaded from the checkout
  # being worked on; the miner then uses its default roots, and the hook,
  # which runs under `set -e`, goes on.
  TRANSCRIPT_DIR_SETTING=$("$HELPER" --no-repo-settings --default "" '.learning.transcriptDir // empty' 2>/dev/null) || TRANSCRIPT_DIR_SETTING=""
fi

[ "$LEARNING_ENABLED" != "true" ] && exit 0

PENDING=0

# Signal 1: journal activity. Using mtime rather than content-grep avoids
# false positives on dates appearing in journal *content* (due-date
# references, links, etc.) and avoids false negatives on entries written
# without a date header.
if [ -d "$JOURNAL_DIR" ] && [ -n "$(find "$JOURNAL_DIR" -maxdepth 1 -name '*.md' -mtime -1 -print -quit 2>/dev/null)" ]; then
  PENDING=1
fi

# Signal 2: the ended session's transcript contains a candidate correction.
_transcripts_enabled() {
  printf '%s' "$LEARN_SOURCES" | jq -e 'type == "array" and any(.[]; . == "transcripts")' >/dev/null 2>&1
}
_run_miner() {
  # `timeout 1` keeps the scan inside the SessionEnd budget; exit 124 (timed
  # out) and any other failure collapse to "no candidate" via the caller's
  # `|| true`. `head -c 1` stops at the first emitted candidate.
  if command -v timeout >/dev/null 2>&1; then
    timeout 1 "$MINER" "$@" 2>/dev/null
  else
    "$MINER" "$@" 2>/dev/null
  fi
}
if [ "$PENDING" = "0" ] && [ -x "$MINER" ] && _transcripts_enabled; then
  TRANSCRIPT_PATH=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null || true)
  TRANSCRIPT_DIR_SETTING="${TRANSCRIPT_DIR_SETTING/#\~/$USER_HOME}"
  # A relative value would resolve inside the repository: not used.
  case "$TRANSCRIPT_DIR_SETTING" in /*|'') ;; *) TRANSCRIPT_DIR_SETTING="" ;; esac
  FOUND=""
  if [ -n "$TRANSCRIPT_PATH" ] && [ -f "$TRANSCRIPT_PATH" ]; then
    FOUND=$(_run_miner --format jsonl --max-sessions 1 --file "$TRANSCRIPT_PATH" | head -c 1 || true)
  elif [ -n "$TRANSCRIPT_DIR_SETTING" ]; then
    FOUND=$(_run_miner --format jsonl --max-sessions 1 --transcript-dir "$TRANSCRIPT_DIR_SETTING" | head -c 1 || true)
  else
    FOUND=$(_run_miner --format jsonl --max-sessions 1 | head -c 1 || true)
  fi
  [ -n "$FOUND" ] && PENDING=1
fi

if [ "$PENDING" = "1" ] && [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then
  # A factory worker: the job's state folder or nothing. When FLOW_STATE_DIR
  # is unset or refused, the resolver prints its default under the user's
  # home, so an answer in the home's .claude folder is not the job's state
  # folder and gets no flag. Only the resolver reads FLOW_STATE_DIR
  # (tests/user-state-sources.test.sh).
  STATE_DIR=""
  [ -x "$HELPER" ] && { STATE_DIR=$("${BASH:-bash}" "$HELPER" --state-dir 2>/dev/null) || STATE_DIR=""; }
  case "$STATE_DIR" in
    /*) ;;
    *) STATE_DIR="" ;;
  esac
  case "$STATE_DIR" in
    "$USER_HOME/.claude"|"$USER_HOME/.claude/"*) STATE_DIR="" ;;
  esac
  if [ -n "$STATE_DIR" ] && [ -d "$STATE_DIR" ] && [ ! -L "$STATE_DIR/flow-learn-pending" ]; then
    date +%Y-%m-%d > "$STATE_DIR/flow-learn-pending" 2>/dev/null || true
  fi
elif [ "$PENDING" = "1" ]; then
  PENDING_DIR="${USER_HOME}/.claude"
  # A home that cannot be made (no user database entry: /nonexistent) leaves
  # no flag; the hook still succeeds.
  if mkdir -p "$PENDING_DIR" 2>/dev/null; then
    date +%Y-%m-%d > "$PENDING_DIR/flow-learn-pending" 2>/dev/null || true
  fi
fi

exit 0
