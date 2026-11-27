cd /tmp
printf '=== provider processes ===\n'
ps w | grep -E '[r]pcd|[n]uspd|[n]etifd|[p]rocd|[n]dk_appsd|[n]dk_wand|[u]ssa|[r]access'
printf '=== provider hashes ===\n'
sha256sum /sbin/nuspd /sbin/rpcd /usr/bin/ussa /usr/lib/libussa.so /usr/lib/libussa_ubus.so 2>/dev/null
printf '=== system info ===\n'
ubus -t 5 call system info '{}'
printf 'status=%s\n' "$?"
printf '=== loopback status ===\n'
ubus -t 5 call network.interface.loopback status '{}'
printf 'status=%s\n' "$?"
printf '=== ussa version ===\n'
ubus -t 5 call nokia.nwfa.ussa getVersionInfo '{}'
printf 'status=%s\n' "$?"
printf '=== usp software version ===\n'
ubus -s /var/run/ubus-session/ubus.sock -t 5 call usp.raw get '{"path":"Device.DeviceInfo.SoftwareVersion"}'
printf 'status=%s\n' "$?"
printf '=== complete ===\n'
