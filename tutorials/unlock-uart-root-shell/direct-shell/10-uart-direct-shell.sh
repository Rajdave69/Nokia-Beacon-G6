#!/bin/sh
# Run as a child shell; do not source. No service restarts or flash writes.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
TARGET=/usr/bin/vtysh
STATE=/tmp/uart-direct-shell
ORIGINAL=$STATE/vtysh
WRAPPER=$STATE/wrapper
owned=0
committed=0
target_attempted=0

fail() { echo "uart-direct-shell: $*" >&2; exit 1; }
mounted() { awk -v p="$1" '$2 == p {found=1} END {exit !found}' /proc/mounts; }

cleanup() {
    rc=$?
    trap - 0 HUP INT TERM
    if [ "$owned" = 1 ] && [ "$committed" = 0 ]; then
        # Undo only a mount whose contents match our private wrapper.
        if [ "$target_attempted" = 1 ] && mounted "$TARGET"; then
            if cmp -s "$WRAPPER" "$TARGET"; then
                if ! umount "$TARGET"; then
                    echo "uart-direct-shell: rollback failed; retained $STATE for recovery." >&2
                    exit 1
                fi
            else
                echo "uart-direct-shell: unexpected target mount; retained $STATE for inspection." >&2
                exit 1
            fi
        fi
        if mounted "$ORIGINAL"; then
            if ! umount "$ORIGINAL"; then
                echo "uart-direct-shell: original mount busy; retained $STATE for recovery." >&2
                exit 1
            fi
        fi
        # Never recursively remove this directory or follow unknown entries.
        rm -f "$WRAPPER" "$ORIGINAL" || :
        rmdir "$STATE" 2>/dev/null || :
    fi
    exit "$rc"
}

[ "$(id -u)" = 0 ] || fail 'Root is required.'
for cmd in awk mount umount cmp mkdir chmod rm rmdir cat; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Missing command: $cmd"
done
[ -r /proc/mounts ] || fail 'Cannot inspect mounts.'
[ -f "$TARGET" ] && [ ! -L "$TARGET" ] && [ -x "$TARGET" ] ||
    fail 'Expected a regular, executable, non-symlink /usr/bin/vtysh.'
[ -x /bin/sh ] || fail '/bin/sh is unavailable.'
[ ! -u "$TARGET" ] && [ ! -g "$TARGET" ] ||
    fail 'Set-ID vtysh needs a separate review; a script cannot preserve its privilege behavior.'

# A private directory also locks concurrent invocations. Never overwrite leftovers.
umask 077
if ! mkdir "$STATE" 2>/dev/null; then
    if [ -d "$STATE" ] && [ ! -L "$STATE" ] &&
       [ -f "$WRAPPER" ] && [ ! -L "$WRAPPER" ] &&
       [ -f "$ORIGINAL" ] && [ ! -L "$ORIGINAL" ] &&
       mounted "$TARGET" && mounted "$ORIGINAL" && cmp -s "$WRAPPER" "$TARGET"; then
        echo 'uart-direct-shell: already installed; no changes.'
        exit 0
    fi
    fail "$STATE already exists; another run or incomplete installation needs inspection."
fi
owned=1
trap cleanup 0
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mounted "$TARGET" && fail 'An existing mount covers vtysh; refusing to stack mounts.'

# Pin the original inode for CLI calls; do not copy a vendor binary into RAM.
# Other accounts need directory traversal to retain their existing CLI access.
chmod 711 "$STATE"
: > "$ORIGINAL"
mount --bind "$TARGET" "$ORIGINAL" || fail 'Could not preserve the original vtysh.'
mounted "$ORIGINAL" && cmp -s "$TARGET" "$ORIGINAL" ||
    fail 'Original vtysh mount verification failed.'

# BusyBox dispatches by argv[0]; binding /bin/sh directly over vtysh can fail.
# Preserve argument-bearing, non-terminal and non-root invocations of the CLI.
cat > "$WRAPPER" <<'WRAPPER_SH'
#!/bin/sh
if [ "$#" = 0 ] && [ -t 0 ] && [ -t 1 ] && [ "$(id -u)" = 0 ]; then
    exec /bin/sh -i
fi
exec /tmp/uart-direct-shell/vtysh "$@"
WRAPPER_SH
chmod 755 "$WRAPPER"
[ -x "$WRAPPER" ] || fail '/tmp does not permit executing the wrapper.'
/bin/sh -n "$WRAPPER" || fail 'Wrapper syntax check failed.'
target_attempted=1
mount --bind "$WRAPPER" "$TARGET" || fail 'Could not mount the shell wrapper.'
mounted "$TARGET" && [ -x "$TARGET" ] && cmp -s "$WRAPPER" "$TARGET" ||
    fail 'Wrapper mount verification failed.'
committed=1
echo 'uart-direct-shell: installed; new root terminal sessions without CLI arguments open /bin/sh.'
