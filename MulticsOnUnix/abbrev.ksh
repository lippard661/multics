#==============================================================================
# abbrev.ksh -- load an abbrev profile as ksh aliases (OpenBSD ksh)
#
# Reads the same profile file written by abbrev.zsh and abbrev.bash
# (b-switch TAB name TAB definition) and defines one alias per entry.
#
#   .ab (b) entries behave almost exactly as they do under abbrev: they expand
#       as the first word of a command, including after ; | & && || ( and
#       after reserved words such as then/do, and may chain into each other.
#   .a  (-) entries are skipped, since ksh only expands an alias in command
#       position and they could never expand as arguments.  Set
#       ABBREV_KSH_ALL=1 before sourcing to load them anyway.
#
# Names that ksh rejects as alias names are skipped with a warning.  (ksh does
# accept names such as /sbin/pfctl, and such an alias will fire.)
# The profile is read-only here: add and change abbrevs from bash or
# zsh, then run abbrev_reload in any open ksh.
#
# Integrity check: if $ABBREV_HASHFILE exists (default: the profile path plus
# ".sha256"), it must hold the SHA-256 of the profile, and the profile is
# refused -- no aliases at all -- if it does not match.  The file is read once
# into memory, and that same copy is both hashed and parsed, so it cannot be
# swapped between the check and the load.  Make the hash file with:
#
#     abbrev_hash > /tmp/h && mv /tmp/h /root/.abbrev_profile.sha256
#     chflags schg /root/.abbrev_profile.sha256
#
# (Writing via a temporary file avoids a spurious mismatch warning from the
# empty hash file.)  The value equals "sha256 -q /root/.abbrev_profile" as
# long as the profile ends in exactly one newline, which abbrev.bash ensures.
#
# Only /bin/sha256 is used, so this works with /usr unmounted.
#
# Listing requests (read-only; they show the profile as last loaded, including
# .a entries that were not made into aliases):
#
#   .l   [names]   list: name, b-switch, definition   (names may be patterns)
#   .lb  [names]   list beginning-of-line abbrevs only
#   .l^b [names]   list not-beginning-of-line abbrevs only
#   .la  strs      list abbrevs whose names start with strs
#   .ls  strs      list abbrevs whose names contain strs
#   .s   name      show one definition
#
# Install:  . /path/to/abbrev.ksh   from the file named by $ENV (e.g. ~/.kshrc)
#
# History:
#   1.0  26 November 2026  Initial version.
#   1.1  6 December 2026   Added the read-only listing requests .l .lb .l^b
#                          .la .ls .s.
#==============================================================================

: ${ABBREV_PROFILE:=$HOME/.abbrev_profile}
: ${ABBREV_HASHFILE:=$ABBREV_PROFILE.sha256}
: ${ABBREV_SHA256:=/bin/sha256}

_abbrev_read() {                # profile contents -> _ab_text, its hash -> _ab_sum
  [ -r "$ABBREV_PROFILE" ] || {
    print -u2 "abbrev: cannot read $ABBREV_PROFILE"; return 1; }
  _ab_text=$(< "$ABBREV_PROFILE")
  _ab_sum=$(print -r -- "$_ab_text" | "$ABBREV_SHA256" -q) || {
    print -u2 "abbrev: cannot run $ABBREV_SHA256"; return 1; }
}

abbrev_hash() {                 # print the hash abbrev_reload will expect
  typeset _ab_text _ab_sum
  _abbrev_read && print -r -- "$_ab_sum"
}

abbrev_reload() {
  typeset _ab_text _ab_sum _ab_want _ab_line _ab_rest _ab_bol _ab_name _ab_def
  typeset _ab_n=0 _ab_noglob=0 IFS=' '
  # Globbing off throughout, so no name or line is expanded as a pattern.
  case $- in *f*) _ab_noglob=1 ;; esac
  set -f
  # Drop aliases defined by a previous load, so deleted abbrevs disappear.
  for _ab_name in $_ABBREV_ALIASES; do unalias "$_ab_name" 2>/dev/null; done
  _ABBREV_ALIASES= _ABBREV_TEXT=
  [ $_ab_noglob = 1 ] || set +f

  _abbrev_read || return 1
  if [ -e "$ABBREV_HASHFILE" ]; then
    read -r _ab_want < "$ABBREV_HASHFILE"
    if [ "$_ab_sum" != "${_ab_want%%[ 	]*}" ]; then
      print -u2 "abbrev: *** $ABBREV_PROFILE does not match $ABBREV_HASHFILE"
      print -u2 "abbrev: *** NOT loading any abbrevs"
      return 1
    fi
  fi
  _ABBREV_TEXT=$_ab_text          # the verified copy, for the listing requests

  # Split the in-memory copy into lines.
  set -f
  IFS='
'
  for _ab_line in $_ab_text; do
    case $_ab_line in *'	'*'	'*) ;; *) continue ;; esac
    _ab_bol=${_ab_line%%'	'*}
    _ab_rest=${_ab_line#*'	'}
    _ab_name=${_ab_rest%%'	'*}
    _ab_def=${_ab_rest#*'	'}
    [ -n "$_ab_name" ] || continue
    [ "$_ab_bol" = b ] || [ "${ABBREV_KSH_ALL:-0}" = 1 ] || continue
    if alias "$_ab_name=$_ab_def" 2>/dev/null; then
      _ABBREV_ALIASES="$_ABBREV_ALIASES $_ab_name"
      _ab_n=$((_ab_n + 1))
    else
      print -u2 "abbrev: skipped \"$_ab_name\" (not a valid alias name)"
    fi
  done
  [ $_ab_noglob = 1 ] || set +f
  [ "$1" = -q ] || print "abbrev: $_ab_n aliases from $ABBREV_PROFILE"
}

_abbrev_list() {                  # <all|b|^b> <exact|pre|sub> names...
  typeset _ab_filter=$1 _ab_mode=$2 _ab_line _ab_rest _ab_bol _ab_name _ab_def
  typeset _ab_s _ab_show _ab_noglob=0 IFS
  shift 2
  case $- in *f*) _ab_noglob=1 ;; esac
  set -f
  IFS='
'
  for _ab_line in $_ABBREV_TEXT; do
    case $_ab_line in *'	'*'	'*) ;; *) continue ;; esac
    _ab_bol=${_ab_line%%'	'*}
    _ab_rest=${_ab_line#*'	'}
    _ab_name=${_ab_rest%%'	'*}
    _ab_def=${_ab_rest#*'	'}
    [ "$_ab_filter" = b ]  && [ "$_ab_bol" != b ] && continue
    [ "$_ab_filter" = ^b ] && [ "$_ab_bol" = b ]  && continue
    if [ $# -gt 0 ]; then
      _ab_show=0
      for _ab_s in "$@"; do
        # Literal match first (so "[hd]" finds the abbrev named [hd]), then
        # as a pattern (so "q*" works).
        case $_ab_mode in
          exact) [[ $_ab_name == "$_ab_s" || $_ab_name == $_ab_s ]] &&
                   _ab_show=1 ;;
          pre)   [[ $_ab_name == "$_ab_s"* || $_ab_name == $_ab_s* ]] &&
                   _ab_show=1 ;;
          sub)   [[ $_ab_name == *"$_ab_s"* || $_ab_name == *$_ab_s* ]] &&
                   _ab_show=1 ;;
        esac
      done
      [ $_ab_show = 1 ] || continue
    fi
    printf '%-14s %-2s %s\n' "$_ab_name" "$_ab_bol" "$_ab_def"
  done
  [ $_ab_noglob = 1 ] || set +f
}

.l()   { _abbrev_list all exact "$@"; }
.s()   { _abbrev_list all exact "$@"; }
.lb()  { _abbrev_list b   exact "$@"; }
.l^b() { _abbrev_list ^b  exact "$@"; }
.la()  { _abbrev_list all pre   "$@"; }
.ls()  { _abbrev_list all sub   "$@"; }

abbrev_reload -q
