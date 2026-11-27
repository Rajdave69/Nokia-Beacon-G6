# Test LAN and Wi-Fi throughput with iperf3

## Introduction

How quickly can a computer exchange data with the router over Ethernet or Wi-Fi? `iperf3` measures throughput between a client and a server: the client sends test traffic, and both programs report how much was transferred. Running the server on the router gives you one fixed endpoint for comparing cables, Wi-Fi bands and locations.

This tutorial uses the `iperf3` already present on the examined Beacon 10 HomeOS 24.03 `KJL.K50p01` firmware. An included startup task starts it on the router's main LAN address and TCP port 5201 after each boot. The task also installs firewall rules for TCP and UDP on that port. UDP tests still need TCP for their control connection.

A result measures the path **to a process on the router**, including the router's CPU and network stack. It is not a direct measurement of internet speed or hardware-accelerated traffic forwarded between clients. A slow single-stream result does not, by itself, identify the wireless link or a physical port as the bottleneck.

The saved Beacon 10 binary and the helper were checked offline, including an isolated loopback test and policy/process fixtures. The startup task and LAN firewall policy have **not been installed or traffic-tested on the router**. Check the actual installed commands and validate access from your own LAN and other networks before relying on the policy. The [research record](../../knowledgebases/stock-iperf3.md) describes the test limits.

### What you will do

You will check the installed program and LAN, install the server task through the startup script system, and test traffic in both directions from a computer. You will then verify startup after reboot and learn how to stop or remove the server and its rules.

### What you need

- A privileged router shell and an independent way to regain access.
- An installed `iperf3` with the required server options and the included [60-iperf3-lan.sh](60-iperf3-lan.sh).
- The [startup script system](../setup-startup-script-system/README.md), with existing hooks reviewed.
- A trusted wired or main-Wi-Fi client with `iperf3` installed and a way to transfer the task to the router.
- The router's main LAN address and interface. Examples use `192.168.8.1` and `br-lan`; substitute the values for your setup.

> [!caution]
> The task changes the router's input firewall rules for TCP and UDP port 5201. Keep another management route available, review any existing listener or rules on that port, and test the access boundaries on your network.

---

## Steps

### 1. Check the server and network

On the router, run:

```sh
command -v iperf3
iperf3 --version
iperf3 --help
ip -4 addr show dev br-lan
netstat -lntup 2>/dev/null | grep ':5201'
command -v iptables iptables-restore ip6tables ip6tables-restore
```

The task expects `netstat`, both IPv4 and IPv6 firewall toolsets, and a version of `iperf3` supporting daemon, PID-file and logfile options. The saved Beacon 10 HomeOS 24.03 `KJL.K50p01` image includes iperf3 3.14; check a different build rather than assuming the same version is installed.

Identify the main-LAN bridge and its IPv4 address. The task discovers one global IPv4 address and prefix from `br-lan` at startup; if your trusted bridge has another name, edit `LAN_BRIDGE` in the task. It refuses to proceed when multiple global IPv4 addresses are found. If another server already uses port 5201, investigate and stop it through its existing management method before continuing. The task does not adopt or kill an unrelated server.

### 2. Install the startup task

First follow the [startup script system tutorial](../setup-startup-script-system/README.md). Transfer [60-iperf3-lan.sh](60-iperf3-lan.sh) to `/tmp/60-iperf3-lan.sh`, then inspect and check it:

```sh
cat /tmp/60-iperf3-lan.sh
sh -n /tmp/60-iperf3-lan.sh
```

Choose an unused destination. The following refuses to overwrite an existing task; if it fails, stop and review that file:

```sh
(set -C; cat /tmp/60-iperf3-lan.sh > /configs/debug/startup-scripts/60-iperf3-lan.sh)
chmod 600 /configs/debug/startup-scripts/60-iperf3-lan.sh
sync
```

The dispatcher invokes readable `.sh` files with `sh`, so an execute bit is not needed.

### 3. Start the server and check its policy

Run the installed task manually before testing a reboot:

```sh
sh /configs/debug/startup-scripts/60-iperf3-lan.sh
iptables -S IPERF3_LAN
ip6tables -S IPERF3_BLOCK6
cat /tmp/iperf3-lan/server.pid
netstat -lntp 2>/dev/null | grep ':5201'
```

A successful run reports the LAN address, port and managed process ID. The server binds to that IPv4 address; it does not listen on IPv6. The reserved IPv4 chain permits packets arriving through the configured bridge with a main-subnet source, then drops other traffic to the port. The IPv6 chain drops the port to prevent a separate dual-stack listener from bypassing that restriction. These are input rules for the router, not changes to forwarded client traffic.

Guest exclusion relies on guests being unable to spoof a main-subnet source. WAN, other subnets and routed Tailscale clients are not granted access by these rules. Confirm expected connections and denials from the actual networks before treating them as isolation. The task applies its firewall policy before checking for a conflicting server, so inspect and remove its rules using the removal step if installation fails.

The task can be rerun without accumulating its own duplicate rules. Firewall reloads may remove or reorder them; inspect and rerun the task after a reload. If the main LAN address changes, rerun it to update the policy and rebind its managed server. It does not continuously supervise the server or firewall.

### 4. Measure throughput from a client

From a trusted client, substitute the router's LAN address in each example. First send TCP traffic toward the router:

```sh
iperf3 -c 192.168.8.1 -p 5201 -t 10
```

To reverse the direction so the router sends:

```sh
iperf3 -c 192.168.8.1 -p 5201 -t 10 -R
```

Compare four parallel TCP streams if you want to see whether a single stream behaves differently:

```sh
iperf3 -c 192.168.8.1 -p 5201 -t 10 -P 4
```

For a controlled UDP test, start below the expected link capacity:

```sh
iperf3 -c 192.168.8.1 -p 5201 -u -b 100M -t 10
```

On Windows, use `iperf3.exe` with the same arguments. Compare wired and Wi-Fi tests under similar conditions, recording the direction, client, band and location. Check guest and WAN attempts separately if those boundaries matter to your setup.

### 5. Reboot and verify automatic startup

After the manual tests work, reboot with your recovery route available. Check `/tmp/startup-scripts.log`, the two firewall chains and the TCP listener, then repeat a client test. The task runs the server in daemon mode with a private PID file under `/tmp/iperf3-lan`; its normal server output goes to `/dev/null`, while client results appear on the client. A startup message alone does not prove the service remains reachable.

## Troubleshooting

If the task fails, inspect the startup log, LAN address, installed `iperf3` options and port ownership. To test a foreground server, first stop only the managed instance:

```sh
sh /configs/debug/startup-scripts/60-iperf3-lan.sh --stop
iperf3 -s -4 -B 192.168.8.1 -p 5201
```

Replace the example address, stop the diagnostic server with Ctrl+C, then rerun the startup task. `--stop` leaves the firewall policy and startup task in place. A stale launch lock or a PID belonging to another process needs inspection; do not use `killall iperf3` to resolve the conflict.

## Disable and remove

Rename the startup task so the dispatcher will not run it on the next boot, then use that same file to stop its managed server and remove its reserved rules:

```sh
mv /configs/debug/startup-scripts/60-iperf3-lan.sh /configs/debug/startup-scripts/60-iperf3-lan.disabled
sh /configs/debug/startup-scripts/60-iperf3-lan.disabled --remove
```

Verify the listener and rules are gone before deleting the disabled task if desired. The command does not uninstall `iperf3`, flush unrelated chains or stop an independently started diagnostic server. See the [official iperf3 manual](https://software.es.net/iperf/invoking.html) for the measurement options.
