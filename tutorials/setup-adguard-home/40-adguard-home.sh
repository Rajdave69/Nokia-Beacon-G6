#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
BASE=/configs/debug/adguard-home
RUN=/tmp/adguard-home
LAN_IP=192.168.18.1
LAN_SUBNET=192.168.18.0/24
LAN_BRIDGE=br-lan
DNS_PORT=5353
# Reserved for this installation; never reuse these names for other services.
WEB_CHAIN=AGH_WEB_LAN
DNS_CHAIN=AGH_DNS_LAN
NAT_CHAIN=AGH_DNS_REDIR
[ "$(id -u)" = 0 ] || exit 1
command -v iptables-restore >/dev/null
[ -x "$BASE/AdGuardHome" ] && [ -s "$BASE/AdGuardHome.yaml" ] || exit 1
mkdir -p "$RUN/work"
chmod 700 "$RUN" "$RUN/work"
mkdir "$RUN/launch.lock" 2>/dev/null || { echo 'Launch already in progress; inspect lock.' >&2; exit 1; }
remove_redirect() {
    while iptables -t nat -C PREROUTING -i "$LAN_BRIDGE" -s "$LAN_SUBNET" -d "$LAN_IP" -j "$NAT_CHAIN" 2>/dev/null; do
        iptables -t nat -D PREROUTING -i "$LAN_BRIDGE" -s "$LAN_SUBNET" -d "$LAN_IP" -j "$NAT_CHAIN" || break
    done
}
finish() {
    status=$?
    trap - EXIT
    [ "$status" = 0 ] || remove_redirect
    rmdir "$RUN/launch.lock" 2>/dev/null || :
    exit "$status"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
# If a previous attempt left a redirect, fall back to stock DNS while checking.
remove_redirect
ready=0
while [ "$ready" -lt 20 ]; do
    ip -4 addr show dev "$LAN_BRIDGE" | grep -F "inet $LAN_IP/" >/dev/null && break
    ready=$((ready + 1))
    sleep 1
done
[ "$ready" -lt 20 ] || { echo 'LAN management address not ready.' >&2; exit 1; }
export GOMAXPROCS=2 GOMEMLIMIT=64MiB
"$BASE/AdGuardHome" --no-check-update --config "$BASE/AdGuardHome.yaml" --work-dir "$RUN/work" --check-config
PID=
if [ -f "$RUN/server.pid" ]; then
    PID=$(cat "$RUN/server.pid")
    case "$PID" in ''|*[!0-9]*|0|1) echo 'Invalid PID; inspect manually.' >&2; exit 1 ;; esac
    if kill -0 "$PID" 2>/dev/null; then
        [ "$(readlink "/proc/$PID/exe")" = "$BASE/AdGuardHome" ] || { echo 'PID belongs to another executable.' >&2; exit 1; }
    else
        PID=
    fi
fi
if [ -z "$PID" ]; then
    "$BASE/AdGuardHome" --no-check-update --config "$BASE/AdGuardHome.yaml" --work-dir "$RUN/work" </dev/null >"$RUN/server.log" 2>&1 &
    PID=$!
    printf '%s\n' "$PID" > "$RUN/server.pid"
fi
# Require this AdGuard PID to own both TCP and UDP DNS listeners.
ready=0
while [ "$ready" -lt 10 ]; do
    kill -0 "$PID" 2>/dev/null || { echo 'AdGuard exited; inspect server.log.' >&2; exit 1; }
    netstat -lntup > "$RUN/listeners"
    if awk -v port="$DNS_PORT" -v pid="$PID" '$4 ~ (":" port "$") && $0 ~ ("[[:space:]]" pid "/") {if ($1 ~ /^tcp/) t=1; if ($1 ~ /^udp/) u=1} END {exit !(t && u)}' "$RUN/listeners"; then break; fi
    ready=$((ready + 1))
    sleep 1
done
[ "$ready" -lt 10 ] || { echo 'Expected TCP/UDP DNS listeners missing; redirect remains disabled.' >&2; exit 1; }
# --noflush preserves stock chains. Only the reserved chains are rebuilt.
# Main-subnet guest-spoofing prevention is assumed, as documented.
iptables-restore --noflush <<RULES
*filter
:$WEB_CHAIN - [0:0]
:$DNS_CHAIN - [0:0]
-F $WEB_CHAIN
-F $DNS_CHAIN
-A $WEB_CHAIN -i $LAN_BRIDGE -s $LAN_SUBNET -j ACCEPT
-A $WEB_CHAIN -j DROP
-A $DNS_CHAIN -i $LAN_BRIDGE -s $LAN_SUBNET -j ACCEPT
-A $DNS_CHAIN -j DROP
COMMIT
*nat
:$NAT_CHAIN - [0:0]
-F $NAT_CHAIN
-A $NAT_CHAIN -p udp --dport 53 -j REDIRECT --to-ports $DNS_PORT
-A $NAT_CHAIN -p tcp --dport 53 -j REDIRECT --to-ports $DNS_PORT
COMMIT
RULES
iptables -C INPUT -d "$LAN_IP" -p tcp --dport 3000 -j "$WEB_CHAIN" 2>/dev/null ||
    iptables -I INPUT 1 -d "$LAN_IP" -p tcp --dport 3000 -j "$WEB_CHAIN"
for proto in udp tcp; do
    iptables -C INPUT -d "$LAN_IP" -p "$proto" --dport "$DNS_PORT" -j "$DNS_CHAIN" 2>/dev/null ||
        iptables -I INPUT 1 -d "$LAN_IP" -p "$proto" --dport "$DNS_PORT" -j "$DNS_CHAIN"
done
# Last step: switch main-LAN queries addressed to this router onto AdGuard.
iptables -t nat -I PREROUTING 1 -i "$LAN_BRIDGE" -s "$LAN_SUBNET" -d "$LAN_IP" -j "$NAT_CHAIN"
if [ -f "$BASE/ipv6-proxy.enabled" ]; then
 LAN_BRIDGE="$LAN_BRIDGE" DNS_PORT="$DNS_PORT" sh "$BASE/adguard-ipv6-proxy.sh"
fi
echo "AdGuard ready: main LAN DNS 53 -> $DNS_PORT; web TCP/3000."
