#!/usr/bin/env bash
# [flow] Print the attribution lines of standard input, one per line, by
# the one rule the factory engine uses (bin/_flow_attribution.py: a
# Co-Authored-By trailer that names Claude or an anthropic.com address, a
# Claude-Session trailer, the Claude Code footer as the whole line, or a line
# that is only a Claude Code session URL, each line read as markdown first;
# CR LF, a lone CR and a lone LF each end a line). A human Co-authored-by
# trailer is not one.
#
# Usage: flow-attribution-lines.sh --check < text
#
# Exit: 0 no attribution line · 1 one or more, printed · 2 usage error ·
#       127 no Python interpreter on PATH

set -uo pipefail
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# -I: the module needs nothing outside the standard library, so python3
# reads no PYTHONPATH, no user site and not the working directory.
exec python3 -I "$(py_path "$HERE/_flow_attribution.py")" "$@"
