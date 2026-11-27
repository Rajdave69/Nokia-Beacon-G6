# Method 2: Set a plaintext Password2

## Introduction

Replace the runtime `sec_cli` entry with a helper that checks a chosen password and delegates other commands to stock `secmulti`. This is an alternative to the other methods. See the [main tutorial](../README.MD) for prerequisites and recovery.

## Steps

### Why this method exists

The normal Password2 system is designed around a support-token model:

```text
private signing key -> token -> public-key verification on router
```

For a development router, generating a new ECDSA token whenever `keysrc1` changes 
can be unnecessary overhead.

The supplied `/sec_cli_password2_overlay` changes only the `startshell` behavior.

It does this:

```text
sec_cli startshell ...
        |
        v
read /configs/debug/uart-root-shell/password2.txt
        |
        v
Password2:
        |
        +-- matches --> exec /bin/sh as "-sh"
        |
        +-- mismatch -> Password2 invalid!
```

For every other invocation, it delegates unchanged to `/sbin/secmulti`.

This is important because the stock `sec_cli` is part of a multicall security utility 
and has commands other than `startshell`.

### 1. Choose your plaintext Password2

On the router:

```shell
mkdir -p /configs/debug/uart-root-shell
chmod 700 /configs/debug/uart-root-shell

printf '%s\n' 'MyDevelopmentPassword' > /configs/debug/uart-root-shell/password2.txt

chmod 600 /configs/debug/uart-root-shell/password2.txt
sync
```

Use whatever development password you want.

The supplied binary reads `/configs/debug/uart-root-shell/password2.txt` directly.
No compatibility link is required. Updating the first line changes the password
without rebuilding the helper.

### 2. Copy the overlay binary to the router

Transfer the included `sec_cli_password2_overlay` directly to
`/configs/debug/uart-root-shell/sec_cli_password2_overlay`, using your available transfer method.
Step 1 already created the destination directory.

The included binary is a static AArch64 executable and does not require a glibc
or musl loader. Its [C source](resources/sec_cli_password2_overlay.c) and
[build script](resources/build-overlay.sh) are included. To rebuild on Linux/WSL with
`aarch64-linux-gnu-gcc` installed, run `sh resources/build-overlay.sh` from this method directory.

When upgrading an existing installation, replace both the persistent helper and
its runtime copy as described below. An older runtime copy continues to use the
old password-file path until it is replaced or the startup task runs again.


Then, run

```shell
chmod 700 /configs/debug/uart-root-shell/sec_cli_password2_overlay

ls -la /configs/debug/uart-root-shell/sec_cli_password2_overlay
```


### 3. Find the live `sec_cli` path

Run:

```shell
SEC_CLI="$(command -v sec_cli)"

printf 'sec_cli=%s\n' "$SEC_CLI"
ls -l "$SEC_CLI"
readlink -f "$SEC_CLI"
```

On the analyzed firmware `sec_cli` resolves into the Nokia security multicall arrangement.

> [!caution]
> Do not overwrite `/sbin/secmulti`. The overlay intentionally delegates other security commands 
to that stock binary.

### 4. Save a diagnostic copy of the stock binary

```shell
cp -L "$SEC_CLI" /configs/debug/uart-root-shell/sec_cli.stock.bin
chmod 600 /configs/debug/uart-root-shell/sec_cli.stock.bin
sync
```

This is not strictly required because the stock squashfs remains intact, but it is useful during 
development.

### 5. Install the overlay temporarily

Because `SEC_CLI` may be a symlink, remove the runtime pathname first:

```shell
rm -f "$SEC_CLI"

cp /configs/debug/uart-root-shell/sec_cli_password2_overlay "$SEC_CLI"

chmod 755 "$SEC_CLI"
```

Confirm:

```shell
ls -l "$SEC_CLI"
sha256sum "$SEC_CLI" /configs/debug/uart-root-shell/sec_cli_password2_overlay
```

### 6. Check delegation

A non-`startshell` command should still be handled by `/sbin/secmulti`.

For example:

```shell
sec_cli eccpwd 2>&1 | head
```

You should receive the stock `eccpwd` usage/error behavior rather than an error from the overlay.

### 7. Test Password2

If you already have UART, directly test it in the Quagga shell:

```text
Cortina# shell
Password2:
```

Else, if you have only SSH/Telnet access, you can call vtysh manually:

```shell
sec_cli startshell vtysh
```

Enter the exact line stored in `/configs/debug/uart-root-shell/password2.txt`, you should enter `/bin/sh`.

### 8. Make the overlay persistent

The helper is already stored in `/configs/debug/uart-root-shell`. Set up the
[startup script system](../../setup-startup-script-system/README.md), then transfer the included
[10-password2-overlay.sh](10-password2-overlay.sh) directly to
`/configs/debug/startup-scripts/10-password2-overlay.sh` on the router. Check that the destination
is unused before transferring it; do not overwrite an existing task.

The script restores the overlay at the runtime `sec_cli` path each time the dispatcher runs it.
Inspect the transferred file and check its syntax:

```shell
cat /configs/debug/startup-scripts/10-password2-overlay.sh
sh -n /configs/debug/startup-scripts/10-password2-overlay.sh
chmod 700 /configs/debug/startup-scripts/10-password2-overlay.sh
sync
```

The dispatcher runs readable `.sh` files with `sh`, so the execute bit is not required for startup.

Keep an independent access route, then reboot to test the actual stock caller and dispatcher:

```shell
sync
reboot
```

After reboot:

```shell
SEC_CLI="$(command -v sec_cli)"

sha256sum \
    "$SEC_CLI" \
    /configs/debug/uart-root-shell/sec_cli_password2_overlay
```

The hashes should match.

---

### What is persistent in the binary-overlay method?

There are two copies of the helper with different lifetimes:

| File or change                                                                         | Lifetime                                                        |
|----------------------------------------------------------------------------------------|-----------------------------------------------------------------|
| `/configs/debug/uart-root-shell/sec_cli_password2_overlay`                                             | Stored helper on persistent data, while that volume is retained |
| `/configs/debug/uart-root-shell/password2.txt`                                                         | Stored password on the same persistent data                     |
| `/configs/pre_app_boot.sh` and `startup-scripts/10-password2-overlay.sh`                | Dispatcher and task that reinstall the runtime helper           |
| The replacement at the path returned by `command -v sec_cli`                           | RAM-overlay change; recreated by the script on each boot        |

The stock rootfs and `/sbin/secmulti` are not permanently patched by this method. Until the script has reapplied the helper after boot, the normal sec_cli path uses Nokia's stock Password2 verifier. This is Linux-side authentication, separate from U-Boot's en password.

The examined G6 24.02 and 24.04 builds contain the common late caller, but the new dispatcher and older-bank login remain untested on hardware. If the data volume is erased, the caller is removed, or the CLI no longer invokes the replaced path, this arrangement will not provide entry.


---

### Changing the overlay Password2 later

Simply replace the file:

```shell
printf '%s\n' 'AnotherDevelopmentPassword' \
    > /configs/debug/uart-root-shell/password2.txt

chmod 600 /configs/debug/uart-root-shell/password2.txt
sync
```

The next `Cortina# shell` attempt will use the new value.

No binary rebuild is required.

---

### Removing the overlay method

Rename the overlay task so it no longer ends in `.sh`, then remove the persistent development copy and password:

```sh
mv /configs/debug/startup-scripts/10-password2-overlay.sh /configs/debug/startup-scripts/10-password2-overlay.disabled
rm -f /configs/debug/uart-root-shell/sec_cli_password2_overlay
rm -f /configs/debug/uart-root-shell/password2.txt
sync
reboot
```

Leave the shared dispatcher and other tasks in place.

After reboot the stock `/usr/bin/sec_cli` path comes from the read-only firmware again.

---

