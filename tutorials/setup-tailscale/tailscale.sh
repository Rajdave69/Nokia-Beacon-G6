#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
[ "$(id -u)" = 0 ] || exit 1
BASE=/configs/debug/tailscale
RUN=/tmp/tailscale-homeos
BIN=/opt/tailscale
[ ! -f "$BASE/bin-dir" ] || BIN=$(cat "$BASE/bin-dir")
MODE=userspace
[ ! -f "$BASE/mode" ] || MODE=$(cat "$BASE/mode")
case "$MODE" in userspace|tun) ;; *) echo 'Invalid mode.' >&2; exit 1 ;; esac
if [ -f "$RUN/mode" ] && [ "$(cat "$RUN/mode")" != "$MODE" ]; then
 echo 'Runtime/config mode differs: stop the old service before switching.' >&2; exit 1
fi
export TS_NO_LOGS_NO_SUPPORT=true TS_LOGS_DIR="$RUN/logpolicy" GOMAXPROCS=2 GOMEMLIMIT=32MiB
case "${1:-}" in
 up|set)
  if [ "$MODE" = userspace ]; then
   for arg in "$@"; do
    case "$arg" in --netfilter-mode|--netfilter-mode=*) echo 'Userspace wrapper supplies --netfilter-mode=off; omit that flag.' >&2; exit 1 ;; esac
   done
   exec "$BIN/tailscale" --socket="$RUN/tailscaled.sock" "$@" --netfilter-mode=off
  fi ;;
esac
exec "$BIN/tailscale" --socket="$RUN/tailscaled.sock" "$@"
