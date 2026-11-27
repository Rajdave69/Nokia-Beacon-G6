#!/usr/bin/env python3
"""Original-runtime synthetic URL matcher test; no router or process scanning."""
import argparse,importlib.util,json,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4];TUTORIAL=ROOT/"tutorials/download-firmware-without-installing"
FIXTURE=r'''#define main observer_main
#include "SOURCE"
#undef main
int main(int argc,char **argv){
 if(argc!=2)return 2;FILE *out=fopen(argv[1],"w");if(!out)return 3;
 const unsigned char first[]="https://example.invalid/acs\0ftp://example.invalid/file.bin\0";
 discover(out,first,sizeof(first),0);discover(out,first,sizeof(first),1);
 const unsigned char partial[]="https://example.invalid/incomplete";
 discover(out,partial,sizeof(partial)-1,1);
 const unsigned char later[]="https://example.invalid/fw.bin?token=SYNTHETIC\0https://example.invalid/path\\escaped\0";
 discover(out,later,sizeof(later),2);return fclose(out)?4:0;
}
'''
def run(root,out):
 spec=importlib.util.spec_from_file_location("builder",TUTORIAL/"build-helper.py");b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)
 with tempfile.TemporaryDirectory(prefix="acs-url-test-") as td:
  td=Path(td);src=td/"fixture.c";src.write_text(FIXTURE.replace("SOURCE",str(TUTORIAL/"acs-url-watch.c")))
  b.build(root,td/"fixture",src)
  r=subprocess.run(["qemu-aarch64","-L",str(root),str(td/"fixture"),str(td/"urls.jsonl")],capture_output=True,timeout=15)
  assert r.returncode==0 and not r.stdout and not r.stderr
  rows=[json.loads(line) for line in (td/"urls.jsonl").read_text().splitlines()]
  assert len(rows)==4 and rows[0]["baseline"] is True and rows[2]["baseline"] is False
  assert not any("incomplete" in row["url"] for row in rows)
 result={"synthetic_matching":True,"deduplication":True,"partial_buffer_string_rejected":True,"json_escaping":True,"baseline_classification":True,"router_access":False}
 Path(out).write_text(json.dumps(result,indent=2)+"\n");print(json.dumps(result))
if __name__=="__main__":
 p=argparse.ArgumentParser();p.add_argument("--root",required=True);p.add_argument("--out",required=True);a=p.parse_args();run(Path(a.root),a.out)
