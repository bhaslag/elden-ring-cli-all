# bash completion for eldr: Tab completes names and options.
# Install: copy to ~/.local/share/bash-completion/completions/eldr
#      or: add `source /path/to/eldr.bash` to ~/.bashrc
_eldr() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    # the word as the shell holds it may be escaped ("Malenia\,\ ") or start
    # with a quote; eldr needs the plain text
    cur="${cur//\\/}"
    cur="${cur#[\"\']}"
    local IFS=$'\n'
    local name
    COMPREPLY=()
    for name in $(eldr --complete "$cur" 2>/dev/null); do
        COMPREPLY+=("$(printf '%q' "$name")")   # escape spaces, apostrophes...
    done
}
complete -F _eldr eldr
