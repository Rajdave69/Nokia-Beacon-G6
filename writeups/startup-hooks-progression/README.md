# Startup hooks across Nokia HomeOS firmware

How can a custom task start automatically on a stock Nokia router, and does the same method work across firmware versions? The captured firmware contains several **startup hooks**: places where Nokia's own startup code checks for a script in a particular location and runs it when its conditions are met.

A hook is a call site, not the custom script itself. The stock firmware supplies the instruction to look for a file; the file placed there supplies the action. On a privileged Linux startup path, that action inherits the caller's privileges. The examined paths run from privileged startup code and can therefore be used for root-level administration, although the cross-version comparison did not measure live process credentials on every build.

That is useful on these appliances because the examined G6's stock root filesystem is read-only, its ordinary writable root overlay is in RAM, and `/configs` is separately stored. A temporary change to a runtime program may vanish at reboot, while a script stored in `/configs` can recreate it. This is not a general-purpose desktop setup where one can assume a persistent cron configuration or service manager is available and configured in the usual way. A hook provides a vendor-supplied point of entry, provided you already have the access required to install a script there.

A stored file alone is not enough: the selected firmware must call it, the data must survive, and the action must remain compatible with the build and startup timing. The companion [persistence writeup](../persistent-overlays/README.md) follows those storage, bank-switch and recovery boundaries. This article follows the **callers themselves** and compares twelve recovered model/image profiles. The comparison is offline; it does not establish that every caller executed on a physical router.

## What happens when Linux starts?

After the bootloader starts Linux, the init system invokes startup scripts. Some scripts mount persistent storage or prepare Wi-Fi; others initialize platform services or run near the end of the init sequence. A hook lets one of these stock scripts call an additional file at a defined point in its own work.

The recovered images include these startup entries:

```text
S00startup          -> /etc/init.d/startup
S00wifi_fw_mount    -> /etc/init.d/wifi_fw_mount
S11platform         -> /etc/init.d/platform
S99commit_image     -> /etc/init.d/commit_image
```

The numbers give the init sequence, not a guarantee that all earlier work has finished. A service can continue initializing in the background, and a task can need an interface, mount or account that is not ready when its hook starts. The hooks discussed here run in Linux, after bootloader selection; they are separate from U-Boot commands and `init=/bin/sh` recovery.

## The kinds of hook in the captured firmware

| Type                  | Where the payload is stored                                            | Stock caller and behavior                                                                                               |
|-----------------------|------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------|
| Mount phase           | `/configs/mount_post_script.sh`                                        | `S00startup` calls a phase dispatcher after mounting persistent stores, before later reset, migration and overlay work. |
| Direct Wi-Fi hook     | `/configs/debug/replace_with_test.sh` or `/configs/debug/wifi_test.sh` | `S00wifi_fw_mount` checks and directly invokes the named executable near the end of its boot function.                  |
| App and driver phases | `/configs/app_post_script.sh` and `/configs/driver_post_script.sh`     | `S11platform` calls the phase dispatcher for app, then driver, in the same platform service.                            |
| Late hook             | `/configs/pre_app_boot.sh`                                             | `S99commit_image` checks the execute bit and starts the script through `sh` in the background.                          |

The mount hook comes before the direct Wi-Fi call in the compared init sequence. The app and driver calls are consecutive; their names do not establish that all applications or drivers are ready. `S99` is late in the sequence, but it is not a readiness barrier. Other configuration-based paths, such as the firewall's configured script includes, can also run code and should not be confused with these named vendor hooks.

### The direct Wi-Fi hook

In G6 HomeOS 24.04 `HJL.L91p01`, `wifi_fw_mount` checks whether `/configs/debug/replace_with_test.sh` exists and is executable, then calls it directly. Its invocation has no trailing `&`, so the immediate calling function waits for it to return. This does not prove that the outer init path blocks the entire boot. A long-running or failing task can still delay that caller; dependencies may not yet be ready.

The examined Beacon 9 HomeOS 25.03 `JJM.K44p01` script uses `/configs/debug/wifi_test.sh` instead. These are exact paths, not interchangeable names. A caller in the firmware is not evidence that an optional user script was installed or executed.

### The phase dispatcher

Where present, `/usr/exe/post_script.sh` selects the mount, app or driver payload and invokes `/sbin/saferun` on a copy under `/tmp`. It also reads `count` and `background` metadata. For example, `count=0` removes the stored script before its one attempt; counts 1–99 track attempts, not successful outcomes. `background=0` takes the asynchronous branch. Manual invocation can consume an attempt too.

Original-code tests on the examined G6 24.04 and Beacon 9 25.03 implementations rejected a plain shell script and accepted the tested checksum-wrapped form. Those tests did not establish live boot behavior, nor do identical shell wrappers prove identical native implementations across all products. The inspected validation is not a general sandbox. The [phase-hook tutorial](../../tutorials/use-stock-phase-hooks/README.md) explains the prepared format and its limitations; the [test resources](../persistent-overlays/resources/phase-hook-tests/README.md) retain the probes and evidence.

### The common late hook

All twelve captured profiles contain the following late call:

```sh
[ -x /configs/pre_app_boot.sh ] && sh /configs/pre_app_boot.sh &
```

The executable-bit check is required even though `sh` reads the file. The final `&` means the startup function does not wait for the conditional command to finish. The stock line does not provide a timeout, restart supervision or proof that a service became healthy. The [startup script system tutorial](../../tutorials/setup-startup-script-system/README.md) uses this one entry point to run separate tasks with its own logging and limits.


## What the captured versions show

The table is ordered by **build date**, rather than treating release-family labels as a single product's linear history. The oldest captured image belongs to R21.04 but was built in January 2022. “None” refers to the examined Wi-Fi mount script, not every possible execution mechanism. “Phase dispatcher” requires both the wrapper and its observed init callers. Every row has the late `/configs/pre_app_boot.sh` caller.

| Product    | Release | Numeric version / software | Build date | Direct Wi-Fi callback | Phase dispatcher | Commit timer in this script |
|------------|---------|----------------------------|------------|-----------------------|------------------|-----------------------------|
| XS-2426G-B | R21.04  | 1.2104.612 / JJI.L12p01    | 2022-01-16 | None                  | Absent           | 30s image_commit.sh         |
| XS-2426G-B | R23.03  | 1.2303.402 / IJK.K02p03    | 2023-09-27 | None                  | Absent           | Commented out               |
| Beacon G6  | R24.02  | 1.2402.303 / IJL.J03p01    | 2024-07-02 | None                  | Absent           | Commented out               |
| XS-2426G-B | R23.03  | 1.2303.544 / JJK.K44p03    | 2024-07-02 | None                  | Absent           | Commented out               |
| XS-2426X-A | R24.03  | 1.2403.524 / JJL.K24p02    | 2024-11-15 | None                  | Present          | Commented out               |
| Beacon G6  | R24.04  | 1.2404.491 / HJL.L91p01    | 2024-12-27 | replace_with_test.sh  | Present          | Commented out               |
| Beacon 10  | R24.03  | 1.2403.567 / JJL.K67p02    | 2025-02-25 | None                  | Present          | 60s swug -c                 |
| XS-2426X-A | R24.03  | 1.2403.567 / JJL.K67p02    | 2025-02-25 | replace_with_test.sh  | Present          | Commented out               |
| Beacon 10  | R24.03  | 1.2403.650 / KJL.K50p01    | 2025-09-04 | None                  | Present          | 60s swug -c                 |
| XS-2426X-A | R24.03  | 1.2403.650 / KJL.K50p01    | 2025-09-04 | replace_with_test.sh  | Present          | Commented out               |
| Beacon 9   | R25.03  | 1.2503.544 / JJM.K44p01    | 2025-11-13 | wifi_test.sh          | Present          | 60s swug -c                 |
| Beacon G6  | R26.01  | 1.2601.517 / LJN.I17p05    | 2026-08-14 | replace_with_test.sh  | Present          | Commented out               |

The source images, full image IDs, hashes, init links and line-numbered witnesses are available in [comparison.json](resources/comparison.json) and the [retained stock scripts](resources/README.md). Dates tell us the order of these samples, not the date a change first entered Nokia's source tree.

## How the hooks progressed in the available builds

### The late hook predates the other observed mechanisms

The oldest recovered XS-2426G-B image, HomeOS R21.04 `JJI.L12p01`, already contains `pre_app_boot.sh`; it remains present in every later profile in this collection. We have no earlier image to date its introduction. Its consistent pathname makes it useful for comparing installations, but does not guarantee that a future build calls it or retains the same backing storage.

The `commit_image` script also changed its image-commit behavior independently of the hook. The R21.04 sample backgrounds a 30-second `image_commit.sh` timer, while the examined R23.03 scripts comment it out. Beacon 9 25.03 and Beacon 10 24.03 schedule `swug -c` after 60 seconds. Their late hook is a separate background command; it does not wait for the timer. A command in the file is not proof of successful commitment, and other commit paths exist. See [firmware slots and rollback](../firmware-slot-rollback/README.md).

### The phase dispatcher appears in later samples

The three recovered XS-2426G-B R21.04/R23.03 images and G6 24.02 `IJL.J03p01` lack both the dispatcher and these phase calls. The earliest captured example by build date is the XS-2426X-A 24.03 `JJL.K24p02`, built in November 2024. It is present in the later captured XS-2426X-A builds, G6 24.04 and 26.01, Beacon 10 24.03, and Beacon 9 25.03.

All eight retained copies of the dispatcher shell script are byte-identical. That establishes a shared wrapper in these samples, not when it was introduced in every product or whether the native `saferun` behavior was tested on all eight.

### The direct Wi-Fi hook follows product-specific paths

Within the **Beacon G6**, HomeOS 24.02 `IJL.J03p01` has no `replace_with_test.sh` or `wifi_test.sh` caller in the examined Wi-Fi startup path. HomeOS 24.04 `HJL.L91p01` has `replace_with_test.sh`, and the captured 26.01 `LJN.I17p05` retains it. This bounds an observed change between the two captured G6 builds; it does not identify the first release that added it.

The **XS-2426X-A** gives a second same-product comparison within HomeOS 24.03: `JJL.K24p02` lacks the direct call, while `JJL.K67p02` and `KJL.K50p01` contain `replace_with_test.sh`. The ONT's phase dispatcher is already present in K24, before that observed direct hook. The examined XS-2426G-B R21.04 and R23.03 images also have no direct callback in their Wi-Fi mount scripts.

The captured **Beacon 9** HomeOS 25.03 build uses `wifi_test.sh`. We lack an older Beacon 9 image, so we cannot establish a rename within that product. Both examined **Beacon 10** HomeOS 24.03 builds lack either direct callback, even though their K67/K50 software labels and build dates match the XS-2426X-A samples that contain `replace_with_test.sh`.

The G6 and ONT observations include BOQA and VDQA device contexts, but the current comparison does not isolate operator configuration as the cause of a caller's presence. Model, build and operator can vary together. Establishing an operator-specific rule would require otherwise comparable stock images or source/build evidence that isolates that variable. No same-product removal of a previously observed direct hook is established here.

## Checking a build and choosing a hook

On an examined device, the following read-only checks help locate these call sites; a missing path or match is a result to investigate, not proof about every possible hook:

```sh
cat /etc/buildinfo
ls -l /etc/rc.d/S* 2>/dev/null | grep -E 'startup|wifi_fw_mount|platform|commit_image'
grep -n -B 4 -A 10 -E 'replace_with_test.sh|wifi_test.sh' /rom/etc/init.d/wifi_fw_mount 2>/dev/null
grep -n -B 4 -A 8 'pre_app_boot.sh' /rom/etc/init.d/commit_image 2>/dev/null
grep -n 'post_script.sh' /rom/etc/init.d/startup /rom/etc/init.d/platform 2>/dev/null
```

For an ordinary service that can start later, the common late hook avoids the product-specific Wi-Fi filenames and phase wrapper, but its asynchronous timing still needs verification. An earlier hook is useful when the task specifically requires that stage. Inspect the **bank that will boot**, not just the current runtime filesystem, and verify execution and the intended result after reboot. A startup log or listening process is stronger evidence than a filename alone; neither proves survival across reset or upgrade.

The offline scan covered the selected firmware roots and named paths documented in the [evidence record](resources/README.md). Arbitrarily constructed paths and unexamined native control flow remain possible. For what persists, what a bank switch changes, and how to preserve a recovery route, continue with [persistence and runtime overlays](../persistent-overlays/README.md).
