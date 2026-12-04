# shellcheck shell=bash
# FLOW_TEST_SHARD=K/N makes run.sh run one of N parts of its file list: the
# files whose 0-based position i has i mod N = K-1. CI runs the macOS suite
# in such parts, and the Linux suite in parts with FLOW_TEST_OWN_PARTS=1
# (below), so that each finishes well inside its time limit.
#
# run.sh is started on fixture test files in a scratch directory, never on
# the real suite. The checks: every file runs in exactly one part, the parts
# of a list given as arguments are taken from that list, the suites never see
# the variable, and a malformed value runs nothing and exits 2. Each run's
# output is kept under FLOW_E2E_ARTIFACT_DIR when that is set.
#
# FLOW_TEST_OWN_PARTS=1, read only with FLOW_TEST_SHARD=K/N, gives each file
# with a line that is exactly the own-part marker a part of its own: the M
# marked files, in list order, run one per part in parts 1 to M, and the other
# files run in parts M+1 to N by position i of that remainder, i mod (N-M).
# CI's Linux rows set it; the macOS rows do not, and there the marker changes
# nothing. The marker is written into the fixtures from a variable, so no line
# of this file is the marker itself.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null; } || {
  printf '%s\n' "run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}

RS_TMP=$(mktemp -d "${TMPDIR:-/tmp}/flow-run-shard.XXXXXX") || { _flow_assert_fail "mktemp -d failed"; return 0; }
# Removed also when a cancelled job stops this file part-way.
trap 'rm -rf "$RS_TMP"' EXIT
RS_RUN="$REPO_ROOT/plugins/flow/tests/run.sh"
RS_ART=""
if [ -n "${FLOW_E2E_ARTIFACT_DIR:-}" ]; then
  RS_ART="$FLOW_E2E_ARTIFACT_DIR/run-shard"
  mkdir -p "$RS_ART" || RS_ART=""
fi

RS_MARK='# flow-test: own-part'
RS_ALONE='# flow-test: alone'
# _rs_fixture <file> [first line] — a fixture that passes one assertion and
# prints what it saw of the two variables.
_rs_fixture() {
  {
    [ $# -lt 2 ] || printf '%s\n' "$2"
    printf '%s\n' \
      "assert_equal 1 1 \"fixture ${1##*/}\"" \
      "printf 'SHARD_SEEN=%s\n' \"\${FLOW_TEST_SHARD-unset}\"" \
      "printf 'OWN_SEEN=%s\n' \"\${FLOW_TEST_OWN_PARTS-unset}\""
  } > "$1"
}
for _rs_n in a b d e g; do
  _rs_fixture "$RS_TMP/$_rs_n.test.sh"
done
# c and f carry the marker; with FLOW_TEST_OWN_PARTS unset it changes nothing.
_rs_fixture "$RS_TMP/c.test.sh" "$RS_MARK"
_rs_fixture "$RS_TMP/f.test.sh" "$RS_MARK"

# _rs_run <case name> <shard value | -unset> <file>... — runs run.sh on the
# fixture files; sets RS_OUT, RS_RC and RS_RAN (the files it started, in
# order, separated by spaces).
_rs_run() {
  local name=$1 shard=$2
  shift 2
  if [ "$shard" = -unset ]; then
    RS_OUT=$(unset FLOW_TEST_SHARD; "$RS_RUN" "$@" 2>&1)
  else
    RS_OUT=$(FLOW_TEST_SHARD=$shard "$RS_RUN" "$@" 2>&1)
  fi
  RS_RC=$?
  RS_RAN=$(printf '%s\n' "$RS_OUT" | sed -n 's/^=== \(.*\)\.test\.sh ===$/\1/p' | tr '\n' ' ')
  RS_RAN=${RS_RAN% }
  [ -z "$RS_ART" ] || printf 'FLOW_TEST_SHARD=%s\nexit=%s\n%s\n' "$shard" "$RS_RC" "$RS_OUT" > "$RS_ART/$name.txt"
}

RS_ALL=("$RS_TMP"/a.test.sh "$RS_TMP"/b.test.sh "$RS_TMP"/c.test.sh "$RS_TMP"/d.test.sh "$RS_TMP"/e.test.sh)

# Position 0 (a) goes to part 1; an off-by-one drops a file or empties a part.
_rs_run two-of-1 1/2 "${RS_ALL[@]}"
assert_equal "a c e" "$RS_RAN" "1/2 of a..e runs a, c and e"
assert_equal 0 "$RS_RC" "1/2 exits 0"
assert_contains "run.sh: shard 1/2 runs 3 of 5 files" "$RS_OUT" "1/2 says how many files it runs"
_rs_run two-of-2 2/2 "${RS_ALL[@]}"
assert_equal "b d" "$RS_RAN" "2/2 of a..e runs b and d"
assert_equal 0 "$RS_RC" "2/2 exits 0"
assert_contains "run.sh: shard 2/2 runs 2 of 5 files" "$RS_OUT" "2/2 says how many files it runs"

# Every file in exactly one of four parts, including a part of one file.
_rs_seen=""
for _rs_k in 1 2 3 4; do
  _rs_run "four-of-$_rs_k" "$_rs_k/4" "${RS_ALL[@]}"
  assert_equal 0 "$RS_RC" "$_rs_k/4 exits 0"
  _rs_seen="$_rs_seen $RS_RAN"
done
assert_equal "a b c d e" "$(printf '%s\n' $_rs_seen | sort | tr '\n' ' ' | sed 's/ $//')" "the four parts together run each file once"

# 1/1 is the whole list.
_rs_run one-of-1 1/1 "${RS_ALL[@]}"
assert_equal "a b c d e" "$RS_RAN" "1/1 runs every file"
assert_equal 0 "$RS_RC" "1/1 exits 0"

# A part of a list given as arguments comes from that list, not the glob.
_rs_run args 1/3 "$RS_TMP/b.test.sh" "$RS_TMP/d.test.sh" "$RS_TMP/e.test.sh"
assert_equal "b" "$RS_RAN" "1/3 of b, d, e runs b only"
assert_equal 0 "$RS_RC" "1/3 of three arguments exits 0"
assert_contains "run.sh: shard 1/3 runs 1 of 3 files" "$RS_OUT" "1/3 of three arguments says 1 of 3"

# The suites never see the variable.
_rs_run inherit 1/2 "${RS_ALL[@]}"
assert_equal 0 "$RS_RC" "the inheritance run exits 0"
assert_contains "SHARD_SEEN=unset" "$RS_OUT" "a suite run in a part sees FLOW_TEST_SHARD unset"
assert_not_contains "SHARD_SEEN=1/2" "$RS_OUT" "a suite run in a part does not see 1/2"

# Unset: every file, and no shard line.
_rs_run unset -unset "${RS_ALL[@]}"
assert_equal "a b c d e" "$RS_RAN" "without FLOW_TEST_SHARD every file runs"
assert_equal 0 "$RS_RC" "without FLOW_TEST_SHARD the run exits 0"
assert_not_contains "run.sh: shard" "$RS_OUT" "without FLOW_TEST_SHARD no shard line is printed"

# A malformed value runs nothing and is a runner error.
_rs_i=0
for _rs_bad in 0/4 5/4 1/0 a/b 1/4x 1 /4 1/ 01/4 1/04 "" " 1/4" 1//4 1/4/4 99999/99999; do
  _rs_i=$((_rs_i + 1))
  _rs_run "bad-$_rs_i" "$_rs_bad" "${RS_ALL[@]}"
  assert_equal 2 "$RS_RC" "FLOW_TEST_SHARD='$_rs_bad' exits 2"
  assert_equal "" "$RS_RAN" "FLOW_TEST_SHARD='$_rs_bad' runs no file"
  assert_contains "run.sh: FLOW_TEST_SHARD must be K/N" "$RS_OUT" "FLOW_TEST_SHARD='$_rs_bad' says the value is malformed"
done

# More parts than files: a part with no file is an error, not a pass.
_rs_run six-of-6 6/6 "${RS_ALL[@]}"
assert_equal 2 "$RS_RC" "6/6 of five files exits 2"
assert_equal "" "$RS_RAN" "6/6 of five files runs no file"
assert_contains "selects no file" "$RS_OUT" "6/6 of five files says it selects no file"

# --- FLOW_TEST_OWN_PARTS ---------------------------------------------------

# _rs_orun <case name> <own-parts value | -unset> <shard value | -unset>
# <file>... — as _rs_run, with FLOW_TEST_OWN_PARTS set (an empty value is a
# value) or unset.
_rs_orun() {
  local name=$1 own=$2 shard=$3
  shift 3
  RS_OUT=$(
    if [ "$own" = -unset ]; then unset FLOW_TEST_OWN_PARTS; else export FLOW_TEST_OWN_PARTS="$own"; fi
    if [ "$shard" = -unset ]; then unset FLOW_TEST_SHARD; else export FLOW_TEST_SHARD="$shard"; fi
    "$RS_RUN" "$@" 2>&1
  )
  RS_RC=$?
  RS_RAN=$(printf '%s\n' "$RS_OUT" | sed -n 's/^=== \(.*\)\.test\.sh ===$/\1/p' | tr '\n' ' ')
  RS_RAN=${RS_RAN% }
  [ -z "$RS_ART" ] || printf 'FLOW_TEST_OWN_PARTS=%s\nFLOW_TEST_SHARD=%s\nexit=%s\n%s\n' "$own" "$shard" "$RS_RC" "$RS_OUT" > "$RS_ART/$name.txt"
}

RS_SEVEN=("$RS_TMP"/a.test.sh "$RS_TMP"/b.test.sh "$RS_TMP"/c.test.sh "$RS_TMP"/d.test.sh "$RS_TMP"/e.test.sh "$RS_TMP"/f.test.sh "$RS_TMP"/g.test.sh)

# RS-O1, RS-O2: c and f marked among a..g, four parts. M=2, so the others
# (a b d e g) split over 4-2=2 parts: positions 0, 2, 4 (a d g) in part 3,
# positions 1, 3 (b e) in part 4. Every file once; c and f only in their own.
_rs_seen=""
_rs_k=0
for _rs_want in "c" "f" "a d g" "b e"; do
  _rs_k=$((_rs_k + 1))
  _rs_orun "own-four-of-$_rs_k" 1 "$_rs_k/4" "${RS_SEVEN[@]}"
  assert_equal "$_rs_want" "$RS_RAN" "own parts: $_rs_k/4 of a..g with c and f marked runs $_rs_want"
  assert_equal 0 "$RS_RC" "own parts: $_rs_k/4 exits 0"
  assert_not_contains "OWN_SEEN=1" "$RS_OUT" "own parts: no suite in $_rs_k/4 sees FLOW_TEST_OWN_PARTS"
  _rs_seen="$_rs_seen $RS_RAN"
  case $_rs_k in
    1) assert_contains "run.sh: shard 1/4 runs the own part of c.test.sh" "$RS_OUT" "own parts: 1/4 names c's own part" ;;
    2) assert_contains "run.sh: shard 2/4 runs the own part of f.test.sh" "$RS_OUT" "own parts: 2/4 names f's own part" ;;
    *) assert_not_contains "runs the own part" "$RS_OUT" "own parts: $_rs_k/4 is a shared part" ;;
  esac
done
assert_equal "a b c d e f g" "$(printf '%s\n' $_rs_seen | sort | tr '\n' ' ' | sed 's/ $//')" "own parts: the four parts together run each of a..g once"
assert_contains "OWN_SEEN=unset" "$RS_OUT" "own parts: a suite sees FLOW_TEST_OWN_PARTS unset"

# RS-O3, the macOS case: unset, the marker changes nothing (i mod 4).
_rs_k=0
for _rs_want in "a e" "b f" "c g" "d"; do
  _rs_k=$((_rs_k + 1))
  _rs_orun "unmarked-four-of-$_rs_k" -unset "$_rs_k/4" "${RS_SEVEN[@]}"
  assert_equal "$_rs_want" "$RS_RAN" "without FLOW_TEST_OWN_PARTS $_rs_k/4 of a..g runs $_rs_want"
  assert_equal 0 "$RS_RC" "without FLOW_TEST_OWN_PARTS $_rs_k/4 exits 0"
  assert_not_contains "runs the own part" "$RS_OUT" "without FLOW_TEST_OWN_PARTS $_rs_k/4 names no own part"
done

# RS-O4: more marked files than parts leave the others no part. c, e and f
# marked (M=3) with a b d g unmarked: 3/3 (M = N, others left) and 1/2
# (M > N) exit 2 and run nothing.
RS_M3="$RS_TMP/m3"
mkdir -p "$RS_M3"
for _rs_n in a b d g; do _rs_fixture "$RS_M3/$_rs_n.test.sh"; done
for _rs_n in c e f; do _rs_fixture "$RS_M3/$_rs_n.test.sh" "$RS_MARK"; done
RS_M3_ALL=("$RS_M3"/a.test.sh "$RS_M3"/b.test.sh "$RS_M3"/c.test.sh "$RS_M3"/d.test.sh "$RS_M3"/e.test.sh "$RS_M3"/f.test.sh "$RS_M3"/g.test.sh)
for _rs_s in 3/3 1/2; do
  _rs_orun "too-many-${_rs_s%/*}-of-${_rs_s#*/}" 1 "$_rs_s" "${RS_M3_ALL[@]}"
  assert_equal 2 "$RS_RC" "three marked files with $_rs_s exit 2"
  assert_equal "" "$RS_RAN" "three marked files with $_rs_s run no file"
  assert_contains "run.sh: FLOW_TEST_SHARD=$_rs_s leaves no part for the 4 files not marked own-part" "$RS_OUT" "three marked files with $_rs_s say the others have no part"
done
# M = N with nothing else left is fine: c and f alone, two parts.
_rs_orun own-only-1-of-2 1 1/2 "$RS_TMP/c.test.sh" "$RS_TMP/f.test.sh"
assert_equal "c" "$RS_RAN" "c and f alone, 1/2 runs c"
assert_equal 0 "$RS_RC" "c and f alone, 1/2 exits 0"
_rs_orun own-only-2-of-2 1 2/2 "$RS_TMP/c.test.sh" "$RS_TMP/f.test.sh"
assert_equal "f" "$RS_RAN" "c and f alone, 2/2 runs f"
assert_equal 0 "$RS_RC" "c and f alone, 2/2 exits 0"

# RS-O5: only a whole line that is the marker counts.
_rs_fixture "$RS_TMP/h.test.sh" "  $RS_MARK"
_rs_fixture "$RS_TMP/i.test.sh" "$RS_MARK-x"
_rs_fixture "$RS_TMP/j.test.sh" "echo \"$RS_MARK\" >/dev/null"
_rs_orun near-1-of-2 1 1/2 "$RS_TMP/a.test.sh" "$RS_TMP/h.test.sh" "$RS_TMP/i.test.sh" "$RS_TMP/j.test.sh"
assert_equal "a i" "$RS_RAN" "lines that only look like the marker mark nothing: 1/2 of a h i j runs a and i"
assert_equal 0 "$RS_RC" "lines that only look like the marker: 1/2 exits 0"
_rs_orun near-2-of-2 1 2/2 "$RS_TMP/a.test.sh" "$RS_TMP/h.test.sh" "$RS_TMP/i.test.sh" "$RS_TMP/j.test.sh"
assert_equal "h j" "$RS_RAN" "lines that only look like the marker: 2/2 of a h i j runs h and j"
assert_equal 0 "$RS_RC" "lines that only look like the marker: 2/2 exits 0"

# RS-O6: a file may carry both the alone line and the marker.
_rs_fixture "$RS_TMP/k.test.sh" "$RS_ALONE
$RS_MARK"
_rs_orun both-1-of-2 1 1/2 "$RS_TMP/a.test.sh" "$RS_TMP/k.test.sh" "$RS_TMP/b.test.sh"
assert_equal "k" "$RS_RAN" "a file marked alone and own-part, 1/2 of a k b runs k"
assert_equal 0 "$RS_RC" "a file marked alone and own-part, 1/2 exits 0"
assert_contains "TOTAL pass=1 fail=0" "$RS_OUT" "a file marked alone and own-part passes in its own part"
_rs_orun both-2-of-2 1 2/2 "$RS_TMP/a.test.sh" "$RS_TMP/k.test.sh" "$RS_TMP/b.test.sh"
assert_equal "a b" "$RS_RAN" "a file marked alone and own-part, 2/2 of a k b runs a and b"
assert_equal 0 "$RS_RC" "a file marked alone and own-part, 2/2 exits 0"

# RS-O7: any value but 1 runs nothing.
_rs_i=0
for _rs_bad in "" yes 0 " 1" 11; do
  _rs_i=$((_rs_i + 1))
  _rs_orun "own-bad-$_rs_i" "$_rs_bad" 1/4 "${RS_SEVEN[@]}"
  assert_equal 2 "$RS_RC" "FLOW_TEST_OWN_PARTS='$_rs_bad' exits 2"
  assert_equal "" "$RS_RAN" "FLOW_TEST_OWN_PARTS='$_rs_bad' runs no file"
  assert_contains "run.sh: FLOW_TEST_OWN_PARTS must be 1 or unset, got '$_rs_bad'" "$RS_OUT" "FLOW_TEST_OWN_PARTS='$_rs_bad' says the value is wrong"
done

# RS-O8: without FLOW_TEST_SHARD the variable changes nothing, and no suite
# sees it.
_rs_orun own-no-shard 1 -unset "${RS_SEVEN[@]}"
assert_equal "a b c d e f g" "$RS_RAN" "FLOW_TEST_OWN_PARTS=1 without FLOW_TEST_SHARD runs every file"
assert_equal 0 "$RS_RC" "FLOW_TEST_OWN_PARTS=1 without FLOW_TEST_SHARD exits 0"
assert_not_contains "run.sh: shard" "$RS_OUT" "FLOW_TEST_OWN_PARTS=1 without FLOW_TEST_SHARD prints no shard line"
assert_not_contains "OWN_SEEN=1" "$RS_OUT" "without FLOW_TEST_SHARD no suite sees FLOW_TEST_OWN_PARTS"

rm -rf "$RS_TMP"
