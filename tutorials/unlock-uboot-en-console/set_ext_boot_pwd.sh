#!/bin/sh
# Run this launcher with sh; never pass an ELF binary to sh.
set -u
helper_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 1
if [ -e /lib/ld-musl-aarch64.so.1 ]; then
    variant=musl
    helper="$helper_dir/set_ext_boot_pwd-musl"
    other=set_ext_boot_pwd
    loader=/lib/ld-musl-aarch64.so.1
elif [ -e /lib/ld-linux-aarch64.so.1 ]; then
    variant=glibc
    helper="$helper_dir/set_ext_boot_pwd"
    other=set_ext_boot_pwd-musl
    loader=/lib/ld-linux-aarch64.so.1
else
    echo 'ERROR: neither supported AArch64 loader was found.' >&2
    echo 'Double-check the router architecture and firmware runtime before proceeding.' >&2
    exit 126
fi
if [ ! -f "$helper" ]; then
    echo "ERROR: this router needs the $variant binary: $helper" >&2
    echo "Double-check which binary you copied; $other is for the other runtime." >&2
    exit 127
fi
if [ ! -x "$helper" ]; then
    echo "ERROR: helper is not executable. Run: chmod 700 '$helper'" >&2
    exit 126
fi
"$helper" "$@"
status=$?
if [ "$status" -eq 127 ] || [ "$status" -eq 126 ]; then
    echo "ERROR: helper could not start (exit $status). A file that exists can report 'not found' when its ELF loader is missing." >&2
    echo "This router requires $variant ($loader). Double-check the binary; use the other build if you copied the wrong one." >&2
    echo 'If the build is correct, check libextfs.so/dependencies and transfer integrity. Do not symlink glibc and musl loaders.' >&2
fi
exit "$status"
