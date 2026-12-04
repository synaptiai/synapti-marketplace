# shellcheck shell=bash
# srt_gate.sh <command> — the srt stand-in's sandbox (see srt_standin.py):
# run <command> under a DEBUG trap that reads each top-level simple command's
# text and skips it, printing srt's refusal forms, when it reaches a host off
# the list, reads a denied path or writes outside the allowed folders. Lists
# come from srt_standin.py, one entry per line: FX_HOSTS, FX_DENIED_HOSTS,
# FX_DENY_READ, FX_WRITE_ROOTS, FX_DENY_WRITE; FX_WRITE_OFF lets writes
# through, FX_DEBUG prints srt's debug line for a blocked connection. Written
# for bash 3.2.

_fx_last=""

# _fx_expand <word> — set _fx_w to the word with $NAME and ${NAME} expanded
# from the environment, and quotes removed.
_fx_expand() {
  local w="$1" re='^(.*)\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?(.*)$' n=0
  w=${w//\"/}
  w=${w//\'/}
  while [[ $w =~ $re ]] && [ "$n" -lt 20 ]; do
    w="${BASH_REMATCH[1]}$(printenv "${BASH_REMATCH[2]}")${BASH_REMATCH[3]}"
    n=$((n + 1))
  done
  _fx_w="$w"
}

# _fx_under <path> <list> — whether the path is one of the list's entries or
# below one.
_fx_under() {
  local p="$1" r
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    case "$p" in "$r"|"$r"/*) return 0 ;; esac
  done <<< "$2"
  return 1
}

# _fx_host_ok <host> — on FX_HOSTS (an entry *.d matches below d) and not on
# FX_DENIED_HOSTS.
_fx_host_ok() {
  local h="$1" r ok=""
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    [ "$h" = "$r" ] && return 1
  done <<< "${FX_DENIED_HOSTS:-}"
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    case "$r" in
      \*.*) case "$h" in *."${r#\*.}") ok=1 ;; esac ;;
      *) [ "$h" = "$r" ] && ok=1 ;;
    esac
  done <<< "${FX_HOSTS:-}"
  [ -n "$ok" ]
}

_fx_abs() {
  case "$1" in
    /*) _fx_p="$1" ;;
    "~"|"~/"*) _fx_p="$HOME${1#\~}" ;;
    *) _fx_p="$PWD/$1" ;;
  esac
}

# _fx_write_refused <path> — whether srt would refuse writing the path.
_fx_write_refused() {
  [ -z "${FX_WRITE_OFF:-}" ] || return 1
  _fx_abs "$1"
  case "$_fx_p" in /dev/null|/dev/stdout|/dev/stderr|/dev/fd/*|/dev/tty) return 1 ;; esac
  local real="$_fx_p" d
  d=$(cd "$(dirname "$_fx_p")" 2>/dev/null && pwd -P) && real="$d/$(basename "$_fx_p")"
  if _fx_under "$_fx_p" "${FX_DENY_WRITE:-}" || _fx_under "$real" "${FX_DENY_WRITE:-}"; then return 0; fi
  if _fx_under "$_fx_p" "${FX_WRITE_ROOTS:-}" || _fx_under "$real" "${FX_WRITE_ROOTS:-}"; then return 1; fi
  return 0
}

_fx_gate() {
  local c="$BASH_COMMAND" prog="" w next="" i=0 host port url
  case "$c" in _fx_*) return 0 ;; esac
  local -a words
  set -f
  read -ra words <<< "$c"
  set +f
  for w in "${words[@]}"; do
    _fx_expand "$w"; w="$_fx_w"
    case "$w" in *=*) [ -z "$prog" ] && [[ ${w%%=*} =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && continue ;; esac
    [ -z "$prog" ] && prog="${w##*/}"
    # A redirection target: the word after > or >>, or the rest of >x.
    if [ -n "$next" ]; then
      next=""
      if _fx_write_refused "$w"; then
        printf '%s: %s: Operation not permitted\n' bash "$w" >&2; _fx_last=1; return 1
      fi
      continue
    fi
    case "$w" in
      '>'|'>>'|[0-9]'>'|[0-9]'>>'|'&>') next=1; continue ;;
      [0-9]'>&'*|'>&'*) continue ;;
      '>'*|'>>'*|[0-9]'>'*)
        w="${w#[0-9]}"; w="${w#>}"; w="${w#>}"
        if _fx_write_refused "$w"; then
          printf '%s: %s: Operation not permitted\n' bash "$w" >&2; _fx_last=1; return 1
        fi
        continue ;;
      http://*|https://*)
        url="${w#*://}"; host="${url%%/*}"; host="${host%%\?*}"; port=443
        case "$w" in http://*) port=80 ;; esac
        case "$host" in *:*) port="${host##*:}"; host="${host%:*}" ;; esac
        if ! _fx_host_ok "$host"; then
          [ -n "${FX_DEBUG:-}" ] && printf '[SandboxDebug] Connection blocked to %s:%s\n' "$host" "$port" >&2
          printf '%s: (56) CONNECT tunnel failed, response 403\n' "$prog" >&2
          _fx_last=56; return 1
        fi
        continue ;;
    esac
    i=$((i + 1))
    case "$w" in -*) continue ;; esac
    _fx_abs "$w"
    if [ -n "${FX_DENY_READ:-}" ] && [ "$i" -gt 1 ] && _fx_under "$_fx_p" "$FX_DENY_READ"; then
      printf '%s: %s: Operation not permitted\n' "$prog" "$w" >&2; _fx_last=1; return 1
    fi
    if [ "$i" -gt 1 ]; then
      case "$prog" in
        touch|mkdir)
          if _fx_write_refused "$w"; then
            printf '%s: %s: Operation not permitted\n' "$prog" "$w" >&2; _fx_last=1; return 1
          fi ;;
      esac
    fi
  done
  _fx_last=""
  return 0
}

# _fx_end <status> <refusal status> — exit with the refusal's status when the
# last simple command was refused, else with the command's. Both come in as
# arguments, expanded before _fx_end runs: from bash 4 extdebug also turns on
# function tracing, so the trap would run again inside the function and
# clear _fx_last.
_fx_end() {
  trap - DEBUG
  [ -n "$2" ] && exit "$2"
  exit "$1"
}

shopt -s extdebug
trap '_fx_gate' DEBUG
eval "$1"
_fx_end "$?" "$_fx_last"
