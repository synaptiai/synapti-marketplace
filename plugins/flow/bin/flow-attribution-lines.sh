#!/usr/bin/env bash
# [flow] Copy standard input to standard output without its attribution
# lines, by the one rule the factory engine uses (bin/_flow_attribution.py:
# a Co-Authored-By or Claude-Session trailer, the Claude Code footer, or a
# line that is only a Claude Code session URL, after markdown markers and
# hidden characters are taken out). Every other byte is copied as it is.
#
# Usage: flow-attribution-lines.sh --drop < text > text-without-the-lines
#
# Exit: 0 copied · 2 usage error, or python3 missing (nothing written)

set -uo pipefail
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }

if ! command -v python3 >/dev/null 2>&1; then
  echo "flow-attribution-lines.sh: python3 required but not installed" >&2
  exit 2
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# -I: the module needs nothing outside the standard library, so python3
# reads no PYTHONPATH, no user site and not the working directory.
exec python3 -I "$(py_path "$HERE/_flow_attribution.py")" "$@"
