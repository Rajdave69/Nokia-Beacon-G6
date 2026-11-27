# Recover a UART root shell using the stock G6 U-Boot

**Scope and verification.** Nokia Beacon G6 with access to the full stock `VENUS#` U-Boot prompt and the verified Cortina NAND partition layout. Temporary recovery boots have reached `/bin/sh` as UID 0, PID 1 from both `rootfs0` and `rootfs1`. The configuration volume selected by `cfg_partition=rootfs_data1` has been attached and mounted at **`/configs` read-write** in a subsequent `rootfs1` recovery session. UBIFS reported that recovery was needed and then completed it during the read-write mount. File creation and permission changes were performed successfully. Successful *normal-boot execution* of the restored startup payload was not confirmed in the captured recovery log. These observations do not establish compatibility with every G6 firmware, partition layout, or upgrade.

## Introduction

The Nokia Beacon G6's usual UART route goes through Nokia's Linux CLI and its `Password2` check. A firmware-bank switch or rootfs update can remove an overlay or startup hook used by a custom development login. If the full stock U-Boot console remains accessible, the existing signed FIT can instead be booted with **`init=/bin/sh` as a temporary kernel argument**. This starts a root shell before normal Nokia services or `Password2`.

The method does not disable secure boot, replace the FIT, or require changing the saved active bank. All U-Boot `setenv` commands below modify **RAM only**. Do not use `saveenv`.

This guide also documents how to attach the saved configuration volume and mount it **read-write at `/configs`** so that missing files such as `/configs/pre_app_boot.sh` can be restored. Unlike the temporary U-Boot changes, a write to UBIFS persists across reboot. A read-write mount can also replay its journal even before you create a file, so first verify the storage mapping and preserve any configuration you might need to recover.

### What you will do

1. Enter `VENUS#`, identify `active_part` and `cfg_partition`, and initialize the known NAND partition map in RAM.
2. Boot the selected stock `rootfs0` or `rootfs1` FIT with `/bin/sh` as PID 1.
3. Mount `/proc` and `/sys`, then identify the actual persistent configuration MTD/UBI volume.
4. Optionally inspect `/configs` **read-only first**, then mount the verified volume **read-write at `/configs`**.
5. Make a narrowly scoped file restoration, check the result, and return to the saved normal boot configuration.

### Requirements

- A UART adapter set to **115200 baud** and access to the full stock `VENUS#` console through [UART console setup](../enable-uart-console/README.MD) and [`en` authentication](../unlock-uboot-en-console/README.MD).
- A bootable signed FIT in the selected bank and the validated Cortina NAND layout shown below.
- An independent way to recover the router if a normal reboot or restored file fails, ideally the same UART/U-Boot access.
- An off-device backup of important configuration before any write operation or UBIFS journal replay. The temporary `/tmp` filesystem described below is **not** an off-device backup and disappears at reboot.
- The bank-0 command reference [`resources/recover-bank0.cmd`](resources/recover-bank0.cmd), if supplied alongside this README. For bank 1, use the explicit bank-1 commands in this guide instead.

> [!CAUTION]
> Run these commands only on a device you control. **Do not run `bn0`, `bn1`, `nand erase`, `ubiformat`, `ubimkvol`, `mount_root`, `saveenv`, or a factory-reset script** as part of this procedure. On the examined setup, `bn1` can erase `rootfs_data1`, which held the persistent configuration. Never guess an MTD number or attach a different volume simply because the command succeeds.

### Why the partition-map step is necessary

An early attempt at `ubi part rootfs0` failed because `mtdparts` had not been initialized. Running the standalone U-Boot `mtdparts` command at that point caused a synchronous abort and reset. Nokia's normal `bootcortina` supplies these variables; the recovery sequence supplies them explicitly without saving them. U-Boot and Linux can number MTD partitions differently, so verify **names**, not only numbers.

## 1. Enter U-Boot and identify the selected bank

Interrupt autoboot, enter `en` at the `NOKIA >` prompt, and reach `VENUS#`. Inspect the saved environment:

```text
printenv active_part cfg_partition bootcmd
printenv mtdids
printenv mtdparts
```

Two observed configurations are:

| Recovery session                 | `active_part` | `cfg_partition` | `bootcmd`     | Result                                                             |
|----------------------------------|---------------|-----------------|---------------|--------------------------------------------------------------------|
| Earlier G6 HJL session           | `0`           | `rootfs_data1`  | `bootcortina` | Temporary `rootfs0` root shell verified                            |
| G6 session after firmware update | `1`           | `rootfs_data1`  | `bootcortina` | Temporary `rootfs1` root shell and configuration RW mount verified |

**Choose the boot block for your active bank below.** The installed firmware may differ from the captured builds. A changed `cfg_partition`, partition sizes, or boot layout requires a new mapping assessment before proceeding. The `cfg_partition` selection is independent of `active_part`: the newer session still used `rootfs_data1` while booting `rootfs1`.

## 2. Prepare the watchdog and partition map

Enter these at `VENUS#`, one at a time:

```text
wdt dev watchdog@0xf432901c
wdt stop
setenv mtdids 'nand0=ca_nand_flash'
setenv mtdparts 'mtdparts=ca_nand_flash:4M@0x0(ssb),2M(uboot-env),1M(RI),80M(rootfs0),80M(rootfs1),30M(rootfs_data0),30M(rootfs_data1),8M(cfg),15M(log),5M(extfs),1M(0:ART),256M(user_data)'
```

The watchdog prefix was intended to avoid a delayed reset while normal startup is bypassed. **Neither its effectiveness over a sustained session nor the exact cause of the earlier delayed reset has been established.** Stop and review any failure rather than assuming the watchdog is disabled. The partition map is specific to the examined Cortina G6 NAND layout.

## 3. Boot the installed signed FIT with a temporary root shell

Choose **one** block based on the verified value of `active_part`.

### If `active_part=0`: boot `rootfs0`

```text
ubi part rootfs0
ubi read 0x10000000 fit
setenv bootargs 'cnss2.bdf_pci0=0xa0 cnss2.bdf_pci1=0xa1 earlycon=serial,0xf4329188 serial_is_dis=0 console=ttyS0,115200 ubi.mtd=rootfs0 ubi.block=0,1 root=/dev/ubiblock0_1 rootfstype=squashfs rootwait ro init=/bin/sh'
setenv bootargs ${bootargs} ${mtdparts}
printenv bootargs
bootm 0x10000000
```

### If `active_part=1`: boot `rootfs1`

```text
ubi part rootfs1
ubi read 0x10000000 fit
setenv bootargs 'cnss2.bdf_pci0=0xa0 cnss2.bdf_pci1=0xa1 earlycon=serial,0xf4329188 serial_is_dis=0 console=ttyS0,115200 ubi.mtd=rootfs1 ubi.block=0,1 root=/dev/ubiblock0_1 rootfstype=squashfs rootwait ro init=/bin/sh'
setenv bootargs ${bootargs} ${mtdparts}
printenv bootargs
bootm 0x10000000
```

The `ubi read` command loads the installed `fit` volume into RAM. The `bootm` command boots that image, retaining the temporary `init=/bin/sh` override. Check that the printed arguments contain the matching `ubi.mtd=rootfs0` or `ubi.mtd=rootfs1` and `init=/bin/sh` **before** issuing `bootm`.

Do not substitute `boot`, `bootd`, or `bootcortina`, because Nokia's normal boot path reconstructs the arguments. The `recover-bank0.cmd` text file is a paste reference, not a compiled U-Boot script that should be passed to `source`.

## 4. Verify the root recovery shell

On success, the UART console may print `/bin/sh: can't access tty; job control turned off`. This is expected when `/bin/sh` is PID 1 without normal init's terminal setup.

```sh
id
id -u
echo $$
```

The successful `rootfs1` session reported `uid=0 gid=0`, `id -u` returned `0`, and `echo $$` returned `1`. No networking, normal init scripts, root overlay, or `/configs` mount should be assumed present yet.

**Do not type `exit`:** exiting Linux PID 1 may panic the kernel. At the end, use `sync` and `reboot -f` if the recovery shell has no working normal reboot mechanism.

## 5. Prepare `/proc`, `/sys`, and a temporary control-device directory

The stock root squashfs is read-only, and the normal writable overlay has not been initialized. Mount `proc` and `sysfs` only when absent:

```sh
if ! grep -q ' /proc proc ' /proc/mounts; then
    mount -t proc proc /proc
fi
if ! grep -q ' /sys sysfs ' /proc/mounts; then
    mount -t sysfs sysfs /sys
fi

cat /proc/mtd
cat /proc/mounts
ls /sys/class/ubi
```

In the observed recovery environment, `devtmpfs` could not be mounted on `/dev` (`No such device`). Do **not** mount something else over `/dev` or create a guessed `/dev/ubi*` node. The UBI attach utility can use a temporary control node with major/minor numbers obtained from this running kernel.

Mount an 8 MiB tmpfs at `/tmp` **only if `/tmp` is not already a mounted filesystem**:

```sh
if grep -q ' /tmp ' /proc/mounts; then
    echo '/tmp is already mounted; inspect its type before continuing'
    grep ' /tmp ' /proc/mounts
else
    mount -t tmpfs -o size=8m,mode=0755 tmpfs /tmp
fi
```

If `/tmp` is already mounted, verify it is writable and suitable before proceeding. Mounting a new tmpfs over an existing filesystem would hide its files.

## 6. Identify the persistent `/configs` volume before attaching it

On both examined G6 recovery configurations, the saved U-Boot environment said `cfg_partition=rootfs_data1`. After Linux booted, that name appeared as **`mtd6`**. A separate `/proc/mtd` partition named `cfg` also existed, but it was **not** the source of `/configs`. Do not confuse those two labels.

Check the actual mapping in this session:

```sh
echo '=== MTD partition names ==='
cat /proc/mtd

echo '=== Expected configuration partition ==='
cat /sys/class/mtd/mtd6/name

echo '=== Current UBI attachments ==='
ls /sys/class/ubi
for f in /sys/class/ubi/ubi*/mtd_num; do
    [ -r "$f" ] || continue
    echo "$f: $(cat "$f")"
done

echo '=== Existing /configs mount ==='
grep ' /configs ' /proc/mounts || echo '/configs not mounted'
```

Continue with the example below **only** if all of the following are true: `cfg_partition` was `rootfs_data1` in U-Boot, `mtd6/name` is `rootfs_data1`, there is not already a mount on `/configs`, and `/sys/class/ubi/ubi6` is not already attached to a different MTD partition. If your device differs, determine its mapping and adjust the commands; do not blindly use `-m 6 -d 6`.

Create the UBI control node from the runtime device numbers:

```sh
DEV=$(cat /sys/class/misc/ubi_ctrl/dev)
MAJOR=${DEV%:*}
MINOR=${DEV#*:}
echo "UBI control device: $MAJOR:$MINOR"

if [ -e /tmp/ubi_ctrl ]; then
    echo '/tmp/ubi_ctrl already exists: inspect it before proceeding'
    ls -l /tmp/ubi_ctrl
else
    mknod /tmp/ubi_ctrl c "$MAJOR" "$MINOR"
    ls -l /tmp/ubi_ctrl
fi
```

On the `rootfs1` session, the runtime number was **`10:58`**, but it must never be hardcoded. An older attempted `10:63` node failed with `Inappropriate ioctl for device (25)`.

If UBI6 is not yet attached, attach the verified configuration MTD:

```sh
/usr/sbin/ubiattach /tmp/ubi_ctrl -m 6 -d 6
```

Verify both the MTD number and volume name:

```sh
cat /sys/class/ubi/ubi6/mtd_num
cat /sys/class/ubi/ubi6_0/name
```

Expected for this exact layout:

```text
6
rootfs_data1
```

The successful `rootfs1` attach reported 120 good physical eraseblocks and no bad or corrupted blocks. If your output differs, **stop** and determine the correct volume. `ubiattach` is not a formatting operation, but attaching a different MTD is not a safe substitute for identifying the intended configuration data.

## 7. Inspect `/configs` read-only before allowing UBIFS recovery

The first mount can be read-only so you can inspect existing files and decide whether a persistent write is justified:

```sh
mount -t ubifs -o ro ubi6_0 /configs

grep ' /configs ' /proc/mounts
ls -la /configs
for f in /configs/pre_app_boot.sh /configs/debug/replace_with_test.sh; do
    [ ! -e "$f" ] || ls -l "$f"
done
for f in /configs/dmdb_encryption.cfg /configs/dmdb_encryption.cfg.bak; do
    [ ! -e "$f" ] || ls -l "$f"
done

dmesg | tail -35
```

In the verified `rootfs1` session, the initial mount showed:

```text
UBIFS (ubi6:0): recovery needed
UBIFS (ubi6:0): recovery deferred
ubi6_0 /configs ubifs ro,relatime,ubi=6,vol=0 0 0
```

**This is an important decision point.** A read-only UBIFS mount can defer pending journal recovery. The file contents visible in that view may not match what a normal read-write mount exposes after replay. Earlier captures showed differing database sizes/hashes between recovery and normal-boot views; neither was proved to be a known-good rollback point. Preserve any important material **off the router** if you need a forensic copy before proceeding. Merely placing files in `/tmp` is not durable.

Do not treat `recovery needed` as an instruction to format, reset, overwrite the database, or restore one of the database copies.

## 8. Mount `/configs` **read-write** (verified on `rootfs1`)

This is the restoration step that was not yet documented in the older guide. **A read-write UBIFS mount can modify flash by replaying the journal, even if you do not subsequently edit any files.** Perform it only once you have verified the volume and accepted that effect.

The successful procedure unmounted the read-only view and then mounted the same verified volume read-write. Enter commands one at a time:

```sh
umount /configs
mount -t ubifs -o rw ubi6_0 /configs
```

Confirm the mount and check kernel messages:

```sh
printf '=== /configs mount ===\n'
grep ' /configs ' /proc/mounts

printf '=== UBIFS recovery messages ===\n'
dmesg | tail -35

printf '=== Configuration files ===\n'
ls -la /configs
```

The observed `rootfs1` session reported:

```text
UBIFS (ubi6:0): recovery needed
UBIFS (ubi6:0): recovery completed
UBIFS (ubi6:0): UBIFS: mounted UBI device 6, volume 0, name "rootfs_data1"
ubi6_0 /configs ubifs rw,relatime,ubi=6,vol=0 0 0
```

This establishes that read-write mounting and journal recovery **worked in that session**. It does not establish that the prior read-only view contained the newest valid application database or that every restoration will work on a later firmware. If the mount fails or kernel messages contain new UBIFS errors, stop before editing anything.

For an optional low-impact write check on a confirmed, safely mounted writable volume, create and immediately remove a dedicated temporary marker. This intentionally writes to persistent storage, so skip it if your goal is only to inspect existing data:

```sh
MARK=/configs/.uboot-recovery-write-test.$$
if [ -e "$MARK" ]; then
    echo "Marker already exists; refusing to overwrite: $MARK"
else
    ( umask 077; : > "$MARK" ) && ls -l "$MARK" && rm -f "$MARK"
fi
sync
```

A `rw` entry in `/proc/mounts` and successful file creation establish the mount is writable, but they do not independently validate the underlying application data.

## 9. Restore only the intended startup file

With `/configs` mounted read-write, you can edit or restore individual files. **Do not run Nokia's full init scripts in this PID 1 recovery environment.** In particular, creating a startup script does not mean it should be executed here. Normal boot supplies the filesystems, networking and process supervision those scripts expect.

For example, check the existing cross-bank late-hook file before changing it:

```sh
if [ -e /configs/pre_app_boot.sh ]; then
    ls -l /configs/pre_app_boot.sh
else
    echo 'No pre_app_boot.sh found'
fi
[ ! -f /configs/pre_app_boot.sh ] || sed -n '1,35p' /configs/pre_app_boot.sh

grep -n -A5 -B3 'pre_app_boot.sh' /etc/init.d/commit_image
```

The examined `commit_image` service included:

```sh
[ -x /configs/pre_app_boot.sh ] && sh /configs/pre_app_boot.sh &
```

If the file already exists, **inspect and preserve its existing content** instead of overwriting a multi-purpose startup hook. If you have the exact intended script and the file is missing, transfer or paste that script into `/configs/pre_app_boot.sh` using your normal controlled UART method, then verify it:

```sh
sh -n /configs/pre_app_boot.sh
chmod 700 /configs/pre_app_boot.sh
ls -l /configs/pre_app_boot.sh
sync
```

In the documented `rootfs1` recovery session, a complete development Telnet watchdog script was placed **directly inside** `/configs/pre_app_boot.sh` (6,587 bytes), changed to mode `700`, syntax-checked and synchronized. It did **not** use a separate `/configs/debug/replace_with_test.sh` payload. That direct arrangement is distinct from the optional wrapper approach described in the [cross-bank startup tutorial](../setup-startup-across-firmware-banks/README.md); do not create an unnecessary wrapper or rewrite a working payload solely because one example uses two files.

The file installation and shell syntax check were verified, but the captured recovery evidence did not include a subsequent successful normal-boot login. If the restored script opens an unauthenticated root Telnet service, restrict it to an isolated lab network. It must not be exposed to WAN or untrusted clients.

## 10. Finish, flush changes, and return to normal boot

Before reboot, confirm that `/configs` remains the intended UBIFS mount, inspect the changed file(s), and flush writes:

```sh
grep ' /configs ' /proc/mounts
[ ! -e /configs/pre_app_boot.sh ] || ls -l /configs/pre_app_boot.sh
sync
```

For a clean unmount, only when **no process is using `/configs`**:

```sh
umount /configs
```

If this session attached UBI6 and you have successfully unmounted `/configs` and verified there are no other mounts of the same volume, you may detach it:

```sh
/usr/sbin/ubidetach /tmp/ubi_ctrl -d 6
```

Detaching is optional if you are immediately rebooting. Do not detach a UBI device still in use, and do not use force options or destructive recovery tools. The earlier `rootfs1` transcript confirmed the read-write mount and file creation; a separate clean unmount/detach sequence was not captured in that transcript.

To restart normally from the PID 1 recovery shell:

```sh
sync
reboot -f
```

Do not type `exit` from PID 1. The next boot uses the previously saved `active_part` and `bootcmd` because no `saveenv` was issued. After ordinary startup, verify the intended service or login **separately**. A successful syntax check of a saved script does not prove the normal init system invoked it.

## Persistence and limits

- The recovery shell itself is **temporary**. Unsaved U-Boot `setenv` changes disappear at reboot.
- Files written under the verified `rootfs_data1` UBIFS volume persist across an ordinary reboot, unless a subsequent migration, upgrade, factory reset, or explicit cleanup removes them.
- On the captured G6, both bank selections used the same saved `cfg_partition=rootfs_data1`. Changing `active_part` does not automatically select a same-numbered data bank.
- The installed firmware must actually invoke the chosen startup file. The examined G6 `commit_image` had a late `/configs/pre_app_boot.sh` hook, but this should be checked on every new build.
- Secure boot remains enforced for the signed FIT. This procedure does not modify the bootloader, secure-boot fuses, factory identity, or rootfs image.
- If the bootloader, verified partition layout, kernel's handling of `init=`, or saved environment changes, this procedure may no longer work.

For additional context, see the [UART Password2 recovery tutorial](../unlock-uart-root-shell/README.MD), [cross-bank startup](../setup-startup-across-firmware-banks/README.md), [storage research](../../knowledgebases/storage-and-flash.md), and [startup persistence](../../knowledgebases/startup-persistence.md).
