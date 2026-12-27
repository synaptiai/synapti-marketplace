"""The one path matcher of the factory's protected and config-loading sets
(design-step E-05): path_matches(pattern, rel).

A pattern is compiled with glob.translate(pattern, recursive=True,
include_hidden=True, seps="/"), so `*` and `?` do not cross `/`, `**/`
matches zero or more folders (so `**/CLAUDE.md` matches a top-level
CLAUDE.md), a trailing `/**` matches everything below, and a name starting
with `.` is matched like any other. Python's fnmatch is not used: its `*`
crosses `/`. Both sides are compared in one folded form on every platform,
since APFS, the default macOS file system, treats names that differ only in
case or in Unicode normalisation as one file: Unicode's canonical caseless
match (NFD, casefold(), NFD again), written in NFC, so `?` still matches one
accented letter. Two names fold equal exactly when that match equates them;
NFC before casefold() alone is not enough, since casefold() can give text
that is not normalised (the long s with a combining acute folds to s with
the acute apart, while s with an acute folds to its precomposed form).

Standard library only, with no engine import: the claude stand-in of the
tests loads a copy of this file alone, by its path (design-step E-01, E-17).

API:
  path_matches(pattern, rel) -> bool      rel is relative, with / separators
  fold(text) -> text                      NFC(casefold(NFD(text)))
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

import functools
import glob
import re
import unicodedata


def fold(text):
    """The form both sides of a match take: text decomposed, case-folded,
    then composed again, so names a canonical caseless match equates fold to
    one string."""
    return unicodedata.normalize("NFC", unicodedata.normalize("NFD", text).casefold())


@functools.lru_cache(maxsize=1024)
def _compiled(pattern):
    return re.compile(glob.translate(fold(pattern), recursive=True, include_hidden=True, seps="/"))


def path_matches(pattern, rel):
    """Whether the relative path rel (with / separators) matches pattern."""
    return _compiled(pattern).match(fold(rel)) is not None
