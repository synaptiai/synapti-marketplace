"""[flow] The one rule for an attribution line in a commit message or a pull
request text: the factory's post-stage check (_flow_factory_git), the
platform probe's P1 and the pr command's factory-mode pr.md writer
(bin/flow-attribution-lines.sh) all use this module, so they agree on every
line.

Lines: the text is split at every line end, on its raw bytes: CR LF, a lone
CR and a lone LF each end a line (split_lines). Nothing else ends one.

A line is an attribution line when, after it is normalised, it is one of:
- a Co-Authored-By trailer (the key in any case, with an optional space
  before the colon) in the trailer shape, a name and then an e-mail address
  in angle brackets ("<local@domain>") with nothing after it, whose name
  holds the word Claude (in any case, as a whole word) or whose address's
  domain is anthropic.com or a subdomain of it, such as
  "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>". A person
  whose name in the trailer holds the word Claude is counted too;
- a Claude-Session trailer (the key in any case, with an optional space
  before the colon), whatever its value;
- the Claude Code footer as the whole line: an optional emoji or emoji
  shortcode (such as :robot:), then "Generated with" followed by
  "[Claude Code]" (with or without a link after it) or "Claude Code", and
  then at most one "." or "!", such as
  "🤖 Generated with [Claude Code](<url>)";
- a line that is only a Claude Code session URL
  (https://claude.ai/code/session_<id>), optionally in angle brackets, or
  written as a markdown link whose text and target are both such URLs.
Normalising reads the line as markdown: it removes the zero-width characters
U+200B, U+200C, U+200D, U+2060 and the byte order mark U+FEFF; turns the
hyphens U+2010, U+2011, U+2012, U+2013 and the minus sign U+2212 into "-";
removes simple inline HTML tags, opening, closing or self-closing, with or
without attributes, of the names a, abbr, b, big, cite, code, del, em, i,
ins, kbd, mark, q, s, samp, small, span, strong, sub, sup, tt and u (such
as <sub> and </sub>); then takes off leading block markers, one at a time and in any
order, with the whitespace around them: a quote ">", a bullet ("-", "+" or
"*" and a space), an ordered item ("N." or "N)" and a space) and a task box
("[ ]", "[x]" or "[X]" and a space); then removes every emphasis character
(* and _); then turns each run of whitespace into one space and trims the
ends.
The session URL is matched before the emphasis characters go (its id holds
an underscore), on the line with only those characters at its ends taken
off.
These are not attribution lines: a human trailer such as
"Co-authored-by: Jane Doe <jane@example.com>", also when only its address
holds the word claude; a sentence that starts with the key, such as
"Co-Authored-By: trailers are rejected by Claude's check" (no address in
angle brackets); a footer with more text after it, such as "Generated with
Claude Code, then edited by hand."; a line that only mentions these words
after other text, such as "fixtures regenerated with the claude stand-in",
or a sentence that holds a session URL or a link to one; a line that starts
with a trailer key as a code span (`Co-Authored-By:` names the key).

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
_HYPHENS = re.compile("[\u2010\u2011\u2012\u2013\u2212]")
# A simple inline HTML tag: an opening, closing or self-closing tag of one
# of these names, with or without attributes. The name must be followed by
# whitespace, "/" or ">", so an address such as <b@example.com> or a URL in
# angle brackets is not a tag.
_TAG = re.compile(r"</?(?:a|abbr|b|big|cite|code|del|em|i|ins|kbd|mark|q|s|samp|small|span|strong|sub|sup|tt|u)"
                  r"(?:\s[^<>]*)?/?>", re.IGNORECASE)
_BLOCK = re.compile(r"\s+|>|[-+*]\s|[0-9]{1,9}[.)]\s|\[[ xX]\]\s")
_INLINE = re.compile(r"[*_]")
_SPACES = re.compile(r"\s+")
_CO_AUTHOR = re.compile(r"co-authored-by ?:(.*)", re.IGNORECASE)
_SESSION_KEY = re.compile(r"claude-session ?:", re.IGNORECASE)
# The value of a Co-Authored-By trailer in the trailer shape: a name, then
# an address in angle brackets, and nothing after it. It names Claude when
# the name holds the word claude or the address's domain is anthropic.com
# or a subdomain of it.
_TRAILER_VALUE = re.compile(r"\s*([^<>]*?\S)\s*<([^<>@\s]+)@([^<>\s]+)>\s*")
_CLAUDE_WORD = re.compile(r"\bclaude\b", re.IGNORECASE)
_ANTHROPIC_DOMAIN = re.compile(r"(?:[a-z0-9-]+\.)*anthropic\.com", re.IGNORECASE)
_FOOTER = re.compile(r"(?:(?:[^\w\s\x00-\x7f]{1,8}|:[a-z0-9+-]{1,32}:) ?)?generated with "
                     r"(?:\[claude code\](?:\([^()\s]*\))?|claude code)[.!]?", re.IGNORECASE)
_SESSION_URL = re.compile(r"<?https://claude\.ai/code/session_[^\s<>]*>?", re.IGNORECASE)
# A markdown link whose text and target are both a session URL (the target
# optionally in angle brackets).
_SESSION_URL_BARE = r"https://claude\.ai/code/session_[^\s<>()\[\]]*"
_SESSION_LINK = re.compile(r"\[" + _SESSION_URL_BARE + r"\]\(<?" + _SESSION_URL_BARE + r">?\)", re.IGNORECASE)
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
    s = _TAG.sub("", _HYPHENS.sub("-", _HIDDEN.sub("", line)))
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
    t = _TRAILER_VALUE.fullmatch(m.group(1)) if m else None
    if t and (_CLAUDE_WORD.search(t.group(1)) or _ANTHROPIC_DOMAIN.fullmatch(t.group(3))):
        return True
    if _SESSION_KEY.match(s) or _FOOTER.fullmatch(s):
        return True
    url = _SPACES.sub(" ", _blocks_off(line)).strip().strip("*_`").strip()
    return bool(_SESSION_URL.fullmatch(url) or _SESSION_LINK.fullmatch(url))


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
