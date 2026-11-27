import importlib.util,tempfile,unittest,threading,struct,json,time,hashlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
sp=importlib.util.spec_from_file_location('watch',ROOT/'tutorials/download-firmware-without-installing/watch-upgrade.py');m=importlib.util.module_from_spec(sp);sp.loader.exec_module(m)
class Queue:
 def __init__(self):self.items=[]
 def offer(self,*args):self.items.append(args)
def message(body,head=b'HTTP/1.1 200 OK\r\nContent-Type: text/xml'):
 return head+b'\r\nContent-Length: '+str(len(body)).encode()+b'\r\n\r\n'+body
SOAP=b'<Envelope><Body><Download><FileType>1 Firmware Upgrade Image</FileType><URL>https://firmware.example/test.bin?a=1&amp;b=2</URL><Username>u</Username><Password>p</Password></Download></Body></Envelope>'
class Tests(unittest.TestCase):
 def setUp(self):self.tmp=tempfile.TemporaryDirectory();self.out=Path(self.tmp.name);self.queue=Queue();self.http=m.HTTPMessages(self.out,self.queue)
 def tearDown(self):self.tmp.cleanup()
 def test_soap_and_nonfirmware(self):
  self.http.payload('a',100,message(SOAP));self.assertEqual(self.queue.items[0][:1],('https://firmware.example/test.bin?a=1&b=2',));self.assertEqual(self.queue.items[0][2:],('u','p'))
  self.http.payload('b',10,message(SOAP.replace(b'1 Firmware Upgrade Image',b'3 Vendor Configuration File')));self.assertEqual(len(self.queue.items),1)
 def test_reorder_retransmit_persistent_http(self):
  data=message(SOAP);self.http.payload('a',99,b'',syn=True)
  self.http.payload('a',150,data[50:]);self.http.payload('a',100,data[:50]);self.http.payload('a',100,data[:50]);self.http.payload('a',100+len(data),message(SOAP));self.assertEqual(len(self.queue.items),2)
 def test_partial_overlap(self):
  data=message(SOAP);self.http.payload('a',99,b'',syn=True)
  self.http.payload('a',140,data[40:80]);self.http.payload('a',100,data[:60]);self.http.payload('a',180,data[80:])
  self.assertEqual(len(self.queue.items),1)
 def test_multipart_preserves_binary_ending(self):
  binary=bytes(range(256))+b'\r\n\x00\xff\r\n';boundary=b'boundary123'
  body=b'--'+boundary+b'\r\nContent-Disposition: form-data; name="file"; filename="../../x.bin"\r\nContent-Type: application/octet-stream\r\n\r\n'+binary+b'\r\n--'+boundary+b'--\r\n'
  data=message(body,b'POST /upgrade_web_app.cgi HTTP/1.1\r\nContent-Type: multipart/form-data; boundary="boundary123"')
  for i in range(0,len(data),7):self.http.payload('a',100+i,data[i:i+7])
  files=list(self.out.glob('*.bin'));self.assertEqual(len(files),1);self.assertEqual(files[0].read_bytes(),binary)
 def test_chunked(self):
  body=b'%x\r\n'%len(SOAP)+SOAP+b'\r\n0\r\n\r\n';data=b'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'+body
  for i in range(0,len(data),13):self.http.payload('a',100+i,data[i:i+13])
  self.assertEqual(len(self.queue.items),1)
 def test_pcap_sll1_sll2_ethernet(self):
  data=message(SOAP)
  tcp=struct.pack('!HHIIHHHH',80,40000,100,0,0x5018,8192,0,0)+data
  ip=struct.pack('!BBHHHBBH4s4s',0x45,0,20+len(tcp),1,0,64,6,0,b'\x01\x02\x03\x04',b'\x05\x06\x07\x08')+tcp
  for typ,link in [(1,b'\x00'*12+b'\x08\x00'),(113,b'\x00'*14+b'\x08\x00'),(276,b'\x08\x00'+b'\x00'*18)]:
   pkt=link+ip;pcap=struct.pack('<IHHIIII',0xa1b2c3d4,2,4,0,0,65535,typ)+struct.pack('<IIII',0,0,len(pkt),len(pkt))+pkt
   parser=m.Pcap(m.HTTPMessages(self.out,self.queue))
   for i in range(0,len(pcap),9):parser.feed(pcap[i:i+9])
  self.assertEqual(len(self.queue.items),3)
 def test_delays_and_dedup(self):
  clock=[0.];events=[];plan={'url_delay_seconds':60,'second_download_after_first_start_seconds':600}
  d=m.Downloads(self.out,plan,threading.Event(),lambda:clock[0],lambda j,n:events.append((n,clock[0])))
  d.offer('https://firmware.example/x.bin','test');d.offer('https://firmware.example/x.bin','duplicate')
  clock[0]=59;d.tick();self.assertEqual(events,[])
  clock[0]=60;d.tick();d.futures[-1].result();self.assertEqual(events,[(1,60)])
  clock[0]=659;d.tick();self.assertEqual(len(events),1)
  clock[0]=660;d.tick();d.futures[-1].result();self.assertEqual(events,[(1,60),(2,660)]);d.pool.shutdown()
 def test_no_start_on_import_and_url_validation(self):
  for url in ['ftp://x/file','https://u:p@x/file','http://localhost/a','https://x/a#frag']:
   with self.assertRaises(ValueError):m.safe_url(url)
  self.assertEqual(m.safe_url('https://firmware.example/x.bin?token=a'),'https://firmware.example/x.bin?token=a')
 def test_download_checks_and_no_redirects(self):
  import http.server,urllib.request
  payload=b'NOKIA'+bytes(range(256))*20
  class Handler(http.server.BaseHTTPRequestHandler):
   def do_GET(self):
    if self.path=='/redirect':
     self.send_response(302);self.send_header('Location','/firmware.bin');self.end_headers();return
    self.send_response(200);self.send_header('Content-Length',str(len(payload)));self.end_headers();self.wfile.write(payload)
   def log_message(self,*args):pass
  server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler);t=threading.Thread(target=server.serve_forever,daemon=True);t.start()
  # Only the isolated test directly calls the worker with its fixture URL.
  # The production offer path rejects loopback.
  plan={'max_download_mib':1};d=m.Downloads(self.out,plan,threading.Event())
  try:
   for ident,path in [('ok','/firmware.bin'),('redirect','/redirect')]:
    d.download({'id':ident,'url':'http://127.0.0.1:'+str(server.server_port)+path,'username':'','password':''},1)
   self.assertEqual((self.out/'ok-copy-1.bin').read_bytes(),payload)
   info=json.loads((self.out/'ok-copy-1.json').read_text());self.assertTrue(info['complete']);self.assertEqual(info['sha256'],hashlib.sha256(payload).hexdigest())
   self.assertFalse(json.loads((self.out/'redirect-copy-1.json').read_text())['complete']);self.assertFalse((self.out/'redirect-copy-1.bin').exists())
  finally:server.shutdown();server.server_close();d.pool.shutdown()
 def test_remote_script_scope(self):
  script=m.remote_script('/tmp/example',7200,'tcp and port 80','M')
  self.assertIn('PPid:',script);self.assertIn('trap cleanup EXIT',script)
  for bad in ['killall','saveenv','fw_setenv','/configs','strace']:self.assertNotIn(bad,script)
if __name__=='__main__':unittest.main()
