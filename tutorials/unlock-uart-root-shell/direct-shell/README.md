# Method 1: Start a shell in place of vtysh

## Introduction

This method mounts a wrapper over the runtime `/usr/bin/vtysh` entry. A new session that executes this path gets `/bin/sh -i` when its caller is root, supplies no arguments, and has terminals on both standard input and standard output. This skips the Quagga prompt and Password2 for those sessions; it does not elevate a non-root caller.

The [startup task](10-uart-direct-shell.sh) first preserves the original executable with a bind mount at `/tmp/uart-direct-shell/vtysh`. Argument-bearing, non-terminal and non-root calls are delegated to that executable with their arguments. The wrapper also avoids invoking a BusyBox `/bin/sh` binary under the unsupported applet name `vtysh`.

**This method has not been tested on a router.** Shell execution checks were unavailable during the offline review. Run the syntax and runtime checks below on your firmware before enabling the task at boot. Keep a separate privileged session and recovery route throughout testing.

The replacement affects a shared executable path and is not limited to UART: another root terminal session that invokes it without arguments also gets a shell. Delegating calls to the preserved binary reduces disruption, but cannot guarantee compatibility with every vendor caller or executable metadata requirement. If other callers must remain completely unaffected, modify the confirmed UART launcher instead of using this method.

### What you will do

You will check how the console starts `vtysh`, test the supplied task manually, and verify a new UART session before installing the task for startup. You will then reboot and check that it works again.

### What you need

- An enabled UART console and a separate privileged shell to the router.
- An independent recovery route and the included [10-uart-direct-shell.sh](10-uart-direct-shell.sh).
- The [startup script system](../../setup-startup-script-system/README.md) before enabling the task at boot.

---

## Steps

### 1. Inspect the console and runtime paths

From your independent root shell, inspect:

```sh
id
command -v vtysh
ls -l /usr/bin/vtysh /bin/sh
awk '$2 == "/usr/bin/vtysh" || $2 == "/tmp/uart-direct-shell/vtysh"' /proc/mounts
ls -ld /tmp/uart-direct-shell 2>/dev/null
```

Confirm the console launches `/usr/bin/vtysh` as root, without arguments and with terminal input and output. The script does not inspect or modify the console launcher. A launcher that passes options or commands continues to use the stock CLI. An existing console process may keep running the old executable; no service or session is restarted automatically.

The target must be a regular, executable, non-symlink file without set-user-ID or set-group-ID bits. Do not resolve a symlink and overlay a shared binary. There must be no unrelated mount on the target and no leftover `/tmp/uart-direct-shell` directory. The script refuses unexpected state instead of stacking mounts or deleting another installation's files. `/tmp` must permit execution of the generated wrapper.

If the older direct `/bin/sh` bind mount is installed, disable its startup task and restore the stock runtime path before testing this version. Do not run the new script over that mount. With the old task disabled, a reboot clears its runtime replacement; confirm the stock path afterward.

### 2. Test before enabling startup

Transfer [10-uart-direct-shell.sh](10-uart-direct-shell.sh) to `/tmp/10-uart-direct-shell.sh` on the router. First read the file and check its syntax:

```sh
ls -l /tmp/10-uart-direct-shell.sh
cat /tmp/10-uart-direct-shell.sh
sh -n /tmp/10-uart-direct-shell.sh
```

Confirm it is the supplied script and a regular file, not a symlink. If the syntax check reports an error, stop and check the transfer. Run it as a child shell, not by sourcing it:

```sh
sh /tmp/10-uart-direct-shell.sh
```

Check the two mount points and compare the wrapper with the mounted target:

```sh
awk '$2 == "/usr/bin/vtysh" || $2 == "/tmp/uart-direct-shell/vtysh"' /proc/mounts
cmp /tmp/uart-direct-shell/wrapper /usr/bin/vtysh
```

`cmp` normally prints nothing when the files match. To check that another invocation does not add mounts, run `sh /tmp/10-uart-direct-shell.sh` again and inspect the mount entries.

Expect two mount entries: the preserved original and the wrapper over `/usr/bin/vtysh`. The second invocation should report `already installed; no changes.` A matching mount alone does not prove the console uses it.

Start a **new** UART session and run `id` to verify the shell's credentials. Keep the independent session open. Check that your normal command-bearing CLI calls and services that depend on `vtysh` still behave correctly. If UART still opens the stock CLI, inspect its actual launcher, arguments, credentials and terminal setup before changing the wrapper's conditions. If any check fails, use Recovery below. Do not enable startup until these checks pass.

### 3. Install the startup task

Set up the [startup script system](../../setup-startup-script-system/README.md). After the manual tests pass, transfer the same tested [10-uart-direct-shell.sh](10-uart-direct-shell.sh) directly to `/configs/debug/startup-scripts/10-uart-direct-shell.sh` on the router.

First check the directory and destination. If a task with that name already exists, including a symlink, stop and review it; do not overwrite it.

```sh
ls -ld /configs/debug/startup-scripts
ls -l /configs/debug/startup-scripts/10-uart-direct-shell.sh
```

After transferring the file, inspect it, check its syntax and compare it with the script you tested:

```sh
cat /configs/debug/startup-scripts/10-uart-direct-shell.sh
sh -n /configs/debug/startup-scripts/10-uart-direct-shell.sh
cmp /tmp/10-uart-direct-shell.sh /configs/debug/startup-scripts/10-uart-direct-shell.sh
```

A successful `sh -n` and matching `cmp` normally produce no output. If either check fails, stop and correct the transferred file. Then restrict its permissions and save the change:

```sh
chmod 600 /configs/debug/startup-scripts/10-uart-direct-shell.sh
sync
```

The dispatcher runs tasks in separate shells and records a nonzero exit without stopping later tasks. This task checks prerequisites and attempts rollback on installation errors and HUP/INT/TERM. It retains its state if an unmount fails and does not restart or kill services. Shell traps cannot handle SIGKILL, kernel faults or an uninterruptible operation.

Do not edit or remove `/tmp/uart-direct-shell` while installed: delegated calls need the preserved original. If the script refuses leftover state, inspect both mounts and use Recovery; do not delete the directory and blindly retry.

### 4. Verify after reboot

With independent access available, reboot, then inspect:

```sh
cat /tmp/startup-scripts.log
awk '$2 == "/usr/bin/vtysh" || $2 == "/tmp/uart-direct-shell/vtysh"' /proc/mounts
cmp /tmp/uart-direct-shell/wrapper /usr/bin/vtysh
```

Start a new UART session, check `id` again, and repeat the CLI and service checks. The startup hook is late and asynchronous: an earlier console process may already be running the stock CLI. This task does not restart it or guarantee that the first console session opens a shell. Firmware updates and resets can remove the task or change its assumptions.

## Recovery

From the independent root shell, first prevent the task from running on the next boot. Check whether the disabled filename already exists; if it does, review it and choose another unused name.

```sh
ls -l /configs/debug/startup-scripts/10-uart-direct-shell.disabled
```

If the name is unused, rename the task:

```sh
mv /configs/debug/startup-scripts/10-uart-direct-shell.sh /configs/debug/startup-scripts/10-uart-direct-shell.disabled
sync
```

If you only ran the temporary test and never installed the startup task, there is nothing to rename. A reboot clears the runtime mounts; with the task disabled they should not return. Test a new console session afterward.

To recover without rebooting, inspect the mounts and confirm the target is this installation's wrapper:

```sh
awk '$2 == "/usr/bin/vtysh" || $2 == "/tmp/uart-direct-shell/vtysh"' /proc/mounts
ls -l /tmp/uart-direct-shell
cmp /tmp/uart-direct-shell/wrapper /usr/bin/vtysh
```

If the target is mounted and `cmp` reports a match, unmount the wrapper first:

```sh
umount /usr/bin/vtysh
```

Check the mount table again. Once the wrapper is gone, unmount the preserved original if it is still mounted:

```sh
umount /tmp/uart-direct-shell/vtysh
```

If either unmount fails, stop and retain the state for inspection. A CLI process using the preserved executable may keep its mount busy. Do not force or lazily detach it, delete its files, or kill unrelated services. Once both mounts are gone, inspect the directory; remove only the two files this task created, then remove the empty directory:

```sh
rm -f /tmp/uart-direct-shell/wrapper /tmp/uart-direct-shell/vtysh
rmdir /tmp/uart-direct-shell
```

Test a new console session after restoring the stock path.

If normal access is unavailable, consult the [U-Boot recovery guide](../../recover-uart-root-shell-from-uboot/README.md).
