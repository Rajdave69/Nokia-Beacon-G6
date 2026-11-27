# Setting your own UART root shell

## Introduction

When you boot into Linux, the Nokia Beacon G6 does not directly present a conventional root shell 
on UART. Instead, the serial session lands in a restricted Quagga/vytsh command line:

```
Cortina#
```

It includes basic commands like ping, traceroute, etc. To access true root shell, you have to 
run the command `shell`. After doing so, vytsh launches Nokia's `sec_cli` utility, which asks for 
a second credential called `Password2`

On the firmware analyzed for this project, Password2 is not a normal stored password, and neither is 
it a verifier (like the password used to access U-boot). It is an ECC signature token tied to the
router's `keysrc1` value, which is the 8-character G984 serial on the examined unit.


The stock path is:
```text
Cortina# shell
        |
        v
sec_cli startshell <parent-name>
        |
        v
read /tmp/secKeySrc.conf -> keysrc1
        |
        v
Password2 token
        |
        v
SE_verifyEccSignStr(
    message = keysrc1,
    token   = Password2,
    pubkey  = /usr/etc/ecc_pub.pem
)
        |
        +---- valid ----> /bin/sh
        |
        +---- invalid --> failure
```


The stock public key uses the binary-field curve `sect131r2` and the verification path hashes the 
message with SHA-256. The token is transported as Base64.


The firmware contains the public key but the corresponding Nokia private signing key was not found. The following alternatives change the runtime login path on your own device. Choose **one** method; do not install multiple tasks that modify the same authentication path without reviewing their interaction.

### What you will do

Choose a method, test its runtime change through an independent shell, then use its startup task and verify a new UART session after reboot.

### What you need

- An [enabled UART console](../enable-uart-console/README.MD), an existing privileged shell, and an independent recovery route.
- The [startup script system](../setup-startup-script-system/README.md) and a way to transfer the chosen method's files.
- Additional method-specific tools and files listed in its guide.

---

## Choose a method

| Method | What changes | Authentication | Guide |
| --- | --- | --- | --- |
| 1. Direct shell | Mounts a shell over the runtime `vtysh` path | No Password2; affects other users of the same path | [Direct shell](direct-shell/README.md) |
| 2. Plaintext Password2 | Replaces the runtime `sec_cli` entry with a helper | Chosen password | [Password overlay](password-overlay/README.md) |
| 3. ECC token | Replaces the runtime verification key | Signed token using your private key | [ECC token](ecc-token/README.md) |

Method 1 is a proposed, untested approach; the actual console launcher, target path, privileges and timing must be verified on the device. All methods can affect more than the UART session. The examined G6 HomeOS 24.02 and 24.04 images contain the common late caller, but dispatcher and older-bank login behavior remain subject to the tests described in the individual guides.

---

### Recovering when the Password2 overlay is missing

The [U-Boot UART recovery tutorial](../recover-uart-root-shell-from-uboot/README.md) now provides a live-tested alternative for the supplied rootfs0/current-kernel setup. It boots the existing stock FIT with init=/bin/sh, producing UID0/PID1 before Nokia's CLI starts. It requires the existing console/en entry, but does not require the Password2 helper, password file or startup hook to survive. Use that shell to inspect and restore the persistent arrangement for a subsequent normal boot. The partition-map setup in that tutorial is mandatory; do not use the crashing unset-state mtdparts listing. Older-bank boot and actual file restoration remain separately untested.

---

### Persistence across firmware banks and upgrades

**These methods do not patch the stock rootfs.** The custom public key (Method 3) or helper and password file (Method 2) live under persistent `/configs`; the copy at `/usr/etc/ecc_pub.pem` or the runtime `sec_cli` path lives in the RAM overlay and must be reinstalled after every reboot. A retained file does not prove its startup hook executed. The separate UART `console` and U-Boot `en` changes live outside the Linux banks, but are unrelated to the runtime Password2 replacement.

The startup system uses the common late `/configs/pre_app_boot.sh` caller found in both examined G6 24.02 and 24.04 builds. Its separate task files avoid editing one shared payload, but neither its cross-bank behavior nor the older-bank login has been live-tested. For Method 2, also check helper and stock-binary compatibility before assuming it works on another firmware.

`/configs` can be erased by upgrade or factory reset. On the captured devices `cfg_partition` selects `rootfs_data1`, and the known Linux updater can format that partition when upgrading from bank0. Loss of the stored payload, its caller, or the expected `sec_cli` entry point prevents automatic restoration. Keep an independent access path and off-router backups. The [U-Boot recovery tutorial](../recover-uart-root-shell-from-uboot/README.md) may provide a temporary root entry when Password2 is unavailable, but has its own documented compatibility limits.
