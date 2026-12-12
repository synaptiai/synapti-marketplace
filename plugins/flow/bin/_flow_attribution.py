"""[flow] The one rule for an attribution line in a commit message or a pull
request text: the factory's post-stage check and repair (_flow_factory_git),
the platform probe's P1 and the pr command's factory-mode pr.md writer
(bin/flow-attribution-lines.sh) all use this module, so they agree on every
line.

Lines: the text is split at every line end, on its raw bytes: CR LF, a lone
CR and a lone LF each end a line (split_lines). Nothing else ends one.

A line is an attribution line when, after it is normalised, it is one of:
- a trailer whose key is Co-Authored-By or Claude-Session, in any case, with
  an optional space before the colon;
- the Claude Code footer: an optional emoji, then "Generated with" followed
  by "[Claude Code]" or "Claude Code", such as
  "🤖 Generated with [Claude Code](<url>)";
- a line that is only a Claude Code session URL
  (https://claude.ai/code/session_<id>, optionally in angle brackets).
Normalising reads the line as markdown: it removes the zero-width characters
U+200B, U+200C, U+200D, U+2060 and the byte order mark U+FEFF; then takes off
leading block markers, one at a time and in any order, with the whitespace
around them: a quote ">", a bullet ("-", "+" or "*" and a space), an
ordered item ("N." or "N)" and a space) and a task box ("[ ]", "[x]" or
"[X]" and a space); then removes every emphasis character (* and _); then turns each run of whitespace into one space and trims the ends.
The session URL is matched before the emphasis characters go (its id holds
an underscore), on the line with only those characters at its ends taken
off. A line that only mentions these words after other text, such as
"fixtures regenerated with the claude stand-in" or a sentence that holds a
session URL, is not one; nor is a line that starts with a trailer key as a
code span (`Co-Authored-By:` names the key), or "Claude Code" followed by a
letter, digit, underscore or hyphen ("Claude Code-gen" is another word).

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
_BLOCK = re.compile(r"\s+|>|[-+*]\s|[0-9]{1,9}[.)]\s|\[[ xX]\]\s")
_INLINE = re.compile(r"[*_]")
_SPACES = re.compile(r"\s+")
_TRAILER = re.compile(r"(?:co-authored-by|claude-session) ?:", re.IGNORECASE)
_FOOTER = re.compile(r"(?:[^\w\s\x00-\x7f]{1,8} ?)?generated with (?:\[claude code\]|claude code(?![\w-]))", re.IGNORECASE)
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
    if _TRAILER.match(s) or _FOOTER.match(s):
        return True
    url = _SPACES.sub(" ", _blocks_off(line)).strip().strip("*_`").strip()
    return bool(_SESSION_URL.fullmatch(url))


def _judged(raw):
    return attribution_line(raw.decode("utf-8", "replace"))


def attribution_lines(data):
    """The attribution lines of data (bytes), as text, in order."""
    return [raw.decode("utf-8", "replace") for raw, _ in split_lines(data) if _judged(raw)]


def drop(data):
    """data (bytes) without its attribution lines, each removed with its line
    end; every other byte kept. When the last line is removed and it had no
    line end, the line end before it goes too, so no line end is added."""
    pairs = split_lines(data)
    kept = [(raw, end) for raw, end in pairs if not _judged(raw)]
    if kept and _judged(pairs[-1][0]) and not pairs[-1][1]:
        kept[-1] = (kept[-1][0], b"")
    return b"".join(raw + end for raw, end in kept)


def main(argv):
    if argv != ["--drop"]:
        sys.stderr.write("usage: flow-attribution-lines.sh --drop < text\n")
        return 2
    sys.stdout.buffer.write(drop(sys.stdin.buffer.read()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
