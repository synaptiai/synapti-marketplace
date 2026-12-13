# shellcheck shell=bash
# [flow] lib/tier-factory.sh — the flow factory's own rules for Bash commands,
# sourced by hooks/scripts/tier-gate.sh.
#
# tier-gate.sh sources this file in a factory (a FLOW_FACTORY_JOB,
# _DIRECTIVE, _IO or _MAIN variable in its environment, or the directory
# <main checkout>/<runtime dir>/factory for the command's repository), and in
# any repository for a session payload (none of FLOW_FACTORY_JOB,
# _DIRECTIVE or _IO set) that names flow-factory, _flow_factory or sessions/modes,
# for the session rules below and rule 4 (plan B11, decisions
# q-20261124T182001Z-5db5c0 and q-20261125T134642Z-39294d);
# in both cases only for a payload that names flow-factory, _flow_factory or /factory, in
# any case, also once quotes and backslashes are removed, or that holds a
# pattern that could match only names like the engine's; in a worker session
# also for a payload that has git in it in any case (rule 1a). It does so before
# it needs jq, before it reads the command, and before any ask, breadcrumb
# or approval record is written.
#
# What these rules do not cover (the residual of design person_channels L25
# and L46; layer (a), the engine's own refusal in a session, still stops
# these in 1b): a program that runs code from its own text or arguments
# (awk system, osascript, expect, trap, arch, gtimeout, tmux, ssh and the
# like); a link to the factory directory under another name; and a pattern
# that matches any name (`*`, `*.sh`) as the program, which tier-gate.sh's
# text pre-filter does not send here.
#
# The session rules (_tg_session_rules, every repository, a session
# payload only, before any other rule):
#   S1. The session's mode record (plan B11, decisions O10): for a payload jq
#       reads whose command calls next, wait, runner start or a person
#       subcommand (wherever it sits, after `cd <dir> &&` too),
#       <state root>/flow-factory/sessions/modes/<claude pid>-<k>.json is
#       written before any decision, from the payload's permission_mode and
#       session_id; the claude pid and start are this hook's nearest
#       ancestor named claude, <k> the first 12 hex digits of the sha256 of
#       the start text, <state root> $XDG_STATE_HOME when absolute or
#       <home>/.local/state, from this hook's environment. The folders are
#       made 0700 and never written through a link. When rule 4 asks, the
#       record is written again with command, the asked subcommand and its
#       arguments, which the engine clears once the call has used it.
#   S2. A command naming a sessions folder is denied: a word that, with
#       quotes, backslashes and `..` resolved, holds flow-factory/sessions or
#       sessions/modes under any root, in any case, or an absolute path in
#       this hook's own <state root>/flow-factory/sessions by identity. Not
#       covered: a path built at run time, which has no such word.
#   Outside a factory, rule 4 then runs on its own (_tg_person_rules); rules
#   1 to 3 keep the in-a-factory gate.
#
# The contract with tier-gate.sh:
#   _tg_session_rules, then _tg_factory_rules (in a factory) or
#   _tg_person_rules (elsewhere), are called with no arguments. INPUT holds the raw hook
#   payload (it may not be valid JSON, and jq may be missing); SCRIPT_DIR is
#   hooks/scripts and PLUGIN_ROOT the plugin's root.
#   To leave the decision to the rest of tier-gate.sh it returns.
#   To decide, it prints one PreToolUse decision and exits 0. `_tg_deny
#   <reason>` prints a deny without jq and exits; a deny is the answer for
#   the whole command, whatever else the command does.
#
# Bash removes quotes and backslashes from a word before the program sees
# it, so "naming" a file below means naming it once they are removed
# ("bin/flow-factory".sh, flow-factor\y.sh); and it expands a pattern, so a
# program or script word that is a pattern (*, ?, [..] or {..}) that could
# match either file is a call that cannot be read. A pattern character
# inside quotes in such a word is read as a pattern too, which fails closed.
# The command is read by bash's grammar (command-parse.sh with
# BD_SEG_CASE=1): a case statement's head and pattern lists are no
# commands, so `*)` is not the program `*`; and a program word that is one
# quoted string whose part after its last / holds no expansion
# ("$ROOT/bin/flow-s1.sh") has that part as its name.
#
# The rules, in the order they are checked (every deny comes before any ask):
#
#   1. A worker session (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or
#      FLOW_FACTORY_IO set in this hook's own environment, design-step D-30): a command whose text names flow-factory.sh
#      or _flow_factory.py is allowed only when the whole text, blanks at
#      either end aside, is `[<plain path>/]flow-factory.sh context --mode` or
#      `[<plain path>/]flow-factory.sh await <qid> [--max-seconds <digits>]`.
#      Anything else naming either file is denied: a chain, a substitution, a
#      redirection, a line end or a quote fails the match. A command whose
#      program or script word is a pattern that could match either file is
#      denied as well.
#  1a. A worker session: a git call that names a program for the remote side
#      other than git-upload-pack is denied (decisions "--upload-pack"). The
#      programs and options are _TF_GIT_PROGRAM_OPTS, which mirrors the
#      engine's GIT_FETCH_PROGRAM_OPTS: fetch, pull and clone --upload-pack,
#      ls-remote and fetch-pack --upload-pack and --exec, archive --exec
#      (whose usual program, git-upload-archive, is denied as well), each by
#      any prefix git takes, and
#      clone's -u, also inside a bundle of short options; every occurrence
#      is read, its value attached or the next word, and a value that is not
#      the plain word git-upload-pack (missing, an expansion, another
#      program) is denied. The engine's git_fetch_names_program reads the
#      same options and values the same way, so the probe's git shim and
#      the workers' stand-in count a fetch, pull, ls-remote or clone naming
#      only git-upload-pack as a read; a test runs one list of calls through
#      both. git is every word whose last part is git, in any
#      case, in every command of a chain and in quoted words that run as
#      commands (bash -c, env -S, eval), so a git behind a wrapper counts. A remote.<name>.
#      uploadpack key in the command's text, in any case and any spelling,
#      is denied whatever its value. A command the parser cannot read is
#      denied when it names one of the list's programs. Not read: a git
#      alias that runs a fetch, a program word that is a variable, words
#      xargs or parallel add, a script file, and a shell reading its script
#      from its input. Claude Code's own fetches do not go through this hook
#      and are not guarded.
#  1b. A worker session: a command naming a sessions folder (as the
#      session rules below read it), in a payload with factory text, is
#      denied. The factory text may be anywhere in the payload, the cwd
#      included, so for a worker whose clone is in the default worker area
#      (<state root>/flow-factory/...) every command is read. The session
#      rules skip a worker, and design-step D-30 lets no site become more
#      permissive for a worker.
#   2. Any session: a command naming the absolute factory directory, as
#      written or with quotes and backslashes removed, is denied.
#      The directory is <FLOW_FACTORY_MAIN>/<runtime dir>/factory when that
#      variable is set, else <main checkout of the payload's cwd>/<runtime
#      dir>/factory; it counts only when it exists. Both its spelling and its
#      physical path are matched, and the name must end there (a folder named
#      factory2 is another folder). An absolute path in the command that is
#      in that folder by identity (device and inode: a link, a `..`, another
#      case on a volume that ignores case) counts too, as long as the text
#      has /factory in it in some case (see above).
#   3. Any session, with flow.factory.enabled true (user and plugin settings
#      only): `gh issue comment`, `gh pr comment` and `gh api` to a comments or
#      reviews endpoint, in a command that names /flow-factory, are denied, so
#      a session cannot post a person command as the person.
#   4. Other sessions: a call of a person subcommand (the Person group of
#      `flow-factory.sh usage`; answer only with --text or --text=) is found
#      by program words, after env, nohup, timeout and the other wrappers,
#      inside bash -c and sh -c (nested too), as `python3
#      <path>/_flow_factory.py`, as the script word of source or `.`, after
#      find -exec, -execdir, -ok or -okdir, in the words of eval, and through
#      a quoted variable naming the script, in every command of a chain; the
#      script's name counts in any case. After a wrapper the script counts
#      only in the program position, read by the wrapper's own grammar (its
#      options and their values, and its operands: timeout's duration,
#      flock's file), so `timeout 5 grep flow-factory.sh x` and `xargs grep
#      -l flow-factory.sh` are no calls. That position is used only when
#      every option before it is one the grammar knows exactly; after an
#      option it does not list, an abbreviated long option (sudo --us) or a
#      bare -, the script word stays the program, so the call is counted.
#      Of a wrapper's options, one that holds a command in the same word
#      (env -S'...', --split-string=...) is read for the script; env -S
#      '...' and flock's -c and --command and script's -c (in any spelling)
#      have their command read as a command of its own. An interpreter's
#      options are read as it reads them (bash -o pipefail, python3 -W
#      ignore, python3 -m _flow_factory). A call that cannot be read is
#      denied in every mode, as no ask can show what runs: a subcommand word that is an
#      expansion or a pattern bash expands ({a,b}, *, ?, [..]), and any later
#      word of a person call that is one or holds a $; a program or script
#      word (or python's -m module) that is a pattern that could match either
#      file; a program word that names the script and expands outside quotes;
#      `{}` or a pattern as the program of find -exec; words added by xargs
#      or parallel; a shell reading its script from its input (-s, -,
#      /dev/stdin, /dev/fd/0, or no script word) in a command that names
#      either file, or python doing so in a command that names
#      _flow_factory.py; a -c script that is an expansion, or a python -c
#      (perl, ruby, node or bun -e) script that names either file. A person
#      call that is not the whole command (in a chain, beside another
#      command, in a substitution, through eval, find, env -S, flock -c or
#      script -c, or after an assignment or a wrapper's -C, -D or --chdir,
#      also before the bash -c that holds it) is denied with the terminal
#      text below in every mode: what an ask would show could differ from
#      what runs. A bash -c is not counted as a command of its own only when
#      a person call was found inside its own script.
#      Otherwise, with permission_mode "default" it asks, showing the whole command:
#      for confirm, the stored literal from the read-only `status --intent`
#      of this plugin's own bin/flow-factory.sh (never the path the command
#      names); for approve-spec, the spec hash, the head and the spec file;
#      for answer, the text. In any other mode, or with no mode, it denies
#      with `run it in a terminal outside Claude Code: <command>`; so does a
#      confirm whose lookup fails, and a subcommand word that is a variable.
#      `flow-factory.sh run`, found the same way, is denied in every mode
#      (the headless runner starts from a session only as `runner start`);
#      `runner start` is asked about and denied as a person subcommand is,
#      its record's command `runner start`; `runner print-launchd` and
#      `print-cron` start nothing and are untiered (plan 1c B17 step 5).
#   Without jq, or with a payload jq cannot parse, the command is its JSON
#   string, read up to its closing quote with the escapes \", \\, \/, \n,
#   \t, \r, \b and \f read back. When it cannot be read that way (two command
#   keys, a \u escape), it is denied with `run it in a terminal outside
#   Claude Code: the command, which this hook could not read without jq`,
#   showing no part of the payload. In a worker, rule 1 applies. Elsewhere a
#   command naming either file is denied with the terminal text unless the
#   whole command is `[<plain path>/]flow-factory.sh` and an untiered
#   subcommand (status, next, wait, question, probe, answer with no word
#   starting --t, runner print-launchd or print-cron) followed by plain words, with no quote, backslash, $ or
#   pattern character anywhere; a command where only a pattern could match
#   either file is read by program words and denied when a program or
#   script word is such a pattern. Rule 3 then counts the factory as
#   enabled, since the setting cannot be read either.

# The person subcommands, in the order `flow-factory.sh usage` prints its
# Person group. answer is asked about only with --text.
_TF_PERSON="answer approve-spec confirm feedback rework retry reject cancel rebuild"

# The deny text for `flow-factory.sh run` in a session (plan 1c B17 step 5).
_TF_RUN_DENY="Flow factory: the headless runner is not started with flow-factory.sh run from a Claude session, in any mode. Start it with flow-factory.sh runner start (asked in default mode), or run it in a terminal outside Claude Code:"

# The deny text for a person subcommand outside default mode (design
# person_channels L31).
_tf_terminal() { printf 'run it in a terminal outside Claude Code: %s' "$1"; }

# _tf_strip <text> — TF_STRIPPED: the text without quotes and backslashes,
# which bash removes from a word before the program sees it
# ("bin/flow-factory".sh, flow-factory.s''h and flow-factor\y.sh all run
# flow-factory.sh).
# The result is kept for the next call with the same text. A text over
# 1 KB goes through one tr: bash 3.2's pattern substitution takes time that
# grows with the square of the text.
_tf_strip() {
  local t="$1" b='\'
  if [ "${TF_STRIP_SET:-}" = 1 ] && [ "$1" = "${TF_STRIP_IN:-}" ]; then return 0; fi
  if [ "${#t}" -gt 1024 ]; then
    t=$(printf '%s' "$t" | LC_ALL=C tr -d "\"'\\\\"; printf x)
    t=${t%x}
  else
    t=${t//\"/}
    t=${t//\'/}
    t=${t//"$b"/}
  fi
  TF_STRIP_IN="$1"; TF_STRIP_SET=1; TF_STRIPPED="$t"
}

# _tf_names_file <text> — the text, with its quotes and backslashes removed,
# names flow-factory.sh or _flow_factory.py, in any case (a volume that
# ignores case runs FLOW-FACTORY.SH), or runs the engine as a module
# (python3 -m _flow_factory, -m_flow_factory, -Bm _flow_factory).
_tf_names_file() {
  local nc=0 r=1
  local re='(^|[^A-Za-z0-9_-])-[A-Za-z]*m[[:space:]]*_flow_factory([^A-Za-z0-9_.]|$)'
  _tf_strip "$1"
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  case "$TF_STRIPPED" in *flow-factory.sh*|*_flow_factory.py*) r=0 ;; esac
  [ "$r" = 0 ] || { [[ $TF_STRIPPED =~ $re ]] && r=0; }
  [ "$nc" = 1 ] || shopt -u nocasematch
  return "$r"
}

# _tf_names_py <text> — the text, with its quotes and backslashes removed,
# names _flow_factory.py in any case, or holds a pattern that could match it
# and not any name (_tf_glob_any).
_tf_names_py() {
  local nc=0 r=1 w words IFS=$' \t\n\r;&|<>()`=:' TF_SETF=0
  _tf_strip "$1"
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  case "$TF_STRIPPED" in *_flow_factory.py*) r=0 ;; esac
  [ "$nc" = 1 ] || shopt -u nocasematch
  [ "$r" = 0 ] && return 0
  case "$-" in *f*) TF_SETF=1 ;; esac
  set -f
  words=($TF_STRIPPED)
  [ "$TF_SETF" = 1 ] || set +f
  for w in ${words[@]+"${words[@]}"}; do
    _tf_glob_name "$w" py && ! _tf_glob_any "$w" && return 0
  done
  return 1
}

# _tf_glob_name <word> [py] — the word holds a pattern bash expands (*, ?,
# [..] or {..}) and its last part, read as that pattern (each {..} as *),
# could match flow-factory.sh, _flow_factory.py or the module name
# _flow_factory, in any case; with py, only _flow_factory.py. The word is
# taken as bash hands it on, with quotes removed, so a pattern character
# that was quoted (`"flow-fac*".sh`) still counts: that fails closed.
_tf_glob_name() {
  local w="$1" b nc=0 r=1 re='^(.*)\{([^{}]*)\}(.*)$'
  case "$w" in *[\*\?\[\{]*) ;; *) return 1 ;; esac
  b="${w##*/}"
  [ -n "$b" ] && [ "${#b}" -le 255 ] || return 1
  while [[ $b =~ $re ]]; do b="${BASH_REMATCH[1]}*${BASH_REMATCH[3]}"; done
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  if [ "${2:-}" = py ]; then
    [[ _flow_factory.py == $b ]] && r=0
  else
    [[ flow-factory.sh == $b || _flow_factory.py == $b || _flow_factory == $b ]] && r=0
  fi
  [ "$nc" = 1 ] || shopt -u nocasematch
  return "$r"
}

# _tf_names_glob <text> — a word of the text (quotes and backslashes removed,
# split at blanks, the shell's operators, `=` and `:`) is a pattern that
# could match either file (_tf_glob_name) and not any name (_tf_glob_any). It only says the text needs
# reading by program words: `ls *.sh` names no call.
_tf_names_glob() {
  local w words IFS=$' \t\n\r;&|<>()`=:' TF_SETF=0
  case "$1" in *[\*\?\[\{]*) ;; *) return 1 ;; esac
  # Without jq the text is the payload's JSON: its line end, tab and
  # carriage return escapes end a word, as the characters do. A text over
  # 1 KB is cleaned by one sed, as _tf_strip does with tr.
  local t="$1"
  if [ "${#t}" -gt 1024 ]; then
    t=$(printf '%s' "$t" | LC_ALL=C sed -e 's/\\[ntr]/ /g' -e "s/[\"'\\\\]//g"; printf x)
    t=${t%x}
  else
    t=${t//\\n/ }; t=${t//\\t/ }; t=${t//\\r/ }
    _tf_strip "$t"; t="$TF_STRIPPED"
  fi
  case "$-" in *f*) TF_SETF=1 ;; esac
  set -f
  words=($t)
  [ "$TF_SETF" = 1 ] || set +f
  for w in ${words[@]+"${words[@]}"}; do
    _tf_glob_name "$w" && ! _tf_glob_any "$w" && return 0
  done
  return 1
}

# _tf_glob_any <word> — the word's last part, read as _tf_glob_name reads
# it, also matches x, x.sh or x.py: a pattern that matches any name (*,
# *.sh, **). As in tier-gate.sh's pre-filter, such a word in the text does
# not by itself make the text one that may run the engine; a program word
# that is a pattern is still read by _tf_dispatch.
_tf_glob_any() {
  local b="${1##*/}" nc=0 r=1 re='^(.*)\{([^{}]*)\}(.*)$'
  while [[ $b =~ $re ]]; do b="${BASH_REMATCH[1]}*${BASH_REMATCH[3]}"; done
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  [[ x == $b || x.sh == $b || x.py == $b ]] && r=0
  [ "$nc" = 1 ] || shopt -u nocasematch
  return "$r"
}

# _tf_names_any <text> — _tf_names_file or _tf_names_glob: the text may run
# either file.
_tf_names_any() {
  _tf_names_file "$1" || _tf_names_glob "$1"
}

# _tf_is_script <word> — the word is a path to flow-factory.sh or
# _flow_factory.py, in any case.
_tf_is_script() {
  local nc=0 r=1
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  case "${1##*/}" in flow-factory.sh|_flow_factory.py) r=0 ;; esac
  [ "$nc" = 1 ] || shopt -u nocasematch
  return "$r"
}

# _tf_fixed_name <word> — the word has a / and the part after its last /
# holds no expansion ($, a backquote, a substitution) and no brace, so an
# expansion before it cannot change that part when the word is quoted.
_tf_fixed_name() {
  case "$1" in */*) ;; *) return 1 ;; esac
  case "${1##*/}" in ''|*'$'*|*'`'*|*__BD_SUBST__*|*[{}]*) return 1 ;; esac
  return 0
}

# _tf_unread_word <index> — bash would change TOK[index] before the program
# sees it: an expansion ($), or, outside one quoted string, a brace or a
# pathname pattern ({, *, ?, [).
_tf_unread_word() {
  local w="${TOK[$1]:-}"
  [ "${TOKE[$1]:-0}" = 1 ] && return 0
  [ "${TOKQ[$1]:-0}" = 1 ] && return 1
  case "$w" in *'{'*|*'*'*|*'?'*|*'['*) return 0 ;; esac
  return 1
}

# _tf_read — the command (TF_CMD), the permission mode (TF_MODE, empty when
# the payload has none), the cwd (TF_CWD) and TF_JQ=1 when jq read the
# payload. Otherwise TF_RAW holds the payload text from the command key on.
_tf_read() {
  TF_JQ=0; TF_CMD=""; TF_MODE=""; TF_CWD=""; TF_RAW=""
  local ev
  if command -v jq >/dev/null 2>&1 \
     && ev=$(printf '%s' "$INPUT" | jq -r '@sh "TF_CMD=\(.tool_input.command // "") TF_MODE=\(.permission_mode // "" | strings) TF_CWD=\(.cwd // "" | strings)"' 2>/dev/null) \
     && [ -n "$ev" ]; then
    eval "$ev" && TF_JQ=1 && return 0
    TF_CMD=""; TF_MODE=""; TF_CWD=""
  fi
  case "$INPUT" in *'"command"'*) TF_RAW="${INPUT#*\"command\"}" ;; esac
}

# _tf_raw_value — without jq, TF_VAL is the command's JSON string, read up to
# its first closing quote that is not escaped, with the escapes \", \\, \/,
# \n, \t, \r, \b and \f read back. 1 when the payload has more than one
# command key, the string does not end, or it holds another escape (\u):
# the command is then not known. The result is kept for the next call. A
# string over 1 KB is read by one awk (_tf_raw_long): bash 3.2 copies the
# rest of the string at each escape, which takes time that grows with the
# square of the text.
_tf_raw_value() {
  local v="$TF_RAW" rest out="" chunk
  if [ "${TF_RV_SET:-}" = 1 ]; then TF_VAL="$TF_RV_VAL"; return "$TF_RV_RC"; fi
  TF_RV_SET=1; TF_RV_RC=1; TF_RV_VAL=""
  TF_VAL=""
  rest="${INPUT#*\"command\"}"
  case "$rest" in *'"command"'*) return 1 ;; esac
  v="${v#"${v%%[![:space:]]*}"}"
  case "$v" in :*) v="${v#:}" ;; *) return 1 ;; esac
  v="${v#"${v%%[![:space:]]*}"}"
  case "$v" in \"*) v="${v#\"}" ;; *) return 1 ;; esac
  if [ "${#v}" -gt 1024 ]; then
    _tf_raw_long "$v" || return 1
    out="$TF_VAL"
  else
    while :; do
      chunk="${v%%[\\\"]*}"
      [ "$chunk" != "$v" ] || return 1
      out="$out$chunk"
      v="${v:${#chunk}}"
      case "$v" in
        \"*) break ;;
        '\"'*) out="$out\"" ;;
        '\\'*) out="$out\\" ;;
        '\/'*) out="$out/" ;;
        '\n'*) out="$out"$'\n' ;;
        '\t'*) out="$out"$'\t' ;;
        '\r'*) out="$out"$'\r' ;;
        '\b'*) out="$out"$'\b' ;;
        '\f'*) out="$out"$'\f' ;;
        *) return 1 ;;
      esac
      v="${v:2}"
    done
  fi
  TF_VAL="$out"; TF_RV_VAL="$out"; TF_RV_RC=0
  return 0
}

# _tf_raw_long <text> — TF_VAL is the JSON string that starts the text, read
# as _tf_raw_value reads it, by one awk whose substitutions each go over the
# text once: escaped backslashes first, in pairs from the left as JSON reads
# them (so \\n stays a backslash and an n), held as \001; then escaped
# quotes, held as \002; the string ends at the first quote left. A text
# that already holds \001 or \002 is not read. 1 when the string does not
# end or holds another escape. awk's exit status is hidden by the command
# substitution, so it reports by its last character: o for a string read.
_tf_raw_long() {
  local r
  r=$(printf '%s' "$1" | LC_ALL=C awk '
    { s = (NR > 1) ? s "\n" $0 : $0 }
    END {
      if (index(s, "\001") || index(s, "\002")) { printf "e"; exit }
      gsub(/\\\\/, "\001", s)
      gsub(/\\"/, "\002", s)
      q = index(s, "\"")
      if (!q) { printf "e"; exit }
      s = substr(s, 1, q - 1)
      gsub(/\\\//, "/", s); gsub(/\\n/, "\n", s); gsub(/\\t/, "\t", s); gsub(/\\r/, "\r", s)
      gsub(/\\b/, "\b", s); gsub(/\\f/, "\f", s)
      if (index(s, "\\")) { printf "e"; exit }
      printf "%s", s
      printf "o"
    }' | LC_ALL=C tr '\001\002' '\\"')
  case "$r" in *o) TF_VAL="${r%o}"; return 0 ;; esac
  TF_VAL=""
  return 1
}

# The deny text when the command cannot be read without jq: no part of the
# payload is shown, since it may not be the command.
_TF_UNKNOWN="the command, which this hook could not read without jq"

# _tf_worker_form <text> — the whole text is one of the two worker forms.
_tf_worker_form() {
  local nl=$'\n' tab=$'\t'
  local path="[^][ ${tab}${nl};&|\$'\"\`<>()\\\\]*/"
  local re="^[ ${tab}]*(${path})?flow-factory\\.sh[ ${tab}]+(context[ ${tab}]+--mode|await[ ${tab}]+[A-Za-z0-9._-]+([ ${tab}]+--max-seconds[ ${tab}]+[0-9]+)?)[ ${tab}]*\$"
  [[ $1 =~ $re ]]
}

# _tf_untiered_form <text> — the jq-free allow form outside a worker: the
# whole text is `[<plain path>/]flow-factory.sh <status|next|wait|question|
# probe|answer>` and plain words, with no quote, backslash or $ anywhere, and
# for answer no word starting --t (--text, or a prefix of it).
_tf_untiered_form() {
  local nl=$'\n' tab=$'\t' cr=$'\r'
  local bad="][ ${tab}${nl}${cr};&|\$'\"\`<>(){}\\\\*?#~!"
  local re="^[ ${tab}]*([^${bad}]*/)?flow-factory\\.sh[ ${tab}]+(status|next|wait|question|probe|answer|runner)(([ ${tab}]+[^${bad}]+)*)[ ${tab}]*\$"
  [[ $1 =~ $re ]] || return 1
  if [ "${BASH_REMATCH[2]}" = runner ]; then
    case "${BASH_REMATCH[3]//$tab/ }" in " print-launchd"|" print-cron") return 0 ;; *) return 1 ;; esac
  fi
  if [ "${BASH_REMATCH[2]}" = answer ]; then
    local args=" ${BASH_REMATCH[3]//$tab/ }"
    case "$args" in *" --t"*) return 1 ;; esac
  fi
  return 0
}

# _tf_factory_dir — TF_FDIRS: the factory directory's spellings, one per
# line; 1 when it cannot be resolved or does not exist.
_tf_factory_dir() {
  local main cwd common rt d p
  TF_FDIRS=""; TF_FDIR=""
  if [ -n "${FLOW_FACTORY_MAIN:-}" ]; then
    main="$FLOW_FACTORY_MAIN"
  else
    cwd="$TF_CWD"
    [ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$PWD"
    common=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
    main=$(dirname -- "$common") || return 1
  fi
  case "$main" in /*) ;; *) return 1 ;; esac
  while [ "$main" != / ] && [ "${main%/}" != "$main" ]; do main="${main%/}"; done
  [ -d "$main" ] || return 1
  rt=$(cd "$main" 2>/dev/null && env -u PYTHONPATH "$PLUGIN_ROOT/bin/flow-runtime-dir.sh" 2>/dev/null) || return 1
  [ -n "$rt" ] || return 1
  d="$main/$rt/factory"
  [ -d "$d" ] || return 1
  p=$(cd -P "$d" 2>/dev/null && pwd -P) || p="$d"
  TF_FDIR="$d"
  TF_FDIRS="$d
$p"
  # macOS reaches /var, /tmp and /etc both as themselves and under /private.
  case "$p" in /private/*) TF_FDIRS="$TF_FDIRS
${p#/private}" ;; esac
  case "$d" in /var/*|/tmp/*|/etc/*) TF_FDIRS="$TF_FDIRS
/private$d" ;; esac
  return 0
}

# _tf_norm <path> — the absolute path with `.`, `..` and repeated slashes
# applied to the text (as factory-state-guard.sh's norm does).
_tf_norm() {
  local IFS=/ part out=() r="" parts f=0
  case "$-" in *f*) f=1 ;; esac
  set -f
  parts=($1)
  [ "$f" = 1 ] || set +f
  for part in ${parts[@]+"${parts[@]}"}; do
    case "$part" in
      ''|.) ;;
      ..) [ "${#out[@]}" -gt 0 ] && unset 'out[${#out[@]}-1]' ;;
      *) out+=("$part") ;;
    esac
  done
  for part in ${out[@]+"${out[@]}"}; do r="$r/$part"; done
  TF_NORMED="${r:-/}"
}

# _tf_is_fdir <path> — the path, or a folder above it, is the factory
# directory itself: the same device and inode (bash's -ef), so another
# spelling (a link, a `..`, another case on a volume that ignores case)
# counts.
_tf_is_fdir() {
  local p="$1"
  while [ -n "$p" ] && [ "$p" != / ]; do
    if [ -e "$p" ] && [ "$p" -ef "$TF_FDIR" ]; then return 0; fi
    p="${p%/*}"
  done
  return 1
}

# _tf_names_dir <text> — the text names a spelling of the factory directory
# whose name ends there, or an absolute path (a word of the text, split at
# blanks, quotes, `=`, `:` and the shell's operators) that is in the factory
# directory by identity.
_tf_names_dir() {
  local s t after w TF_SETF=0
  case "$-" in *f*) TF_SETF=1 ;; esac
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    t="$1"
    while :; do
      case "$t" in *"$s"*) ;; *) break ;; esac
      after="${t#*"$s"}"
      case "${after:0:1}" in
        [A-Za-z0-9._-]) t="$after" ;;
        *) TF_DIR_HIT="$s"; return 0 ;;
      esac
    done
  done <<TF_DIRS_EOF
$TF_FDIRS
TF_DIRS_EOF
  [ -n "$TF_FDIR" ] || return 1
  local IFS=$' \t\n\r;&|<>()`\'"=:{},' words
  # The words without pathname expansion.
  set -f
  words=($1)
  case "$TF_SETF" in 1) ;; *) set +f ;; esac
  for w in ${words[@]+"${words[@]}"}; do
    case "$w" in /*) ;; *) continue ;; esac
    # Longer than PATH_MAX, it cannot be opened.
    [ "${#w}" -le 4096 ] || continue
    _tf_norm "$w"
    if _tf_is_fdir "$w" || _tf_is_fdir "$TF_NORMED"; then
      TF_DIR_HIT="$TF_FDIR"
      return 0
    fi
  done
  return 1
}

# _tf_text_person <text> — the reading of a command the parser could not
# split: a person subcommand word, and for answer also --text.
_tf_text_person() {
  local w re words=""
  for w in $_TF_PERSON run runner; do [ "$w" = answer ] || words="$words${words:+|}$w"; done
  re="(^|[^A-Za-z0-9_-])($words)([^A-Za-z0-9_-]|\$)"
  [[ $1 =~ $re ]] && return 0
  re='(^|[^A-Za-z0-9_-])answer([^A-Za-z0-9_-]|$)'
  if [[ $1 =~ $re ]]; then
    case "$1" in *--text*) return 0 ;; esac
  fi
  return 1
}

# _tf_text_post <text> — the jq-free reading of a comment post.
_tf_text_post() {
  local re='(^|[^A-Za-z0-9_-])gh[^A-Za-z0-9_-].*((issue|pr)[[:space:]]+comment|/(comments|reviews)([^A-Za-z0-9_-]|$))'
  [[ $1 =~ $re ]]
}

# _tf_factory_enabled — flow.factory.enabled from the user and plugin settings
# (the project's own files could come with a pull request). Without jq the
# setting cannot be read (cascade-resolve.sh then prints the default), and a
# value that cannot be read counts as enabled.
_tf_factory_enabled() {
  local cwd="$TF_CWD" v
  command -v jq >/dev/null 2>&1 || return 0
  [ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$PWD"
  v=$(cd "$cwd" 2>/dev/null && "$PLUGIN_ROOT/bin/cascade-resolve.sh" --no-repo-settings --default false '.flow.factory.enabled' 2>/dev/null) || return 0
  [ "$v" = true ]
}

_tf_load_parser() {
  local f
  [ -r "$SCRIPT_DIR/lib/command-parse.sh" ] || return 1
  # shellcheck source=command-parse.sh
  . "$SCRIPT_DIR/lib/command-parse.sh" 2>/dev/null
  for f in _bd_strip_noncode _bd_expand_interpreter_args _bd_segments _bd_words _bd_command_word _bd_is_language _bd_is_shell _bd_shell_reads_stdin; do
    declare -F "$f" >/dev/null || return 1
  done
}

# _tf_is_python <name> — python followed by a version (python3.12), which
# command-parse.sh's list of languages does not name.
_tf_is_python() {
  [[ $1 =~ ^python[0-9][0-9.]*$ ]]
}

# The words _bd_command_word may stop at after a wrapper (env, nohup,
# timeout, ...): the factory's scripts or a pattern that could match them,
# gh, an interpreter, a variable, and the programs that run a command of
# their own (eval, find).
_tf_target() {
  local b="${1##*/}"
  _tf_is_script "$1" && return 0
  _tf_glob_name "$1" && return 0
  case "$b" in gh|eval|find) return 0 ;; esac
  case "$1" in *'$'*) return 0 ;; esac
  _bd_is_language "$b" && return 0
  _bd_is_shell "$b" && return 0
  _tf_is_python "$b" && return 0
  return 1
}

# _tf_wrapper_grammar <wrapper> — how a wrapper of _BD_WRAPPERS reads its
# words before the program it runs: TF_WV the short options that take a
# value, TF_WO the short ones whose value is only ever attached (GNU xargs
# -i{}, -l1, -e<eof>; they never take the next word), TF_WL the long ones
# that take the next word (when not written --name=value), TF_WF and TF_WLF
# the short and long options that take no value, TF_WN the operands before
# the program (timeout's duration, flock's file, chrt's priority, taskset's
# mask, script's file). An option in none of these lists is one the grammar
# does not know: whether it takes the next word is not known, so the
# program position after it is not either. A letter that takes a value in
# any version of the program is listed in TF_WV, never in TF_WF, and a list
# leaves out what it is not sure of. Sources: sudo --help (sudo 1.9.17),
# caffeinate(1), env(1), nice(1), stdbuf(1), script(1), time(1) and
# xargs(1) of macOS, and the --help of GNU coreutils env, nice, stdbuf and
# timeout. The lists of watch, parallel, flock, chrt, taskset, ionice,
# setsid, doas, unbuffer and chronic, and GNU xargs's attached -e, -i and
# -l, were not checked against an installed manual (none is on macOS).
_tf_wrapper_grammar() {
  TF_WV=""; TF_WO=""; TF_WL=""; TF_WF=""; TF_WLF=""; TF_WN=0
  case "$1" in
    sudo) TF_WV=ugCDhprtUTR; TF_WL="user group close-from chdir host prompt role type other-user command-timeout chroot"
      TF_WF=AbBEeHiKklNnPSsVv
      TF_WLF="askpass background bell preserve-env edit set-home login list non-interactive preserve-groups stdin shell validate version help remove-timestamp reset-timestamp" ;;
    doas) TF_WV=uC; TF_WF=Lns ;;
    # --block-signal, --default-signal and --ignore-signal take a signal
    # only as --name=SIG.
    env) TF_WV=uCSPa; TF_WL="unset chdir split-string argv0 env0-from"; TF_WF=i0v
      TF_WLF="ignore-environment null debug block-signal default-signal ignore-signal list-signal-handling help version" ;;
    timeout) TF_WV=sk; TF_WL="signal kill-after"; TF_WN=1; TF_WF=fpv; TF_WLF="foreground preserve-status verbose help version" ;;
    # GNU xargs's --max-lines, --eof and --replace take their value only as
    # --name=value (findutils xargs documentation), so they never take the
    # next word.
    xargs) TF_WV=ILnPsEdaJRS; TF_WO=eil; TF_WL="max-args max-procs max-chars delimiter arg-file process-slot-var"
      TF_WF=0oprtx; TF_WLF="null open-tty interactive no-run-if-empty verbose exit show-limits max-lines eof replace" ;;
    # nice -5 is the old spelling of nice -n 5.
    nice) TF_WV=n; TF_WL="adjustment"; TF_WF=0123456789; TF_WLF="help version" ;;
    time) TF_WV=fo; TF_WL="format output"; TF_WF=ahlpqv; TF_WLF="append portability quiet verbose" ;;
    exec) TF_WV=a; TF_WF=cl ;;
    stdbuf) TF_WV=ioe; TF_WL="input output error"; TF_WLF="help version" ;;
    ionice) TF_WV=cnpPu; TF_WL="class classdata pid pgid uid"; TF_WF=t; TF_WLF="ignore" ;;
    caffeinate) TF_WV=wt; TF_WF=dimsu ;;
    chrt) TF_WN=1; TF_WF=abdfiorRv; TF_WLF="all-tasks batch deadline fifo idle other rr reset-on-fork verbose" ;;
    taskset) TF_WN=1; TF_WF=ac; TF_WLF="all-tasks cpu-list" ;;
    flock) TF_WV=wEc; TF_WL="timeout wait conflict-exit-code command"; TF_WN=1; TF_WF=sexunoFv
      TF_WLF="shared exclusive unlock nonblock nb close no-fork verbose" ;;
    script) TF_WV=FtTcOIBmoE; TF_WL="command log-out log-in log-io log-timing logging-format output-limit echo"; TF_WN=1
      TF_WF=adefkpqr; TF_WLF="append return flush force quiet" ;;
    watch) TF_WV=nq; TF_WL="interval equexit"; TF_WF=bcdegptwx; TF_WLF="beep color differences errexit chgexit precise no-title no-wrap exec" ;;
    parallel) TF_WV=jSadEINnLPs; TF_WL="jobs sshlogin arg-file delimiter colsep results joblog tmpdir halt"; TF_WF=0kquvXm
      TF_WLF="null keep-order quote ungroup verbose bar dry-run progress eta line-buffer" ;;
    command) TF_WF=p ;;
    setsid) TF_WF=cfw; TF_WLF="ctty fork wait" ;;
    unbuffer) TF_WF=p ;;
    chronic) TF_WF=ev ;;
  esac
}

# _tf_prog_pos <from> — TF_PP: the index in TOK of the program a simple
# command from TOK[from] runs, read by each wrapper's grammar
# (_tf_wrapper_grammar), past assignments and keywords. A word that starts
# with a digit, or is NAME=value, is never taken for the program: it is an
# option's value, an operand (`nice --adjustment 5`) or an assignment. Both
# err toward reading a later word as the program, which counts a call.
# TF_PPSURE=1 when every option word on the way was one the grammar knows;
# an option it does not list, a long option written as a prefix of names of
# which some take a value and some do not (sudo --pr), or a bare - leaves it
# 0, and the position is then not used. A long option written --name=value
# never takes the next word, whatever its name.
_tf_prog_pos() {
  local i="$1" n=${#TOK[@]} w b ops rest c done_opts
  TF_PPSURE=1
  while [ "$i" -lt "$n" ]; do
    w="${TOK[i]}"
    case "$w" in [A-Za-z_]*=*) i=$((i + 1)); continue ;; esac
    case " $_BD_KEYWORDS " in *" $w "*) i=$((i + 1)); continue ;; esac
    b="${w##*/}"
    case " $_BD_WRAPPERS " in *" $b "*) ;; *) break ;; esac
    _tf_wrapper_grammar "$b"
    ops=$TF_WN; done_opts=0
    i=$((i + 1))
    while [ "$i" -lt "$n" ]; do
      w="${TOK[i]}"
      if [ "$done_opts" = 0 ]; then
        case "$w" in
          --) done_opts=1; i=$((i + 1)); continue ;;
          -) TF_PPSURE=0; i=$((i + 1)); continue ;;
          --*=*) i=$((i + 1)); continue ;;
          --?*)
            _tf_long_kind "${w#--}"
            case "$TF_LK" in
              value) i=$((i + 2)) ;;
              flag) i=$((i + 1)) ;;
              *) TF_PPSURE=0; i=$((i + 1)) ;;
            esac
            continue ;;
          -?*)
            rest="${w#-}"; i=$((i + 1))
            while [ -n "$rest" ]; do
              c="${rest:0:1}"; rest="${rest:1}"
              case "$TF_WV" in
                *"$c"*) [ -n "$rest" ] || i=$((i + 1)); rest="" ;;
                *)
                  case "$TF_WO" in
                    *"$c"*) rest="" ;;
                    *) case "$TF_WF" in *"$c"*) ;; *) TF_PPSURE=0 ;; esac ;;
                  esac ;;
              esac
            done
            continue ;;
        esac
      fi
      case "$w" in
        [0-9]*|+[0-9]*) [ "$ops" -gt 0 ] && ops=$((ops - 1)); i=$((i + 1)); continue ;;
        # env's assignments; no program is named NAME=value.
        [A-Za-z_]*=*) i=$((i + 1)); continue ;;
      esac
      [ "$ops" -gt 0 ] || break
      ops=$((ops - 1)); i=$((i + 1))
    done
  done
  TF_PP=$i
}

# _tf_long_kind <name> — TF_LK: how the wrapper of _tf_wrapper_grammar's
# lists reads --<name>: value (it takes the next word), flag (it does not),
# or empty when not known. A name is read as getopt_long reads it: its own
# entry, or else every entry it is a prefix of (command-parse.sh's
# _bd_is_opt), known when all of those agree (--adj is --adjustment).
_tf_long_kind() {
  local o v=0 f=0
  TF_LK=""
  case " $TF_WL " in *" $1 "*) TF_LK=value; return 0 ;; esac
  case " $TF_WLF " in *" $1 "*) TF_LK=flag; return 0 ;; esac
  for o in $TF_WLF; do _bd_is_opt "--$1" "--$o" "--$1" && f=1; done
  for o in $TF_WL; do _bd_is_opt "--$1" "--$o" "--$1" && v=1; done
  if [ "$v" = 1 ] && [ "$f" = 0 ]; then TF_LK=value
  elif [ "$f" = 1 ] && [ "$v" = 0 ]; then TF_LK=flag
  fi
  return 0
}

# _tf_cmdword <from> — BD_CMDI: the program of the simple command from
# TOK[from], as _bd_command_word finds it with _tf_target. When that skip
# stopped at a word named like the script (or a pattern of it) after a
# wrapper, the word counts as the program only in the program position the
# wrappers' grammar gives; otherwise it is an argument of the program there
# (`timeout 5 grep flow-factory.sh x`, `xargs grep -l flow-factory.sh`), and
# BD_CMDI is that program. When an option on the way is one the grammar
# does not know exactly (TF_PPSURE=0), the script word stays the program,
# so the call is counted.
_tf_cmdword() {
  local i
  _bd_command_word _tf_target "$1"
  [ "${#BD_WRAPI[@]}" -gt 0 ] || return 0
  i=$BD_CMDI
  [ "$i" -lt "${#TOK[@]}" ] || return 0
  _tf_is_script "${TOK[i]}" || _tf_glob_name "${TOK[i]}" || return 0
  _tf_prog_pos "$1"
  if [ "$TF_PP" -lt "$i" ] && [ "$TF_PPSURE" = 1 ]; then BD_CMDI=$TF_PP; fi
  return 0
}

# _tf_opt <index> <name> — TF_OPT: the value of --<name> v or --<name>=v
# among TOK[index..]; 1 when absent.
_tf_opt() {
  local k
  for ((k = $1; k < ${#TOK[@]}; k++)); do
    case "${TOK[k]}" in
      "--$2") TF_OPT="${TOK[k+1]:-}"; return 0 ;;
      "--$2="*) TF_OPT="${TOK[k]#--"$2"=}"; return 0 ;;
    esac
  done
  return 1
}

# _tf_call <index> — TOK[index] is the subcommand word of a factory call;
# a person call is added to TF_CALLS as "<subcommand>\t<detail>". A person
# call in a segment that changes the directory or the environment first
# (TF_SEGPRE) sets TF_SHIFTED.
_tf_call() {
  local before=${#TF_CALLS[@]}
  _tf_call_add "$1"
  if [ "${#TF_CALLS[@]}" -gt "$before" ] && [ "$TF_SEGPRE" = 1 ]; then TF_SHIFTED=1; fi
  return 0
}

# A call is unread when its words come from input (after xargs or
# parallel), when the subcommand word is an expansion or a pattern bash
# expands, and for a person subcommand when any later word is one or holds
# a $ (what the ask shows would not be what runs; for answer it may hold
# --text).
_tf_call_add() {
  local j="$1" s="${TOK[$1]:-}" first k
  if [ "$TF_ARGIN" = 1 ]; then TF_CALLS+=("unread	"); return 0; fi
  [ -n "$s" ] || return 0
  if _tf_unread_word "$j" || [[ "$s" == *'$'* ]]; then
    TF_CALLS+=("unread	"); return 0
  fi
  case "$s" in
    next|wait) TF_MODE_CALL=1 ;;
    run)
      # The headless runner is never started from a session in this form
      # (plan 1c B17 step 5): denied in every mode, whatever follows.
      TF_CALLS+=("run	"); return 0 ;;
    runner)
      # runner start asks as a person subcommand does; print-launchd and
      # print-cron start nothing and stay untiered; any other word, or an
      # expansion, cannot be read.
      case "${TOK[j+1]:-}" in
        print-launchd|print-cron) [ "$((j + 2))" -ge "${#TOK[@]}" ] && return 0 ;;
      esac
      if _tf_unread_word "$((j + 1))" || [[ "${TOK[j+1]:-}" == *'$'* ]] || [ "${TOK[j+1]:-}" != start ]; then
        TF_CALLS+=("unread	"); return 0
      fi
      TF_MODE_CALL=1
      for ((k = j + 2; k < ${#TOK[@]}; k++)); do
        if _tf_unread_word "$k" || [[ "${TOK[k]}" == *'$'* ]]; then TF_CALLS+=("unread	"); return 0; fi
      done
      if [ -z "$TF_ASKED" ]; then
        for ((k = j; k < ${#TOK[@]}; k++)); do TF_ASKED="$TF_ASKED${TF_ASKED:+ }${TOK[k]}"; done
      fi
      TF_CALLS+=("runner start	")
      return 0 ;;
  esac
  case " $_TF_PERSON " in *" $s "*) ;; *) return 0 ;; esac
  TF_MODE_CALL=1
  for ((k = j + 1; k < ${#TOK[@]}; k++)); do
    if _tf_unread_word "$k" || [[ "${TOK[k]}" == *'$'* ]]; then
      TF_CALLS+=("unread	"); return 0
    fi
  done
  first="${TOK[j+1]:-}"
  if [ -z "$TF_ASKED" ]; then
    for ((k = j; k < ${#TOK[@]}; k++)); do TF_ASKED="$TF_ASKED${TF_ASKED:+ }${TOK[k]}"; done
  fi
  case "$s" in
    answer)
      _tf_opt "$((j + 1))" text || return 0
      TF_CALLS+=("answer	answer $first, text: $TF_OPT") ;;
    confirm)
      TF_CALLS+=("confirm	$first") ;;
    approve-spec)
      local h="none" hd="none"
      _tf_opt "$((j + 1))" spec-hash && h="$TF_OPT"
      _tf_opt "$((j + 1))" head && hd="$TF_OPT"
      TF_CALLS+=("approve-spec	approve-spec $first: spec_hash: $h; head: $hd; spec file: none recorded") ;;
    *) TF_CALLS+=("$s	") ;;
  esac
}

# _tf_gh_post <index> — TOK[index] is gh; 0 when it posts a comment or a review.
_tf_gh_post() {
  local k=$(($1 + 1)) n=${#TOK[@]}
  while [ "$k" -lt "$n" ]; do
    case "${TOK[k]}" in
      -R|--repo) k=$((k + 2)) ;;
      -*) k=$((k + 1)) ;;
      *) break ;;
    esac
  done
  case "${TOK[k]:-} ${TOK[k+1]:-}" in "issue comment"|"pr comment") return 0 ;; esac
  [ "${TOK[k]:-}" = api ] || return 1
  for ((k = k + 1; k < n; k++)); do
    [[ "${TOK[k]}" =~ (^|/)(comments|reviews)(/|\?|$) ]] && return 0
  done
  return 1
}

# _tf_interp <index> <name> — TOK[index] is a shell or a language. Its
# options are read as it reads them, so that an option's value is not taken
# for the script: for a shell as _bd_shell_reads_stdin does (-o, -O, +o,
# +O, also at the end of a bundle, --rcfile and --init-file take the next
# word; c or s in a bundle); for python as block-secrets.sh's
# _inline_scripts does (-W, -X and -Q take the next word unless the value is
# attached, --check-hash-based-pycs takes the next word, -m ends the options
# with the module, -c with the script). TF_IK is then carrier (TF_IS holds
# the -c script), call (TF_IJ is the index of the subcommand word: a script
# named flow-factory.sh or _flow_factory.py, or the module _flow_factory),
# unread (the script word or the module is a pattern that could match the
# engine), stdin (a shell or python that reads its script from its input:
# -s, `-`, /dev/stdin, or no script word), or none.
_tf_interp() {
  local k=$(($1 + 1)) n=${#TOK[@]} w rest c py=0 sh=0 carrier=0 stdin=0
  TF_IK=none; TF_IJ=0; TF_IS=""; TF_ISI=-1
  case "$2" in python|python[0-9]*) py=1 ;; esac
  _bd_is_shell "$2" && sh=1
  while [ "$k" -lt "$n" ]; do
    w="${TOK[k]}"
    case "$w" in
      --) k=$((k + 1)); break ;;
      -|''|[!-+]*) break ;;
    esac
    if [ "$py" = 1 ]; then
      case "$w" in
        +*) break ;;
        -V|--version|-h|--help) return 0 ;;
        --check-hash-based-pycs) k=$((k + 2)); continue ;;
        --*) k=$((k + 1)); continue ;;
      esac
      rest="${w#-}"
      while [ -n "$rest" ]; do
        c="${rest:0:1}"; rest="${rest:1}"
        case "$c" in
          c)
            TF_IK=carrier
            if [ -n "$rest" ]; then TF_IS="$rest"; else TF_IS="${TOK[k+1]:-}"; TF_ISI=$((k + 1)); fi
            return 0 ;;
          m)
            if [ -z "$rest" ]; then k=$((k + 1)); rest="${TOK[k]:-}"; fi
            if [ "$rest" = _flow_factory ]; then TF_IK=call; TF_IJ=$((k + 1))
            elif [ "${TOKQ[k]:-0}" != 1 ] && _tf_glob_name "$rest"; then TF_IK=unread
            fi
            return 0 ;;
          [WXQ]) [ -n "$rest" ] || k=$((k + 1)); rest="" ;;
        esac
      done
      k=$((k + 1))
      continue
    fi
    # perl, ruby, node and bun take their script after -e (perl -ne, -le,
    # -E); node and bun also after -p, --eval and --print.
    if [ "$sh" = 0 ]; then
      case "$w" in
        -e|-E|-[A-Za-z]*[eE]) TF_IK=carrier; TF_IS="${TOK[k+1]:-}"; TF_ISI=$((k + 1)); return 0 ;;
        --eval|--print|-p)
          case "$2" in node|bun) TF_IK=carrier; TF_IS="${TOK[k+1]:-}"; TF_ISI=$((k + 1)); return 0 ;; esac ;;
      esac
    fi
    case "$w" in
      --version|--help) [ "$sh" = 1 ] && return 0; k=$((k + 1)) ;;
      --rcfile|--init-file) k=$((k + 2)) ;;
      --*) k=$((k + 1)) ;;
      [-+]*c*) carrier=1; k=$((k + 1)) ;;
      [-+]*s*) stdin=1; k=$((k + 1)) ;;
      [-+]*[oO]*) k=$((k + 2)) ;;
      *) k=$((k + 1)) ;;
    esac
  done
  if [ "$carrier" = 1 ]; then TF_IK=carrier; TF_IS="${TOK[k]:-}"; TF_ISI=$k; return 0; fi
  if [ "$sh" = 1 ] || [ "$py" = 1 ]; then
    if [ "$stdin" = 1 ] || [ "$k" -ge "$n" ]; then TF_IK=stdin; return 0; fi
    case "${TOK[k]}" in -|/dev/stdin|/dev/fd/0|/proc/self/fd/0) TF_IK=stdin; return 0 ;; esac
  fi
  [ "$k" -lt "$n" ] || return 0
  if _tf_is_script "${TOK[k]}"; then TF_IK=call; TF_IJ=$((k + 1))
  elif [ "${TOKQ[k]:-0}" != 1 ] && _tf_glob_name "${TOK[k]}"; then TF_IK=unread
  fi
  return 0
}

# _tf_probe <text> <depth> — read a -c script on its own, leaving TF_CALLS,
# TF_NSEG and the other results as they were. TF_PROBE_CALL=1 when it holds
# a person call, TF_PROBE_UNREAD=1 when it holds a call that cannot be read.
_tf_probe() {
  local -a saved=(${TF_CALLS[@]+"${TF_CALLS[@]}"})
  local s_nseg="$TF_NSEG" s_shift="$TF_SHIFTED" s_fail="$TF_SCAN_FAIL" s_post="$TF_POST" s_pre="$TF_SEGPRE" s_argin="$TF_ARGIN" c
  TF_CALLS=(); TF_PROBE_CALL=0; TF_PROBE_UNREAD=0
  _tf_scan_text "$1" "$2"
  for c in ${TF_CALLS[@]+"${TF_CALLS[@]}"}; do
    case "$c" in unread*) TF_PROBE_UNREAD=1 ;; *) TF_PROBE_CALL=1 ;; esac
  done
  TF_CALLS=(${saved[@]+"${saved[@]}"})
  TF_NSEG="$s_nseg"; TF_SHIFTED="$s_shift"; TF_SCAN_FAIL="$s_fail"; TF_POST="$s_post"; TF_SEGPRE="$s_pre"; TF_ARGIN="$s_argin"
}

# _tf_dispatch <index> <depth> — TOK[index] is the program of a simple
# command: find the factory call or the comment post it makes.
_tf_dispatch() {
  local i="$1" d="$2" n=${#TOK[@]} w b j k
  [ "$i" -lt "$n" ] || return 0
  w="${TOK[i]}"; b="${w##*/}"
  if _tf_is_script "$w"; then _tf_call "$((i + 1))"; return 0; fi
  # A program word that is a pattern bash expands and that could match the
  # script (flow-fac*.sh, flow-factor?.sh, flow-fact{ory,}.sh) cannot be
  # read, whatever its subcommand.
  if [ "${TOKQ[i]:-0}" != 1 ] && _tf_glob_name "$w"; then TF_CALLS+=("unread	"); return 0; fi
  if [ "$b" = gh ]; then _tf_gh_post "$i" && TF_POST=1; return 0; fi
  # A word that is one quoted string is neither split nor expanded as a
  # pattern, so when the part after its last / holds no expansion, that part
  # is the program's name as bash runs it ("$ROOT/bin/flow-s1.sh"), whatever
  # the folder: the script only when that name is (_tf_is_script above).
  if { [ "${TOKE[i]:-0}" = 1 ] || [[ "$w" == *'$'* ]]; } && ! { [ "${TOKQ[i]:-0}" = 1 ] && _tf_fixed_name "$w"; }; then
    # A program named by a variable, in a command that names the script. A
    # word that names the script and expands outside quotes
    # (flow-factory.sh${IFS}cancel) may split into the script and its
    # subcommand, so it is unread.
    _tf_names_any "$TF_CMD" || return 0
    if [ "${TOKQ[i]:-0}" != 1 ] && _tf_names_file "$w"; then TF_CALLS+=("unread	"); return 0; fi
    if _tf_is_script "${TOK[i+1]:-}"; then j=$((i + 2)); else j=$((i + 1)); fi
    _tf_call "$j"
    return 0
  fi
  case "$b" in
    eval)
      # eval runs its words, joined by spaces, as a command of this shell.
      # It counts as a command of its own, so a call through it is never
      # the whole command.
      local text=""
      for ((k = i + 1; k < n; k++)); do text="$text${text:+ }${TOK[k]}"; done
      [ -n "$text" ] || return 0
      if [ "$d" -ge 4 ]; then
        _tf_names_any "$text" && TF_CALLS+=("unread	")
        return 0
      fi
      _tf_scan_text "$text" "$((d + 1))"
      return 0 ;;
    source|.)
      k=$((i + 1))
      case "${TOK[k]:-}" in --) k=$((k + 1)) ;; -p) k=$((k + 2)) ;; esac
      [ "$k" -lt "$n" ] || return 0
      if _tf_is_script "${TOK[k]}"; then
        _tf_call "$((k + 1))"
      elif { _tf_unread_word "$k" || [[ "${TOK[k]}" == *'$'* ]]; } && _tf_names_any "$TF_CMD"; then
        TF_CALLS+=("unread	")
      fi
      return 0 ;;
    find)
      # The program after -exec, -execdir, -ok or -okdir runs once per file
      # found (and for -execdir and -okdir in that file's folder), so a
      # person call there is never the whole command.
      local pre="$TF_SEGPRE"
      for ((k = i + 1; k < n; k++)); do
        case "${TOK[k]}" in
          -exec|-execdir|-ok|-okdir)
            _tf_cmdword "$((k + 1))"
            # `{}` (or another pattern) as the program is a file find found.
            if _tf_unread_word "$BD_CMDI" && _tf_names_any "$TF_CMD"; then
              TF_CALLS+=("unread	"); continue
            fi
            TF_SEGPRE=1
            _tf_dispatch "$BD_CMDI" "$d"
            TF_SEGPRE="$pre" ;;
        esac
      done
      return 0 ;;
  esac
  if _bd_is_language "$b" || _bd_is_shell "$b" || _tf_is_python "$b"; then
    _tf_interp "$i" "$b"
    case "$TF_IK" in
      carrier)
        # A -c script is read on its own as well. The -c is not a command
        # of its own when a person call was found in its script (that
        # script's commands are counted where the expansion of quoted words
        # put them), and what the -c's command changes first (env -C, an
        # assignment) applies to that call.
        local script="$TF_IS"
        # A script that is an expansion ("$X"), in a command that names
        # either file, cannot be read.
        if [ "$TF_ISI" -ge 0 ] && [ "${TOKE[TF_ISI]:-0}" = 1 ] && _tf_names_any "$TF_CMD"; then
          TF_CALLS+=("unread	")
          return 0
        fi
        if [ "$d" -ge 4 ]; then
          _tf_names_any "$script" && TF_CALLS+=("unread	")
          return 0
        fi
        _tf_probe "$script" "$((d + 1))"
        [ "$TF_PROBE_UNREAD" = 1 ] && TF_CALLS+=("unread	")
        if [ "$TF_PROBE_CALL" = 1 ]; then
          TF_NSEG=$((TF_NSEG - 1))
          [ "$TF_SEGPRE" = 1 ] && TF_SHIFTED=1
        fi
        # A language's script is not shell: one that names the engine is a
        # call this reading cannot follow.
        if ! _bd_is_shell "$b" && _tf_names_file "$script"; then TF_CALLS+=("unread	"); fi ;;
      call) _tf_call "$TF_IJ" ;;
      unread) TF_CALLS+=("unread	") ;;
      # A shell reading its script from its input, in a command that names
      # either file, may be running the engine; so may python, in a command
      # that names _flow_factory.py.
      stdin)
        if _bd_is_shell "$b"; then
          _tf_names_any "$TF_CMD" && TF_CALLS+=("unread	")
        else
          _tf_names_py "$TF_CMD" && TF_CALLS+=("unread	")
        fi ;;
    esac
  fi
  return 0
}

# _tf_shell_opt <index> — TOK[index] is flock's or script's -c or --command,
# in any of its spellings (-c <cmd>, -c<cmd>, a bundle such as -xc <cmd>,
# --command <cmd>, --command=<cmd>, and a prefix of --command such as
# --comm, which both programs accept when it is not ambiguous; an ambiguous
# one is read as --command too, which only reads more): TF_SHOPT is the
# command, its first character 1 when the word it came from is an
# expansion and 0 otherwise. 1 when the word is no such option. The
# wrapper is $wrap.
_tf_shell_opt() {
  local k="$1" w="${TOK[$1]}" rest c name
  case "$w" in
    --?*)
      name="${w#--}"; name="${name%%=*}"
      case command in "$name"*) ;; *) return 1 ;; esac
      case "$w" in *=*) TF_SHOPT="${TOKE[k]:-0}${w#*=}"; return 0 ;; esac
      k=$((k + 1)); [ "$k" -lt "${#TOK[@]}" ] || return 1
      TF_SHOPT="${TOKE[k]:-0}${TOK[k]}"; return 0 ;;
    --|-) return 1 ;;
    -?*) ;;
    *) return 1 ;;
  esac
  _tf_wrapper_grammar "$wrap"
  rest="${w#-}"
  while [ -n "$rest" ]; do
    c="${rest:0:1}"; rest="${rest:1}"
    case "$TF_WV" in *"$c"*) ;; *) continue ;; esac
    # Another option that takes a value takes the rest of the word.
    [ "$c" = c ] || return 1
    if [ -n "$rest" ]; then TF_SHOPT="${TOKE[k]:-0}$rest"; return 0; fi
    k=$((k + 1)); [ "$k" -lt "${#TOK[@]}" ] || return 1
    TF_SHOPT="${TOKE[k]:-0}${TOK[k]}"; return 0
  done
  return 1
}

# _tf_scan — read TF_CMD by program words: TF_CALLS (person calls),
# TF_MODE_CALL=1 for a call the session's mode record is written for (next,
# wait, runner start or a person subcommand, plan B11), TF_ASKED the first
# person call's subcommand and arguments as plain words, TF_POST=1
# for a comment post, TF_SCAN_FAIL=1 when a part could not be read, TF_NSEG
# the number of commands (a shell's -c that only carries a person call is
# not counted; its script's commands are), and TF_SHIFTED=1 when a person
# call has an assignment, or a wrapper's -C, -D or --chdir, before it, or
# runs from find.
_tf_scan() {
  TF_CALLS=(); TF_POST=0; TF_SCAN_FAIL=0; TF_NSEG=0; TF_SHIFTED=0; TF_SEGPRE=0; TF_ARGIN=0
  TF_MODE_CALL=0; TF_ASKED=""
  _tf_scan_text "$TF_CMD" 0
  TF_SCANNED=1
}

# _tf_scan_text <text> <depth> — the segments of the text and of the quoted
# words that run as commands (expanded again until none is left, up to four
# levels, so `bash -c "bash -c '...'"` is read), each read by _tf_dispatch.
_tf_scan_text() {
  local BD_LANG_DATA=0 BD_BLANK_BODIES=0 BD_SEG_ALT=0 BD_SEG_MARK=0 BD_SPLIT_EXP=0 BD_SEG_CASE=1
  local -a TOK=() TOKE=() TOKQ=() BD_HSTR=() BD_RDIR=() BD_WRAPI=()
  local BD_RIN=0 BD_CMDI=0 BD_CODE="" BD_KEPT_BODY=0 BD_UNBALANCED=0
  local seg segs n i k code more lvl wrap lim
  local -a nested=()
  _bd_strip_noncode "$1" || { TF_SCAN_FAIL=1; return 0; }
  code="$BD_CODE"; more="$BD_CODE"
  for lvl in 1 2 3 4; do
    BD_CODE="$more"
    _bd_expand_interpreter_args
    more="${BD_CODE:${#more}}"
    [ -n "$more" ] || break
    code="$code$more"
  done
  segs=$(_bd_segments "$code") || TF_SCAN_FAIL=1
  while IFS= read -r seg; do
    case "$seg" in
      '') continue ;;
      __BD_UNBALANCED__|__BD_SEG_FAIL__) TF_SCAN_FAIL=1; continue ;;
    esac
    case "$seg" in __BD_ALT__*) seg="${seg:10}" ;; esac
    case "$seg" in __BD_PIPE__*) seg="${seg:11}" ;; esac
    TF_NSEG=$((TF_NSEG + 1))
    # A case statement's head and pattern lists (BD_SEG_CASE) run no
    # program: a pattern such as `*)` is not the program `*`. They still
    # count as commands, so a call in a clause is never the whole command.
    case "$seg" in __BD_CASE__*) continue ;; esac
    _bd_words "$seg" || { TF_SCAN_FAIL=1; continue; }
    n=${#TOK[@]}
    # The worker's git check (_tf_worker_git): every word of the segment
    # whose last part is git, in any case, is read as a git call, so a git
    # behind a wrapper, or a wrapper's value that is git, is never skipped.
    if [ "${TF_GITCHK:-0}" = 1 ]; then
      for ((k = 0; k < n; k++)); do
        case "${TOK[k]##*/}" in [Gg][Ii][Tt]) _tf_git_program "$k" || TF_GITBAD=1 ;; esac
      done
    fi
    _tf_cmdword 0
    i=$BD_CMDI
    TF_SEGPRE=0; TF_ARGIN=0; wrap=""; nested=()
    for ((k = 0; k < i && k < n; k++)); do
      case "${TOK[k]}" in
        [A-Za-z_]*=*|--chdir|--chdir=*) TF_SEGPRE=1 ;;
        --*) ;;
        -*[CD]*) TF_SEGPRE=1 ;;
      esac
      # A wrapper's option that holds a command of its own in the same word
      # (env -S'...', --split-string=...) and names the script is a call
      # this reading cannot split. Other options (grep --include=..., rsync
      # --exclude=...) only name a file. env -S '...', with its command in
      # the next word, is read where quoted words that run as commands are
      # (command-parse.sh counts env among the programs that run their
      # quoted words).
      if [[ "${TOK[k]}" == --split-string* || "${TOK[k]}" =~ ^-[A-Za-z0-9]*S ]]; then
        _tf_names_file "${TOK[k]}" && TF_CALLS+=("unread	")
      fi
    done
    # flock -c and --command, and script -c, hand their value to a shell:
    # the value is read below as a command of its own, as eval's words are,
    # so a call there is never the whole command. The options are looked
    # for up to the program the wrappers' grammar gives (a lock file that is
    # an expansion, "$LOCK", is where _bd_command_word stops, and the -c
    # after it still runs), so grep's -c in `flock /tmp/l grep -c x` is not
    # read; when an option on the way is one the grammar does not know,
    # up to BD_CMDI when that is later.
    case " ${TOK[*]##*/} " in
      *" flock "*|*" script "*)
        _tf_prog_pos 0
        lim=$TF_PP
        [ "$TF_PPSURE" = 1 ] || [ "$lim" -ge "$i" ] || lim=$i
        for ((k = 0; k < lim && k < n; k++)); do
          case " $_BD_WRAPPERS " in *" ${TOK[k]##*/} "*) wrap="${TOK[k]##*/}"; continue ;; esac
          case "$wrap" in flock|script) _tf_shell_opt "$k" && nested+=("$TF_SHOPT") ;; esac
        done ;;
    esac
    # xargs and parallel add words from their input to the command.
    for k in ${BD_WRAPI[@]+"${BD_WRAPI[@]}"}; do
      case "${TOK[k]##*/}" in xargs|parallel) TF_ARGIN=1 ;; esac
    done
    _tf_dispatch "$i" "$2"
    TF_ARGIN=0
    for k in ${nested[@]+"${nested[@]}"}; do
      if [ "${k:0:1}" = 1 ]; then
        # A command that is an expansion, in a command that names either
        # file, cannot be read.
        _tf_names_any "$TF_CMD" && TF_CALLS+=("unread	")
      elif [ "$2" -ge 4 ]; then
        _tf_names_any "${k:1}" && TF_CALLS+=("unread	")
      else
        _tf_scan_text "${k:1}" "$(($2 + 1))"
      fi
    done
  done <<TF_SEGS_EOF
$segs
TF_SEGS_EOF
  return 0
}

# _tf_ask_reason — the ask's text for TF_CALLS, or 1 when a confirm's stored
# literal cannot be shown (then the call is denied).
_tf_ask_reason() {
  local c sub detail out cwd first
  cwd="$TF_CWD"
  [ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$PWD"
  TF_REASON="Flow factory: this is a person command. In a session it runs only when you approve it here; approve only if you, not the model, mean it. Command: $TF_CMD"
  for c in "${TF_CALLS[@]}"; do
    sub="${c%%	*}"; detail="${c#*	}"
    case "$sub" in
      unread) return 1 ;;
      confirm)
        [ -n "$detail" ] || return 1
        out=$(cd "$cwd" 2>/dev/null && "$PLUGIN_ROOT/bin/flow-factory.sh" status --intent "$detail" < /dev/null 2>/dev/null) || return 1
        first="${out%%$'\n'*}"
        case "$first" in "INTENT id=$detail "*) ;; *) return 1 ;; esac
        TF_REASON="$TF_REASON

The write that confirm $detail releases, as the engine recorded it:
$out" ;;
      approve-spec)
        _tf_spec_file "$detail"
        TF_REASON="$TF_REASON
$TF_SPEC_DETAIL" ;;
      *) [ -n "$detail" ] && TF_REASON="$TF_REASON
$detail" ;;
    esac
  done
  return 0
}

# _tf_spec_file <approve-spec detail> — TF_SPEC_DETAIL: the detail with
# "spec file: none recorded" replaced by "spec file: <spec_file>@<first 12
# hex of spec_commit>" when the read-only `status --json --issue <n>
# --jobs-only` (the job lists alone, none of the status lines) of this
# plugin's own bin/flow-factory.sh (run as the confirm lookup runs, from the
# command's cwd, stdin from /dev/null, stderr discarded) gives the job both
# (design-step D-19). The job is the approve-spec argument, a job key
# issue-<n>-j<k> or an issue number. Any failure keeps the detail as it is.
_tf_spec_file() {
  local detail="$1" job n out file commit
  TF_SPEC_DETAIL="$detail"
  job="${detail#approve-spec }"; job="${job%%:*}"
  case "$job" in
    issue-*-j*) n="${job#issue-}"; n="${n%%-j*}" ;;
    *) n="$job" ;;
  esac
  case "$n" in ''|*[!0-9]*) return 0 ;; esac
  command -v jq >/dev/null 2>&1 || return 0
  out=$(cd "$cwd" 2>/dev/null && "$PLUGIN_ROOT/bin/flow-factory.sh" status --json --issue "$n" --jobs-only < /dev/null 2>/dev/null) || return 0
  file=$(printf '%s' "$out" | jq -r --arg k "$job" --argjson n "$n" \
    '[.jobs[]? | select(.issue == $n and (($k | test("^[0-9]+$")) or .key == $k))][0] | .spec_file // empty | strings' 2>/dev/null) || return 0
  commit=$(printf '%s' "$out" | jq -r --arg k "$job" --argjson n "$n" \
    '[.jobs[]? | select(.issue == $n and (($k | test("^[0-9]+$")) or .key == $k))][0] | .spec_commit // empty | strings' 2>/dev/null) || return 0
  case "$commit" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;; *) return 0 ;; esac
  case "$file" in ''|*$'\n'*) return 0 ;; esac
  TF_SPEC_DETAIL="${detail%spec file: none recorded}spec file: $file@${commit:0:12}"
}

# _tf_scan_value <text> — without jq, read the command text TF_VAL by
# program words (TF_CMD is set to it); 1 when the parser does not load.
_tf_scan_value() {
  TF_CMD="$1"
  _tf_load_parser || return 1
  _tf_scan
  return 0
}

# The programs git runs a program for on the remote side, each with the
# long options that name it, as <program>:<option>,<option>. It mirrors
# GIT_FETCH_PROGRAM_OPTS in bin/_flow_factory.py, which a test compares it
# with. git clone also takes the program as -u.
_TF_GIT_PROGRAM_OPTS="fetch:upload-pack pull:upload-pack ls-remote:upload-pack,exec clone:upload-pack fetch-pack:upload-pack,exec archive:exec"
# git clone's one-letter options that take a value (GIT_CLONE_SHORT_VALUES).
_TF_GIT_CLONE_SHORT_VALUES=objc
# The one program a worker's git may name for the remote side.
_TF_GIT_UPLOAD_PACK=git-upload-pack

# _tf_git_value <index> <value> <word index> — the value an option names is
# git-upload-pack, written as a plain word (TOKE, the expansion mark, is
# read for the word it came from); 1 otherwise, also when it is missing.
_tf_git_value() {
  [ "$3" -lt "${#TOK[@]}" ] || return 1
  [ "${TOKE[$3]:-0}" != 1 ] && [ "$2" = "$_TF_GIT_UPLOAD_PACK" ]
}

# _tf_git_program <index> — TOK[index] is git: 0 when the call names no
# program for the remote side other than git-upload-pack, 1 when it does.
# git's own options are stepped over as lib/tier-runtime.sh steps over them;
# then a call to one of _TF_GIT_PROGRAM_OPTS is read as git_fetch_names_program
# (bin/_flow_factory.py) reads it, up to --: a long option of the program's
# list by any prefix git takes (--upl=), its value attached after = or the
# next word; and for clone, -u in a bundle of short options up to one that
# takes a value, its value the rest of the word or the next word. Every
# occurrence is read, so a second option after an allowed one counts.
_tf_git_program() {
  local i=$(($1 + 1)) n=${#TOK[@]} w sub e names="" opt text k c v
  while [ "$i" -lt "$n" ]; do
    case "${TOK[i]}" in
      -C|-c|--git-dir|--work-tree|--namespace|--config-env|--attr-source|--shallow-file) i=$((i + 2)) ;;
      -*) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  [ "$i" -lt "$n" ] || return 0
  sub="${TOK[i]}"
  for e in $_TF_GIT_PROGRAM_OPTS; do
    [ "${e%%:*}" = "$sub" ] && names="${e#*:}"
  done
  [ -n "$names" ] || return 0
  for ((k = i + 1; k < n; k++)); do
    w="${TOK[k]}"
    [ "$w" = -- ] && break
    case "$w" in
      --*)
        text="${w#--}"; text="${text%%=*}"
        [ -n "$text" ] || continue
        for opt in ${names//,/ }; do
          case "$opt" in "$text"*) ;; *) continue ;; esac
          case "$w" in
            *=*) _tf_git_value "$k" "${w#*=}" "$k" || return 1 ;;
            *) _tf_git_value "$k" "${TOK[k+1]:-}" "$((k + 1))" || return 1 ;;
          esac
          break
        done ;;
      -?*)
        [ "$sub" = clone ] || continue
        for ((c = 1; c < ${#w}; c++)); do
          case "${w:c:1}" in
            u)
              v="${w:c+1}"
              if [ -n "$v" ]; then _tf_git_value "$k" "$v" "$k" || return 1
              else _tf_git_value "$k" "${TOK[k+1]:-}" "$((k + 1))" || return 1
              fi
              break ;;
            ["$_TF_GIT_CLONE_SHORT_VALUES"]) break ;;
          esac
        done ;;
    esac
  done
  return 0
}

# _tf_worker_git <text> — in a worker, the command (TF_CMD with jq, else the
# command read from the payload) names no program for git's remote side but
# git-upload-pack (decisions "--upload-pack"); 1 when it names another or
# cannot be read. A remote.<name>.uploadpack key in any spelling (-c,
# --config, --config-env, GIT_CONFIG_KEY_<n>, GIT_CONFIG_PARAMETERS, git
# config) is denied whatever its value: it is found in the text, in any case
# (git reads a key's section and name in any case). The options are found by
# words, in every command of a chain, behind a wrapper and in a bash -c
# (_tf_scan_text reads each word that is git). A command with no git in it,
# in any case, is not read. A command the parser cannot read
# is denied when it names one of _TF_GIT_PROGRAM_OPTS's programs as a word.
_tf_worker_git() {
  local nc=0 r=0 save="$TF_CMD" e
  local -a calls=(${TF_CALLS[@]+"${TF_CALLS[@]}"})
  _tf_strip "$1"
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  case "$TF_STRIPPED" in *uploadpack*) r=1 ;; esac
  [ "$nc" = 1 ] || shopt -u nocasematch
  [ "$r" = 0 ] || return 1
  shopt -s nocasematch
  case "$TF_STRIPPED" in *git*) ;; *) r=2 ;; esac
  [ "$nc" = 1 ] || shopt -u nocasematch
  [ "$r" = 0 ] || return 0
  _tf_load_parser || return 1
  TF_CMD="$1"; TF_GITCHK=1; TF_GITBAD=0
  _tf_scan
  TF_GITCHK=0; TF_CMD="$save"
  [ "$TF_GITBAD" = 0 ] || r=1
  if [ "$TF_SCAN_FAIL" = 1 ]; then
    for e in $_TF_GIT_PROGRAM_OPTS; do
      case " $TF_STRIPPED " in *[!A-Za-z0-9_-]"${e%%:*}"[!A-Za-z0-9_-]*) r=1 ;; esac
    done
  fi
  TF_CALLS=(${calls[@]+"${calls[@]}"})
  return "$r"
}

# _tf_state_root — TF_STATE_ROOT: $XDG_STATE_HOME when it is absolute, else
# <home>/.local/state, from this hook's own environment (the claude
# process's, never the Bash command's), with <home> the one
# cascade-resolve.sh --user-home gives (the engine's, so a HOME the
# repository's settings set does not move the folder); 1 when the resolver
# gives no absolute home. The home is asked for once per hook run.
_TF_USER_HOME=""
_TF_USER_HOME_DONE=0
_tf_state_root() {
  TF_STATE_ROOT=""
  case "${XDG_STATE_HOME:-}" in /*) TF_STATE_ROOT="$XDG_STATE_HOME"; return 0 ;; esac
  if [ "$_TF_USER_HOME_DONE" = 0 ]; then
    _TF_USER_HOME_DONE=1
    _TF_USER_HOME=$("${BASH:-bash}" "${PLUGIN_ROOT:-}/bin/cascade-resolve.sh" --user-home 2>/dev/null) || _TF_USER_HOME=""
  fi
  case "$_TF_USER_HOME" in /*) TF_STATE_ROOT="${_TF_USER_HOME%/}/.local/state"; return 0 ;; esac
  return 1
}

# _tf_claude_ancestor — TF_CLAUDE_PID and TF_CLAUDE_START: the nearest
# ancestor of this hook whose program's name is exactly claude, and its
# start time as `ps -o lstart=` prints it with only LC_ALL=C in its
# environment (no TZ, as bin/_flow_factory_caller.py reads it), outer blanks
# removed. 1 when there is none or ps cannot read a step.
_tf_claude_ancestor() {
  local p="$PPID" line ppid rest start cmd prog n=0
  TF_CLAUDE_PID=""; TF_CLAUDE_START=""
  while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ "$n" -lt 4096 ]; do
    n=$((n + 1))
    line=$(env -i LC_ALL=C /bin/ps -ww -o ppid=,lstart=,command= -p "$p" 2>/dev/null) || return 1
    line="${line%%$'\n'*}"
    line="${line#"${line%%[![:space:]]*}"}"
    ppid="${line%%[!0-9]*}"
    [ -n "$ppid" ] || return 1
    rest="${line#"$ppid"}"
    rest="${rest#"${rest%%[![:space:]]*}"}"
    start="${rest:0:24}"
    start="${start%"${start##*[![:space:]]}"}"
    cmd="${rest:24}"
    cmd="${cmd#"${cmd%%[![:space:]]*}"}"
    prog="${cmd%% *}"
    if [ "${prog##*/}" = claude ]; then
      TF_CLAUDE_PID="$p"; TF_CLAUDE_START="$start"
      return 0
    fi
    [ "$ppid" != "$p" ] || return 1
    p="$ppid"
  done
  return 1
}

# _tf_sha12 <text> — the first 12 hex digits of the text's sha256; 1 when
# no sha256 tool is found.
_tf_sha12() {
  local h
  if command -v sha256sum >/dev/null 2>&1; then h=$(printf '%s' "$1" | sha256sum)
  elif command -v shasum >/dev/null 2>&1; then h=$(printf '%s' "$1" | shasum -a 256)
  else return 1
  fi
  h="${h%% *}"
  [ "${#h}" -eq 64 ] || return 1
  printf '%s' "${h:0:12}"
}

# _tf_mode_write [command] — the session's mode record (plan B11):
# <state root>/flow-factory/sessions/modes/<claude pid>-<k>.json with
# claude_pid, claude_start, session_id and permission_mode from the payload,
# at, and command when the call was asked about. Written for a non-worker
# payload jq read whose scan found next, wait, runner start or a person
# subcommand, with an atomic rename; the three folders are made 0700 when
# missing and never written through a link. Any failure writes nothing and
# leaves the decision to the rules. This hook and the engine (which clears
# command after an asked call) are the folder's only writers.
_tf_mode_write() {
  local d sid k at f t lvl
  # A further check, which no input reaches alone: every caller
  # (_tg_session_rules, _tg_person_rules and rule 4 of _tg_factory_rules)
  # has already returned for a worker. Kept so that no caller writes a
  # worker's record; TF16's FLOW_FACTORY_IO half fails only when this test,
  # _tg_session_rules' and tier-gate.sh's all miss a variable.
  [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] || return 0
  [ "$TF_JQ" = 1 ] && [ "${TF_MODE_CALL:-0}" = 1 ] || return 0
  _tf_state_root || return 0
  _tf_claude_ancestor || return 0
  k=$(_tf_sha12 "$TF_CLAUDE_START") || return 0
  [ -d "$TF_STATE_ROOT" ] || mkdir -p "$TF_STATE_ROOT" 2>/dev/null || return 0
  d="$TF_STATE_ROOT"
  for lvl in flow-factory sessions modes; do
    d="$d/$lvl"
    [ -L "$d" ] && return 0
    if [ ! -e "$d" ]; then mkdir -m 700 "$d" 2>/dev/null || return 0; fi
    [ -d "$d" ] && [ ! -L "$d" ] || return 0
  done
  sid=$(printf '%s' "$INPUT" | jq -r '.session_id // "" | strings' 2>/dev/null) || sid=""
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ) || return 0
  f="$d/$TF_CLAUDE_PID-$k.json"
  t="$d/.$TF_CLAUDE_PID-$k.json.$$"
  # A link or a folder at the record's name is not written through.
  if [ -L "$f" ]; then rm -f "$f" 2>/dev/null || return 0; fi
  [ ! -e "$f" ] || [ -f "$f" ] || return 0
  if jq -n --argjson pid "$TF_CLAUDE_PID" --arg start "$TF_CLAUDE_START" --arg sid "$sid" --arg mode "$TF_MODE" \
       --arg at "$at" --arg cmd "${1:-}" --arg has "${1:+1}" \
       '{claude_pid: $pid, claude_start: $start, session_id: (if $sid == "" then null else $sid end),
         permission_mode: (if $mode == "" then null else $mode end), at: $at}
        + (if $has == "1" then {command: $cmd} else {} end)' > "$t" 2>/dev/null \
     && mv -f "$t" "$f" 2>/dev/null; then
    return 0
  fi
  rm -f "$t" 2>/dev/null
  return 0
}

# _tf_sessions_seg <path> — the path, with `.` and `..` applied, holds the
# segments flow-factory/sessions or sessions/modes, in any case.
_tf_sessions_seg() {
  local p="$1" nc=0 r=1
  case "$p" in /*) ;; *) p="/$p" ;; esac
  _tf_norm "$p"
  shopt -q nocasematch && nc=1
  shopt -s nocasematch
  case "$TF_NORMED/" in */flow-factory/sessions/*|*/sessions/modes/*) r=0 ;; esac
  [ "$nc" = 1 ] || shopt -u nocasematch
  return "$r"
}

# _tf_names_sessions <text> — a word of the text (split as _tf_names_dir
# splits it) names a sessions folder: it holds the segments
# flow-factory/sessions or sessions/modes once `.` and `..` are applied, under
# any root; or it is an absolute path in this hook's own
# <state root>/flow-factory/sessions by identity (a link to it, another
# case). The caller also passes the text with quotes and backslashes removed.
_tf_names_sessions() {
  local w words own="" TF_SETF=0
  local IFS=$' \t\n\r;&|<>()`\'"=:{},'
  case "$-" in *f*) TF_SETF=1 ;; esac
  if _tf_state_root && [ -d "$TF_STATE_ROOT/flow-factory/sessions" ]; then own="$TF_STATE_ROOT/flow-factory/sessions"; fi
  set -f
  words=($1)
  case "$TF_SETF" in 1) ;; *) set +f ;; esac
  for w in ${words[@]+"${words[@]}"}; do
    case "$w" in */*) ;; *) continue ;; esac
    [ "${#w}" -le 4096 ] || continue
    if _tf_sessions_seg "$w"; then TF_SESS_HIT="$w"; return 0; fi
    [ -n "$own" ] || continue
    case "$w" in /*) ;; *) continue ;; esac
    _tf_norm "$w"
    local p
    for p in "$w" "$TF_NORMED"; do
      while [ -n "$p" ] && [ "$p" != / ]; do
        if [ -e "$p" ] && [ "$p" -ef "$own" ]; then TF_SESS_HIT="$w"; return 0; fi
        p="${p%/*}"
      done
    done
  done
  return 1
}

# _tf_sessions_deny <text> — deny the command when its text, as written or
# with quotes and backslashes removed, names a sessions folder
# (_tf_names_sessions). The session rules and a worker's rule 1b both call it.
_tf_sessions_deny() {
  _tf_strip "$1"
  if _tf_names_sessions "$1" || { [ "$TF_STRIPPED" != "$1" ] && _tf_names_sessions "$TF_STRIPPED"; }; then
    _tg_deny "Flow factory: this command names a session folder of the flow factory ($TF_SESS_HIT: a path holding flow-factory/sessions or sessions/modes), where only flow's hook and the factory's engine write each session's permission mode. It was not run."
  fi
  return 0
}

# _tg_session_rules — the rules for a session payload with factory text, run
# by tier-gate.sh in every repository, before its in-a-factory check (plan
# B11 step 2): the command is read and scanned once (TF_SCANNED), the mode
# record is written before any decision, and a command naming a sessions
# folder is denied. A worker's payload is left to the factory rules.
_tg_session_rules() {
  # A second check, which no input reaches alone: tier-gate.sh calls this
  # function only when its own test finds none of the three variables set.
  # Each of the two covers the other (design-step D-30).
  [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] || return 0
  local text
  _tf_read
  TF_SCANNED=0; TF_MODE_CALL=0; TF_ASKED=""
  if [ "$TF_JQ" = 1 ]; then
    text="$TF_CMD"
    # Only a text naming the engine can hold a call the record is written
    # for (a pattern program word is an unread call); in a factory,
    # _tg_factory_rules scans any other text itself.
    if _tf_names_file "$text"; then
      if _tf_load_parser; then _tf_scan; fi
    fi
  else
    text="$TF_RAW"
    _tf_raw_value && text="$TF_VAL"
  fi
  _tf_mode_write
  _tf_sessions_deny "$text"
  return 0
}

# _tf_person_rule <text> <glob text> <parsed> — rule 4 for a payload outside
# a worker, read and scanned already: in a factory it is the last of
# _tg_factory_rules; elsewhere tier-gate.sh calls it through
# _tg_person_rules. An ask rewrites the session's mode record with the asked
# command (TF_ASKED).
_tf_person_rule() {
  local text="$1" gtext="$2" parsed="$3"
  _tf_names_file "$text" || _tf_names_glob "$gtext" || return 0
  if [ "$parsed" = 0 ]; then
    # Without jq a command that cannot be read is denied, showing no part of
    # the payload. One that names either file runs only as an untiered
    # subcommand, the whole command, in plain words. One where only a
    # pattern could match a file is read by program words, and denied when
    # a program or script word is such a pattern (no mode can be read, so
    # no call is asked about).
    _tf_raw_value || _tg_deny "$(_tf_terminal "$_TF_UNKNOWN")"
    if _tf_names_file "$TF_VAL"; then
      _tf_untiered_form "$TF_VAL" && return 0
      _tg_deny "$(_tf_terminal "$TF_VAL")"
    fi
    _tf_names_glob "$TF_VAL" || return 0
    _tf_scan_value "$TF_VAL" || _tg_deny "$(_tf_terminal "$TF_VAL")"
    [ "${#TF_CALLS[@]}" -eq 0 ] && [ "$TF_SCAN_FAIL" = 0 ] && return 0
    _tg_deny "$(_tf_terminal "$TF_VAL")"
  fi
  if [ "$TF_SCAN_FAIL" = 1 ] && _tf_text_person "$TF_CMD"; then
    _tg_deny "$(_tf_terminal "$TF_CMD")"
  fi
  [ "${#TF_CALLS[@]}" -gt 0 ] || return 0
  local c
  for c in "${TF_CALLS[@]}"; do
    case "$c" in "run	"*) _tg_deny "$_TF_RUN_DENY $TF_CMD" ;; esac
  done
  # Asked about only as the whole command: in a chain, beside another
  # command, or after a change of directory or environment, what the ask
  # shows could differ from what runs.
  if [ "$TF_NSEG" -ne 1 ] || [ "$TF_SHIFTED" = 1 ]; then _tg_deny "$(_tf_terminal "$TF_CMD")"; fi
  [ "$TF_MODE" = default ] || _tg_deny "$(_tf_terminal "$TF_CMD")"
  _tf_ask_reason || _tg_deny "$(_tf_terminal "$TF_CMD")"
  [ -n "$TF_ASKED" ] && _tf_mode_write "$TF_ASKED"
  jq -cn --arg r "$TF_REASON" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}'
  exit 0
}

# _tg_person_rules — rule 4 outside a factory (tier-gate.sh calls it after
# _tg_session_rules for a non-worker payload with factory text), for a text
# that names flow-factory.sh or _flow_factory.py itself (_tf_names_file).
# Outside a factory the hook is advice (decisions q-20261125T134642Z-39294d):
# a text where only a pattern (bin/flow-fac*.sh, or a quoted regex such as
# [0-9a-f]{7}) could match the engine's name is left alone here, at no cost
# to commands in other repositories, and a person call run through such a
# pattern is left to the engine's own refusal in a session (design
# person_channels L38). In a factory every pattern call is still read.
_tg_person_rules() {
  # A second check, which no input reaches alone: tier-gate.sh calls this
  # function only outside a factory, and any worker variable makes its
  # _tg_in_factory true (design-step D-30).
  [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] || return 0
  local text gtext parsed=0
  [ "${TF_JQ:-}" != "" ] || _tf_read
  if [ "$TF_JQ" = 1 ]; then text="$TF_CMD"; else text="$TF_RAW"; fi
  _tf_names_file "$text" || return 0
  gtext="$text"
  if [ "$TF_JQ" = 0 ] && _tf_raw_value; then gtext="$TF_VAL"; fi
  if [ "$TF_JQ" = 1 ]; then
    if [ "${TF_SCANNED:-0}" = 1 ]; then parsed=1
    elif _tf_names_any "$text" || case "$text" in */flow-factory*) true ;; *) false ;; esac; then
      _tf_load_parser || _tg_deny "Flow factory: the command parser (hooks/scripts/lib/command-parse.sh) could not be loaded, so this command, which names the factory, was not run. Reinstall the flow plugin."
      _tf_scan
      parsed=1
    fi
  fi
  _tf_person_rule "$text" "$gtext" "$parsed"
}

_tg_factory_rules() {
  local text worker=""
  local wdeny="Flow factory: a worker session may run only \`flow-factory.sh context --mode\` and \`flow-factory.sh await <qid> [--max-seconds <n>]\`, each as the whole command; this command names the factory's engine (flow-factory.sh or _flow_factory.py) otherwise and was not run."
  _tf_read
  if [ "$TF_JQ" = 1 ]; then text="$TF_CMD"; else text="$TF_RAW"; fi
  # Patterns are looked for in the command itself: without jq its JSON
  # string when that can be read, since JSON's quotes and braces would join
  # the payload's own text to the command's last word.
  local gtext="$text"
  if [ "$TF_JQ" = 0 ] && _tf_raw_value; then gtext="$TF_VAL"; fi
  [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] && worker=1

  # 1. A worker session.
  if [ -n "$worker" ]; then
    if _tf_names_file "$text"; then
      local exact=""
      if [ "$TF_JQ" = 1 ]; then exact="$TF_CMD"
      elif _tf_raw_value; then exact="$TF_VAL"
      fi
      if [ -z "$exact" ] || ! _tf_worker_form "$exact"; then _tg_deny "$wdeny"; fi
    elif _tf_names_glob "$gtext"; then
      # A pattern that could match either file: denied when it is a program
      # or script word, read by program words.
      if [ "$TF_JQ" = 1 ]; then
        _tf_load_parser || _tg_deny "$wdeny"
        _tf_scan
      else
        _tf_raw_value || _tg_deny "$wdeny"
        _tf_scan_value "$TF_VAL" || _tg_deny "$wdeny"
      fi
      [ "${#TF_CALLS[@]}" -eq 0 ] && [ "$TF_SCAN_FAIL" = 0 ] || _tg_deny "$wdeny"
    fi
    # The program git runs for the remote side (decisions "--upload-pack").
    local gdeny="Flow factory: in a worker session, git may name only git-upload-pack as the program for the remote side (--upload-pack, the --exec of ls-remote, fetch-pack or archive, clone's -u, or a remote.<name>.uploadpack key); this command names another program, or could not be read, and was not run."
    if [ "$TF_JQ" = 1 ]; then
      _tf_worker_git "$TF_CMD" || _tg_deny "$gdeny"
    else
      _tf_raw_value || _tg_deny "$gdeny"
      _tf_worker_git "$TF_VAL" || _tg_deny "$gdeny"
    fi
    # 1b. A sessions folder, as the session rules read it (which skip a
    # worker): a worker never writes a mode record, and design-step D-30 lets
    # no site become more permissive for a worker. tier-gate.sh looks for
    # factory text (TG_FTEXT; unset counts as found) in the whole payload,
    # the cwd included, and a job's clone is in the worker area, by default
    # <state root>/flow-factory/<area>/worktrees/issue-N. So for a real
    # worker in that layout every payload has factory text and this rule
    # reads every command: a repository's own src/sessions/modes path is
    # denied too, which errs toward denying. The condition is a second check
    # for a payload with no factory text anywhere, which a worker sends only
    # when the worktreeRoot setting names a folder whose path holds none
    # (its git commands reach these rules without factory text): there, as
    # for a session, the command is not read.
    [ "${TG_FTEXT:-1}" = 1 ] && _tf_sessions_deny "$gtext"
  fi

  # 2. The factory directory, as written and with quotes and backslashes
  # removed (bash reads .flow/fac''tory as .flow/factory).
  if _tf_factory_dir; then
    _tf_strip "$text"
    if _tf_names_dir "$text" || { [ "$TF_STRIPPED" != "$text" ] && _tf_names_dir "$TF_STRIPPED"; }; then
      _tg_deny "Flow factory: this command names the factory directory $TF_DIR_HIT, which only the factory's engine reads and writes. Use flow-factory.sh status (or run the command in a terminal outside Claude Code)."
    fi
  fi

  # Program words, when jq read the command and it may name the factory.
  local parsed=0
  if [ "$TF_JQ" = 1 ] && [ "${TF_SCANNED:-0}" = 1 ] && [ -z "$worker" ]; then
    # _tg_session_rules scanned this command already.
    parsed=1
  elif [ "$TF_JQ" = 1 ]; then
    TF_CALLS=(); TF_POST=0; TF_SCAN_FAIL=0
    if _tf_names_any "$text" || case "$text" in */flow-factory*) true ;; *) false ;; esac; then
      _tf_load_parser || _tg_deny "Flow factory: the command parser (hooks/scripts/lib/command-parse.sh) could not be loaded, so this command, which names the factory, was not run. Reinstall the flow plugin."
      _tf_scan
      parsed=1
    fi
  fi

  # 3. A comment post naming /flow-factory.
  case "$text" in
    */flow-factory*)
      local post=0
      if [ "$parsed" = 1 ] && [ "$TF_SCAN_FAIL" = 0 ]; then post="$TF_POST"
      elif _tf_text_post "$text"; then post=1
      fi
      if [ "$post" = 1 ] && _tf_factory_enabled; then
        _tg_deny "Flow factory: this command posts an issue or pull request comment that names /flow-factory. With the factory enabled, a person command is posted by the person on GitHub, never from a session."
      fi ;;
  esac

  # 4. Person subcommands, outside a worker.
  [ -z "$worker" ] || return 0
  _tf_person_rule "$text" "$gtext" "$parsed"
}
