# fish completion for aether; suggestions come from the CLI's own parser.
function __aether_complete
    set -l tokens (commandline -opc)
    if test (count $tokens) -gt 0
        set -e tokens[1]
    end
    set -l args $tokens
    set -l current (commandline -ct)
    if test -n "$current"
        set -a args "$current"
    else
        set -a args ""
    end
    command aether __complete -- $args 2>/dev/null
end

complete -c aether -f -a '(__aether_complete)'

complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s f -l file -r -F
complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s p -l print -r -F
complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s r -l random -r -F
complete -c aether -n '__fish_seen_subcommand_from aetherfox' -l profile -r -F
complete -c aether -n '__fish_seen_subcommand_from aetherfox' -l source -r -F
complete -c aether -n '__fish_seen_subcommand_from sddm' -l source -r -F
complete -c aether -n '__fish_seen_subcommand_from hypr; and __fish_seen_subcommand_from restore' -a '(__fish_complete_directories)'
