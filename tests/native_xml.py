#!/usr/bin/env python3
"""Host-only test with supplied exact stock XML; no real mount/settings/kill."""
import os,pathlib,subprocess,tempfile,hashlib,xml.etree.ElementTree as ET,shutil,re,sys,stat,shlex
TREE=pathlib.Path(__file__).resolve().parents[1]
ROOT=(TREE/"module" if (TREE/"module/module.prop").is_file() else TREE)/"native"
STOCK=pathlib.Path(sys.argv[1]).resolve()
stock=STOCK.read_bytes()
STOCK_SHA="a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb"
EXPECTED=dict((line.split()[1],line.split()[0]) for line in (ROOT/"expected.sha256").read_text().splitlines())
assert hashlib.sha256(stock).hexdigest()==STOCK_SHA,"fixture must be exact clean stock"
count=0
def ok(c,msg):
 global count
 assert c,msg
 count+=1
 print("PASS",msg)
# Use actual Android-like shells (mksh, BusyBox ash) or stock host sh.
SHELL=shlex.split(os.environ.get("NATIVE165_TEST_SHELL","sh"))
FLOCK=shlex.split(os.environ.get("NATIVE165_TEST_FLOCK","flock"))
FLOCK[0]=shutil.which(FLOCK[0]);assert FLOCK[0],"flock unavailable"
def run(args,**kw):
 if args[0]=="sh":args=SHELL+args[1:]
 return subprocess.run(args,capture_output=True,**kw)
for p in list(ROOT.glob("*.sh"))+[ROOT.parent/"META-INF/com/google/android/update-binary"]:
 ok(run(["sh","-n",str(p)]).returncode==0,"syntax "+p.name)
from collections import Counter
outputs={}
a=ET.fromstring(stock)
# All eight fixed combinations; independently verify the exact semantic delta.
for profile in ("all-app-max","stock-caps"):
 for boost in ("0","1"):
  for camera in ("0","1"):
   key=f"{profile}/{boost}/{camera}"
   r=run(["awk","-v",f"profile={profile}","-v",f"boost={boost}","-v",f"camera={camera}","-f",str(ROOT/"patch.awk"),str(STOCK)],env={**os.environ,"LC_ALL":"C"})
   ok(r.returncode==0 and hashlib.sha256(r.stdout).hexdigest()==EXPECTED[key],"deterministic patch SHA "+key)
   patched=r.stdout; outputs[key]=patched
   b=ET.fromstring(patched)
   ok(a.tag==b.tag and a.attrib==b.attrib and len(b)==len(a)+2*int(camera),"root version and tree shape unchanged except requested OEM camera entries "+key)
   camera_nodes=[x for x in b if x.get("package")=="com.oplus.camera" and x.tag in ("cameraOverride","item")]
   if camera=="1":
    ok(len(camera_nodes)==2 and camera_nodes[0].tag=="cameraOverride" and camera_nodes[0].attrib=={"package":"com.oplus.camera"} and camera_nodes[1].tag=="item" and camera_nodes[1].attrib=={"package":"com.oplus.camera","rateId":"1-1-2-7","enableWinOverride":"false"},"two exact OEM camera display preference entries "+key)
   else: assert not camera_nodes
   originals=[x for x in b if x not in camera_nodes]
   counts=Counter()
   for x,y in zip(a,originals):
    assert x.tag==y.tag and x.text==y.text and len(x)==len(y)
    exp=dict(x.attrib)
    if x.tag=="config":
     exp.update(defaultRateId="1-1-2-7",maxrefreshsettings="7")
     if boost=="1": exp["defaultMaxRate"]="165"
     if camera=="1": exp["highLightCameraRate"]="7"
    elif x.tag=="item":
     slot=exp["rateId"][-1]
     if (profile=="stock-caps" and slot=="3") or (profile=="all-app-max" and slot in "123" and not set(exp)&{"activity","appreqfirst","applowRefreshRate","lowRateWinType"}):
      exp["rateId"]=exp["rateId"][:-1]+"7";counts[slot]+=1
    assert exp==y.attrib
    for xx,yy in zip(x,y): assert ET.tostring(xx)==ET.tostring(yy)
   expected=Counter({"3":1242} if profile=="stock-caps" else {"1":209,"2":528,"3":1216})
   ok(counts==expected,"exact high-slot counts, remaining attributes unchanged "+key)
   without=patched
   if camera=="1":
    without=without.replace(b' highLightCameraRate="7"',b'').replace(b'<cameraOverride package="com.oplus.camera" /><item package="com.oplus.camera" rateId="1-1-2-7" enableWinOverride="false" />',b'')
    ok(without==outputs[profile+"/"+boost+"/0"],"camera opt-in reversible byte-for-byte "+key)
   if boost=="1":
    without=without.replace(b' defaultMaxRate="165"',b'')
    ok(without==outputs[profile+"/0/0"],"boost independent of app and camera profiles "+key)
   diff=[(x,y) for x,y in zip(stock,without) if x!=y]
   ok(len(stock)==len(without) and len(diff)==sum(expected.values())+2 and set(diff)<={ (49,55),(50,55),(51,55) },"exact byte-level delta only authorized flags/slots "+key)
   if profile=="all-app-max":
    ok(all(x.get("rateId")=="1-2-2-7" for x in b.findall("item") if x.get("package") in {"com.ss.android.ugc.aweme","com.ss.android.ugc.trill","com.zhiliaoapp.musically"}),"TikTok high preference upgraded "+key)
    ok(all(ET.tostring(x)==ET.tostring(y) for x,y in zip(a,originals) if x.tag=="item" and ("activity" in x.attrib or x.get("rateId")[-1] in "478")),"all specific activity and 144/165/unknown modes untouched "+key)
   ok(a.find("config").attrib["appSwitchBoostMaxTemperature"]==b.find("config").attrib["appSwitchBoostMaxTemperature"]=="47","thermal cap retained "+key)
   if camera=="0":
    old={"all-app-max/0":"20bc53a2141f41992d914c6b81b2eee1b247bebed4c72a1cace0892b7798048c", "all-app-max/1":"485738f16f270523fa6318a4e06a9d98651990ce35d5c88e5c5d361d3babc2b8", "stock-caps/0":"0662b6fdf18b9e1c4a774764d32822cfb40bde97450f5def5b3d9b03b582a749", "stock-caps/1":"0eb5df30e237e6f546c4b616be14001e95dafd1794fb14717b4f6740d5f248c3"}
    ok(EXPECTED[key]==old[profile+"/"+boost],"old v1.1 SHA preserved when camera disabled "+key)

# Original HighNit exact fixture and HWC layout: identical bytes to verified add-on.
ADFR_STOCK=pathlib.Path(sys.argv[2]).resolve()
adfr_stock=ADFR_STOCK.read_bytes()
assert hashlib.sha256(adfr_stock).hexdigest()=="5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8"
PATCH_SHA="c861ab7c21f08c2d079a0326dc3919def9196ae886180a30195c8c6212598371"
r=run(["awk","-f",str(ROOT/"patch-adfr.awk"),str(ADFR_STOCK)],env={**os.environ,"LC_ALL":"C"})
ok(r.returncode==0 and hashlib.sha256(r.stdout).hexdigest()==PATCH_SHA,"deterministic patch SHA")
adfr_patched=r.stdout
a,b=ET.fromstring(adfr_stock),ET.fromstring(adfr_patched)
old=b"<reserve_minfps_level1>33 33 165 33 165 33 165 33 165 33</reserve_minfps_level1>"
new=b"<reserve_minfps_level1>1 1 165 33 165 33 165 33 165 33</reserve_minfps_level1>"
ok(adfr_stock.count(old)==1 and adfr_patched==adfr_stock.replace(old,new),"exact byte-level patch only first two 165 high-nit entries")
ok(len(adfr_stock)==9294 and len(adfr_patched)==9292 and adfr_stock.count(b"\n")==adfr_patched.count(b"\n")==167,"size and line ending preserved")
count_changes=0
for x,y in zip(a.iter(),b.iter(),strict=True):
 assert x.tag==y.tag and x.attrib==y.attrib and x.tail==y.tail and len(x)==len(y)
 if x.tag=="reserve_minfps_level1":
  assert x.text=="33 33 165 33 165 33 165 33 165 33"
  assert y.text=="1 1 165 33 165 33 165 33 165 33"
  count_changes+=1
 else:
  assert x.text==y.text
ok(count_changes==1,"XML all other fields exact, adfr_stock panelnit/sensor/gray/histogram/AOD/other rates unchanged")
# Model the exact OplusHwDisplayRusAdfr.updateAdfrXmlConfig 225-int array sections.
def packed(root):
 vals=[0]*225
 vals[15]=int(root.find(".//reserve_mode").text)
 fields={"panelnit_level":(18,6),"Y_l_level":(24,6),"Y_h_level":(30,6),"sum_level":(36,6),"max_level":(42,6),
  "minfps120_level":(48,13),"minfps90_level":(61,13),"minfps60_level":(74,13),
  "aod_panelnit_level":(87,6),"aod_Y_l_level":(93,6),"aod_Y_h_level":(99,6),
  "aod_sum_level":(105,6),"aod_max_level":(111,6),"aod_minfps120_level":(117,13),
  "aod_minfps90_level":(130,13),"aod_minfps60_level":(143,13),
  "reserve_panelnit_level":(156,6),"reserve_Y_l_level":(162,6),"reserve_Y_h_level":(168,6),"reserve_sum_level":(174,6),"reserve_max_level":(180,6),
  "reserve_minfps_level1":(186,13),"reserve_minfps_level2":(199,13),"reserve_minfps_level3":(212,13)}
 for name,(offset,n) in fields.items():
  values=list(map(int,root.find(".//"+name).text.split()))
  assert len(values)<n
  vals[offset]=len(values)
  vals[offset+1:offset+1+len(values)]=values
 return vals
aa,bb=packed(a),packed(b)
ok(aa[15]==bb[15]==165 and [(i,x,y) for i,(x,y) in enumerate(zip(aa,bb)) if x!=y]==[(187,33,1),(188,33,1)],"modeled HWC payload only reserve-mode165 indices 187/188 changed, length at 186")

adfr_outputs={}
adfr_expected=dict((line.split()[1],line.split()[0]) for line in (ROOT/"expected-adfr.sha256").read_text().splitlines())
for high in (0,1):
 for dim in (0,1):
  key=f"{high}/{dim}"
  vals=[1 if high else 33]*2+[165,15 if dim else 33]*4
  delta=b"<reserve_minfps_level1>"+b" ".join(str(v).encode() for v in vals)+b"</reserve_minfps_level1>"
  expected=adfr_stock.replace(old,delta)
  r=run(["awk","-v",f"high={high}","-v",f"dim={dim}","-f",str(ROOT/"patch-adfr.awk"),str(ADFR_STOCK)],env={**os.environ,"LC_ALL":"C"})
  ok(r.returncode==0 and r.stdout==expected and hashlib.sha256(r.stdout).hexdigest()==adfr_expected[key],"all four ADFR combinations exact byte delta "+key)
  adfr_outputs[key]=r.stdout
  v=packed(ET.fromstring(r.stdout))
  expected_indices=([187,188] if high else [])+([190,192,194,196] if dim else [])
  ok([i for i,(x,y) in enumerate(zip(aa,v)) if x!=y]==expected_indices and v[186]==10,"HWC lengths retained; changed only authorized light/high slots "+key)
  for nidx in range(1,5):
   assert v[187+2*nidx]==165
  ok(v[15]==165 and all(v[i]==aa[i] for i in [3,4,5,6,9,13,14]+list(range(156,186))),"reserve mode and classifiers untouched "+key)
for high,dim in [("1","2"),("foo","0"),("0","xyz")]:
 r=run(["awk","-v",f"high={high}","-v",f"dim={dim}","-f",str(ROOT/"patch-adfr.awk"),str(ADFR_STOCK)])
 ok(r.returncode!=0,"invalid ADFR profile fails")
# A valid current histogram has nonnegative bin counts. Thresholds for 165
# include a superset of every 120 range, with identical sum/max limits.
def arr(tag):return list(map(int,a.find(".//"+tag).text.split()))
assert arr("reserve_panelnit_level")==arr("panelnit_level")==[50,30,20,10]
assert arr("reserve_Y_l_level")==arr("Y_l_level")==[0,0,0,0]
assert arr("reserve_sum_level")==arr("sum_level") and arr("reserve_max_level")==arr("max_level")
assert all(i>=j for i,j in zip(arr("reserve_Y_h_level"),arr("Y_h_level")))
ok(True,"165 light-gray predicate is subset of 120 valid histogram predicate in all four equal nit bands")
# Verify all threshold edges and content bits; no forcing dark classes.
def slot(nits,dark):
 if nits>=50:return 1 # ambient sensor disabled, use second high-nit slot
 n=sum(nits<n for n in [50,30,20,10])
 return 2*n+int(not dark)
for nits in [50,49.9,30,29.9,20,19.9,10,9.9,0.01]:
 for dark in (True,False):
  i=slot(nits,dark);v=packed(ET.fromstring(adfr_outputs["1/1"]))[187+i]
  assert v==(1 if nits>=50 else (165 if dark else 15))
ok(True,"nit boundaries and light/dark slot routing")

# v1.5: only the native reserve data may vary. Each blob is reconstructed
# independently from stock. Explicitly exercise both dark/light, every nits edge.
for mode,val in [("T15",15),("T1",1)]:
 vals=[1,1]+[val]*8
 line=b"<reserve_minfps_level1>"+b" ".join(str(v).encode() for v in vals)+b"</reserve_minfps_level1>"
 for dim in [0,1]:
  rr=run(["awk","-v","high=1","-v",f"dim={dim}","-v",f"trial={mode}","-f",str(ROOT/"patch-adfr.awk"),str(ADFR_STOCK)])
  assert rr.returncode==0
  ok(rr.stdout==adfr_stock.replace(old,line) and hashlib.sha256(rr.stdout).hexdigest()==adfr_expected["1/"+mode],"one-boot exact XML/SHA "+mode+" baseline DIM15="+str(dim))
  vec=packed(ET.fromstring(rr.stdout));vv=aa.copy();vv[187:197]=vals
  ok(vec==vv and len(vec)==225 and vec[186]==10,"ADFR2 vector only ten reserve slots; no edits to classifiers/120/90/60/AOD "+mode)
  for nits in [99,50,49.99,30,29.99,20,19.99,10,9.99,0.01,0]:
   for dark in (True,False):assert vec[187+slot(nits,dark)]==(1 if nits>=50 else val)
  ok(True,"trial handles all panelnit/gray edges "+mode)
  adfr_outputs["1/"+mode]=rr.stdout
for args in [("1","T0"),("1","1"),("0","T15"),("0","T1"),("1","$bad")]:
 rr=run(["awk","-v","high="+args[0],"-v","trial="+args[1],"-f",str(ROOT/"patch-adfr.awk"),str(ADFR_STOCK)])
 ok(rr.returncode!=0,"invalid/undeclared one-boot profile rejected "+str(args))

print("TOTAL",count,"native XML and classifier checks")
