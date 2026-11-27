#!/usr/bin/env python3
"""Synthetic-only offline tests for tutorial file handling. No router or HTTPS."""
import importlib.util,json,struct,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
s=importlib.util.spec_from_file_location("files",ROOT/"tutorials/download-firmware-without-installing/firmware-files.py");m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
class Tests(unittest.TestCase):
 def test_plain_encrypted_directory(self):
  for k in (1,5):self.assertEqual(m.entries(b"payload"+struct.pack(">IIII",k,0,7,12)+b"3RDP"),[(k,0,7)])
 def test_bad_footer(self):
  with self.assertRaises(ValueError):m.entries(b"not a firmware package")
 def test_bad_directory(self):
  for data in (b"3RDP",struct.pack(">I",100)+b"3RDP",b"x"+struct.pack(">I",1)+b"3RDP"):
   with self.subTest(data=data),self.assertRaises(ValueError):m.entries(data)
 def test_payload_overlaps_directory(self):
  with self.assertRaises(ValueError):m.entries(b"payload"+struct.pack(">IIII",5,0,8,12)+b"3RDP")
 def test_extract_no_overwrite(self):
  with tempfile.TemporaryDirectory() as t:
   p=Path(t)/"image";p.write_bytes(b"payload"+struct.pack(">IIII",5,0,7,12)+b"3RDP");out=Path(t)/"parts"
   result=m.extract(p,out);self.assertEqual(result["segments"][0]["type"],5)
   with self.assertRaises(FileExistsError):m.extract(p,out)
 def test_digest_mismatch(self):
  with tempfile.TemporaryDirectory() as t:
   p=Path(t)/"p";p.write_bytes(b"x");h=Path(t)/"h";h.write_bytes(b"x"*32)
   with self.assertRaises(ValueError):m.verify(p,h)
 def test_profile_preparation_without_key18(self):
  with tempfile.TemporaryDirectory() as t:
   t=Path(t);c=t/"capture";p={"url":"https://swupd.wifi.nokia.com","api_key":"SYNTHETIC","operatorcode":"TEST","countrycode":"eu","model":"Synthetic","curswversion":"TEST","mac":"00:00:00:00:00:01","sn":"SYNTHETIC_SERIAL"}
   c.write_text(json.dumps({"profile":p,"key18_status":608,"key18_hex":""}))
   m.prepare(c,t/"profile")
   with self.assertRaises(ValueError):m.prepare(c,t/"profile2",t/"key")
   self.assertFalse((t/"profile2").exists());self.assertFalse((t/"key").exists())
 def test_complete_key_no_newline(self):
  with tempfile.TemporaryDirectory() as t:
   t=Path(t);c=t/"capture";p={"url":"https://swupd.wifi.nokia.com","api_key":"SYNTHETIC","operatorcode":"TEST","countrycode":"eu","model":"Synthetic","curswversion":"TEST","mac":"00:00:00:00:00:01","sn":"SYNTHETIC_SERIAL"}
   c.write_text(json.dumps({"profile":p,"key18_status":0,"key18_hex":(b"SYNTHETIC"*8).hex()}))
   m.prepare(c,t/"profile",t/"key");self.assertEqual((t/"key").read_bytes(),b"SYNTHETIC"*8)
 def test_key_only_legacy_capture(self):
  with tempfile.TemporaryDirectory() as t:
   t=Path(t);c=t/"capture";c.write_text(json.dumps({"key18_hex":b"SYNTHETIC_KEY".hex()}))
   m.export_key(c,t/"key");self.assertEqual((t/"key").read_bytes(),b"SYNTHETIC_KEY")
if __name__=="__main__":unittest.main()
