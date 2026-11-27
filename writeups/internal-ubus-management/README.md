# Mapping the Beacon's internal ubus management APIs

The G6 exposes a broad local management bus. It includes network configuration, Wi-Fi control, service management, application lifecycle and access to Nokia's TR-181 model. These interfaces offer more control than the telemetry protocols, although advertising a method does not establish that its implementation works or that an arbitrary caller may use it.

We enumerated the owner's running HJL.L91p01 G6 through its existing root shell. There are **two separate ubus brokers**:

| Socket | Objects | Advertised method entries | Main contents |
| --- | --- | --- | --- |
| `/var/run/ubus.sock` | 113 | 1,135 | Core services, USSA Wi-Fi, Nokia NDK networking, applications and command proxies. |
| `/var/run/ubus-session/ubus.sock` | 3 | 20 | `usp.raw`, `hlapi.event.notify`, `com.nokia.api.system`. |

Together these contain **372 distinct method names**. The larger entry count includes repeated generic methods on separate data-model objects. The [complete object index](resources/object-index.md) and [machine-readable catalogue](resources/method-catalog.json) retain every method and advertised argument schema.

No configuration, Wi-Fi, firewall or application setting was changed. No file was transferred to the router, no relay was started and no scan or event subscription was requested. Four selected root getters were invoked; a separate attempt to compare the appService account stopped because `su` was unavailable.

## Two brokers, several kinds of API

```mermaid
flowchart TD
    S[Existing authorized router shell] --> D[Default ubus socket]
    S --> C[Session ubus socket]
    D --> K[Core system, network, rpcd APIs]
    D --> W[USSA Wi-Fi abstraction]
    D --> N[Nokia NDK networking]
    D --> A[SoftwareModules and containers]
    D --> R[raccess structured proxy]
    C --> U[usp.raw / nuspd]
    U --> M[Nokia configuration data model]
    C --> H[Custom rpcd providers: commands and notifications]
```

These are Unix sockets, not newly discovered TCP ports. The previously found forwarding script is a relay utility, not evidence that the router exposes this bus remotely. We used the existing shell and did not enable it. The session bus here is the second **ubus** broker; it is separate from the D-Bus services used by ACI and ECD.

The running brokers are `/sbin/ubusd` and `/sbin/ubusd -s /var/run/ubus-session/ubus.sock`. Both socket nodes were root-owned with mode0666. That permits connecting at the filesystem layer, but says nothing by itself about broker ACLs, rpcd session permissions or a particular method's checks. Our successful calls used root. Access as another Linux user remains untested.

## What worked

These commands run inside an existing router shell:

```sh
ubus -t 5 call system info '{}'
ubus -t 5 call network.interface.loopback status '{}'
ubus -s /var/run/ubus-session/ubus.sock -t 5 call usp.raw get \
  '{"path":"Device.DeviceInfo.SoftwareVersion"}'
```

The first returned memory, load and uptime information. The second returned the loopback interface state. The third returned:

```json
{
  "parameters": [
    {
      "parameter": "Device.DeviceInfo.SoftwareVersion",
      "value": "3FE49996HJLL91"
    }
  ]
}
```

This gives us a practical JSON route into the local TR-181 model without parsing the WebUI. The same object advertises multi-value reads, instance enumeration, writes, object creation/deletion, operations and transactions. Only the single non-secret software-version read above was tested. A transaction method's name is not a verified persistence contract.

`nokia.nwfa.ussa.getVersionInfo` returned `{"return":0,"info":null}` with successful transport. That is not a useful version value in the CLI output. It also does not prove the native response contains no version data: some USSA fields are raw binary blobs which JSON output cannot describe directly. We have not decoded that reply on the wire.

## The useful management families

| Family | What is advertised | Current evidence |
| --- | --- | --- |
| `system`, `service` | System information, service instances/signals, reboot, watchdog and upgrade hooks. | System info tested; control operations not invoked. |
| `network.*` | Interface state, routes, interface up/down/renew, network reload and wireless status/control. | Loopback status tested; no reload or link change. |
| `uci` | Read/edit package configuration, changes, commit, apply, confirm and rollback. | Advertised. UCI is not automatically the authoritative Nokia TR-181 store. |
| `file`, `session`, `rpc-sys` | File operations/execution, RPC sessions, password/firmware/reset operations. | Advertised; no file execution, login, password or upgrade call. |
| `nokia.nwfa.ussa` | Channel/power, station state, steering requests, client blocking, scanning, radio capabilities and statistics. | All65 native HJL method records match live method names; selected binary serialization traced. |
| `nokia.ndk.rgwd.*`, `nokia.ndk.wand.*` | DHCP/DNS, NAT mappings, DMZ, firewall, QoS, filters, routes and WAN configuration. | Full advertisements retained; most packed argument layouts remain unresolved. |
| `nokia.pc.parentalcontrol` | Profiles, schedules, devices, URL/category rules. | Advertised; not invoked. |
| `SoftwareModules`, `Cthulhu`, `Rlyeh`, `Timingila` | Application install/start/stop, images, containers, resource and namespace configuration. | Covered in the [application-management writeup](../application-container-management/README.md); not retested here. |
| `map_agent`, `iwinfo`, metrics objects | EasyMesh messages, Wi-Fi measurements and device statistics. | Advertised. Scans and message-sending methods are actions, not inventory reads. |

Generic AMX methods such as `_get`, `_set`, `_add`, `_del` and `_exec` repeat across many application objects. A registered instance name does not establish a populated or running application; earlier lifecycle research already encountered stale registered paths.

## USSA is closer to the Wi-Fi implementation

The `ussa` process supplies `nokia.nwfa.ussa`. Its native method table has65 entries matching the live listing. Its client library communicates through ubus even where an old diagnostic string says “dbus”.

The channel interface illustrates why listing alone is insufficient:

```text
getChannel: band = Integer
setChannel: band = Integer, data = (unknown)
```

The native policy defines `band` as blobmsg type5 and `data` as type0, `BLOBMSG_TYPE_UNSPEC`. The stock client sends **eight raw bytes** for `data`. It is not a normal nested JSON object that can be reconstructed from the CLI's two argument names. We traced this serialization without invoking a setter. The later [wireless handoff](resources/wireless-followup/README.md) decodes the eight-byte structure and band/width labels. Actual driver effects and persistence remain untested.

The captured versions differ:

| Profile | Native USSA methods | Difference from G6 HJL |
| --- | --- | --- |
| G6 IJL.J03 | 62 | Lacks `getBstaConnectInfo`, `setEventReportPolicy`, `publicDebug`. |
| G6 HJL.L91 | 65 | Matches the live listing. |
| Beacon9 JJM.K44 | 68 | Adds `getAssocFrameListV2`, `getCACActiveChannelList`, `getRadioCACCapability`. |

These are actual method-table comparisons, not just strings. They do not establish live Beacon9 behavior or identical request layouts across builds, nor separate every hardware difference from release changes.

## Two command interfaces with different roles

`raccess.command` accepts a `payload` table. The matching native library contains a structured resource/method/headers/data path using libcurl and CGI-specific handling. The daemon also has a non-CGI branch which is not fully mapped. This is not evidence of a general shell-command field. The library first loads its configuration; the referenced `/usr/config/lraccess.conf` is absent in the selected stock roots. We did not query its live contents or invoke the proxy, so successful forwarding is unverified.

On the session bus, `com.nokia.api.system.command` is backed by a shipped rpcd shell provider. Its whitelist is:

```text
uptime free date conntrack
iptables ip6tables iptables-save ip6tables-save
iptables-restore ip6tables-restore
```

The provider has argument checks and firewall-chain bookkeeping. It creates temporary output/error files, and one error branch reruns the command to obtain an exit status. It is therefore inappropriate to treat every whitelisted command as a passive read or assume one request means one execution. We did not call it. The complete script is retained in the source evidence.

`hlapi.event.notify` is a configuration-notification bridge. Its saved code references LAN-device-map and speed-test objects and corresponding event fields. Subscription changes were not tested. One unsubscribe advertisement is malformed JSON; the native policy has a third entry with a null name. The catalogue preserves the raw line instead of inventing an argument to repair it.

## Permissions and fleet use

There are two relevant ACL layers in the saved files: broker declarations in `/usr/share/acl.d`, and rpcd session ACLs in `/usr/share/rpcd/acl.d`. The broker files declare appService access to selected Wi-Fi and management operations. The unauthenticated rpcd ACL grants session access/login checks; it does not establish general anonymous router management. The exact declarations and packaged rpcd login settings are retained, with no login attempted.

For fleet inventory, the tested starting point is an existing authorized management connection running selected local getters, recording each router's build, bus and result status. Use the catalogue to discover the right object, then verify its argument encoding and effects. For writes, establish whether the authoritative setting lives in Nokia's configuration model, UCI, or temporary driver state before applying it across devices.

The full schemas, selected source/native evidence, complete normalized captures and offline validator are in [the resources](resources/README.md). Ten freshly measured executable/library hashes match the saved HJL profile. Provider attribution is strongest for the inspected USSA, raw-USP and custom rpcd paths; we have not bound every one of the116 objects to a live process through broker peer credentials.

The [wireless-tools investigation](../wireless-tools/README.md) now adds driver/AP-daemon state,17shipped utilities per profile and full vendor XML catalogues. The same follow-up recovers the NDK `{api,in}` / `{api,out,ret}` envelope inside the ubus strings. No setter or NDK JSON request was executed.
