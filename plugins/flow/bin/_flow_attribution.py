"""[flow] The one rule for an attribution line in a commit message or a pull
request text: the factory's post-stage check (_flow_factory_git), the
platform probe's P1 and the pr command's factory-mode pr.md writer
(bin/flow-attribution-lines.sh) all use attribution_line, so they agree on
every line.

A line is an attribution line when, after it is normalised, it is one of:
- a trailer whose key is Co-Authored-By or Claude-Session, in any case, with
  optional whitespace and optional bold or italic markers (* or _, at most
  two) before the colon;
- the Claude Code footer: an optional emoji, then "Generated with" followed
  by "[Claude Code]" or "Claude Code", such as
  "🤖 Generated with [Claude Code](<url>)";
- a line that is only a Claude Code session URL
  (https://claude.ai/code/session_<id>, optionally in angle brackets).
Normalising removes the zero-width characters U+200B, U+200C, U+200D, U+2060
and the byte order mark U+FEFF, then leading whitespace (Unicode whitespace
included) and leading markdown list, quote and bold markers ("- ", "* ", ">",
"**") in any order and number, then turns each run of whitespace into one
space. A line that only mentions these words after other text, such as
"fixtures regenerated with the claude stand-in" or a sentence that holds a
session URL, is not one.

Run as a script with --drop, it copies standard input to standard output
without its attribution lines (bytes that are not UTF-8 are judged as U+FFFD
and copied as they are).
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
_LEAD = re.compile(r"(?:\s+|[-*]\s|>|\*\*)")
_SPACES = re.compile(r"\s+")
_TRAILER = re.compile(r"(?:co-authored-by|claude-session) ?[*_]{0,2} ?:", re.IGNORECASE)
_FOOTER = re.compile(r"(?:[^\w\s\x00-\x7f]{1,8} ?)?generated with (?:\[claude code\]|claude code\b)", re.IGNORECASE)
_SESSION_URL = re.compile(r"<?https://claude\.ai/code/session_[^\s<>]*>? ?", re.IGNORECASE)


def normalise(line):
    """The line as attribution_line judges it (see the module doc)."""
    s = _HIDDEN.sub("", line)
    while True:
        m = _LEAD.match(s)
        if not m or not m.group(0):
            break
        s = s[m.end():]
    return _SPACES.sub(" ", s)


def attribution_line(line):
    """Whether one line (text, no line end) is an attribution line."""
    s = normalise(line)
    return bool(_TRAILER.match(s) or _FOOTER.match(s) or _SESSION_URL.fullmatch(s))


def drop(data):
    """data (bytes) without its attribution lines; every other byte kept."""
    out = []
    for raw in data.split(b"\n"):
        if not attribution_line(raw.rstrip(b"\r").decode("utf-8", "replace")):
            out.append(raw)
    return b"\n".join(out)


def main(argv):
    if argv != ["--drop"]:
        sys.stderr.write("usage: flow-attribution-lines.sh --drop < text\n")
        return 2
    sys.stdout.buffer.write(drop(sys.stdin.buffer.read()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
