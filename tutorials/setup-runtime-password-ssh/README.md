# Set up password-protected SSH

## Introduction

SSH provides an encrypted remote shell, so you can administer the router from a computer without sending shell traffic as plaintext over the network. This tutorial starts a separate instance of the stock Dropbear SSH server and gives an existing Linux account a password for that running system.

The password in this guide belongs to a **Linux account**. It is separate from the WebUI password and the UART `Password2` prompt. The startup task creates RAM copies of passwd, shadow and the allowed-shells list. It changes only the selected account's password hash and login shell, ensures that shell is allowed, and bind-mounts those copies over the resolved runtime files. Stock firmware and factory account templates remain unchanged. Other services that authenticate the same account against that file may also accept the temporary password.

The password hash, host key and listener settings are stored under `/configs/debug/password-ssh`. The live password database and server state are under `/tmp/password-ssh`. A reboot removes the temporary mount and process; the [startup script system](../setup-startup-script-system/README.md) attempts to recreate them.

These instructions build on stock Beacon G6 research and live Beacon 10 testing. Runtime account overlays, the separate server and main-LAN firewall rule have been tested. The task also supervises its own server because the stock Dropbear init script can terminate all processes named dropbear during a restart. A controlled reboot verified automatic startup with superadmin using /bin/sh, recovery from a later boot-time server termination, and successful SSH banners through 123 seconds of uptime. Password authentication still requires testing with your chosen password.

### What you will do

You will identify a suitable account and available listener, create a private host key and password hash, install the startup task, and test a correct and an incorrect password. Finally, you will reboot and verify that the service returns, with a way to stop it and restore the original password database.

### What you need

- A privileged shell on the router and a separate working recovery route.
- The [startup script system](../setup-startup-script-system/README.md), with existing hooks reviewed.
- The included [30-password-ssh.sh](30-password-ssh.sh), stock Dropbear and `dropbearkey`.
- A trusted computer with an SSH client, OpenSSL and a way to transfer files.
- The router's LAN address and an unused TCP port. The examples use `192.168.18.1` and `2222`; substitute your own values.

> [!caution]
> This changes the runtime password and shell seen by services using the selected Linux account. Bind SSH to a trusted LAN address, keep the password hash and host key private, and do not expose the listener to untrusted networks.

---

## Steps

### 1. Inspect the account and SSH prerequisites

Run the following from the existing privileged shell:

```sh
awk -F: '$3 == 0 {print $1, $3, $6, $7}' /etc/passwd
command -v dropbear dropbearkey
/usr/sbin/dropbear -h 2>&1
readlink -f /etc/shadow
cat /etc/shells
mount
netstat -lntp
```

Choose an existing account with UID 0. The login-shell setting selects its desired runtime shell: /bin/sh for a full root shell, or /usr/bin/vtysh to retain the restricted CLI. The task applies that selection to its RAM passwd copy on every boot; it does not wait for the stock account to acquire that shell. Other accounts' passwd entries and password hashes are preserved. The supplied task expects `/usr/sbin/dropbear` and `/usr/bin/dropbearkey`. Check the paths on your build and adjust the task if necessary. Confirm that Dropbear supports `-F`, `-E`, `-j`, `-k`, `-p`, `-r` and `-P`.

The task accepts a regular RAM-backed `/etc/shadow`, or the examined Beacon 10 symlink resolving exactly to `/tmp/shadow`. It bind-mounts over the resolved regular file and records the target in `/tmp/password-ssh/shadow.target`. Other backing paths and existing mounts at either the alias or target are refused. Confirm the backing storage before running it. Also choose an unused LAN address and port; do not replace an existing SSH listener.

### 2. Create the private SSH settings

On the router, replace the example account and address with those you checked above:

```sh
umask 077
mkdir -p /configs/debug/password-ssh
chmod 700 /configs/debug/password-ssh

printf '%s\n' 'superadmin' > /configs/debug/password-ssh/account
printf '%s\n' '/bin/sh' > /configs/debug/password-ssh/login-shell
printf '%s\n' '192.168.18.1:2222' > /configs/debug/password-ssh/listen
printf '%s\n' '192.168.18.0/24' > /configs/debug/password-ssh/lan-subnet
chmod 600 /configs/debug/password-ssh/account /configs/debug/password-ssh/login-shell /configs/debug/password-ssh/listen /configs/debug/password-ssh/lan-subnet

/usr/bin/dropbearkey -t rsa -s 2048 -f /configs/debug/password-ssh/host_key
chmod 600 /configs/debug/password-ssh/host_key
```


The login-shell file selects the desired runtime shell. The task changes that account's shell in the RAM passwd copy and adds it to the RAM allowed-shells copy if absent. Confirm the selected executable exists. For the default /bin/sh account, omit login-shell or explicitly set it to /bin/sh. Missing lan-subnet aborts startup before installing the password overlay.

To use superadmin with a full root shell instead, keep the same account and write /bin/sh to /configs/debug/password-ssh/login-shell before starting the task. Do not edit the live passwd file manually: a stock boot recreates it.

Port 2222 lets you test alongside an existing SSH service. Use port 22 only after confirming that the selected LAN address and port are free. Do not bind to a wildcard or WAN address. The host key gives this instance its identity; save its fingerprint for the client check below.

### 3. Create the password hash

On a trusted computer, run:

```sh
openssl passwd -5
```

Enter the new password at the interactive prompt. Transfer the resulting single `$5$...` line to `/configs/debug/password-ssh/password.hash` on the router, then restrict access:

```sh
chmod 600 /configs/debug/password-ssh/password.hash
```

Keep the plaintext password out of commands and logs. SHA-256 crypt matches the examined stock shadow format, but an actual login is needed to establish compatibility with your build. The task checks the hash format before constructing the temporary shadow file; do not run `passwd` as part of this procedure.

### 4. Install and start the task

Transfer [30-password-ssh.sh](30-password-ssh.sh) to `/configs/debug/startup-scripts/30-password-ssh.sh`, preserving LF line endings. Check that the destination is unused and review the script, including its executable paths, before running it:

```sh
cat /configs/debug/startup-scripts/30-password-ssh.sh
sh -n /configs/debug/startup-scripts/30-password-ssh.sh
sh /configs/debug/startup-scripts/30-password-ssh.sh
cat /tmp/password-ssh/server.log
netstat -lntp
```

The task waits up to 30 seconds for the runtime shadow file, selected UID-0 account and shadow entry, and configured LAN address. The selected account need not already have the desired shell: the task applies login-shell to its RAM passwd copy. The stock configuration manager can still be preparing these after the late hook starts. Missing prerequisites are logged without password hashes. The task refuses an existing `/tmp/password-ssh` directory rather than overwriting it. If you need to retry, first stop the managed server and unmount its shadow overlay as described below; then move the old runtime directory to an unused name under `/tmp`. A successful launch only means the process stayed alive briefly—it does not prove authentication works.

The task automatically installs a narrowly scoped IPv4 INPUT allow after the listener starts: main bridge br-lan, configured main subnet, configured listener address, TCP and the port from the listen file (2222 in the example). It checks for the rule first to avoid duplicates. The address must be assigned to br-lan; wildcard and WAN-only bindings are refused. The detached supervisor rechecks this exact rule every five seconds and recreates it after a firewall reload. It also restarts only this managed listener if the stock service terminates it. It validates its private PID-file argument and executable before treating a process as its own; it refuses to start another process if the configured endpoint is occupied.

Set lan-subnet to your actual main LAN subnet. For the current 192.168.8.x network, use listen=192.168.8.1:2222 and lan-subnet=192.168.8.0/24. Guest separation assumes guests cannot spoof main-subnet source addresses. IPv6 SSH access is not configured by this task.

For removal, use the exact rule arguments you configured. Example:

```sh
iptables -D INPUT -i br-lan -s 192.168.18.0/24 -d 192.168.18.1 -p tcp --dport 2222 -j ACCEPT
```

### 5. Verify SSH from the computer

First obtain the server fingerprint on the router and compare it to the fingerprint offered by your SSH client:

```sh
dropbearkey -y -f /configs/debug/password-ssh/host_key
```

Then connect from the trusted computer, substituting your account and LAN address:

```sh
ssh -p 2222 -o PubkeyAuthentication=no -o PreferredAuthentications=password ONTUSER@192.168.18.1
```

For the superadmin example, connect with `ssh -p 2222 superadmin@192.168.8.1`. Enter the password corresponding to password.hash. A successful login should enter the account's existing vtysh CLI; use its help commands rather than assuming Linux commands such as id are available. For an account whose shell is /bin/sh, run `id` to check its identity. In a separate connection, confirm that an incorrect password is rejected. Keep the original shell available while testing. If connection or authentication fails, check the listener and server log, the firewall rule, account selection, hash format and the bind mount at the target recorded in `/tmp/password-ssh/shadow.target`.

The separate Dropbear instance may authenticate **other stock Linux accounts** too. This task supplies a password for the selected account and disables forwarding; it does not establish an exclusive login policy.

The task's own --supervise mode runs in a detached child shell. Its private PID and log are /tmp/password-ssh/supervisor.pid and supervisor.log. The server log remains server.log. Logs are periodically trimmed at 256 KiB to retain recent output; this is not a hard resource quota. The supervisor repairs listener termination and the exact IPv4 firewall rule; it does not rewrite account files repeatedly or manage the stock port-22 server.

### 6. Reboot and verify persistence

Once manual login and the recovery route work, reboot the router. Check `/tmp/startup-scripts.log`, `/tmp/password-ssh/server.log` and the listener, then repeat the correct- and incorrect-password tests and verify the host fingerprint. Confirm that your independent Telnet or UART route still works. A task exit status alone does not prove the service is reachable.

## Stopping SSH and restoring the original shadow file

Rename the task so the dispatcher will not run it on the next boot:

```sh
mv /configs/debug/startup-scripts/30-password-ssh.sh /configs/debug/startup-scripts/30-password-ssh.disabled
```

Stop the supervisor first, otherwise it will restart the server you stop. Verify its recorded process before signalling it:

```sh
sh <<'STOP_SUPERVISOR'
set -eu
pid=$(cat /tmp/password-ssh/supervisor.pid)
case "$pid" in ''|*[!0-9]*|0|1) echo 'Invalid supervisor PID'; exit 1 ;; esac
tr '\000' ' ' < "/proc/$pid/cmdline" | grep -F -- '--supervise' >/dev/null
tr '\000' ' ' < "/proc/$pid/cmdline" | grep -F -- '30-password-ssh' >/dev/null
kill -TERM "$pid"
STOP_SUPERVISOR
```

Its exit handler stops the managed server. Wait for both to exit, retaining your independent access route. Read /tmp/password-ssh/server.pid and verify that /proc/PID/cmdline identifies this exact instance, including its private PID-file argument. Send TERM only to that verified process and wait for its sessions to close. Then unmount all recorded account overlays in reverse order:

```sh
sh <<'UNMOUNT'
set -eu
for item in shadow shells passwd; do
    record=/tmp/password-ssh/$item.target
    [ -f "$record" ] || continue
    target=$(cat "$record")
    case "$item:$target" in
        shadow:/etc/shadow|shadow:/tmp/shadow|shells:/etc/shells|passwd:/etc/passwd|passwd:/tmp/passwd) ;;
        *) echo 'Unexpected target; inspect manually.'; exit 1 ;;
    esac
    umount "$target"
done
UNMOUNT
```

On the examined Beacon 10 these targets are /tmp/shadow, /etc/shells and /tmp/passwd. Restoring them returns the original password, account shell and allowed-shells list. Do not unmount unrelated overlays. Keep the runtime directory until the listener is stopped and all three mounts are gone. Remove the exact firewall rule described above.

A reboot also clears the runtime mount and listener; with the task disabled they should not return. Keep or remove `/configs/debug/password-ssh` depending on whether you want to reuse its password hash and host identity. Verify your remaining access before removing anything.

For background, see the [credential research](../../writeups/credential-reverse-engineering/README.md), [persistent overlays](../../writeups/persistent-overlays/README.md) and [Dropbear upstream](https://github.com/mkj/dropbear).
