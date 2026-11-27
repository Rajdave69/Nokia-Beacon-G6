#!/usr/bin/env python3
"""Offline repair of a captured G6 Nokia rootfs component using its NAND bank.
Never flashes, signs or invents an outer wrapper. Output must be a new directory.
"""
import argparse,hashlib,json,re,struct,zlib
from pathlib import Path
PEB=262144

def crc(data):return (zlib.crc32(data)^0xffffffff)&0xffffffff

def blocks(data):
    result={}
    for pos in range(0,len(data)-PEB+1,PEB):
        block=data[pos:pos+PEB]
        if block[:4]!=b'UBI#':continue
        if crc(block[:60])!=struct.unpack_from('>I',block,60)[0]:raise ValueError('Invalid UBI EC header CRC')
        vid,body=struct.unpack_from('>II',block,16)
        if not 64<=vid<body<PEB:raise ValueError('Invalid UBI geometry')
        h=block[vid:vid+64]
        if h[:4]!=b'UBI!':continue
        if crc(h[:60])!=struct.unpack_from('>I',h,60)[0]:raise ValueError('Invalid UBI VID header CRC')
        vol,lnum=struct.unpack_from('>II',h,8);seq=struct.unpack_from('>Q',h,40)[0]
        key=(vol,lnum)
        if key not in result or seq>result[key]['seq']:result[key]={'seq':seq,'block':block,'vid':vid,'body':body,'header':h,'offset':pos}
    return result

def table(data):
    vid,body=struct.unpack_from('>II',data,16);layout=data[body:PEB];vols=[]
    for i in range(128):
        rec=layout[i*172:(i+1)*172]
        if len(rec)!=172:break
        reserved=struct.unpack_from('>I',rec)[0]
        if not reserved:continue
        if crc(rec[:168])!=struct.unpack_from('>I',rec,168)[0]:raise ValueError('Invalid volume table CRC')
        if rec[12] not in (1,2):raise ValueError('Invalid volume type')
        vols.append({'id':i,'LEBs':reserved,'type':rec[12],'name':rec[16:144].split(b'\0')[0].decode('ascii')})
    return vols

def image_header(tag,payload,offset):
    tag=tag.encode('ascii')
    if len(tag)>32:raise ValueError('Tag too long')
    return b'NOKIA'+tag.ljust(32,b'\0')+hashlib.md5(payload).hexdigest().encode()+struct.pack('<II',len(payload),offset+77)

def regenerate_info(template,buildinfo):
    text=template.split(b'\xff',1)[0].decode('ascii');values={}
    for line in buildinfo.decode('ascii').splitlines():
        if '=' in line:
            k,v=line.split('=',1);values[k]=v
    active=False;lines=[]
    for line in text.splitlines():
        if line.startswith('['):active=line=='[software_version]'
        if active and '=' in line:
            k,_=line.split('=',1)
            if k not in values:raise ValueError('Buildinfo missing image-info field '+k)
            line=k+'='+values[k]
        lines.append(line)
    out=('\n'.join(lines)+'\n').encode('ascii')
    if len(out)>len(template):raise ValueError('Regenerated image metadata exceeds template length')
    return out.ljust(len(template),b'\xff')

def repair(capture_path,bank_path,out_path,template_path=None,buildinfo_path=None):
    captured=Path(capture_path).read_bytes();bank=Path(bank_path).read_bytes();out=Path(out_path)
    if out.exists():raise FileExistsError('Use a new output directory')
    if captured[:5]!=b'NOKIA' or captured[5:37].split(b'\0')[0]!=b'rootfs':raise ValueError('Expected initial Nokia rootfs record')
    size,start=struct.unpack_from('<II',captured,69);digest=captured[37:69].decode('ascii')
    if start!=77 or size%PEB or size<2*PEB or not re.fullmatch('[a-f0-9]{32}',digest):raise ValueError('Unsupported rootfs header')
    prefix=captured[start:min(start+size,len(captured))]
    if len(prefix)<3*PEB:raise ValueError('Capture lacks volume table and a payload template')
    available=blocks(bank);known=blocks(prefix);vols=table(prefix);mapping=[None,None]
    for vol in vols:mapping.extend((vol['id'],n,vol['type']) for n in range(vol['LEBs']))
    if len(mapping)*PEB!=size:raise ValueError('Reserved-volume layout does not match captured image size')
    templates={}
    for entry in known.values():
        if entry['header'][5]==1 and struct.unpack_from('>I',entry['header'],8)[0]<0x7fffefff:templates.setdefault(1,entry)
    if 1 not in templates:raise ValueError('Missing captured dynamic-volume header template')
    # Confirm all captured payload bytes correspond to the selected updated bank.
    for index,item in enumerate(mapping[2:],2):
        begin=index*PEB
        if begin>=len(prefix):break
        vol,lnum,kind=item
        if (vol,lnum) not in available:raise ValueError('Bank lacks captured volume/LEB')
        ref=available[(vol,lnum)];take=min(PEB,len(prefix)-begin)
        if take<ref['body']:continue
        observed=prefix[begin+ref['body']:begin+take]
        if observed!=ref['block'][ref['body']:take]:raise ValueError('Selected bank differs from captured payload')
    recovered=bytearray(prefix);ec=prefix[:64];recovered_from=[]
    for index in range(len(prefix)//PEB,len(mapping)):
        if (index+1)*PEB<=len(prefix):continue
        vol,lnum,kind=mapping[index]
        if kind!=1:raise ValueError('This helper repairs missing dynamic-volume tail blocks only')
        ref=available.get((vol,lnum))
        if ref is None:raise ValueError('Bank lacks missing volume/LEB')
        template=templates[1];block=bytearray(template['block']);vid=template['vid'];body=template['body']
        if body!=ref['body']:raise ValueError('Input and bank geometry differ')
        block[:64]=ec;struct.pack_into('>II',block,vid+8,vol,lnum);struct.pack_into('>I',block,vid+60,crc(block[vid:vid+60]));block[body:]=ref['block'][body:]
        skip=max(0,len(recovered)-index*PEB);recovered.extend(block[skip:]);recovered_from.append({'original_peb':index,'volume':vol,'LEB':lnum,'bank_peb':ref['offset']//PEB,'appended_bytes':PEB-skip})
    recovered=bytes(recovered)
    if len(recovered)!=size or hashlib.md5(recovered).hexdigest()!=digest:raise ValueError('Reconstruction failed the ORIGINAL component MD5; no output written')
    component=captured[:77]+recovered
    if not component.startswith(captured[:min(len(component),len(captured))]):raise ValueError('Capture prefix changed')
    report={'scope':'Offline reconstruction, no router writes/flash/install','original_upgrade_package_complete':False,'original_signature_available':False,'captured_rootfs_MD5':digest,'rootfs_original_MD5_matches':True,'captured_prefix_preserved':True,'rootfs_bytes':size,'appended_component_bytes':size-len(prefix),'volumes':vols,'tail_sources':recovered_from,'source_files':{'capture':str(capture_path),'bank':str(bank_path)},'artifacts':{}}
    artifacts={'root.mubi':recovered,'rootfs-component-repaired.bin':component}
    rebuilt=blocks(recovered)
    for vol in vols:
        entries=[rebuilt[(vol['id'],i)] for i in range(vol['LEBs'])];body=b''
        for entry in entries:
            n=struct.unpack_from('>I',entry['header'],20)[0] if vol['type']==2 else PEB-entry['body']
            body+=entry['block'][entry['body']:entry['body']+n]
        if body[:4]==b'hsqs':used=struct.unpack_from('<Q',body,40)[0]
        elif body[:4]==b'\xd0\x0d\xfe\xed':used=struct.unpack_from('>I',body,4)[0]
        else:used=len(body)
        if used>len(body):raise ValueError('Recovered volume length inconsistent')
        artifacts['volume-'+str(vol['id'])+'-'+vol['name']+'.bin']=body[:used]
    if template_path is not None:
        if buildinfo_path is None:raise ValueError('Regenerated metadata requires buildinfo')
        info=regenerate_info(Path(template_path).read_bytes(),Path(buildinfo_path).read_bytes())
        inner=component+image_header('imginfo',info,len(component))+info
        artifacts['image-info-REGENERATED.bin']=info;artifacts['inner-firmware-REGENERATED-METADATA-NO-SIGNATURE.bin']=inner
        report['metadata_status']='Regenerated from reference hardware table and captured buildinfo; not recovered original metadata'
        report['inner_status']='Complete inner record structure, no original outer wrapper/signature; not an original signed upgrade'
    out.mkdir(parents=True)
    for name,data in artifacts.items():
        with (out/name).open('xb') as f:f.write(data)
        report['artifacts'][name]={'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}
    (out/'reconstruction-report.private.json').write_text(json.dumps(report,indent=2)+'\n')
    (out/'README.txt').write_text('''The rootfs component was repaired from the updated NAND bank and matches the ORIGINAL captured MD5. Every captured prefix byte is retained. root.mubi includes FIT, Linux rootfs and Wi-Fi firmware.

The regenerated-metadata inner image contains a newly generated image-info record. Its original metadata and outer signature were NOT recovered. It is NOT the original signed WebUI/ACS upgrade package. No signature is fabricated or borrowed. No firmware was installed.

See reconstruction-report.private.json for checksums, inputs and byte provenance. Keep sources/report private because source paths may identify devices.
''')
    return report

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--capture',required=True);p.add_argument('--bank',required=True);p.add_argument('--out',required=True);p.add_argument('--image-info-template');p.add_argument('--buildinfo');a=p.parse_args()
    result=repair(a.capture,a.bank,a.out,a.image_info_template,a.buildinfo)
    print(json.dumps({k:result[k] for k in ['rootfs_original_MD5_matches','captured_prefix_preserved','rootfs_bytes','appended_component_bytes','original_upgrade_package_complete']},indent=2))
