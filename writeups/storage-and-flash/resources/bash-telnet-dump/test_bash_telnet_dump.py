#!/usr/bin/env python3
"""Linux/WSL integration checks: real Expect + PTY, synthetic MTD files only."""
import os,subprocess,tempfile,unittest,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
SCRIPT=ROOT/'tutorials/dump-firmware/beacon-g6-dump-telnet-2323.sh'
FAKE=r'''#!/usr/bin/env python3
import os,sys,subprocess
from pathlib import Path
fixture=Path(os.environ['DUMP_FIXTURE'])
sys.stdout.write('fixture# ');sys.stdout.flush()
while True:
 line=sys.stdin.readline()
 if not line:break
 line=line.rstrip('\r\n')
 if line.startswith("sh <<'"):
  delimiter=line.split("'")[1];body=[]
  while True:
   x=sys.stdin.readline()
   if not x:sys.exit(0)
   x=x.rstrip('\r\n')
   if x==delimiter:break
   if len(x)>240:sys.stderr.write('Input line exceeds fixture terminal limit\n');sys.exit(2)
   body.append(x)
  body='\n'.join(body)+'\n'
  if os.environ.get('ECHO_ONLY'):sys.exit(0)
  if os.environ.get('FAIL_MTD'):body=body.replace('  base64 /dev/mtd0\n','  (exit 42)\n')
  if os.environ.get('OPENSSL_ONLY'):
   body=body.replace('command -v base64 >/dev/null 2>&1 && base64 </dev/null >/dev/null 2>&1','false')
   body=body.replace('command -v busybox >/dev/null 2>&1 && busybox base64 </dev/null >/dev/null 2>&1','false')
  body=body.replace('/proc/mtd',str(fixture/'proc-mtd')).replace('/dev/mtd',str(fixture/'mtd'))
  subprocess.run(['sh'],input=body.encode(),check=False)
  sys.stdout.write('fixture# ');sys.stdout.flush()
 elif line=='exit':break
'''
class Checks(unittest.TestCase):
 def run_fixture(self,scope='firmware',**extra):
  with tempfile.TemporaryDirectory(prefix='g6-dump-fixture-') as td:
   td=Path(td);bin=td/'bin';bin.mkdir();fixture=td/'fixture';fixture.mkdir();out=td/'out'
   telnet=bin/'telnet';telnet.write_text(FAKE);telnet.chmod(0o700)
   expected={}
   for n in range(12):
    blob=bytes(range(256))*16+bytes([n])*(n+1);(fixture/('mtd'+str(n))).write_bytes(blob);expected[n]=blob
   (fixture/'proc-mtd').write_text('dev: size erasesize name\n'+''.join(f'mtd{n}: {len(b):08x} 00040000 "region{n}"\n' for n,b in expected.items())+'mtd12: 00000004 00040000 "logical-alias"\n')
   # Repository may have been checked out with CRLF on Windows.
   script=td/'dump.sh';script.write_text(SCRIPT.read_text())
   env=dict(os.environ,PATH=str(bin)+':'+os.environ['PATH'],DUMP_FIXTURE=str(fixture),OUT=str(out),DUMP_SCOPE=scope,**extra)
   p=subprocess.run(['bash',str(script)],env=env,capture_output=True,text=True,timeout=45)
   if extra:
    if extra.get('OPENSSL_ONLY'):
     self.assertEqual(p.returncode,0,p.stderr);self.assertEqual((out/'mtd00_region0.bin').read_bytes(),expected[0]);return
    self.assertNotEqual(p.returncode,0);self.assertIn('Capture failed',p.stderr);self.assertTrue(list(out.glob('capture-error-*.log')));return
   self.assertEqual(p.returncode,0,p.stderr)
   included=list(range(12)) if scope=='full' else [0,1,2,3,4,5,6,7,9,10]
   for n in included:self.assertEqual((out/f'mtd{n:02d}_region{n}.bin').read_bytes(),expected[n])
   self.assertEqual(len(list(out.glob('mtd*.bin'))),len(included))
   self.assertTrue((out/'router-metadata.txt').read_text());self.assertIn('mtd12:',(out/'proc-mtd.txt').read_text())
   with zipfile.ZipFile(out/'beacon-g6-clean-dumps.zip') as z:self.assertIsNone(z.testzip());self.assertIn('SHA256SUMS.txt',z.namelist())
 def test_firmware_bytes_and_zip(self):self.run_fixture()
 def test_full_bytes_and_zip(self):self.run_fixture('full')
 def test_openssl_fallback(self):self.run_fixture(OPENSSL_ONLY='1')
 def test_remote_command_failure_is_reported(self):self.run_fixture(FAIL_MTD='1')
 def test_echoed_commands_do_not_complete_capture(self):self.run_fixture(ECHO_ONLY='1')
if __name__=='__main__':unittest.main()
