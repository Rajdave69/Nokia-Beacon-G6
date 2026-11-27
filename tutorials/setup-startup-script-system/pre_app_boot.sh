#!/bin/sh
# Stock late-boot dispatcher. Each task must finish initialization and return.
set +e
set +u
PATH=/usr/sbin:/usr/bin:/sbin:/bin
LC_ALL=C
export PATH LC_ALL
umask 077
scripts=/configs/debug/startup-scripts
log=/tmp/startup-scripts.log
lock=/tmp/startup-scripts.once
task_timeout=60
stop_grace=2
log_limit=1048576

# Keep the marker for the whole boot, including after failure/interruption.
# A duplicate invocation must neither rerun tasks nor erase their existing log.
if ! mkdir "$lock" 2>/dev/null; then
    exit 0
fi
if [ -L "$log" ] || { [ -e "$log" ] && [ ! -f "$log" ]; } || ! { : > "$log"; } 2>/dev/null; then
    echo 'startup-scripts: cannot create a regular log' >&2
    exit 1
fi
chmod 600 "$log" || exit 1
say() { printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >> "$log"; }

# Bound retained output by trimming the same inode, preserving child append FDs.
# This is a periodic safeguard, not a hard quota against a runaway root process.
trim_log() {
    bytes=$(wc -c < "$log")
    case "$bytes" in ''|*[!0-9]*) return ;; esac
    if [ "$bytes" -gt "$log_limit" ]; then
        if tail -c "$log_limit" "$log" > "$lock/log-tail"; then
            cat "$lock/log-tail" > "$log"
            say 'LOG TRIMMED: retained recent output'
        fi
        rm -f "$lock/log-tail"
    fi
}

# /proc/PID/stat field 22 identifies the particular process, not just its PID.
start_time() {
    case "$1" in ''|*[!0-9]*|0|1) return 1 ;; esac
    [ -r "/proc/$1/stat" ] || return 1
    IFS= read -r stat_line < "/proc/$1/stat" || return 1
    stat_rest=${stat_line##*\) }
    set -- $stat_rest
    [ "$#" -ge 20 ] || return 1
    shift 19
    printf '%s\n' "$1"
}
children_of() {
    for stat_file in /proc/[0-9]*/stat; do
        [ -r "$stat_file" ] || continue
        IFS= read -r stat_line < "$stat_file" || continue
        stat_rest=${stat_line##*\) }
        set -- "$1" $stat_rest
        [ "$#" -ge 3 ] && [ "$3" = "$1" ] || continue
        child_pid=${stat_file#/proc/}
        printf '%s\n' "${child_pid%/stat}"
    done
}
descendants() {
    for child in $(children_of "$1"); do
        printf '%s\n' "$child"
        descendants "$child"
    done
}
signal_snapshot() {
    for entry in $snapshot; do
        target=${entry%%:*}
        expected=${entry#*:}
        actual=$(start_time "$target") || continue
        [ "$actual" = "$expected" ] || continue
        kill "-$1" "$target" 2>/dev/null || :
    done
}
stop_task() {
    [ -n "$task_pid" ] && [ -n "$task_stamp" ] || return
    [ "$(start_time "$task_pid")" = "$task_stamp" ] || return
    snapshot=
    for target in "$task_pid" $(descendants "$task_pid"); do
        stamp=$(start_time "$target") || continue
        snapshot="$snapshot $target:$stamp"
    done
    signal_snapshot TERM
    sleep "$stop_grace"
    signal_snapshot KILL
    # Never wait indefinitely for a process stuck in uninterruptible kernel I/O.
    if ! kill -0 "$task_pid" 2>/dev/null; then
        wait "$task_pid" 2>/dev/null || :
    fi
}
task_pid=
task_stamp=
trap 'say "INTERRUPTED: stopping current task"; stop_task; exit 1' HUP INT TERM
say "START: timeout=${task_timeout}s; directory=$scripts"
for script in "$scripts"/*.sh; do
    [ -f "$script" ] && [ ! -L "$script" ] && [ -r "$script" ] || continue
    trim_log
    say "STARTING: $script"
    if ! sh -n "$script" </dev/null >> "$log" 2>&1; then
        say "SKIPPED: $script (syntax check failed)"
        continue
    fi
    sh "$script" </dev/null >> "$log" 2>&1 &
    task_pid=$!
    task_stamp=$(start_time "$task_pid")
    elapsed=0
    timed_out=0
    while [ -n "$task_stamp" ] && [ "$(start_time "$task_pid")" = "$task_stamp" ] && kill -0 "$task_pid" 2>/dev/null; do
        if [ "$elapsed" -ge "$task_timeout" ]; then
            say "TIMEOUT: $script (${task_timeout}s); stopping task and discovered descendants"
            stop_task
            timed_out=1
            break
        fi
        sleep 1
        elapsed=$((elapsed + 1))
        trim_log
    done
    if [ "$timed_out" = 1 ]; then
        status=124
    else
        wait "$task_pid"
        status=$?
    fi
    task_pid=
    say "FINISHED: $script (exit $status)"
    trim_log
done
say 'COMPLETE'
