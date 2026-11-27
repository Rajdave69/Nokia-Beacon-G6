#!/usr/bin/env python3
"""Offline staging-recorder tests. Linux/WSL for the local shell fixture."""
import base64,importlib.util,subprocess,tempfile,unittest
from unittest.mock import patch
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
spec=importlib.util.spec_from_file_location("capture",ROOT/"tutorials/download-firmware-without-installing/capture-acs-firmware.py");m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Socket:
 def __init__(self):self.sent=[]
 def sendall(self,data):self.sent.append(data)
class Tests(unittest.TestCase):
 def test_fragmented_negotiation(self):
  sock=Socket();t=m.Telnet(sock)
  self.assertEqual(t.decode(b"abc"+bytes([255,253])),b"abc")
  self.assertEqual(t.decode(bytes([31])+b"def"),b"def")
  self.assertEqual(sock.sent,[bytes([255,252,31])])
 def test_subnegotiation_and_literal_iac(self):
  t=m.Telnet(Socket())
  self.assertEqual(t.decode(bytes([255,250,24,1,255])),b"")
  self.assertEqual(t.decode(bytes([240])+b"A"+bytes([255,255])),b"A\xff")
 def test_open_descriptor_survives_unlink(self):
  with tempfile.TemporaryDirectory(prefix="acs-capture-test-") as td:
   source=Path(td)/"staged image";first=b"first\x00\xff"*4096;second=bytes(range(256))*300
   with source.open("wb") as writer:
    writer.write(first);writer.flush()
    proc=subprocess.Popen(["sh","-c",m.remote_command(str(source),"FIXTURE",3)],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    while proc.stdout.readline().strip()!=b"FIXTURE-BEGIN":
     if proc.poll() is not None:self.fail("Fixture exited before opening source")
    source.unlink();writer.write(second);writer.flush()
    output,err=proc.communicate(timeout=8)
   self.assertEqual(proc.returncode,0);self.assertEqual(err,b"")
   lines=output.splitlines();self.assertEqual(lines[-1],b"FIXTURE-END")
   actual=b"".join(base64.b64decode(line,validate=True) for line in lines[:-1] if line)
   self.assertEqual(actual,first+second)
 def test_retry_preserves_separate_attempts(self):
  class Stop:
   def is_set(self):return False
   def wait(self,seconds):pass
  with tempfile.TemporaryDirectory() as td:
   dest=Path(td)/"stage-0.bin";report={};calls=[]
   def fake(host,port,source,path,seconds,limit,stop,item):
    path.write_bytes(b"fragment-"+str(len(calls)).encode());calls.append(path)
    item.update(end_reason="connection_closed" if len(calls)==1 else "watch_time_elapsed")
   with patch.object(m,"capture",side_effect=fake):m.watch_source("fixture",2323,"/tmp/fixture",dest,20,1024,Stop(),report)
   self.assertEqual(len(report["attempts"]),2);self.assertEqual(calls[1].name,"stage-0-retry-1.bin")
   self.assertEqual(calls[0].read_bytes(),b"fragment-0");self.assertEqual(calls[1].read_bytes(),b"fragment-1")
 def test_stopped_watcher_does_not_connect(self):
  class Stop:
   def is_set(self):return True
  report={}
  with patch.object(m,"capture") as fake:m.watch_source("fixture",2323,"/tmp/fixture",Path("unused"),20,1024,Stop(),report)
  fake.assert_not_called();self.assertEqual(report["attempts"],[])
if __name__=="__main__":unittest.main()
