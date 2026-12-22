# SPDX-License-Identifier: GPL-3.0-or-later
# bash completion for eldr: Tab completes names and options.
# Install: copy to ~/.local/share/bash-completion/completions/eldr
#      or: add `source /path/to/eldr.bash` to ~/.bashrc
_eldr() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    # the word as the shell holds it may start with a quote ('malenia, b) or
    # be escaped (Malenia\,\ B); eldr needs the plain text
    local quote=""
    case $cur in
        \'*) quote="'" ;;
        \"*) quote='"' ;;
    esac
    cur="${cur#[\"\']}"
    cur="${cur//\\/}"
    local IFS=$'\n'
    local name
    COMPREPLY=()
    for name in $(eldr --complete "$cur" 2>/dev/null); do
        # escape only what the quote in use needs; bash adds the closing quote
        case $quote in
            "'") COMPREPLY+=("${name//\'/\'\\\'\'}") ;;
            '"') name="${name//\\/\\\\}"; name="${name//\"/\\\"}"
                 name="${name//\$/\\\$}"; name="${name//\`/\\\`}"
                 # a name ending in \" looks closed to bash: close it ourselves
                 [[ $name == *'\"' ]] && name+='"'
                 COMPREPLY+=("$name") ;;
            *)   COMPREPLY+=("$(printf '%q' "$name")") ;;  # spaces, apostrophes...
        esac
    done
}
complete -F _eldr eldr
