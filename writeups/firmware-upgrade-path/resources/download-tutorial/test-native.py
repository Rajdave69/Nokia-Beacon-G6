#!/usr/bin/env python3
"""Linux/WSL. Private roots JSON maps labels to stock roots; report omits paths.
Original crypto/runtime, synthetic keys/data and mocked cfg/RI getters only.
"""
import argparse,hashlib,importlib.util,json,os,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4];TUTORIAL=ROOT/"tutorials/download-firmware-without-installing"
def run(roots):
 results=[]
 for label,root in roots.items():
  root=Path(root)
  with tempfile.TemporaryDirectory(prefix="ota-native-test-") as td:
   td=Path(td);build_file=td/"build-helper.py";build_file.write_bytes((TUTORIAL/"build-helper.py").read_bytes())
   source=(TUTORIAL/"firmware-helper.c").read_text();fixture=Path(__file__).with_name("native-encrypt-fixture.inc").read_text()
   source=source.replace("int main(int argc,char **argv){",fixture+"\nint main(int argc,char **argv){\n if(argc==5&&!strcmp(argv[1],\"fixture\"))return fixture(argv[2],argv[3],fixture_count(argv[4]));")
   (td/"firmware-helper.c").write_text(source)
   spec=importlib.util.spec_from_file_location("build",build_file);mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod);mod.build(root,td/"helper")
   command=["qemu-aarch64","-L",str(root),"-E","LD_LIBRARY_PATH="+str(root/"usr/lib")+":"+str(root/"lib"),str(td/"helper")]
   def invoke(args,cmd=command):
    r=subprocess.run(cmd+args,capture_output=True,timeout=60)
    assert r.returncode==0,(label,r.returncode,args[0],args[-1],r.stderr.decode())
    assert not r.stdout and not r.stderr
   key=td/"key";key.write_bytes(b"SYNTHETIC_FIRMWARE_KEY"*3)
   lengths=[1,15,16,17,1008,1023,1024,1025,19600]
   for length in lengths:
    cipher=td/("cipher-"+str(length));plain_file=td/("plain-"+str(length))
    invoke(["fixture",str(key),str(cipher),str(length)]);invoke(["decrypt",str(key),str(cipher),str(plain_file)])
    plain=bytes(i%251 for i in range(length));assert plain_file.read_bytes()==plain
    again=subprocess.run(command+["decrypt",str(key),str(cipher),str(plain_file)],capture_output=True);assert again.returncode!=0
   bad_key=td/"wrong-key";bad_key.write_bytes(b"SYNTHETIC_WRONG_KEY")
   bad_out=td/"wrong-output"
   failed=subprocess.run(command+["decrypt",str(bad_key),str(cipher),str(bad_out)],capture_output=True)
   # Wrong keys can theoretically yield valid padding, so the mandatory SHA-256
   # check remains the authority. This fixed fixture has invalid padding.
   assert failed.returncode!=0 and not bad_out.exists()
   mock=td/"mock";mock.mkdir();lib=mock/"libcfg.so"
   subprocess.run(["aarch64-linux-gnu-gcc","-shared","-fPIC","-fno-builtin","-nostdlib",str(Path(__file__).with_name("native-fixture.c")),"-o",str(lib)],check=True,capture_output=True)
   for name in ("libscfg.so","libsec_engine.so"):(mock/name).symlink_to(lib)
   mock_command=["qemu-aarch64","-L",str(root),"-E","LD_LIBRARY_PATH="+str(mock)+":"+str(root/"lib"),str(td/"helper")]
   invoke(["collect",str(td/"capture")],mock_command)
   capture=json.loads((td/"capture").read_bytes());assert capture["profile"]["countrycode"]=="eu";assert capture["profile"]["operatorcode"]=="TEST";assert capture["key18_hex"]==b"SYNTHETIC_FIRMWARE_KEY".hex()
   invoke(["key18",str(td/"key-capture")],mock_command)
   key_capture=json.loads((td/"key-capture").read_bytes());assert key_capture["key18_status"]==0 and key_capture["key18_hex"]==b"SYNTHETIC_FIRMWARE_KEY".hex()
   results.append({"runtime":label,"synthetic_payload_lengths":lengths,"wrong_key_rejected_and_partial_removed":True,"stock_crypto_roundtrip":True,"mocked_collection":True,"independent_key18_capture":True,"refuses_existing_decrypted_file":True,"secret_free_stdout_stderr":True,"live_router_access":False})
 return results
if __name__=="__main__":
 p=argparse.ArgumentParser(description=__doc__);p.add_argument("--roots",required=True);p.add_argument("--out",required=True);a=p.parse_args();r=run(json.loads(Path(a.roots).read_bytes()));Path(a.out).write_text(json.dumps(r,indent=2)+"\n");print(json.dumps(r,indent=2))
