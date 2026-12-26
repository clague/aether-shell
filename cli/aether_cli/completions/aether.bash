# bash completion for aether; suggestions come from the CLI's own parser.
_aether() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    local -a words=("${COMP_WORDS[@]:1:COMP_CWORD}")
    if ((${#words[@]} == 0)) || [[ "${words[${#words[@]}-1]}" != "$cur" ]]; then
        words+=("$cur")
    fi
    local IFS=$'\n'
    COMPREPLY=($(compgen -W "$(command aether __complete -- "${words[@]}" 2>/dev/null)" -- "$cur"))
}

complete -o default -F _aether aether
