# Persistence and runtime overlays

What survives when a Nokia router reboots, changes firmware banks, or is reset? The answer depends on **where a change lives** and, for a running service or temporary replacement, how it is recreated. A persistent file is not the same thing as a persistent process, and a firmware bank is not a snapshot of the entire device.

During the Beacon G6 HomeOS 24.04 `HJL.L91p01` work, I could replace a runtime executable or public key, but the stock file returned after reboot. Files under `/configs` remained. That distinction made it possible to store an instruction and its input on persistent storage, then have Linux reapply the temporary change on a later boot.

This writeup follows those storage and recovery boundaries, primarily using the examined G6 HomeOS 24.02 `IJL.J03p01` and 24.04 `HJL.L91p01` captures. The separate [startup-hook comparison](../startup-hooks-progression/README.md) explains the vendor call sites, their timing and their progression across products and releases. A mechanism visible in saved firmware, an offline test and a successful live reboot are different observations.

## Why a file can survive while its effect disappears

On the examined G6, `/rom` exposes the read-only SquashFS image. The active `/` uses a RAM-backed writable overlay, while `/configs` is mounted from persistent UBIFS. A replacement copied to a runtime path can therefore be visible until reboot without changing the stock SquashFS image. A file stored on `/configs` can remain available for a later boot, provided that storage is not erased or migrated.

A live mount capture showed `/dev/ubi6_0` mounted at `/configs` on the examined setup. Check the running device rather than assuming this layout on another build or product:

```sh
mount | grep -E ' /rom | on / | /configs '
ls -ld /rom /configs /configs/debug 2>/dev/null
```

This distinction is important for recovery. Reboot can discard a broken runtime replacement, but a persistent startup script may apply it again. Conversely, a retained script has no effect if the running image does not call it, if its prerequisites are missing, or if it fails.

## A persistent instruction recreates a temporary change

For the development Password2 and Telnet work, a script under `/configs` instructed Linux to recreate a runtime modification at startup. The startup script was stored; the copied executable, public key at its runtime path, or running network process had its own lifetime. These are distinct layers:

```text
persistent data: payload and startup instructions under /configs
          ↓  a compatible firmware caller runs the instruction
runtime overlay: a temporary file replacement, if the task makes one
          ↓
runtime process: a newly started service, if the task starts one
```

The [startup-hook article](../startup-hooks-progression/README.md) explains the early, phase and late callers. The [startup script system tutorial](../../tutorials/setup-startup-script-system/README.md) uses a shared late caller to organize multiple tasks; its documented tests and build limits should not be generalized to every device. Each service also needs its own readiness and health checks.

For example, a development Telnet listener on port 2323 was started on the examined XS-2426X-A, but disappeared after a boot-launched listening check. The stock Telnet stop routine uses `killall telnetd`, which could also terminate that listener; the terminating component was not identified. The separate [Telnet task](../../tutorials/setup-persistent-unauthenticated-telnet/20-root-telnet.sh) uses a watchdog to attempt recovery while it is alive. Its [intercepted tests](resources/telnet-watchdog-tests/README.md) do not establish a successful reboot with that revised payload on the ONT. A watchdog does not survive a reboot as a process or repair a missing startup caller.

An optional unauthenticated root listener also has a different access-control risk from an authenticated management service. Using a stock hook does not make an installed payload stock behavior.

## Privileged startup is a separate boundary from verified boot

These actions take place after Linux starts. An init script may invoke a payload with privileged credentials, but that does not itself change the bootloader's trust anchor, FIT verification, or OTP fuses. Nor does the mere presence of a hook prove a vulnerability: who can write the stored payload and how they gained access are separate questions. In the documented development setup, installing it required an existing privileged session.

A persistent task can repeatedly break networking or authentication. Keep a known-good off-device copy and an independent recovery route, and verify how to disable the task before relying on it. The [startup-hook article](../startup-hooks-progression/README.md) covers caller behavior; [secure boot](../secure-boot/README.md) covers the separate image-verification boundary.

## From reboot persistence to bank persistence

A persistent payload needs a caller in each bank that will boot. The examined Beacon G6 HomeOS 24.02 `IJL.J03p01` and 24.04 `HJL.L91p01` builds both call `/configs/pre_app_boot.sh` in commit_image, and both have the S99commit_image startup link. Only 24.04 HJL.L91 calls replace_with_test.sh in wifi_fw_mount. The [migration tutorial](../../tutorials/setup-startup-across-firmware-banks/README.md) therefore uses the shared late hook to run the existing payload with `sh`, while removing its execute bit to skip the early HJL invocation. The payload's behavior is unchanged, but its timing changes and must be tested.

There is another condition below the hooks: which physical data do they see? In both builds, `/etc/init.d/startup` reads cfg_partition from the shared U-Boot environment and adds `$cfg_partition:0:/configs` to UBI_MAP_LIST. It does not calculate that partition from active_part on every boot. If the variable is missing, it sets a default of rootfs_data[current] and enters migration handling. The legacy-upgrade path can also remap it.

Both CRC-valid environment copies on each captured G6 contain cfg_partition=rootfs_data1. Both live metadata captures mount `/dev/ubi6_0` at `/configs`, with boot logs attaching mtd6, named rootfs_data1. This holds for the first router booting rootfs0 and the second booting rootfs1. The shared selection explains how one stored launcher can serve either inspected bank. The physical partition named cfg, mtd7, is not the backing store for `/configs` in these captures.

The normal root upper layer remains RAM. `/lib/preinit/80_mount_root` calls ramoverlay; `/lib/functions/preinit.sh` calls link_before_overlay before pivoting. `/usr/exe/link.sh` creates selected runtime upper-layer symlinks into `/configs/overlay`, then startup calls link_after_overlay to seed missing targets from `/rom`. Both HB_Config.json files include `/etc/config`, `/etc/dropbear`, `/home`, `/etc/scfg`, Wi-Fi paths and related data in OverlayPersistentFileList. They do not make every file under `/etc` or `/usr` persistent.

### Preserving an authenticated shell route

The stock persistent-path mechanism offers an alternative to replacing a security binary on every boot. `/etc/dropbear` and `/etc/config` are both in the persistent list. The current Dropbear binary references `/etc/dropbear/authorized_keys`; its init script supports RootLogin, PasswordAuth, RootPasswordAuth, Interface and Port. Keeping a root-owned authorized_keys file and appropriate service configuration in those mapped paths is a candidate for ordinary key-authenticated management access without depending on replace_with_test.sh.

That establishes where the files can persist. It does not establish that Nokia's management daemons will leave the listener enabled, that a future image will retain Dropbear, or that the account/host-key/firewall configuration permits a connection. Check the resolved file targets, daemon arguments, key authentication and reachability on each bank. The stock upgrade list also deliberately refreshes `/etc/config/syslog`, `/etc/config/qcacfg80211` and `/etc/scfg`; its delete-common-config list is empty in these two builds. No blanket preservation rule follows for other images.

For production management, use authenticated access restricted to the management network. Reusing the lab's unauthenticated Telnet payload preserves that payload's original exposure; changing its launcher does not change its access control.

### Why this cannot promise every future upgrade

The clearest limit is in the vendor's own updater. The examined G6 24.02 and 24.04 `platform_copy_config` functions choose rootfs_data[1-active_part], detach it and invoke ubiformat -y. do_upgrade calls this function when SAVE_CONFIG=1, which is sysupgrade's default. Its commented archive-copy lines do not implement a copy. It has no cfg_partition exclusion. With the first captured state, active_part0 and cfg_partition=rootfs_data1, the formatting destination coincides with `/configs` storage. With the second captured state, active_part1, it chooses rootfs_data0 instead. A later bank change reverses that direction. This is a reachable source-level erasure risk; no live upgrade or format was performed to measure the result.

The reset code is a second limit. backdefault.sh backs up only its reset whitelists, clears the directories, then restores those entries. Neither custom `/configs/debug` nor pre_app_boot.sh is listed. startup also contains a format-and-recreate branch for mount/write failure and legacy configuration migrations. A persistent partition is writable flash, not an immutable recovery medium.

Even surviving data needs a compatible caller. A new firmware image may remove the hook, change the required binary ABI or account policy, and an upgrade package may include boot or partition-table components mapped to ssb and uboot-env. Copying a script into both temporary root overlays, or putting its payload on `/opt` while losing its launcher, does not solve that boundary.

### Which UART changes are already outside the banks?

The [UART enablement tutorial](../../tutorials/enable-uart-console/README.MD) writes console in shared mtd1 uboot-env. The [U-Boot en tutorial](../../tutorials/unlock-uboot-en-console/README.MD) changes logical SECURITY.EXT_BOOT_PWD in shared mtd9 extfs. Their helper programs happen to run under Linux, but those settings are not modifications of the running rootfs. Both captured SSBs retain the factory en verifier. Merely switching a Linux bank does not replace these shared regions.

The [post-Linux UART tutorial](../../tutorials/unlock-uart-root-shell/README.MD) is different: its custom public key or helper is reapplied into the runtime filesystem. It needs the stored files, a working launcher and a compatible verifier. The public-key approach avoids copying a version-specific replacement executable, but still depends on the hook completing before authentication.

I would keep the separately stored UART/en recovery settings, test the common late launcher on each known bank, and retain off-device payload and firmware backups. Before a firmware update, inspect the new rootfs caller, included boot components and data-formatting targets. If an update would erase the launcher storage or remove its caller, arrange a separate tested recovery/install path first. There is no demonstrated script-only guarantee against arbitrary future vendor upgrades, factory resets or flash loss. U-Boot access itself is a recovery foothold, not proof that a particular Linux root-shell procedure will still work.

The [UART recovery procedure](../uart-recovery-from-uboot/README.md) gives an independent route when the overlay launcher disappears. On HJL rootfs0, the stock FIT passed RSA/SHA checks and booted a UID 0, PID 1 shell with `init=/bin/sh`, before normal Nokia startup. It required initializing the partition map in RAM before accessing named UBI partitions. A later session mounted the configuration volume read-only, but reported deferred UBIFS recovery and a database snapshot differing from an earlier normal-boot view. Restoration and older-bank recovery remain untested.

## Related writeups

- [Startup hooks across firmware versions](../startup-hooks-progression/README.md) for the callers, timing and version comparison.
- [Firmware architecture](../firmware-architecture/README.md) for how persistent state fits among Nokia's startup services and data-model daemons.
- [Storage and flash](../storage-and-flash/README.md) for the temporary root overlay versus persistent UBIFS explanation.
- [Boot and console](../boot-and-console/README.md) for why post-Linux hooks are not U-Boot authentication changes.
- [OpenWrt init scripts](https://openwrt.org/docs/techref/initscripts) for the general `S*` invocation model; the captured vendor scripts remain the evidence for the hooks on these builds.
