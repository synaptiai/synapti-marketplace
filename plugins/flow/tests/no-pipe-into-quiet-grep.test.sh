# shellcheck shell=bash
# Guards that no test file pipes into a quiet grep.
#
# tests/run.sh runs every file under `set -o pipefail`. `producer | grep -q`
# lets grep exit at the first match; a producer still writing then gets a
# broken pipe, and pipefail turns the pipeline's status into a failure even
# though the line was there. The check fails at random, more often on Linux
# CI: S16 of e2e-factory-engine-schema failed this way, and two earlier
# comments in the factory probe tests describe the same race. `grep` without
# -q, its output sent to /dev/null, reads all of its input, so the producer
# always finishes; a here-string (`grep -q x <<< "$v"`) has no pipe at all.
#
# Ways it can be wrong, written down before the checks:
#   Q1 a pipe into grep -q, -Fq, --quiet or --silent is not reported, on a
#      line of its own after a continuation, or after a second pipe
#   Q2 /usr/bin/grep is not recognised as grep
#   Q3 a comment, a here-string, a grep reading a file, or a pipe into grep
#      without -q is reported
#   Q4 the scan reads no file and reports nothing, which looks like a pass
#   Q5 the fake programs under tests/fixtures are scanned; they do not run
#      under pipefail, so they are not in scope
#
# This file is not scanned: the lines it plants for Q1 are offenders by
# design.
#
# What this does NOT claim: a grep -q reached through a variable or a
# function (`G="grep -q"; x | $G y`) is not found.

NPQ_TESTS="$REPO_ROOT/plugins/flow/tests"
NPQ_RE='\|[[:space:]]*(/usr/bin/)?grep[[:space:]]+(-[A-Za-z]*q[A-Za-z]*|--quiet|--silent)([[:space:]]|$)'

# _npq_scan <file>... — prints file:line:text of every offending line; a
# comment line and a line feeding grep from a here-string are not offenders.
_npq_scan() {
  grep -nHE -- "$NPQ_RE" "$@" 2>/dev/null \
    | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' \
    | grep -v '<<<'
  return 0
}

NPQ_TMP=$(mktemp -d "${TMPDIR:-/tmp}/flow-npq.XXXXXX") || { _flow_assert_fail "mktemp -d failed"; return 0; }
trap 'command rm -rf "$NPQ_TMP"' EXIT

_flow_test_begin "the scan reports each pipe into a quiet grep (Q1, Q2)"
cat > "$NPQ_TMP/bad.sh" <<'EOF'
printf '%s\n' "$a" | grep -q x && echo yes
printf '%s\n' "$a" | grep -Fq x && echo yes
printf '%s\n' "$a" | grep --quiet x && echo yes
printf '%s\n' "$a" | grep --silent x && echo yes
printf '%s\n' "$a" | /usr/bin/grep -qxF x && echo yes
printf '%s\n' "$a" | grep -F y | grep -qi x && echo yes
printf '%s\n' "$a" \
  | grep -qF x && echo yes
EOF
NPQ_BAD=$(_npq_scan "$NPQ_TMP/bad.sh" | cut -d: -f2 | tr '\n' ' ')
if [ "$NPQ_BAD" = "1 2 3 4 5 6 8 " ]; then
  _flow_assert_pass "lines 1-6 and 8 reported"
else
  _flow_assert_fail "expected lines 1 2 3 4 5 6 8 reported, got '$NPQ_BAD'"
fi

_flow_test_begin "the scan reports no safe form (Q3)"
cat > "$NPQ_TMP/good.sh" <<'EOF'
# printf x | grep -q y is described in a comment
  # an indented comment: x | grep -q y
grep -q x <<< "$a" && echo yes
grep -q x "$file" && echo yes
printf '%s\n' "$a" | grep -F x >/dev/null && echo yes
printf '%s\n' "$a" | grep -c x
printf '%s\n' "$a" | grep -e -quiet-word
EOF
NPQ_GOOD=$(_npq_scan "$NPQ_TMP/good.sh")
if [ -z "$NPQ_GOOD" ]; then
  _flow_assert_pass "no line reported"
else
  _flow_assert_fail "safe forms reported: $NPQ_GOOD"
fi

_flow_test_begin "no test file or test library pipes into a quiet grep (Q4, Q5)"
NPQ_FILES=()
while IFS= read -r f; do NPQ_FILES+=("$f"); done < <(
  find "$NPQ_TESTS" -name '*.sh' -not -path "$NPQ_TESTS/fixtures/*" \
    -not -path "$NPQ_TESTS/no-pipe-into-quiet-grep.test.sh" -type f | LC_ALL=C sort)
NPQ_LIBS=0
for f in "${NPQ_FILES[@]}"; do case "$f" in "$NPQ_TESTS/lib/"*) NPQ_LIBS=$((NPQ_LIBS + 1)) ;; esac; done
if [ "${#NPQ_FILES[@]}" -ge 100 ] && [ "$NPQ_LIBS" -ge 3 ]; then
  _flow_assert_pass "scanned ${#NPQ_FILES[@]} files, $NPQ_LIBS of them in tests/lib"
else
  _flow_assert_fail "scanned only ${#NPQ_FILES[@]} files ($NPQ_LIBS in tests/lib); expected at least 100 and 3"
fi
NPQ_HITS=$(_npq_scan "${NPQ_FILES[@]}")
if [ -z "$NPQ_HITS" ]; then
  _flow_assert_pass "no pipe into a quiet grep"
else
  _flow_assert_fail "pipes into a quiet grep (use grep without -q and >/dev/null, or a here-string):
$NPQ_HITS"
fi
