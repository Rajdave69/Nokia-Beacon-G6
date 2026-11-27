#!/bin/sh
# Workstation/WSL only; builds from pinned upstream sources. Never run on router.
set -eu
[ "$#" = 2 ] || { echo 'Usage: sh build-minimal.sh NEW_LINUX_WORK_DIR NEW_OUTPUT_DIR' >&2; exit 1; }
WORK=$1
OUT=$2
case "$WORK:$OUT" in /*:/*) ;; *) echo 'Use absolute Linux paths.' >&2; exit 1 ;; esac
[ ! -e "$WORK" ] && [ ! -e "$OUT" ] || { echo 'Work and output directories must be new.' >&2; exit 1; }
REV=fb3b9b2964ace04490fbd65d4f26a0eaf362131f
SOURCE_SHA=72674412e0bda54f77184a2a02071a5204cae056f9b2ee22559191a0c944a633
KEEP=cli,netstack,advertiseexitnode,nattraversal,portmapper,listenrawdisco,dns,health,debug,usermetrics,clientmetrics,ipnbus,unixsocketidentity,tailnetlock,bakedroots,gro,routecheck,cachenetmap,dnsresolvecache,connreject
mkdir -p "$(dirname "$WORK")" "$(dirname "$OUT")"
mkdir "$WORK" "$OUT"
WORK=$(cd "$WORK" && pwd)
OUT=$(cd "$OUT" && pwd)
curl --proto '=https' -fL --retry 2 "https://codeload.github.com/tailscale/tailscale/tar.gz/$REV" -o "$WORK/source.tar.gz"
printf '%s  %s\n' "$SOURCE_SHA" "$WORK/source.tar.gz" | sha256sum -c -
tar -xzf "$WORK/source.tar.gz" -C "$WORK"
cd "$WORK/tailscale-$REV"
export GOTOOLCHAIN=local CGO_ENABLED=0 GOMAXPROCS=4 TS_USE_GOCROSS=0
TAGS=$(GOOS=linux GOARCH=amd64 ./tool/go run ./cmd/featuretags --min --add="$KEEP")
printf '%s\n' "$KEEP" > "$OUT/features-kept.txt"
printf '%s\n' "$TAGS" > "$OUT/build-tags.txt"
./tool/go version > "$OUT/toolchain.txt"
export GOOS=linux GOARCH=arm64 GOARM64=v8.0
./tool/go build -mod=readonly -buildvcs=false -trimpath -tags="$TAGS"  -ldflags="-s -w -buildid= -X tailscale.com/version.shortStamp=1.104.7 -X tailscale.com/version.longStamp=1.104.7-homeos-minimal-r1 -X tailscale.com/version.gitCommitStamp=$REV"  -o "$OUT/tailscaled" ./cmd/tailscaled
ln -s tailscaled "$OUT/tailscale"
cp LICENSE "$OUT/LICENSE"
./tool/go version -m "$OUT/tailscaled" > "$OUT/build-info.txt"
(cd "$OUT" && sha256sum tailscaled > SHA256SUMS)
printf 'Built reduced combined binary in %s\n' "$OUT"
