# Build the reduced Tailscale userspace variant

This is an optional custom build of Tailscale `1.104.7` for the userspace service. It combines the CLI and daemon and omits unused features. It is installed on the examined Beacon 10 K50 and has passed IPv4/IPv6 exit HTTPS, an explicit IPv6 DNS query, automatic daemon recovery and full service stop/start with the same enrolled identity. The earlier cold-reboot qualification used the official build; a cold reboot with this reduced binary has not been performed. [Live scope](../../../writeups/tailscale-ipv6-options/resources/minimal-build-live-results.json).

## Build on a Linux or WSL workstation

Use the supplied [build-minimal.sh](build-minimal.sh), with two new absolute Linux directories:

```sh
sh build-minimal.sh /tmp/tailscale-minimal-work /tmp/tailscale-minimal-output
```

Do not run the compiler on the router. The helper needs a Linux workstation with `curl`, `tar`, `sha256sum`, a POSIX shell and sufficient disk/RAM for Go compilation. It downloads the pinned source archive and the upstream-pinned Tailscale Go toolchain, plus Go dependencies. Network access to GitHub and Go module services is required. Existing work/output paths are refused; no cleanup or deletion is performed automatically. Linux filesystem paths are preferable for the build and symlink output.

The source revision is `fb3b9b2964ace04490fbd65d4f26a0eaf362131f`, corresponding to `v1.104.7`. The source archive SHA-256 is checked before extraction. The release-selected toolchain is Go `1.27.4`, Tailscale revision `1635316a95598e9fe1bff7267604daa94aa1c8ec`. The helper uses upstream dependency-aware feature selection, not a hand-maintained list of guessed omit tags. It emits a stripped static ARM64 executable, CLI symlink, build metadata and checksums. The exact helper reproduced the original binary byte-for-byte from separate source/output paths under a different WSL user.

## What remains available

The build retains userspace netstack, exit-node and subnet advertisements, DNS support, NAT traversal and direct/DERP connectivity, fallback CA certificates, Tailnet Lock, Unix-socket user identity checks, status/metrics diagnostics and the CLI. It omits OS TUN routing/iptables integration, Tailscale SSH, Serve/Funnel, file sharing, desktop/cloud integrations, use of other exit nodes/routes, automatic updates and log uploading. Existing Dropbear is separate and unaffected.

**Use `mode=userspace` only.** The ordinary tutorial's optional `tun` mode and kernel cleanup are not supported by this build. Do not use upstream's generic `--extra-small` blindly: this release's preset keeps OS routing/NAT traversal, rather than the userspace exit-node feature selection needed here. [Upstream build recipe](https://github.com/tailscale/tailscale/blob/v1.104.7/build_dist.sh).

The single real executable is named `tailscaled`. Invoke its embedded CLI through a relative `tailscale -> tailscaled` symlink; upstream selects CLI behavior from the invoked name. This layout works with the service's executable ownership check. Do not rename the real executable to `tailscale`, and do not transfer the symlink in a way that creates a second copy of the binary. A Linux tar archive preserves the link, or upload only `tailscaled` and create `ln -s tailscaled tailscale` in the new binary directory.

## Verify and stage an installation or comparison

Run `sha256sum -c SHA256SUMS` in the built directory. The recorded candidate is 18,546,812 bytes, SHA-256 `4a84e68406b8eccfcefec773a4202f02b938b243f4ae8ac1f4db7abf291a8350`. It passed actual ARM64 execution under isolated QEMU, including the tutorial's enrollment flags, both exit route preferences, subnet advertisements and local API control. [Build manifest](../../../writeups/tailscale-ipv6-options/resources/minimal-build-manifest.json) and [offline validation](../../../writeups/tailscale-ipv6-options/resources/minimal-build-offline-results.json) describe the scope.

Keep the current installation working until choosing a runtime trial. Stage this candidate in a new persistent binary directory; save the original `bin-dir` and privately back up node state. Stop the existing service with its current helper before changing `bin-dir`, ensure `mode=userspace`, and start it again. Do not overwrite an executing binary, change helper paths while the supervisor is running, or start two instances with the same identity. Building alone does not change a router. The recorded subsequent deployment uses `/opt/tailscale-minimal-1.104.7-r1`, with the original binaries retained under `/opt/tailscale-trial` and private rollback data under `/configs/debug/tailscale/backup-before-minimal-r1`.

On another installation, repeat account-state compatibility and actual exit traffic checks rather than assuming identical hardware. Remaining qualification includes permitted/denied peer access, subnet traffic, a reduced-build cold reboot, matched traffic/memory and AdGuard interactions. Rollback is stopping the candidate and restoring the original binary directory. Keep the private state backup even though both builds use the same upstream release.

The recorded pair of official executables occupies 69.52 MiB. The reduced combined executable occupies 17.69 MiB; that is a storage reduction, not a claim that daemon RAM falls by the same proportion. Userspace netstack and traffic buffers remain. The live deployment observed 26,100 KiB RSS after start and 28,228 KiB after restart and test requests. The preceding official daemon sampled 66,624 KiB after a different traffic history; this is not a controlled memory comparison or throughput result.

## Interpret status and roll back the recorded installation

On this serving-only build, the router's own `status --json` can report `Self.ExitNodeOption=false`: upstream gates that field on the ability to use other exit nodes, which was omitted. It is not proof that exit serving failed. The full Windows client correctly reported this peer online and offering exit service; actual overlay-sourced traffic matched router egress. Check `BackendState`, health, approved default routes and client behavior together.

For the recorded installation, stop the service and restore its original binary-directory setting to roll back:

```sh
sh /configs/debug/startup-scripts/50-tailscale.sh --stop
cp -p /configs/debug/tailscale/backup-before-minimal-r1/bin-dir /configs/debug/tailscale/bin-dir
touch /configs/debug/tailscale/enabled
sync
sh /configs/debug/startup-scripts/50-tailscale.sh
```

This keeps the current enrolled state. The private backup also contains the stopped pre-upgrade state and helper copies for recovery if needed; do not restore old credentials blindly over a healthy newer state. Keep the reduced binary directory until rollback is verified, and never delete either binary directory while it is executing.
