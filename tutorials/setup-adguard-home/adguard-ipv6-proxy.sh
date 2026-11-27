#!/bin/sh
# NDK profile only: IPv6 proxy -> dedicated IPv4 loopback -> AdGuard.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
BASE=/configs/debug/adguard-home
RUN=/tmp/adguard-home
LAN_BRIDGE=${LAN_BRIDGE:-br-lan}
DNS_PORT=${DNS_PORT:-5353}
# Main wired/radio ports of examined Beacon 10; review for other models.
LINK_PORTS=${LINK_PORTS:-"eth1 eth2 eth3 ath0 ath1 ath2"}
CONF=/etc/dnsmasq.ndk.conf
UPSTREAM=/etc/dns_resolv_ipv6.conf
CHAIN=AGH6_DNS_LAN
proxy_pid() {
 P=$(cat /var/run/dnsmasq/dnsmasq.ndk.pid)
 case "$P" in ''|*[!0-9]*|0|1) return 1 ;; esac
 [ "$(readlink "/proc/$P/exe")" = /usr/sbin/dnsmasq ]
}
if [ "${1:-}" = --disable ]; then
 if grep -qx 'nameserver 127.0.0.2' "$UPSTREAM" && [ ! -s "$RUN/ipv6-stock-upstream" ]; then
  echo 'Stock upstream backup missing; recover WAN DNS before disabling.' >&2
  exit 1
 fi
 rm -f "$BASE/ipv6-proxy.enabled"
 sleep 17
 [ ! -f "$RUN/ipv6-stock-upstream" ] || cp "$RUN/ipv6-stock-upstream" "$UPSTREAM"
 if [ -f "$RUN/ipv6-stock-conf" ] && grep -q '^disable-tcp=yes$' "$RUN/ipv6-stock-conf"; then
  sed -i 's/^disable-tcp=no$/disable-tcp=yes/' "$CONF"
  /etc/init.d/dnsmasq restart
 else
  proxy_pid && kill -HUP "$P"
 fi
 for proto in udp tcp; do
  while iptables -t nat -C OUTPUT -d 127.0.0.2/32 -p "$proto" --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null; do
   iptables -t nat -D OUTPUT -d 127.0.0.2/32 -p "$proto" --dport 53 -j REDIRECT --to-ports "$DNS_PORT"
  done
  while ip6tables -C INPUT -i "$LAN_BRIDGE" -p "$proto" --dport 53 -j "$CHAIN" 2>/dev/null; do
   ip6tables -D INPUT -i "$LAN_BRIDGE" -p "$proto" --dport 53 -j "$CHAIN"
  done
 done
 ip6tables -F "$CHAIN" 2>/dev/null || :
 ip6tables -X "$CHAIN" 2>/dev/null || :
 echo 'IPv6 integration disabled; retain backups until stock DNS is verified.'
 exit 0
fi
[ -f "$BASE/ipv6-proxy.enabled" ] || exit 0
grep -q '^server-set-file=/etc/dns_resolv_ipv6.conf:default_ipv6_hsi_dns$' "$CONF"
grep -q '^disable-tcp=' "$CONF"
mkdir -p "$RUN"
[ -f "$RUN/ipv6-stock-conf" ] || cp "$CONF" "$RUN/ipv6-stock-conf"
apply() {
 A=$(cat "$RUN/server.pid")
 case "$A" in ''|*[!0-9]*|0|1) return 1 ;; esac
 [ "$(readlink "/proc/$A/exe")" = "$BASE/AdGuardHome" ] && kill -0 "$A"
 for proto in udp tcp; do
  iptables -t nat -C OUTPUT -d 127.0.0.2/32 -p "$proto" --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null ||
   iptables -t nat -I OUTPUT 1 -d 127.0.0.2/32 -p "$proto" --dport 53 -j REDIRECT --to-ports "$DNS_PORT"
 done
 if grep -q '^disable-tcp=yes$' "$CONF"; then
  sed -i 's/^disable-tcp=yes$/disable-tcp=no/' "$CONF"
  /usr/sbin/dnsmasq --test -C /var/etc/dnsmasq.conf.ndk
  /etc/init.d/dnsmasq restart
 fi
 if ! grep -qx 'nameserver 127.0.0.2' "$UPSTREAM" || [ "$(wc -l < "$UPSTREAM")" != 1 ]; then
  cp "$UPSTREAM" "$RUN/ipv6-stock-upstream"
  printf 'nameserver 127.0.0.2\n' > "$UPSTREAM"
  proxy_pid
  kill -HUP "$P"
 fi
 prefixes=$(ip -6 route show dev "$LAN_BRIDGE" | awk '$1 ~ /^[0-9a-fA-F:]+\/[0-9]+$/ && $1 !~ /^fe80:/ {print $1}')
 set -- $prefixes
 [ "$#" -le 1 ] || { echo 'Multiple main-LAN IPv6 prefixes: inspect topology.' >&2; return 1; }
 prefix=${1:-}
 ip6tables -N "$CHAIN" 2>/dev/null || :
 signature="$prefix $LINK_PORTS"
 if [ "$(cat "$RUN/ipv6-filter-signature" 2>/dev/null || :)" != "$signature" ] ||
    ! ip6tables -C "$CHAIN" -j DROP 2>/dev/null; then
  {
   echo '*filter'
   echo ":$CHAIN - [0:0]"
   echo "-F $CHAIN"
   [ -z "$prefix" ] || echo "-A $CHAIN -i $LAN_BRIDGE -s $prefix -j ACCEPT"
   for port in $LINK_PORTS; do
    [ -e "/sys/class/net/$port" ] || continue
    [ "$(readlink -f "/sys/class/net/$port/master")" = "$(readlink -f "/sys/class/net/$LAN_BRIDGE")" ] || continue
    echo "-A $CHAIN -i $LAN_BRIDGE -s fe80::/64 -m physdev --physdev-in $port -j ACCEPT"
   done
   echo "-A $CHAIN -j DROP"
   echo COMMIT
  } > "$RUN/ipv6-filter.rules"
  ip6tables-restore --noflush < "$RUN/ipv6-filter.rules"
  printf '%s\n' "$signature" > "$RUN/ipv6-filter-signature"
 fi
 for proto in udp tcp; do
  ip6tables -C INPUT -i "$LAN_BRIDGE" -p "$proto" --dport 53 -j "$CHAIN" 2>/dev/null ||
   ip6tables -I INPUT 1 -i "$LAN_BRIDGE" -p "$proto" --dport 53 -j "$CHAIN"
 done
}
if [ "${1:-}" = --watch ]; then
 mkdir "$RUN/ipv6-watch.lock" 2>/dev/null || exit 0
 trap 'rmdir "$RUN/ipv6-watch.lock" 2>/dev/null || :' EXIT
 trap 'exit 0' HUP INT TERM
 while [ -f "$BASE/ipv6-proxy.enabled" ]; do
  if ! sh "$BASE/adguard-ipv6-proxy.sh" --once; then
   echo 'IPv6 repair failed; attempting stock-upstream fallback.'
   if [ -s "$RUN/ipv6-stock-upstream" ]; then
    cp "$RUN/ipv6-stock-upstream" "$UPSTREAM"
    proxy_pid && kill -HUP "$P" || :
   fi
  fi
  sleep 15
 done
elif [ "${1:-}" = --once ]; then
 apply
else
 sh "$BASE/adguard-ipv6-proxy.sh" --once || echo 'IPv6 setup deferred; worker will retry.'
 sh "$BASE/adguard-ipv6-proxy.sh" --watch </dev/null >> "$RUN/ipv6-proxy.log" 2>&1 &
 echo 'IPv6 proxy integration active; repair worker checks every 15 seconds.'
fi
