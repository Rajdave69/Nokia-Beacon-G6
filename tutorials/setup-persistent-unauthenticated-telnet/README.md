# Persistent unauthenticated `uid=0,gid=0` Telnet using the startup hook

## Introduction

During the Beacon G6 reverse-engineering work, one particularly useful discovery was that the stock
firmware contains startup hooks. The [startup script system](../setup-startup-script-system/README.md)
uses the late `/configs/pre_app_boot.sh` hook to run individual scripts from
`/configs/debug/startup-scripts`.

The stock firmware calls our dispatcher script during boot; the dispatcher then runs each task in that directory.
This lets the Telnet task share the hook with other customizations without combining their commands in one file.
The late caller is present in the examined Beacon G6 HomeOS 24.02 `IJL.J03p01` and 24.04 `HJL.L91p01`
builds.

This arrangement is useful because `/configs` is persistent UBIFS storage on the examined G6, while the normal root filesystem is a 
read-only squashfs with a RAM-backed writable overlay. A file placed only under `/usr` or `/etc` at runtime can 
disappear after reboot. A script kept in `/configs` can survive and re-apply development changes when
Linux starts, provided the firmware calls the hook and the configuration partition is retained.

This tutorial adds a task to that system to launch BusyBox `telnetd` on TCP port `2323` with `/bin/sh` as its login 
program.

There is deliberately **no username or password prompt**. The listener is intended as a development convenience 
on a controlled LAN.

The goal is also more specific than simply “get a root shell.” The existing `ONTUSER` account on the analyzed BOQA
firmware has UID 0 but does not use the root group as its primary group; it reports `uid=0(root) gid=102(wheel)`. 
A process launched normally from that shell therefore inherits GID 102.

The startup task can use BusyBox `start-stop-daemon -c 0:0` to request both UID 0 and GID 0 
for `telnetd`. A shell reached through the listener should then report:

```text
uid=0(root) gid=0(root)
```


### What you will do

You will set up the startup script system, verify that `/configs` is persistent, check that BusyBox can 
launch a process under UID/GID `0:0`, install the supplied script as a startup task, reboot, connect to TCP/2323 from 
your development machine, and confirm that the shell is running as `uid=0,gid=0`.

### What you need

- An existing privileged shell
- The included `20-root-telnet.sh`
- The [startup script system](../setup-startup-script-system/README.md) already set up

> [!caution]
> This configuration intentionally exposes an unauthenticated root shell. Any host that can reach TCP/2323 
can execute commands as root. Do not expose it through WAN, guest, or other untrusted networks.

---

## 1. Prepare the startup script system

First follow the [startup script system tutorial](../setup-startup-script-system/README.md). It explains how
to check the stock late caller, inspect existing hooks and install the dispatcher without overwriting one.
If an existing hook already performs other work, review and migrate that work as described there before
continuing.

When finished, `/configs/pre_app_boot.sh` should contain the dispatcher and
`/configs/debug/startup-scripts` should be available for individual tasks. The dispatcher runs readable
`.sh` files in that directory, so we can install the Telnet script separately. Keep an independent way into
the router while testing: a stored task alone does not prove it will run at boot.

## 2. Confirm why `/configs` survives reboot

Run `mount | grep ' /configs '`. On the analyzed unit, `/configs` is a UBIFS volume, for example:

```text
/dev/ubi6_0 on /configs type ubifs
```

Now compare that with the root filesystem using `mount | grep -E ' on /rom | on / type overlay'`.

The important layout is:

```text
/rom      read-only stock squashfs
/         writable runtime overlay
/configs  persistent UBIFS
```

Both the dispatcher and the Telnet task belong in `/configs` because that is the part of this arrangement
intended to survive a reboot. The following checks confirm the remaining requirements before installing the task.

## 3. Confirm the two programs the Telnet task relies on

The script uses BusyBox `start-stop-daemon` to choose the process credentials and BusyBox/Nokia `telnetd` 
to provide the network shell.

First check that this build of `start-stop-daemon` supports `-c USER[:GRP]`:

```shell
/sbin/start-stop-daemon --help 2>&1 |
    grep -E -- '-c|USER|GRP'
```

The relevant capability is `-c USER[:GRP]`. We will pass `-c 0:0`, which explicitly requests root UID and 
root GID.

Then locate `telnetd` with `command -v telnetd`. If that prints nothing, check `/usr/sbin/telnetd`, which 
is the fallback path used by the supplied script.

## 4. Install the Telnet task

Transfer the included `20-root-telnet.sh` directly to
`/configs/debug/startup-scripts/20-root-telnet.sh` on the router. The source file keeps its original
name in this repository; the destination name identifies its purpose and gives it a `.sh` suffix for the
dispatcher. Choose an unused filename and do not overwrite an existing task.

After transferring it, inspect the file and check its syntax:

```sh
chmod 700 /configs/debug/startup-scripts/20-root-telnet.sh
sh -n /configs/debug/startup-scripts/20-root-telnet.sh
cat /configs/debug/startup-scripts/20-root-telnet.sh
sync
```

The dispatcher runs readable `.sh` files using `sh`; mode 700 protects the task and also allows direct invocation. The dispatcher does not require the task's execute bit.

## 5. Understand what the supplied script does

Before rebooting, read it with `cat /configs/debug/startup-scripts/20-root-telnet.sh`.

The Telnet task starts a detached shell watchdog through `start-stop-daemon -c 0:0` and returns to the boot scripts. 
The watchdog immediately starts the listener if needed, then checks it every five seconds. It runs separately
from `telnetd`: the examined ONT's stock Telnet stop routine uses `killall telnetd`, which can terminate the
custom listener as well as port 23. The watchdog can recreate port 2323 afterward.

The daemon launch inside that supervisor is:

```sh
/usr/sbin/telnetd -F -p 2323 -l /bin/sh
```

`-F` keeps the daemon in the foreground relative to its supervisor, and `-l /bin/sh` opens the shell directly. 
Both inherit the watchdog's root UID/GID. A killed daemon loses its existing connections; recovery makes new 
connections possible again, rather than preserving an interrupted session.

The watchdog checks PID identity through `/proc`, prevents duplicate supervisors with a lock, retries failed
launches, and checks the actual TCP listener instead of treating a launcher's return code as readiness. It 
respects an existing port-2323 listener rather than killing an unknown owner. It checks the INPUT accept rule 
with `iptables -C` and restores it after firewall reloads. A surviving managed process that no longer listens 
is asked to terminate before a replacement is attempted.

Hook invocation and background-launch status go to `/configs/debug/telnet-root.log`. Ongoing checks, listener 
changes and restarts go to `/tmp/root-telnet-watchdog.log`; daemon errors go to `/tmp/root-telnetd.log`. These 
runtime logs are size-limited and disappear at reboot. Healthy polls do not continually write to flash.

The watchdog covers daemon termination and firewall-rule loss while the watchdog itself remains alive. It cannot 
guarantee access after the watchdog is killed, the hook is deleted, the router reboots without executing it, or
some other firewall policy blocks traffic earlier.

## 6. Reboot and let the normal boot hook start the service

Run `sync` and `reboot`.

Allow the router to complete Linux startup. The watchdog starts without a fixed 60-second delay, but a 
restart or firewall reload during boot may cause a brief interruption before its next check.

If you still have another shell path available, inspect `/tmp/startup-scripts.log` to see whether the
dispatcher ran the Telnet task, then inspect `/configs/debug/telnet-root.log` and
`/tmp/root-telnet-watchdog.log`. The latter should report the watchdog identity and `listening pid=...`.
If the task is missing from the dispatcher log, review the startup system setup; if the task ran but the
listener is absent, check the Telnet logs and the program checks above. The launcher return code alone
is not a readiness check.

You can also confirm the firewall rule with:

```shell
iptables -L INPUT -n --line-numbers | grep 2323
```

and locate the daemon with `ps | grep '[t]elnetd'` or `pidof telnetd`.

## 7. Connect from the trusted development computer

From another machine on the same controlled LAN, connect to the router's LAN address on port 2323:

```shell
telnet ROUTER_IP 2323
```

There should be no username or password request. The connection should open directly into `/bin/sh`.

Run `id`. The significant result is:

```text
uid=0(root) gid=0(root)
```

You can also run `echo $$` to see the shell's process ID. It will be an ordinary positive userspace 
PID, not PID 0.

A successful connection and `id` check confirm that a listener is reachable and the shell has the intended
UID/GID. To attribute it to this startup task, also check the dispatcher and watchdog logs after reboot;
a listener that was already running could otherwise give the same result.

---

## Starting the hook manually without rebooting

For quick testing, run `sh /configs/debug/startup-scripts/20-root-telnet.sh`. A normal invocation clears a previous temporary
stop flag and starts the watchdog if it is not already running.

A reboot remains the cleaner final test because it proves that the stock late hook and dispatcher, not your
current interactive shell, is what starts the listener.

Repeated invocations check the supervisor identity and converge on one watchdog. A stale PID file that 
points at an unrelated process is not treated as a healthy daemon.

---

## Restricting the listener to a specific LAN

The supplied example adds a general INPUT accept rule for TCP/2323. On a dedicated lab router that 
may be sufficient, but if you know the exact trusted subnet it is better to restrict the rule.

For example:

```shell
TRUSTED_NET='192.168.1.0/24'

iptables -I INPUT \
    -p tcp \
    -s "$TRUSTED_NET" \
    --dport 2323 \
    -j ACCEPT
```

If you modify the Telnet task this way, make the corresponding `iptables -C` and removal commands include
the same source subnet so that the rule remains idempotent.

Do not create a WAN port-forward to this service. There is no authentication and no transport encryption.

---

## Stopping the listener

Stop the watchdog before stopping its daemon, otherwise it will restart the listener. With this version, use:

```sh
sh /configs/debug/startup-scripts/20-root-telnet.sh --stop
```

This creates `/tmp/root-telnet.disabled`, signals the matching watchdog and managed daemon, and removes the
matching TCP/2323 INPUT rule. It does not run `killall telnetd` or stop the stock port-23 service. The stop 
flag lasts until reboot or until you run the hook normally again. The watchdog may take a few seconds to 
finish stopping.

To prevent the next boot from restarting it, rename the task so it no longer ends in `.sh`:

```sh
mv /configs/debug/startup-scripts/20-root-telnet.sh /configs/debug/startup-scripts/20-root-telnet.disabled
sync
```

Stop the running listener separately as above. Changing only its execute bit does not disable it because the dispatcher invokes readable tasks with `sh`. Leave other tasks and the shared dispatcher in place.

---

## Why this produces GID 0 when ONTUSER does not

The result comes from process credentials, not from Telnet itself.

The stock `ONTUSER` shell on the analyzed firmware is root by UID but uses the `wheel` group as its 
primary GID. Starting a child normally from that shell causes the child to inherit that group.

The startup script instead asks `start-stop-daemon` to switch explicitly to `0:0` before executing 
`telnetd`. `telnetd` then launches `/bin/sh` with those credentials.

That is why the Telnet shell reports both `uid=0` and `gid=0`.

---

## Why the shell comes back after every reboot

`telnetd` is not persistent by itself. Every reboot destroys the process.

What persists is the dispatcher and the Telnet task under `/configs`. During the next boot the stock firmware runs the dispatcher, which executes the task to start a **new** `telnetd`.

The full relationship is:

```text
stock late hook runs /configs/pre_app_boot.sh
        |
        v
out dispatcher runs /configs/debug/startup-scripts/20-root-telnet.sh
        |
        v
start-stop-daemon -c 0:0
        |
        v
telnetd listens on TCP/2323
        |
        v
telnetd launches /bin/sh for each connection
```

The same startup system can run separate tasks for other changes, such as restoring a custom Password2
public key or the `sec_cli` development binary after the read-only stock root filesystem is mounted.
Those tasks have their own prerequisites and verification steps; see the
[UART root shell tutorial](../unlock-uart-root-shell/README.MD).


## Persistence across firmware banks and upgrades

The `telnetd` **process** and its firewall rule are ephemeral; the task must start a new process on each boot.
The dispatcher and task are stored under persistent `/configs`, but their execution is **firmware-dependent**.
The examined Beacon G6 HomeOS 24.02 and 24.04 builds both contain the late `/configs/pre_app_boot.sh`
caller. The dispatcher and its cross-bank behavior have not yet been live-tested. Check the listener,
firewall and client connection after each boot, and review the [startup system tutorial](../setup-startup-script-system/README.md)
before changing banks.

A firmware-bank switch alone need not erase `/configs` on the examined devices because their saved
`cfg_partition` points to the same `rootfs_data1`, but an upgrade may format that data partition, and
reset or migration paths can delete custom files. Even if files survive, new firmware may not execute
the hook. Keep backups and an independent access route.
