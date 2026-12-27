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
  break_openers(text) -> text      the other block openers and every '~~~'
                                   fence line broken (see the function and
                                   _open_tags)
  fence_commands(text) -> text     every line whose stripped form starts with
                                   /flow-factory put in a code span
  break_closing(text, issue, repo) -> text
                                   the closing-reference rule (see the
                                   function)
  clean_pr_text(text, issue, repo) -> text
                                   all of the above and the mention fences

Command line (bin/flow-pr-text-length.sh runs it for the PR_FACTORY_OUT
writer): --issue <N> --title-file <path>, the body on standard input; prints
title=<n> and body=<n>, the lengths in characters of the title and the body
after clean_pr_text(text, N, None), and exits 0; exits 2 on a usage error (a
missing or repeated option, an issue that is not a positive number, a title
file or body that cannot be read as UTF-8).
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
# The '<' of an opener of a CommonMark HTML block that can run to the end of
# the document, or leave its element open past a blank line, when the worker
# does not close it: '<?', '<!' (comments, declarations, CDATA), and the tag
# names pre, details, script, style and textarea (in any case, followed by
# anything that cannot continue a tag name).
_OPENER = re.compile(r"(?i)<(?=[?!])")
# The tags break_openers breaks when they are left open.
_BROKEN = frozenset(("pre", "details", "script", "style", "textarea"))
# Tag names are matched with ASCII-only case folding ((?ai)): cmark and the
# HTML tokenizer fold only A-Z, so '<\u017fcript' (long s) or '<deta\u0131ls'
# (dotless i) is no tag and starts no HTML block, and must not be read as
# one here.
# The tags _open_tags counts, read in document order: an opener of one of
# them ('<' and the name in any case, followed by anything that cannot
# continue a tag name), its name in group 1, or a closer, its name in group
# 2. They are the _BROKEN tags and the other tags whose content an HTML
# parser reads as text (see _TEXT_CONTENT). A closer is only the exact text
# '</name>' in any case: CommonMark ends a pre, script, style or textarea
# block only on that text, and other spellings ('</pre >', '</details' with
# no '>') are not counted. plaintext has no closer: nothing ends it.
_PAIRED = re.compile(r"(?ai)<(?:(pre|details|script|style|textarea|title|xmp|iframe|noembed|noframes|noscript"
                     r"|plaintext)(?![A-Za-z0-9-])"
                     r"|/(pre|details|script|style|textarea|title|xmp|iframe|noembed|noframes|noscript)>)")
# The tags whose content is not read as other tags' closers. In an HTML
# parser (WHATWG HTML, "Parsing HTML documents", tree construction "in
# body") textarea and title content is RCDATA; script, style, xmp, iframe,
# noembed, noframes and noscript (scripting on) content is RAWTEXT or script
# data; after plaintext everything is text. pre is kept with them on the
# safe side. Only their own exact closer ends them.
_TEXT_CONTENT = frozenset(("pre", "script", "style", "textarea", "title", "xmp", "iframe", "noembed",
                           "noframes", "noscript", "plaintext"))
# A fenced code block's opening or closing line once its indent (at most
# three columns) is taken off: three or more backticks, each of them maybe
# escaped (escape_ticks runs first), or a '~~~' run maybe escaped (so a
# second cleaning sees the fences the first one saw), and the rest of the line.
_FENCE = re.compile(r"\\?(?:(?P<ticks>(?:\\?`){3,})|(?P<tildes>~{3,}))(?P<info>.*)")
# A line that starts a CommonMark HTML block, matched at its first column:
# type 1 ('<pre', '<script', '<style' or '<textarea' followed by a space, a
# tab, '>' or the line's end; group 1 set) or type 6 ('<details' or
# '</details' followed by a space, a tab, '>', '/>' or the line's end). The
# block's lines are raw HTML, so a closer on them is a real end tag.
_HTML_BLOCK = re.compile(r"(?ai)<(?:(pre|script|style|textarea)(?=[ \t>]|$)|/?details(?=[ \t>]|/>|$))")
# What ends a type-1 HTML block: a line containing one of these texts.
_TYPE1_END = re.compile(r"(?ai)</(?:pre|script|style|textarea)>")
# A line that starts a CommonMark HTML block of type 6 or 7, matched after
# an indent of at most three spaces. Type 6: '<' or '</' and one of the
# spec's block tag names (CommonMark 0.31.2, with 'source' from GFM 0.29),
# followed by a space, a tab, a vertical tab, a form feed, '>', '/>' or the
# line's end (GitHub's cmark-gfm, after spec 0.29, counts \v and \f as
# whitespace there; matching them too gives more vetoes, the safe side).
# Type 7: one open or closing tag of any other name but pre, script, style
# and textarea, then only spaces, tabs, vertical tabs or form feeds to the
# line's end; the tag here is
# looser than the spec's (any text but '<' and '>' outside quotes), so it
# matches every tag the spec allows and some it does not. Both blocks end
# before a blank line. Type 7 cannot interrupt a paragraph; it is matched
# after one too, the safe side (see _open_tags).
_BLOCK_NAMES = ("address|article|aside|base|basefont|blockquote|body|caption|center|col|colgroup|dd"
                "|details|dialog|dir|div|dl|dt|fieldset|figcaption|figure|footer|form|frame|frameset"
                "|h1|h2|h3|h4|h5|h6|head|header|hr|html|iframe|legend|li|link|main|menu|menuitem|nav"
                "|noframes|ol|optgroup|option|p|param|search|section|source|summary|table|tbody|td"
                "|tfoot|th|thead|title|tr|track|ul")
_HTML_BLOCK_67 = re.compile(r"(?ai)</?(?:(?:" + _BLOCK_NAMES + r")(?=[ \t\v\f>]|/>|$)"
                            r"|(?!(?:pre|script|style|textarea)(?![A-Za-z0-9-]))[A-Za-z][A-Za-z0-9-]*"
                            r"""(?:[^<>"']|"[^"]*"|'[^']*')*>[ \t\v\f]*$)""")
# The start of a line, its indent included, that a '~~~' fence follows.
_TILDE_FENCE = re.compile(r"(?m)^([ \t]*)(?=~~~)")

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


def _indent(line):
    """The columns of indent at the start of line, a tab moving to the next
    multiple of four, as CommonMark counts them."""
    col = 0
    for ch in line:
        if ch == " ":
            col += 1
        elif ch == "\t":
            col += 4 - col % 4
        else:
            break
    return col


def _in_tags(text):
    """One flag for each character of text: True where it stands inside a
    tag that starts before it. A tag starts at a '<' or '</' followed by an
    ASCII letter and runs to the first '>' after it that is outside a quoted
    value, or to the end of text when no such '>' follows; an HTML parser
    reads all of it as one tag, so a closer inside one ('<a title="</pre>">'
    or '</details</pre>') is no end tag of its own. Each tag is read from
    its own '<', whatever other '<' come before it, so breaking one opener
    does not change where another tag ends. Linear in the length of text."""
    n = len(text)
    # end[i]: where a tag read from i ends; after[c]: the next c after i.
    end = [n] * (n + 1)
    after = {'"': n, "'": n}
    for i in range(n - 1, -1, -1):
        c = text[i]
        if c == ">":
            end[i] = i
        elif c in after:
            j = after[c]
            end[i] = end[j + 1] if j < n else n
            after[c] = i
        else:
            end[i] = end[i + 1]
    cover = [0] * (n + 1)
    for i in range(n - 1):
        if text[i] != "<":
            continue
        k = i + 2 if text[i + 1] == "/" else i + 1
        if k < n and text[k].isascii() and text[k].isalpha():
            cover[i + 1] += 1
            cover[min(end[k], n - 1) + 1] -= 1
    flags, run = [], 0
    for i in range(n):
        run += cover[i]
        flags.append(run > 0)
    return flags


def _open_tags(text):
    """The names (lower case) of the paired tags left open in text: read in
    order, a tag's openers outnumber the closers after them that count.
    Every opener counts, wherever it stands. A closer counts only when it
    is a real end tag once GitHub renders the text; when that is in doubt it
    does not count, so its tag is broken (the safe side). It counts only on
    a line of an HTML block (CommonMark): a block starts on a line whose
    first column begins '<details', '</details', '<pre', '<script',
    '<style' or '<textarea' (see _HTML_BLOCK), outside a fenced code block;
    a details block ends before a blank line (a line of spaces and tabs
    only, as CommonMark has it), a pre, script, style or textarea block
    after the line that contains one of their exact closers. A '<pre',
    '<script', '<style' or '<textarea' line starts no block while a
    CommonMark HTML block of type 6 or 7 (see _HTML_BLOCK_67) is open, from
    its first line up to a blank line: in CommonMark that line is part of
    the open block, so the lines after the blank line are not raw HTML.
    That open block is looked for on every line, a fence line or a line of
    another block included, because the cleaned text has no tilde or
    backtick fence; finding one where CommonMark sees none only stops
    closers from counting. Elsewhere a closer may be escaped, indented
    code, inside a container (a list item or a block quote), or part of a
    link, so it does not count. On a block line it still does not count
    when it is backslash-escaped, when it stands inside a tag (an attribute
    value), or while a tag of _TEXT_CONTENT other than its own is open (that
    content is text). A counted closer with no opener before it is ignored.
    Only the _BROKEN names are returned."""
    inside = _in_tags(text)
    depth = {}
    fence = None
    block = None
    veto = False
    start = 0
    for line in text.split("\n"):
        blank = not line.strip(" \t")
        if blank:
            veto = False
        if block == "details" and blank:
            block = None
        starts_67 = _indent(line) < 4 and _HTML_BLOCK_67.match(line.lstrip(" ")) is not None
        if block is None:
            m = _FENCE.fullmatch(line.lstrip(" ")) if _indent(line) < 4 else None
            if m:
                if m.group("ticks"):
                    kind, size = "`", m.group("ticks").count("`")
                else:
                    kind, size = "~", len(m.group("tildes"))
                if fence is None:
                    fence = (kind, size)
                elif kind == fence[0] and size >= fence[1] and not m.group("info").strip():
                    fence = None
            elif fence is None:
                b = _HTML_BLOCK.match(line)
                if b and not (b.group(1) and veto):
                    block = "type1" if b.group(1) else "details"
        veto = veto or starts_67
        for t in _PAIRED.finditer(line):
            if t.group(1):
                name = t.group(1).lower()
                depth[name] = depth.get(name, 0) + 1
                continue
            name = t.group(2).lower()
            if (block is None or inside[start + t.start()] or _odd_backslashes(line, t.start())
                    or any(depth.get(o, 0) for o in _TEXT_CONTENT if o != name)):
                continue
            depth[name] = max(0, depth.get(name, 0) - 1)
        if block == "type1" and _TYPE1_END.search(line):
            block = None
        start += len(line) + 1
    return {name for name, n in depth.items() if n > 0 and name in _BROKEN}


def break_openers(text):
    """text with these block openers broken, so a body the worker leaves
    inside one of these blocks does not carry the engine's sentence after
    it into that block: each '<?' and '<!' gets a space after its '<',
    wherever it stands, as break_markers breaks '<!--'; each '<pre',
    '<details', '<script', '<style' and '<textarea' (any case) gets one too
    when that tag is left open (_open_tags: its openers outnumber the
    closers after them that render as real end tags, each the exact text
    '</name>'), so a closed '<details>' block, as templates/pr-body.md
    writes one, is kept; and each line that starts with '~~~' after spaces
    or tabs gets a backslash before its first tilde, so no tilde fence
    opens. Whether a tag is left open is read on the text before its tilde
    fences are broken, and read again after each round of breaking until
    no more opener is broken: a broken opener at the start of a line no
    longer starts an HTML block, so a closer on that line stops counting.
    A backtick fence never opens either: escape_ticks escapes every
    backtick first. Other tags left open (such as '<s>' or '<table>', or a
    tag whose quoted value is never closed) are left as written, a residual
    risk. Cleaning cleaned text changes nothing."""
    text = _OPENER.sub("< ", text)
    while True:
        open_tags = _open_tags(text)
        broken = _PAIRED.sub(lambda m: "< " + m.group(0)[1:] if m.group(1) and m.group(1).lower() in open_tags
                             else m.group(0), text)
        if broken == text:
            break
        text = broken
    return _TILDE_FENCE.sub(lambda m: m.group(1) + "\\", text)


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
    the other block openers broken (break_openers), every /flow-factory
    line put in a code span, closing references to other issues broken,
    and every @mention put in a code span last, so its fence is chosen
    against the final text. issue is the job's issue number and repo its
    repository (owner/name), or None."""
    t = escape_ticks(text)
    t = t.replace("\r\n", "\n").replace("\r", "\n")
    t = break_openers(break_markers(t))
    t = fence_commands(t)
    t = break_closing(t, issue, repo)
    return _mentions(t)


def _usage(why):
    sys.stderr.write(f"flow-pr-text-length.sh: {why}\n"
                     "usage: flow-pr-text-length.sh --issue <N> --title-file <path> < body\n")
    return 2


def main(argv):
    """The command-line entry (see the module doc)."""
    opts = {}
    i = 0
    while i < len(argv):
        name = argv[i]
        if name not in ("--issue", "--title-file") or name in opts or i + 1 >= len(argv):
            return _usage(f"unexpected argument {name!r}")
        opts[name] = argv[i + 1]
        i += 2
    if set(opts) != {"--issue", "--title-file"}:
        return _usage("--issue and --title-file are both required")
    if not re.fullmatch(r"[1-9][0-9]{0,9}", opts["--issue"]):
        return _usage(f"--issue {opts['--issue']!r} is not a positive number")
    issue = int(opts["--issue"])
    try:
        with open(opts["--title-file"], "rb") as f:
            title = f.read().decode("utf-8")
        body = sys.stdin.buffer.read().decode("utf-8")
    except (OSError, UnicodeDecodeError) as e:
        return _usage(f"cannot read the text: {type(e).__name__}")
    sys.stdout.write(f"title={len(clean_pr_text(title, issue, None))}\n"
                     f"body={len(clean_pr_text(body, issue, None))}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
