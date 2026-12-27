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
#   Q6 a quiet grep is missed when -q is not its first option (grep -E -q,
#      grep -e x -q, grep x --silent), when it is egrep or fgrep, when
#      `command ` or a NAME=value prefix stands before it, when the pipe is
#      |&, or when the pipe ends a line and the grep starts a later one
#      (after blank or comment lines too)
#   Q7 the second bar of || is read as a pipe, so a grep reading a file
#      after || is reported; or a here-string anywhere on the line hides a
#      pipe into a quiet grep that reads the pipe; or a -q inside a quoted
#      pattern, the value of -e, or a word after -- is read as grep's -q
#   Q8 a pipe inside a quoted command substitution ("$(x | grep -q y)") is
#      not read, or a # inside a word ($#, ${#a[@]}) is read as a comment
#      and hides the rest of the line
#
# This file is not scanned: the lines it plants for Q1 are offenders by
# design.
#
# What this does NOT claim: a grep -q reached through a variable or a
# function (`G="grep -q"; x | $G y`) is not found.

NPQ_TESTS="$REPO_ROOT/plugins/flow/tests"

# The scan reads each file as shell words, one line at a time, with the
# shell's operators as words of their own (so || and |& are not |), quotes
# taken off, a command substitution ($(...) or `...`, quoted or not) read as
# its own words, and a # only at the start of a word taken as a comment. A
# line ending in \ goes on in the next, and a line ending in | or |& goes
# on in the next line that is neither blank nor a comment. Every
# command after a | or |& is read: past `command ` and NAME=value words, a
# grep, egrep or fgrep (by any path) is quiet when -q, --quiet or --silent
# stands among its words before --, or a cluster such as -sq holds q before
# a letter that takes a value (-e, -f, -m, -A, -B, -C, -d, -D); the word
# after such a letter, or after an option such as --regexp, is a value, not
# an option. A here-string (<<<) among the grep's own words means it does
# not read the pipe. Each offender is printed as file:line:text, at
# the line its grep is on; a file the scan cannot read is printed as an
# offender, so it cannot pass unread.
IFS= read -r -d '' NPQ_PY <<'PY' || true
import re, sys

GREPS = {"grep", "egrep", "fgrep"}
TAKES = set("efmABCdD")
LONG_TAKES = {"--regexp", "--file", "--max-count", "--after-context", "--before-context", "--context",
              "--label", "--devices", "--directories", "--binary-files", "--include", "--exclude",
              "--exclude-dir", "--exclude-from"}
ENDS = {"|", "||", "|&", "&&", ";", "&", ";;", "(", ")", "{", "}"}
REDIRECT = re.compile(r"^\d*[<>]")
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
TRAILING = re.compile(r"[|\\][ \t]*$")
OPS = ("<<<", "||", "|&", "&&", ";;", "<<", ">>", "&>", ">&", "<&", "|", ";", "&", "(", ")", "<", ">")


def tokens(text):
    """The shell words and operators of one line. Quotes are taken off a
    word; a command substitution, $(...) or `...`, unquoted or inside
    double quotes, gives its own words between ( and ); a # that starts a
    word ends the line."""
    out, word, i, n = [], None, 0, len(text)
    stack = []  # '"' inside double quotes, ")" inside $(...), "`" inside `...`

    def flush():
        nonlocal word
        if word is not None:
            out.append(word)
            word = None

    while i < n:
        c = text[i]
        if stack and stack[-1] == '"':
            if c == '"':
                stack.pop()
            elif c == "\\" and i + 1 < n:
                word = (word or "") + text[i + 1]
                i += 1
            elif text.startswith("$(", i) and not text.startswith("$((", i):
                flush()
                out.append("(")
                stack.append(")")
                i += 1
            elif c == "`":
                flush()
                out.append("(")
                stack.append("`")
            else:
                word = (word or "") + c
            i += 1
            continue
        if c.isspace():
            flush()
        elif c == "#" and word is None:
            break
        elif c == "'":
            j = text.find("'", i + 1)
            j = n if j < 0 else j
            word = (word or "") + text[i + 1:j]
            i = j
        elif c == '"':
            word = word or ""
            stack.append('"')
        elif c == "\\" and i + 1 < n:
            word = (word or "") + text[i + 1]
            i += 1
        elif text.startswith("$(", i) and not text.startswith("$((", i):
            flush()
            out.append("(")
            stack.append(")")
            i += 1
        elif c == "`":
            flush()
            if stack and stack[-1] == "`":
                stack.pop()
                out.append(")")
            else:
                out.append("(")
                stack.append("`")
        elif c == ")" and stack and stack[-1] == ")":
            flush()
            out.append(")")
            stack.pop()
        elif c in "|&;<>()":
            flush()
            op = next(o for o in OPS if text.startswith(o, i))
            out.append(op)
            i += len(op) - 1
        else:
            word = (word or "") + c
        i += 1
    flush()
    return out


def quiet(words):
    """True when the words of one command, past a pipe, run a quiet grep
    that reads the pipe."""
    i = 0
    while i < len(words) and (words[i] == "command" or ASSIGN.match(words[i])):
        i += 1
    if i >= len(words) or words[i].rsplit("/", 1)[-1] not in GREPS:
        return False
    found = here = False
    options = True
    k = i + 1
    while k < len(words):
        w = words[k]
        if w == "<<<":
            here = True
            k += 2
            continue
        if REDIRECT.match(w) or w in ("<", ">", ">>", "<<", ">&", "<&", "&>"):
            k += 2 if w.rstrip("0123456789") in ("<", ">", ">>", "<<", ">&", "<&", "&>", ">|") else 1
            continue
        if options and w == "--":
            options = False
        elif options and w.startswith("--"):
            if w in ("--quiet", "--silent"):
                found = True
            elif w in LONG_TAKES:
                k += 1
        elif options and w.startswith("-") and len(w) > 1:
            for j, c in enumerate(w[1:], 1):
                if c == "q":
                    found = True
                if c in TAKES:
                    if j == len(w) - 1:
                        k += 1
                    break
        k += 1
    return found and not here


def scan(path):
    out = []
    with open(path, encoding="utf-8", errors="replace") as fh:
        lines = fh.read().split("\n")
    pending = []  # (line number, token) of a command a | or \\ carries on
    for n, text in enumerate(lines, 1):
        body = text.strip()
        if pending and pending[-1][1] in ("|", "|&") and (not body or body.startswith("#")):
            continue
        if not pending and (not body or body.startswith("#")
                            or ("grep" not in body and not TRAILING.search(body))):
            continue
        cont = body.endswith("\\") and not body.endswith("\\\\")
        toks = tokens(body[:-1] if cont else body)
        pending += [(n, t) for t in toks]
        if cont or (pending and pending[-1][1] in ("|", "|&")):
            continue
        cmd, i = pending, 0
        pending = []
        while i < len(cmd):
            if cmd[i][1] in ("|", "|&"):
                j = i + 1
                while j < len(cmd) and cmd[j][1] not in ENDS:
                    j += 1
                if j > i + 1 and quiet([t for _, t in cmd[i + 1:j]]):
                    at = cmd[i + 1][0]
                    out.append(f"{path}:{at}:{lines[at - 1]}")
                i = j
                continue
            i += 1
    return out


for p in sys.argv[1:]:
    try:
        for line in scan(p):
            print(line)
    except Exception as e:  # a file the scan cannot read is not a pass
        print(f"{p}:0:the scan cannot read this file: {type(e).__name__}: {e}")
PY

# _npq_scan <file>... — prints file:line:text of every offending line.
_npq_scan() {
  python3 -I -c "$NPQ_PY" "$@"
  return 0
}

NPQ_TMP=$(mktemp -d "${TMPDIR:-/tmp}/flow-npq.XXXXXX") || { _flow_assert_fail "mktemp -d failed"; return 0; }
trap 'command rm -rf "$NPQ_TMP"' EXIT

_flow_test_begin "the scan reports each pipe into a quiet grep (Q1, Q2, Q6)"
cat > "$NPQ_TMP/bad.sh" <<'EOF'
printf '%s\n' "$a" | grep -q x && echo yes
printf '%s\n' "$a" | grep -Fq x && echo yes
printf '%s\n' "$a" | grep --quiet x && echo yes
printf '%s\n' "$a" | grep --silent x && echo yes
printf '%s\n' "$a" | /usr/bin/grep -qxF x && echo yes
printf '%s\n' "$a" | grep -F y | grep -qi x && echo yes
printf '%s\n' "$a" \
  | grep -qF x && echo yes
printf '%s\n' "$a" | grep -E -q x && echo yes
printf '%s\n' "$a" | grep -i --quiet x && echo yes
printf '%s\n' "$a" |
  grep -q x && echo yes
printf '%s\n' "$a" | egrep -q x && echo yes
printf '%s\n' "$a" | fgrep -q x && echo yes
printf '%s\n' "$a" | command grep -q x && echo yes
grep x <<< "$v" | grep -q y && echo yes
printf '%s\n' "$a" | LC_ALL=C grep -q x && echo yes
printf '%s\n' "$a" | grep -e x -q && echo yes
printf '%s\n' "$a" | grep -sq x && echo yes
printf '%s\n' "$a" |& grep -q x && echo yes
printf '%s\n' "$a" |

  # a comment between the pipe and the grep
  grep -q x && echo yes
printf '%s\n' "$a" | grep x --silent && echo yes
x="$(printf '%s\n' "$a" | grep -q y && echo yes)"
[ $# -gt 0 ] && printf '%s\n' "$1" | grep -q y
n=${#a[@]}; printf '%s\n' "$a" | grep -q y
EOF
# Each offender is reported at the line its grep is on.
NPQ_BAD=$(_npq_scan "$NPQ_TMP/bad.sh" | cut -d: -f2 | tr '\n' ' ')
NPQ_WANT="1 2 3 4 5 6 8 9 10 12 13 14 15 16 17 18 19 20 24 25 26 27 28 "
if [ "$NPQ_BAD" = "$NPQ_WANT" ]; then
  _flow_assert_pass "lines $NPQ_WANT reported"
else
  _flow_assert_fail "expected lines $NPQ_WANT reported, got '$NPQ_BAD'"
fi

_flow_test_begin "the scan reports no safe form (Q3, Q7)"
cat > "$NPQ_TMP/good.sh" <<'EOF'
# printf x | grep -q y is described in a comment
  # an indented comment: x | grep -q y
grep -q x <<< "$a" && echo yes
grep -q x "$file" && echo yes
printf '%s\n' "$a" | grep -F x >/dev/null && echo yes
printf '%s\n' "$a" | grep -c x
printf '%s\n' "$a" | grep -e -quiet-word
false || grep -q x "$f" && echo yes
printf '%s\n' "$a" | grep -m1 x >/dev/null && echo yes
printf '%s\n' "$a" | grep -l x >/dev/null && echo yes
printf '%s\n' "$a" | grep -e -q >/dev/null && echo yes
printf '%s\n' "$a" | grep -eq >/dev/null && echo yes
printf '%s\n' "$a" | grep 'a -q b' >/dev/null && echo yes
printf '%s\n' "$a" | grep -- -q >/dev/null && echo yes
printf '%s\n' "$a" | grep -q x <<< "$b" && echo yes
x=1 # a trailing comment: x | grep -q y
echo "a | grep -q b"
printf '%s\n' "$a" |
  while read -r l; do grep -q x "$l"; done
x="$(grep -q y "$f")"
echo '$(x | grep -q y)'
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
