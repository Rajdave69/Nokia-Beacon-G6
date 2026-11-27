cd /tmp
printf '=== appService read-only comparison ===\n'
if command -v su >/dev/null 2>&1; then
su -s /bin/sh appService <<'UBUS_APP_READ'
cd /tmp
printf '=== effective UID ===\n'
id -u
printf '=== app default names ===\n'
ubus -t 5 list
printf '=== app system info ===\n'
ubus -t 5 call system info '{}'
printf 'app_system_status=%s\n' "$?"
printf '=== app session names ===\n'
ubus -s /var/run/ubus-session/ubus.sock -t 5 list
printf '=== app usp version ===\n'
ubus -s /var/run/ubus-session/ubus.sock -t 5 call usp.raw get '{"path":"Device.DeviceInfo.SoftwareVersion"}'
printf 'app_usp_status=%s\n' "$?"
UBUS_APP_READ
else
printf 'su unavailable; comparison not run\n'
fi
printf '=== complete ===\n'
