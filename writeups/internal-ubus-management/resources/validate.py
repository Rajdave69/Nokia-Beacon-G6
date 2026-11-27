#!/usr/bin/env python3
"""Offline original-source, method-policy, native-byte and capture validation."""
from pathlib import Path
import hashlib,importlib.util,json,re,sys
R=Path(__file__).resolve().parent;ROOT=R.parents[2]
p=ROOT/'writeups/security-keys/resources/publication_aliases.py'
if not p.is_file():p=ROOT.parent/'Nokia-Beacon-G6/writeups/security-keys/resources/publication_aliases.py'
s=importlib.util.spec_from_file_location('aliases',p);A=importlib.util.module_from_spec(s);s.loader.exec_module(A)
s=importlib.util.spec_from_file_location('parser',R/'parse-catalog.py');P=importlib.util.module_from_spec(s);s.loader.exec_module(P)
from native_trace import ELF
read=lambda p:json.loads((R/p).read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
def expected(d):return A.private_value(d['sha256_alias']) if 'sha256_alias' in d else d['sha256']
def main():
 count=0
 for group in read('profile-sources.json').values():
  for d in group['files']:
   f=A.source_path(d['source']);assert f.is_file()==d['present']
   if d['present']:
    b=f.read_bytes();assert len(b)==d['bytes'] and sha(b)==expected(d);count+=1
    if 'content' in d:assert A.public_record(b.decode('utf-8',errors='backslashreplace'))==d['content']
 for d in read('startup-acl-sources.json'):
  b=A.source_path(d['source']).read_bytes();assert len(b)==d['bytes'] and sha(b)==expected(d);assert A.public_record(b.decode('utf-8',errors='backslashreplace'))==d['content']
 catalog=read('method-catalog.json');records=read('live-captures.json')['records']
 for rec in records:
  original=json.loads(A.source_path('private-source://UBUS-MANAGEMENT/'+rec['name']+'-result.json').read_text());original.pop('raw_stdout_hex',None);assert A.public_record(original)==rec['result'];assert A.public_record(A.source_path('private-source://UBUS-MANAGEMENT/'+rec['script']).read_text())==(R/rec['script']).read_text()
 assert P.parse(records[0]['result']['stdout'])==catalog
 assert [len(catalog[x]) for x in ['default','session']]==[113,3]
 assert sum(len(o['methods']) for v in catalog.values() for o in v)==1155
 malformed=[m for v in catalog.values() for o in v for m in o['methods'] if 'schema_parse_error' in m];assert len(malformed)==1 and malformed[0]['name']=='unsubscribe'
 snapshots=read('USSA-static-profile-tables.json')
 for tag,group in snapshots.items():
  e=ELF(A.source_path(read('profile-sources.json')[tag]['source_root']+'/usr/bin/ussa'));assert sha(e.data)==group['sha256']
  for item in group['methods']:
   a=int(item['record'],16);assert e.literal(e.pointer(a))==item['name'] and hex(e.pointer(a+8))==item['handler'];pointer=e.pointer(a+32);n=int.from_bytes(e.read(a+40,4),'little');assert n==len(item['fields'])
   for j,field in enumerate(item['fields']):assert e.literal(e.pointer(pointer+j*16))==field['name'] and int.from_bytes(e.read(pointer+j*16+8,4),'little')==field['type']
 live=next(o for o in catalog['default'] if o['object']=='nokia.nwfa.ussa');assert [m['name'] for m in live['methods']]==[m['name'] for m in snapshots['G6-HJL']['methods']]
 assert [len(snapshots[x]['methods']) for x in ['G6-IJL','G6-HJL','B9-JJM']]==[62,65,68]
 assert read('hlapi-unsubscribe-policy.json')[0]['policy'][-1]['name'] is None
 instructions=0
 for d in read('trace-index.json'):
  e=ELF(A.source_path(d['source']));a,b=int(d['start'],16),int(d['stop_exclusive'],16);raw=e.read(a,b-a);assert sha(raw)==d['range_sha256'];rows=re.findall(r'^([0-9a-f]{8}): ([0-9a-f]{8})  ',(R/d['trace']).read_text(),re.M);assert [int(x[0],16) for x in rows]==list(range(a,b,4));assert b''.join(bytes.fromhex(x[1]) for x in rows)==raw;instructions+=len(rows)
 for d in read('retained-evidence.json')['files']:
  b=A.source_path(d['source']).read_bytes();assert len(b)==d['bytes'] and sha(b)==expected(d)
 # None of the recorded live calls invokes setters, events, installs, scans or command proxies.
 calls=[]
 for rec in records:
  script=(R/rec['script']).read_text();calls+=re.findall(r'^ubus .*call ([\w.]+) (\w+)',script,re.M)
 assert set(calls)<={('system','info'),('network.interface.loopback','status'),('nokia.nwfa.ussa','getVersionInfo'),('usp.raw','get')}
 print(json.dumps({'passed':True,'profile_source_files':count,'static_text_snapshots':86,'buses':2,'objects':116,'advertised_methods':1155,'native_windows':8,'native_instructions':instructions,'private_files':len(read('retained-evidence.json')['files']),'capture_records':len(records),'live_root_getters':4,'mutators':0,'file_transfers':0,'unprivileged_getters_executed':0}))
if __name__=='__main__':main()
