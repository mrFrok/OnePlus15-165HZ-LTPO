#!/usr/bin/env python3
"""Replay an independently obtained OTA against the unpacked release entrypoints.
Private inputs: refresh.xml, adfr.xml, dtbo.img, HAL.so, msm_drm.ko,
surfaceflinger, vrr.json and Android props.json. No OEM files are included or transmitted.
"""
import argparse, hashlib, json, shutil, tempfile, os
from pathlib import Path
import integration as h
p=argparse.ArgumentParser(description=__doc__);p.add_argument('inputs',type=Path)
p.add_argument('--expect',required=True,help='expected refresh/ADFR2 qualification, e.g. schema/exact')
p.add_argument('--host-helper',type=Path,help='host architecture build of the exact shipped semantic checker')
p.add_argument('--future',action='store_true',help='simulate benign future OTA XML + ELF metadata drift; require real helper')
p.add_argument('--break-driver',action='store_true',help='simulate genuinely incompatible driver, expect app-only after observed mode')
p.add_argument('--observed-165',action='store_true',help='simulate a successful booted internal 165-Hz observation; not a physical measurement')
a=p.parse_args();d=a.inputs
h.A=(d/'refresh.xml').read_bytes();h.B=(d/'adfr.xml').read_bytes()
assert h.A.startswith(b'<') and h.B.startswith(b'<'), 'clean readable XML required'
props=json.loads((d/'props.json').read_text())
assert isinstance(props,dict) and {'ro.build.fingerprint','ro.build.display.id','ro.boot.slot_suffix','ro.boot.dtbo_idx'}<=props.keys()
props={**props,'sys.boot_completed':'1'}
if a.future:
 assert a.host_helper
 model=props['ro.product.model'];dev=props['ro.product.device'];inc='future-compatible-fixture'
 props.update({'ro.build.version.incremental':inc,'ro.build.display.id':model+'_17.8.9.999(EX01)','ro.build.version.ota':model+'_11.Z.999_fixture','ro.build.fingerprint':f'OnePlus/{model}/{dev}:17/CP2A.test/{inc}:user/release-keys'})
 h.A=h.A.replace(b'<refresh_rate_config version="',b'<refresh_rate_config version="')+b'\n'
 h.B=h.B.replace(b'<version>20250925</version>',b'<version>20990909</version>')
def digest(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
with tempfile.TemporaryDirectory(prefix='ltpo-ota-replay-') as td:
 f=h.FW(Path(td),props,dtbo=(d/'dtbo.img').read_bytes())
 f.env['TEST_REAL_ARTIFACTS']='1'
 if a.host_helper:
  dst=f.tree/'native/driver-abi'
  shutil.copyfile(a.host_helper,dst);dst.chmod(0o755)
 for source,fixture in [('vendor/lib/modules/msm_drm.ko','msm_drm.ko'),('odm/lib64/libdisplayadfr2minfps_qcom.so','HAL.so'),('system/bin/surfaceflinger','surfaceflinger')]:
  assert (d/fixture).stat().st_size>4096
  raw=(d/fixture).read_bytes()
  # Bytes after ELF section/segment data do not change executable semantics.
  # For the non-identical build the real native checker, not a mock SHA,
  # must decide whether its critical implementation still matches.
  if a.future: raw+=b'\nsynthetic-future-nonloaded-note'
  if a.break_driver and fixture=='msm_drm.ko':raw=b'incompatible driver fixture'
  h.write(f.u/source,raw)
 # Replace synthetic observed capabilities with either supplied explicit assumption
 # or no observation at all: we don't infer physical refresh from an OTA.
 if not a.observed_165:
  mock=(f.b/'dumpsys').read_text();i=mock.index('     display)');j=mock.index(';;',i)+2
  (f.b/'dumpsys').write_text(mock[:i]+'     display) exit 94 ;;'+mock[j:])
 # Synthetic app inventory, not private app records from a device. Exercise
 # the actual APK inventory/add-camera flow over this ROM's REAL factory XML.
 h.write(f.u/'data/system/packages.list',"com.example.chess 11001 0 /data/user/0/com.example.chess default none 0 1 1 @null\ncom.example.viewfinder 11102 0 /data/user/0/com.example.viewfinder default none 0 2 1 @null\n")
 h.write(f.u/'camera-dump',"Packages:\n  Package [com.example.viewfinder] (1):\n    requested permissions:\n      android.permission.CAMERA\n    User 0: installed=true\nShared users:\n")
 vrr=(d/'vrr.json').read_bytes();assert vrr.strip()[:1] in (b'{',b'[');h.write(f.u/'my_product/etc/oplus_vrr_config.json', vrr if not a.future else json.dumps(json.loads(vrr),indent=2,sort_keys=True).encode())
 i=f.install();print(i.stdout.strip())
 assert i.returncode==0 and 'native17' in i.stdout and f.nomutate()
 r=f.boot();assert r.returncode==0,(r.stderr,f.log())
 f.svc();assert not f.plain('launches') and not f.plain('writes') and not f.plain('forbidden')
 s=f.run(f.mod/'ltpo.sh',['status']);print(s.stdout.strip())
 mark=f.mod/'native/.mounted'
 parts=mark.read_text().splitlines() if mark.is_file() else []
 actual=f'{parts[2]}/{parts[7]}' if parts else 'off/off'
 assert actual==a.expect, f'{actual} != {a.expect}'
 if actual.split('/')[0]=='off': assert f.src.read_bytes()==h.A
 else:
  from xml.etree import ElementTree as ET
  root=ET.fromstring(f.src.read_bytes())
  for pkg in ('com.example.chess','com.example.viewfinder'):
   selected=[n for n in root.findall('item') if n.get('package')==pkg and n.get('activity') is None]
   assert len(selected)==1 and selected[0].get('rateId')[-1]=='7' and selected[0].get('disableViewOverride')=='true'
  assert any(n.get('package')=='com.example.viewfinder' for n in root.findall('cameraOverride'))
 if actual.split('/')[1]=='off': assert f.ad.read_bytes()==h.B
 else:
  from xml.etree import ElementTree as ET
  original=ET.fromstring(h.B); patched=ET.fromstring(f.ad.read_bytes())
  assert patched.find('.//reserve_mode').text=='165'
  original.find('.//reserve_minfps_level1').text='1 1 1 1 1 1 1 1 1 1'
  assert ET.tostring(original)==ET.tostring(patched), 'only ten qualified reserve slots must change'
 print('PASS native replay; component checks use actual OTA bytes. Android getters, mount and panel identity are simulated; no physical panel test.')
