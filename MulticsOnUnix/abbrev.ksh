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
# accept names such as /sbin/pfctl, and such an alias will fire.)  The profile is read-only here: add and change abbrevs from bash or
# zsh, then run abbrev_reload in any open ksh.
#
# Install:  . /path/to/abbrev.ksh   from the file named by $ENV (e.g. ~/.kshrc)
#==============================================================================

: ${ABBREV_PROFILE:=$HOME/.abbrev_profile}

abbrev_reload() {
  typeset _ab_bol _ab_name _ab_def _ab_n=0
  [ -r "$ABBREV_PROFILE" ] || {
    print -u2 "abbrev: cannot read $ABBREV_PROFILE"; return 1; }
  # Drop aliases defined by a previous load, so deleted abbrevs disappear.
  for _ab_name in $_ABBREV_ALIASES; do unalias "$_ab_name" 2>/dev/null; done
  _ABBREV_ALIASES=
  while IFS='	' read -r _ab_bol _ab_name _ab_def; do
    [ -n "$_ab_name" ] || continue
    [ "$_ab_bol" = b ] || [ "${ABBREV_KSH_ALL:-0}" = 1 ] || continue
    if alias "$_ab_name=$_ab_def" 2>/dev/null; then
      _ABBREV_ALIASES="$_ABBREV_ALIASES $_ab_name"
      _ab_n=$((_ab_n + 1))
    else
      print -u2 "abbrev: skipped \"$_ab_name\" (not a valid alias name)"
    fi
  done < "$ABBREV_PROFILE"
  [ "$1" = -q ] || print "abbrev: $_ab_n aliases from $ABBREV_PROFILE"
}

abbrev_reload -q
