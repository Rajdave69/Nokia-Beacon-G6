#!/bin/sh
# Persistent stock-rootfs service. Userspace mode avoids kernel IPv6 NAT.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
BASE=/configs/debug/tailscale
RUN=/tmp/tailscale-homeos
SCRIPT=$(readlink -f "$0")
BIN=/opt/tailscale
[ ! -f "$BASE/bin-dir" ] || BIN=$(cat "$BASE/bin-dir")
BIN=$(readlink -f "$BIN")
MODE=userspace
[ ! -f "$BASE/mode" ] || MODE=$(cat "$BASE/mode")
case "$MODE" in userspace|tun) ;; *) echo 'mode must contain userspace or tun.' >&2; exit 1 ;; esac
[ "$(id -u)" = 0 ] || exit 1
owned_daemon() {
 P=$(cat "$RUN/daemon.pid" 2>/dev/null || :)
 case "$P" in ''|*[!0-9]*|0|1) return 1 ;; esac
 kill -0 "$P" 2>/dev/null &&
 [ "$(readlink "/proc/$P/exe")" = "$BIN/tailscaled" ] &&
 tr '\000' '\n' < "/proc/$P/cmdline" | grep -Fx -- "--socket=$RUN/tailscaled.sock" >/dev/null
}
owned_supervisor() {
 S=$(cat "$RUN/supervisor.pid" 2>/dev/null || :)
 case "$S" in ''|*[!0-9]*|0|1) return 1 ;; esac
 kill -0 "$S" 2>/dev/null &&
 tr '\000' '\n' < "/proc/$S/cmdline" | grep -Fx -- "$SCRIPT" >/dev/null &&
 tr '\000' '\n' < "/proc/$S/cmdline" | grep -Fx -- --watch >/dev/null
}
export TS_LOGS_DIR="$RUN/logpolicy" TS_NO_LOGS_NO_SUPPORT=true
if [ "${1:-}" = --stop ]; then
 rm -f "$BASE/enabled"
 if owned_supervisor; then
  kill -TERM "$S"
  n=0
  while owned_supervisor; do
   [ "$n" -lt 15 ] || { echo 'Supervisor still stopping; inspect before retry.' >&2; exit 1; }
   n=$((n+1)); sleep 1
  done
 fi
 if owned_daemon; then
  # Preserve WantRunning/login/preferences so a later start does not require up.
  kill -TERM "$P"
  n=0
  while owned_daemon; do
   [ "$n" -lt 15 ] || { echo 'Daemon still stopping; inspect before retry.' >&2; exit 1; }
   n=$((n+1)); sleep 1
  done
 fi
 if pidof tailscaled >/dev/null; then echo 'Another tailscaled remains; no global cleanup attempted.' >&2; exit 1; fi
 ACTIVE=$(cat "$RUN/mode" 2>/dev/null || :)
 [ -n "$ACTIVE" ] || { if [ -f "$RUN/forward4.before" ]; then ACTIVE=tun; else ACTIVE=$MODE; fi; }
 case "$ACTIVE" in
  userspace) : ;; # No kernel interface/rules were installed. Never call --cleanup.
  tun) "$BIN/tailscaled" --cleanup ;;
  *) echo 'Invalid runtime mode; inspect before cleanup.' >&2; exit 1 ;;
 esac
 rm -f "$RUN/daemon.pid"
 echo 'Stopped and disabled; identity/preferences retained. No logout or down issued.'
 exit 0
fi
[ -f "$BASE/enabled" ] || exit 0
[ -x "$BIN/tailscale" ] && [ -x "$BIN/tailscaled" ] || { echo 'Install both ARM64 binaries first.' >&2; exit 1; }
[ ! -L "$RUN" ] && [ ! -L "$BASE/state" ] || { echo 'Unexpected symlink.' >&2; exit 1; }
mkdir -p "$RUN" "$BASE/state" "$RUN/logpolicy"
chmod 700 "$RUN" "$BASE" "$BASE/state"
if [ "${1:-}" = --watch ]; then
 mkdir "$RUN/supervisor.lock" 2>/dev/null || exit 0
 printf '%s\n' "$$" > "$RUN/supervisor.pid"
 printf '%s\n' "$MODE" > "$RUN/mode"
 exec </dev/null >> "$RUN/supervisor.log" 2>&1
 trap 'rm -f "$RUN/supervisor.pid"; rmdir "$RUN/supervisor.lock" 2>/dev/null || :' EXIT
 trap 'exit 0' HUP INT TERM
 export GOMAXPROCS=2
 if [ "$MODE" = userspace ]; then
  export GOMEMLIMIT=48MiB
  unset TS_DEBUG_FIREWALL_MODE || :
 else
  export GOMEMLIMIT=128MiB TS_DEBUG_FIREWALL_MODE=iptables
 fi
 CHILD=
 while [ -f "$BASE/enabled" ]; do
  if [ -n "$CHILD" ] && ! kill -0 "$CHILD" 2>/dev/null; then wait "$CHILD" 2>/dev/null || :; CHILD=; fi
  DELAY=5
  if ! owned_daemon; then
   if pidof tailscaled >/dev/null; then
    echo 'Another tailscaled exists; refusing to launch a competitor.'
    DELAY=30
   elif ip link show tailscale0 >/dev/null 2>&1; then
    echo 'Unowned tailscale0 exists; inspect before removing it or switching modes.'
    DELAY=30
   else
    available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    if [ "${available:-0}" -lt 65536 ]; then
     echo 'Less than 64 MiB available; deferring daemon start.'
     DELAY=30
    else
     if [ "$MODE" = userspace ]; then TUN=userspace-networking; PORT=0; else TUN=tailscale0; PORT=41641; fi
     "$BIN/tailscaled" --state="$BASE/state/tailscaled.state" --statedir="$BASE/state" --socket="$RUN/tailscaled.sock" --tun="$TUN" --port="$PORT" </dev/null >> "$RUN/tailscaled.log" 2>&1 &
     CHILD=$!
     printf '%s\n' "$CHILD" > "$RUN/daemon.pid"
    fi
   fi
  fi
  for f in "$RUN/tailscaled.log" "$RUN/supervisor.log"; do
   [ -f "$f" ] || continue
   count=$(wc -c < "$f")
   if [ "$count" -gt 524288 ]; then tail -c 262144 "$f" > "$RUN/log-tail"; cat "$RUN/log-tail" > "$f"; rm -f "$RUN/log-tail"; fi
  done
  # One-second sleeps make a stop prompt even during a deferred start.
  n=0; while [ "$n" -lt "$DELAY" ] && [ -f "$BASE/enabled" ]; do sleep 1; n=$((n+1)); done
 done
 exit 0
fi
if owned_daemon; then
 [ -f "$RUN/mode" ] && [ "$(cat "$RUN/mode")" = "$MODE" ] || { echo 'Owned daemon has another/unknown runtime mode: stop before switching.' >&2; exit 1; }
fi
if owned_supervisor; then
 [ "$(cat "$RUN/mode")" = "$MODE" ] || { echo 'Stop the existing mode before switching.' >&2; exit 1; }
elif [ -d "$RUN/supervisor.lock" ]; then
 S=$(cat "$RUN/supervisor.pid" 2>/dev/null || :)
 case "$S" in ''|*[!0-9]*|0|1) echo 'Unknown stale lock; inspect manually.' >&2; exit 1 ;; esac
 [ ! -d "/proc/$S" ] || { echo 'Lock owner still exists; inspect manually.' >&2; exit 1; }
 rmdir "$RUN/supervisor.lock"
fi
if pidof tailscaled >/dev/null && ! owned_daemon; then echo 'Another tailscaled exists; inspect before installation.' >&2; exit 1; fi
if [ "$MODE" = tun ]; then
[ -c /dev/net/tun ] || modprobe tun
[ -c /dev/net/tun ] || { echo 'No TUN device; inspect firmware/module support.' >&2; exit 1; }
# Only snapshot once per boot; do not overwrite original values on retries.
[ -f "$RUN/forward4.before" ] || cat /proc/sys/net/ipv4/ip_forward > "$RUN/forward4.before"
if [ -e /proc/sys/net/ipv6/conf/all/forwarding ]; then
 WAN=$(cat "$BASE/wan-interface")
 case "$WAN" in ''|*[!a-zA-Z0-9_.:-]*) echo 'Invalid WAN interface.' >&2; exit 1 ;; esac
 [ -d "/sys/class/net/$WAN" ] || { echo 'WAN interface missing.' >&2; exit 1; }
 [ -f "$RUN/forward6.before" ] || cat /proc/sys/net/ipv6/conf/all/forwarding > "$RUN/forward6.before"
 [ -f "$RUN/wan-ra.before" ] || cat "/proc/sys/net/ipv6/conf/$WAN/accept_ra" > "$RUN/wan-ra.before"
 printf '%s\n' "$WAN" > "$RUN/wan-interface"
 # Keep accepting upstream RA when forwarding is enabled.
 [ "$(cat "/proc/sys/net/ipv6/conf/$WAN/accept_ra")" = 2 ] || echo 2 > "/proc/sys/net/ipv6/conf/$WAN/accept_ra"
 [ "$(cat /proc/sys/net/ipv6/conf/all/forwarding)" = 1 ] || echo 1 > /proc/sys/net/ipv6/conf/all/forwarding
fi
[ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || echo 1 > /proc/sys/net/ipv4/ip_forward
fi
if ! owned_supervisor; then
 /sbin/start-stop-daemon -S -b -p /dev/null -x /bin/sh -- "$SCRIPT" --watch
fi
tries=0
until owned_daemon && [ -S "$RUN/tailscaled.sock" ]; do
 [ "$tries" -lt 20 ] || { echo 'API not ready; inspect logs. Worker may be deferring for memory.' >&2; exit 1; }
 tries=$((tries+1)); sleep 1
done
echo "Tailscale API ready ($MODE). Authenticate and configure routes manually."
