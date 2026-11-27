#!/usr/bin/env python3
"""Host-only lifecycle fixture: fake tracer, real disposable sleep target; no ptrace."""
import importlib.util,json,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
s=importlib.util.spec_from_file_location("stream",ROOT/"tutorials/download-firmware-without-installing/capture-acs-strace.py");m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
class Tests(unittest.TestCase):
 def test_terminal_lines_fit(self):
  body=m.remote_command("FIXTURE",7200).replace("; ",";\n")
  self.assertLess(max(map(len,body.splitlines())),900)
 def test_timer_terminates_only_tracer(self):
  with tempfile.TemporaryDirectory(prefix="acs-strace-lifecycle-") as td:
   td=Path(td);src=td/"fixture.c";fake=td/"strace-fixture"
   src.write_text('#include <stdio.h>\n#include <unistd.h>\nint main(void){puts("synthetic_call() = 0");fflush(stdout);for(;;)pause();}\n')
   subprocess.run(["cc",str(src),"-o",str(fake)],check=True,capture_output=True)
   target=subprocess.Popen(["sleep","20"])
   try:
    command=m.remote_command("FIXTURE",2).replace("$(pidof tr069client)",str(target.pid)).replace("/usr/bin/strace",str(fake)).replace("/tmp/acs-url-watch-20261120",str(td))
    proc=subprocess.Popen(["sh","-c",command],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    out,err=proc.communicate(timeout=8)
    self.assertIn(b"FIXTURE-BEGIN",out);self.assertIn(b"synthetic_call() = 0",out);self.assertIn(b"FIXTURE-END",out)
    self.assertIsNone(target.poll(),"The target must remain alive when the tracer is stopped")
   finally:
    target.terminate();target.wait(timeout=5)
if __name__=="__main__":unittest.main()
