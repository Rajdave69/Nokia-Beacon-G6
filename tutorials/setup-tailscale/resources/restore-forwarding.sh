#!/bin/sh
# Run only after stopping Tailscale, and only if no other app now needs these changes.
set -eu
RUN=/tmp/tailscale-homeos
restore() {
    path=$1; file=$2; ours=$3
    [ -f "$file" ] || return 0
    before=$(cat "$file")
    case "$before" in 0|1|2) ;; *) echo 'Invalid snapshot.' >&2; exit 1 ;; esac
    current=$(cat "$path")
    if [ "$current" = "$before" ]; then return 0; fi
    [ "$current" = "$ours" ] || { echo "Changed elsewhere; leaving $path alone." >&2; return 0; }
    printf '%s\n' "$before" > "$path"
}
restore /proc/sys/net/ipv4/ip_forward "$RUN/forward4.before" 1
if [ -f "$RUN/forward6.before" ]; then
    restore /proc/sys/net/ipv6/conf/all/forwarding "$RUN/forward6.before" 1
    WAN=$(cat "$RUN/wan-interface")
    case "$WAN" in ''|*[!a-zA-Z0-9_.:-]*) exit 1 ;; esac
    restore "/proc/sys/net/ipv6/conf/$WAN/accept_ra" "$RUN/wan-ra.before" 2
fi
