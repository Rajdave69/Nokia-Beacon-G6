# Getting to know the Nokia Beacon 10

The captured Beacon 10, B10-A, is a Qualcomm IPQ9574 router with tri-band wireless and eMMC storage. It provides a useful hardware comparison with the IPQ5332 Beacon 9 and a software comparison with the Cortina ONTs running the same HomeOS 24.03 maintenance releases. The owner reports no changes before dumping it. Factory records identify NKBU and country `qa`; VDQA was an initial hypothesis, not the recorded factory profile.

The evidence consists of the complete eMMC user-area dump, both boot-area files, 34 partition files, saved shell metadata and original board descriptions extracted from the kernel images. The owner also supplied CPU0 frequency readings. A live memory/model snapshot, board photograph and chip-marking inspection remain unavailable. [Firmware comparison](../beacon10-24-03-comparison/README.md).

## Platform and resources

| Component | What the evidence establishes |
| --- | --- |
| Platform | Qualcomm IPQ9574, AP-AL02 board family |
| Board variant | RI part `3TN00201ABAA` matches the FIT's C2 alias `fdt@3TN00201AB` |
| CPU | Four packaged `arm,cortex-a73` CPU nodes, PSCI startup |
| CPU0 frequency interface | Owner reports a 936 MHz minimum, 2.208 GHz maximum and a sampled current frequency of 1.104 GHz |
| Packaged clock declarations | Speed-bin-dependent OPPs; live sustained clock and performance have not been measured |
| Packaged RAM | 1 GiB starting at `0x40000000` in both C1 and C2 trees |
| Linux usable RAM | Not measured in the supplied metadata |
| Storage | `S40004` eMMC; 1,954,545,664-byte captured user area and two 4 MiB boot areas |
| Kernel | Linux 5.4.164, built 2024-11-26; both banks contain the same compressed kernel payload |
| Package architecture | `aarch64_cortex-a73_neon-vfpv4`, target `ipq95xx/generic`, musl |
| Firmware | Alternate JJL.K67p02 and running KJL.K50p01, both HomeOS 24.03.01 |

The OPP table contains hardware masks for the individual frequencies; its 1.608 GHz entry even has a zero supported-hardware mask. The owner's `cpuinfo_min_freq=936000`, `cpuinfo_max_freq=2208000` and `scaling_cur_freq=1104000` are in kHz. They confirm the reported CPU0 range and one sample; they do not measure sustained frequency or every core. Likewise, declared memory is distinct from installed chip capacity, bootloader-adjusted memory and the amount available to Linux.

## Wireless and Ethernet

Nokia specifies this model as Wi-Fi 6E across 2.4, 5 and 6 GHz, with 2x2, 4x4 and 4x4 radio configurations and 160 MHz support. The published Ethernet inventory is one 10GbE WAN, one 2.5GbE LAN and two 1GbE LAN ports. These are product specifications, not negotiated-link or throughput measurements of B10-A. [Nokia product specifications](https://www.nokia.com/broadband-access/in-home-connectivity/home-wi-fi/wi-fi-beacon-10/).

The board tree contains the IPQ95xx switch/PPE resource and MDIO PHY entries. It also reserves two QCN9000-family PCIe memory regions. Those declarations support the platform inventory, but do not identify the physical radio chip markings or map every logical switch port to an exposed connector.

The software includes Qualcomm NSS datapath, ECM/SFE, PPE bridge/VLAN management and the proprietary Wi-Fi stack. It is a different datapath from the G6's Cortina implementation. The G6's WAN-role-bit failure and module prototype cannot be copied onto it without a separate investigation.

## Board descriptions and low-level resources

Each HLOS partition is ELF-wrapped and contains a FIT at offset `0x2000`. The FIT includes C1 and C2 descriptions, each under a board-family name and a Nokia part-number alias. The C2 blob is 83,953 bytes; its repeated aliases have identical data. C1 is 83,241 bytes. The kernel and all four tree payloads match across the banks even though the complete HLOS files differ.

| Resource | C2 packaged declaration |
| --- | --- |
| MDIO | `0x00090000` |
| Switch/PPE | `0x3a000000`, span `0x01000000` |
| eMMC controller | `0x07804000`, with command-queue registers at `0x07805000` |
| eMMC bus | Eight-bit, non-removable platform device; 96 MHz maximum-frequency property |
| Console alias | `serial0` points to `/soc/serial@78b1000` |
| Second serial alias | `/soc/serial@78b3000` |
| Switch role masks | CPU `0x01`, inner `0x80`, LAN `0x3e`, WAN `0x40` |

The logical port masks do not count enclosure connectors. Their SDK interpretation, PHY wiring and link-mode selection require separate source or cable-movement checks. The clock/bus properties also do not report the live negotiated eMMC mode.

## Reserved memory

The tree reserves DRAM for TrustZone applications, boot stages, shared memory, wireless firmware, calibration, PCIe radios, DMA pools and crash collection. Examples include the 43 MiB `wcnss` region and two 53 MiB QCN9000 PCIe regions. Other reservations include two 9 MiB DMA pools and a 2 MiB ramoops area. These help explain why future MemTotal readings should be below the packaged 1 GiB declaration.

Some reserved resources, such as RPM message RAM, sit outside the declared DRAM range. Do not sum every reserved node and subtract it blindly, or treat all reservations as dynamically reclaimable memory. The knowledgebase retains the exact register cells and clock masks.

## Flash organization and boot stages

The GPT has 34 named partitions. Early stages include SBL1, QSEE, DEVCFG, APDP, TME, RPM and CDT; APPSBL holds U-Boot. Most have paired copies. Both APPSBL images are identical and contain `U-Boot 2016.01 (Apr 18 2025 - 15:32:52 +0800)`. This differs from the G6's U-Boot 2020.04 lineage and should not be ranked by the Linux or HomeOS version.

Two 10 MiB HLOS partitions accompany two 128 MiB rootfs partitions and two 5 MiB Wi-Fi firmware partitions. RI is 1 MiB, EXTFS 6 MiB, log/cfg/cfg_1 are 64 MiB each, and opt is 512 MiB. The remaining user-area capacity is not all allocated to these filesystems. The [partition evidence](../beacon10-24-03-comparison/resources/comparison.json) lists every label and size.

Both 256 KiB environment copies pass their CRC check and contain `bootcmd=bootipq`, `bootdelay=2` and `secboot=2`. That environment value is not a fuse-state measurement. The existence of signed early-stage containers likewise does not establish which authentication policy this chip enforces.

The capture's primary GPT validates, but its expected backup-header sector is zero-filled. The individual partition files match the full image. No repair or raw device write was attempted; a read-only live tail check would distinguish the device's state from a capture issue.

## Useful limits for further work

The embedded kernel config is recoverable. It includes the BPF syscall, traffic-control actions, FQ-CoDel and modular CAKE, but not Kprobes, BPF JIT, tc-BPF classification/actions or bridge VLAN filtering. These are better starting facts for a build than inferring capabilities from a kernel version string.

A live model/memory snapshot would confirm board selection and usable RAM; CPU0 frequency values have been supplied separately. Physical port mapping, regulatory/radio capabilities, acceleration behavior, secure-boot enforcement and UART input gating remain separate tests. There is no measured claim here of 10Gb/s routing or CAKE shaping through the accelerated datapath.
