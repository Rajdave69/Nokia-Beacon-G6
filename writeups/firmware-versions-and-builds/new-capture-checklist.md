# Capturing another Beacon G6 for comparison

## Introduction

A new router can help answer more than “what version is running?” Its inactive firmware bank may contain a different build, and its shared bootloader, factory records and configuration can differ from those of another unit running the same image. This checklist explains how to preserve those distinctions and collect enough context to interpret a capture later.

The commands and partition-dump tools here target the **Beacon G6** and its documented NAND layout. They require an existing privileged Linux shell. They are read-only on the router; capturing a live writable partition is not an atomic snapshot. Other models, including the Beacon 9, use different storage layouts and must not use the G6 dump scripts unchanged.

### What you will do

You will record the running build and bank, collect the partition and configuration-store context, capture both firmware banks and shared flash regions, and verify the resulting files. You will also record the unit's history and factory fields privately so another researcher can distinguish stock contents from later changes.

### What you need

- A Beacon G6 with a privileged shell and a trusted computer with enough free disk space.
- The appropriate script and prerequisites from the [firmware dump tutorial](../../tutorials/dump-firmware/README.MD).
- A private, separate capture directory, plus a way to save the shell output there. The repository's `dumped-firmware/` directory is ignored by Git, but confirm your own storage and backup arrangements.
- The capture date, device model, known modification history and, when possible, the WebUI version shown before changes.

> [!caution]
> Raw partitions, metadata and transcripts can contain device identifiers, passwords or hashes, private keys and configuration. Keep the originals private; use the project's device aliases and remove sensitive values before sharing. A raw NAND dump is not a tested restore procedure and does not include OOB/spare bytes.

---

## Steps

### 1. Prepare a private capture record

Choose an unused directory for this unit and capture date. From the repository root on a Windows computer, for example:

```powershell
New-Item -ItemType Directory -Path .\dumped-firmware\g6-new-capture
```

Use a unique directory name rather than overwriting another capture. Keep a private note with the model, capture date, WebUI software version, acquisition context and any known changes. Do not infer a firmware version from the manufacturing date or assume another physical unit has a different build.

The following device commands run in the **router shell**. Save their output to a private transcript on the computer, or copy it into the private capture record. Preserve errors as well as successful output: an unsupported command is useful evidence and should not be silently interpreted as a missing feature.

### 2. Identify the running build and bank

```sh
cat /etc/buildinfo
cat /etc/openwrt_release
cat /proc/cmdline
fw_printenv -n active_part
fw_printenv -n sb_flag
fw_printenv -n cfg_partition
```

Keep the complete `buildinfo`: `IMAGEVERSION`, `SOFTWAREVERSION`, `HOMEOSVERSION` and build date answer different questions. The running image's metadata does **not** identify the inactive image. On the examined G6 builds, `/proc/cmdline` contains `ubi.mtd=rootfs0` or `ubi.mtd=rootfs1`; compare that with `active_part` and record the actual running bank. If the values disagree or a field is absent, retain the output and investigate rather than guessing.

`sb_flag` is boot-selection state, not by itself a label for the running bank. The [slot and rollback writeup](../firmware-slot-rollback/README.md) explains its active, committed and next-boot distinctions. Do not change a bank merely to collect this information.

### 3. Record the storage layout and factory profile

```sh
cat /proc/mtd
mount
ritool get OperatorID
ritool get CountryID
```

Save the full partition map and mount output, including the filesystem backing `/configs`. The dump scripts save their own metadata too; this separate record makes it easier to notice a mismatch or missing output. The RI fields describe factory/operator inputs, not necessarily the router's current configuration. If preparing an OTA query for your own device, also record its actual LAN MAC privately using the appropriate interface on that device; do not assume the factory MAC or an example interface is the LAN address.

Compare `/proc/mtd` with the [dump tutorial's G6 partition map](../../tutorials/dump-firmware/README.MD) before running a script. If the partition names or layout differ, stop and investigate rather than applying the script to an unknown layout.

### 4. Record existing access and modifications

Before installing an account-changing hook, check whether `ONTUSER` is present without printing a shadow hash:

```sh
if grep -q '^ONTUSER:' /etc/passwd; then
    echo 'ONTUSER: present'
else
    echo 'ONTUSER: absent'
fi
```

Record the owner's known changes separately from the captured evidence: LAN configuration, startup hooks or overlays, account changes, UART console settings, U-Boot password changes and prior upgrades. If unknown, say unknown. The following inventory shows whether common G6 hook paths are present without printing their contents:

```sh
ls -ld /configs/debug /configs/debug/replace_with_test.sh \
    /configs/pre_app_boot.sh /configs/mount_post_script.sh \
    /configs/app_post_script.sh /configs/driver_post_script.sh 2>/dev/null
```

A file's presence does not prove it ran, and its absence does not rule out other hooks. Do not execute or overwrite an existing payload during inventory. The [startup-hook writeup](../startup-hooks-progression/README.md) explains the callers and version boundaries.

### 5. Capture both banks and shared regions

Follow the [firmware dump tutorial](../../tutorials/dump-firmware/README.MD) for the complete SSH, Bash Telnet or Windows PowerShell procedure and prerequisites. Its default `firmware` scope captures the G6 regions for both firmware banks, shared SSB bootloader, U-Boot environment, RI, EXTFS and relevant configuration and calibration regions. It omits `log` and `user_data`; choose the optional `full` scope if those writable regions are also needed and you can store their more sensitive contents privately.

For example, from a Windows computer with the tutorial's PowerShell script and an existing TCP/2323 shell, use an **unused** output directory:

```powershell
.\beacon-g6-dump-telnet-2323.ps1 -RouterIP 192.168.18.1 -Out 'D:\Coding\Github\RajDave69\Nokia-Beacon-G6\dumped-firmware\g6-new-capture\flash'
```

Replace the address and path with your own. The script creates its output directory; do not create the `flash` subdirectory first. This example does not create a Telnet service. Use the SSH procedure instead if that is your available access route, or add `-DumpScope full` for the full physical-partition scope. Avoid configuration changes or upgrades while the dump runs.

Keep original filenames, raw files, metadata, checksum manifest and archive together. Both banks matter even when the WebUI reports the same version as a previous capture. The shared bootloader and environment are separate from either Linux bank. The raw `/dev/mtdN` captures omit NAND OOB data and do not establish a consistent snapshot of changing writable data.

### 6. Verify and identify what was captured

Follow the dump tutorial's [verification instructions](../../tutorials/dump-firmware/README.MD) to check every expected partition, byte length, SHA-256 manifest and archive contents, including `mtd00_ssb.bin`. The manifest detects subsequent changes to the saved files; it does not independently prove a consistent live read. Preserve any error logs privately and label incomplete captures rather than treating them as complete.

Record the running bank established in step 2 alongside the dump. Identify the inactive bank's build only after inspecting its captured image and its own build metadata; do not attribute the running `/etc/buildinfo` to both banks. Preserve the image and exact package metadata and matching `cfgmgr` and libraries for later analysis. Do not assume an older helper's ABI or fixed offsets apply to a new build.

Finally, keep a second private copy off the router. When adding a finding to the project, assign or reuse a stable device alias, distinguish saved-image inspection from live observation and owner-reported history, and keep raw identifiers and original captures out of public prose. The [firmware inventory](README.md) and [device aliases](../README.md#device-aliases) show how existing captures are presented.
