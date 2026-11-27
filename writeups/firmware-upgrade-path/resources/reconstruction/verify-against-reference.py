#!/usr/bin/env python3
"""Validate reconstruction against an independently retained original G6 package.
Fixtures are supplied explicitly; only temporary local copies are changed.
"""
import argparse,importlib.util,tempfile,struct,json
from pathlib import Path
sp=importlib.util.spec_from_file_location('repair',Path(__file__).with_name('reconstruct-g6-upgrade.py'));repair=importlib.util.module_from_spec(sp);sp.loader.exec_module(repair)
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--inner',type=Path,required=True);p.add_argument('--bank',type=Path,required=True);p.add_argument('--buildinfo',type=Path,required=True);p.add_argument('--report',type=Path,required=True);a=p.parse_args()
 inner=a.inner.read_bytes();size,start=struct.unpack_from('<II',inner,69);end=start+size;info_start=end+77;info_size=struct.unpack_from('<I',inner,end+69)[0];info=inner[info_start:info_start+info_size];checks=[]
 with tempfile.TemporaryDirectory(prefix='g6-reconstruction-oracle-') as td:
  td=Path(td);template=td/'image.info';template.write_bytes(info)
  for i,missing in enumerate([3*repair.PEB+123,8*repair.PEB+131149]):
   capture=td/('capture-'+str(i));capture.write_bytes(inner[:end-missing]);out=td/('repaired-'+str(i));r=repair.repair(capture,a.bank,out,template,a.buildinfo)
   assert (out/'root.mubi').read_bytes()==inner[77:end]
   assert (out/'rootfs-component-repaired.bin').read_bytes()==inner[:end]
   assert (out/'inner-firmware-REGENERATED-METADATA-NO-SIGNATURE.bin').read_bytes()==inner
   checks.append('Reference full inner image byte-for-byte match at truncation '+str(i))
  capture=td/'capture-1';original=capture.read_bytes()
  bad=bytearray(original);bad[77+22*repair.PEB+8192+50]^=1;(td/'bad-prefix').write_bytes(bad)
  corrupt_bank=bytearray(a.bank.read_bytes());entry=repair.blocks(corrupt_bank)[(3,7)];corrupt_bank[entry['offset']+entry['body']+100]^=1;(td/'bad-bank').write_bytes(corrupt_bank)
  bad_digest=bytearray(original);bad_digest[37]=ord('0') if bad_digest[37]!=ord('0') else ord('1');(td/'bad-digest').write_bytes(bad_digest)
  for label,cap,bank in [('captured-prefix mismatch',td/'bad-prefix',a.bank),('missing-tail corruption',capture,td/'bad-bank'),('original checksum mismatch',td/'bad-digest',a.bank)]:
   dest=td/label.replace(' ','-')
   try:repair.repair(cap,bank,dest)
   except ValueError:pass
   else:raise AssertionError('Invalid input accepted: '+label)
   assert not dest.exists();checks.append('Rejected '+label+' before output creation')
 report={'scope':'Offline genuine-reference comparison and corruption rejection; no router/network access','checks':checks,'passed':len(checks),'all_passed':True}
 a.report.write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
if __name__=='__main__':main()
