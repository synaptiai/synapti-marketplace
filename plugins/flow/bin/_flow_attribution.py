"""[flow] The one rule for an attribution line in a commit message or a pull
request text: the factory's post-stage check (_flow_factory_git), the
platform probe's P1 and the pr command's factory-mode pr.md writer
(bin/flow-attribution-lines.sh) all use this module, so they agree on every
line.

Lines: the text is split at every line end, on its raw bytes: CR LF, a lone
CR and a lone LF each end a line (split_lines). Nothing else ends one.

A line is an attribution line when, after it is normalised, it is one of:
- a Co-Authored-By trailer (the key in any case, with an optional space
  before the colon) whose value names Claude (the word claude, in any case,
  as a whole word) or holds an e-mail address whose domain is anthropic.com
  or a subdomain of it, such as
  "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>";
- a Claude-Session trailer (the key in any case, with an optional space
  before the colon), whatever its value;
- the Claude Code footer as the whole line: an optional emoji, then
  "Generated with" followed by "[Claude Code]" (with or without a link
  after it) or "Claude Code", and nothing after that, such as
  "🤖 Generated with [Claude Code](<url>)";
- a line that is only a Claude Code session URL
  (https://claude.ai/code/session_<id>, optionally in angle brackets).
Normalising reads the line as markdown: it removes the zero-width characters
U+200B, U+200C, U+200D, U+2060 and the byte order mark U+FEFF; then takes off
leading block markers, one at a time and in any order, with the whitespace
around them: a quote ">", a bullet ("-", "+" or "*" and a space), an
ordered item ("N." or "N)" and a space) and a task box ("[ ]", "[x]" or
"[X]" and a space); then removes every emphasis character (* and _); then
turns each run of whitespace into one space and trims the ends.
The session URL is matched before the emphasis characters go (its id holds
an underscore), on the line with only those characters at its ends taken
off.
These are not attribution lines: a human trailer such as
"Co-authored-by: Jane Doe <jane@example.com>"; a sentence that starts with
the key, such as "Co-Authored-By: trailers are rejected by the check"; a
footer with more text after it, such as "Generated with Claude Code, then
edited by hand."; a line that only mentions these words after other text,
such as "fixtures regenerated with the claude stand-in", or a sentence that
holds a session URL; a line that starts with a trailer key as a code span
(`Co-Authored-By:` names the key).

Run as a script with --check, it reads standard input and prints each of
its attribution lines, one per line (bytes that are not UTF-8 are judged
and printed as U+FFFD). Exit: 0 no attribution line, 1 one or more, 2 usage
error.
"""

# The guard below must stay verbatim (tests/syspath-guard.test.sh matches it)
# and must run before the other imports, so ruff's rules on one import per
# line and imports at the top do not apply to this file.
# ruff: noqa: E401, E402
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]

import re

_HIDDEN = re.compile("[​‌‍⁠﻿]")
_BLOCK = re.compile(r"\s+|>|[-+*]\s|[0-9]{1,9}[.)]\s|\[[ xX]\]\s")
_INLINE = re.compile(r"[*_]")
_SPACES = re.compile(r"\s+")
_CO_AUTHOR = re.compile(r"co-authored-by ?:(.*)", re.IGNORECASE)
_SESSION_KEY = re.compile(r"claude-session ?:", re.IGNORECASE)
# The value of a Co-Authored-By trailer names Claude: the word claude, or an
# address at anthropic.com or a subdomain of it (the domain ends there: no
# letter, digit, hyphen or further label after it).
_CLAUDE_WORD = re.compile(r"\bclaude\b", re.IGNORECASE)
_ANTHROPIC_ADDRESS = re.compile(r"@(?:[a-z0-9-]+\.)*anthropic\.com(?![a-z0-9-]|\.[a-z0-9-])", re.IGNORECASE)
_FOOTER = re.compile(r"(?:[^\w\s\x00-\x7f]{1,8} ?)?generated with "
                     r"(?:\[claude code\](?:\([^()\s]*\))?|claude code)", re.IGNORECASE)
_SESSION_URL = re.compile(r"<?https://claude\.ai/code/session_[^\s<>]*>?", re.IGNORECASE)
_EOL = re.compile(rb"\r\n|\r|\n")


def split_lines(data):
    """data (bytes) as [(line, line end), ...]: every line end is CR LF, a
    lone CR or a lone LF; the last pair has the end b"" (its line is b"" when
    data ends with a line end). Joining the pairs gives data back."""
    out, pos = [], 0
    for m in _EOL.finditer(data):
        out.append((data[pos:m.start()], m.group(0)))
        pos = m.end()
    out.append((data[pos:], b""))
    return out


def _blocks_off(line):
    s = _HIDDEN.sub("", line)
    while True:
        m = _BLOCK.match(s)
        if not m or not m.group(0):
            return s
        s = s[m.end():]


def normalise(line):
    """The line as attribution_line judges a trailer or footer (see the
    module doc)."""
    return _SPACES.sub(" ", _INLINE.sub("", _blocks_off(line))).strip()


def attribution_line(line):
    """Whether one line (text, no line end) is an attribution line."""
    s = normalise(line)
    m = _CO_AUTHOR.match(s)
    if m and (_CLAUDE_WORD.search(m.group(1)) or _ANTHROPIC_ADDRESS.search(m.group(1))):
        return True
    if _SESSION_KEY.match(s) or _FOOTER.fullmatch(s):
        return True
    url = _SPACES.sub(" ", _blocks_off(line)).strip().strip("*_`").strip()
    return bool(_SESSION_URL.fullmatch(url))


def attribution_lines(data):
    """The attribution lines of data (bytes), as text, in order."""
    out = []
    for raw, _ in split_lines(data):
        text = raw.decode("utf-8", "replace")
        if attribution_line(text):
            out.append(text)
    return out


def main(argv):
    if argv != ["--check"]:
        sys.stderr.write("usage: flow-attribution-lines.sh --check < text\n")
        return 2
    found = attribution_lines(sys.stdin.buffer.read())
    for line in found:
        sys.stdout.buffer.write((line + "\n").encode("utf-8"))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
