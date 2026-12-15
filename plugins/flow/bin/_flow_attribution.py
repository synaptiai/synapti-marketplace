"""[flow] The one rule for an attribution line in a commit message or a pull
request text: the factory's post-stage check (_flow_factory_git), the
platform probe's P1 and the pr command's factory-mode pr.md writer
(bin/flow-attribution-lines.sh) all use this module, so they agree on every
line.

Lines: the text is split at every line end, on its raw bytes: CR LF, a lone
CR and a lone LF each end a line (split_lines). Nothing else ends one.

A line is an attribution line when, after it is normalised, it is one of:
- a Co-Authored-By trailer (the key in any case, with an optional space
  before the colon) whose name holds the word Claude (in any case, as a
  whole word) or whose address's domain is anthropic.com or a subdomain of
  it. The address is either in angle brackets ("<local@domain>") right
  after the name, with any text or nothing after it, such as
  "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" or
  "Co-Authored-By: Claude <noreply@anthropic.com> # bot"; or, when the value
  holds no "<", it is the value's last word with at most one ".", ",", ";"
  or "!" after it, such as "Co-Authored-By: Claude noreply@anthropic.com".
  The name is the text before the address and may be empty, such as
  "Co-Authored-By: <noreply@anthropic.com>". A person whose name in the
  trailer holds the word Claude is counted too;
- a Claude-Session trailer (the key in any case, with an optional space
  before the colon) whose value is one word or nothing, such as
  "Claude-Session: https://claude.ai/code/session_<id>";
- the Claude Code footer as the whole line: an optional emoji or emoji
  shortcode (such as :robot:), then "Generated with" followed by
  "[Claude Code]" (with or without a link after it) or "Claude Code", and
  then at most one "." or "!", such as
  "🤖 Generated with [Claude Code](<url>)";
- a line that is only a Claude Code session URL
  (https://claude.ai/code/session_<id>), optionally in angle brackets or a
  code span, or written as a markdown link whose text and target are both
  such URLs.
Normalising reads the line as markdown: it removes the zero-width characters
U+200B, U+200C, U+200D, U+2060 and the byte order mark U+FEFF; turns the
dashes U+2010 to U+2015 and the minus sign U+2212 into "-" and the
fullwidth colon U+FF1A into ":"; turns each HTML tag, opening, closing or
self-closing, with or without attributes, of the names code, kbd, samp and
tt into a backtick, so its span reads as a code span; turns each such tag
of the names br, p, div and h1 to h6 into a space; removes each such tag of
the names a, abbr, b, big, cite, del, em, i, ins, mark, q, s, small, span,
strong, sub, sup and u (such as <sub> and </sub>); then takes off leading
block markers, one at a time and in any order, with the whitespace around
them: a quote ">", a heading marker (one to six "#" and a space), a bullet
("-", "+" or "*" and a space), an ordered item ("N." or "N)" and a space)
and a task box ("[ ]", "[x]" or "[X]" and a space); then removes every
emphasis character (* and _); then turns each run of whitespace into one
space and trims the ends. A backtick stays, so a line that starts with a
code span is never a trailer or footer.
The session URL is matched before the emphasis characters go (its id holds
an underscore), on the line with only *, _ and backticks at its ends taken
off.
These are not attribution lines: a human trailer such as
"Co-authored-by: Jane Doe <jane@example.com>", also with text after the
address, without angle brackets, or when only its address holds the word
claude; a sentence that starts with the key and holds no address, such as
"Co-Authored-By: trailers are rejected by Claude's check", or holds an
address without angle brackets that is not its last word; a Claude-Session
key followed by more than one word, such as "<b>Claude-Session:</b> is a
trailer the check rejects"; a footer with more text after it, such as
"Generated with Claude Code, then edited by hand."; a line that only
mentions these words after other text, such as "fixtures regenerated with
the claude stand-in", or a sentence that holds a session URL or a link to
one; a line that starts with a code span (backticks, or a <code>, <kbd>,
<samp> or <tt> tag), such as "`Co-Authored-By:` names the key" or
"<code>Generated with Claude Code</code>".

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
_HYPHENS = re.compile("[\u2010\u2011\u2012\u2013\u2014\u2015\u2212]")
_COLONS = re.compile("\uff1a")
# Simple HTML tags: an opening, closing or self-closing tag of one of these
# names, with or without attributes. The name must be followed by
# whitespace, "/" or ">", so an address such as <b@example.com> or a URL in
# angle brackets is not a tag. A code tag becomes a backtick, so its span
# reads as a markdown code span; a break or block tag becomes a space; an
# inline tag is taken out.
_TAG_END = r"(?:\s[^<>]*)?/?>"
_CODE_TAG = re.compile(r"</?(?:code|kbd|samp|tt)" + _TAG_END, re.IGNORECASE)
_BREAK_TAG = re.compile(r"</?(?:br|p|div|h[1-6])" + _TAG_END, re.IGNORECASE)
_TAG = re.compile(r"</?(?:a|abbr|b|big|cite|del|em|i|ins|mark|q|s|small|span|strong|sub|sup|u)" + _TAG_END,
                  re.IGNORECASE)
_BLOCK = re.compile(r"\s+|>|#{1,6}\s|[-+*]\s|[0-9]{1,9}[.)]\s|\[[ xX]\]\s")
_INLINE = re.compile(r"[*_]")
_SPACES = re.compile(r"\s+")
_CO_AUTHOR = re.compile(r"co-authored-by ?:(.*)", re.IGNORECASE)
# A Claude-Session trailer: the key and a value of one word, or no value.
_SESSION_TRAILER = re.compile(r"claude-session ?: ?\S*", re.IGNORECASE)
# The address of a Co-Authored-By trailer: in angle brackets, right after
# the name (anything may follow it), or without them as the value's last
# word (only one ".", ",", ";" or "!" may follow it).
_ADDRESS_BRACKETED = re.compile(r"<([^<>@\s]+)@([^<>\s]+)>")
_ADDRESS_BARE = re.compile(r"([^<>@\s]+)@([a-z0-9-]+(?:\.[a-z0-9-]+)*)[.,;!]?", re.IGNORECASE)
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
    s = _COLONS.sub(":", _HYPHENS.sub("-", _HIDDEN.sub("", line)))
    s = _TAG.sub("", _BREAK_TAG.sub(" ", _CODE_TAG.sub("`", s)))
    while True:
        m = _BLOCK.match(s)
        if not m or not m.group(0):
            return s
        s = s[m.end():]


def normalise(line):
    """The line as attribution_line judges a trailer or footer (see the
    module doc)."""
    return _SPACES.sub(" ", _INLINE.sub("", _blocks_off(line))).strip()


def _claude_trailer(value):
    """Whether a Co-Authored-By value (normalised, after the colon) is a
    trailer whose name holds the word Claude or whose address is at
    anthropic.com or a subdomain of it."""
    at = value.find("<")
    if at >= 0:
        name, m = value[:at], _ADDRESS_BRACKETED.match(value, at)
    else:
        name, _, last = value.strip().rpartition(" ")
        m = _ADDRESS_BARE.fullmatch(last)
    return bool(m) and bool(_CLAUDE_WORD.search(name) or _ANTHROPIC_DOMAIN.fullmatch(m.group(2)))


def attribution_line(line):
    """Whether one line (text, no line end) is an attribution line."""
    s = normalise(line)
    m = _CO_AUTHOR.match(s)
    if m and _claude_trailer(m.group(1)):
        return True
    if _SESSION_TRAILER.fullmatch(s) or _FOOTER.fullmatch(s):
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
