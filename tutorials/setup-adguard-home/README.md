# Set up AdGuard Home

## Introduction

AdGuard Home is a DNS service that can block domains using filter lists. When a client asks for a domain, AdGuard checks the request against its rules and either returns a blocked response or forwards the request to an upstream DNS server.

This tutorial runs AdGuard Home beside the stock DNS service on a Beacon G6. It first listens on port **5353**, so you can test it from one computer without changing ordinary LAN DNS. After initial foreground tests, the startup task automatically opens TCP/UDP 5353 and redirects main-LAN IPv4 DNS requests addressed to the router on port 53. Stock DHCP and DNS remain in place.

The binary and active YAML configuration live in `/configs/debug/adguard-home`. WebUI changes are saved there directly and survive reboot. Working data, lists and logs remain in `/tmp/adguard-home`. Disable query history/statistics or keep their paths under /tmp. Custom persistent data paths cause additional flash writes. Configuration writes themselves still touch flash.

The startup script system starts the service using this persistent YAML.

The integrated task has been run successfully on the current Beacon 10, including direct and redirected TCP/UDP DNS queries and WebUI access. IPv6 startup persistence was subsequently observed after an owner-triggered reboot: proxy settings, TCP/UDP listeners, forwarding rules and the repair worker returned. The stock application smoke test did not exercise network sockets. Check each listener and DNS query on your own device before redirecting client traffic, and keep an independent management route available.

### What you will do

You will obtain a compatible binary, set up AdGuard on an alternate port, test DNS and a blocklist from one client, then enable automatic IPv4 DNS redirection for queries addressed to the Beacon. You will also verify persistence and learn how to restore stock DNS and remove the installation.

### What you need

- A privileged router shell and an independent recovery route.
- The [startup script system](../setup-startup-script-system/README.md) and the included [40-adguard-home.sh](40-adguard-home.sh).
- A trusted computer with a browser, `dig`, and a way to transfer the binary and task to the router.
- A compatible Linux ARM64 AdGuard Home release, enough space under `/configs`, and enough free RAM for the service and chosen filters.
- The LAN address, interface and subnet. Examples use `192.168.18.1`, `br-lan` and `192.168.18.0/24`; replace them with your own.

> [!caution]
> A redirect to an unavailable DNS service can interrupt name resolution for clients. Test on port 5353 first, keep your shell open, and record the exact firewall rules you add so you can remove them.

---

## Steps

### 1. Check the router and obtain the binary

On the router, inspect the architecture, available resources and existing listeners:

```sh
uname -m
df -h /configs /tmp
free
netstat -lntup
```

The binary described here requires `aarch64`. Confirm that your chosen setup and DNS ports are free, and check available space before transferring anything. Start with one small filter list; monitor `free` and `/tmp` usage, and disable query logging and statistics if memory is tight. The launcher's memory setting is advisory, not a hard limit.

On a trusted computer, download a pinned **Linux ARM64** release from the [official releases](https://github.com/AdguardTeam/AdGuardHome/releases). Verify the release checksum when provided, and record the version and SHA256 privately. The custom-rootfs addon has a different launcher and should not be substituted here.

Create the private directory on the router, then transfer the extracted binary directly to `/configs/debug/adguard-home/AdGuardHome`:

```sh
umask 077
mkdir -p /configs/debug/adguard-home
chmod 700 /configs/debug/adguard-home
```

After the transfer, check that it can run:

```sh
chmod 700 /configs/debug/adguard-home/AdGuardHome
/configs/debug/adguard-home/AdGuardHome --version
/configs/debug/adguard-home/AdGuardHome --help
```

If the binary does not execute successfully, stop here and investigate compatibility before making DNS changes.

### 2. Configure AdGuard once

Check that no existing AdGuardHome.yaml would be overwritten; back up and review an existing installation first. Start a foreground setup instance. Replace the example web address with the router's actual LAN IPv4 address:

```sh
mkdir -p /tmp/adguard-home/work
chmod 700 /tmp/adguard-home /tmp/adguard-home/work
GOMAXPROCS=2 GOMEMLIMIT=64MiB /configs/debug/adguard-home/AdGuardHome --no-check-update --web-addr 192.168.18.1:3000 --config /configs/debug/adguard-home/AdGuardHome.yaml --work-dir /tmp/adguard-home/work
```

From a trusted LAN client, open `http://192.168.18.1:3000` using your router's address. In the setup wizard:

1. Keep the web interface on the LAN address and port 3000.
2. Select the LAN IPv4 address for DNS and set its port to **5353**.
3. Choose a private administrator password and an independent upstream DNS server, such as `1.1.1.1`. Do not use the Beacon's own LAN address as the upstream.
4. Disable AdGuard's DHCP server; leave the stock DHCP and resolver running.

The setup page uses HTTP, so use a trusted wired LAN. If the firewall blocks access, add only the necessary narrow runtime INPUT accepts for your LAN interface, subnet and destination address: TCP/3000 for the web interface and TCP and UDP/5353 for DNS. Record the exact rules so you can remove them. For later encrypted administration, the web interface can instead bind to `127.0.0.1:3000` and use SSH forwarding through a server that explicitly permits forwarding; the [SSH tutorial](../setup-runtime-password-ssh/README.md) disables it by default.

### 3. Test and enable startup

Keep the foreground instance running and complete the direct DNS tests in step 4 first. After they pass, stop it cleanly with Ctrl+C and set the persistent YAML to mode 600. No configuration copy or runtime-directory move is needed.

#### Restrict the web interface to the main LAN subnet

Set LAN_IP and LAN_SUBNET near the top of the task to the management address and main LAN subnet. For a router at 192.168.8.1 use LAN_IP=192.168.8.1 and LAN_SUBNET=192.168.8.0/24; the shipped defaults remain 192.168.18.1 and 192.168.18.0/24. Keep LAN_BRIDGE=br-lan unless the running router uses another bridge.

The owned AGH_WEB_LAN chain allows TCP/3000 to the configured address only when traffic arrives through the LAN bridge with a source in the main subnet. This includes wired and main Wi-Fi clients without depending on model-specific Ethernet or SSID names. All other sources hitting that address/port are dropped. This assumes guest clients use their separate subnet and cannot spoof main-subnet addresses; the rule itself does not enforce that assumption. It does not distinguish guests carried by a downstream device that translates their source into the trusted subnet.

Bind AdGuard's web listener to the configured IPv4 address, not all IPv4/IPv6 addresses. These rules are IPv4 only. Stock DNS rules are unaffected. Test main and guest clients after deployment. Nokia firewall reloads may erase runtime rules; this task does not watch for reloads. The initial foreground setup precedes these rules; use a trusted client and remove temporary setup accepts once the task's rules work.

For removal, remove the jump first, then its owned chain, substituting the actual management address:

```sh
iptables -t filter -D INPUT -d 192.168.8.1 -p tcp --dport 3000 -j AGH_WEB_LAN
iptables -t filter -F AGH_WEB_LAN
iptables -t filter -X AGH_WEB_LAN
```

The web chain name is reserved for this tutorial. For removal, remove its jump first, then the chain (substitute your actual LAN_IP):

```sh
iptables -t filter -D INPUT -d 192.168.18.1 -p tcp --dport 3000 -j AGH_WEB_LAN
iptables -t filter -F AGH_WEB_LAN
iptables -t filter -X AGH_WEB_LAN
```

Only flush/delete this chain if you created it for AdGuard. The task reserves and rebuilds only its own named chains and reuses an existing verified AdGuard process. Existing chain names must not belong to another service. Firewall rules are prepared before launching the background service. A setup error prevents that launch but may leave a partial chain; clean it up before retrying. These runtime rules clear at reboot and are recreated by the task. Remove them as well as DNS redirects before completing the uninstall steps below.

Transfer [40-adguard-home.sh](40-adguard-home.sh) to `/tmp/40-adguard-home.sh`. Check that the destination is unused, review the file, and test it manually:

```sh
cat /tmp/40-adguard-home.sh
sh -n /tmp/40-adguard-home.sh
sh /tmp/40-adguard-home.sh
cat /tmp/adguard-home/server.log
netstat -lntup
```

The task validates configuration, waits for the management address, starts AdGuard or reuses its verified PID, checks that the process owns both TCP and UDP listeners on DNS_PORT (default 5353), and installs the web/DNS INPUT rules and DNS redirect. These listener checks are not a real DNS query; run the direct and redirected tests below.

After the background instance passes the direct DNS tests, install its startup task without overwriting an existing file:

```sh
(set -C; cat /tmp/40-adguard-home.sh > /configs/debug/startup-scripts/40-adguard-home.sh)
chmod 600 /configs/debug/startup-scripts/40-adguard-home.sh
chmod 600 /configs/debug/adguard-home/AdGuardHome.yaml
sync
```

The dispatcher runs readable task files with sh; an execute bit is unnecessary. This enables future boot startup without starting a duplicate instance now.

### 4. Test DNS from one client

From a computer with `dig`, query the alternate port using your router's LAN address:

```sh
dig @192.168.18.1 -p 5353 example.com
```

Check that the answer is returned. Then query a domain included in an enabled blocklist and inspect the AdGuard query view to confirm that the request was blocked. If the query fails, check the listener, `/tmp/adguard-home/server.log`, upstream DNS and any required LAN firewall rules. Do not proceed to a redirect until the direct tests work.

### 5. Verify automatic main-LAN DNS redirection

The startup task now performs the complete IPv4 firewall setup automatically. Set LAN_IP, LAN_SUBNET and LAN_BRIDGE to your network, and configure AdGuard DNS on DNS_PORT (5353 by default). It opens TCP/3000 for administration and TCP/UDP 5353 for DNS to the main subnet. Its owned AGH_DNS_REDIR chain redirects main-LAN TCP/UDP queries addressed to the router on port 53 onto 5353. No manual rule additions are required.

The task enables the redirect last, after checking the AdGuard PID and its TCP/UDP DNS sockets. On a failed run it attempts to remove its redirect so stock DNS can resume. It does not redirect router-originated queries, external resolver addresses, guest subnets, IPv6, DoH or DoT. Keep stock DHCP and DNS enabled; clients must use the Beacon's address for these rules to apply. A later daemon crash or firewall reload is not watched automatically; listener readiness is not ongoing health supervision.

Test direct DNS on 5353 and ordinary DNS on 53 using both protocols:

```sh
dig @192.168.18.1 -p 5353 example.com
dig +tcp @192.168.18.1 -p 5353 example.com
dig @192.168.18.1 example.com
dig +tcp @192.168.18.1 example.com
```

Use your actual LAN address (192.168.8.1 on the tested router). Test a blocked domain and confirm the redirected queries appear in AdGuard. The live Beacon 10 accepted this task with its existing process and returned valid answers for all four protocol/port combinations; its WebUI also returned HTTP 200. This is not a reboot, guest-isolation, or outage-recovery test. Remove older manually added redirect/allow rules if they duplicate this task; do not alter unrelated router rules.

### 6. Enable IPv6 through the stock DNS proxy

The examined Beacon 10's kernel cannot use the IPv4-style redirect for IPv6: legacy IPv6 NAT is disabled, and a native nftables IPv6 NAT chain was also rejected. The included [adguard-ipv6-proxy.sh](adguard-ipv6-proxy.sh) instead keeps the stock proxy on IPv6 port 53 and makes its IPv6 upstream pass through AdGuard on 5353. No additional package or kernel module is required.

This helper is specifically for the examined NDK dnsmasq profile. It checks for the expected server-set-file and disable-tcp directives before modifying anything. It is not a verified generic recipe for every G6, ONT or HomeOS version. The original IPv4 task remains usable without this optional profile enabled.

The path is:

```text
Client -> router IPv6 address:53 -> stock dnsmasq
       -> dedicated upstream 127.0.0.2:53
       -> IPv4 OUTPUT redirect -> AdGuard:5353 -> AdGuard's upstream
```

The router's DNS transport upstream does not need to use IPv6 to resolve AAAA records. Keep AdGuard's upstream independent of the router's stock proxy; using the proxy as AdGuard's upstream would create a loop. The loopback address is dedicated to this integration: do not use it as another application's resolver.

The helper enables TCP DNS in the stock proxy, preserving its DHCP role. A first change can briefly restart dnsmasq. It saves the current stock configuration and upstream in /tmp/adguard-home/ipv6-stock-conf and ipv6-stock-upstream for rollback. The original upstream is refreshed if a WAN renewal replaces the file. The TCP toggle and upstream override are reapplied at startup; a repair worker checks for overwritten settings and missing owned rules every 15 seconds. The worker does not restart AdGuard itself. If a repair fails it attempts to restore the saved stock upstream, favoring DNS availability over guaranteed filtering during failure.

For the examined Beacon 10, copy the included helper to /configs/debug/adguard-home/adguard-ipv6-proxy.sh. Review LINK_PORTS first: eth1/eth2/eth3 and ath0/ath1/ath2 are the wired/main-radio port names on the examined profile. IPv6 global/ULA clients are admitted using the single connected main-LAN prefix. Link-local clients cannot be distinguished by subnet, so only the reviewed main ingress ports are admitted for that path. Do not add guest or backhaul ports. Multiple connected global/ULA prefixes require review; the helper refuses to guess which is trusted. Guest and main-Wi-Fi behavior still need testing on your topology.

Enable the profile and rerun the startup task:

```sh
chmod 600 /configs/debug/adguard-home/adguard-ipv6-proxy.sh
touch /configs/debug/adguard-home/ipv6-proxy.enabled
sync
sh /configs/debug/startup-scripts/40-adguard-home.sh
cat /tmp/adguard-home/ipv6-proxy.log
```

In the stock IPv6 LAN DNS settings, use HGWProxy so clients receive the router's IPv6 DNS address. The current test client already received the router's link-local address; no client DNS changes were needed. WAN DNS or an external Static IPv6 DNS address can bypass this setup. Do not include a port in advertised DNS addresses. Keep normal IPv6 addressing and router advertisements enabled.

Test UDP and TCP DNS to the advertised address. A link-local address needs the client's interface scope, for example %13 on Windows; substitute your actual address and interface index. Queries to both the router's link-local and global addresses were tested successfully. AdGuard sees the forwarding proxy as the client, so IPv6 queries lose per-device attribution and may be cached by the stock proxy before reaching AdGuard. Per-client policies and statistics therefore differ from direct IPv4 interception. Tests established successful forwarding, not that a particular blocklist or client policy was enabled.

To disable this profile, do so while AdGuard and the helper are still installed:

```sh
sh /configs/debug/adguard-home/adguard-ipv6-proxy.sh --disable
```

It removes the persistent enable marker, allows the worker to exit, restores the saved stock upstream and original TCP-disable setting, then removes the exact loopback redirect and owned IPv6 firewall chain. It may restart dnsmasq briefly. If stock backups are missing, inspect the current upstream and recover it from the router's WAN configuration before removing the loopback rules. Retain backups until ordinary stock IPv6 DNS has been verified. Use the same LAN_BRIDGE and DNS_PORT environment if you changed those defaults.

Disable this profile before resetting AdGuard's YAML, stopping AdGuard, deleting its directory or uninstalling its boot task. Do not merely delete the helper while the worker is active. WAN renewal/firewall repair was tested by replacing the upstream file and deleting one owned redirect; one owner-triggered reboot subsequently restored the profile and passed IPv6 A/AAAA queries over UDP/TCP. Guest denial and sustained outage recovery remain separate tests.

### 7. Reboot and verify

After the manual checks succeed, reboot with your recovery route available. Inspect `/tmp/startup-scripts.log`, `/tmp/adguard-home/server.log` and the actual listeners. Repeat the direct port-5353 DNS and filter tests; test both TCP and UDP through port 53 as well. A successful process start does not establish DNS readiness.

## Saving changes and updating

WebUI changes update the persistent YAML directly; no copy/save step is needed. For manual edits, first stop the verified AdGuard process, back up the YAML off-device, edit it, then rerun the startup task. Remove the stale server.pid only after confirming the recorded instance has exited. Keep the directory mode 700 and YAML mode 600. RAM-based history and downloaded lists are recreated after reboot.

Automatic updates are disabled. Update the pinned binary manually after checking compatibility and retaining the previous copy off-device.

## Reset AdGuard settings and start fresh

This resets AdGuard itself, including its administrator account, upstream DNS, filters and other YAML settings. It does not factory-reset the router. The binary stays installed.

1. If the IPv6 proxy profile is enabled, disable it using the command above before stopping AdGuard. Remove any DNS redirects using the recovery commands below so clients can use stock DNS during setup. Remove the owned port-3000 jump and chain using the web-firewall cleanup commands above. Remove any temporary INPUT accepts you added for AdGuard.
2. Disable its startup task by renaming it from 40-adguard-home.sh to 40-adguard-home.disabled. If that destination already exists, inspect both files instead of overwriting it.
3. Stop AdGuard cleanly: read its server.pid, confirm /proc/PID/exe resolves to /configs/debug/adguard-home/AdGuardHome, send TERM to that process, and wait for it to exit. Do not trust a stale PID or signal unrelated processes. Stop any foreground instance with Ctrl+C. Confirm no AdGuard process remains before continuing.
4. Copy any configuration, certificates or other custom files you want to retain to your computer. The YAML may contain credentials; keep the backup private.

After completing those steps, run:

```sh
# Review before deletion; the process must already be stopped.
ls -la /configs/debug/adguard-home
ps w | grep '[A]dGuardHome'

# Remove the active configuration and this installation's RAM state.
rm -f /configs/debug/adguard-home/AdGuardHome.yaml
rm -rf /tmp/adguard-home
sync
```

The standard installation stores its generated configuration in the single YAML file and its working data under /tmp/adguard-home. These commands preserve the binary and other persistent files. If you configured custom persistent query-log, statistics, filter or certificate paths, inspect and remove those specific files separately after backing them up; do not delete paths shared with other services. Removing a certificate file is unnecessary merely to reset a YAML reference to it.

Return to section 2 and run the foreground setup command. With the YAML absent, AdGuard presents its initial setup wizard; choose a new administrator password and configure DNS on port 5353 again. Recheck the trusted management address, ports and RAM data paths. Test DNS before restoring the startup task or DNS redirect.

To re-enable a retained task, move the disabled task back only if the .sh destination is unused. If you edited its startup rules, review them again. Alternatively install the supplied task using section 3. Do not leave two startup tasks for the same instance.

To undo the reset instead, stop the fresh instance, restore the backed-up YAML to its original path with mode 600, and rerun the reviewed task. The YAML backup alone does not restore deleted query history, downloaded data or external custom files.

## Stop filtering and recover stock DNS

Disable the IPv6 proxy profile first if enabled. Remove the owned IPv4 redirect jump **before** stopping AdGuard, then remove its DNS accepts and reserved chains. Substitute your actual management address, main subnet, interface and DNS port:

```sh
iptables -t nat -D PREROUTING -i br-lan -s 192.168.18.0/24 -d 192.168.18.1 -j AGH_DNS_REDIR
iptables -t nat -F AGH_DNS_REDIR
iptables -t nat -X AGH_DNS_REDIR
for proto in udp tcp; do
    iptables -D INPUT -d 192.168.18.1 -p "$proto" --dport 5353 -j AGH_DNS_LAN
done
iptables -F AGH_DNS_LAN
iptables -X AGH_DNS_LAN
```

Also remove the web jump/chain using the earlier instructions. If you added the old direct REDIRECT rules manually, remove those separately using their exact original arguments and -D. Do not delete unrelated rules.

Use the actual values you installed and remove any duplicates separately. Check the NAT rules afterward. Read `/tmp/adguard-home/server.pid`, verify that `/proc/PID/exe` resolves to your AdGuard binary, and send `TERM` only to that process. Rename the task so it cannot start at the next boot:

```sh
mv /configs/debug/startup-scripts/40-adguard-home.sh /configs/debug/startup-scripts/40-adguard-home.disabled
```

Remove any INPUT rules you explicitly added. Stock DNS should handle new queries once the redirects are gone; retry or reconnect clients with outstanding requests. Reboot clears RAM files, bind state and runtime firewall rules. Verify that ordinary DNS works and that AdGuard remains stopped with its task disabled.

### Completely remove the installation

If the IPv6 proxy profile is enabled, run its --disable command above first. Then remove the DNS redirects and INPUT rules you added, disable the startup task as above, and stop the verified AdGuard process cleanly. Confirm no instance remains before proceeding. Save the YAML off-device if wanted; the commands below delete all contents of the installation-specific directories. Inspect them first for custom files you want to retain.

```sh
ps w | grep '[A]dGuardHome'
# Continue only after confirming no AdGuard instance remains.
rm -f /configs/debug/startup-scripts/40-adguard-home.disabled
rm -rf /configs/debug/adguard-home /tmp/adguard-home
rm -f /tmp/40-adguard-home.sh
sync
```

Keep the shared dispatcher and unrelated tasks. Remove any AdGuard commands you separately added elsewhere. Stock DNS and DHCP were not replaced. Verify stock DNS, reboot, and verify AdGuard stays stopped. Alternatively retain the disabled task and configuration for later use.

For further reading, see the [official setup guide](https://github.com/AdguardTeam/AdGuardHome/wiki/Getting-Started) and [configuration reference](https://github.com/AdguardTeam/AdGuardHome/wiki/Configuration).
