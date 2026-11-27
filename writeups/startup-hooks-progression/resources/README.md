# Startup-hook evidence

comparison.json retains twelve model/image profiles, build metadata, selected stock script hashes and line witnesses, rc symlinks and literal reference files. script-comparison.json is an independently collected script-only subset. script-paths.json records matching config script paths in init.d and usr/exe, including constructed prefixes.

selected-stock-scripts.json additionally retains all 56 selected source texts in one machine-readable artifact, including extensionless scripts. validation.json checks archive coverage and original-byte hashes.

Each profile directory contains complete stock startup, platform, wifi_fw_mount and commit_image scripts, plus post_script.sh where present. These are source evidence, not instructions to run them on the workstation or another model. No owner payload or password database is included.

Binary references are not proven callers. The post_app_script.sh library token remains separate from app_post_script.sh. Private root mappings and scanners are retained under ignored config-private/startup-hooks-progression; original firmware archives remain authoritative.
