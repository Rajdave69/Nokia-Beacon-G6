#!/bin/sh
# Start the installed iperf3 server only after applying the LAN port policy.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
LAN_BRIDGE=br-lan
PORT=5201
CHAIN=IPERF3_LAN
CHAIN6=IPERF3_BLOCK6
RUN=/tmp/iperf3-lan
IPERF=$(command -v iperf3)
IPERF=$(readlink -f "$IPERF")
[ "$(id -u)" = 0 ] || exit 1
for tool in iptables iptables-restore ip6tables ip6tables-restore netstat; do
 command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
[ ! -L "$RUN" ] || exit 1
mkdir -p "$RUN"
chmod 700 "$RUN"
owned_server() {
 PID=$(cat "$RUN/server.pid" 2>/dev/null || :)
 case "$PID" in ''|*[!0-9]*|0|1) return 1 ;; esac
 kill -0 "$PID" 2>/dev/null &&
 [ "$(readlink /proc/$PID/exe)" = "$IPERF" ] &&
 tr '\000' '\n' < /proc/$PID/cmdline | grep -Fx -- "$RUN/server.pid" >/dev/null
}
stop_server() {
 if owned_server; then
  kill -TERM "$PID"
  n=0
  while owned_server; do
   [ "$n" -lt 10 ] || { echo 'Managed iperf3 is still stopping; inspect before retrying.' >&2; return 1; }
   n=$((n+1)); sleep 1
  done
 elif [ -f "$RUN/server.pid" ]; then
  PID=$(cat "$RUN/server.pid")
  case "$PID" in ''|*[!0-9]*|0|1) echo 'Invalid PID file; inspect manually.' >&2; return 1 ;; esac
  [ ! -d /proc/$PID ] || { echo 'PID file belongs to another process; refusing to signal it.' >&2; return 1; }
 fi
 rm -f "$RUN/server.pid" "$RUN/listen-address"
}
# Serialize launch/stop/remove; a leftover lock requires inspection.
mkdir "$RUN/launch.lock" 2>/dev/null || { echo 'Another launch/stop is in progress; inspect the lock.' >&2; exit 1; }
trap 'rmdir "$RUN/launch.lock" 2>/dev/null || :' EXIT
trap 'exit 1' HUP INT TERM
case "${1:-}" in --stop|--remove) stop_server ;; esac
if [ "${1:-}" = --stop ]; then
 echo 'Managed iperf3 stopped; port policy retained. Startup task remains installed.'
 exit 0
fi
if [ "${1:-}" = --remove ]; then
 for spec in "iptables $CHAIN" "ip6tables $CHAIN6"; do
  set -- $spec; tool=$1; chain=$2
  for proto in tcp udp; do
   while "$tool" -C INPUT -p "$proto" --dport "$PORT" -j "$chain" 2>/dev/null; do
    "$tool" -D INPUT -p "$proto" --dport "$PORT" -j "$chain"
   done
  done
  "$tool" -F "$chain" 2>/dev/null || :
  "$tool" -X "$chain" 2>/dev/null || :
 done
 echo 'Stopped managed iperf3 and removed only its port rules.'
 exit 0
fi
# Discover the actual main-LAN IPv4 prefix so subnet changes need no edit.
n=0
while :; do
 addresses=$(ip -4 -o addr show dev "$LAN_BRIDGE" scope global | awk '$3=="inet" {print $4}')
 set -- $addresses
 [ "$#" != 0 ] && break
 [ "$n" -lt 20 ] || { echo 'Main LAN IPv4 is not ready; no rules installed.' >&2; exit 1; }
 n=$((n+1)); sleep 1
done
[ "$#" = 1 ] || { echo 'Multiple main-LAN IPv4 addresses: review the policy before installing.' >&2; exit 1; }
LAN_CIDR=$1
case "$LAN_CIDR" in ''|*[!0-9./]*|*/*/*) exit 1 ;; esac
[ "$LAN_CIDR" != "${LAN_CIDR%/*}" ] || exit 1
# IPv4-only tutorial: block the same port on IPv6, including wildcard servers.
ip6tables-restore --noflush <<RULES
*filter
:$CHAIN6 - [0:0]
-F $CHAIN6
-A $CHAIN6 -j DROP
COMMIT
RULES
iptables-restore --noflush <<RULES
*filter
:$CHAIN - [0:0]
-F $CHAIN
-A $CHAIN -i $LAN_BRIDGE -s $LAN_CIDR -j ACCEPT
-A $CHAIN -j DROP
COMMIT
RULES
for spec in "iptables $CHAIN" "ip6tables $CHAIN6"; do
 set -- $spec; tool=$1; chain=$2
 for proto in tcp udp; do
  # Reposition only our own jumps before broad stock ACCEPT rules.
  while "$tool" -C INPUT -p "$proto" --dport "$PORT" -j "$chain" 2>/dev/null; do
   "$tool" -D INPUT -p "$proto" --dport "$PORT" -j "$chain"
  done
  "$tool" -I INPUT 1 -p "$proto" --dport "$PORT" -j "$chain"
 done
done
echo "iperf3 TCP/UDP $PORT allowed only from $LAN_CIDR through $LAN_BRIDGE; IPv6 port blocked."

LAN_IP=${LAN_CIDR%/*}
# Reuse the exact owned instance; replace it when the main address changes.
if owned_server && [ "$(cat "$RUN/listen-address" 2>/dev/null || :)" != "$LAN_IP" ]; then
 stop_server
fi
if ! owned_server; then
 netstat -lntup > "$RUN/listeners"
 if awk -v port="$PORT" '$4 ~ (":" port "$") {found=1} END {exit !found}' "$RUN/listeners"; then
  echo 'Port already occupied by another server; leaving it untouched.' >&2
  exit 1
 fi
 if [ -f "$RUN/server.pid" ]; then
  # Refuse a recycled live PID instead of replacing its identity file.
  stop_server
 fi
 "$IPERF" -s -D -4 -B "$LAN_IP" -p "$PORT" -I "$RUN/server.pid" --logfile /dev/null -i 0
 printf '%s\n' "$LAN_IP" > "$RUN/listen-address"
fi
n=0
while [ "$n" -lt 10 ]; do
 if owned_server; then
  netstat -lntp > "$RUN/listeners"
  if awk -v endpoint="$LAN_IP:$PORT" -v pid="$PID" '$1 ~ /^tcp/ && $4==endpoint && $0 ~ ("[[:space:]]" pid "/") {found=1} END {exit !found}' "$RUN/listeners"; then
   echo "iperf3 server ready on $LAN_IP:$PORT (PID $PID)."
   exit 0
  fi
 fi
 n=$((n+1)); sleep 1
done
stop_server
echo 'iperf3 listener did not become ready. Check the installed version and port ownership.' >&2
exit 1
