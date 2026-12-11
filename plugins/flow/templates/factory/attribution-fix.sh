#!/bin/sh
# The factory wrote this file for one job after a stage failed
# commit_attribution. Run it once from the job's clone:
#   sh "$FLOW_FACTORY_IO/in/attribution-fix.sh"
# It gives each commit the check named the message in the
# attribution-msg-<commit>.txt file beside it (the same message without its
# attribution lines), and changes nothing else: every commit keeps its tree,
# parents and author, the commits after it are made again on top of the new
# ones, and the branch is moved to the last of them. The working tree and
# the index are not touched. Commits outside the stage (before its start
# head, or held by origin) are never made again.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
ref=$(git symbolic-ref -q HEAD) || { echo "attribution-fix: HEAD is not on a branch; nothing was changed" >&2; exit 1; }
old=$(git rev-parse --verify -q 'HEAD^{commit}')
map=$(mktemp "${TMPDIR:-/tmp}/attribution-fix.XXXXXX")
trap 'rm -f "$map" "$map.msg"' EXIT
new=$old
for c in $(git rev-list --topo-order --reverse HEAD --not {not}); do
  parents=""
  moved=0
  for p in $(git rev-parse "$c^@"); do
    m=$(awk -v k="$p" '$1 == k { print $2 }' "$map")
    if [ -n "$m" ]; then parents="$parents -p $m"; moved=1; else parents="$parents -p $p"; fi
  done
  msg="$here/attribution-msg-$c.txt"
  if [ "$moved" = 0 ] && [ ! -f "$msg" ]; then
    new=$c
    continue
  fi
  if [ ! -f "$msg" ]; then
    git log -1 --format=%B "$c" > "$map.msg"
    msg="$map.msg"
  fi
  # $parents is "-p <id>" pairs of hex ids: split on purpose.
  # shellcheck disable=SC2086
  new=$(GIT_AUTHOR_NAME=$(git log -1 --format=%an "$c") GIT_AUTHOR_EMAIL=$(git log -1 --format=%ae "$c") \
    GIT_AUTHOR_DATE=$(git log -1 --format=%ad --date=raw "$c") \
    git commit-tree "$(git rev-parse "$c^{tree}")" $parents -F "$msg")
  printf '%s %s\n' "$c" "$new" >> "$map"
done
if [ "$new" != "$old" ]; then
  git update-ref -m "attribution-fix: remove attribution lines" "$ref" "$new" "$old"
fi
echo "attribution-fix: done; HEAD is $(git rev-parse --short HEAD)"
