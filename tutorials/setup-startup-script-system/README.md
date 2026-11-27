# Set up a directory for startup scripts

## Introduction

Instead of editing one growing startup hook for every customization, this setup uses the stock late hook to run separate `.sh` files from `/configs/debug/startup-scripts`. Add, inspect or disable each task independently.

**Scope and verification.** The `/configs/pre_app_boot.sh` caller is present in the examined Beacon G6 HomeOS 24.02 `IJL.J03p01` and 24.04 `HJL.L91p01` images. The launcher has offline failure-path tests, including the examined G6 and Beacon 10 BusyBox shells under emulation, but has **not been installed or reboot-tested on a router**. Its late position differs from the G6 24.04 early Wi-Fi hook; scripts needing early execution or a particular service must be checked separately. This is not a claim of compatibility with every HomeOS device or build.

Nokia's stock firmware can call a script from persistent configuration during startup. When several customizations use that same hook, placing all their commands in one file makes each change harder to review and remove. This tutorial installs a small dispatcher at the late hook and keeps each task in its own `.sh` file.

The dispatcher itself does not configure Telnet, change a Password2 verifier or install another service. Those actions belong in separate scripts, which the existing tutorials explain. The stock caller, the dispatcher and each individual task must all be present and compatible for the intended result to occur.

### How it works

The stock `S99commit_image` script checks whether `/configs/pre_app_boot.sh` is executable and launches it with `sh` in the background. The supplied [pre_app_boot.sh](pre_app_boot.sh) uses that one entry point to run regular, readable, non-symlink `*.sh` files in the directory, in shell glob order with `LC_ALL=C`. Each runs in a separate `sh` process, sequentially, with standard input connected to `/dev/null`; its execute bit is not required. An empty directory is fine. The runner skips scripts with shell syntax errors and records nonzero exits without stopping later tasks. A task has 60 seconds to finish initialization. On timeout, the runner attempts TERM, waits two seconds, then sends KILL to the task and its discovered descendants, records exit 124, and continues. Process start times are checked before signals to reduce PID-reuse risk. Services must start in the background or daemonize and let their startup script return; a deliberate foreground service will hit the timeout. Services that need the network should perform their own bounded readiness checks.

The launcher recreates `/tmp/startup-scripts.log` at its first invocation each boot, with root-only mode `600`, and records timestamps, script output, syntax errors, timeouts and exit statuses. The log may contain sensitive data. Its `/tmp` location prevents persistent flash writes and normally disappears at reboot. A duplicate invocation preserves the current log. While running tasks, the runner periodically trims the log to roughly the latest 1 MiB; this is a best-effort size bound, not a hard quota. Background services must redirect ongoing output to their own managed logs or syslog: the dispatcher stops trimming after startup finishes. A `/tmp/startup-scripts.once` directory prevents a second launcher invocation in the same boot. It remains even if a script fails: this avoids duplicate execution but also means no automatic retry. A zero exit means the script returned successfully, not that a daemon it started is still healthy.

These are failure-handling measures, not isolation from privileged code. A task can still reboot the router, change firewall/kernel settings, exhaust resources, detach descendants beyond discovery, or enter uninterruptible kernel I/O. The runner does not wait indefinitely after timeout cleanup, but cannot repair such conditions. Review each task and keep its work bounded. The defaults `task_timeout`, `stop_grace` and `log_limit` are near the top of the supplied script; adjust them before installation if a reviewed task needs longer.

```text
stock S99commit_image
  → /configs/pre_app_boot.sh
    → /configs/debug/startup-scripts/10-example.sh
    → /configs/debug/startup-scripts/20-another.sh
```

### What you will do

You will inspect the existing hooks and `/configs` mount, install the dispatcher without overwriting an existing late hook, add individual startup tasks and verify their results after reboot. The guide also explains how to disable a task and what to check before changing firmware banks.

### What you need

- An existing privileged shell on the router and writable persistent `/configs`.
- A way to transfer the included `pre_app_boot.sh` to the router.
- An off-device backup and an independent recovery route, if available.
- The stock late caller on the firmware build you intend to boot.

---

## Steps

### 1. Check your existing hooks and preserve access

You need a privileged shell, writable persistent `/configs`, an off-device backup and an independent recovery route such as the [stock U-Boot recovery path](../recover-uart-root-shell-from-uboot/README.md), if available. Before installation, inspect:

```sh
cat /etc/buildinfo
mount | grep ' /configs '
grep -n -B 3 -A 3 'pre_app_boot.sh' /rom/etc/init.d/commit_image
ls -ld /configs/pre_app_boot.sh /configs/debug/replace_with_test.sh 2>/dev/null
```

Confirm the actual late-hook caller and backing store on the running build and, before switching banks, on the other build too. The installation below **refuses an existing late hook and an executable early hook**. An existing hook may already contain access, recovery or other work: back it up off-device and review its entire control flow before migrating. Do not simply overwrite it or append a command after `exit`. An existing early script might run in addition to a late copy, so avoid installing the same action twice.

For the older single-payload migration design, see [startup across firmware banks](../setup-startup-across-firmware-banks/README.md). It installs its own late hook; it must not be installed on top of this dispatcher. Review an existing late hook and migrate its actions deliberately rather than using both.

### 2. Install the dispatcher

Transfer the included `pre_app_boot.sh` to `/tmp/startup-dispatcher.sh` on the router. Review it and run the following **as a child shell**, not by sourcing it into your current shell:

```sh
sh <<'INSTALL'
set -eu
[ "$(id -u)" = 0 ] || { echo 'Root is required.'; exit 1; }
awk '$2 == "/configs" && $4 ~ /(^|,)rw(,|$)/ {ok=1} END {exit !ok}' /proc/mounts || {
    echo '/configs is not a confirmed writable mount.'; exit 1;
}
grep -q 'pre_app_boot.sh' /rom/etc/init.d/commit_image || {
    echo 'Review the stock late hook before continuing.'; exit 1;
}
[ ! -e /configs/pre_app_boot.sh ] && [ ! -L /configs/pre_app_boot.sh ] || {
    echo 'Existing late hook: review and migrate it first.'; exit 1;
}
[ ! -x /configs/debug/replace_with_test.sh ] || {
    echo 'Executable early hook exists: review it before migration.'; exit 1;
}
[ -s /tmp/startup-dispatcher.sh ] || { echo 'Dispatcher missing.'; exit 1; }
sh -n /tmp/startup-dispatcher.sh
umask 077
mkdir -p /configs/debug/startup-scripts
chmod 700 /configs/debug /configs/debug/startup-scripts
# noclobber refuses an existing destination, including a dangling symlink.
(set -C; cat /tmp/startup-dispatcher.sh > /configs/pre_app_boot.sh)
chmod 700 /configs/pre_app_boot.sh
sync
echo 'Dispatcher installed; add scripts before testing a reboot.'
INSTALL
```

If any check fails, stop and review the existing setup. Confirm the transferred file is the supplied launcher before installing. Restrict directory write access: anything placed there runs with the privileges of the stock hook.

### 3. Add a script

Copy a reviewed POSIX `/bin/sh` script to the directory with a numbered name such as `10-task.sh`. Use a new filename and avoid overwriting an existing task. Check its syntax with `sh -n /configs/debug/startup-scripts/10-task.sh` and protect any credentials it uses. Files without the `.sh` suffix are ignored; renaming a task to `.disabled` prevents the next boot from running it. Stop any already-running service separately.

These tutorials provide tasks suitable for this system:

- [Persistent development Telnet](../setup-persistent-unauthenticated-telnet/README.md): install its supplied script as a separate task. It deliberately creates an unauthenticated root listener.
- [UART Password2 setup](../unlock-uart-root-shell/README.MD): install the chosen key or overlay action as its own task.
- [Disable firmware upgrades](../disable-firmware-upgrades/README.md): its firewall include has a separate startup mechanism; do not duplicate it in the dispatcher.
- [Stock phase hooks](../use-stock-phase-hooks/README.md): these are separate, checksum-wrapped hooks at other boot phases and are not interchangeable with this late dispatcher.

### 4. Verify and recover

Keep another access route available. After adding the tasks, reboot the current bank and inspect the log:

```sh
cat /tmp/startup-scripts.log
# Or watch new messages while initialization is still running:
tail -f /tmp/startup-scripts.log
```

Then check each task's real result, such as a listener, an authenticated login or a file hash. A manual run of the dispatcher consumes its once-per-boot marker and does **not** prove the vendor caller ran. Reboot to test the actual startup path; do not remove the marker while tasks might still be running.

Before testing another bank, confirm it has the caller, uses the intended `/configs` store and supports each task. The two captured G6 builds have the caller, but a live cross-bank test of this new dispatcher remains pending. A reset, migration or upgrade may remove or format `/configs`; files surviving also do not guarantee a future image retains the caller.

To disable one task, rename it so it no longer ends in `.sh`, then stop its already-running service if applicable. To remove the dispatcher, first retain independent access and check that `/configs/pre_app_boot.sh` is still the launcher you installed. Remove only that launcher; do not remove an unrelated or merged hook. Back up the scripts and any necessary private configuration off the device.

- [Password-protected runtime SSH](../setup-runtime-password-ssh/README.md)
- [AdGuard Home startup task](../setup-adguard-home/README.md)
