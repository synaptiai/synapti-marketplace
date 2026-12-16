"""The cleaning of worker text the engine posts (design-step E-15): the
comment rules that _flow_factory_github.clean_post applies, and
clean_pr_text, which applies the same rules plus the closing-reference rule
to a pull request's title and body, with no length cut.

Standard library only, with no engine import, so a helper that runs where
the engine does not (the PR_FACTORY_OUT writer's length check) cleans with
the same code (design-step E-01, E-15). _flow_factory_github imports these
names back, so a caller of github.escape_ticks or github._code gets the
same function.

API:
  escape_ticks(text) -> text       every backtick escaped (see the function)
  break_markers(text) -> text      every '<!--' broken up
  fence_commands(text) -> text     every line whose stripped form starts with
                                   /flow-factory put in a code span
  break_closing(text, issue, repo) -> text
                                   the closing-reference rule (see the
                                   function)
  clean_pr_text(text, issue, repo) -> text
                                   all of the above and the mention fences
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

# A GitHub login or team after @, not right after a word character (an
# address such as a@b.com). _MENTION_AT is the same mention with no rule
# about the character before it: _mentions uses it right after a mention it
# has put in backticks, because that closing backtick is a boundary in the
# cleaned text even when a login character came before the @ in the raw text.
_MENTION_BODY = r"@[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})(?:/[A-Za-z0-9_.-]+)?(?![A-Za-z0-9_-])"
_MENTION = re.compile(r"(?<![A-Za-z0-9_])" + _MENTION_BODY)
_MENTION_AT = re.compile(_MENTION_BODY)
_TICKS = re.compile(r"`+")

# GitHub's closing keywords with an optional colon and whitespace after them
# (a line break included), as issue.py CLOSING has them, followed by one of
# the three reference forms this rule breaks: an issue URL, owner/repo#K, or
# #M. CLOSING itself is a template for one issue number, so the rule has its
# own pattern. A reference is the job's own only when no character that can
# continue a number or name follows it.
_CLOSING = re.compile(
    r"(?i)(?<![A-Za-z0-9_])(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?):?\s+"
    r"(?:(?P<url>https://github\.com/(?P<uo>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/issues)/(?P<un>[0-9]+)"
    r"|(?P<repo>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)#(?P<rn>[0-9]+)"
    r"|#(?P<n>[0-9]+))"
    r"(?P<tail>(?![0-9A-Za-z_]))?")


def escape_ticks(text):
    """text with every backtick escaped: a backtick gets a backslash before
    it unless an odd run of backslashes already escapes it, so escaping
    escaped text changes nothing. clean_post does this to every body that is
    not an EngineText, and the callers that fill a template do it to each
    model value they put in, so the only backticks GitHub can pair in a
    comment are the engine's own and the mention fences, and clean_post
    never has to predict how GitHub pairs the model's (design
    trust_and_untrusted_text L59; the user's choice of 2026-11-23). Model
    code formatting then shows as plain backticks."""
    if not isinstance(text, str):
        return text
    out = []
    for i, ch in enumerate(text):
        if ch == "`" and not _odd_backslashes(text, i):
            out.append("\\")
        out.append(ch)
    return "".join(out)


def _code(text):
    """text as one code span, its fence one backtick longer than any run in it."""
    longest = max((len(m) for m in re.findall(r"`+", text)), default=0)
    fence = "`" * (longest + 1)
    pad = " " if text.startswith("`") or text.endswith("`") else ""
    return fence + pad + text + pad + fence


def _odd_backslashes(text, i):
    """True when an odd run of backslashes ends just before text[i], so the
    character at i is escaped in GitHub Markdown."""
    n = 0
    while i - n - 1 >= 0 and text[i - n - 1] == "\\":
        n += 1
    return n % 2 == 1


def _fences(text):
    """The mention fences already in text: {length: [(open start, close end)]}
    for each backtick run length whose runs all pair, in order, as a run, one
    mention and a run, with no escaped opening run. Such a pair is a code
    span however the rest of the text pairs its backticks: no other run has
    that length, so nothing else closes it or is closed by it."""
    runs = {}
    for m in _TICKS.finditer(text):
        runs.setdefault(len(m.group(0)), []).append(m)
    out = {}
    for length, ms in runs.items():
        if len(ms) % 2:
            continue
        pairs = []
        for a, b in zip(ms[0::2], ms[1::2]):
            if _odd_backslashes(text, a.start()) or not _MENTION.fullmatch(text[a.end():b.start()]):
                break
            pairs.append((a.start(), b.end()))
        else:
            out[length] = pairs
    return out


def _mentions(text):
    """text with every @mention put in a code span, wherever it is, because
    GitHub pairs backticks across line breaks and the cleaner does not parse
    paragraphs. The fence is a run length no other run in text has (or the
    longest one already used only for mention fences), so it can neither
    close nor be closed by another run; inside a real code span it is only
    more code. A space keeps the fence from joining a backtick next to the
    mention, and a second backslash keeps a backslash before it from
    escaping the fence. Wrapping a mention changes the characters around it
    only, so the one place it can make a new mention is an @ right after it
    (as in @x@y, where the raw text has a login character before the second
    @ and the cleaned text has a backtick): a mention that starts where the
    last wrapped one ended is wrapped too, with a space between the two
    fences so they do not join into one run. A mention already in such a
    fence is left alone, so cleaning cleaned text changes nothing."""
    fences = _fences(text)
    done = {(a, b) for pairs in fences.values() for a, b in pairs}
    lengths = {len(m.group(0)) for m in _TICKS.finditer(text)}
    if fences:
        fence = "`" * max(fences)
    else:
        fence = "`" * next(n for n in range(1, len(lengths) + 2) if n not in lengths)
    out, i, pos, last = [], 0, 0, None
    while True:
        m = _MENTION_AT.match(text, last) if last is not None else None
        if m is None:
            m = _MENTION.search(text, pos)
            if m is None:
                break
        s, e = m.start(), m.end()
        pos = e
        if any(a < s < b for a, b in done):
            last = None
            continue
        out.append(text[i:s])
        if s == last or (s > 0 and text[s - 1] == "`"):
            out.append(" ")
        elif _odd_backslashes(text, s):
            out.append("\\")
        out.append(fence + m.group(0) + fence)
        if e < len(text) and text[e] == "`":
            out.append(" ")
        i = last = e
    out.append(text[i:])
    return "".join(out)


def break_markers(text):
    """text with every '<!--' broken up as '< !--', repeated until none is
    left, so no engine marker survives in worker text."""
    while "<!--" in text:
        text = text.replace("<!--", "< !--")
    return text


def fence_commands(text):
    """text with every line whose stripped form starts with /flow-factory
    put in a code span, its indentation kept."""
    out = []
    for line in text.split("\n"):
        stripped = line.strip()
        if stripped.startswith("/flow-factory"):
            line = line[:len(line) - len(line.lstrip())] + _code(stripped)
        out.append(line)
    return "\n".join(out)


def break_closing(text, issue, repo):
    """text with each closing reference to an issue other than the job's
    own broken (design-step E-15): after a closing keyword, '#M' and
    'owner/repo#K' get their '#' written as '&#35;', and an issue URL
    https://github.com/<o>/<r>/issues/<n> gets the '/' before the number
    written as '&#47;'. The job's own reference is kept: '#<issue>', or
    'repo#<issue>' and repo's own issue URL (owner and name compared
    ignoring case), each followed by a character that cannot continue a
    number or name. repo None (the writer, which has no repository name)
    makes every owner/repo#K and every URL another issue's. Other forms
    (http://, www., no scheme, GH-<n>) are left alone: a design residual
    risk."""
    def same_repo(name):
        return repo is not None and name.lower() == repo.lower()

    def fix(m):
        own_tail = m.group("tail") is not None
        if m.group("url") is not None:
            if own_tail and same_repo(m.group("uo")) and int(m.group("un")) == issue:
                return m.group(0)
            start = m.end("url") - m.start(0)
            whole = m.group(0)
            return whole[:start] + "&#47;" + whole[start + 1:]
        if m.group("repo") is not None:
            if own_tail and same_repo(m.group("repo")) and int(m.group("rn")) == issue:
                return m.group(0)
            at = m.start("rn") - 1 - m.start(0)
        else:
            if own_tail and int(m.group("n")) == issue:
                return m.group(0)
            at = m.start("n") - 1 - m.start(0)
        whole = m.group(0)
        return whole[:at] + "&#35;" + whole[at + 1:]

    return _CLOSING.sub(fix, text)


def clean_pr_text(text, issue, repo):
    """A pull request title or body cleaned as clean_post cleans a comment,
    with no length cut, plus the closing-reference rule (break_closing):
    every backtick escaped, CRLF and CR made LF, every '<!--' broken up,
    every /flow-factory line put in a code span, closing references to other
    issues broken, and every @mention put in a code span last, so its fence
    is chosen against the final text. issue is the job's issue number and
    repo its repository (owner/name), or None."""
    t = escape_ticks(text)
    t = t.replace("\r\n", "\n").replace("\r", "\n")
    t = break_markers(t)
    t = fence_commands(t)
    t = break_closing(t, issue, repo)
    return _mentions(t)
