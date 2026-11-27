cd /tmp
printf '=== build ===\n'
grep -E '^(IMAGEVERSION|SOFTWAREVERSION|BUILDDATE|HOMEOSVERSION)=' /etc/buildinfo
printf '=== ubus executables ===\n'
command -v ubus
sha256sum /bin/ubus /sbin/ubusd /usr/bin/raccess /usr/lib/libraccess.so /usr/bin/ussa_cli 2>/dev/null
printf '=== sockets ===\n'
ls -ld /var/run/ubus* /var/run/ubus-session/* 2>/dev/null
printf '=== processes ===\n'
ps w | grep -E '[u]busd|[r]access|[u]ssa|[l]cm-adapter|[a]mxrt|[c]fgmgr'
printf '=== default names ===\n'
ubus -t 5 list
printf '=== session names ===\n'
ubus -s /var/run/ubus-session/ubus.sock -t 5 list
printf '=== default schemas ===\n'
ubus -t 5 -v list
printf '=== session schemas ===\n'
ubus -s /var/run/ubus-session/ubus.sock -t 5 -v list
printf '=== complete ===\n'
