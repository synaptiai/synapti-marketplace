#!/usr/bin/env bash
# [flow] Print the issue a pull request is linked to, as GitHub records it.
#
# The linked issue is one GitHub lists in the pull request's
# closingIssuesReferences: the issues it closes on merge, however the body
# phrases them (`Closes #N`, `Fixes owner/repo#N`, an issue URL, or a link made
# in the sidebar). The body text is never parsed, so a mention before the
# closing keyword, a word such as `hotfix #210`, or a keyword quoted in a code
# span cannot choose the journal a record is written to. When GitHub lists no
# issue, this prints nothing and the caller skips its record; GitHub's own
# documentation says a closing keyword links an issue only in a pull request
# into the default branch, so that is one case where nothing is listed.
#
# Only issues in --repo count. When several are listed, the lowest number is
# printed and a NOTE on stderr names them all, so every caller that records
# against the pull request's issue picks the same one.
#
# Callers: commands/review.md (Phase 1, A.4, Phase 4 steps 5 and 7, the
# workflow-run record) and commands/merge.md (escalation-resolved record).
#
# Usage:
#   flow-pr-linked-issue.sh --pr <N> --repo <owner/name>
#   flow-pr-linked-issue.sh --linked-issue <N>
#
# --linked-issue is for a factory worker (design-step D-24): the review
# fence's factory branch passes the LINKED_ISSUE of the job's
# review-context.env, after its mode call printed FACTORY_MODE=on, and the
# script prints that number with no gh call. It is a flag on purpose: the
# script reads no environment variable for it, so a shell profile or a
# project env block cannot choose the journal a record goes to.
#
# Output: the issue number on stdout, or nothing when no issue in the
# repository is listed.
#
# Exits:
#   0 — printed the issue, or nothing when none is listed
#   1 — usage error
#   2 — gh could not read the pull request (nothing on stdout)

set -uo pipefail
# An exported CDPATH makes cd print the directory it found, which turns a
# captured `cd X && pwd` into two lines.
unset CDPATH

PROG="flow-pr-linked-issue.sh"

usage() {
  echo "usage: $PROG --pr <N> --repo <owner/name> | --linked-issue <N>" >&2
}

PR=""
REPO=""
PR_SET=0
REPO_SET=0
LINKED=""
LINKED_SET=0
while [ $# -gt 0 ]; do
  case "$1" in
    --pr) [ $# -ge 2 ] || { usage; exit 1; }; PR="$2"; PR_SET=1; shift 2 ;;
    --repo) [ $# -ge 2 ] || { usage; exit 1; }; REPO="$2"; REPO_SET=1; shift 2 ;;
    --linked-issue) [ $# -ge 2 ] || { usage; exit 1; }; LINKED="$2"; LINKED_SET=1; shift 2 ;;
    *) echo "$PROG: unknown argument" >&2; usage; exit 1 ;;
  esac
done

if [ "$LINKED_SET" = 1 ]; then
  [ "$PR_SET" = 0 ] && [ "$REPO_SET" = 0 ] || { usage; exit 1; }
  case "$LINKED" in
    ''|0*|*[!0-9]*) echo "$PROG: --linked-issue must be a positive integer" >&2; exit 1 ;;
  esac
  printf '%s\n' "$LINKED"
  exit 0
fi

[ "$PR_SET" = 1 ] && [ "$REPO_SET" = 1 ] || { usage; exit 1; }
case "$PR" in
  ''|0*|*[!0-9]*) echo "$PROG: --pr must be a positive integer" >&2; exit 1 ;;
esac
# The repository is written into the jq filter below, so the whole value is
# matched against the characters GitHub allows in an owner and a repository
# name. A line-oriented check would pass a multi-line value on one good line
# and hand jq the rest; a `case` glob matches the value entire, newline
# included. Bracket ranges follow the locale, so match under C.
valid_repo() {
  local LC_ALL=C
  case "$1" in
    *[!A-Za-z0-9._/-]*|''|/*|*/|*/*/*) return 1 ;;
    */*) return 0 ;;
    *) return 1 ;;
  esac
}
if ! valid_repo "$REPO"; then
  echo "$PROG: --repo must be owner/name" >&2
  exit 1
fi

FILTER='[.closingIssuesReferences[]
  | select(((.repository.owner.login + "/" + .repository.name) | ascii_downcase) == ("'"$REPO"'" | ascii_downcase))
  | .number] | sort | map(tostring) | join(",")'

if ! LIST=$(gh pr view "$PR" --repo "$REPO" --json closingIssuesReferences --jq "$FILTER"); then
  echo "$PROG: cannot read the closing issues of pull request $PR in $REPO" >&2
  exit 2
fi

case "$LIST" in
  '') exit 0 ;;
  *[!0-9,]*) echo "$PROG: unexpected closing-issue list for pull request $PR" >&2; exit 2 ;;
esac
case "$LIST" in
  *,*) echo "NOTE: pull request $PR closes issues ${LIST//,/, }; recording against #${LIST%%,*}" >&2 ;;
esac
printf '%s\n' "${LIST%%,*}"
