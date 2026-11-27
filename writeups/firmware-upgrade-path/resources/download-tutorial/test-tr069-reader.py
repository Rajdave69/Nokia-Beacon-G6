#!/usr/bin/env python3
"""Synthetic-only tests for private live-credential capture decoding."""
import base64,importlib.util,json,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
s=importlib.util.spec_from_file_location("decode",ROOT/"tutorials/download-firmware-without-installing/decode-tr069-credentials.py");m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
class Tests(unittest.TestCase):
 def test_masked_and_wrapped_classification(self):
  self.assertEqual(m.classify(m.MARKER),"masked");self.assertEqual(m.classify("********"),"masked")
  wrapper=base64.b64encode(b"\xff"+b"S"*8+b"C"*16).decode();self.assertEqual(m.classify(wrapper),"encrypted_wrapper")
  self.assertEqual(m.classify("synthetic-secret"),"unmasked_string")
 def fixture(self):
  return {"method":"synthetic getter","fields":{k:{"status":0,"bytes":len(v.encode()),"value_hex":v.encode().hex()} for k,v in {"acs_url":"http://example.invalid/cwmp","acs_username":"synthetic-user","acs_password":"synthetic-secret"}.items()}}
 def test_exact_private_values_and_no_overwrite(self):
  with tempfile.TemporaryDirectory() as td:
   td=Path(td);src=td/"capture";src.write_text(json.dumps(self.fixture()));out=td/"private"
   summary=m.decode(src,out);self.assertNotIn("synthetic-secret",json.dumps(summary));self.assertEqual(json.loads(out.read_text())["acs_password"],"synthetic-secret")
   with self.assertRaises(FileExistsError):m.decode(src,out)
 def test_failed_getter_refuses_output(self):
  with tempfile.TemporaryDirectory() as td:
   td=Path(td);src=td/"capture";j=self.fixture();j["fields"]["acs_password"]["status"]=7;src.write_text(json.dumps(j))
   with self.assertRaises(ValueError):m.decode(src,td/"private")
   self.assertFalse((td/"private").exists())
 def test_length_mismatch_refuses_output(self):
  with tempfile.TemporaryDirectory() as td:
   td=Path(td);src=td/"capture";j=self.fixture();j["fields"]["acs_password"]["bytes"]+=1;src.write_text(json.dumps(j))
   with self.assertRaises(ValueError):m.decode(src,td/"private")
if __name__=="__main__":unittest.main()
