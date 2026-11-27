# Sorting out the firmware versions and builds

Nokia identifies firmware at several levels. This guide explains how to read the labels, which images the project has recovered, and how the installed banks can differ. The [documented release list](documented-releases.md) tracks releases mentioned in Nokia’s material, including versions we have yet to obtain.

The second Beacon G6 looked like a chance to find an older firmware. It was manufactured in December
2023, yet its WebUI reported the same version as the first G6: `3FE49996HJLL91`. Its running Linux 
files told the same story. The older build turned up when we read the other firmware bank in the 
NAND dump.

The initial dumps gave us two G6 builds to compare on the same model. G6-A later received a third, `LJN.I17p05`, from R26.01. A Beacon 9, two VDQA
XS-2426X-A fibre ONTs and three older XS-2426G-B images broaden the comparison across related Nokia software releases. The device 
names below follow the [project's capture aliases](../README.md#device-aliases).

## How to read a Nokia firmware version

The same G6 firmware appears under several names. For the HJL build initially running on all six captured G6s, 
these are the useful ones.

| Where it appears                                              | Example            | What it identifies                                                            |
|---------------------------------------------------------------|--------------------|-------------------------------------------------------------------------------|
| WebUI software version and `IMAGEVERSION` in `/etc/buildinfo` | `3FE49996HJLL91`   | The product image ID. Nokia's update service also uses this identifier.       |
| `SOFTWAREVERSION` in `/etc/buildinfo`                         | `HJL.L91p01`       | The dotted software label, including the `p01` suffix.                        |
| `HOMEOSVERSION` in `/etc/buildinfo`                           | `24.04.00`         | The broader software version. HomeOS is the field name used by the firmware.  |
| Package build paths                                           | `BBDR2404OpenWrtB` | The build branch, which ties this image to Nokia's BBD R24.04 release family. |
| `BUILDDATE` in `/etc/buildinfo`                               | `20241227`         | The day this particular image was built.                                      |

Nokia's documentation uses family labels such as **BBD R25.03**. Its security advisory spells the same family **BBDR2503**. A family can span multiple products and maintenance builds. The three ONT images below belong to R24.03, with build dates from November 2024 through September 2025.

The G6's `REPO` field says `master`, so we traced its BBDR labels through `/usr/lib/opkg/info/web.control`. The saved build path names `pullme_BBDR2402OpenWrtB` on the older image and `pullme_BBDR2404OpenWrtB` on the newer one. The [metadata catalogue](resources/versions-evidence.json) retains the original fields and package records.

## The firmware we recovered

A **firmware bank** is a slot in flash that holds a bootable image. The WebUI reports the running image. Reading both slots can reveal a previous build that is still on the device.

| Device     | Product image ID | Software version | BBD release | Build date |
|------------|------------------|------------------|-------------|------------|
| XS-2426G-B | `3FE49544JJIL12` | `JJI.L12p01`     | R21.04      | 2022-01-16 |
| XS-2426G-B | `3FE49544IJKK02` | `IJK.K02p03`     | R23.03      | 2023-09-27 |
| XS-2426G-B | `3FE49544JJKK44` | `JJK.K44p03`     | R23.03      | 2024-07-02 |
| Beacon G6  | `3FE49996IJLJ03` | `IJL.J03p01`     | R24.02      | 2024-07-02 |
| Beacon G6  | `3FE49996HJLL91` | `HJL.L91p01`     | R24.04      | 2024-12-27 |
| XS-2426X-A | `3FE49940JJLK24` | `JJL.K24p02`     | R24.03      | 2024-11-15 |
| XS-2426X-A | `3FE49940JJLK67` | `JJL.K67p02`     | R24.03      | 2025-02-25 |
| XS-2426X-A | `3FE49940KJLK50` | `KJL.K50p01`     | R24.03      | 2025-09-04 |
| Beacon 10  | `3TN00367JJLK67` | `JJL.K67p02`     | R24.03      | 2025-02-25 |
| Beacon 10  | `3TN00367KJLK50` | `KJL.K50p01`     | R24.03      | 2025-09-04 |
| Beacon 9   | `3TN01100JJMK44` | `JJM.K44p01`     | R25.03      | 2025-11-13 |
| Beacon G6  | `3FE49996LJNI17` | `LJN.I17p05`     | R26.01      | 2026-08-14 |

All six G6s were running HJL.L91p01 in their initial captures. G6-A's updated dump now selects LJNI in bank 1 and retains HJL in bank 0. LJNI names `BBDR2601OpenWrtBQatar` and numerical version `1.2601.517`; its literal `HOMEOSVERSION=1.1.0` conflicts with that corroborated R26.01 identity. [Same-model R26.01 comparison](../g6-homeos-26-01/README.md). G6-B, G6-D and G6-F retained IJL.J03p01 in bank 0. Both raw banks of G6-F match G6-B and G6-D byte for byte. G6-A, G6-C and G6-E had HJL in both banks. [Sixth capture evidence](resources/g6-f-capture.json). The HJL download from Nokia matched the saved kernel container, root filesystem and Wi-Fi firmware payloads, so it adds another source for the same build. The July 2024 date of the inactive image leaves G6-B's original shipping version unknown. [G6 capture comparison](../comparing-other-g6-routers/README.md) · [Nokia OTA downloads](../ota-firmware-downloads/README.md).

The Beacon 10 runs KJL.K50p01 and retains JJL.K67p02. Its product image prefix is `3TN00367`, while the ONTs use `3FE49940`. Even the numerical versions `1.2403.567` and `1.2403.650` are reused across these products: an archive needs the model or product image ID as well as the numerical version. Its factory operator is NKBU, so the matching versions do not make it a VDQA capture. [Beacon 10 comparison](../beacon10-24-03-comparison/README.md).

Both ONTs were running KJL.K50p01. ONT-A kept JJL.K67p02 in its other bank, while ONT-B preserved the earlier JJL.K24p02. Both Beacon 9 banks held the same compressed root filesystem. These comparisons cover the saved firmware bytes. Each unit also has its own factory data and writable configuration. [ONT comparison](../xs2426xa-24-03-comparison/README.md).

## What changed between builds

The older XS-2426G-B images retain the late `/configs/pre_app_boot.sh` hook and ship a working HomeAgent launcher and an older LXC 3.2.1 application manager. Their packaged key sets are smaller than the newer images, and the R21 build still attempts an automatic image commit after boot. These are different hardware from the G6, so they establish shared-software history without proving that every difference is caused by a release upgrade. [Older ONT comparison](../xs2426gb-21-23-comparison/README.md).

On the G6, R24.02 and R24.04 both report OpenWrt 19.07.3 and Linux 4.14.275. The full kernel package IDs differ, and several packages changed while those headline numbers stayed the same. EasyMesh went from 1.14.22 to 1.16.15, and the container runtime went from LXC 3.2.1 to 5.0.1. The bootloader has its own version history too. G6-A and G6-B run the same HJL image and show the same U-Boot banner, yet their U-Boot binaries differ. The G6 stores that bootloader outside the two Linux banks.

G6-B's differences show up in the boot code that passes console settings to Linux and in the LED definitions built into U-Boot. The other five G6 captures share one complete bootloader partition. Both ONTs share its executable code and device-tree settings, with 2 KiB less zero padding at the end of the device tree. The Beacon 9 uses a separate Qualcomm bootloader build. [Bootloader comparison](../secure-boot/README.md#comparing-the-saved-bootloader-variants).

The Beacon 9 sample changes both the release family and the hardware platform. It uses Qualcomm's SDK and Linux 5.4.213, while the G6 and ONT use Cortina's SDK. The normal `ONTUSER` creation routine is inactive in the captured Beacon 9 and both Beacon 10 builds, including the latter's R24.03 images, while implemented in the G6 and ONT-A builds. The captured G6 R26.01 image retains an implemented creator in `productdm_handler` and a live ONTUSER account. The Beacon 9 behavior therefore is not universal across newer releases; the G6 R25.03 binary itself remains unavailable. The ONT already shows that some mechanisms first noticed on Beacon 9 were present in R24.03. [Release and account comparison](25.03-account-comparison.md).

## What we know about a G6 on R25.03

Nokia lists the Beacon G6 in its CVE-2025-9974 advisory and says the fix shipped in BBDR2503 and later. Nokia's documentation also lists a G6 guide for R25.03. We have the guide's public listing, but we still lack the exact G6 image ID and a firmware file to inspect. The OTA queries in this project returned no newer downloadable G6 image for the tested profiles. The Beacon 9 capture belongs to the same release family, and the advisory does not list that model. [Nokia security advisory](https://www.nokia.com/we-are-nokia/security/product-security-advisory/cve-2025-9974/) · [Documented G6 and Beacon 9 releases](documented-releases.md) · [OTA query results](../ota-firmware-downloads/README.md).

The [firmware archive](../../firmware-by-version/README.md) includes the updated G6 R26.01 bank and both Beacon 10 R24.03 component sets. Beacon 10 uses model subfolders where its numerical versions collide with the existing ONT entries. These are dump-derived images with exact buildinfo and checksums, rather than original signed OTA downloads.

If you're identifying another capture, start with the full `IMAGEVERSION` and `SOFTWAREVERSION`, then record which bank supplied them. The [capture checklist](new-capture-checklist.md) covers what else to save. Exact build fields, package versions, payload hashes, bootloader comparisons and tentative version leads are in the [research knowledgebase](../../knowledgebases/firmware-versions-and-builds.md).
