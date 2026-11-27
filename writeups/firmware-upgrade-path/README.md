# How Nokia HomeOS validates and installs firmware

What happens after you upload a firmware file, and can a readable image be modified to install an additional service? The examined Beacon G6 HomeOS 24.04 `HJL.L91p01` build says `ENCRYPT=n`: its ordinary firmware body is readable without an image-decryption key. It also says `SIGN=y`. **Readable firmware is not the same as firmware the updater will accept.**

I followed the upgrade from the authenticated WebUI through Nokia's validator and into the platform flashing scripts, and compared the G6 HomeOS 24.02 `IJL.J03p01` and Beacon 9 HomeOS 25.03 `JJM.K44p01` implementations where stated. One motivating example was adding an AdGuard Home installer to a stock-derived image; the same questions apply to any change to that image.

The findings are mostly offline code traces and intercepted tests. A genuine G6 24.04 package was later obtained and compared with saved firmware, but no modified upgrade image was flashed or booted through this route. A synthetic encrypted package reached an intercepted burn entry under specific conditions; that is not proof of a successful flash, accepted boot or secure-boot bypass.

## The stages of an upgrade

The browser upload is the beginning, not the flash operation itself. The file must pass several stages, each answering a different question:

| Stage | Question | Evidence boundary |
| --- | --- | --- |
| Delivery | How did the file reach the router? | WebUI, remote-management and local paths can converge on the vendor validator. |
| Outer validation | Is the Nokia package and its security material acceptable to the selected handler? | Plain signing and the conditional encrypted handler have different checks. |
| Platform checks and write | Does the inner image match the platform, and which partitions are targeted? | The intercepted encrypted test stopped before these checks and any write. |
| Activation and boot | Which bank is selected, and will its image boot and be committed? | A successful validation or write alone does not establish an accepted boot. |

```mermaid
flowchart LR
    A[WebUI or another delivery path] --> B[Nokia package and validator]
    B --> C[Platform checks and sysupgrade]
    C --> D[Write selected partitions]
    D --> E[Activate bank and reboot]
    E --> F[Boot verification and commit / rollback]
```

The [firmware inventory](../firmware-versions-and-builds/README.md) identifies the captured builds, and [slot rollback](../firmware-slot-rollback/README.md) explains bank selection. The rest of this article follows the image through those stages before returning to what they mean for an installer.

## From the browser to the image handlers

The WebUI uploads multipart data to `upgrade_web_app.cgi`. It checks the session
and privilege, stages the upload through `swdl_start_upgrading` and
`swdl_transmit_image_segment`, and finishes with `swdl_end_upgrading_write_image`.
The actual image work is in `/usr/lib/libupgrade.so`.

```text
upgrade_web_app.cgi
  -> libupgrade.so: staged upload and image handlers
  -> swdl_burn_image_to_flash: version and platform policy
  -> libupgradeimpl.so: Qualcomm or Cortina backend
  -> /sbin/sysupgrade
  -> /lib/upgrade/platform.sh
```

Normal firmware uploads have a Nokia outer wrapper ending with `3RDP`. Just
before that is a directory length and a list of type/offset/length entries.
The entries select plain firmware, signature data, encrypted firmware, a hash,
and some other vendor payload types. An installed rootfs partition dump is not
the same thing as this complete upload file.

A NAND bank and an upgrade download also have different representations. Flashing can change UBI erase counters and its layout records, so copying the same physical offsets does not necessarily reconstruct the original file. For a captured G6 image whose first record is truncated, the retained volume table and headers can guide reconstruction from the updated bank. Requiring the original component checksum distinguishes recovered data from guessed padding. The [offline reconstruction helper](resources/reconstruction/README.md) recovered the complete LJNI17 component this way, including its missing Wi-Fi volume, while retaining every captured byte.

That result recovers the component, not an absent manufacturer signature. The complete inner image can be assembled with clearly labelled regenerated image metadata, but the examined outer PKCS#7 record authenticates the inner image together with the customized-version XML. An original signed package requires its original signature; a borrowed signature from another release would not authenticate the reconstruction.

## Every discovered route into an upgrade

A delivery route answers how an image arrives. The validator answers whether that image is acceptable; the platform writer decides where it goes. Several apparently different management features converge on the same writer.

The following inventory is established for the two captured G6 HomeOS 24.02/24.04 builds. The Beacon 9 comparison establishes its common validator, OTA subsystem and Qualcomm backend where described below. A G6 inventory alone does not establish that every service is active on the Beacon 9 or an ONT.

| Route | Trigger and transfer | What receives the image |
| --- | --- | --- |
| Authenticated WebUI upload | A privileged browser uploads a local file to `upgrade_web_app.cgi`; `upgrade_status_web_app.cgi` reports progress. | Staged `swdl_start_upgrading` / `swdl_transmit_image_segment` / `swdl_end_upgrading_write_image`, then vendor validation and activation. |
| TR-069 / CWMP | An ACS requests a firmware download through `tr069client`. | The firmware completion path finishes the staged vendor writer and can activate the result. Disabling CWMP does not disable the independent OTA client. |
| TR-369 / USP | `nuspd` implements FirmwareImage `Download()` and `Activate()`, including `AutoActivate`; management configuration controls agent startup. | Vendor image management and bank activation. This is supported code, not evidence that a USP controller is currently enrolled. |
| Nokia cloud polling | `swmgnt` / `libotaSwAgent.so` ask Nokia for availability and download an offered package. | OTA's upgrade function calls `nal_writePassiveImage` in `libnal.so`, then `swdl_write_image`. |
| App, portal and mesh OTA triggers | D-Bus `mobileAppRGWUpgrade`, `triggerDownloadFromPortal`, `activateFirmwareFromPortal`, mesh coordination and `otasw_upgrade_app.cgi` request download or activation. | The same OTA subsystem. These are triggers into cloud delivery, not independent generic file-upload handlers. |
| Batch provisioning | `batch_upgrade` exchanges raw-Ethernet discovery/response messages with signed-response/nonce checks, then downloads by HTTP. | The staged vendor writer. Its runtime listener state has not been checked. |
| Local vendor command | A privileged shell runs `/usr/exe/swug -u <image-file>`. | Vendor validation/write, activation of the other bank and reboot on success. This is an installer, not a harmless inspection command. |
| Platform update utilities | A privileged caller invokes `/sbin/sysupgrade` or Cortina `imageTool` directly. | The lower-level platform/inner-image path, rather than necessarily repeating the browser's complete outer-package handling. |
| Local RPC upgrade wrapper | `rpcsys.so` exposes `upgrade_test`, `upgrade_start` and `upgrade_clean` around `/tmp/firmware.bin`. | `sysupgrade`; `keep` true omits `-n`, while false/absent adds it. The saved socket/ACL configuration does not prove an externally reachable RPC endpoint. |
| Manual Linux flash maintenance | Installed `mtd`, `ubiformat`, `ubiupdatevol`, `nandwrite` and `flash_erase` provide low-level writes. | Explicit partitions/volumes selected by the operator. These are available maintenance tools, not another discovered autonomous update service. |
| U-Boot network recovery | `bn <server-ip>:<image-name> <target>` downloads and flashes; target `0`/`1` selects a bank, `b` bootloader, `e` environment, `r` RI, `w0`/`w1` Wi-Fi. | Bootloader-specific flash paths, separate from Linux's WebUI validator. Actual raw writes were not tested. |
| U-Boot manual flash commands | `nand` and `ubi` expose erase/write operations. | Explicit NAND/UBI targets. Availability of a command is not proof that any supplied image will boot. |

The startup rules need to be read together with their callers. `nuspd` has an inactive default PCD entry, but `cfgmgr` can explicitly start it and then start `obuspa` when TR-369 is enabled. The schema defaults that enable setting to false. Similarly, the commented batch-client line in an init script is not the only caller: `cfg_bootBatchUpgrade` can launch it separately. Stopping one agent does not close every delivery path.

`swug` can appear absent in one shell because `/usr/exe` is missing from its PATH. Its absolute pathname identifies the same program without changing the shell environment. Its commit, fail-count clearing and switch operations manage bank state; they do not all download or rewrite a firmware image. See [bank selection and rollback](../firmware-slot-rollback/README.md).

The retained `ca.upgrade` utility had no normal caller in an exact-string search. It remains a legacy-tool lead rather than a confirmed active route. The bundled Qualcomm `wlanfw-upgrade.sh` selects IPQ model strings and updates a Wi-Fi component; that does not establish another Cortina G6 rootfs upgrader. Application/container installation and configuration import are also separate from replacing the operating-system image.

No separate G6 button-triggered HTTP recovery server, automatic USB installer or OMCI firmware upgrader was positively identified in this inventory. That is an evidence boundary, not proof of absence, and especially not a conclusion about the ONTs' GPON management implementation. TFTP, USB and serial loading at U-Boot can place an image in RAM; `bootm` alone does not install it.

The [complete inventory](../../knowledgebases/firmware-upgrade-path.md#g6-firmware-and-rootfs-update-entry-point-inventory-2026-10-26), [evidence](../../knowledgebases/firmware-upgrade-entrypoints-evidence.json) and [static sources](resources/upgrade-entrypoints/README.md) retain exact functions, conditions and limits. The actual G6 HJL download contains rootfs and imginfo records, with used FIT/rootfs/Wi-Fi bytes matching the stock dump and no boot record. A package can target shared boot material when it contains a configured boot subimage; its absence in this download is not a general promise about OTA.

## Downloading and decrypting without upgrading

The [self-contained download tutorial](../../tutorials/download-firmware-without-installing/README.md) separates metadata, file transfer and offline inspection. The OTA API credential authorizes the availability POST; a signed CDN URL authorizes fetching the resulting file. Neither operation needs the firmware-decryption key. `key18` becomes necessary only when decoding an encrypted payload.

The tutorial includes the request client, a stock-API credential/key collector, its matching-runtime builder, a bounded `3RDP` extractor, a G6 inner-package inspector and a stock-library decryption helper. The decoder reproduces the examined independent 1024-byte crypto calls and verifies the result against the type-6 SHA-256. It does not load `libupgrade` or invoke a burn function. Its crypto round trips were tested under five saved original runtimes with synthetic data; configuration collection was mocked, and a genuine encrypted OTA image remains untested. The [OTA writeup](../ota-firmware-downloads/README.md) explains offer selection and release availability.

## Signing and encryption are separate paths

The examined builds report:

| Build               | SIGN | ENCRYPT | SIGNER |
|---------------------|------|---------|--------|
| Beacon 9 JJM.K44p01 | y    | y       | NCG    |
| G6 HJL.L91p01       | y    | n       | NCG    |

The plain firmware handler rejects an unsigned image when the running build
requires signing. The signature handler uses `CS_verifyDataSign`, a public CA
at `/root/rootca.pem`, and signer-attribute checks. Both ROMs have the same
Nokia DHBU root certificate. That certificate is not a signing private key.

The update log can report `image_signature_verfiy:[VIET:SIGNATURE_IMAGE]verfiy succeed!` and `verify_child_certificate: Selfsigned_verify success !`. These are verification results, not the signature bytes. The latter is the name of a vendor verification step; it does not show that an arbitrary certificate we create will be accepted. In the checked LJNI17 update logs, both successful checks were recorded but no recoverable signing block was found in the retained logs or inspected temporary files.

We can generate our own key pair and a PKCS#7 signature, but a signature is useful only if the receiving verifier trusts its key and accepts its signer attributes. The stock path references Nokia's CA and its signer policy. Using our own signing scheme would require a deliberate change to that trust policy; it would not recreate Nokia's original signature or establish that the untouched stock updater accepts it. This outer-package policy is separate from the bootloader's kernel/FIT verification.


There is a more interesting distinction in the encrypted handler. It asks for
runtime `key18`, decrypts the payload, checks a separate SHA-256 value and calls
the burn entry. It does not perform the plain handler's signature-seen check.
Configuration export's serial/key7_2 formula is not used here, and there is no
sl_num equivalent in this decryption path.

I tested that distinction under QEMU using the original image-dispatch code and
stock encryption library. The input was 19,600 bytes of synthetic nonbootable
data. The key lookup supplied a synthetic known key18, and the burn function
was replaced with a read-only comparison stub.

In both builds, an encrypted package with the matching hash reached that stub
without a signature entry or signature-verifier call. The decrypted bytes
matched the original. Missing key18, a wrong hash, raw input and unsigned plain
firmware were rejected. A signature entry whose verification returned failure
also stopped processing.

This is evidence of a userland validation-path exception. **It is not a tested
flash or boot bypass.** The stub was at the entry to swdl_burn_image_to_flash,
before version policy, inner-image checks, target selection and platform writes.
The signature API was intercepted to count calls and fail if called; no genuine
Nokia-signed image was used as a positive signature test.

The [second-G6 comparison](../comparing-other-g6-routers/README.md) checks the older validator with six synthetic cases and intercepted flash/command entry points. Its conditional encrypted handler behaves the same way, while its normal SIGN=y policy and common root CA remain. Both G6 factory captures lack EXT_KEY_FW; shared key17 does not provide that absent firmware-key input.

## Reading key18 from an already-rooted router

The [download tutorial](../../tutorials/download-firmware-without-installing/README.md#2-collect-the-profile-from-a-rooted-router) includes the source, builder and exact collection commands. Its capture records `key18_status`, `key18_bytes` and the complete `key18_hex`. The subsequent preparation step decodes the whole value into a private raw key file; a failed lookup or empty string cannot become a decryption key.

The older [key18-reading notes](read-key18.md) remain useful for the configuration-export helper and the G6 absence diagnostics. Configuration backup's serial/operator/mnemonic/key7_2 inputs must not be substituted for the firmware key. The decoder needs the original full string passed to the crypto API, not a truncated AES-sized prefix.

## What would happen after validation

The Qualcomm backend on Beacon 9 invokes the vendor sysupgrade path. It expects
a suitable FIT image, extracts imageInfo, checks hardware part-number metadata,
and maps the included sections to partitions. Boot-selection changes use the
boot-info interface, sb_flag and switch_partition.sh.

The G6 backend also invokes sysupgrade, but its Cortina platform script uses
imageTool and imginfo. Its normal rootfs target is the other rootfs bank relative
to active_part. Activation and commitment use the image_activate/image_commit
helpers and ca.sb. Images can contain other partition components as well.

On Beacon 9, the late boot script schedules `swug -c` after sixty seconds and
separately runs the executable `/configs/pre_app_boot.sh` hook. The examined G6
boot script runs the hook but has no equivalent enabled delayed commit command.
The [slot-rollback follow-up](../firmware-slot-rollback/README.md) now traces the stock swug -s all interface and cfgmgr auto-commit in both G6 builds. Twenty isolated native tests confirm both captured U-Boot selectors' activation, missing-commit fallback and retry behavior. A live downgrade and hardware recovery remain untested. The commented init-script command does not remove cfgmgr's separate automatic commit path.

Both inspected G6 platform_copy_config bodies format rootfs_data[1-active_part] when SAVE_CONFIG=1 (sysupgrade's default), without excluding cfg_partition. Both devices' saved cfg_partition is rootfs_data1. From active_part0, that is the same partition mounted at /configs; from active_part1 the formatter targets rootfs_data0. Archive-copy lines in that function are commented out. This is a reachable source-level persistence risk, not a measured live erasure. See the [startup-persistence context](../../knowledgebases/startup-persistence.md) and migration tutorial for the distinction between known-bank caller compatibility and upgrade survival. No live updater flag change, flash or bank switch was performed.

## The bootloader has its own upgrade target

The G6 platform script explicitly has an SSB write path. Both inspected HB_Config.json files configure these subimages:

```text
boot:gpt-nandinfo.img
rootfs:root.mubi
imginfo:image.info
```

platform_do_upgrade iterates that configured list. Its target mapping includes:

```sh
boot)       do_flash_mtd $tag $1 "ssb" ;;
part_table) do_flash_mtd $tag $1 "uboot-env" ;;
rootfs)     do_flash_mtd $tag $1 "rootfs$((1-$(get_boot_index)))" ;;
```

The boot tag therefore targets the partition named ssb, mtd0 in the captures, through imageTool. The part_table case exists in the script but is **not in either inspected build's configured SubImageInfo list**. Its presence alone does not establish that a normal upgrade rewrites uboot-env. Actual package contents, tag handling and the selected updater configuration must be checked; no real upgrade package was flashed in this investigation.

SSB contains the BL2/BL31/BL33 boot chain and certificates. BL33 is U-Boot. Both supplied SSBs contain two matching FIP payload copies inside the same shared partition. Those copies are not a separate U-Boot assigned to rootfs0 and another assigned to rootfs1. The captured A/B activation/rollback code changes Linux-bank selection; selecting the previous rootfs does not restore bytes overwritten in shared SSB.

This explains why bank rollback and bootloader rollback must be treated separately. The two G6 routers run identical current Linux builds but have different BL33 binaries, different console-policy paths and different certificate validity starts. That proves a Linux version label does not identify the installed bootloader. It does not reveal when either SSB was installed or prove that a particular historic OTA updated it. The common U-Boot banner is not sufficient to distinguish them; retain the [SSB component comparison](../comparing-other-g6-routers/README.md) and hashes.

For UART access, distinguish the saved data from the code that uses it. `console` is an environment entry in `uboot-env`. On the examined G6 the `en` verifier `EXT_BOOT_PWD` belongs to the `SECURITY` record in **extfs**, not RI. The Beacon 9 additionally has the previously traced RI fallback; that does not relocate the G6's populated verifier. The ordinary G6 platform upgrade script sets image-version entries and `sb_flag`; the inspected script contains no assignment of `console=0` and no `EXT_BOOT_PWD` setter. A rootfs-bank replacement alone therefore has no demonstrated reason to reset either value.

That is a scoped finding, not a guarantee about an unknown update. An accepted image containing `boot` can replace U-Boot in shared SSB. The new bootloader can honor `console` differently, use a different verifier path, or fail to load an older environment and fall back to defaults. Both compared G6 bootloaders omit `console` from their compiled default environments, so losing a valid saved environment can remove the owner's enabled setting without explicitly writing `console=0`. A reached `part_table` path would write `uboot-env`, although that tag is not in the inspected normal subimage list. New startup/migration code could separately reset stored security material. None of these possibilities proves the incoming ACS image does so: inspect the actual package and compare the saved state afterward. There is no defensible numerical likelihood before that image is available.

Password2 is another boundary: it remains a Linux-side verifier. The `sec_cli` overlay requires its files and startup caller in the new bank. In the current live preparation both routers report `active_part=0` and `cfg_partition=rootfs_data1`; that is exactly the combination implicated by the `platform_copy_config` risk above. UART recovery instructions and backups must therefore be available off-device even if the U-Boot setting and extfs verifier survive. No bootloader flashing or persistence patch was attempted here.

For preserving the incoming package, the [download tutorial](../../tutorials/download-firmware-without-installing/README.md#prepare-capture-before-an-acs-or-webui-upgrade) separates preparation from activation and covers HTTP CWMP URLs, HTTP multipart WebUI uploads and best-effort staging capture for HTTPS uploads. It delays the PC's first transfer by a minute and schedules an independent second copy ten minutes after that transfer starts. Keeping the browser's original upload file is still necessary for assured HTTPS upload preservation.

## An installer is an example of these boundaries

The original question was whether a modified stock image could install something such as AdGuard Home through the existing WebUI upgrade page. The answer from the examined G6 HomeOS 24.02 and 24.04 paths is that an unsigned modification to the ordinary plain image is rejected under `SIGN=y`, even though `ENCRYPT=n` makes that image readable. Keeping the stock kernel and drivers would not remove package validation, hardware/version checks, flash-layout requirements or boot verification.

The synthetic encrypted-handler result is a research lead, not a completed installer. It needed an injected key18, and the checked G6 24.04 runtime did not supply a nonempty one. The test stopped at a stub before platform validation, writing or boot. A genuine G6 `HJL.L91p01` delivery was subsequently obtained and its rootfs and Wi-Fi payloads compared with the stock dump; that supplies a reference package, not proof a modified one will be accepted. [OTA acquisition](../ota-firmware-downloads/README.md) Â· [key18 provenance](../security-keys/README.md#following-the-missing-firmware-key-input).

A configuration-based access bootstrap is a separate investigation with its own import and account-application limits; it is not a firmware upgrade. [Service-provisioning analysis](../service-provisioning-from-superadmin/README.md). A separate custom-rootfs AdGuard experiment reached a live RAM-only daemon and DNS checks on a development G6; it did not establish a reusable stock-WebUI firmware installer or a persistent installation. [AdGuard research record](../../knowledgebases/custom-rootfs-adguard.md).

## Recovery without another firmware write

The [UART recovery test](../uart-recovery-from-uboot/README.md) reached a root shell through the existing stock FIT and `init=/bin/sh`. It can recover a shell when a rootfs update removes the Password2 startup arrangement, provided the existing bootloader entry and compatible boot image remain available. No custom bootloader or rootfs rewrite was needed for the successful test.

The same investigation traced U-Boot's bn command. Unlike Linux platform_copy_config's opposite-running-bank formatter, bn target0/1 first erases rootfs_data with the **same target number**, then writes rootfs0/rootfs1. Thus bn image1 can erase /configs when cfg_partition=rootfs_data1. Its partition-write interface must not be confused with a one-file installer. No bn/NAND/UBI write was tested; see the [source-scoped evidence](../../knowledgebases/uart-recovery-from-uboot-evidence.json).

## The ONT is a separate upgrade target


The XS-2426X-A rootfs profiles advertise `SIGN=y` and `ENCRYPT=n`, and the ONT has its own SSB. A signed ONT package has yet to be inspected. The [availability queries](../ota-firmware-downloads/README.md#what-the-vodafone-ont-queries-established) returned no package for either tested version. The G6 validation and recovery results apply to the G6 builds studied.

## An accepted upgrade and an accepted boot are separate

The [secure-boot investigation](../secure-boot/README.md) traces a separate G6 early-stage certificate chain and required Linux FIT configuration key. Upload/package validation exceptions do not automatically disable these power-on checks or establish that a modified bootloader will run.
