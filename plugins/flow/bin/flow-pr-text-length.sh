#!/usr/bin/env bash
# [flow] Print the lengths, in characters, of a pull request title and body
# after the factory engine's cleaning of worker text (bin/_flow_factory_pr_text.py
# clean_pr_text, the module the engine's GitHub writer imports), with the
# job's issue number and no repository name, so every owner/repo#K after a
# closing keyword counts as another issue's. The PR_FACTORY_OUT writer
# (commands/pr.md) checks the factory's title and body limits with it.
#
# Usage: flow-pr-text-length.sh --issue <N> --title-file <path> < body
#
# Prints: title=<n> and body=<n>, one per line.
# Exit: 0 printed · 2 usage error · 127 no Python interpreter on PATH

set -uo pipefail
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# -I: the module needs nothing outside the standard library, so python3
# reads no PYTHONPATH, no user site and not the working directory.
exec python3 -I "$(py_path "$HERE/_flow_factory_pr_text.py")" "$@"
