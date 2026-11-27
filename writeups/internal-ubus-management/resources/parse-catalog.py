#!/usr/bin/env python3
"""Parse retained ubus stdout losslessly. Does not connect to a router."""
import argparse,json,re
from pathlib import Path
def parse(stdout):
 text=re.sub(r'\x1b\[[0-9;]*[A-Za-z]','',stdout).replace('\r','');parts=re.split(r'^=== (.+?) ===\n',text,flags=re.M);sections=dict(zip(parts[1::2],parts[2::2]));catalog={}
 for bus in ['default','session']:
  objects=[];current=None
  for line in sections[bus+' schemas'].splitlines():
   m=re.fullmatch("'(.+)' @([0-9a-f]+)",line)
   if m:current={'object':m[1],'id':m[2],'methods':[]};objects.append(current);continue
   if current is not None and line.strip():
    m=re.match(r'\s*"([^"]+)":(.*)',line)
    if m:
     item={'name':m[1],'raw_schema':m[2]}
     try:item['schema']=json.loads(m[2])
     except json.JSONDecodeError as e:item['schema_parse_error']=str(e)
     current['methods'].append(item)
    else:current.setdefault('unparsed_lines',[]).append(line)
  catalog[bus]=objects
 return catalog
if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('capture',type=Path);p.add_argument('--out',required=True,type=Path);a=p.parse_args();d=json.loads(a.capture.read_text());a.out.write_text(json.dumps(parse(d['stdout']),indent=2)+'\n')
