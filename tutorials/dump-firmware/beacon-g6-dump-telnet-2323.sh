#!/usr/bin/env bash
set -euo pipefail

ROUTER_IP="${ROUTER_IP:-192.168.18.1}"
TELNET_PORT="${TELNET_PORT:-2323}"
DUMP_SCOPE="${DUMP_SCOPE:-firmware}"
case "$DUMP_SCOPE" in
    firmware) PARTS=(0 1 2 3 4 5 6 7 9 10) ;;
    full)     PARTS=(0 1 2 3 4 5 6 7 8 9 10 11) ;;
    *) echo "DUMP_SCOPE must be firmware or full" >&2; exit 2 ;;
esac

for tool in expect telnet base64 sha256sum zip file awk stat mktemp tr; do
    command -v "$tool" >/dev/null || { echo "Missing local tool: $tool" >&2; exit 1; }
done

OUT="${OUT:-$HOME/beacon-g6-clean-dumps-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
cd "$OUT"
OUT="$(pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/capture.exp" <<'EXPECT'
#!/usr/bin/expect -f
set host  [lindex $argv 0]
set port  [lindex $argv 1]
set cmd   [lindex $argv 2]
set raw   [lindex $argv 3]
set begin [lindex $argv 4]
set end   [lindex $argv 5]

log_user 0
set timeout 30
spawn -noecho telnet $host $port
expect {
    -re {(?i)login:\s*$} {
        send -- "root\r"
        exp_continue
    }
    -re {(?i)password:\s*$} {
        if {![info exists env(TELNET_PASSWORD)] || $env(TELNET_PASSWORD) eq ""} {
            puts stderr "Router requires a password. Set TELNET_PASSWORD first."
            exit 2
        }
        send -- "$env(TELNET_PASSWORD)\r"
        exp_continue
    }
    -re {[#$] ?$} { }
    timeout { puts stderr "Timed out waiting for router shell"; exit 2 }
    eof     { puts stderr "Telnet disconnected before shell was ready"; exit 2 }
}

# Run a non-interactive child through a here-document. BusyBox's interactive
# line editor can echo despite stty -echo and truncate a long input line.
# All input echo precedes the child's BEGIN output, so it cannot pollute data.
set script "__G6_SCRIPT_[pid]__"
set status "${begin}_RC"
log_file -a -noappend $raw
send -- "sh <<'$script'\r"
send -- "PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH\r"
send -- "printf '\\n%s\\n' '$begin'\r"
foreach line [split $cmd "\n"] {
    if {[string length $line] > 240} {
        puts stderr "Remote command line exceeds the safe terminal limit (240 characters)."
        exit 2
    }
    send -- "$line\r"
    after 5
}
send -- "capture_rc=\$?\r"
send -- "printf '\\n%s:%s\\n' '$status' \"\$capture_rc\"\r"
send -- "printf '%s\\n' '$end'\r"
send -- "$script\r"
set timeout 7200
# Exact output lines only: never match the marker inside an echoed command.
expect {
    -re "(^|\n)$begin\r*\n" { }
    timeout { puts stderr "Timed out waiting for executed start marker"; exit 2 }
    eof     { puts stderr "Telnet disconnected before capture began"; exit 2 }
}
expect {
    -re "(^|\n)$end\r*\n" { }
    timeout { puts stderr "Timed out while receiving dump"; exit 2 }
    eof     { puts stderr "Telnet disconnected during capture"; exit 2 }
}
log_file
catch { send -- "exit\r" }
exit 0
EXPECT

capture() {
    local cmd="$1" destination="$2"
    local begin="__G6_BEGIN_${$}__" end="__G6_END_${$}__"
    local raw="$TMP/telnet-raw.txt"

    if ! expect "$TMP/capture.exp" "$ROUTER_IP" "$TELNET_PORT" \
        "$cmd" "$raw" "$begin" "$end"; then
        if [[ -f "$raw" ]]; then
            mv "$raw" "$OUT/capture-error-${$}.log"
            echo "Capture failed; raw Telnet diagnostics: $OUT/capture-error-${$}.log" >&2
        else
            echo "Capture failed before data arrived; check router address, port and shell access." >&2
        fi
        return 1
    fi

    if ! awk -v begin="$begin" -v end="$end" -v status="${begin}_RC:" '
        { gsub(/\r/, "") }
        $0 == begin { started = 1; next }
        $0 == end   { finished = 1; exit }
        started && index($0, status) == 1 {
            rc = substr($0, length(status) + 1)
            status_seen = 1
            next
        }
        started     { print }
        END {
            if (!started || !finished || !status_seen) {
                print "Capture framing/status was incomplete." > "/dev/stderr"
                exit 1
            }
            if (rc != "0") {
                print "Router command failed with exit status " rc "." > "/dev/stderr"
                exit 1
            }
        }
    ' "$raw" > "$destination"; then
        mv "$raw" "$OUT/capture-error-${$}.log"
        echo "Capture failed; raw Telnet diagnostics: $OUT/capture-error-${$}.log" >&2
        return 1
    fi
    rm -f "$raw"
}

META_CMD="$(cat <<'EOS'
echo '===== uname ====='; uname -a;
echo; echo '===== OpenWrt ====='; cat /etc/openwrt_release 2>/dev/null || true;
echo; echo '===== /proc/mtd ====='; cat /proc/mtd;
echo; echo '===== kernel cmdline ====='; cat /proc/cmdline;
echo; echo '===== mounts ====='; cat /proc/mounts;
echo; echo '===== UBI ====='; ubinfo -a 2>&1 || true;
echo; echo '===== MTD geometry =====';
for d in /sys/class/mtd/mtd*; do
  echo "--- $d ---";
  for f in name size erasesize writesize oobsize; do
    if [ -f "$d/$f" ]; then printf '%s=' "$f"; cat "$d/$f"; fi;
  done;
done;
echo; echo '===== NAND / UBI boot log =====';
dmesg | grep -Ei 'nand|mtd|ubi|ubifs|squashfs|fit' || true;
EOS
)"

echo "Collecting metadata from $ROUTER_IP:$TELNET_PORT ..."
capture "$META_CMD" router-metadata.txt
capture 'cat /proc/mtd' proc-mtd.txt

for n in "${PARTS[@]}"; do
    echo "==== Dumping mtd$n ===="
    line="$(grep -m1 -E "^mtd${n}:[[:space:]]" proc-mtd.txt || true)"
    if [[ -z "$line" ]]; then
        echo "ERROR: expected physical mtd$n not present; check /proc/mtd" >&2
        exit 1
    fi

    hex_size="$(awk -v part="mtd$n:" '$1 == part { print $2; exit }' proc-mtd.txt)"
    size=$((16#$hex_size))
    name="${line#*\"}"
    name="${name%%\"*}"
    name="$(printf '%s' "$name" | tr -cs '[:alnum:]_.-' '_')"
    [[ -n "$name" ]] || name=unknown

    printf -v filename 'mtd%02d_%s.bin' "$n" "$name"
    echo "Name: $name | Expected: $size bytes | File: $filename"

    DUMP_CMD="$(cat <<EOS
if command -v base64 >/dev/null 2>&1 && base64 </dev/null >/dev/null 2>&1; then
  base64 /dev/mtd$n
elif command -v busybox >/dev/null 2>&1 && busybox base64 </dev/null >/dev/null 2>&1; then
  busybox base64 /dev/mtd$n
elif [ -x /usr/bin/openssl ]; then
  /usr/bin/openssl base64 -in /dev/mtd$n
else
  echo 'No working remote Base64 encoder (base64, BusyBox or OpenSSL).' >&2
  false
fi
EOS
)"
    capture "$DUMP_CMD" "$TMP/mtd.b64"
    base64 -d "$TMP/mtd.b64" > "$filename"
    rm -f "$TMP/mtd.b64"

    actual="$(stat -c '%s' "$filename")"
    echo "Received: $actual bytes"
    if [[ "$actual" -ne "$size" ]]; then
        echo "ERROR: mtd$n expected $size bytes, got $actual. Aborting." >&2
        exit 1
    fi
    echo "Size check: OK"
done

shopt -s nullglob
files=(mtd*.bin)
((${#files[@]})) || { echo "No partitions were dumped" >&2; exit 1; }
sha256sum "${files[@]}" > SHA256SUMS.txt
file "${files[@]}" > FILE-TYPES.txt
zip -6 beacon-g6-clean-dumps.zip \
    router-metadata.txt proc-mtd.txt SHA256SUMS.txt FILE-TYPES.txt "${files[@]}"
echo "Completed: $OUT/beacon-g6-clean-dumps.zip"
