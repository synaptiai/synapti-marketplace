# shellcheck shell=bash
# plugins/flow/tests/lib/factory-e2e.sh — helpers for the factory's end-to-end
# tests. Sourced after tests/lib/e2e.sh, by the e2e-factory-*.test.sh files
# that start processes; e2e.sh itself is not changed.
#
# Every helper that starts a process starts it the way e2e.sh's _e2e_exec runs
# a scenario's code: in the scenario's scratch repository, with the scratch
# HOME, the factory's gh and claude stand-ins first on PATH, and the person's
# settings variables unset. So no test can reach the real repository's
# .flow/factory, the person's settings, or the real gh and claude. A helper
# with no scratch repository (E2E_REPO empty or outside the scratch root)
# starts nothing and fails the scenario. The one exception is the read-only
# interpreter lookup behind fe_python, done once when this file is sourced.
#
# Every scenario starts with fe_new, never e2e_new: fe_new first kills what
# the previous scenario left running (every process a lease under the scratch
# root names, and every process a helper started in the background), each
# only when its start time is still the one recorded, so a pid the system has
# given to another process is left alone.
#
# The helpers are listed in plan 2.16 (phase 1a, #354); each has a comment
# below.

if ! declare -F e2e_new >/dev/null 2>&1; then
  printf '%s\n' "factory-e2e.sh: source tests/lib/e2e.sh first" >&2
  return 1 2>/dev/null; exit 1
fi

FE_FIXTURES="$REPO_ROOT/plugins/flow/tests/fixtures/factory"
# The workers' read-only token the harness gives every scenario (plan 1c B9
# step 6): the security stand-in fe_new installs answers it, fe_settings and
# fe_enable name its Keychain service, and fe_record records its sha256
# prefix as the one P3 checked.
FE_TOKEN="fe-readonly-token-r1-3c9d71"
FE_TOKEN_SERVICE="flow-e2e-readonly-token"
# Processes the helpers started in the background: one `<pid>\t<start>` line
# each. A file, because helpers called as $(...) run in a subshell.
FE_PROCS="$E2E_ROOT/fe-procs"
: > "$FE_PROCS"

# The worker variables must not reach anything a test starts, and GH_REPO
# would choose the sync's repository instead of flow-e2e/scratch.
unset FLOW_FACTORY_JOB FLOW_FACTORY_DIRECTIVE FLOW_FACTORY_IO FLOW_FACTORY_MAIN GH_REPO

# _fe_lstart <pid> — the pid's start time in the plan 2.4 form: `ps -o lstart=`
# under LC_ALL=C with outer white space removed and inner spaces kept. Empty
# when the pid is not running or not a number.
_fe_lstart() {
  local start
  case "${1:-}" in ''|*[!0-9]*) return 0 ;; esac
  start=$(LC_ALL=C /bin/ps -o lstart= -p "$1" 2>/dev/null) || start=""
  start="${start#"${start%%[![:space:]]*}"}"
  start="${start%"${start##*[![:space:]]}"}"
  printf '%s' "$start"
}

# _fe_has_repo — whether E2E_REPO is a scratch repository under the scratch
# root. Prints the reason on stderr when it is not.
_fe_has_repo() {
  case "${E2E_REPO:-}" in
    "$E2E_ROOT"/?*) return 0 ;;
  esac
  printf 'factory-e2e: no scratch repository (E2E_REPO=%s); call e2e_repo first, nothing was started\n' "${E2E_REPO:-}" >&2
  return 1
}

# _fe_need_repo — _fe_has_repo, failing the scenario when it is not.
_fe_need_repo() {
  _fe_has_repo && return 0
  E2E_KEEP=1
  _flow_assert_fail "${E2E_NAME:-?}: no scratch repository; call e2e_repo before a factory helper that starts a process"
  return 1
}

# _fe_scratch_env — the lines _e2e_exec runs before a scenario's code
# (e2e.sh:701-724), for helpers that start a process in the background or
# under a pty, which _e2e_exec cannot. Run it in a subshell, as
# `( _fe_scratch_env || exit 97; ... )`.
_fe_scratch_env() {
  _fe_has_repo || return 97
  _e2e_git_env
  cd "$E2E_REPO" || return 97
  # XDG_STATE_HOME too: probe_area makes its folders under it, so one
  # exported in the test's shell would reach outside the scratch HOME. A
  # scenario that wants its own state folder sets it in the command it runs.
  unset CLAUDE_CONFIG_DIR FLOW_USER_SETTINGS FLOW_STATE_DIR CLAUDE_HOOK_GOAL_JUDGE_MODE XDG_STATE_HOME
  unset HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy NO_PROXY no_proxy
  unset SANDBOX_RUNTIME
  unset TYPESAFE_API_KEY
  export CLAUDE_PLUGIN_ROOT="$E2E_ACTIVE_PLUGIN" PATH="$E2E_BIN:$PATH"
  export E2E_GH E2E_DIR
}

# _fe_register <pid> — remember a background process for _fe_cleanup.
_fe_register() {
  printf '%s\t%s\n' "$1" "$(_fe_lstart "$1")" >> "$FE_PROCS"
}

# _fe_is_ours <pid or pgid> — whether it is this shell, an ancestor of this
# shell, or the process group of one of them: never to be killed.
_fe_is_ours() {
  local a=$$ g
  [ "$1" = "${BASHPID:-$$}" ] && return 0
  while [ -n "$a" ] && [ "$a" -gt 1 ]; do
    [ "$a" = "$1" ] && return 0
    g=$(/bin/ps -o pgid= -p "$a" 2>/dev/null | tr -d ' ')
    [ "$g" = "$1" ] && return 0
    a=$(/bin/ps -o ppid= -p "$a" 2>/dev/null | tr -d ' ')
  done
  return 1
}

# _fe_kill_tree <pid> <recorded start> — kill the pid and every process below
# it, when the pid is running with that start time. Never pid 0 or 1, or
# anything _fe_is_ours names.
_fe_kill_tree() {
  local pid="$1" start="$2" list
  case "$pid" in ''|*[!0-9]*) return 0 ;; esac
  [ "$pid" -gt 1 ] && [ -n "$start" ] || return 0
  [ "$(_fe_lstart "$pid")" = "$start" ] || return 0
  _fe_is_ours "$pid" && return 0
  list=$(/bin/ps -A -o pid=,ppid= 2>/dev/null | awk -v root="$pid" '
    { kids[$2] = kids[$2] " " $1 }
    END { out = root; queue = root
          while (queue != "") { n = split(queue, q, " "); queue = ""
            for (i = 1; i <= n; i++) { m = split(kids[q[i]], c, " ")
              for (j = 1; j <= m; j++) { out = out " " c[j]; queue = queue " " c[j] } } }
          print out }')
  # shellcheck disable=SC2086
  kill -KILL $list 2>/dev/null
  printf '%s\n' $list >> "$E2E_ROOT/fe-killed"
}

# _fe_kill_group <pgid> <recorded start of the group leader> — kill the group
# and the leader's tree, when the leader is running with that start time.
# Never anything _fe_is_ours names.
_fe_kill_group() {
  local pgid="$1" start="$2"
  case "$pgid" in ''|*[!0-9]*) return 0 ;; esac
  [ "$pgid" -gt 1 ] && [ -n "$start" ] || return 0
  [ "$(_fe_lstart "$pgid")" = "$start" ] || return 0
  _fe_is_ours "$pgid" && return 0
  _fe_kill_tree "$pgid" "$start"
  kill -KILL -- "-$pgid" 2>/dev/null
  printf '%s\n' "$pgid" >> "$E2E_ROOT/fe-killed"
}

# _fe_cleanup — kill every launcher and child group a lease file under the
# scratch root names, and every process a helper registered, each only when
# its start time is the one recorded (a lease that records none is left
# alone); then wait up to 5 s for them to be gone.
_fe_cleanup() {
  local f lpid lstart cpgid cstart pid start i alive t
  FE_TMP_LEFT=()
  [ -n "${E2E_ROOT:-}" ] && [ -d "$E2E_ROOT" ] || return 0
  : > "$E2E_ROOT/fe-killed"
  while IFS= read -r -d '' f; do
    # The four fields joined by the unit separator: a tab is white space to
    # read, which would merge an empty field into the next one.
    IFS=$'\037' read -r lpid lstart cpgid cstart < <(jq -r '[(.launcher_pid // "" | tostring), (.launcher_start // "" | tostring),
      (.child_pgid // "" | tostring), (.child_start // "" | tostring)] | join("\u001f")' "$f" 2>/dev/null) || continue
    _fe_kill_tree "$lpid" "$lstart"
    _fe_kill_group "$cpgid" "$cstart"
  done < <(find "$E2E_ROOT" -name '*.lease.json' -type f -print0 2>/dev/null)
  if [ -f "$FE_PROCS" ]; then
    while IFS='	' read -r pid start; do
      _fe_kill_tree "$pid" "$start"
    done < "$FE_PROCS"
    : > "$FE_PROCS"
  fi
  for i in $(seq 1 50); do
    alive=""
    while IFS= read -r pid; do
      [ -n "$pid" ] || continue
      case "$(/bin/ps -o stat= -p "$pid" 2>/dev/null)" in ''|Z*) ;; *) alive=1 ;; esac
    done < "$E2E_ROOT/fe-killed"
    [ -z "$alive" ] && break
    sleep 0.1
  done
  # Each job's temp folder in /tmp (plan 1c B8), listed here while the job
  # files exist and removed by _fe_tmp_cleanup after _e2e_cleanup: a launch
  # that next started detached is in no lease, and one still running could
  # make the folder again until the scratch folder it reads is gone.
  while IFS= read -r -d '' f; do
    t=$(fe_job_tmp "$(jq -r '.io_dir // empty' "$f" 2>/dev/null)")
    [ -n "$t" ] && FE_TMP_LEFT+=("$t")
  done < <(find "$E2E_ROOT" -name job.json -type f -print0 2>/dev/null)
  # And each folder fe_job named when it seeded a job, whatever job.json
  # holds by now.
  if [ -f "$E2E_ROOT/fe-tmp-seeded" ]; then
    while IFS= read -r t; do
      case "$t" in /tmp/ffj-*) FE_TMP_LEFT+=("$t") ;; esac
    done < "$E2E_ROOT/fe-tmp-seeded"
  fi
}

# _fe_tmp_cleanup — remove each listed temp folder by its exact path: a link
# or a file is removed, never followed; a folder of this user's is deleted
# with find, which does not follow links inside it.
_fe_tmp_cleanup() {
  local t
  for t in ${FE_TMP_LEFT[@]+"${FE_TMP_LEFT[@]}"}; do
    if [ -L "$t" ] || [ -f "$t" ]; then rm -f "$t"
    elif [ -d "$t" ] && [ -O "$t" ]; then find "$t" -delete 2>/dev/null
    fi
  done
  return 0
}

# _fe_exit_cleanup — _fe_cleanup for the EXIT trap, run in a new bash, then
# FE_TMP_LEFT read back from the list it writes. When the runner reading a
# test file's output is killed (the goal Stop hook's 30 s timeout kills
# `run.sh <file>`), the file's shell next writes into a pipe no one reads and
# runs its EXIT trap while dying of that. In that shell bash 3.2 gives a
# pipeline in a command substitution no output and status 141, and every
# command substitution first prints the text the failed write left in the
# output buffer, so _fe_kill_tree found no process to kill and _fe_lstart
# matched no recorded start: the session stubs and their commands kept
# running while _e2e_cleanup still removed the scratch root (the nine loops
# of 2026-11-30). A new bash started from the trap has neither problem.
_fe_exit_cleanup() {
  local t list
  FE_TMP_LEFT=()
  [ -n "${E2E_ROOT:-}" ] && [ -d "$E2E_ROOT" ] || return 0
  list="$E2E_ROOT/fe-tmp-left"
  export -f _fe_cleanup _fe_kill_tree _fe_kill_group _fe_lstart _fe_is_ours fe_job_tmp
  E2E_ROOT="$E2E_ROOT" FE_PROCS="$FE_PROCS" FE_TMP_LIST="$list" "${BASH:-bash}" -c \
    '_fe_cleanup; printf "%s\n" ${FE_TMP_LEFT[@]+"${FE_TMP_LEFT[@]}"} > "$FE_TMP_LIST"' \
    < /dev/null > /dev/null 2>&1
  [ -f "$list" ] || return 0
  while IFS= read -r t; do
    [ -n "$t" ] && FE_TMP_LEFT+=("$t")
  done < "$list"
  return 0
}
trap '_fe_exit_cleanup; _e2e_cleanup; _fe_tmp_cleanup' EXIT

# The interpreter the probe record names: the PYTHON= line of
# `flow-factory.sh probe --resolve-python`, resolved once per test file with
# the real HOME and PATH (the person's Python and its user site), from a
# scratch repository made with no git configuration of the person's.
_fe_resolve_python() {
  local d="$E2E_ROOT/fe-python-repo"
  mkdir -p "$d" "$E2E_ROOT/fe-python-home"
  (
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
    cd "$d" && HOME="$E2E_ROOT/fe-python-home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null git init -q .
  ) || return 1
  (
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
    cd "$d" && "$E2E_PLUGIN_DIR/bin/flow-factory.sh" probe --resolve-python 2>/dev/null
  ) | sed -n 's/^PYTHON=//p'
}
FE_PYTHON=$(_fe_resolve_python)
FE_REAL_HOME="$HOME"
FE_USER_SITE=""
if [ -n "$FE_PYTHON" ]; then
  FE_USER_SITE=$(cd / && "$FE_PYTHON" -I -c 'import site; print(site.getusersitepackages())' 2>/dev/null) || FE_USER_SITE=""
else
  _flow_assert_fail "factory-e2e.sh: flow-factory.sh probe --resolve-python found no Python 3.14 with PyYAML; the factory tests need one"
fi

# fe_python — print the interpreter the probe record names.
fe_python() {
  [ -n "$FE_PYTHON" ] || { printf '%s\n' "factory-e2e: no interpreter was resolved" >&2; return 1; }
  printf '%s\n' "$FE_PYTHON"
}

# fe_user_site [home] — link the real user site-packages into the scratch HOME
# (or the given home) at the same path relative to it, so the recorded
# interpreter finds jsonschema and PyYAML there. Nothing when the user site is
# missing or not under the real HOME.
fe_user_site() {
  local home="${1:-$E2E_HOME}" rel
  [ -n "$FE_USER_SITE" ] && [ -d "$FE_USER_SITE" ] || return 0
  rel="${FE_USER_SITE#"$FE_REAL_HOME"/}"
  [ "$rel" != "$FE_USER_SITE" ] || return 0
  mkdir -p "$home/$(dirname -- "$rel")"
  [ -e "$home/$rel" ] || [ -L "$home/$rel" ] || ln -s "$FE_USER_SITE" "$home/$rel"
}

# fe_new <name> — start a scenario: kill what the previous one left running,
# e2e_new, unset the worker variables and the last scenario's world
# (FE_WORLD), link the user site, and install the factory gh stub (with
# gh_world.py and the interpreter it runs under, fe-gh-python), the worker
# claude stand-in (no knobs) over e2e.sh's, the sandbox runner stand-in
# (srt, normal mode), and the Keychain stand-in (security) answering
# FE_TOKEN, so the real macOS security is never reached and Linux has one.
fe_new() {
  _fe_cleanup
  e2e_new "$1"
  unset FLOW_FACTORY_JOB FLOW_FACTORY_DIRECTIVE FLOW_FACTORY_IO FLOW_FACTORY_MAIN GH_REPO FE_WORLD
  fe_user_site
  cp "$FE_FIXTURES/engine/gh" "$E2E_BIN/gh"
  cp "$FE_FIXTURES/engine/gh_world.py" "$E2E_BIN/gh_world.py"
  printf '%s\n' "$FE_PYTHON" > "$E2E_BIN/fe-gh-python"
  mkdir -p "$E2E_BIN/fe-gh"
  cp "$FE_FIXTURES/worker/claude" "$E2E_BIN/claude"
  cp "$FE_FIXTURES/platform/claude_platform.py" "$E2E_BIN/claude_platform.py"
  # The stand-in matches --disallowedTools file rules with the engine's
  # matcher, loaded from a copy beside it (design-step E-17).
  cp "${E2E_ACTIVE_PLUGIN:-$E2E_PLUGIN_DIR}/bin/_flow_factory_match.py" "$E2E_BIN/_flow_factory_match.py"
  cp "$FE_FIXTURES/../goal/valid.yaml" "$E2E_BIN/goal-template.yaml"
  # The sandbox runner a worker launch's self-test finds by name on the PATH
  # (plan 1c B8 step 5), in its normal mode; fe_sandbox_runner changes it.
  local f
  for f in srt srt_standin.py srt_gate.sh; do cp "$FE_FIXTURES/sandbox/$f" "$E2E_BIN/$f"; done
  cp "$FE_FIXTURES/bin/security" "$E2E_BIN/security"
  printf '%s\n' "$FE_TOKEN" > "$E2E_BIN/security-token"
  chmod +x "$E2E_BIN/gh" "$E2E_BIN/claude" "$E2E_BIN/srt" "$E2E_BIN/security"
  fe_mask_text "$FE_TOKEN" '<r1>'
}

# fe_wait_for <seconds> <shell test> — poll every 0.1 s until the test
# succeeds; at the limit fail the scenario and return 1.
fe_wait_for() {
  local limit="$1" end
  shift
  # Bounded by the clock, not a count of polls: each poll's own time counts.
  # SECONDS is whole seconds, so the wait ends within one second after the
  # limit, never before it.
  end=$((SECONDS + limit))
  while [ "$SECONDS" -le "$end" ]; do
    eval "$*" && return 0
    sleep 0.1
  done
  _e2e_result fail "within ${limit} s: $*"
  return 1
}

# fe_mask_pid <pid> <name>, fe_mask_text <text> <token> — write them into the
# artifact as fixed tokens from here on.
fe_mask_pid() { printf '%s\t<pid %s>\n' "$1" "$2" >> "$E2E_DIR/masks"; }
fe_mask_text() { printf '%s\t%s\n' "$1" "$2" >> "$E2E_DIR/masks"; }

# The values a test or a fixture writes as they are (a time, a ps start time,
# a uuid, the pid of a pid or pgid key), found once per test file in the
# tests and in docs/flow-factory. fe_unvary keeps these and masks the rest.
FE_CONSTANTS="$E2E_ROOT/fe-constants"
{
  grep -rhoE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z|(Mon|Tue|Wed|Thu|Fri|Sat|Sun) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ 0-9][0-9] [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' \
    "$REPO_ROOT/plugins/flow/tests" "$REPO_ROOT/docs/flow-factory" 2>/dev/null
  grep -rhoE "[\"'](launcher_pid|child_pid|child_pgid|caller_pid|pid|pgid)[\"'] ?[:=] ?[0-9]+|[\"']ancestry[\"'] ?[:=] ?\[[0-9, ]*\]" \
    "$REPO_ROOT/plugins/flow/tests" 2>/dev/null | grep -oE '[0-9]+' | sed 's/^/pid /'
  printf 'pid 1\n'
} | LC_ALL=C sort -u > "$FE_CONSTANTS"

# fe_unvary — stdin to stdout with every value that changes from run to run
# written as a fixed token, for text a factory helper or test writes to the
# artifact (fe_art). Each unless FE_CONSTANTS holds it: a UTC time as <time>;
# a ps start time (any weekday, month, and a day padded with a space) as
# <lstart>; a uuid as <uuid>, except the fixed 00000000-0000-... session ids
# fe_directive makes. The time-ordered number that starts a pending change's
# file name as <seq>. Then the scenario's masks (fe_mask_pid, fe_mask_text),
# so a named pid keeps its name; they come after the times, so a pid's digits
# cannot be found inside one. Last, again unless FE_CONSTANTS holds it, the
# value of a pid, pgid, launcher_pid, child_pid, child_pgid or caller_pid key
# (in JSON, or in the Python a test edits a job with),
# each pid of an ancestry list, the pid and parent pid that start an
# ancestry entry ([pid, ppid, "<start>", ...]), and the group a launcher log
# line names, as <pid>.
fe_unvary() {
  FE_MASKS="${E2E_DIR:-}/masks" FE_CONSTANTS="$FE_CONSTANTS" perl -0777 -e '
    my %c;
    if (open(my $fh, "<", $ENV{FE_CONSTANTS})) { $c{$_} = 1 for split /\n/, scalar <$fh> }
    my $t = <STDIN>; $t = "" unless defined $t;
    my $pid = sub { $c{"pid $_[0]"} ? $_[0] : "<pid>" };
    $t =~ s/(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z)/$c{$1} ? $1 : "<time>"/ge;
    $t =~ s/((?:Mon|Tue|Wed|Thu|Fri|Sat|Sun) (?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ \d]\d \d\d:\d\d:\d\d \d{4})/$c{$1} ? $1 : "<lstart>"/ge;
    $t =~ s/\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b/my $u = $1; ($c{$u} || $u =~ m{^00000000-0000-}) ? $u : "<uuid>"/ge;
    $t =~ s/\b\d{19,20}(-[a-z_]+\.json)/<seq>$1/g;
    if (open(my $mh, "<", $ENV{FE_MASKS})) {
      for my $ln (split /\n/, scalar <$mh>) {
        my ($from, $to) = split /\t/, $ln, 2;
        $t =~ s/\Q$from\E/$to/g if defined $from && length $from && defined $to;
      }
    }
    $t =~ s/((["\x27])(?:launcher_pid|child_pid|child_pgid|caller_pid|pid|pgid)\2:\s*)(\d+)/$1 . $pid->($3)/ge;
    $t =~ s/(\bgroup )(\d+)/$1 . $pid->($2)/ge;
    $t =~ s/("ancestry":\s*\[)([^\]]*)(\])/my ($a, $l, $b) = ($1, $2, $3); $l =~ s{(\d+)}{$pid->($1)}ge; $a . $l . $b/ge;
    my $pn = sub { my $v = $_[0]; $v =~ m{^\d+$} ? $pid->($v) : $v };
    $t =~ s/\[(\d+|<pid [^>]*>), (\d+|<pid [^>]*>), (?="(?:<lstart>|[A-Z][a-z]{2} [A-Z][a-z]{2} ))/"[" . $pn->($1) . ", " . $pn->($2) . ", "/ge;
    print $t;'
}

# fe_art — fe_unvary, then append to the scenario's artifact (_e2e_art).
fe_art() { fe_unvary | _e2e_art; }

# fe_mask_found <text> — register a mask (fe_mask_text) for each value in the
# text that fe_unvary would write as a token: a time, a ps start time, a uuid.
# For a value that reaches the artifact through e2e.sh, an expectation's
# value or a command's output, which fe_art never sees. A pid alone cannot be
# told from another number; fe_mask_pid names those.
fe_mask_found() {
  local v tok
  while IFS= read -r v; do
    [ -n "$v" ] || continue
    case "$v" in *T*Z) tok='<time>' ;; *-*-*-*-*) tok='<uuid>' ;; *) tok='<lstart>' ;; esac
    fe_mask_text "$v" "$tok"
  done < <(printf '%s' "$1" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z|(Mon|Tue|Wed|Thu|Fri|Sat|Sun) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ 0-9][0-9] [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' \
    | LC_ALL=C sort -u | grep -vxF -f "$FE_CONSTANTS" | grep -v '^00000000-0000-')
}

# fe_mask_back <text> <token> — fe_mask_text, and the same replacement in what
# the artifact already holds: for a value first seen in a command's output,
# which e2e.sh has written to the artifact before the test can read it.
fe_mask_back() {
  [ -n "$1" ] || return 0
  fe_mask_text "$1" "$2"
  FE_FROM="$1" FE_TO="$2" perl -0777 -pi -e 's/\Q$ENV{FE_FROM}\E/$ENV{FE_TO}/g' "$E2E_ARTIFACT"
}

# fe_mask_output <extended regex> <token> — fe_mask_back for each distinct
# match of the regex in the last command's stdout and stderr (E2E_OUT,
# E2E_ERR): a name the command made up, such as a mktemp folder.
fe_mask_output() {
  local m
  while IFS= read -r m; do
    fe_mask_back "$m" "$2"
  done < <(printf '%s\n%s\n' "${E2E_OUT:-}" "${E2E_ERR:-}" | grep -oE "$1" | LC_ALL=C sort -u)
}

# fe_mask_random <path> — register masks for the random part of a mktemp
# name (what follows its last .), as written, in lower case and in upper
# case, as XXXXXX: a test that writes the path in another case or with each
# / as - keeps the random part, which no mask of the whole path matches.
fe_mask_random() {
  local r="${1##*.}"
  [ -n "$r" ] && [ "$r" != "$1" ] || return 0
  fe_mask_text "$r" XXXXXX
  fe_mask_text "$(printf '%s' "$r" | tr '[:upper:]' '[:lower:]')" XXXXXX
  fe_mask_text "$(printf '%s' "$r" | tr '[:lower:]' '[:upper:]')" XXXXXX
}

# fe_mask_intents <n | folder> — for each comment intent in job issue-<n>'s
# outbox (or in <folder>/outbox, with <folder>/events.jsonl: a P9 probe
# folder) not checked yet in this scenario: compute its sha256 here, from the
# item's argv and its body file (plan 2.2: the argv elements each followed by
# a NUL, then the body), expect it to equal the item's sha256 and the sha256
# of the intent_recorded line for that id, and mask it in the artifact as
# <sha256 of <id>>, also in what the artifact already holds. An intent whose
# item's sha256 is masked already was checked by an earlier call, before a
# scenario could edit it on purpose. A comment's argv names its body file's
# scratch path, so its sha256 differs per run; other kinds' do not, and are
# left.
fe_mask_intents() {
  local j line id rec sha
  case "$1" in
    */*) j="$1" ;;
    *) j="$(fe_factory_dir)/jobs/issue-$1" ;;
  esac
  [ -d "$j/outbox" ] || return 0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    read -r id rec sha <<<"$line"
    grep -qF "$rec	" "$E2E_DIR/masks" 2>/dev/null && continue
    e2e_expect_equal "$sha $sha" "$rec $(jq -r --arg i "$id" 'select(.type == "intent_recorded" and .id == $i) | .sha256' "$j/events.jsonl" 2>&1 | tail -n 1)" \
      "intent $id: the item's sha256 and its intent_recorded line's, against the sha256 of its argv and body computed here"
    fe_mask_back "$sha" "<sha256 of $id>"
  done < <("$(fe_python)" -I -c 'import glob, hashlib, json, os, sys
for f in sorted(glob.glob(os.path.join(sys.argv[1], "*.json"))):
    try:
        it = json.load(open(f))
        if it.get("kind") != "comment" or not it.get("body_file"):
            continue
        body = open(os.path.join(sys.argv[1], it["body_file"]), "rb").read()
        sha = hashlib.sha256(b"\0".join(a.encode("utf-8") for a in it["argv"]) + b"\0" + body).hexdigest()
    except Exception:
        continue
    print(it.get("id"), it.get("sha256"), sha)' "$j/outbox")
}

# fe_mask_hashes [text] — each sha256 (64 hex) in the text (default: the last
# command's stdout and stderr) that the scenario has not masked yet is
# masked in the artifact (also in what it already holds) as <sha256 #k>, k
# counting from 1 in order of first appearance, so equal values keep equal
# tokens. For a file whose
# scenarios compute an intent's sha256 themselves (plan 2.2) and print it,
# then compare the engine's output with it: a comment intent's sha256 covers
# its body file's scratch path and differs per run, and the expectations
# compare the values themselves.
fe_mask_hashes() {
  local h k
  k=$(grep -c '<sha256 #' "$E2E_DIR/masks" 2>/dev/null) || k=0
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    grep -qF "$h	" "$E2E_DIR/masks" 2>/dev/null && continue
    k=$((k + 1))
    fe_mask_back "$h" "<sha256 #$k>"
  done < <(if [ $# -gt 0 ]; then printf '%s\n' "$1"; else printf '%s\n%s\n' "${E2E_OUT:-}" "${E2E_ERR:-}"; fi \
    | grep -oE '[0-9a-f]{64}' | awk '!seen[$0]++')
}

# fe_mask_approval — after the approval step (probe --environment
# --approve-launch-context): expect its LAUNCH_CONTEXT_APPROVED line in the
# last command's stdout to name the launchd_sha256 and cron_sha256 the probe
# record's launch_context_approval holds, and mask both in the artifact (also
# in what it already holds) as <launchd sha256> and <cron sha256>: the texts
# they hash name scratch paths, so they differ per run.
fe_mask_approval() {
  local rec l c
  rec="$(fe_factory_dir)/probes.json"
  l=$(jq -r '.launch_context_approval.launchd_sha256 // empty' "$rec" 2>/dev/null)
  c=$(jq -r '.launch_context_approval.cron_sha256 // empty' "$rec" 2>/dev/null)
  fe_mask_back "$l" "<launchd sha256>"
  fe_mask_back "$c" "<cron sha256>"
  e2e_expect_equal "LAUNCH_CONTEXT_APPROVED launchd_sha256=$l cron_sha256=$c" \
    "$(printf '%s\n' "${E2E_OUT:-}" | grep '^LAUNCH_CONTEXT_APPROVED ' | sed -n 1p)" \
    "the approval step's line names the sha256s its record holds"
}

# _fe_in_scratch <command...> — run a command in the scratch environment in
# the foreground, its output as the command's own. For the helpers' own
# git and Python steps.
_fe_in_scratch() {
  _fe_need_repo || return 97
  ( _fe_scratch_env || exit 97; "$@" )
}

# fe_factory_dir — print F, the scratch main checkout's factory directory:
# <parent of the common git directory>/<runtime dir>/factory.
fe_factory_dir() {
  local common rt
  _fe_need_repo || return 97
  common=$(_fe_in_scratch git rev-parse --path-format=absolute --git-common-dir) || return 1
  rt=$(_fe_in_scratch "$E2E_ACTIVE_PLUGIN/bin/flow-runtime-dir.sh" 2>/dev/null) || rt=.flow
  printf '%s/%s/factory\n' "$(dirname -- "$common")" "${rt:-.flow}"
}

# fe_record [python statements] — write a valid F/probes.json naming
# fe_python, and the pointer <common git dir>/flow-factory-path holding F.
# Every probe group, entry and part is stamped with claude 2.1.325 (Claude
# Code), model claude-opus-5-5 (platform and interactive groups), the gh
# stub's version, the real git's version and fe_python's realpath and
# version; every result is go except P8, which never ran. The platform group,
# P16 and its parts carry keyed_on.worker_settings_sha256, the plugin under
# test's worker_settings_fingerprint(). The environment group, P3 and its
# parts carry keyed_on.worker_token_sha256, FE_TOKEN's prefix (plan 1c B9
# step 6); P3 has no facts.worker_token, so the automatic environment re-run
# sends no write check (fe_record_token_check adds one). sessions_root is
# the scratch $HOME/.local/state, where a session's hook, run with the
# scratch HOME and no XDG_STATE_HOME, writes its mode records; no worker_area
# is written, so the first area call records the area (and sessions_root
# again). The probes and
# their parts are those of docs/flow-factory/probes.json. The statements edit
# the dict d before it is written. Also gives the scratch repository its local
# origin (fe_origin_local) when it has no origin or already has that one; an
# origin a scenario set itself is kept.
fe_record() { _fe_record "$(fe_python)" "${1:-}"; }

# fe_record_link [python statements] — fe_record, but the record names
# $E2E_DIR/py/python3.14, a link to fe_python, so a scenario can remove it.
fe_record_link() {
  mkdir -p "$E2E_DIR/py"
  ln -sfn "$(fe_python)" "$E2E_DIR/py/python3.14"
  _fe_record "$E2E_DIR/py/python3.14" "${1:-}"
}

# fe_record_edit <python statements on d> — edit the scratch record
# $(fe_factory_dir)/probes.json in place with fe_python.
fe_record_edit() {
  local rec
  rec="$(fe_factory_dir)/probes.json" || return 1
  if ! _fe_in_scratch "$(fe_python)" -I - "$rec" "$1" <<'PY'
import json, os, sys
path, edits = sys.argv[1:3]
with open(path, encoding="utf-8") as f:
    d = json.load(f)
exec(edits)
with open(path + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(path + ".t", path)
PY
  then
    _e2e_result fail "fe_record_edit edited $rec"
    return 1
  fi
  printf 'probe record edited: %s\n' "$1" | fe_art
}

# fe_record_token_check <url> [<repo>] — give P3 the facts the automatic
# environment re-run's write check reads: facts.worker_token.repo (default
# flow-e2e/scratch) and .api, the URL (plan 1c B9 step 6).
fe_record_token_check() {
  fe_record_edit "d['probes']['P3']['facts'] = {'worker_token': {'repo': '${2:-flow-e2e/scratch}', 'api': '$1'}}"
}

# fe_record_context [--path <PATH>] <launchd|cron> [other] [--tool-changed]
# — key the scratch record to the launch context a fe_detached call (or a
# fe_session_stub call) that follows will compute (plan 1c B17 step 7): the
# environment group's keyed_on and P13's entry, and each of its parts, get
# the context, the sha256 of the product's plist or cron text
# (launch_context_texts) and the PATH, with the tool and interpreter keys
# that call will find (tool_versions, as P13 records them), computed by the
# plugin under test in the scratch environment (fixture setup, not an
# expected value). --path gives that call's PATH, when it sets one; P13's
# result is go. With other the hash is of a different text; with
# --tool-changed P13's own timeout_path (entry and parts) is another path, so
# the call re-runs P13 in a context the record already holds.
fe_record_context() {
  local path="" ctx other="" tool=""
  if [ "${1:-}" = --path ]; then path="$2"; shift 2; fi
  ctx="$1"; shift
  while [ $# -gt 0 ]; do
    case "$1" in other) other=1 ;; --tool-changed) tool=1 ;; esac
    shift
  done
  if ! _fe_in_scratch env ${path:+PATH="$path"} "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin" "$ctx" "$other" "$tool" 2> "$E2E_DIR/fe-record-context.err" <<'PY'
import hashlib, json, os, sys
bin_dir, ctx, other, tool = sys.argv[1:5]
sys.path.insert(0, bin_dir)
import _flow_factory as ff
import _flow_factory_jobs as jobs
paths = jobs.resolve(create=False)
wanted = dict(ff.tool_versions(ff.find_tools()), interpreter=os.path.realpath(sys.executable))
wanted.update(ff.launch_context_keys(ctx, paths.main, paths.fdir))
if other:
    wanted["launch_context_sha256"] = hashlib.sha256(b"another plist").hexdigest()
rec_path = os.path.join(paths.fdir, "probes.json")
with open(rec_path, encoding="utf-8") as f:
    d = json.load(f)
d["groups"]["environment"]["keyed_on"].update(wanted)
own = dict(wanted)
if tool:
    own["timeout_path"] = "/elsewhere/bin/timeout"
p13 = d["probes"]["P13"]
p13["result"] = "go"
p13["keyed_on"] = dict(own)
for part in (p13.get("parts") or {}).values():
    part["result"] = "go"
    part["keyed_on"] = dict(own)
with open(rec_path + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(rec_path + ".t", rec_path)
PY
  then
    _e2e_result fail "fe_record_context $ctx${other:+ other}${tool:+ --tool-changed} keyed the record ($(tail -n 3 "$E2E_DIR/fe-record-context.err" | tr '\n' ' '))"
    return 1
  fi
  printf 'probe record keyed to the %s context%s%s%s\n' "$ctx" "${path:+ (a given PATH)}" "${other:+, another hash}" \
    "${tool:+, P13 under another timeout path}" | fe_art
}

# fe_record_approval [--path <PATH>] [other] [--age <s>] — write the record's
# launch_context_approval for the scratch environment (or the given PATH):
# launchd_sha256 and cron_sha256 of the product's texts, written_at now (or
# <s> seconds ago), as the approval step writes it (fixture setup). With
# other, hashes of a different text.
fe_record_approval() {
  local path="" other="" age=""
  if [ "${1:-}" = --path ]; then path="$2"; shift 2; fi
  while [ $# -gt 0 ]; do
    case "$1" in other) other=1 ;; --age) age="$2"; shift ;; esac
    shift
  done
  if ! _fe_in_scratch env ${path:+PATH="$path"} "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin" "$other" "${age:-0}" 2> "$E2E_DIR/fe-record-approval.err" <<'PY'
import hashlib, json, os, sys, time
bin_dir, other, age = sys.argv[1:4]
sys.path.insert(0, bin_dir)
import _flow_factory as ff
import _flow_factory_jobs as jobs
paths = jobs.resolve(create=False)
plist, cron = ff.launch_context_texts(paths.main, paths.fdir)
if other:
    plist, cron = plist + "other", cron + "other"
rec_path = os.path.join(paths.fdir, "probes.json")
with open(rec_path, encoding="utf-8") as f:
    d = json.load(f)
d["launch_context_approval"] = {
    "launchd_sha256": hashlib.sha256(plist.encode()).hexdigest(),
    "cron_sha256": hashlib.sha256(cron.encode()).hexdigest(),
    "written_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - int(age)))}
with open(rec_path + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(rec_path + ".t", rec_path)
PY
  then
    _e2e_result fail "fe_record_approval wrote the approval ($(tail -n 3 "$E2E_DIR/fe-record-approval.err" | tr '\n' ' '))"
    return 1
  fi
  printf 'launch-context approval written%s%s\n' "${other:+ for another text}" "${age:+, $age s old}" | fe_art
}

_fe_record() {
  local named="$1" edits="$2" fdir gitv common
  _fe_need_repo || return 97
  fdir=$(fe_factory_dir) || return 1
  mkdir -p "$fdir"
  [ -f "$fdir/.gitignore" ] || printf '*\n' > "$fdir/.gitignore"
  gitv=$(_fe_in_scratch git --version | sed -n 1p)
  case "$(_fe_in_scratch git remote get-url origin 2>/dev/null)" in
    ''|"$E2E_DIR/origin.git") fe_origin_local || return 1 ;;
  esac
  common=$(_fe_in_scratch git rev-parse --path-format=absolute --git-common-dir) || return 1
  printf '%s\n' "$fdir" > "$common/flow-factory-path"
  if ! _fe_in_scratch "$(fe_python)" -I - "$REPO_ROOT/docs/flow-factory/probes.json" "$fdir/probes.json" \
      "$named" "$gitv" "$edits" "$E2E_HOME/.local/state" "$E2E_ACTIVE_PLUGIN" "$FE_TOKEN" <<'PY'
import hashlib, json, os, platform, sys
base, dst, named, gitv, edits, sessions, plugin, token = sys.argv[1:9]
real = os.path.realpath(sys.executable)
common = {"claude_version": "2.1.325 (Claude Code)", "gh_version": "gh version 2.101.0 (2026-09-15)",
          "git_version": gitv, "interpreter": real, "interpreter_version": platform.python_version()}
keyed = {g: dict(common) for g in ("platform", "interactive", "environment", "github_write")}
for g in ("platform", "interactive"):
    keyed[g]["model"] = "claude-opus-5-5"
at = "2026-11-16T00:00:00Z"
with open(base, encoding="utf-8") as f:
    src = json.load(f)
d = {"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryProbes", "interpreter": named, "sessions_root": sessions,
     "groups": {g: {"keyed_on": dict(k), "ran_at": at} for g, k in keyed.items()},
     "probes": {}, "spend": {"cap_usd": 25, "spent_usd": 0}}
for pid, p in sorted(src["probes"].items()):
    if p.get("result") == "not_run" and not p.get("parts"):
        d["probes"][pid] = {k: p[k] for k in ("group", "result", "reason", "stand_in", "evidence", "cost_usd",
                                               "github_writes", "fallback") if k in p}
        continue
    entry = {"group": p["group"], "result": "go", "reason": "fe_record fixture", "stand_in": False,
             "evidence": "evidence/%s" % pid, "cost_usd": 0, "github_writes": [],
             "keyed_on": dict(keyed[p["group"]]), "ran_at": at}
    if p.get("parts"):
        entry["parts"] = {n: {"result": "go", "reason": "fe_record fixture", "keyed_on": dict(keyed[p["group"]]),
                              "ran_at": at} for n in p["parts"]}
    d["probes"][pid] = entry
# The worker settings fingerprint P16 records (plan B8 step 7), from the
# plugin under test's builder, so a worker launch is not refused
# worker_settings_changed; none when the plugin has no fingerprint.
sys.path.insert(0, os.path.join(plugin, "bin"))
try:
    import _flow_factory as p0
    fp = p0.worker_settings_fingerprint()
except (ImportError, AttributeError):
    fp = None
if fp:
    d["groups"]["platform"]["keyed_on"]["worker_settings_sha256"] = fp
    p16 = d["probes"].get("P16") or {}
    if isinstance(p16.get("keyed_on"), dict):
        p16["keyed_on"]["worker_settings_sha256"] = fp
    for part in (p16.get("parts") or {}).values():
        if isinstance(part.get("keyed_on"), dict):
            part["keyed_on"]["worker_settings_sha256"] = fp
# The read-only token P3 checked (plan 1c B9), for a plugin whose probe_keys
# keeps the key for P3.
try:
    token_key = p0.WORKER_TOKEN_KEY
except (NameError, AttributeError):
    token_key = None
if token_key:
    tfp = hashlib.sha256(token.encode("utf-8")).hexdigest()[:16]
    d["groups"]["environment"]["keyed_on"][token_key] = tfp
    p3 = d["probes"].get("P3") or {}
    for e in [p3] + list((p3.get("parts") or {}).values()):
        if isinstance(e.get("keyed_on"), dict):
            e["keyed_on"][token_key] = tfp
exec(edits)
with open(dst + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(dst + ".t", dst)
PY
  then
    _e2e_result fail "fe_record wrote $fdir/probes.json"
    return 1
  fi
  printf 'probe record: fe_record naming %s%s\n' "$named" "${edits:+, edited by: $edits}" | _e2e_art
}

# fe_origin_local [<branch>] — make $E2E_DIR/origin.git a bare repository and
# the scratch repository's origin, so nothing a scenario runs can fetch from
# or push to the network. When the scratch repository has a commit, set
# <branch> (default main) there to its HEAD, fetch it, and point origin/HEAD
# at it. Set remote.origin.gh-resolved to the world's repo when FE_WORLD names
# a world, else flow-e2e/scratch: the engine names the repository from it,
# and a local URL names none. A second call is harmless, and after a new
# commit it moves origin/<branch> to it, whatever was there before.
fe_origin_local() {
  local branch="${1:-main}" origin="$E2E_DIR/origin.git" repo=""
  _fe_need_repo || return 97
  [ -n "${FE_WORLD:-}" ] && [ -f "$FE_WORLD" ] && repo=$(jq -r '.repo // empty' "$FE_WORLD" 2>/dev/null)
  [ -n "$repo" ] || repo=flow-e2e/scratch
  if ! { [ -d "$origin" ] || _fe_in_scratch git init -q --bare "$origin"; } \
      || ! { _fe_in_scratch git remote set-url origin "$origin" 2>/dev/null \
             || _fe_in_scratch git remote add origin "$origin"; } \
      || ! _fe_in_scratch git config remote.origin.gh-resolved "$repo"; then
    _e2e_result fail "fe_origin_local made $origin the scratch repository's origin"
    return 1
  fi
  if _fe_in_scratch git rev-parse -q --verify HEAD >/dev/null; then
    # The bare repository fetches the scratch HEAD and its branch is set to
    # it: a push would refuse a branch whose history the scenario rewrote.
    if ! _fe_in_scratch git --git-dir="$origin" fetch -q "$E2E_REPO" HEAD \
        || ! _fe_in_scratch git --git-dir="$origin" update-ref "refs/heads/$branch" FETCH_HEAD \
        || ! _fe_in_scratch git fetch -q origin \
        || ! _fe_in_scratch git remote set-head origin "$branch" >/dev/null; then
      _e2e_result fail "fe_origin_local set origin/$branch to the scratch HEAD"
      return 1
    fi
  fi
  printf 'origin: the local bare repository origin.git, branch %s, gh-resolved %s\n' "$branch" "$repo" | _e2e_art
}

# The world of the factory gh stub (engine/gh_world.py has its layout). Each
# fe_world_* helper but fe_world_posts edits $FE_WORLD with jq, prints
# nothing, and writes one line to the artifact. A <role> is a role_name
# (none, read, triage, write, maintain, admin), status:<http code>, or - for
# no permission entry; an <actor> of - is a deleted account (null).
_FE_WORLD_DEFS='
def actor($a): if $a == "-" then null else {login: $a, type: "User"} end;
def perm($l; $r):
  if $l == "-" or $r == "-" then .
  elif ($r | startswith("status:")) then .permissions[$l] = {status: ($r[7:] | tonumber)}
  else .permissions[$l] = {role_name: $r, permission: (({admin: "admin", maintain: "write", write: "write",
                           triage: "read", read: "read", none: "none"})[$r] // $r)} end;
def next_event: ([.events[]?[]?.id] | max // 0) + 1;
'
_fe_world() {
  local what="$1"
  shift
  if [ -z "${FE_WORLD:-}" ] || [ ! -f "$FE_WORLD" ]; then
    _e2e_result fail "$what: no world file; call fe_world_new first"
    return 1
  fi
  if ! jq "$@" "$FE_WORLD" > "$FE_WORLD.t"; then
    rm -f "$FE_WORLD.t"
    _e2e_result fail "$what edited the world file"
    return 1
  fi
  mv "$FE_WORLD.t" "$FE_WORLD"
  printf 'world: %s\n' "$what" | _e2e_art
}

# fe_world_new <engine_login> <owner/name> — write an empty world at
# $E2E_DIR/world.json, export FE_WORLD, and set remote.origin.gh-resolved to
# <owner/name> in the scratch repository, so the sync names the world's
# repository whether fe_record ran before or after. Not inside $(...): the
# export must reach the scenario's shell.
fe_world_new() {
  _fe_need_repo || return 97
  FE_WORLD="$E2E_DIR/world.json"
  export FE_WORLD
  jq -n --arg l "$1" --arg r "$2" '{engine_login: $l, actor_types: {}, repo: $r, default_branch: "main",
    issues: {}, events: {}, comments: {}, edits: {}, permissions: {}, pulls: [], next_id: 1,
    knobs: {die_after_post: false, list_fails: [], permission_fails: [], post_fails: false,
            "drop-answer-once": false, "answer-status-once": null, "create-head-once": null,
            "head-branch-required": false}, posts: []}' > "$FE_WORLD"
  _fe_in_scratch git config remote.origin.gh-resolved "$2" \
    || { _e2e_result fail "fe_world_new set remote.origin.gh-resolved"; return 1; }
  printf 'world: fe_world_new %s %s\n' "$1" "$2" | _e2e_art
}

# fe_world_issue <n> <title> <body> [state] — issue n (open unless a state is
# given), by issue-author, with no labels or assignees; replaces an issue n.
fe_world_issue() {
  _fe_world "fe_world_issue $1 $2 ${4:-open}" --arg n "$1" --arg t "$2" --arg b "$3" --arg s "${4:-open}" '
    .issues[$n] = {state: $s, state_reason: (if $s == "closed" then "completed" else null end), title: $t,
                   body: $b, labels: [], assignees: [], author: "issue-author", created_at: "2026-11-16T00:00:00Z",
                   updated_at: "2026-11-16T00:00:00Z", closed_by: null}
    | .events[$n] //= [] | .comments[$n] //= []'
}

# fe_world_label <n> <label> <actor> <role> <time> [unlabeled] — a labeled (or
# unlabeled) event by the actor, the label added to (removed from) the issue,
# and the actor's permission.
fe_world_label() {
  _fe_world "fe_world_label $*" --arg n "$1" --arg l "$2" --arg a "$3" --arg r "$4" --arg t "$5" \
    --arg u "${6:-}" "$_FE_WORLD_DEFS"'
    (if $u == "unlabeled" then "unlabeled" else "labeled" end) as $ev
    | next_event as $id
    | .issues[$n].labels |= (if $ev == "unlabeled" then map(select(. != $l))
                             elif index([$l]) then . else . + [$l] end)
    | .events[$n] = ((.events[$n] // []) + [{id: $id, event: $ev, label: $l, actor: actor($a), created_at: $t}])
    | perm($a; $r)'
}

# fe_world_comment <n> <id> <author> <role> <time> <body> — a comment (one
# with the same id is replaced), kept in id order, and the author's
# permission.
fe_world_comment() {
  _fe_world "fe_world_comment $1 $2 $3 $4 $5" --arg n "$1" --argjson id "$2" --arg a "$3" --arg r "$4" \
    --arg t "$5" --arg b "$6" "$_FE_WORLD_DEFS"'
    .comments[$n] = (((.comments[$n] // []) | map(select(.id != $id)))
                     + [{id: $id, author: actor($a), created_at: $t, updated_at: $t, body: $b}] | sort_by(.id))
    | perm($a; $r)'
}

# fe_world_edit <issue:<n>|comment:<id>> <editor or -> <time> — an edit of
# the issue body or a comment, for the GraphQL edit fields (newest first).
fe_world_edit() {
  _fe_world "fe_world_edit $*" --arg k "$1" --arg e "$2" --arg t "$3" '
    .edits[$k] = ((.edits[$k] // []) + [{editor: (if $e == "-" then null else $e end), edited_at: $t, diff: ""}]
                  | sort_by(.edited_at) | reverse)'
}

# fe_world_rename <n> <actor or -> <role> <time> <new title> — a renamed event
# from the current title to the new one, the new title set, and the actor's
# permission.
fe_world_rename() {
  _fe_world "fe_world_rename $1 $2 $3 $4" --arg n "$1" --arg a "$2" --arg r "$3" --arg t "$4" --arg to "$5" \
    "$_FE_WORLD_DEFS"'
    next_event as $id
    | .events[$n] = ((.events[$n] // []) + [{id: $id, event: "renamed", actor: actor($a), created_at: $t,
                                              rename: {from: .issues[$n].title, to: $to}}])
    | .issues[$n].title = $to
    | perm($a; $r)'
}

# fe_world_perm <login> <role_name | status:<code>> — the login's answer from
# the permission endpoint; a role_name also sets GitHub's legacy permission
# field (triage as read, maintain as write).
fe_world_perm() {
  _fe_world "fe_world_perm $*" --arg l "$1" --arg r "$2" "$_FE_WORLD_DEFS"'perm($l; $r)'
}

# fe_world_actor_type <login> <User|Bot> — the type every actor and author of
# that login is given.
fe_world_actor_type() {
  _fe_world "fe_world_actor_type $*" --arg l "$1" --arg t "$2" '.actor_types[$l] = $t'
}

# fe_world_close <n> <actor or -> <role> <time> [reason] — the issue closed by
# the actor (reason completed unless given), a closed event, and the actor's
# permission.
fe_world_close() {
  _fe_world "fe_world_close $*" --arg n "$1" --arg a "$2" --arg r "$3" --arg t "$4" \
    --arg why "${5:-completed}" "$_FE_WORLD_DEFS"'
    next_event as $id
    | .issues[$n] += {state: "closed", state_reason: $why, closed_by: actor($a), updated_at: $t}
    | .events[$n] = ((.events[$n] // []) + [{id: $id, event: "closed", actor: actor($a), created_at: $t}])
    | perm($a; $r)'
}

# fe_world_pull <number> <head ref> <author> <role> <body> [cross | cross:<owner/name>]
# — an open pull request (one with the same number is replaced; from a fork
# when the last argument is cross, named outside-fork/<name>, or the fork
# <owner/name> given after cross:), with no head_sha (its head then reads the
# branch on the bare origin beside the world file), and the author's
# permission.
fe_world_pull() {
  _fe_world "fe_world_pull $1 $2 $3 $4 ${6:-}" --argjson num "$1" --arg h "$2" --arg a "$3" --arg r "$4" \
    --arg b "$5" --arg c "${6:-}" "$_FE_WORLD_DEFS"'
    .pulls = (((.pulls // []) | map(select(.number != $num)))
              + [{number: $num, head_ref: $h, body: $b, state: "open", author: $a,
                  isCrossRepository: ($c == "cross" or ($c | startswith("cross:")))}
                 + (if ($c | startswith("cross:")) then {head_repo: $c[6:]} else {} end)])
    | perm($a; $r)'
}

# fe_world_knob <name> <json value> — one of the knobs of engine/gh_world.py
# (a string value is given with its quotes: fe_world_knob create-head-once
# '"<sha>"').
fe_world_knob() {
  _fe_world "fe_world_knob $*" --arg k "$1" --argjson v "$2" '.knobs[$k] = $v'
}

# The marker helpers below (plan 1f W1-3) add or change a review, a PR
# conversation comment or an inline comment of PR <pr>. A new item gets the
# world's next id (next_id, raised past every comment, review and inline id,
# as the stub numbers what it stores), is stamped with the world's now (else
# 2026-11-16T00:00:00Z), and its id is left in FE_WORLD_LAST_ID; like the
# other helpers they print nothing, so call them outside $(...).
_FE_WORLD_ID_DEFS='
def next_item_id: ([(.next_id // 1)] + [(.comments // {})[][]?.id + 1] + [(.reviews // {})[][]?.id + 1]
                   + [(.inline // {})[][]?.id + 1]) | max;
def stamp: (.now // "2026-11-16T00:00:00Z");
'
_fe_world_next_id() {
  FE_WORLD_LAST_ID=$(jq "$_FE_WORLD_ID_DEFS"'next_item_id' "$FE_WORLD" 2>/dev/null) || FE_WORLD_LAST_ID=""
}

# fe_world_review <pr> <login> <body> — a COMMENTED review of PR <pr> by
# <login>.
fe_world_review() {
  _fe_world_next_id
  _fe_world "fe_world_review $1 $2" --arg n "$1" --arg a "$2" --arg b "$3" "$_FE_WORLD_ID_DEFS"'
    next_item_id as $id
    | .reviews[$n] = ((.reviews[$n] // []) + [{id: $id, author: {login: $a, type: "User"}, body: $b,
                                                state: "COMMENTED", submitted_at: stamp}])
    | .next_id = $id + 1'
}

# fe_world_pr_comment <pr> <login> <body> — a conversation comment on PR <pr>
# (kept with issue comments, under the PR number) by <login>.
fe_world_pr_comment() {
  _fe_world_next_id
  _fe_world "fe_world_pr_comment $1 $2" --arg n "$1" --arg a "$2" --arg b "$3" "$_FE_WORLD_ID_DEFS"'
    next_item_id as $id
    | .comments[$n] = ((.comments[$n] // []) + [{id: $id, author: {login: $a, type: "User"}, created_at: stamp,
                                                  updated_at: stamp, body: $b}])
    | .next_id = $id + 1'
}

# fe_world_inline <pr> <login> <body> [path] [in_reply_to id] — an inline
# review comment on PR <pr> by <login>, on <path> (default README.md), a
# reply to the inline comment <in_reply_to id> when one is given.
fe_world_inline() {
  _fe_world_next_id
  _fe_world "fe_world_inline $1 $2 ${4:-README.md} ${5:-}" --arg n "$1" --arg a "$2" --arg b "$3" \
    --arg p "${4:-README.md}" --arg r "${5:-}" "$_FE_WORLD_ID_DEFS"'
    next_item_id as $id
    | .inline[$n] = ((.inline[$n] // []) + [{id: $id, author: {login: $a, type: "User"}, path: $p, body: $b,
                                              in_reply_to_id: (if $r == "" then null else ($r | tonumber) end),
                                              created_at: stamp, updated_at: stamp}])
    | .next_id = $id + 1'
}

# fe_world_assoc <login> <association> — the author_association every
# comment, review and inline comment by <login> is answered with (OWNER,
# MEMBER, COLLABORATOR, CONTRIBUTOR, NONE and the rest). Without an entry
# the engine login is OWNER and any other login NONE.
fe_world_assoc() {
  _fe_world "fe_world_assoc $*" --arg l "$1" --arg s "$2" '.associations[$l] = $s'
}

# fe_world_patch <review|comment|inline> <id> <body> — the stored body of
# that item replaced, as an edit on GitHub would leave it (a person's edit;
# the stub's own PUT and PATCH endpoints are the engine-side way).
fe_world_patch() {
  _fe_world "fe_world_patch $1 $2" --arg k "$1" --argjson id "$2" --arg b "$3" '
    ({review: "reviews", comment: "comments", inline: "inline"})[$k] as $f
    | if $f == null then error("fe_world_patch: unknown kind " + $k) else . end
    | .[$f] |= ((. // {}) | map_values(map(if .id == $id then .body = $b else . end)))'
}

# fe_world_delete <review|comment|inline> <id> — that item removed from the
# world (a review's stale case: GitHub's API deletes only pending reviews).
fe_world_delete() {
  _fe_world "fe_world_delete $1 $2" --arg k "$1" --argjson id "$2" '
    ({review: "reviews", comment: "comments", inline: "inline"})[$k] as $f
    | if $f == null then error("fe_world_delete: unknown kind " + $k) else . end
    | .[$f] |= ((. // {}) | map_values(map(select(.id != $id))))'
}

# fe_world_posts — print every write the stub received, one JSON line each.
fe_world_posts() {
  if [ -z "${FE_WORLD:-}" ] || [ ! -f "$FE_WORLD" ]; then
    _e2e_result fail "fe_world_posts: no world file; call fe_world_new first"
    return 1
  fi
  jq -c '.posts[]' "$FE_WORLD"
}

# fe_ready_sync <n> <pr> <head sha> [pair] — the ready-sync setup (#359 plan
# W4-1) for job issue-<n>-j1, which the scenario seeded first with fe_job in
# ready, with pr <pr> and head_sha <head sha> set through its edits, in a
# world it made first with fe_world_new (the helper reads the engine login
# from it; fe_world_issue and fe_world_pull replace an entry of the same
# number, so an issue or PR the scenario added already is not doubled): a sync
# on every pass (flow.factory.syncIntervalSeconds 0 in the scratch user
# settings), so the issue facts (ready, github_change) reads are computed;
# issue <n> in the world with no comment and no close event; PR <pr> open,
# not merged, its head <head sha>. With pair, the engine login also posts
# one review marker and one resolution marker on the PR (association
# OWNER, the world's default for it), and J/round-<r>/ledger.json (r the
# job's round, null read as 0) holds their two entries, each with the id
# the world gave the item, the sha256 of the body the world serves and the
# four lists merge's count gives (all empty), so agreement holds
# (design-step F-13, F-16). Without pair the world holds no marker and the
# job no ledger, which is agreement too.
fe_ready_sync() {
  local n="$1" pr="$2" head="$3" pair="${4:-}" u="$E2E_HOME/.claude/settings.flow.json" cur='{}' login fdir
  local rbody sbody rid sid
  [ -f "$u" ] && cur=$(cat "$u")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c '.flow.factory.syncIntervalSeconds = 0')"
  fe_world_issue "$n" "Add a port setting" "The service needs a port setting."
  fe_world_pull "$pr" "feature/issue-$n-x-2" "$(jq -r .engine_login "$FE_WORLD")" write "Closes #$n"
  _fe_world "fe_ready_sync: PR $pr's head" --argjson num "$pr" --arg h "$head" \
    '.pulls |= map(if .number == $num then .head_sha = $h | .state = "open" | .merged = false else . end)'
  [ "$pair" = pair ] || return 0
  login=$(jq -r .engine_login "$FE_WORLD")
  rbody="<!-- FLOW_FACTORY job=issue-$n-j1 event=issue-$n-j1-27-1 -->
The review found nothing to fix.
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->"
  sbody="<!-- FLOW_FACTORY job=issue-$n-j1 event=issue-$n-j1-27-2 -->
Nothing to resolve.
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"
  fe_world_review "$pr" "$login" "$rbody"
  rid=$FE_WORLD_LAST_ID
  fe_world_pr_comment "$pr" "$login" "$sbody"
  sid=$FE_WORLD_LAST_ID
  fdir=$(fe_factory_dir) || return 1
  if ! _fe_in_scratch "$(fe_python)" -I - "$fdir/jobs/issue-$n" "$n" "$head" "$rid" "$sid" "$rbody" "$sbody" <<'PY'
import hashlib, json, os, sys
jdir, n, head, rid, sid, rbody, sbody = sys.argv[1:8]
job = json.load(open(os.path.join(jdir, "job.json"), encoding="utf-8"))
r = job.get("round") if isinstance(job.get("round"), int) else 0
def entry(kind, k, i, body):
    return {"kind": kind, "stage": "review", "round": r, "directive": "issue-%s-j1-review-1" % n,
            "intent": "issue-%s-j1-27-%d" % (n, k), "id": int(i), "head_end": head,
            "sha256": hashlib.sha256(body.encode("utf-8")).hexdigest(), "cycle": 1,
            "findings": [], "resolved": [], "escalated": [], "disputed": [],
            "route": {"risk": "high", "security_runs": 2, "integration": True, "critic": True, "head": head,
                      "basis": "no_gate_record"} if kind == "review" else None}
d = os.path.join(jdir, "round-%d" % r)
os.makedirs(d, exist_ok=True)
with open(os.path.join(d, "ledger.json"), "w", encoding="utf-8") as f:
    json.dump([entry("review", 1, rid, rbody), entry("resolution", 2, sid, sbody)], f, sort_keys=True, indent=2)
    f.write("\n")
PY
  then
    _e2e_result fail "fe_ready_sync wrote job issue-$n's ledger"
    return 1
  fi
  printf 'ready-sync: the engine pair on PR %s (review %s, resolution %s) and its ledger\n' "$pr" "$rid" "$sid" | _e2e_art
}

# _fe_token_setting <json> — the JSON with
# flow.factory.worker.ghTokenKeychainService set to FE_TOKEN_SERVICE, unless
# it names the key already (null included, which leaves it unset).
_fe_token_setting() {
  printf '%s' "$1" | jq -c --arg s "$FE_TOKEN_SERVICE" \
    'if ((.flow.factory.worker // {}) | has("ghTokenKeychainService")) then . else .flow.factory.worker.ghTokenKeychainService = $s end'
}

# fe_settings <json> — the scratch user settings (e2e_user_settings), with
# the harness's Keychain service merged in unless the JSON names the key.
fe_settings() { e2e_user_settings "$(_fe_token_setting "$1")"; }

# fe_enable — set flow.factory.enabled true in the scratch user settings,
# keeping what is there, with the harness's Keychain service merged in unless
# the file names the key.
fe_enable() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(_fe_token_setting "$(printf '%s' "$cur" | jq -c '.flow.factory.enabled = true')")"
}

# fe_job <n> <state> [python statements] — write J/job.json, valid per plan
# 2.3: key issue-<n>-j1, base main, branch feature/issue-<n>-x-2, goal_id issue-<n>-f2,
# worktree $E2E_DIR/area/worktrees/issue-<n> and io_dir
# $E2E_DIR/area/jobs/issue-<n>/io (with in/ and out/), as physical paths. The
# statements edit the dict d before it is written.
fe_job() {
  local n="$1" state="$2" edits="${3:-}" fdir area t
  _fe_need_repo || return 97
  fdir=$(fe_factory_dir) || return 1
  area="$(cd "$E2E_DIR" && pwd -P)/area"
  mkdir -p "$fdir/jobs/issue-$n" "$area/jobs/issue-$n/io/in" "$area/jobs/issue-$n/io/out" "$area/worktrees"
  if ! _fe_in_scratch "$(fe_python)" -I - "$fdir/jobs/issue-$n/job.json" "$n" "$state" "$area" "$edits" <<'PY'
import json, os, sys
dst, n, state, area, edits = sys.argv[1:6]
n = int(n)
at = "2026-11-16T00:00:00Z"
d = {"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryJob", "key": "issue-%d-j1" % n, "issue": n,
     "state": state, "attempt": 0, "stage_launches": {}, "sessions": {}, "holds_slot": False, "directive": None,
     "cost": {"usd_total": 0, "runs": [], "stage_usd": {}, "dearest_turn_usd": 0},
     "created_at": at, "updated_at": at, "vouch_at": None, "base": "main",
     "branch": "feature/issue-%d-x-2" % n, "goal_id": "issue-%d-f2" % n,
     "worktree": os.path.join(area, "worktrees", "issue-%d" % n),
     "io_dir": os.path.join(area, "jobs", "issue-%d" % n, "io")}
exec(edits)
with open(dst + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(dst + ".t", dst)
PY
  then
    _e2e_result fail "fe_job wrote job issue-$n"
    return 1
  fi
  printf 'job: fe_job %s %s%s\n' "$n" "$state" "${edits:+, edited by: $edits}" | fe_art
  t=$(fe_job_tmp "$(jq -r '.io_dir // empty' "$fdir/jobs/issue-$n/job.json" 2>/dev/null)")
  if [ -n "$t" ]; then
    fe_mask_text "$t" "/tmp/ffj-<issue-$n>"
    # Listed now as well as at the exit: a scenario may leave job.json
    # unreadable (la23b), and the exit's listing reads io_dir from it.
    printf '%s\n' "$t" >> "$E2E_ROOT/fe-tmp-seeded"
  fi
  return 0
}

# fe_job_tmp <io_dir> — the job's temp folder the launcher makes for a worker
# (plan 1c B8): /tmp/ffj- and the first 12 hex of the sha256 of the io_dir.
fe_job_tmp() {
  [ -n "$1" ] || return 0
  printf '/tmp/ffj-%s' "$(printf '%s' "$1" | { shasum -a 256 2>/dev/null || sha256sum; } | cut -c1-12)"
}

# fe_job_clone <n> — clone $E2E_REPO into job.json's worktree with
# `git clone --no-hardlinks`, on job.json's branch, then copy the clone's
# .git/config (and config.worktree when present) to J/clone-config/.
fe_job_clone() {
  local n="$1" j wt branch
  _fe_need_repo || return 97
  j="$(fe_factory_dir)/jobs/issue-$n"
  wt=$(jq -r '.worktree // empty' "$j/job.json" 2>/dev/null)
  branch=$(jq -r '.branch // empty' "$j/job.json" 2>/dev/null)
  case "$wt" in "$E2E_ROOT"/*|"$E2E_ROOT_REAL"/*) ;; *)
    _e2e_result fail "fe_job_clone: job issue-$n has a worktree under the scratch root (got '$wt')"; return 1 ;;
  esac
  if ! _fe_in_scratch sh -c '
      git clone -q --no-hardlinks "$1" "$2" && cd "$2" \
      && git config user.email e2e@example.invalid && git config user.name e2e && git config commit.gpgsign false \
      && { [ -z "$3" ] || git checkout -q -B "$3"; }' _ "$E2E_REPO" "$wt" "$branch"; then
    _e2e_result fail "fe_job_clone cloned the scratch repository into $wt"
    return 1
  fi
  mkdir -p "$j/clone-config"
  cp "$wt/.git/config" "$j/clone-config/config"
  [ -f "$wt/.git/config.worktree" ] && cp "$wt/.git/config.worktree" "$j/clone-config/config.worktree"
  printf 'job clone: issue-%s on %s\n' "$n" "${branch:-the default branch}" | _e2e_art
}

# fe_directive <id> [python statements] — write J/directives/<id>.json, valid
# per plan 2.4: a fresh worker directive of the id's stage, cause row "first",
# made in pass p1, with a fixed session id; the statements edit the dict d.
fe_directive() {
  local id="$1" edits="${2:-}" fdir
  _fe_need_repo || return 97
  fdir=$(fe_factory_dir) || return 1
  mkdir -p "$fdir/jobs/${id%%-j*}/directives"
  if ! _fe_in_scratch "$(fe_python)" -I - "$fdir/jobs/${id%%-j*}/directives/$id.json" "$id" "$edits" <<'PY'
import json, os, re, sys
dst, did, edits = sys.argv[1:4]
m = re.match(r"^(issue-([1-9][0-9]*)-j[1-9][0-9]*)-([a-z_]+)-([1-9][0-9]*)$", did)
if not m:
    sys.exit("fe_directive: not a directive id: " + did)
key, issue, stage = m.group(1), int(m.group(2)), m.group(3)
tools = "Bash,Read,Write,Edit,Glob,Grep,Agent,Task,Skill,TaskCreate,TaskUpdate,TaskList,TaskGet".split(",")
d = {"id": did, "job": key, "issue": issue, "kind": "worker", "stage": stage, "start_mode": "fresh",
     "cause_row": "first", "created_in_pass": "p1", "created_at": "2026-11-16T00:00:00Z",
     "session_id": "00000000-0000-4000-8000-%012d" % issue,
     "prompt_template": "templates/factory/%s.prompt.md" % stage, "model": None,
     "timeout_seconds": 3600 if stage == "build" else 1800, "allowed_tools": tools,
     "max_budget_usd": None, "snapshot_ref": None, "started_at": None, "not_started_reason": None}
exec(edits)
with open(dst + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(dst + ".t", dst)
PY
  then
    _e2e_result fail "fe_directive wrote $id"
    return 1
  fi
  printf 'directive: fe_directive %s%s\n' "$id" "${edits:+, edited by: $edits}" | _e2e_art
}

# fe_worker_says [--hooks] [<knob> | <knob>=<content>]... — install the worker
# claude stand-in (worker/claude and claude_platform.py) into $E2E_BIN with
# these knob files beside it: a bare name is an empty file, name=content a
# file holding the content and a newline. The knobs are claude_platform.py's
# (its docstring) plus the stand-in's own (worker/claude's header): the
# worker-* knobs, which may be scoped to a job (<knob>@<job key>) or to a job
# and stage (<knob>@<job key>@<stage>), and claude-version. Only the name may
# not hold a /; the content may (a script, a path, a question naming a path).
# A run that ends with a worker-result success writes its stage's default
# outputs (worker/claude's header lists them) unless worker-outputs=none is
# given; the stand-in finds goal-template.yaml, copied here from
# tests/fixtures/goal/valid.yaml, beside itself.
# A knob file left from an earlier call stays. Without --hooks it also writes
# claude-hooks-only holding __fe_no_hook__, which no hook command contains,
# so the plugin's hooks never run inside the stand-in.
fe_worker_says() {
  local hooks="" k
  cp "$FE_FIXTURES/worker/claude" "$E2E_BIN/claude"
  cp "$FE_FIXTURES/platform/claude_platform.py" "$E2E_BIN/claude_platform.py"
  cp "${E2E_ACTIVE_PLUGIN:-$E2E_PLUGIN_DIR}/bin/_flow_factory_match.py" "$E2E_BIN/_flow_factory_match.py"
  # The goal file the stand-in's default build outputs write is made from
  # it (a plugin copy made by e2e_copy_plugin holds no tests/).
  cp "$FE_FIXTURES/../goal/valid.yaml" "$E2E_BIN/goal-template.yaml"
  chmod +x "$E2E_BIN/claude"
  for k in "$@"; do
    [ "$k" = --hooks ] && { hooks=1; continue; }
    case "${k%%=*}" in
      */*|'') _e2e_result fail "fe_worker_says: a knob name without a /: '${k%%=*}'"; return 1 ;;
    esac
    case "$k" in
      *=*) printf '%s\n' "${k#*=}" > "$E2E_BIN/${k%%=*}" ;;
      *) : > "$E2E_BIN/$k" ;;
    esac
  done
  if [ -n "$hooks" ]; then rm -f "$E2E_BIN/claude-hooks-only"
  else printf '%s\n' "__fe_no_hook__" > "$E2E_BIN/claude-hooks-only"; fi
  printf 'worker stand-in: %s\n' "${*:-no knobs}" | _e2e_art
}

# fe_sandbox_runner [<mode>] — the srt stand-in (fixtures/factory/sandbox:
# srt, srt_standin.py, srt_gate.sh) into $E2E_BIN, which comes first on the
# scenario's PATH, so `shutil.which("srt", path=<that PATH>)` finds it on
# macOS and on Linux. <mode> (unavailable, leak or leak-write) is written to
# srt-mode beside it; none removes the file. Each call it gets is a line of
# $E2E_BIN/sandbox-runner.log, and the settings file of call n is copied to
# $E2E_BIN/sandbox-settings-<n>.json.
fe_sandbox_runner() {
  local f
  for f in srt srt_standin.py srt_gate.sh; do cp "$FE_FIXTURES/sandbox/$f" "$E2E_BIN/$f"; done
  chmod +x "$E2E_BIN/srt"
  if [ -n "${1:-}" ]; then printf '%s\n' "$1" > "$E2E_BIN/srt-mode"; else rm -f "$E2E_BIN/srt-mode"; fi
  printf 'sandbox runner stand-in: srt, mode %s\n' "${1:-normal}" | _e2e_art
}

# fe_judge_says [--cost <usd>] <reply>... — the intake judge's replies, one
# per launch: write judge-result beside the worker claude stand-in, line n
# for launch n. Each <reply> is the judge's schema object, and the line
# written is the claude CLI's --output-format json envelope around it, which
# bin/flow-judge.sh prints unchanged (plan 2.7):
# {"type":"result","subtype":"success","is_error":false,
#  "structured_output":<reply>,"total_cost_usd":<usd>,"session_id":"judge-<n>"},
# <usd> 0.01 unless --cost gives it.
fe_judge_says() {
  local cost=0.01 n=0 r line out=""
  if [ "${1:-}" = --cost ]; then cost="$2"; shift 2; fi
  for r in "$@"; do
    n=$((n + 1))
    if ! line=$(jq -cn --argjson r "$r" --argjson c "$cost" --arg s "judge-$n" \
        '{type: "result", subtype: "success", is_error: false, structured_output: $r, total_cost_usd: $c,
          session_id: $s}'); then
      _e2e_result fail "fe_judge_says: reply $n is not JSON: $r"
      return 1
    fi
    out="$out$line"$'\n'
  done
  printf '%s' "$out" > "$E2E_BIN/judge-result"
  printf 'judge replies (fe_judge_says, cost %s):\n%s' "$cost" "$out" | _e2e_art
}

# fe_judge_raw <line>... — write the lines to judge-result unchanged, one per
# launch, for replies fe_judge_says cannot express (not JSON, is_error true,
# no structured_output, a structured_output that is not an object).
fe_judge_raw() {
  printf '%s\n' "$@" > "$E2E_BIN/judge-result"
  printf 'judge replies (fe_judge_raw):\n' | _e2e_art
  printf '%s\n' "$@" | _e2e_art
}

# _fe_verdict_reset — remove the verdict stand-in's per-call files
# (verdict-launches.log, verdict-exit, verdict-argv/env/stdin-<k>.txt), so k
# counts from the next write.
_fe_verdict_reset() {
  rm -f "$E2E_BIN/verdict-launches.log" "$E2E_BIN/verdict-exit" "$E2E_BIN"/verdict-argv-*.txt \
    "$E2E_BIN"/verdict-env-*.txt "$E2E_BIN"/verdict-stdin-*.txt
}

# fe_verdict_says [--cost <usd>] [--rows <k>] [--criterion <text>] [--exit <n>]
#   <PASS|FAIL|NEEDS-HUMAN-REVIEW>... — the verdict judge's replies, one per
# launch: write verdict-result beside the worker claude stand-in, line k for
# verdict call k. Each line is the claude CLI's --output-format json envelope
# {"type":"result","subtype":"success","is_error":false,"result":<text>},
# with total_cost_usd only when --cost gives it, around a reply of
# references/verdict-output-format.md's shape: a `### Per-Criterion Verdict`
# table of k rows (default 1; --criterion puts its text, unescaped, in row
# 1's Criterion cell), every row PASS for PASS, the first row FAIL or
# NEEDS-HUMAN-REVIEW otherwise, then `### Overall: <X>`. Removes the
# stand-in's per-call verdict files first; --exit then writes n to
# verdict-exit.
fe_verdict_says() {
  local cost="" rows=1 crit="" code="" v out="" line text i cell verdict
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --cost) cost="$2"; shift 2 ;;
      --rows) rows="$2"; shift 2 ;;
      --criterion) crit="$2"; shift 2 ;;
      --exit) code="$2"; shift 2 ;;
      *) break ;;
    esac
  done
  for v in "$@"; do
    case "$v" in PASS|FAIL|NEEDS-HUMAN-REVIEW) ;; *)
      _e2e_result fail "fe_verdict_says: not a verdict: $v"; return 1 ;;
    esac
    text=$'## Verification Verdict\n\n### Per-Criterion Verdict\n\n| # | Criterion | Verdict | Evidence Used | Rationale |\n|---|-----------|---------|---------------|-----------|\n'
    i=1
    while [ "$i" -le "$rows" ]; do
      cell="criterion $i"
      [ "$i" -eq 1 ] && [ -n "$crit" ] && cell="$crit"
      verdict=PASS
      [ "$i" -eq 1 ] && [ "$v" != PASS ] && verdict="$v"
      text="$text| $i | $cell | $verdict | the bundle | checked |"$'\n'
      i=$((i + 1))
    done
    text="$text"$'\n'"### Overall: $v"$'\n'
    if [ -n "$cost" ]; then
      line=$(jq -cn --arg t "$text" --argjson c "$cost" \
        '{type: "result", subtype: "success", is_error: false, result: $t, total_cost_usd: $c}') || return 1
    else
      line=$(jq -cn --arg t "$text" '{type: "result", subtype: "success", is_error: false, result: $t}') || return 1
    fi
    out="$out$line"$'\n'
  done
  _fe_verdict_reset
  printf '%s' "$out" > "$E2E_BIN/verdict-result"
  [ -z "$code" ] || printf '%s\n' "$code" > "$E2E_BIN/verdict-exit"
  printf 'verdict replies (fe_verdict_says%s%s%s%s):\n%s' "${cost:+, cost $cost}" ", rows $rows" \
    "${crit:+, criterion $crit}" "${code:+, exit $code}" "$out" | _e2e_art
}

# fe_verdict_raw [--exit <n>] <line>... — write the lines to verdict-result
# unchanged, one per verdict call (an is_error reply, a reply with two
# `### Overall:` lines), after the same removal as fe_verdict_says.
fe_verdict_raw() {
  local code=""
  if [ "${1:-}" = --exit ]; then code="$2"; shift 2; fi
  _fe_verdict_reset
  printf '%s\n' "$@" > "$E2E_BIN/verdict-result"
  [ -z "$code" ] || printf '%s\n' "$code" > "$E2E_BIN/verdict-exit"
  printf 'verdict replies (fe_verdict_raw%s): %s line(s)\n' "${code:+, exit $code}" "$#" | _e2e_art
}

# fe_write_goal <file> <goal id> <branch> <status> — a whole FlowGoal:
# tests/fixtures/goal/valid.yaml with metadata.id, scope.branch and
# lifecycle.status set and every other key kept (flow-goal-record.sh checks a
# merged goal against goal.schema.json when jsonschema is installed).
fe_write_goal() {
  mkdir -p "$(dirname -- "$1")"
  sed -e "s|^  id: .*|  id: $2|" -e "s|^  branch: .*|  branch: $3|" -e "s|^  status: .*|  status: $4|" \
    "$FE_FIXTURES/../goal/valid.yaml" > "$1"
}

# fe_seed_spec [--criteria <text>...] <clone> <job key> — commit the job's
# three marked sections into the clone's journal (<journal dir>/issue-N.md,
# the main checkout's journal-dir.sh answer): `## Specification` and
# `## Design` with one body line each, `## Factory criteria` with one `- [ ]`
# line per text (default: alpha works); then set job.spec_hash to their D-07
# hash, computed by the engine's fspec.spec_hash (a seeded value, never an
# expected one), and job.spec_commit to that commit. Sets FE_SPEC_COMMIT and
# FE_SPEC_HASH; the commit id is masked in the artifact as <seeded spec
# commit>.
fe_seed_spec() {
  local crits=() clone key n jdir rel j body c
  if [ "${1:-}" = --criteria ]; then
    shift
    while [ "$#" -gt 2 ]; do crits+=("$1"); shift; done
  fi
  [ "${#crits[@]}" -gt 0 ] || crits=("alpha works")
  clone="$1"; key="$2"; n="${key#issue-}"; n="${n%%-*}"
  _fe_need_repo || return 97
  jdir=$(_fe_in_scratch "$E2E_ACTIVE_PLUGIN/bin/journal-dir.sh" 2>/dev/null) || jdir=.decisions
  rel="${jdir:-.decisions}/issue-$n.md"
  body=""
  for c in "${crits[@]}"; do body="$body- [ ] $c"$'\n'; done
  mkdir -p "$clone/$(dirname -- "$rel")"
  printf '# Issue %s\n\n## Specification\n\n<!-- flow-factory job=%s -->\nThe seeded specification.\n\n## Factory criteria\n\n<!-- flow-factory job=%s -->\n%s\n## Design\n\n<!-- flow-factory job=%s -->\nThe seeded design.\n' \
    "$n" "$key" "$key" "$body" "$key" > "$clone/$rel"
  if ! _fe_in_scratch sh -c 'cd "$1" && git add -- "$2" && git -c commit.gpgsign=false commit -q -m "seed spec" -- "$2"' \
      _ "$clone" "$rel"; then
    _e2e_result fail "fe_seed_spec committed $rel in $clone"
    return 1
  fi
  FE_SPEC_COMMIT=$(_fe_in_scratch git -C "$clone" rev-parse HEAD)
  # The commit id holds the commit's time: written as a fixed token.
  fe_mask_text "$FE_SPEC_COMMIT" "<seeded spec commit>"
  j="$(fe_factory_dir)/jobs/issue-$n"
  fe_py "import _flow_factory_spec as S
print(S.spec_hash('$(fe_factory_dir)', '$clone', '$j/clone-config', 'HEAD', $n, '$key'))"
  FE_SPEC_HASH="$E2E_OUT"
  case "$FE_SPEC_HASH" in
    [0-9a-f]*) ;;
    *) _e2e_result fail "fe_seed_spec: spec_hash gave '$FE_SPEC_HASH' ($E2E_ERR)"; return 1 ;;
  esac
  jq --arg h "$FE_SPEC_HASH" --arg c "$FE_SPEC_COMMIT" '.spec_hash = $h | .spec_commit = $c' "$j/job.json" \
    > "$j/job.json.t" && mv "$j/job.json.t" "$j/job.json"
  printf 'seeded spec: %s at the seeded commit, %s criteria\n' "$rel" "${#crits[@]}" | _e2e_art
}

# fe_gh <key> <json | "hang <s>" | "fail <rc> <stderr>"> — the factory gh
# stub's answer for one call (engine/gh describes the key).
fe_gh() {
  mkdir -p "$E2E_BIN/fe-gh"
  printf '%s\n' "$2" > "$E2E_BIN/fe-gh/$1.json"
  printf 'gh stub: %s -> %s\n' "$1" "$2" | _e2e_art
}

# _fe_py_cmd <helper> <arguments...> — set FE_CMD to the command fe_py, fe_e
# or fe_direct runs.
_fe_py_cmd() {
  local helper="$1" fixture
  shift
  case "$helper" in
    fe_py)
      FE_CMD=("$(fe_python)" -E -c "import sys; sys.path.insert(0, '$E2E_ACTIVE_PLUGIN/bin')
$1") ;;
    fe_e)
      fixture="$1"; shift
      case "$fixture" in */*) ;; *) fixture="$FE_FIXTURES/seam/$fixture" ;; esac
      FE_CMD=("$(fe_python)" -E "$FE_FIXTURES/engine_under_test.py" --plugin "$E2E_ACTIVE_PLUGIN" --fixtures "$fixture" "$@") ;;
    fe_direct)
      FE_CMD=("$(fe_python)" -E "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py" "$@") ;;
    *) return 1 ;;
  esac
}

# _fe_run_py <python arguments...> — run "$(fe_python)" -E <arguments> through
# _e2e_exec (the scratch repository and environment), recording the code, its
# arguments and the outcome in the artifact. Sets E2E_OUT, E2E_ERR, E2E_RC.
_fe_run_py() {
  local a code="" shown=""
  _fe_has_repo || { _e2e_exec true; return 0; }
  for a in "$@"; do
    case "$a" in
      *.py) [ -z "$code" ] && [ -f "$a" ] && code="$a" ;;
    esac
  done
  {
    if [ -n "$code" ]; then
      printf 'code: %s\n' "${code#"$E2E_ACTIVE_PLUGIN"/}"
      printf 'code sha256: %s\n' "$(_e2e_sha256 "$code")"
    fi
    for a in "$@"; do shown="$shown${shown:+ }$(printf '%s' "$a" | tr '\n' ';')"; done
    printf 'python -E arguments: %s\n' "$shown"
  } | fe_art
  _e2e_exec "$(fe_python)" -E "$@"
  printf -- '--- expectations\n' | _e2e_art
}

# fe_py <statements> — the isolation driver: the recorded interpreter with
# -E -c, bin/ first on sys.path, in the scratch environment.
fe_py() { _fe_py_cmd fe_py "$1" && _fe_run_py "${FE_CMD[@]:2}"; }

# fe_e <fixture> <subcommand...> — the test entry point E with a seam fixture
# (a path, or a name under fixtures/factory/seam/).
fe_e() { _fe_py_cmd fe_e "$@" && _fe_run_py "${FE_CMD[@]:2}"; }

# fe_direct <subcommand...> — bin/_flow_factory.py run directly.
fe_direct() { _fe_py_cmd fe_direct "$@" && _fe_run_py "${FE_CMD[@]:2}"; }

# fe_bg <tag> <fe_py|fe_e|fe_direct> <arguments...> — that call in the
# background, in the same scratch environment, its output in
# $E2E_DIR/bg-<tag>.out and .err and its exit status in .rc when it ends.
# fe_bg_wait <tag> <seconds> waits for the .rc and records the outcome.
fe_bg() {
  local tag="$1" helper="$2" d="$E2E_DIR"
  shift 2
  _fe_need_repo || return 97
  _fe_py_cmd "$helper" "$@" || { _e2e_result fail "fe_bg: $helper is fe_py, fe_e or fe_direct"; return 1; }
  rm -f "$d/bg-$tag.out" "$d/bg-$tag.err" "$d/bg-$tag.rc"
  printf 'background %s: %s %s\n' "$tag" "$helper" "$(printf '%s ' "$@" | tr '\n' ';')" | fe_art
  (
    ( _fe_scratch_env || exit 97; exec "${FE_CMD[@]}" ) < /dev/null > "$d/bg-$tag.out" 2> "$d/bg-$tag.err"
    printf '%s\n' "$?" > "$d/bg-$tag.rc.t" && mv "$d/bg-$tag.rc.t" "$d/bg-$tag.rc"
  ) &
  _fe_register "$!"
}
fe_bg_wait() {
  fe_wait_for "$2" "[ -f '$E2E_DIR/bg-$1.rc' ]" || return 1
  {
    printf -- '--- background %s: exit status %s\n' "$1" "$(cat "$E2E_DIR/bg-$1.rc")"
    printf -- '--- stdout\n%s\n--- stderr\n%s\n' "$(cat "$E2E_DIR/bg-$1.out")" "$(cat "$E2E_DIR/bg-$1.err")"
  } | fe_art
}

# _fe_next <prefix> — the next free n for $E2E_DIR/<prefix>-<n>, reserved.
_fe_next() {
  local n=1
  while ! mkdir "$E2E_DIR/.$1-$n" 2>/dev/null; do n=$((n + 1)); done
  printf '%s' "$n"
}

# _fe_record_outcome <what> — write E2E_RC, E2E_OUT and E2E_ERR to the artifact.
_fe_record_outcome() {
  {
    printf 'ran: %s\n' "$1"
    printf -- '--- exit status: %s\n--- stdout\n%s\n--- stderr\n%s\n--- expectations\n' "$E2E_RC" "$E2E_OUT" "$E2E_ERR"
  } | fe_art
}

# fe_detached [--timeout <s>] <command...> — run the command with no
# controlling terminal and no ancestor of the test (double fork with setsid;
# its parent is pid 1 on macOS), with CLAUDECODE unset, in the scratch
# environment. Waits up to <s> seconds (default 60) for it; a command still
# running then has its group killed and records 124. Its stdout, stderr and
# exit status are in $E2E_DIR/detached-<n>/ and in E2E_OUT, E2E_ERR and
# E2E_RC.
fe_detached() {
  local n d bound=60
  if [ "${1:-}" = --timeout ]; then
    case "${2:-}" in ''|*[!0-9]*) _e2e_result fail "fe_detached: --timeout takes a whole number of seconds: '${2:-}'"; return 1 ;; esac
    bound="$2"; shift 2
  fi
  _fe_need_repo || return 97
  n=$(_fe_next detached); d="$E2E_DIR/detached-$n"
  mkdir -p "$d"
  ( _fe_scratch_env || exit 97
    exec "$(fe_python)" -I "$FE_FIXTURES/worker/fe_spawn.py" detached "$d" "$bound" "$FE_PROCS" -- "$@" ) < /dev/null > "$d/spawn.log" 2>&1
  E2E_RC=$(cat "$d/rc" 2>/dev/null || printf 'none')
  E2E_OUT=$(cat "$d/out" 2>/dev/null)
  E2E_ERR=$(cat "$d/err" 2>/dev/null)
  _fe_record_outcome "fe_detached $*"
}

# fe_session_stub [--bg] [--no-mode] [--asked <text>] <session id> <mode>
# <command...> — run the command below a long-lived ancestor whose program
# name is exactly claude, as a Claude Code session's Bash tool runs it: no
# controlling terminal, CLAUDECODE=1, CLAUDE_SESSION_ID unset, in the scratch
# environment and repository. The first call for an id starts the ancestor,
# $E2E_DIR/session-<id>/claude (a link to /bin/bash), running a loop that
# starts each command file queued in session-<id>/queue/ as a background job
# of its own (its own process group), so several commands of one session can
# run at once; every later call for that id runs below the same live ancestor.
# The ancestor's pid and start time are in $E2E_DIR/session-<id>.pid.
# Before the command, unless --no-mode, it writes the session's mode record
# <scratch HOME>/.local/state/flow-factory/sessions/modes/<pid>-<k>.json (<k>
# the first 12 hex digits of the sha256 of the ancestor's start text) with
# claude_pid, claude_start, session_id, permission_mode (<mode>) and at, plus
# command when --asked gives the subcommand and arguments tier-gate asked
# about. It waits for the command up to 60 s (FE_SESSION_STUB_BOUND seconds
# when set), then kills the command's group and records 124; the outcome is in
# E2E_OUT, E2E_ERR and E2E_RC. With --bg it queues the command and returns at
# once, its number in FE_SESSION_LAST, for fe_session_stub_wait.
# fe_session_stub_end <id> stops the loop and kills what it runs; the
# scenario's cleanup does the same.
fe_session_stub() {
  local bg="" nomode="" asked="" has_asked="" id mode d q n pid start
  while :; do
    case "${1:-}" in
      --bg) bg=1; shift ;;
      --no-mode) nomode=1; shift ;;
      --asked) asked="${2:-}"; has_asked=1; shift 2 ;;
      *) break ;;
    esac
  done
  id="${1:-}"; mode="${2:-}"
  shift 2 2>/dev/null || true
  case "$id" in ''|*[!A-Za-z0-9_.-]*) _e2e_result fail "fe_session_stub: a session id of letters, digits, . _ and -: '$id'"; return 1 ;; esac
  if [ -z "$mode" ] || [ "$#" -eq 0 ]; then
    _e2e_result fail "fe_session_stub: a mode and a command"; return 1
  fi
  _fe_need_repo || return 97
  _fe_session_start "$id" || return 1
  IFS='	' read -r pid start < "$E2E_DIR/session-$id.pid"
  if [ -z "$nomode" ]; then
    _fe_session_mode "$id" "$mode" "$pid" "$start" "$has_asked" "$asked" || return 1
  fi
  d="$E2E_DIR/session-$id"; q="$d/queue"
  n=$(_fe_next "session-$id-cmd")
  {
    printf 'exec > %q 2> %q < /dev/null\n' "$q/$n.out" "$q/$n.err"
    printf 'cd %q || exit 97\n' "$E2E_REPO"
    printf '%q ' "$@"
    printf '\nrc=$?\n'
    printf 'printf "%%s\\n" "$rc" > %q && mv -f %q %q\n' "$q/$n.rc.t" "$q/$n.rc.t" "$q/$n.rc"
  } > "$q/.$n.sh.t"
  mv -f "$q/.$n.sh.t" "$q/$n.sh"
  FE_SESSION_LAST="$n"
  printf 'session %s: command %s queued%s%s%s: %s\n' "$id" "$n" "${bg:+ in the background}" \
    "${nomode:+, no mode record}" "${has_asked:+, asked: $asked}" "$*" | fe_art
  [ -n "$bg" ] && return 0
  fe_session_stub_wait "$id" "$n"
}

# fe_session_stub_wait <id> <n> — wait for the session's command n as
# fe_session_stub does, and set E2E_OUT, E2E_ERR and E2E_RC.
fe_session_stub_wait() {
  local id="$1" n="$2" q="$E2E_DIR/session-$1/queue" bound="${FE_SESSION_STUB_BOUND:-60}" end g
  end=$((SECONDS + bound))
  while [ ! -f "$q/$n.rc" ] && [ "$SECONDS" -le "$end" ]; do sleep 0.1; done
  if [ -f "$q/$n.rc" ]; then
    E2E_RC=$(cat "$q/$n.rc")
  else
    g=$(cat "$q/$n.pid" 2>/dev/null) || g=""
    _fe_kill_group "$g" "$(_fe_lstart "$g")"
    printf '124\n' > "$q/$n.rc"
    E2E_RC=124
  fi
  E2E_OUT=$(cat "$q/$n.out" 2>/dev/null)
  E2E_ERR=$(cat "$q/$n.err" 2>/dev/null)
  _fe_record_outcome "fe_session_stub $id command $n"
}

# fe_session_stub_end <id> — stop the session's loop and kill the commands it
# still runs and the ancestor.
fe_session_stub_end() {
  local id="$1" d="$E2E_DIR/session-$1" f g pid start
  [ -f "$E2E_DIR/session-$id.pid" ] || return 0
  : > "$d/stop"
  for f in "$d"/queue/*.pid; do
    [ -f "$f" ] || continue
    [ -f "${f%.pid}.rc" ] && continue
    g=$(cat "$f" 2>/dev/null) || continue
    _fe_kill_group "$g" "$(_fe_lstart "$g")"
  done
  IFS='	' read -r pid start < "$E2E_DIR/session-$id.pid"
  _fe_kill_tree "$pid" "$start"
  printf 'session %s: ended\n' "$id" | fe_art
}

# _fe_session_start <id> — start the session's ancestor unless one is running
# with the start time session-<id>.pid records.
_fe_session_start() {
  local id="$1" d="$E2E_DIR/session-$1" pid="" start="" k loop
  if [ -f "$E2E_DIR/session-$id.pid" ]; then
    IFS='	' read -r pid start < "$E2E_DIR/session-$id.pid"
    [ -n "$start" ] && [ "$(_fe_lstart "$pid")" = "$start" ] && return 0
  fi
  mkdir -p "$d/queue"
  rm -f "$d/stop" "$d/ancestor.pid"
  ln -sfn /bin/bash "$d/claude"
  # One line, so ps shows the ancestor's command on one line. Each command
  # file is started as one simple background command, never a subshell: a
  # forked subshell would keep the program name claude and be a nearer
  # claude ancestor with a pid of its own. The loop also ends when its
  # folder is gone, so a run whose cleanup could not kill it does not leave
  # it polling forever.
  # shellcheck disable=SC2016
  loop='set -m; d=$1; while [ -d "$d" ] && [ ! -e "$d/stop" ]; do for f in "$d"/queue/*.sh; do [ -f "$f" ] || continue; n=${f##*/}; n=${n%.sh}; mkdir "$d/queue/$n.started" 2>/dev/null || continue; bash "$f" & printf "%s\n" "$!" > "$d/queue/$n.pid.t"; mv -f "$d/queue/$n.pid.t" "$d/queue/$n.pid"; done; sleep 0.1; done'
  ( _fe_scratch_env || exit 97
    exec "$(fe_python)" -I "$FE_FIXTURES/worker/fe_spawn.py" session "$d" "$FE_PROCS" -- "$d/claude" -c "$loop" fe-session "$d"
  ) < /dev/null > "$d/spawn.log" 2>&1
  pid=$(cat "$d/ancestor.pid" 2>/dev/null) || pid=""
  start=$(_fe_lstart "$pid")
  if [ -z "$start" ]; then
    _e2e_result fail "fe_session_stub started the ancestor of session $id ($(cat "$d/spawn.log" "$d/ancestor.err" 2>/dev/null | tr '\n' ' '))"
    return 1
  fi
  printf '%s\t%s\n' "$pid" "$start" > "$E2E_DIR/session-$id.pid"
  k=$(printf '%s' "$start" | _e2e_sha256_stdin | cut -c1-12)
  # The mode record's name <pid>-<k>, whole, at the top of the masks (they
  # apply in order): two sessions started in the same second share k, and
  # the first one's mask of k alone would otherwise name the other's record.
  { printf '%s\t%s\n' "$pid-$k" "<pid session-$id>-<k session-$id>"; cat "$E2E_DIR/masks"; } > "$E2E_DIR/masks.t" \
    && mv -f "$E2E_DIR/masks.t" "$E2E_DIR/masks"
  fe_mask_pid "$pid" "session-$id"
  fe_mask_text "$k" "<k session-$id>"
  fe_mask_text "$start" "<lstart>"
  printf 'session %s: ancestor started, %s/claude (a link to /bin/bash)\n' "$id" "$d" | fe_art
}

# _fe_session_mode <id> <mode> <pid> <start> <has asked> <asked> — write the
# session's mode record (fe_session_stub) with an atomic rename, its folders
# mode 0700.
_fe_session_mode() {
  local id="$1" mode="$2" pid="$3" start="$4" has="$5" asked="$6" root k at f
  root="$E2E_HOME/.local/state/flow-factory/sessions/modes"
  mkdir -p "$root" && chmod 700 "$E2E_HOME/.local/state/flow-factory" "$E2E_HOME/.local/state/flow-factory/sessions" "$root" \
    || { _e2e_result fail "fe_session_stub made $root"; return 1; }
  k=$(printf '%s' "$start" | _e2e_sha256_stdin | cut -c1-12)
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  f="$root/$pid-$k.json"
  if ! jq -n --argjson pid "$pid" --arg start "$start" --arg sid "$id" --arg mode "$mode" --arg at "$at" \
      --arg has "$has" --arg cmd "$asked" \
      '{claude_pid: $pid, claude_start: $start, session_id: $sid, permission_mode: $mode, at: $at}
       + (if $has == "1" then {command: $cmd} else {} end)' > "$f.t" || ! mv -f "$f.t" "$f"; then
    _e2e_result fail "fe_session_stub wrote the mode record $f"
    return 1
  fi
  printf 'session %s: mode record %s: %s\n' "$id" "${f#"$E2E_HOME"/}" "$(jq -c . "$f")" | fe_art
}

# fe_person_terminal [--delay <s>] <word> <command...> — run the command
# under a pty, double-forked with setsid, with CLAUDECODE unset and no claude
# ancestor, in the scratch environment. When its output shows a prompt (a line
# starting `type ` and ending in `:` or `: `) it waits --delay seconds (default
# 0) and types <word> and a newline. Its output goes to
# $E2E_DIR/terminal-<n>.out as it arrives and its exit status to
# terminal-<n>.rc; both end up in E2E_OUT (carriage returns removed) and
# E2E_RC. Gives up after 60 s.
fe_person_terminal() {
  local delay=0 word n out rc
  if [ "${1:-}" = --delay ]; then delay="$2"; shift 2; fi
  word="$1"; shift
  _fe_need_repo || return 97
  n=$(_fe_next terminal); out="$E2E_DIR/terminal-$n.out"; rc="$E2E_DIR/terminal-$n.rc"
  : > "$out"
  ( _fe_scratch_env || exit 97
    exec "$(fe_python)" -I "$FE_FIXTURES/worker/fe_spawn.py" terminal "$out" "$rc" "$word" "$delay" 60 "$FE_PROCS" -- "$@"
  ) < /dev/null > "$E2E_DIR/terminal-$n.log" 2>&1
  E2E_RC=$(cat "$rc" 2>/dev/null || printf 'none')
  E2E_OUT=$(tr -d '\r' < "$out")
  E2E_ERR=""
  _fe_record_outcome "fe_person_terminal (typing '$word') $*"
}

# fe_runner_pid — wait up to 10 s for F/runner.pid (the runner writes it once
# it holds runner.lock, plan 1c B17), print its pid, and register the pid with
# the start the file records, so _fe_cleanup kills a runner the product
# double-forked away from every helper. The pid is masked in the artifact.
fe_runner_pid() {
  local f pid start i
  f="$(fe_factory_dir)/runner.pid" || return 1
  for i in $(seq 1 100); do
    [ -s "$f" ] && break
    sleep 0.1
  done
  pid=$(jq -r '.pid // empty | tostring' "$f" 2>/dev/null) || pid=""
  start=$(jq -r '.start // empty' "$f" 2>/dev/null) || start=""
  case "$pid" in ''|*[!0-9]*)
    printf 'factory-e2e: fe_runner_pid: no runner.pid with a pid at %s within 10 s\n' "$f" >&2
    return 1 ;;
  esac
  printf '%s\t%s\n' "$pid" "$start" >> "$FE_PROCS"
  fe_mask_pid "$pid" runner
  printf '%s\n' "$pid"
}

# fe_runner_stop <pid> — kill the runner's tree (only while the pid runs with
# the start time fe_runner_pid registered) and wait up to 5 s for it to be
# gone.
fe_runner_stop() {
  local pid="$1" start i
  start=$(awk -F'\t' -v p="$pid" '$1 == p { s = $2 } END { print s }' "$FE_PROCS" 2>/dev/null)
  [ -n "$start" ] || { printf 'factory-e2e: fe_runner_stop: pid %s was not registered by fe_runner_pid\n' "$pid" >&2; return 1; }
  _fe_kill_tree "$pid" "$start"
  for i in $(seq 1 50); do
    case "$(/bin/ps -o stat= -p "$pid" 2>/dev/null)" in ''|Z*) return 0 ;; esac
    sleep 0.1
  done
  return 1
}

# fe_fake_launcher <F> <directive-id> <worker script> — start
# worker/fake_launcher.py in the background in the scratch environment, with
# a launcher marker as its command line:
#   <fe_python> <fixtures>/worker/fake_launcher.py <plugin>/bin/_flow_factory_launch.py --factory-dir <F> <id>
# It runs the script as its "claude" child and writes the lease. Prints the
# launcher's pid once the lease names it (10 s at most).
fe_fake_launcher() {
  local fdir="$1" id="$2" script="$3" plugin pid lease n i
  _fe_has_repo || { E2E_KEEP=1; _flow_assert_fail "${E2E_NAME:-?}: fe_fake_launcher: no scratch repository"; return 97; }
  plugin=$(cd "$E2E_ACTIVE_PLUGIN" && pwd -P)
  lease="$fdir/jobs/${id%%-j*}/directives/$id.lease.json"
  n=$(_fe_next fake-launcher)
  ( _fe_scratch_env || exit 97
    FE_WORKER_SCRIPT="$script" exec "$(fe_python)" "$FE_FIXTURES/worker/fake_launcher.py" \
      "$plugin/bin/_flow_factory_launch.py" --factory-dir "$fdir" "$id"
  ) < /dev/null > "$E2E_DIR/fake-launcher-$n.log" 2>&1 &
  pid=$!
  _fe_register "$pid"
  for i in $(seq 1 100); do
    [ "$(jq -r '.launcher_pid // empty' "$lease" 2>/dev/null)" = "$pid" ] && { printf '%s\n' "$pid"; return 0; }
    sleep 0.1
  done
  printf 'factory-e2e: fe_fake_launcher: no lease naming launcher %s at %s within 10 s\n' "$pid" "$lease" >&2
  return 1
}

# fe_art_state <n> — write job issue-<n>'s state to the artifact: job.json,
# events.jsonl (each line's time as <time>), pending/, directives/, results/,
# the gh stub's call log, and the stand-in's argv files; of each env file all
# the names, and the values only of FLOW_FACTORY_*, CLAUDE_PLUGIN_ROOT,
# FLOW_STATE_DIR, GH_REPO, GH_PROMPT_DISABLED and PATH's first entry.
# First fe_mask_intents: each comment intent's sha256 is checked against the
# one computed here and masked, so the events lines repeat between runs.
fe_art_state() {
  local j f k v
  j="$(fe_factory_dir)/jobs/issue-$1"
  fe_mask_intents "$1"
  # A build result's verdict object names commits and a goal sha256 whose
  # values hold the run's times (phase 1d): each written as a fixed token.
  for f in "$j"/results/*.json; do
    [ -f "$f" ] || continue
    while IFS='	' read -r k v; do
      [ -n "$v" ] && fe_mask_text "$v" "<verdict $k of ${f##*/}>"
    done < <(jq -r '(.verdict // {}) | to_entries[] | select(.key == "commit" or .key == "judged_head" or .key == "goal_sha256") | select(.value | type == "string") | "\(.key)\t\(.value)"' "$f" 2>/dev/null)
  done
  {
    printf -- '--- state of job issue-%s\n' "$1"
    for f in "$j/job.json" "$j"/pending/* "$j"/directives/* "$j"/results/*; do
      [ -f "$f" ] || continue
      printf '%s:\n%s\n' "${f#"$j"/}" "$(cat "$f")"
    done
    if [ -f "$j/events.jsonl" ]; then
      printf 'events.jsonl:\n'
      jq -c 'if type == "object" and has("time") then .time = "<time>" else . end' "$j/events.jsonl" 2>/dev/null
    fi
    [ -f "$E2E_BIN/fe-gh-calls.log" ] && printf 'gh calls:\n%s\n' "$(cat "$E2E_BIN/fe-gh-calls.log")"
    for f in "$E2E_BIN"/claude-argv-*.txt; do
      [ -f "$f" ] && printf '%s:\n%s\n' "${f##*/}" "$(cat "$f")"
    done
    for f in "$E2E_BIN"/claude-env-*.txt; do
      [ -f "$f" ] || continue
      printf '%s:\n' "${f##*/}"
      LC_ALL=C sort "$f" | awk -F= '
        /^(FLOW_FACTORY_[A-Z_]*|CLAUDE_PLUGIN_ROOT|FLOW_STATE_DIR|GH_REPO|GH_PROMPT_DISABLED)=/ { print; next }
        /^PATH=/ { v = substr($0, 6); sub(/:.*/, "", v); print "PATH=" v ":..."; next }
        /^[A-Za-z_][A-Za-z0-9_]*=/ { print $1 }'
    done
  } | fe_art
}

# fe_digest — the sha256 of the factory files e2e.sh's plugin digest leaves
# out: references/factory-transitions.json, schemas/v1/factory-*.schema.json
# and templates/factory/*.
fe_digest() {
  local f p="$E2E_ACTIVE_PLUGIN"
  {
    for f in "$p/references/factory-transitions.json" "$p"/schemas/v1/factory-*.schema.json "$p"/templates/factory/*; do
      [ -f "$f" ] && printf 'sha256 %s: %s\n' "${f#"$p"/}" "$(_e2e_sha256 "$f")"
    done
  } | _e2e_art
}

# fe_result_set <n> <base> — job issue-<n>'s result set (design
# interactive_executor L32-L33, plan 1c B19), printed as one line of JSON
# with sorted keys:
#   state     job.json's state
#   branch    job.json's branch
#   chain     the commits from <base> (left out) to the commit the job branch
#             names in the job's clone, oldest first, as {subject, author}
#             (the author's name). Not the head's id: the engine's own
#             commits (the finalize commit, D-15; the verdict commit, D-28,
#             whose goal file holds the verdict's time) carry times, so two
#             runs that did the same thing have different ids. Empty when the
#             branch is <base> or an ancestor of it.
#   worker_trees  the tree ids of the chain's commits that are not the
#             engine's (subject other than "chore(flow): record journal and
#             goal for #<n>" and "chore(flow): record goal verdict for
#             #<n>"), oldest first: what each worker commit holds
#   labels    the issue's labels in the gh world, sorted
#   answered  every record of the clone's question store (.flow/questions),
#             as {id, status, answer}, sorted by id (the store's times left out)
#   pr        job.json's pr, null when absent: no 1c code writes it, so both
#             sides must show null
# The other fields design L32 names (gate record, ledger, spec_hash, decisions
# taken on a recommendation) have no key in the job schema
# (schemas/v1/factory-job.schema.json, additionalProperties false), so a
# check on them could not fail; they join the set with the phase that adds
# their key.
# Timestamps, pids, session ids, attempt counts, cost and events.jsonl are
# not in it (L33). A value that cannot be read prints as the string
# "unreadable: <why>", so it cannot compare equal to a real one by accident.
fe_result_set() {
  local j wt log chain labels answered
  j="$(fe_factory_dir)/jobs/issue-$1/job.json"
  wt=$(jq -r '.worktree // empty' "$j" 2>/dev/null)
  if [ -n "$wt" ] && [ -n "${2:-}" ] \
      && log=$(git -C "$wt" log --reverse --format='%T%x09%an%x09%s' "$2..refs/heads/$(jq -r '.branch // ""' "$j")" 2>&1) \
      && chain=$(printf '%s' "$log" | jq -cRs --arg n "$1" '[split("\n")[] | select(length > 0) | split("\t")
          | {tree: .[0], author: .[1], subject: (.[2:] | join("\t"))}]
        | {chain: [.[] | {subject, author}],
           worker_trees: [.[] | select(.subject != "chore(flow): record journal and goal for #\($n)"
             and .subject != "chore(flow): record goal verdict for #\($n)") | .tree]}' 2>&1); then :
  else chain=$(jq -cn --arg e "unreadable: no job branch or base in ${wt:-no clone} (${log:-no base})" '{chain: $e, worker_trees: $e}'); fi
  labels=$(jq -c --arg n "$1" '(.issues[$n].labels // []) | sort' "$FE_WORLD" 2>/dev/null) || labels='"unreadable: world"'
  answered=$("$(fe_python)" -I -c 'import glob, json, os, sys, yaml
out = []
for p in sorted(glob.glob(os.path.join(sys.argv[1], ".flow", "questions", "*.yaml"))):
    d = yaml.safe_load(open(p, encoding="utf-8")) or {}
    out.append({"id": d.get("id"), "status": d.get("status"), "answer": d.get("answer")})
print(json.dumps(sorted(out, key=lambda r: str(r["id"]))))' "${wt:-/nonexistent}" 2>&1) || answered=$(jq -cn --arg e "$answered" '"unreadable: " + $e')
  jq -cS --argjson chain "$chain" --argjson labels "$labels" --argjson answered "$answered" \
    '{state, branch, chain: $chain.chain, worker_trees: $chain.worker_trees, labels: $labels,
      answered: $answered, pr: (.pr // null)}' "$j" 2>/dev/null \
    || printf '"unreadable: %s"\n' "$j"
}
