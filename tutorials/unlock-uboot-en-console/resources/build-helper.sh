#!/bin/sh
# Linux/WSL cross-build. The temporary DSO supplies link symbols only;
# the executable always uses the router's genuine libextfs.so at runtime.
set -eu
cd "$(dirname "$0")"
cc=${CC:-aarch64-linux-gnu-gcc}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
cat > "$work/extfs-link.c" <<'EOF'
int extfs_get(const char *name, void *buf, int len) { return -1; }
int extfs_set(const char *name, const void *buf, int len) { return -1; }
EOF
"$cc" -nostdlib -shared -fPIC -Wl,-soname,libextfs.so \
    "$work/extfs-link.c" -o "$work/libextfs.so"
for variant in glibc musl; do
    case "$variant" in
        glibc) loader=/lib/ld-linux-aarch64.so.1; output=set_ext_boot_pwd ;;
        musl) loader=/lib/ld-musl-aarch64.so.1; output=set_ext_boot_pwd-musl ;;
    esac
    "$cc" -O2 -Wall -Wextra -Wno-unused-parameter -fno-builtin \
        -fno-stack-protector -nostdlib -fPIE -pie \
        -Wl,-e,_start,--dynamic-linker,"$loader",-rpath,/lib:/usr/lib \
        set_ext_boot_pwd.c -L"$work" -lextfs -o "$work/$output"
    cp "$work/$output" "$output"
    chmod 700 "$output"
done
printf '%s\n' 'Built glibc and musl helpers; no firmware libraries included.'
