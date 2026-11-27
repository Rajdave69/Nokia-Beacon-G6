#!/bin/sh
SEC_CLI="$(command -v sec_cli 2>/dev/null)"

if [ -z "$SEC_CLI" ]; then
    for p in \
        /usr/bin/sec_cli \
        /usr/sbin/sec_cli \
        /sbin/sec_cli \
        /bin/sec_cli
    do
        if [ -e "$p" ]; then
            SEC_CLI="$p"
            break
        fi
    done
fi

if [ -n "$SEC_CLI" ] &&
   [ -x /configs/debug/uart-root-shell/sec_cli_password2_overlay ]
then
    rm -f "$SEC_CLI"

    cp /configs/debug/uart-root-shell/sec_cli_password2_overlay \
       "$SEC_CLI"

    chmod 755 "$SEC_CLI"
fi
