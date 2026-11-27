#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
BASE=/configs/debug/password-ssh
RUN=/tmp/password-ssh

SCRIPT=$(readlink -f "$0")
# Dedicated supervisor survives the stock dropbear init script's killall dropbear.
if [ "${1:-}" = --supervise ]; then
    [ "$(id -u)" = 0 ] || exit 1
    mkdir "$RUN/supervisor.lock" 2>/dev/null || exit 0
    printf '%s\n' "$$" > "$RUN/supervisor.pid"
    exec </dev/null >> "$RUN/supervisor.log" 2>&1
    LISTEN=$(cat "$BASE/listen")
    ADDRESS=${LISTEN%:*}
    PORT=${LISTEN##*:}
    LAN_SUBNET=$(cat "$BASE/lan-subnet")
    owned_server() {
        P=$(cat "$RUN/server.pid" 2>/dev/null || :)
        case "$P" in ''|*[!0-9]*|0|1) return 1 ;; esac
        kill -0 "$P" 2>/dev/null &&
        [ "$(readlink "/proc/$P/exe")" = /usr/sbin/dropbear ] &&
        tr '\000' ' ' < "/proc/$P/cmdline" | grep -F -- "-P $RUN/server.pid" >/dev/null
    }
    stop_supervisor() {
        trap - EXIT
        if owned_server; then kill -TERM "$P" 2>/dev/null || :; fi
        rm -f "$RUN/supervisor.pid"
        rmdir "$RUN/supervisor.lock" 2>/dev/null || :
        exit 0
    }
    trap stop_supervisor EXIT
    trap 'exit 0' HUP INT TERM
    CHILD=
    while :; do
        if [ -n "$CHILD" ] && ! kill -0 "$CHILD" 2>/dev/null; then
            wait "$CHILD" 2>/dev/null || :
            CHILD=
        fi
        # Only restart if no listener already occupies our configured endpoint.
        if ! owned_server; then
            if netstat -lnt | awk -v endpoint="$LISTEN" '$4==endpoint {n++} END {exit n==0}'; then
                echo 'SSH supervisor: endpoint occupied; refusing another listener.'
            elif ip -4 addr show dev br-lan | grep -F "inet $ADDRESS/" >/dev/null; then
                echo "SSH supervisor: starting managed listener at $LISTEN."
                /usr/sbin/dropbear -F -E -j -k -p "$LISTEN" -r "$BASE/host_key" -P "$RUN/server.pid" </dev/null >> "$RUN/server.log" 2>&1 &
                CHILD=$!
                sleep 1
            fi
        fi
        iptables -C INPUT -i br-lan -s "$LAN_SUBNET" -d "$ADDRESS" -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null ||
            iptables -I INPUT 1 -i br-lan -s "$LAN_SUBNET" -d "$ADDRESS" -p tcp --dport "$PORT" -j ACCEPT ||
            echo 'SSH supervisor: firewall repair failed.'
        for logfile in "$RUN/server.log" "$RUN/supervisor.log"; do
            bytes=$(wc -c < "$logfile" 2>/dev/null || echo 0)
            if [ "$bytes" -gt 262144 ]; then
                tail -c 131072 "$logfile" > "$RUN/log-tail"
                cat "$RUN/log-tail" > "$logfile"
                rm -f "$RUN/log-tail"
            fi
        done
        sleep 5
    done
fi
[ "$(id -u)" = 0 ] || exit 1
[ ! -e "$RUN" ] || { echo 'Existing SSH runtime: inspect/stop it before retrying.' >&2; exit 1; }
ACCOUNT=$(cat "$BASE/account")
LISTEN=$(cat "$BASE/listen")
LAN_BRIDGE=br-lan
LAN_SUBNET=$(cat "$BASE/lan-subnet")
# This task uses an IPv4 LAN listener and an IPv4 firewall rule.
ADDRESS=$(printf '%s' "$LISTEN" | cut -d: -f1)
PORT=$(printf '%s' "$LISTEN" | cut -d: -f2)
printf '%s\n' "$LISTEN" | awk -F: 'NF!=2 {exit 1} $2 !~ /^[0-9]+$/ || $2<1 || $2>65535 {exit 1} {n=split($1,a,"."); if(n!=4)exit 1; for(i=1;i<=4;i++)if(a[i]!~/^[0-9]+$/||a[i]>255)exit 1}'
# Selected shell is applied to a RAM passwd overlay; stock files remain unchanged.
LOGIN_SHELL=/bin/sh
[ ! -f "$BASE/login-shell" ] || LOGIN_SHELL=$(cat "$BASE/login-shell")
case "$LOGIN_SHELL" in /bin/sh|/usr/bin/vtysh) ;; *) exit 1 ;; esac
[ -x "$LOGIN_SHELL" ] || { echo 'Selected login shell is missing.' >&2; exit 1; }
# The late hook can precede cfgmgr's runtime account files and LAN setup.
# Never trace commands here: password hashes must not enter boot logs.
runtime_ready() {
    REASON='shadow symlink or backing file is not ready'
    SHADOW=$(readlink -f /etc/shadow 2>/dev/null) || return 1
    case "$SHADOW" in /etc/shadow|/tmp/shadow) ;; *) return 1 ;; esac
    [ -f "$SHADOW" ] && [ ! -L "$SHADOW" ] || return 1
    REASON='selected privileged account is not ready'
    awk -F: -v u="$ACCOUNT" '$1==u && $3==0 {n++} END {exit n!=1}' /etc/passwd || return 1
    REASON='selected shadow entry is not ready'
    awk -F: -v u="$ACCOUNT" '$1==u {n++} END {exit n!=1}' "$SHADOW" || return 1
    REASON='listener address is not assigned to the main LAN bridge'
    ip -4 addr show dev "$LAN_BRIDGE" 2>/dev/null | grep -F "inet $ADDRESS/" >/dev/null
}
attempt=0
until runtime_ready; do
    [ "$attempt" -ne 0 ] || echo "SSH waiting: $REASON."
    [ "$attempt" -lt 30 ] || { echo "SSH startup timed out: $REASON." >&2; exit 1; }
    attempt=$((attempt + 1))
    sleep 1
done
awk -v target="$SHADOW" '$2 == target || $2 == "/etc/shadow" {found=1} END {exit found}' /proc/mounts || {
    echo 'A shadow bind mount already exists; inspect its owner.' >&2; exit 1;
}
[ "$(wc -l < "$BASE/password.hash")" -eq 1 ] || exit 1
grep -Eq '^\$5\$[./A-Za-z0-9$]+$' "$BASE/password.hash" || exit 1
[ -s "$BASE/host_key" ] || exit 1
# Resolve and validate every target before changing any runtime database.
PASSWD=$(readlink -f /etc/passwd)
case "$PASSWD" in /etc/passwd|/tmp/passwd) ;; *) echo 'Unrecognized passwd target.' >&2; exit 1 ;; esac
SHELLS=$(readlink -f /etc/shells)
[ "$SHELLS" = /etc/shells ] || { echo 'Unrecognized shells target.' >&2; exit 1; }
for target in "$PASSWD" "$SHELLS"; do
    [ -f "$target" ] && [ ! -L "$target" ] || exit 1
    awk -v t="$target" '$2==t {n++} END {exit n>0}' /proc/mounts || {
        echo 'Account/shells target already mounted; inspect owner.' >&2; exit 1;
    }
done
mkdir -m 700 "$RUN"
# Copy all entries; only the selected account's password and shell change.
awk -F: -v OFS=: -v u="$ACCOUNT" 'NR==FNR {h=$0;next} $1==u {$2=h;n++} {print} END {if(n!=1)exit 1}' "$BASE/password.hash" "$SHADOW" > "$RUN/shadow"
awk -F: -v OFS=: -v u="$ACCOUNT" -v shell="$LOGIN_SHELL" '$1==u {$7=shell;n++} {print} END {if(n!=1)exit 1}' "$PASSWD" > "$RUN/passwd"
cp "$SHELLS" "$RUN/shells"
grep -qxF "$LOGIN_SHELL" "$RUN/shells" || printf '%s\n' "$LOGIN_SHELL" >> "$RUN/shells"
chmod 600 "$RUN/shadow"
chmod 644 "$RUN/passwd" "$RUN/shells"
printf '%s\n' "$SHADOW" > "$RUN/shadow.target"
printf '%s\n' "$PASSWD" > "$RUN/passwd.target"
printf '%s\n' "$SHELLS" > "$RUN/shells.target"
MOUNTED=
PID=
SUPERVISOR=
cleanup() {
    status=$?
    trap - EXIT
    if [ "$status" -ne 0 ]; then
        [ -z "$SUPERVISOR" ] || kill -TERM "$SUPERVISOR" 2>/dev/null || :
        [ -z "$PID" ] || kill -TERM "$PID" 2>/dev/null || :
        for target in $MOUNTED; do umount "$target" || echo "Rollback unmount failed: $target" >&2; done
        echo "SSH startup failed (exit $status); inspect runtime log." >&2
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for item in passwd shells shadow; do
    target=$(cat "$RUN/$item.target")
    mount --bind "$RUN/$item" "$target"
    MOUNTED="$target $MOUNTED"
done
# Explicit host key; passwd/shadow and allowed shells now reflect the selection.
/usr/sbin/dropbear -F -E -j -k -p "$LISTEN" -r "$BASE/host_key" -P "$RUN/server.pid" </dev/null >"$RUN/server.log" 2>&1 &
PID=$!
sleep 2
kill -0 "$PID" 2>/dev/null || { echo 'SSH exited; inspect server.log.' >&2; exit 1; }
# Main-subnet source anti-spoofing is assumed, as in the AdGuard setup.
if ! iptables -C INPUT -i "$LAN_BRIDGE" -s "$LAN_SUBNET" -d "$ADDRESS" -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null; then
    if ! iptables -I INPUT 1 -i "$LAN_BRIDGE" -s "$LAN_SUBNET" -d "$ADDRESS" -p tcp --dport "$PORT" -j ACCEPT; then
        echo 'SSH firewall rule failed; rolling back runtime overlays.' >&2
        exit 1
    fi
fi
# -p /dev/null prevents matching unrelated /bin/sh instances; no stale PID match.
/sbin/start-stop-daemon -S -b -p /dev/null -x /bin/sh -- "$SCRIPT" --supervise
attempt=0
while [ ! -s "$RUN/supervisor.pid" ]; do
    [ "$attempt" -lt 5 ] || { echo 'SSH supervisor did not start.' >&2; exit 1; }
    attempt=$((attempt + 1))
    sleep 1
done
SUPERVISOR=$(cat "$RUN/supervisor.pid")
kill -0 "$SUPERVISOR"
echo "SSH process started; verify password login at $LISTEN."
