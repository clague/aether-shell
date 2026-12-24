#!/bin/sh
# Askpass helper: show the shell's password dialog and print what was typed.
#
# Point SSH_ASKPASS and SUDO_ASKPASS at this file; see docs/askpass.md.
set -eu

prompt="${1:-Password}"
qs="${QS:-qs}"

# Find a running shell by instance id instead of config path: a package-installed
# helper and a source-checkout shell are separate instances, and selecting by path
# would only ever see the helper's own tree. Newest first, so the active shell wins;
# a candidate on another display fails the -i lookup and the loop moves on.
instances=$("$qs" list --all -j 2>/dev/null | python3 -c 'import json,sys; data=json.load(sys.stdin); print("\n".join(i.get("id","") for i in sorted(data, key=lambda i: i.get("launch_time",""), reverse=True)))' 2>/dev/null) || exit 1
instance=""
id=""
for candidate in $instances; do
    if id=$("$qs" ipc -i "$candidate" call askpass request "$prompt" 2>/dev/null) && [ -n "$id" ]; then
        instance="$candidate"
        break
    fi
done
[ -n "$instance" ] || exit 1

# The dialog stays up until it is answered or cancelled. A helper that is killed leaves the
# request to the shell's own timeout rather than tidying up here.
while :; do
    answer=$("$qs" ipc -i "$instance" call askpass poll "$id") || exit 1
    case "$answer" in
        pending) sleep 0.15 ;;
        ok:*)
            printf '%s\n' "${answer#ok:}"
            exit 0
            ;;
        *)
            # "cancel", "unknown", or a shell that went away
            exit 1
            ;;
    esac
done
