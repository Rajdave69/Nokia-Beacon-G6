# Set up Tailscale for remote access

## Introduction

Tailscale connects devices through an encrypted private network called a *tailnet*. Running it on a router can give an authorized remote device a path to selected networks at home, without exposing the router's WebUI or SSH port through a conventional port forward.

There are two related jobs. A **subnet router** advertises a network behind the router, so approved tailnet clients can reach permitted devices on that network. An **exit node** offers to carry a remote client's internet traffic through the router. A router can offer either or both; advertising a route, approving it, granting access and selecting it on a client are separate steps.

This tutorial installs a supervised service using Tailscale's **userspace networking** mode. The daemon and CLI are kept on a suitably large persistent filesystem; the enrolled node's private state lives under `/configs/debug/tailscale`, and runtime sockets and logs live in `/tmp/tailscale-homeos`. The [startup script system](../setup-startup-script-system/README.md) starts the service after boot without logging in again on every boot.

The userspace approach terminates and recreates TCP and UDP connections through the router's normal network stack. It does not provide a general IP tunnel or preserve the original remote source address for LAN destinations; ping has different semantics from end-to-end ICMP. It does not require a `tailscale0` interface or kernel IPv6 NAT. Native IPv6 connectivity is still needed for IPv6 internet egress. See [Tailscale's mode comparison](https://tailscale.com/docs/reference/kernel-vs-userspace-routers).

**What has been tested:** On a Beacon 10 running HomeOS 24.03 `KJL.K50p01`, the persistent userspace service with Tailscale `1.104.7` passed browser enrollment, IPv4 and IPv6 exit HTTPS, an explicit IPv6 DNS query, daemon recovery, stop/start with the same identity and automatic startup after an approved reboot. Controlled post-reboot traffic used the overlay and matched router egress. Subnet routing, off-LAN clients, sustained load and remote AdGuard filtering remain unqualified. G6, Beacon 9 and ONT deployments require their own tests. The [live record](../../writeups/tailscale-ipv6-options/resources/persistent-live-test.json) sets out the scope.

An optional kernel `tun` mode is retained for separate experiments. It has not been validated on this platform and does not resolve the Beacon 10's missing IPv6 NAT support. The instructions below use userspace mode as the baseline.

### What you will do

You will check the router's resources and network, obtain a pinned ARM64 release, install the service and enroll the node. You can then advertise a subnet, an exit node or both; approve the relevant routes, test from a client, and verify startup and recovery after reboot.

### What you need

- A privileged router shell and an independent recovery route such as UART or an existing working shell.
- The [startup script system](../setup-startup-script-system/README.md), with existing hooks reviewed.
- A trusted computer with Python 3, network access and a way to transfer files, plus [fetch-tailscale.py](fetch-tailscale.py).
- The included [50-tailscale.sh](50-tailscale.sh) startup task and [tailscale.sh](tailscale.sh) CLI wrapper.
- Enough writable persistent storage and free RAM for the selected binaries and state; `/opt` must be checked on your device rather than assumed suitable.
- A Tailscale account and permission to enroll the router and approve the intended routes. A second client, preferably on another network, is needed for end-to-end testing.

> [!caution]
> Tailnet access may expose router or LAN services to permitted peers, including any development root listener. Restrict access with your tailnet policy, keep the node state private, and test the permissions you intend to rely on.

---

## Steps

### 1. Choose the role and check prerequisites

| Role | Remote client can use | Router preference |
|---|---|---|
| Subnet router | Specified home subnets, such as 192.168.8.0/24 | Advertise those routes |
| Exit node | Internet access through this router | Advertise exit-node service |
| Both | Home subnet and internet access | Advertise both |

Choose which role you want to test first. The commands later in this guide let you change the advertised role without reinstalling the service. A route advertisement still needs administrator approval, a suitable access policy and client configuration; it does not grant every tailnet user access. [Subnet-router documentation](https://tailscale.com/docs/features/subnet-routers).

From your existing root shell:

```sh
uname -m
df -h /configs /opt /tmp
free
ip -4 route
ip -6 route
command -v ip start-stop-daemon
grep MemAvailable /proc/meminfo
pidof tailscaled
```

Use Linux ARM64 binaries when uname reports aarch64. Confirm that your selected persistent filesystem has room for both uncompressed executables plus an update backup. Inspect its mount and verify it survives reboot; do not put binaries in a tiny /opt partition merely because the directory exists. The Beacon 10's observed space does not describe a G6. Do not resize flash partitions for this guide.

The task refuses an unrelated `tailscaled` and an unowned `tailscale0`, rather than deleting another installation's state. It requires at least 64 MiB available before launching or relaunching the daemon; low memory defers startup and is logged. Binaries on persistent `/opt` avoid the RAM-backed executable storage used by the earlier experiment. `GOMEMLIMIT=48MiB` is advisory, not a hard process limit; the daemon and packet buffers can exceed it. The live trial observed roughly 29 MiB RSS at idle/startup and 63 MiB after client traffic, despite the 48 MiB setting; allow headroom beyond that value.

For IPv6 exit service, verify native IPv6 on the router first:

```sh
ip -6 route show default
curl -6 --max-time 15 -I https://tailscale.com
```

A disconnected WAN, missing prefix/default route or ISP outage cannot be fixed by changing Tailscale mode.

### 2. Download and install a pinned release

On your computer, choose an explicit stable version from [Tailscale's package server](https://pkgs.tailscale.com/stable/). Run the included [fetch-tailscale.py](fetch-tailscale.py), using an explicit X.Y.Z version. The following example uses `1.104.7`, the version used in the successful userspace experiment:

```sh
python fetch-tailscale.py 1.104.7
```

The helper downloads the ARM64 archive and its official SHA-256, verifies it, checks the ELF architecture, and extracts only tailscale and tailscaled. It creates a new version directory and download.json with sizes and hashes; it refuses an existing destination. Both files come from the same release. This follows the [official static installation approach](https://tailscale.com/docs/install/static), with no package-manager or systemd installation.

For a Beacon 10 with confirmed writable persistent `/opt`, create the directories before transferring the binaries:

```sh
umask 077
mkdir -p /opt/tailscale /configs/debug/tailscale
chmod 700 /opt/tailscale /configs/debug/tailscale
```

Transfer both executables to `/opt/tailscale`, compare their SHA-256 values to the workstation's `download.json`, then:

```sh
chmod 700 /opt/tailscale/tailscale /opt/tailscale/tailscaled
/opt/tailscale/tailscale version
/opt/tailscale/tailscaled --version
printf '%s\n' '/opt/tailscale' > /configs/debug/tailscale/bin-dir
```

Use a different verified persistent path if required and record it in bin-dir. Protect state files: they contain the device identity and credentials. Never commit them, copy a registered node's state to another router, or embed an auth key in a startup script.

An optional [reduced combined build](resources/minimal-build.md) is also available through the workstation build helper. It is userspace-only and has passed a scoped live exit-node trial on Beacon 10 HomeOS 24.03 K50, including identity retention and service recovery. The original official binaries are retained for rollback. That page explains its separate build/output workflow and symlink layout. The official-package instructions above remain the baseline.

### 3. Install the local service

For the Beacon 10 trial, explicitly choose userspace mode:

```sh
printf '%s\n' userspace > /configs/debug/tailscale/mode
chmod 600 /configs/debug/tailscale/bin-dir /configs/debug/tailscale/mode
```

Keep the selected mode fixed while the service is running. Stop the service before changing it. The recorded runtime mode controls shutdown even if the desired mode file was edited prematurely.

If upgrading an older installation, **stop it using its existing startup helper before replacing any helper or binary**. Preserve its private state backup, then install these files and select the mode. The new stop behavior retains the existing login and running preference. If an earlier stop issued `tailscale down`, run the enrollment command in section 4 once to resume; startup deliberately does not call `up` or force login. Do not reuse the RAM-only lab's temporary identity unintentionally; this installation uses its own persistent state path.

Transfer [tailscale.sh](tailscale.sh) to `/configs/debug/tailscale/tailscale.sh` and [50-tailscale.sh](50-tailscale.sh) to `/configs/debug/startup-scripts/50-tailscale.sh`. Check that each destination is unused; preserve and review any existing installation. Inspect both files before continuing, then:

```sh
chmod 600 /configs/debug/tailscale/tailscale.sh /configs/debug/startup-scripts/50-tailscale.sh
sh -n /configs/debug/tailscale/tailscale.sh
sh -n /configs/debug/startup-scripts/50-tailscale.sh
touch /configs/debug/tailscale/enabled
sync
sh /configs/debug/startup-scripts/50-tailscale.sh
tail -40 /tmp/tailscale-homeos/tailscaled.log
```

In userspace mode the daemon uses `--tun=userspace-networking --port=0`, private state and socket, two Go processors and advisory `GOMEMLIMIT=48MiB`. Its local log-policy files also stay under `/tmp`; logs rotate around 512 KiB, retaining the latest 256 KiB. The worker retries a failed daemon without enrolling again or changing route preferences. It defers restarts if memory is low or another daemon/interface appears. A readiness timeout leaves the worker available to retry; inspect logs instead of repeatedly starting competitors. A live but unresponsive daemon is not automatically killed.

Readiness means a matching process and private socket, not successful account login, internet access or approved routes.

For the separate optional kernel trial, stop first, set `mode` to `tun`, identify the actual upstream IPv6 L3 device and write its name to `/configs/debug/tailscale/wan-interface`. Only that mode requires `/dev/net/tun` (or a matching stock module), sets forwarding/RA knobs with per-boot snapshots, and selects the iptables backend. Only that mode uses `--netfilter-mode=on` in the enrollment command. Never blindly copy `eth0` to another device. Reverting to userspace does not itself undo an earlier kernel-mode forwarding change; use section 9's snapshot helper if appropriate.

### 4. Enroll the router once

Use the supplied wrapper for every command so it targets this installation's private socket:

```sh
sh /configs/debug/tailscale/tailscale.sh up --accept-dns=false --accept-routes=false --ssh=false --hostname=nokia-homeos
```

The wrapper automatically supplies `--netfilter-mode=off` for `up` and `set` in userspace mode. Do not supply a conflicting netfilter flag; it is rejected. The expected netfilter warning is not a reason to add blanket firewall rules. In explicit `tun` mode, add `--netfilter-mode=on` yourself.

Open the displayed login URL on your trusted computer and complete your normal Tailscale sign-in. This intentionally contacts the Tailscale coordination service. Keep login URLs and node state private.

Accepting tailnet DNS is disabled to preserve the stock/AdGuard resolver arrangement. Route acceptance is disabled on the router to avoid importing other sites' networks accidentally. Tailscale SSH is disabled; the existing Dropbear service remains separate. Review the [CLI flags](https://tailscale.com/docs/reference/tailscale-cli/up) for your pinned version. Later preference changes below use set, avoiding accidental resets of unrelated settings.

```sh
sh /configs/debug/tailscale/tailscale.sh status
sh /configs/debug/tailscale/tailscale.sh ip
sh /configs/debug/tailscale/tailscale.sh netcheck
```

The node identity is stored in persistent state, so a normal reboot can reuse the login. Check it again after boot: device approval, key expiration, erased storage or tailnet policy can still require action. The startup task does not automatically force reauthentication.

### 5. Advertise a subnet, an exit node, or both

For the current main LAN, subnet routing only:

```sh
sh /configs/debug/tailscale/tailscale.sh set --advertise-routes=192.168.8.0/24 --advertise-exit-node=false
```

For exit-node service only:

```sh
sh /configs/debug/tailscale/tailscale.sh set --advertise-routes= --advertise-exit-node=true
```

For both:

```sh
sh /configs/debug/tailscale/tailscale.sh set --advertise-routes=192.168.8.0/24 --advertise-exit-node=true
```

Replace the example subnet with your actual LAN prefix. Advertise only networks you intend to expose; avoid guest, ISP-management and overlapping remote-LAN ranges. IPv6 subnet advertisements need the actual delegated or ULA prefix; an ISP prefix can change and is not automatically refreshed by this task.

In the Tailscale admin console, approve the advertised subnet route and/or enable the machine as an exit node. Ensure your policy grants the intended users access to the intended LAN destinations. Exit-node access is governed separately through autogroup:internet. [Exit-node setup and approval](https://tailscale.com/docs/features/exit-nodes).

Userspace connections originate from the router toward the destination, so LAN devices see the router as their peer. Do not expect original remote source IPs or arbitrary IP protocols to be preserved. Subnet routing with this persistent implementation has not yet been validated. In optional kernel mode, keep subnet SNAT enabled initially; disabling it requires return routes and a separate design review.

This lab router can have an unauthenticated root Telnet listener on 2323. Tailnet connectivity can expose existing router services to authorized peers, depending on policy and host rules. Grant narrowly scoped access and test it; do not grant the entire tailnet access to every management port by default.

### 6. Select it on a remote client and test

On a Linux remote client, enable subnet route acceptance if required:

```sh
tailscale set --accept-routes=true
```

Test from a genuinely different network, such as mobile data. A client already on a conflicting 192.168.8.0/24 network can use its local route instead of the remote one.

For an exit-node client, select this router in the app or:

```sh
tailscale set --exit-node=ROUTER_TAILSCALE_IP
```

Optional --exit-node-allow-lan-access=true concerns that client's own local LAN. Advertising an exit node does not make the router itself use someone else's exit node.

Verify:

- A permitted LAN host and application can be reached through the advertised subnet.
- Disallowed destinations and router management ports remain denied by policy.
- An exit-node client's public IPv4 matches this router's upstream connection. With the client on the same upstream network, matching IPv4 alone is insufficient: check peer counters and the actual selected route.
- IPv6 egress works if required. After a reboot, wait for the node and client route to settle, then compare the client's public IPv6 with a current router-side request. A native-client address is not proof of exit-node traffic. `curl.exe --noproxy "*" -6 -w "\nlocal=%{local_ip}\n" https://api64.ipify.org` can show the client source address. In the recorded test an initial native IPv6 result was excluded; the controlled retry used the overlay source and matched router egress.
- Ordinary wired/Wi-Fi clients retain connectivity and the router keeps its IPv6 default route.
- Logs, memory and CPU remain healthy under traffic.

Direct peer connections and DERP relay are distinguishable in status/netcheck. Relay use is not a reason to expose broad WAN management ports. Tailscale handles its tunnel rules in netfilter-mode=on; do not add unconditional FORWARD accepts or disable the stock firewall to hide a routing problem.

### 7. DNS and stock-firewall interactions

The router's accept-dns=false setting preserves its local resolver. A remote client's DNS policy is configured separately in Tailscale. Simply routing internet traffic or advertising a subnet does not establish AdGuard filtering for all remote DNS.

In userspace mode, proxied destination connections originate locally on the router; there is no `tailscale0` interface. The AdGuard tutorial's LAN interception on `br-lan` is not automatically applied to these locally originated connections. Advertising routes or an exit node does not by itself configure a remote client's DNS. Verify that an intended remote DNS query actually reaches AdGuard's query log; access to stock port 53 versus AdGuard's internal port 5353 may need separate integration. Do not assume LAN DNS redirection covers this path. Link-local IPv6 DNS addresses cannot be advertised as remote routed destinations.

Inspect the actual service state:

```sh
sh /configs/debug/tailscale/tailscale.sh status --json
sh /configs/debug/tailscale/tailscale.sh netcheck
cat /tmp/tailscale-homeos/mode
tail -60 /tmp/tailscale-homeos/tailscaled.log
tail -40 /tmp/tailscale-homeos/supervisor.log
```

Expect userspace mode, authenticated `BackendState=Running`, and approved routes. Inspect the router's ordinary IPv4/IPv6 routes when egress fails. There should be no new TUN interface or Tailscale kernel rules from this mode. Existing stock firewall restrictions still apply to ordinary local outbound traffic. Tailnet access policy governs which remote users may request connections; limiting LAN forwarding rules alone does not constrain the proxy's local-origin traffic.

The optional kernel mode additionally needs `iptables`/`ip6tables`, table 52, `tailscale0` and rule inspection. Nokia can rebuild firewall state; the supervisor restarts processes but does not repair every kernel-mode rule after a firewall reload. Do not use blanket FORWARD accepts to hide a routing fault.

### 8. Verify boot and keep a recovery route

Once the manual tests work, reboot with your existing Telnet or UART recovery route available. After startup, inspect `/tmp/startup-scripts.log` and the private daemon log, then check Tailscale status and confirm that the same node is enrolled. Repeat whichever subnet or exit-node client tests you configured, including route approvals and egress. Socket creation alone does not establish authentication or routing. Firmware upgrades and factory resets can erase or reformat writable storage; persistence across those events is not promised. Keep the identity state backup private.

### 9. Stop, roll back and remove

First remove route/exit-node advertisements if the daemon is healthy:

```sh
sh /configs/debug/tailscale/tailscale.sh set --advertise-routes= --advertise-exit-node=false
sh /configs/debug/startup-scripts/50-tailscale.sh --stop
```

Run --stop BEFORE renaming the task. It disables the persistent enable marker, stops its supervisor, stops its verified daemon and retains account state and running preferences. It does not issue `down` or logout. Userspace shutdown never runs global kernel cleanup. Explicit kernel mode runs the official cleanup action only after all daemons are absent. Review errors rather than deleting state while the daemon is still active. Other Tailscale installations on the same router are outside this tutorial's scope.

Userspace mode never changes forwarding. If a previous explicit kernel-mode installation alone changed forwarding, use [restore-forwarding.sh](resources/restore-forwarding.sh) while its per-boot snapshots still exist:

```sh
sh /tmp/restore-forwarding.sh
```

Transfer that helper to /tmp first. It restores only values that still match this setup's expected values, preserving a different subsequent value. Check that no other application now depends on the settings before restoring a previous zero. Never blindly disable forwarding on a router: the stock WAN/LAN service uses it.

Then rename the startup task to a non-.sh name or remove that specific task. Revoke/delete the device in the Tailscale admin console if retiring it. Keep private state for reuse, or back it up securely and remove /configs/debug/tailscale, this installation's binaries under /opt/tailscale, and /tmp/tailscale-homeos after verifying they contain only this installation. Do not remove /opt itself or flush global firewall tables. A disabled task plus no enable marker prevents restart. A reboot also clears runtime-only forwarding changes; normal firmware settings are then reapplied.

For upgrades, stop the installation first, save a private state backup, replace both binaries from one checksum-verified release, and rerun the task. Review the pinned release's flags and routing behavior. Moving to a newer state format can complicate downgrades; retain the previous binaries and matching state backup.
