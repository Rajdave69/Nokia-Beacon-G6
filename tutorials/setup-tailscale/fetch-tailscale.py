"""Workstation-only: fetch a pinned official ARM64 release, verify, extract two files."""
import argparse,hashlib,io,json,re,tarfile,urllib.request
from pathlib import Path
a=argparse.ArgumentParser();a.add_argument("version");a.add_argument("--output",type=Path,default=Path("."));args=a.parse_args()
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",args.version):a.error("Choose an explicit stable X.Y.Z version from pkgs.tailscale.com/stable/")
name=f"tailscale_{args.version}_arm64"
url=f"https://pkgs.tailscale.com/stable/{name}.tgz"
reply=urllib.request.urlopen(url+".sha256",timeout=60).read().decode().split()
expected=reply[0] if reply else ""
if not re.fullmatch("[a-fA-F0-9]{64}",expected):raise SystemExit("Unexpected checksum response")
body=urllib.request.urlopen(url,timeout=180).read()
if hashlib.sha256(body).hexdigest().lower()!=expected.lower():raise SystemExit("SHA256 mismatch; nothing extracted")
archive=tarfile.open(fileobj=io.BytesIO(body),mode="r:gz")
files={}
for filename in ["tailscale","tailscaled"]:
 member=archive.getmember(name+"/"+filename)
 if not member.isfile() or member.size>128*1024*1024:raise SystemExit("Unexpected archive member")
 data=archive.extractfile(member).read()
 if data[:4]!=b"\x7fELF" or data[4:6]!=b"\x02\x01" or int.from_bytes(data[18:20],"little")!=183:raise SystemExit("Not an ARM64 little-endian ELF")
 files[filename]=data
dest=args.output/name;dest.mkdir(parents=True,exist_ok=False)
for filename,data in files.items():
 f=dest/filename;f.write_bytes(data);f.chmod(0o700)
(dest/"download.json").write_text(json.dumps({"version":args.version,"url":url,"archive_sha256":expected,"binaries":{n:{"bytes":len(d),"sha256":hashlib.sha256(d).hexdigest()} for n,d in files.items()}},indent=2)+"\n")
print("Verified binaries:",dest.resolve());print("Unpacked total:",sum(map(len,files.values())),"bytes; check persistent storage before copying.")
