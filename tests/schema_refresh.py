#!/usr/bin/env python3
"""Independent semantic and adversarial tests of the flexible refresh XML parser."""
import os, subprocess as sp, tempfile, xml.etree.ElementTree as ET, shlex
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
N=(ROOT/'module/native' if (ROOT/'module/native').is_dir() else ROOT/'native')
awk=shlex.split(os.environ.get('TEST_AWK','awk'))
fixture='''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<!-- example with normal multiline
      comment body, no markup -->
<refresh_rate_config version="2099020202">
  <config maxrefreshsettings="3" appSwitchBoostMaxTemperature="43" defaultRateId="2-1-2-3" enableFodHighRate="true" extremeHighEnable="true" />
  <item package="com.example.chess" rateId="2-1-2-2" />
  <item package="com.example.video" rateId="2-2-2-2" />
  <item package="com.example.special" activity="com.example.special.Screen" rateId="1-1-2-3" applowRefreshRate="30" />
  <item package="com.tencent.mm" activity="com.tencent.mm.plugin.voip.ui.VideoActivity" rateId="2-2-2-2" />
  <item package="com.example.native" rateId="7-1-2-7" />
  <item package="com.antutu.benchmark.full" rateId="3-1-2-3" disableViewOverride="true" /> <!-- known stock ambiguity -->
  <item package="com.antutu.benchmark.full" rateId="8-8-8-8" />
  <extremeHighRate package="com.example.native" rateId="7" />
  <enableAwlaysOriginal package="android.display.cts" />
  <record package="com.example.native" />
  <cameraOverride package="com.example.video" />
</refresh_rate_config>'''.replace('\n','\r\n').encode()
checks=0
def ok(c,m):
 global checks
 assert c,m;checks+=1;print("PASS",m)
def run(xml,profile='all-app-max',boost='1',camera='1'):
 return sp.run([*awk,'-v','profile='+profile,'-v','boost='+boost,'-v','camera='+camera,'-f',str(N/'schema-refresh.awk')],input=xml,capture_output=True,env={**os.environ,'LC_ALL':'C'})
def attrs(root,tag,key='package'):return [(x.get(key),x.attrib) for x in root.findall(tag)]
def parse(xml):return ET.fromstring(xml)
for profile in ['all-app-max','stock-caps']:
 for boost in ['0','1']:
  for camera in ['0','1']:
   r=run(fixture,profile,boost,camera);ok(r.returncode==0,r.stderr)
   original=parse(fixture);patched=parse(r.stdout)
   config=dict(original.find('config').attrib);config.update(defaultRateId='2-1-2-7',maxrefreshsettings='7')
   if boost=='1':config['defaultMaxRate']='165'
   if camera=='1':config['highLightCameraRate']='7'
   ok(config==patched.find('config').attrib,'only intended configuration changes '+profile+boost+camera)
   old=attrs(original,'item');new=attrs(patched,'item')
   if camera=='1':
    ok(new.pop(0)==('com.oplus.camera',{'package':'com.oplus.camera','rateId':'1-1-2-7','enableWinOverride':'false'}),'OEM camera injected once')
   for (p,a),(q,b) in zip(old,new):
    a=dict(a);s=a['rateId'][-1]
    if p!='com.antutu.benchmark.full' and (profile=='stock-caps' and s=='3' or profile=='all-app-max' and s in '123' and not any(k in a for k in ('activity','appreqfirst','applowRefreshRate','lowRateWinType'))):a['rateId']=a['rateId'][:-1]+'7'
    ok(p==q and a==b,'allowed delta '+p)
   ok(len(old)==len(new),'no missing or duplicate rows')
   for t in ['extremeHighRate','record','enableAwlaysOriginal']:
    ok(attrs(original,t)==attrs(patched,t),'unchanged '+t)
   ok(b'<!-- known stock ambiguity -->' in r.stdout,'comments retained')
def dynamic(xml,camera='1'):
 base=run(xml,camera=camera);assert base.returncode==0,base.stderr
 with tempfile.TemporaryDirectory() as d:
  p=Path(d);(p/'base').write_bytes(base.stdout);(p/'apps').write_text('com.example.chess\ncom.example.video\ncom.example.new\ncom.tencent.mm\ncom.oplus.camera\ncom.antutu.benchmark.full\n');(p/'cams').write_text('com.example.video\ncom.oplus.camera\ncom.tencent.mm\n')
  args=[*awk,'-v','schema=1','-v','camera='+camera,'-v','apps='+str(p/'apps'),'-v','cams='+str(p/'cams')]
  out=sp.run(args+['-f',str(N/'app-rules.awk'),str(p/'base')],capture_output=True);assert out.returncode==0,out.stderr
  (p/'out').write_bytes(out.stdout)
  z=sp.run(args+['-v','base='+str(p/'base'),'-f',str(N/'check-app-rules.awk'),str(p/'out')],capture_output=True)
  ok(z.returncode==0,'independent dynamic verifier')
  root=parse(out.stdout)
  ok(any(x.get('package')=='com.example.new' and x.get('rateId')=='1-1-2-7' for x in root.findall('item')),'new app override')
  ok(any(x.get('package')=='com.example.video' and x.get('rateId')[-1]=='7' for x in root.findall('item')),'video app override')
  ok(out.stdout.count(b'package="com.oplus.camera"')==(2 if camera=='1' else 1),'camera inserted exactly once')
  ok([x.attrib for x in root.findall('item') if x.get('package')=='com.antutu.benchmark.full']==[x.attrib for x in parse(xml).findall('item') if x.get('package')=='com.antutu.benchmark.full'],'ambiguous stock benchmark untouched despite inventory selection')
dynamic(fixture);dynamic(fixture,'0')
for nl in [b'\n',b'\r\n']:
 for suffix in [b'',nl,nl+nl,nl+b'<!-- trailing note -->'+nl]:
  dynamic(fixture.replace(b'\r\n',nl)+suffix)
existing=fixture.replace(b'  <cameraOverride package="com.example.video" />',b'  <cameraOverride package="com.example.video" />\r\n  <cameraOverride package="com.oplus.camera" />\r\n  <item package="com.oplus.camera" rateId="1-1-2-2" enableWinOverride="true" />')
dynamic(existing)
# OEM versions may already supply the two optional config fields.
preconfigured=fixture.replace(b'maxrefreshsettings="3"',b'maxrefreshsettings="7" defaultMaxRate="120" highLightCameraRate="2"').replace(b"version='1.0' encoding='utf-8' standalone='yes'",b'version="1.0"')
r=run(preconfigured);ok(r.returncode==0 and parse(r.stdout).find('config').attrib['defaultMaxRate']=='165' and parse(r.stdout).find('config').attrib['highLightCameraRate']=='7','existing optional mode fields re-used and XML default UTF-8 supported')
dynamic(preconfigured)
for desc,xml in [
 ('missing extreme enable',fixture.replace(b'extremeHighEnable="true" ',b'')),
 ('wrong extreme id',fixture.replace(b'rateId="7" />',b'rateId="6" />')),
 ('other max slot',fixture.replace(b'maxrefreshsettings="3"',b'maxrefreshsettings="6"')),
 ('unknown config semantics',fixture.replace(b'enableFodHighRate="true"',b'unknownFodGuard="true"')),
 ('duplicate config attribute',fixture.replace(b'maxrefreshsettings="3"',b'maxrefreshsettings="3" maxrefreshsettings="3"')),
 ('duplicate rule',fixture.replace(b'com.example.video" rateId=',b'com.example.chess" rateId=')),
 ('impostor duplicate benchmark',fixture.replace(b'8-8-8-8',b'8-8-8-3')),
 ('multiple roots',fixture+fixture),
 ('truncated root',fixture.replace(b'</refresh_rate_config>',b'')),
 ('nested markup',fixture.replace(b'<record package="com.example.native" />',b'<record><record package="com.example.native" /></record>')),
 ('partial OEM camera rules',fixture.replace(b'<cameraOverride package="com.example.video" />',b'<cameraOverride package="com.oplus.camera" />')),
 ('entity',fixture.replace(b'com.example.chess',b'com.example.&chess;')),
 ('fake comment with active content',fixture.replace(b'comment body, no markup',b'<item package="com.fake.app" rateId="1-1-2-3" />')),
 ('inline comment impersonates rate attribute',fixture.replace(b'<!-- known stock ambiguity -->',b'<!-- rateId="1-1-2-3" -->')),
 ('external DTD',fixture.replace(b'<refresh_rate_config version=',b'<!DOCTYPE refresh_rate_config SYSTEM "file:///etc/passwd">\r\n<refresh_rate_config version=')),
 ('control byte',fixture.replace(b'com.example.chess',b'com.example.\x00chess')),
]:
 ok(run(xml).returncode!=0,'reject '+desc)
# Exercise actual stock format optionally without redistributing any stock bytes.
if len(sys.argv)>1:
 original=Path(sys.argv[1]).read_bytes()
 for profile in ['all-app-max','stock-caps']:
  r=run(original,profile);ok(r.returncode==0,'actual stock parsed by compatibility grammar')
  a,b=parse(original),parse(r.stdout)
  ok(len(a.findall('item'))+1==len(b.findall('item')),'actual stock item count')
  ok(all(x==attrs(b,t) for t,x in [(t,attrs(a,t)) for t in ['extremeHighRate','record','enableAwlaysOriginal']]),'actual stock safeguards/markers retained')
 print('Exact stock parser test complete')
print('TOTAL',checks,'checks')
