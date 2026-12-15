"""The factory gate (phase 1e, design gate_and_commit_binding): the
protected and config-loading path sets, and the matcher they are read with.

PROTECTED_DEFAULT is the plugin's default protected set (design-step E-05,
design gate_and_commit_binding item 2). Its last entry names the runtime
folder by the placeholder RUNTIME_DIR, which the code that builds a job's
sets replaces with the runtime folder the factory folder lives in.
CONFIG_LOADING is phase 0's CONFIG_LOADING_PATTERNS, unchanged. Both are
matched with path_matches (bin/_flow_factory_match.py), re-exported here.

API:
  PROTECTED_DEFAULT                       tuple of patterns
  RUNTIME_DIR                             the placeholder in PROTECTED_DEFAULT
  CONFIG_LOADING                          tuple of patterns
  path_matches(pattern, rel) -> bool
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

import _flow_factory as ff
from _flow_factory_match import path_matches  # noqa: F401  (re-exported for the engine)

RUNTIME_DIR = "<runtime dir>"
# The three CODEOWNERS places are the ones GitHub reads (inferred from
# GitHub's documented locations; design-step E-05).
PROTECTED_DEFAULT = (".claude/**", ".mcp.json", "**/CLAUDE.md", "**/CLAUDE.local.md", "AGENTS.md",
                     ".flow/workflows/**", ".flow/triggers/**", ".github/workflows/**", ".github/actions/**",
                     "CODEOWNERS", ".github/CODEOWNERS", "docs/CODEOWNERS", f"{RUNTIME_DIR}/goals/**")
CONFIG_LOADING = ff.CONFIG_LOADING_PATTERNS
