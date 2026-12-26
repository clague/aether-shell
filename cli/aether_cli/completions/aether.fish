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
    command aether __complete --descriptions -- $args 2>/dev/null
end

complete -c aether -f -a '(__aether_complete)'

complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s f -l file -r -F \
    -d 'the path to the wallpaper to switch to'
complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s p -l print -r -F \
    -d 'print the scheme for a wallpaper'
complete -c aether -n '__fish_seen_subcommand_from wallpaper' -s r -l random -r -F \
    -d 'switch to a random wallpaper'
complete -c aether -n '__fish_seen_subcommand_from aetherfox' -l profile -r -F \
    -d 'Firefox profile directory'
complete -c aether -n '__fish_seen_subcommand_from aetherfox' -l source -r -F \
    -d 'local aetherfox checkout instead of downloading from GitHub'
complete -c aether -n '__fish_seen_subcommand_from sddm' -l source -r -F \
    -d 'local aether-sddm checkout instead of the installed aether-sddm-setup'
complete -c aether -n '__fish_seen_subcommand_from hypr; and __fish_seen_subcommand_from restore' \
    -a '(__fish_complete_directories)' -d 'backup directory'
