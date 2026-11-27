# Ubus to wireless handoff: completed static format/envelope work

This follow-up resolves two items from the first ubus map: the main USSA channel blob layout and the Nokia NDK JSON envelope. It does not claim complete semantics for every advertised method or live write verification.

`channel-layout.json` retains the8-byte payload layout, exact CLI width conversion and band labels. Stock constructor5ba8..5c78 zeroes8bytes, stores channel at+0 and enum at+4; it calls ussa_setChannel at5c4c. Getter5c78..5d18 prints after the API call without testing its return there. Enum bands0..5 are distinct from ECD frequency bitmasks. Getter numeric widths are20,40,80,160,-1,320,320. No setter executed; the new live USSA getters were skipped by the timeout-availability guard.

`json-envelope.json` records outer ubus inJsonMsg/outJsonMsg strings, inner request {api,in}, and inner reply {api,out,ret}. Wrapper return and inner ret are separate result layers. The apps/wan wrappers call rcsd_ndk_sync_invoke, which resolves the registered interface's ndkInvoke callback. App initialization binds that callback to rjson_process_ndk_method; libnatf's builder/parser establishes the fields. This is static protocol recovery; no NDK JSON request was invoked and method-specific inputs, permission and persistence remain untested.

`trace-index.json` pins18 exact native windows/1150instruction rows and `sources.json` fingerprints their7source ELFs. Some windows cross function boundaries; annotations are heuristic. `retained-evidence.json` references all43 complete private exploratory originals. The earlier n_bus descriptor's word+0x20 was initially called a policy pointer; its interpretation was not established, and is retained as uninterpreted rather than decoded as struct ubus_method.

NWAL nwal_setRadioCurChannel reaches an optional driver callback through a radio object; missing object/callback returns-1. A discovered caller belongs to scan/channel-maintenance code, not a completed proof of the ubus setter's particular receiver path. The setter-to-driver binding and actual RF/persistence behavior stay open. Getter call windows originally reused a filename; all address-indexed windows were regenerated from pinned originals for the public record.

The shared invoke implementation was found under `/lib/libndk_rgw_cs_d.so`, after the initial `/usr/lib` search found no definition. No empty imported-symbol body is interpreted as a stub. Original G6/B9 ubus catalogues and live captures are unchanged.

Validation is included in `writeups/wireless-tools/resources/validate.py`; it runs offline only. No new relay, API daemon, helper transfer or configuration change was needed.
