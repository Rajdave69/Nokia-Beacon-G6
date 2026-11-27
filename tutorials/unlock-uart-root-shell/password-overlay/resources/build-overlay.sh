#!/bin/sh
# Linux/WSL: freestanding AArch64 executable; no glibc/musl loader required.
set -eu
cd "$(dirname "$0")"
cc=${CC:-aarch64-linux-gnu-gcc}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
"$cc" -O2 -Wall -Wextra -Werror -fno-builtin -fno-stack-protector \
    -fno-pie -no-pie -nostdlib -static -Wl,-e,_start \
    sec_cli_password2_overlay.c -o "$work/sec_cli_password2_overlay"
cp "$work/sec_cli_password2_overlay" ../sec_cli_password2_overlay
chmod 700 ../sec_cli_password2_overlay
printf '%s\n' 'Built static AArch64 sec_cli_password2_overlay.'
