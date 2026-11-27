# Internal ubus map resources

`method-catalog.json` retains all116 live object names, broker IDs and1155 method schemas. `object-index.md` provides per-object navigation; many AMX methods repeat. Unknown types are not automatically JSON tables. One malformed unsubscribe advertisement is preserved verbatim with a parse-error field.

`live-captures.json` and `inventory-sections.json` retain complete normalized output. Raw/hex originals remain private; no secrets or session tokens were requested. The third capture records an unavailable-su guard, not a successful appService test. Root's four selected getters are the only method calls executed.

`profile-sources.json` fingerprints14 selected paths in each of3profiles, retaining complete script/config text. `startup-acl-sources.json` retains86 complete HJL source snapshots. Invalid UTF8 source bytes are explicitly escaped; complete original bytes remain at the pinned protected paths. `USSA-static-profile-tables.json` retains all native records/fieldtags; policy/malformed-advertisement evidence is separate. Literal leads are labelled leads rather than live process ownership.

`trace-index.json`, native `.txt` and call JSON retain8 exact bounded code windows. A window is not a complete function or call graph; constant annotations are heuristic. `retained-evidence.json` fingerprints42 complete private source/capture/exploratory files. The ignored shared alias map and original sources are required for local provenance validation; the companion Beacon9 validator uses the G6 alias helper when absent locally.

From the project root, offline:

```sh
python3 writeups/internal-ubus-management/resources/validate.py
```

`parse-catalog.py` accepts a retained capture JSON containing stdout and produces a catalogue; it performs no network operation. Retained shell scripts document executed scope and are not blanket authorization to invoke advertised controls. No relay, scan, eventsubscription, configurationwrite or command proxy was used. For the verified commands and limits, read the main writeup and complete knowledgebase.
