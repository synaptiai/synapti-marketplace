# shellcheck shell=bash
# plugins/flow/tests/lib/e2e.sh — end-to-end harness for flow's command blocks
# and hooks. Sourced by the e2e-*.test.sh files after assert.sh, through the
# prelude each of them opens with, which stops a file that is not run by
# tests/run.sh with a non-zero exit before any scenario starts.
# A test file that sources it must not set its own EXIT trap: the harness's
# trap is what removes the scratch root.
#
# A scenario runs the real code the way Claude Code runs it: a `!` fence taken
# from the shipped command file, or a marker-delimited block inside one, with
# the invocation's arguments substituted into its text, or a hook script fed a
# hook payload. Claude Code runs fences
# with the user's shell, which on macOS is zsh, so a fence runs under zsh when
# zsh is installed and again under bash, and the two outputs must match. Each
# scenario runs inside a scratch git repository with its own HOME. The only
# fakes are the programs at the edge: `gh` answers from fixture files, and
# `claude` must never be called.
#
# Every scenario writes one artifact file. It holds the repository commit,
# whether the plugin tree had uncommitted changes, a sha256 over the plugin's
# code, the sha256 of the block that ran, every input, the output, and each
# expectation with its result. Nothing in it depends on the clock, so two runs
# on the same commit write the same file. Artifacts go to FLOW_E2E_ARTIFACT_DIR
# when it is set (CI sets it and uploads them). Otherwise they go to the scratch
# root, which is removed at exit. When an expectation failed, the artifacts are
# kept and their path printed, and everything else under the scratch root (each
# scenario's repository, home and plugin copy) is still removed: a failing file
# would otherwise leave hundreds of megabytes behind on every run.
# FLOW_E2E_KEEP_SCRATCH=1 keeps the whole scratch root after a failure, to look
# at a scenario's repository by hand.
#
# E2E_PLUGIN_DIR points the harness at another copy of the plugin, so a mutated
# copy can be run to check that a scenario fails for its own reason.

E2E_PLUGIN_DIR="${E2E_PLUGIN_DIR:-$REPO_ROOT/plugins/flow}"
E2E_REPO_SHA=$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')

_e2e_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
_e2e_sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1
  else shasum -a 256 | cut -d' ' -f1; fi
}

# One sha256 over every code file the plugin ships, so the artifact names the
# code that ran even when it differs from the commit. Python's bytecode cache
# is not shipped (it is ignored), and a run that imports a changed module
# rewrites it, so it is left out: two runs of one commit give one digest.
_e2e_plugin_digest() {
  (
    cd "$1" 2>/dev/null || { printf 'unreadable'; exit 0; }
    find bin hooks commands skills agents system-one -type f ! -path '*/__pycache__/*' 2>/dev/null | LC_ALL=C sort |
      while IFS= read -r f; do printf '%s  %s\n' "$(_e2e_sha256 "$f")" "$f"; done |
      _e2e_sha256_stdin
  )
}

# One scratch root, created in the calling shell so the EXIT trap can remove
# it. Helpers called as $(...) run in a subshell and cannot add to a cleanup
# list, so everything goes under this root instead.
E2E_ROOT=$(mktemp -d -t flow-e2e.XXXXXX 2>/dev/null) || E2E_ROOT=""
if [ -z "$E2E_ROOT" ] || [ ! -d "$E2E_ROOT" ]; then
  _flow_assert_fail "mktemp -d failed; cannot create the e2e scratch root"
  return 1
fi
# The scratch root as pwd -P prints it (on macOS /var is /private/var): git
# in a scenario runs only below it.
E2E_ROOT_REAL=$(cd "$E2E_ROOT" 2>/dev/null && pwd -P) || E2E_ROOT_REAL=""
if [ -z "$E2E_ROOT_REAL" ]; then
  _flow_assert_fail "cannot resolve the e2e scratch root $E2E_ROOT"
  return 1
fi
E2E_KEEP=0
# Stub servers started by e2e_stub_start, one pid per line. Every scenario's
# stubs are stopped when the next scenario starts and again at exit; each stub
# also exits by itself after its lifetime, in case neither runs.
_e2e_stop_stubs() {
  local pid
  [ -f "$E2E_ROOT/stub.pids" ] || return 0
  while IFS= read -r pid; do
    [ -n "$pid" ] && kill "$pid" 2>/dev/null
  done < "$E2E_ROOT/stub.pids"
  : > "$E2E_ROOT/stub.pids"
}
# E2E_STOPPED names the signal that stopped the file (INT or TERM), set by the
# handlers below. A stopped run keeps its scratch root and says where it is: a
# run stopped part way may still have processes writing there, and its state
# is what a person looks at to see why it was stopped. The plugin copies its
# scenarios made (listed in $E2E_ROOT/plugin-copies by e2e_copy_plugin) are
# removed, since each is most of the plugin's size and nothing about the stop
# is in them; a listed path outside the scratch root is left alone. The print is made
# here and not in an EXIT handler of its own, because a test file that loads
# tests/lib/factory-e2e.sh replaces this file's EXIT trap with one that still
# calls _e2e_cleanup.
E2E_STOPPED=""
_e2e_cleanup() {
  local e
  _e2e_stop_stubs
  if [ -n "$E2E_STOPPED" ]; then
    local c removed=0
    if [ -f "$E2E_ROOT/plugin-copies" ]; then
      while IFS= read -r c; do
        case "$c" in
          *'/../'*|*'/..'|*'/./'*) continue ;;
          "$E2E_ROOT"/?*|"$E2E_ROOT_REAL"/?*) ;;
          *) continue ;;
        esac
        [ -d "$c" ] && [ ! -L "$c" ] || continue
        chmod -R u+rwx "$c" 2>/dev/null
        rm -rf "$c" 2>/dev/null && removed=$((removed + 1))
      done < "$E2E_ROOT/plugin-copies"
    fi
    printf 'e2e: stopped by SIG%s; kept scratch: %s (artifacts in %s; plugin copies removed: %s)\n' "$E2E_STOPPED" "$E2E_ROOT" "$E2E_ARTIFACT_DIR" "$removed" >&2
    return 0
  fi
  if [ "$E2E_KEEP" = 1 ]; then
    if [ "${FLOW_E2E_KEEP_SCRATCH:-}" = 1 ]; then
      printf 'e2e: an expectation failed; artifacts kept in %s, scratch kept in %s\n' "$E2E_ARTIFACT_DIR" "$E2E_ROOT" >&2
      return 0
    fi
    printf 'e2e: an expectation failed; artifacts kept in %s (FLOW_E2E_KEEP_SCRATCH=1 also keeps the scenario scratch)\n' "$E2E_ARTIFACT_DIR" >&2
    if [ -n "${FLOW_E2E_ARTIFACT_DIR:-}" ]; then
      rm -rf "$E2E_ROOT" 2>/dev/null
    else
      for e in "$E2E_ROOT"/* "$E2E_ROOT"/.[!.]* "$E2E_ROOT"/..?*; do
        [ "$e" = "$E2E_ROOT/artifacts" ] && continue
        if [ -L "$e" ]; then rm -f "$e"
        elif [ -e "$e" ]; then chmod -R u+rwx "$e" 2>/dev/null; rm -rf "$e" 2>/dev/null
        fi
      done
    fi
  else
    rm -rf "$E2E_ROOT" 2>/dev/null
  fi
}
trap _e2e_cleanup EXIT
# A signal only records its name and exits with the shell's status for it, so
# whichever EXIT trap is set runs and its _e2e_cleanup prints the kept root.
trap 'E2E_STOPPED=INT; exit 130' INT
trap 'E2E_STOPPED=TERM; exit 143' TERM
E2E_ARTIFACT_DIR="${FLOW_E2E_ARTIFACT_DIR:-$E2E_ROOT/artifacts}"
if ! mkdir -p "$E2E_ARTIFACT_DIR"; then
  _flow_assert_fail "cannot create the artifact directory $E2E_ARTIFACT_DIR"
  return 1
fi

if [ "$E2E_PLUGIN_DIR" = "$REPO_ROOT/plugins/flow" ]; then
  E2E_PLUGIN_LABEL="plugins/flow in this repository"
  if [ -n "$(git -C "$REPO_ROOT" status --porcelain -- plugins/flow 2>/dev/null)" ]; then
    E2E_PLUGIN_LABEL="$E2E_PLUGIN_LABEL, with uncommitted changes"
  fi
else
  E2E_PLUGIN_LABEL="a copy at $E2E_PLUGIN_DIR"
fi
E2E_PLUGIN_DIGEST=$(_e2e_plugin_digest "$E2E_PLUGIN_DIR")

# The shells a fence runs under: zsh first when installed, because that is the
# shell Claude Code uses on macOS, then bash.
E2E_FENCE_SHELLS="bash"
command -v zsh >/dev/null 2>&1 && E2E_FENCE_SHELLS="zsh bash"

# e2e_new <scenario-name> — a fresh scratch directory with a HOME, a stub bin
# and a gh fixture directory. Sets E2E_DIR, E2E_HOME, E2E_BIN, E2E_GH, and
# E2E_ARTIFACT (the scenario's artifact file, started here). Clears E2E_REPO,
# so a scenario that never calls e2e_repo cannot run in a previous one's.
e2e_new() {
  _e2e_stop_stubs
  E2E_NAME="$1"
  E2E_DIR="$E2E_ROOT/$1"
  E2E_HOME="$E2E_DIR/home"
  E2E_BIN="$E2E_DIR/bin"
  E2E_GH="$E2E_DIR/gh"
  E2E_REPO=""
  E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
  mkdir -p "$E2E_HOME" "$E2E_BIN" "$E2E_GH"
  : > "$E2E_DIR/masks"
  : > "$E2E_GH/unhandled.log"
  : > "$E2E_DIR/claude-calls.log"

  # gh answers the calls flow's commands make from files in $E2E_GH. Any other
  # call is logged and exits 99, and every scenario asserts that log is empty:
  # a stub that answered unknown calls with nothing would make every gate fail
  # closed, and "expected blocked" would pass for the wrong reason.
  cat > "$E2E_BIN/gh" <<'STUB'
#!/usr/bin/env bash
d="${E2E_GH:?}"
jqexpr=""; args=""; bodyfile=""; paginate=0
while [ $# -gt 0 ]; do
  case "$1" in
    --jq) jqexpr="$2"; shift 2 ;;
    --paginate) paginate=1; shift ;;
    # A field read from a file: the file is kept as what was posted.
    -F) case "$2" in body=@*) bodyfile="${2#body=@}" ;; *) args="$args${args:+ }-F $2" ;; esac; shift 2 ;;
    *) args="$args${args:+ }$1"; shift ;;
  esac
done
case "$args" in
  "api user") f=user ;;
  "auth status") f=auth ;;
  "issue view "*) n=${args#issue view }; f=issue-${n%% *} ;;
  "repo view --json "*) f=repo ;;
  "pr list --state open --limit 100 --json number,author,assignees") f=prs ;;
  # /flow:pr's existing-PR check: open-prs-<head>, a / in the branch as _.
  "pr list --head "*" --state open --json number,url")
    h=${args#pr list --head }; h=${h%% *}; f=open-prs-$(printf '%s' "$h" | tr / _) ;;
  "api repos/"*"/issues/"*"/comments") n=${args%/comments}; f=comments-${n##*/} ;;
  "api repos/"*"/pulls/"*"/reviews") n=${args%/reviews}; f=reviews-${n##*/} ;;
  "api repos/"*"/pulls/comments/"*) f=pull-comment-${args##*/} ;;
  "api repos/"*"/pulls/"*"/comments") n=${args%/comments}; f=pull-comments-${n##*/} ;;
  "api --method POST repos/"*"/pulls/"*"/comments/"*"/replies")
    [ -n "$bodyfile" ] || { printf 'reply without a body file: %s\n' "$args" >> "$d/unhandled.log"; exit 99; }
    n=${args%/replies}; f=reply-${n##*/} ;;
  # The merge guard's calls, and the branch-delete guard's.
  "pr view "*" --json number,baseRefName,statusCheckRollup") n=${args#pr view }; f=pr-${n%% *} ;;
  # /flow:merge's FlowGoal gate: the pull request's head branch and commit.
  "pr view "*" --json headRefName,headRefOid") n=${args#pr view }; f=pr-head-${n%% *} ;;
  # bin/flow-pr-feedback.sh's review list.
  "pr view "*" --json reviews") n=${args#pr view }; f=pr-reviews-${n%% *} ;;
  # bin/flow-pr-linked-issue.sh's list of the issues the pull request closes.
  "pr view "*" --json closingIssuesReferences") n=${args#pr view }; f=pr-closing-${n%% *} ;;
  # Each is keyed on the values the guard passes, so a call that asks about
  # another branch, or compares the two commits the other way round, has no
  # fixture: protection-<branch>, rules-<branch>, merged-prs-<head>-<base>
  # (a / in a branch name written as _), compare-<base>...<head>.
  "api repos/"*"/branches/"*"/protection/required_status_checks")
    n=${args%/protection/required_status_checks}; f=protection-$(printf '%s' "${n#*/branches/}" | tr / _) ;;
  "api repos/"*"/rules/branches/"*) f=rules-$(printf '%s' "${args#*/rules/branches/}" | tr / _) ;;
  "pr list --state merged "*)
    h=${args#*--head }; h=${h%% *}; b=${args#*--base }; b=${b%% *}
    f=merged-prs-$(printf '%s' "$h" | tr / _)-$(printf '%s' "$b" | tr / _) ;;
  # /flow:release looks up its release pull request in every state:
  # prs-all-<head>-<base>, a / in a branch name written as _.
  "pr list --state all "*)
    h=${args#*--head }; h=${h%% *}; b=${args#*--base }; b=${b%% *}
    f=prs-all-$(printf '%s' "$h" | tr / _)-$(printf '%s' "$b" | tr / _) ;;
  "api repos/"*"/compare/"*) f=compare-${args#*/compare/} ;;
  # bin/flow-review-exceptions.sh resolves its ref: commit-<ref>, a / as _.
  "api repos/"*"/commits/"*) f=commit-$(printf '%s' "${args#*/commits/}" | tr / _) ;;
  # Bare /flow's lists of your open issues and pull requests.
  "issue list --assignee @me "*) f=assigned-issues ;;
  "pr list --author @me "*) f=authored-prs ;;
  # /flow:issue's milestone list: milestones-<owner>_<repo>, so a call made
  # with no repository (repos//milestones) has no fixture.
  "api repos/"*"/milestones") n=${args#api repos/}; f=milestones-$(printf '%s' "${n%/milestones}" | tr / _) ;;
  # /flow:release asks whether a tag has a GitHub release: release-<tag>.
  "api repos/"*"/releases/tags/"*) f=release-${args##*/releases/tags/} ;;
  # and creates one: release-create-<tag>, the release's JSON.
  "release create "*) n=${args#release create }; f=release-create-${n%% *} ;;
  # The lookup by tag finds published releases only, so on a 404 /flow:release
  # looks for a draft in the release list: releases.
  "api repos/"*"/releases?per_page=100") f=releases ;;
  *) printf 'unhandled: %s\n' "$args" >> "$d/unhandled.log"; exit 99 ;;
esac
# An answer written by e2e_gh_http: GitHub's error body on stdout and gh's
# message on stderr, as real gh prints them; no status means no connection.
if [ -e "$d/$f.http" ]; then
  { IFS= read -r st; IFS= read -r msg; } < "$d/$f.http"
  if [ -z "$st" ]; then printf '%s\n' "$msg" >&2; exit 1; fi
  jq -cn --arg m "$msg" --arg s "$st" '{message:$m,documentation_url:"https://docs.github.com/rest",status:$s}'
  printf 'gh: %s (HTTP %s)\n' "$msg" "$st" >&2
  exit 1
fi
# Real gh prints the error body on stdout and the message on stderr.
if [ -e "$d/$f.fail" ]; then echo '{"message":"Bad Gateway","status":"502"}'; echo "gh: HTTP 502: Bad Gateway" >&2; exit 1; fi
if [ -e "$d/$f.404" ]; then echo '{"message":"Not Found","status":"404"}'; echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
if [ ! -f "$d/$f.json" ]; then printf 'no fixture %s.json for: %s\n' "$f" "$args" >> "$d/unhandled.log"; exit 99; fi
[ -n "$bodyfile" ] && cat "$bodyfile" >> "$d/$f.posted"
# A fixture written by e2e_gh_pages holds one JSON value per page, as
# gh api --paginate prints them; without --paginate only the first page.
if [ -e "$d/$f.paged" ] && [ "$paginate" = 0 ]; then jq -c -n 'input' "$d/$f.json"; exit 0; fi
if [ -n "$jqexpr" ]; then jq -r "$jqexpr" "$d/$f.json"; else cat "$d/$f.json"; fi
STUB
  # The goal judge: by default it must never run, and any call is logged and
  # fails. A scenario that needs a verdict writes it with e2e_judge_says, and
  # the calls are then logged to judge-calls.log instead.
  cat > "$E2E_BIN/claude" <<'STUB'
#!/usr/bin/env bash
if [ -f "${E2E_DIR:?}/judge-response.json" ]; then
  printf 'call\n' >> "$E2E_DIR/judge-calls.log"
  cat "$E2E_DIR/judge-response.json"
  exit 0
fi
printf '%s\n' "$*" >> "$E2E_DIR/claude-calls.log"
exit 99
STUB
  # The evaluator refuses to run without timeout(1); macOS has none by default.
  cat > "$E2E_BIN/timeout" <<'STUB'
#!/usr/bin/env bash
shift
exec "$@"
STUB
  chmod +x "$E2E_BIN/gh" "$E2E_BIN/claude" "$E2E_BIN/timeout"

  E2E_ARTIFACT="$E2E_ARTIFACT_DIR/$1.txt"
  {
    printf 'scenario: %s\n' "$1"
    printf 'repository commit: %s\n' "$E2E_REPO_SHA"
    printf 'plugin: %s\n' "$E2E_PLUGIN_LABEL"
    printf 'plugin code sha256: %s\n' "$E2E_PLUGIN_DIGEST"
  } > "$E2E_ARTIFACT"
}

# e2e_describe <text> — one line saying what the scenario sets up and why.
e2e_describe() { printf 'purpose: %s\n' "$1" | _e2e_art; }

# Git settings and variables from the caller must not reach a scratch
# repository: an inherited GIT_DIR would put its commit in the real one.
# Per-user state follows the scenario's HOME here too, as it does where the
# code runs (_e2e_exec): run.sh exports a FLOW_STATE_DIR for the whole run,
# and a goal recorded under it would be untrusted by a hook that reads HOME.
#
# Every scenario subshell starts with it, so it also makes `git` in that
# subshell refuse to run anywhere but below the scratch root: in the directory
# it is run in, or the one a leading -C names. An empty E2E_REPO makes
# `cd "$E2E_REPO"` a no-op, and a scenario's commit would then land in the
# directory run.sh changed into, this checkout. The definition lives only in
# the subshell; the code under test runs as its own processes and never sees
# it.
_e2e_git_env() {
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_ATTR_SOURCE GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS FLOW_STATE_DIR
  export HOME="$E2E_HOME" GIT_CONFIG_NOSYSTEM=1
  git() { _e2e_scratch_git "$@"; }
}

# _e2e_scratch_git <git arguments> — git, when the directory it would run in
# resolves below the scratch root; otherwise a line on stderr and exit 97,
# with nothing run.
_e2e_scratch_git() {
  local where="$PWD" n=1 arg real
  while [ "$n" -le "$#" ]; do
    eval "arg=\${$n}"
    [ "$arg" = -C ] || break
    n=$((n + 1))
    eval "arg=\${$n:-}"
    case "$arg" in
      '') ;;
      /*) where="$arg" ;;
      *) where="$where/$arg" ;;
    esac
    n=$((n + 1))
  done
  real=$(cd "$where" 2>/dev/null && pwd -P) || real=""
  case "$real/" in
    "$E2E_ROOT_REAL"/?*) command git "$@"; return ;;
  esac
  printf 'e2e: refusing to run git outside the scratch root %s (it would run in %s)\n' "$E2E_ROOT_REAL" "${real:-$where}" >&2
  return 97
}

# e2e_repo <branch> — a git repository at $E2E_DIR/repo with one commit, on
# <branch>. The commit matters: on an unborn branch git reports no branch name,
# and branch-scoped goal lookup then takes a different path.
e2e_repo() {
  E2E_REPO="$E2E_DIR/repo"
  mkdir -p "$E2E_REPO"
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    git init -q
    git config user.email e2e@example.invalid
    git config user.name e2e
    git config commit.gpgsign false
    printf 'e2e\n' > README.md
    git add README.md
    git commit -q -m init
    git checkout -q -b "$1"
  ) || _flow_assert_fail "$E2E_NAME: could not create the scratch repository"
}

# e2e_copy_plugin <plugin dir> <new dir> [path...] — a copy of the plugin to
# run, without tests/ and the recorded eval runs (evals/results-*). Those are
# three quarters of the plugin's size, no shipped code reads them at run time,
# and a test file makes dozens of copies. Each path named after the new
# directory (one recorded eval run whose scripts the scenario runs from the
# copy, say evals/results-2026-10-12-s1-guard) is copied as well. The new
# directory must not exist yet.
e2e_copy_plugin() {
  local src="$1" dst="$2" p
  [ -d "$src" ] && [ ! -e "$dst" ] && [ ! -L "$dst" ] || return 1
  shift 2
  mkdir -p "$dst" || return 1
  # Listed before the copy, so a run stopped part way removes a partial copy
  # too (_e2e_cleanup's stopped branch).
  printf '%s\n' "$dst" >> "$E2E_ROOT/plugin-copies"
  (
    shopt -s dotglob nullglob
    for e in "$src"/*; do
      case "${e##*/}" in
        tests) ;;
        evals)
          mkdir "$dst/evals" || exit 1
          for f in "$e"/*; do
            case "${f##*/}" in results-*) ;; *) cp -R "$f" "$dst/evals/" || exit 1 ;; esac
          done ;;
        *) cp -R "$e" "$dst/" || exit 1 ;;
      esac
    done
  ) || return 1
  for p in "$@"; do
    case "$p" in ''|/*|*..*) return 1 ;; esac
    [ -e "$src/$p" ] && [ ! -e "$dst/$p" ] || return 1
    mkdir -p "$dst/$(dirname -- "$p")" && cp -R "$src/$p" "$dst/$p" || return 1
  done
}

# e2e_plugin_copy <file under the plugin> <new content> — run this scenario
# against a copy of the plugin with one file replaced. For scenarios about a
# helper failing, which no input to the real helper produces. Called again in
# the same scenario, it replaces the file in the copy it already made.
e2e_plugin_copy() {
  E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
  [ -d "$E2E_ACTIVE_PLUGIN" ] \
    || e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_ACTIVE_PLUGIN" || { _flow_assert_fail "$E2E_NAME: cannot copy the plugin"; return 0; }
  printf '%s\n' "$2" > "$E2E_ACTIVE_PLUGIN/$1"
  chmod +x "$E2E_ACTIVE_PLUGIN/$1"
  printf 'plugin for this scenario: a copy with %s replaced by: %s\n' "$1" "$(printf '%s' "$2" | tr '\n' ' ')" | _e2e_art
}

# e2e_judge_says <json> — the reply the goal judge (claude --print) gives, in
# the CLI's --output-format json shape, for every call from here on.
e2e_judge_says() {
  printf '%s\n' "$1" > "$E2E_DIR/judge-response.json"
  printf 'judge replies: %s\n' "$1" | _e2e_art
}

# e2e_gh_fixture <name> <json> — the answer gh gives for one call. Names:
# user, auth, repo, prs, issue-<n>, reviews-<pr>, comments-<pr>, pull-comment-<id>
# (one pull request review comment), pull-comments-<pr> (a pull request's
# inline review comments), pr-reviews-<pr> (gh pr view <pr> --json reviews),
# pr-closing-<pr> (gh pr view <pr> --json closingIssuesReferences),
# reply-<id> (the answer to a reply posted
# in the thread of comment <id>; the posted text is appended to
# $E2E_GH/reply-<id>.posted), pr-<n> (gh pr view <n> with its checks),
# protection-<branch> and rules-<branch> (a base branch's required checks),
# merged-prs-<head>-<base> (the pull requests merged from <head> into <base>),
# compare-<base>...<head> (two commits compared on GitHub), prs-all-<head>-<base>
# (the pull requests from <head> into <base> in any state), assigned-issues and
# authored-prs (bare /flow's lists of your open issues and pull requests),
# milestones-<owner>_<repo> (a repository's milestones). e2e_gh_fail <name> makes that
# call exit 1 with an HTTP error, as real gh does.
e2e_gh_fixture() { printf '%s\n' "$2" > "$E2E_GH/$1.json"; }
e2e_gh_fail() { : > "$E2E_GH/$1.fail"; }
e2e_gh_not_found() { : > "$E2E_GH/$1.404"; }
# e2e_gh_http <name> <status> <message> — that call fails with this HTTP status
# and GitHub's message. An empty status is a failure to connect, with <message>
# as gh's whole stderr.
e2e_gh_http() { printf '%s\n%s\n' "$2" "$3" > "$E2E_GH/$1.http"; }
# e2e_gh_pages <name> <page> [<page> ...] — a fixture answered page by page:
# all pages with --paginate, the first page alone without it.
e2e_gh_pages() {
  local name="$1"; shift
  printf '%s\n' "$@" > "$E2E_GH/$name.json"
  : > "$E2E_GH/$name.paged"
}

# _e2e_mask <text> — the text with every stub address replaced by the stub's
# name. A stub listens on a port the kernel picks, so an address written into
# an artifact would differ on every run.
_e2e_mask() {
  local text="$1" from to p_private="/private$E2E_ROOT" p_root="$E2E_ROOT"
  # The scratch root is named by a fixed token (reached as both /var/... and
  # /private/var/... on macOS); bash 3.2 needs the patterns in variables.
  text="${text//"$p_private"/<scratch>}"; text="${text//"$p_root"/<scratch>}"
  if [ -f "$E2E_DIR/masks" ]; then
    while IFS='	' read -r from to; do
      [ -n "$from" ] && text="${text//"$from"/$to}"
    done < "$E2E_DIR/masks"
  fi
  printf '%s' "$text"
}

# _e2e_art — append stdin to the scenario's artifact, masked, so nothing that
# changes between runs (a stub's port, the scratch root) reaches it. Every
# write to an artifact after its header goes through here.
_e2e_art() {
  local text
  # The x keeps trailing newlines, which $(...) would strip: an empty stdout
  # block is recorded as the blank line it is.
  text=$(cat; printf x)
  text=${text%x}
  text=$(_e2e_mask "$text"; printf x)
  printf '%s' "${text%x}" >> "$E2E_ARTIFACT"
}

# e2e_stub_start <name> <config json> — start a stub System One server
# (tests/lib/s1_stub.py; its header documents the config) for this scenario.
# Its address is e2e_stub_url <name>; e2e_stub_requests <name> counts the
# requests it received and e2e_stub_log <name> is the file that lists them.
# The stub stays up for the whole scenario: its lifetime, 600 seconds, is ten
# times the longest scenario's run time on a loaded machine (an eight-turn
# scenario takes about 60 seconds there), so a slow run does not outlive it.
e2e_stub_start() {
  local name="$1" dir="$E2E_DIR/stub-$1" i=0 port
  mkdir -p "$dir"
  printf '%s\n' "$2" > "$dir/config.json"
  : > "$dir/requests.jsonl"
  python3 "$REPO_ROOT/plugins/flow/tests/lib/s1_stub.py" --config "$dir/config.json" \
    --port-file "$dir/port" --log "$dir/requests.jsonl" --lifetime 600 >/dev/null 2>&1 &
  printf '%s\n' "$!" >> "$E2E_ROOT/stub.pids"
  while [ ! -s "$dir/port" ] && [ "$i" -lt 100 ]; do sleep 0.05; i=$((i + 1)); done
  if [ ! -s "$dir/port" ]; then
    _flow_assert_fail "$E2E_NAME: stub $name did not start"
    return 0
  fi
  port=$(cat "$dir/port")
  printf 'http://127.0.0.1:%s' "$port" > "$dir/url"
  printf '127.0.0.1:%s\t<stub %s>\n' "$port" "$name" >> "$E2E_DIR/masks"
  printf 'stub %s: %s\n' "$name" "$(_e2e_mask "$2")" | _e2e_art
}
e2e_stub_url() { cat "$E2E_DIR/stub-$1/url"; }
e2e_stub_log() { printf '%s' "$E2E_DIR/stub-$1/requests.jsonl"; }
e2e_stub_requests() { local n; n=$(wc -l < "$E2E_DIR/stub-$1/requests.jsonl"); printf '%s' "${n// /}"; }

# e2e_user_settings <json> — the user-level settings file
# ($HOME/.claude/settings.flow.json in the scenario's HOME).
e2e_user_settings() {
  mkdir -p "$E2E_HOME/.claude"
  printf '%s\n' "$1" > "$E2E_HOME/.claude/settings.flow.json"
  printf 'user settings: %s\n' "$(_e2e_mask "$1")" | _e2e_art
}

# e2e_path_without <command>... — a directory holding a link to every command
# on the scenario's PATH ($E2E_BIN first) except the named ones, so a command
# installed on this machine cannot be found. Prints the directory, to pass as
# PATH=<dir> to e2e_run_block, e2e_run_fence or e2e_run_bin.
e2e_path_without() {
  local tools="$E2E_DIR/path-without-$(printf '%s' "$*" | tr -c 'A-Za-z0-9' '-')" d f n skip x
  # One variable, so every ':' is split: bash 5 does not split at a literal
  # ':' written between two expansions, and bash 3.2 does.
  local dirs="$E2E_BIN:$PATH"
  mkdir -p "$tools"
  local IFS=:
  for d in $dirs; do
    [ -d "$d" ] || continue
    for f in "$d"/*; do
      n="${f##*/}"; skip=""
      for x in "$@"; do [ "$n" = "$x" ] && skip=1; done
      [ -z "$skip" ] && [ -x "$f" ] && [ ! -d "$f" ] && [ ! -e "$tools/$n" ] && ln -s "$f" "$tools/$n"
    done
  done
  printf 'PATH without: %s\n' "$*" | _e2e_art
  printf '%s' "$tools"
}

# e2e_run_bin [NAME=value ...] <script under the plugin> [arguments] — run a
# plugin script in the scratch repository, with the given environment
# variables set for it alone. Sets E2E_OUT, E2E_ERR, E2E_RC.
e2e_run_bin() {
  local envs=() script
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*) envs+=("$1"); shift ;;
      *) break ;;
    esac
  done
  script="$1"; shift
  {
    printf 'code: %s\n' "$script"
    printf 'code sha256: %s\n' "$(_e2e_sha256 "$E2E_ACTIVE_PLUGIN/$script")"
    printf 'arguments: %s\n' "$*"
    [ "${#envs[@]}" -gt 0 ] && printf 'environment: %s\n' "${envs[*]}"
  } | _e2e_art
  _e2e_exec env ${envs[@]+"${envs[@]}"} "$E2E_ACTIVE_PLUGIN/$script" "$@"
  printf -- '--- expectations\n' | _e2e_art
}

# e2e_goal <id> <branch> <status> <must-pass command> [run_id] — write a FlowGoal
# into the scratch repo's .flow/goals, built from the schema-valid fixture.
e2e_goal() {
  mkdir -p "$E2E_REPO/.flow/goals"
  if ! python3 - "$REPO_ROOT/plugins/flow/tests/fixtures/goal/valid.yaml" \
      "$E2E_REPO/.flow/goals/$1.goal.yaml" "$1" "$2" "$3" "$4" "${5:-}" <<'PY'
import sys, yaml
src, dst, gid, branch, status, cmd, run_id = sys.argv[1:8]
with open(src, encoding="utf-8") as f:
    g = yaml.safe_load(f)
g["metadata"]["id"] = gid
g["scope"]["branch"] = branch
if run_id:
    g["scope"]["run_id"] = run_id
g["lifecycle"]["status"] = status
ac = g["objective"]["acceptance_criteria"][0]
ac["verification_command"] = cmd
with open(dst, "w", encoding="utf-8") as f:
    yaml.safe_dump(g, f, sort_keys=False)
PY
  then
    _flow_assert_fail "$E2E_NAME: could not write goal $1"
  fi
  [ -f "$E2E_REPO/.flow/goals/$1.goal.yaml" ] || _flow_assert_fail "$E2E_NAME: goal $1 was not written"
}

# e2e_fence <command.md> <text on a line inside the fence> — print the `!` or
# bash fence of a command file that contains the text. The fence is found by a
# line inside it, not a line number, so the scenario follows the block if the
# file is edited around it.
e2e_fence() {
  awk -v m="$2" '
    /^```(!|bash)[[:space:]]*$/ { inb = 1; buf = ""; hit = 0; next }
    /^```/ && inb { inb = 0; if (hit) { printf "%s", buf; exit } next }
    inb { buf = buf $0 "\n"; if (index($0, m)) hit = 1 }' "$1"
}

# e2e_run_fence [NAME=value ...] <command.md> <marker> [arguments] — run that fence in the
# scratch repo the way Claude Code does. The invocation's arguments are
# substituted into the text first, as Claude Code substitutes them: $ARGUMENTS
# is the whole argument string, and $ARGUMENTS[N] and $N are argument N
# (0-based), replaced only when that argument exists. So a fence that writes $1
# for a shell function's parameter receives the second argument instead. The
# block then runs under each shell in E2E_FENCE_SHELLS. Expectations apply to
# the first; every other shell must print the same stdout. NAME=value
# settings before the command file are set for the fence, as e2e_run_block
# sets them. Sets E2E_OUT, E2E_ERR, E2E_RC.
e2e_run_fence() {
  local envs=()
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*) envs+=("$1"); shift ;;
      *) break ;;
    esac
  done
  local md="$1" marker="$2" arg="${3:-}"
  e2e_fence "$md" "$marker" > "$E2E_DIR/fence.sh.raw"
  if [ ! -s "$E2E_DIR/fence.sh.raw" ]; then
    _flow_assert_fail "$E2E_NAME: no fence in $(basename "$md") contains '$marker'"
    E2E_OUT=""; E2E_ERR=""; E2E_RC=127
    return 0
  fi
  _e2e_run_code "${md#"$E2E_ACTIVE_PLUGIN"/} (fence containing $marker)" "$arg" ${envs[@]+"${envs[@]}"}
}

# e2e_run_block [NAME=value ...] <command.md under the plugin> <BLOCK>
# [arguments] — run the lines between `# <BLOCK>_BEGIN` and `# <BLOCK>_END`
# (leading whitespace ignored) of the active plugin's command file, exactly as
# e2e_run_fence runs a fence: arguments substituted, every shell in
# E2E_FENCE_SHELLS, stdout compared between them. A block is part of a larger
# fence, so the variables the fence sets before it are given as NAME=value, set
# for the block alone as e2e_run_bin sets them. Sets E2E_OUT, E2E_ERR, E2E_RC.
# When the markers do not pair, or enclose nothing, that is a failed
# expectation, nothing runs, and E2E_RC is 127.
e2e_run_block() {
  local envs=() md block arg
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*) envs+=("$1"); shift ;;
      *) break ;;
    esac
  done
  md="$1"; block="$2"; arg="${3:-}"
  # flow_block (lib/assert.sh) refuses markers that do not pair: BEGIN missing
  # or repeated, or no END after it, which would otherwise run the rest of the
  # command file. It runs from the plugin directory so its reason names the
  # command file as the scenario does, not the scratch path of a copy.
  if ! (cd "$E2E_ACTIVE_PLUGIN" && flow_block "$md" "$block") > "$E2E_DIR/fence.sh.raw" 2> "$E2E_DIR/block.err" \
     || [ ! -s "$E2E_DIR/fence.sh.raw" ]; then
    printf 'code: %s (block %s)\n' "$md" "$block" | _e2e_art
    _e2e_result fail "$md has one non-empty block between # ${block}_BEGIN and # ${block}_END ($(tr '\n' ' ' < "$E2E_DIR/block.err" | sed 's/ $//'))"
    : > "$E2E_DIR/fence.sh.raw"
    E2E_OUT=""; E2E_ERR=""; E2E_RC=127
    return 0
  fi
  _e2e_run_code "$md (block $block)" "$arg" ${envs[@]+"${envs[@]}"}
}

# _e2e_run_code <what ran> <arguments> [NAME=value ...] — the part
# e2e_run_fence and e2e_run_block share: substitute the arguments into
# $E2E_DIR/fence.sh.raw, record the code, and run it under each shell.
_e2e_run_code() {
  local label="$1" arg="$2" src="$E2E_DIR/fence.sh" sh first="" first_out=""
  # The stdout comparison below reports against the scenario line that called
  # e2e_run_fence or e2e_run_block, one frame above the usual two.
  local _E2E_EXTRA_FRAMES=1
  shift 2
  if ! ARG="$arg" python3 -c '
import os, re, sys
text = open(sys.argv[1], encoding="utf-8").read()
raw = os.environ["ARG"]
args = raw.split()
def nth(m):
    n = int(m.group(1))
    return args[n] if n < len(args) else m.group(0)
text = re.sub(r"\$ARGUMENTS\[(\d+)\]", nth, text)
text = text.replace("$ARGUMENTS", raw)
text = re.sub(r"\$(\d+)", nth, text)
sys.stdout.write(text)
' "$src.raw" > "$src"; then
    _flow_assert_fail "$E2E_NAME: argument substitution failed"
    E2E_OUT=""; E2E_ERR=""; E2E_RC=127
    return 0
  fi
  {
    printf 'code: %s\n' "$label"
    printf 'code sha256: %s\n' "$(_e2e_sha256 "$src.raw")"
    printf 'arguments: %s\n' "$arg"
    [ "$#" -gt 0 ] && printf 'environment: %s\n' "$*"
  } | _e2e_art
  for sh in $E2E_FENCE_SHELLS; do
    printf '=== shell: %s\n' "$sh" | _e2e_art
    if [ "$#" -gt 0 ]; then _e2e_exec env "$@" "$sh" "$src"
    else _e2e_exec "$sh" "$src"; fi
    if [ -z "$first" ]; then
      first="$sh"; first_out="$E2E_OUT"; E2E_FIRST_ERR="$E2E_ERR"; E2E_FIRST_RC="$E2E_RC"
    elif [ "$E2E_OUT" = "$first_out" ]; then
      _e2e_result pass "stdout under $sh matches $first"
    else
      _e2e_result fail "stdout under $sh matches $first"
    fi
  done
  E2E_OUT="$first_out"; E2E_ERR="$E2E_FIRST_ERR"; E2E_RC="$E2E_FIRST_RC"
  printf -- '--- expectations (checked against %s)\n' "$first" | _e2e_art
}

# e2e_run_hook [NAME=value ...] <hook script under the plugin> <payload json> —
# feed a hook its payload on stdin, as the hook runner does, with the given
# environment variables set for it alone. Sets E2E_OUT, E2E_ERR, E2E_RC. A
# payload's cwd names the scratch root, which the artifact names by its token.
e2e_run_hook() {
  local envs=()
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*) envs+=("$1"); shift ;;
      *) break ;;
    esac
  done
  local hook="$E2E_ACTIVE_PLUGIN/$1"
  {
    printf 'code: %s\n' "$1"
    printf 'code sha256: %s\n' "$(_e2e_sha256 "$hook")"
    printf 'payload: %s\n' "$2"
    [ "${#envs[@]}" -gt 0 ] && printf 'environment: %s\n' "${envs[*]}"
  } | _e2e_art
  printf '%s' "$2" > "$E2E_DIR/payload.json"
  _e2e_exec env ${envs[@]+"${envs[@]}"} "$hook" < "$E2E_DIR/payload.json"
  printf -- '--- expectations\n' | _e2e_art
}

_e2e_exec() {
  # A scenario runs only in its own scratch repository. An empty E2E_REPO would
  # leave the code running in the directory run.sh changed into: this checkout.
  case "$E2E_REPO" in
    "$E2E_ROOT"/*) ;;
    *)
      _flow_assert_fail "$E2E_NAME: no scratch repository; call e2e_repo before running code"
      E2E_OUT=""; E2E_ERR=""; E2E_RC=127
      return 0 ;;
  esac
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    unset CLAUDE_CONFIG_DIR FLOW_USER_SETTINGS FLOW_STATE_DIR CLAUDE_HOOK_GOAL_JUDGE_MODE
    # The factory variables and the state folder of the shell running the
    # suite would put every hook into a factory, or a probe's state into the
    # person's own folder. A scenario that wants one sets it after this line.
    unset FLOW_FACTORY_JOB FLOW_FACTORY_DIRECTIVE FLOW_FACTORY_IO FLOW_FACTORY_MAIN XDG_STATE_HOME
    # A proxy on the machine running the tests would receive the requests
    # meant for the stub servers.
    unset HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy NO_PROXY no_proxy
    # A suite started from a sandboxed Bash would carry the sandbox's mark,
    # under which the factory's next and wait refuse (plan 1c B18). A
    # scenario that wants it sets it after this line.
    unset SANDBOX_RUNTIME
    # The System One client reads its key from TYPESAFE_API_KEY by default. A
    # key in the environment of the person running the tests would be sent to
    # the stub servers and would answer the scenarios that expect no key.
    unset TYPESAFE_API_KEY
    export CLAUDE_PLUGIN_ROOT="$E2E_ACTIVE_PLUGIN" PATH="$E2E_BIN:$PATH"
    export E2E_GH E2E_DIR
    "$@"
  ) > "$E2E_DIR/out" 2> "$E2E_DIR/err"
  E2E_RC=$?
  E2E_OUT=$(cat "$E2E_DIR/out")
  E2E_ERR=$(cat "$E2E_DIR/err")
  # The artifact names the scratch root by a fixed token so two runs of the
  # same commit write the same file. On macOS the root is reached as both
  # /var/... and /private/var/.... It is also named inside the project slug
  # that Claude Code and flow-mine-corrections.sh name a transcript
  # directory by (the working directory with every character but a letter or
  # digit made a `-`), which /flow:learn prints. The pattern is held in a
  # variable first: bash 3.2 does not match a quoted pattern built inline.
  local p_private="/private$E2E_ROOT" p_root="$E2E_ROOT"
  local s_private s_root
  s_private=$(printf '%s' "$p_private" | sed 's/[^A-Za-z0-9]/-/g')
  s_root=$(printf '%s' "$p_root" | sed 's/[^A-Za-z0-9]/-/g')
  local art_out="${E2E_OUT//"$p_private"/<scratch>}" art_err="${E2E_ERR//"$p_private"/<scratch>}"
  art_out="${art_out//"$p_root"/<scratch>}"; art_err="${art_err//"$p_root"/<scratch>}"
  art_out="${art_out//"$s_private"/<scratch>}"; art_err="${art_err//"$s_private"/<scratch>}"
  art_out="${art_out//"$s_root"/<scratch>}"; art_err="${art_err//"$s_root"/<scratch>}"
  art_out=$(_e2e_mask "$art_out"); art_err=$(_e2e_mask "$art_err")
  {
    printf -- '--- inputs\n'
    local f
    for f in "$E2E_GH"/*.json "$E2E_GH"/*.fail "$E2E_GH"/*.http; do
      [ -e "$f" ] || continue
      printf 'gh %s: %s\n' "$(basename "$f")" "$(tr '\n' ' ' < "$f")"
    done
    if [ -d "$E2E_REPO/.flow/goals" ]; then
      for f in "$E2E_REPO"/.flow/goals/*.goal.yaml; do
        # A regular file only: a scenario can put a FIFO where a goal is read,
        # and reading it here would wait for ever. LC_ALL=C: a scenario can
        # put a byte that is not UTF-8 in a goal, which awk would report.
        [ -f "$f" ] || continue
        printf 'goal %s: branch=%s status=%s turns_evaluated=%s\n' "$(basename "$f")" \
          "$(LC_ALL=C awk '/^  branch:/{print $2; exit}' "$f")" "$(LC_ALL=C awk '/^  status:/{print $2; exit}' "$f")" \
          "$(LC_ALL=C awk '/^  turns_evaluated:/{print $2; exit}' "$f")"
      done
    fi
    f="$E2E_REPO/.claude/settings.flow.json"
    if [ -e "$f" ]; then printf 'settings: %s\n' "$(_e2e_mask "$(tr '\n' ' ' < "$f")")"; fi
    printf -- '--- exit status: %s\n' "$E2E_RC"
    printf -- '--- stdout\n%s\n' "$art_out"
    printf -- '--- stderr\n%s\n' "$art_err"
  } | _e2e_art
}

# Reports against the scenario line that made the expectation: the caller of
# the e2e_expect_* helper, two frames up. A helper that reaches here through a
# function of its own sets _E2E_EXTRA_FRAMES to the number of those functions.
_e2e_result() {
  local up=$((2 + ${_E2E_EXTRA_FRAMES:-0}))
  local where="${BASH_SOURCE[$up]##*/}:${BASH_LINENO[$((up - 1))]}"
  if [ "$1" = pass ]; then
    printf 'PASS %s\n' "$2" | _e2e_art; _flow_assert_pass "$E2E_NAME: $2"
  else
    E2E_KEEP=1
    printf 'FAIL %s\n' "$2" | _e2e_art; _flow_assert_fail "$E2E_NAME: $2 (at $where; artifact $E2E_ARTIFACT)"
  fi
}

# e2e_expect_line <line> — stdout has this exact line.
e2e_expect_line() {
  if grep -qxF -- "$1" <<<"$E2E_OUT"; then _e2e_result pass "stdout has line: $1"
  else _e2e_result fail "stdout has line: $1"; fi
}

# e2e_expect_no_line <line> — stdout does not have this exact line.
e2e_expect_no_line() {
  if grep -qxF -- "$1" <<<"$E2E_OUT"; then _e2e_result fail "stdout lacks line: $1"
  else _e2e_result pass "stdout lacks line: $1"; fi
}

# e2e_expect_out <text> / e2e_expect_err <text> — stdout / stderr contains text.
e2e_expect_out() {
  case "$E2E_OUT" in *"$1"*) _e2e_result pass "stdout contains: $1" ;; *) _e2e_result fail "stdout contains: $1" ;; esac
}
e2e_expect_err() {
  case "$E2E_ERR" in *"$1"*) _e2e_result pass "stderr contains: $1" ;; *) _e2e_result fail "stderr contains: $1" ;; esac
}
e2e_expect_no_out() {
  case "$E2E_OUT" in *"$1"*) _e2e_result fail "stdout lacks: $1" ;; *) _e2e_result pass "stdout lacks: $1" ;; esac
}

# e2e_expect_file_has <path under repo> <text> — a file the code wrote.
# e2e_expect_err_lacks <text>: stderr does not contain <text>.
e2e_expect_err_lacks() {
  case "$E2E_ERR" in
    *"$1"*) _e2e_result fail "stderr lacks: $1" ;;
    *) _e2e_result pass "stderr lacks: $1" ;;
  esac
}

e2e_expect_file_has() {
  if [ -f "$E2E_REPO/$1" ] && grep -qF -- "$2" "$E2E_REPO/$1"; then _e2e_result pass "$1 contains: $2"
  else _e2e_result fail "$1 contains: $2"; fi
}
e2e_expect_file_lacks() {
  if [ -f "$E2E_REPO/$1" ] && grep -qF -- "$2" "$E2E_REPO/$1"; then _e2e_result fail "$1 lacks: $2"
  else _e2e_result pass "$1 lacks: $2"; fi
}

# e2e_expect_equal <expected> <actual> <what> — a value the scenario computed.
e2e_expect_equal() {
  if [ "$1" = "$2" ]; then _e2e_result pass "$3 is '$1'"
  else _e2e_result fail "$3 is '$1' (got '$2')"; fi
}

# e2e_expect_clean_edges — no gh call went unanswered and claude never ran.
e2e_expect_clean_edges() {
  if [ -s "$E2E_GH/unhandled.log" ]; then
    _e2e_result fail "every gh call had a fixture ($(tr '\n' ';' < "$E2E_GH/unhandled.log"))"
  else
    _e2e_result pass "every gh call had a fixture"
  fi
  if [ -s "$E2E_DIR/claude-calls.log" ]; then _e2e_result fail "the claude CLI was not called"
  else _e2e_result pass "the claude CLI was not called"; fi
}
