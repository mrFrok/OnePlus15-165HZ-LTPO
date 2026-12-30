#!/usr/bin/env python3
"""Offline capability regression. Execute production shell/awk with fake DTBO
and boot/display service fixtures, no Android device writes. Original FDT is not
redistributed; a synthetic payload replaces the reference only in this test.
"""
import hashlib, os, struct, subprocess, tempfile
from pathlib import Path
R=Path(__file__).resolve().parents[1]
ROOT=R/"module" if (R/"module/native/capabilities.sh").is_file() else R
MOD=ROOT/"native"
SRC=MOD/"capabilities.sh"
awk=MOD/"display-modes.awk"
COMPLETE="__LTPO_COMPLETE_DISPLAY_DUMP__"
def parser(line):
    r=subprocess.run(["awk","-f",str(awk)],input=line,text=True,capture_output=True)
    return r.stdout.strip() if r.returncode==0 else None
def disp(fps="165.0",typ="INTERNAL"):
    return ('DisplayDeviceInfo{"private hardware name", modeId 3, supportedModes '
            '[{id=3, width=5, fps=120.0}, {id=6, width=5, fps='+fps+'}], colorMode 0, type '+typ+', state ON}\n')
assert parser(disp()+COMPLETE+"\n")=="yes"
assert parser(disp("90.0")+COMPLETE+"\n")=="no"
assert parser(disp("165.0","EXTERNAL")+COMPLETE+"\n") is None
assert parser(disp("90.0")+disp("165.0","EXTERNAL")+COMPLETE+"\n")=="no"
assert parser(disp()) is None
assert parser(disp()+"DisplayDeviceInfo{x, type INTERNAL}\n"+COMPLETE+"\n") is None
assert parser(disp("165.0").replace("id=6","id=3")+COMPLETE+"\n") is None
assert parser(disp().replace("fps=165.0}","fps=165.0")+COMPLETE+"\n") is None
assert parser(disp()+"\n"+COMPLETE+"\n"+COMPLETE+"\n") is None
assert parser(disp("164.99998")+COMPLETE+"\n")=="yes"
assert parser(disp("165.6")+COMPLETE+"\n")=="no"
assert parser(disp().replace("fps=165.0","refreshRate=165.0")+COMPLETE+"\n")=="yes"
assert parser(disp().replace("fps=165.0","fps=165.0, vsync=165.0, synthetic=false, alternativeRefreshRates=[60.0], supportedHdrTypes=[2,3]")+COMPLETE+"\n")=="yes"
assert parser(disp().replace("fps=120.0","fps=180.0")+COMPLETE+"\n")=="no"
assert parser(disp().replace("fps=165.0","fps=165.0, vsync=180.0, synthetic=false")+COMPLETE+"\n")=="no"
assert parser(disp().replace("fps=165.0","fps=165.0, vsync=165.0, synthetic=true")+COMPLETE+"\n")=="no"
print("PASS internal display parser, malformed and completed-negative evidence")
with tempfile.TemporaryDirectory() as td:
    p=Path(td);m=p/"native";m.mkdir();(p/"dev/block/by-name").mkdir(parents=True)
    (p/"sys/firmware/devicetree/base").mkdir(parents=True)
    (p/"proc").mkdir();(p/"proc/cmdline").write_text("androidboot.panel=AA601")
    payload=bytes.fromhex("d00dfeed")+struct.pack(">I",1502177)+bytes(1502169)
    digest=hashlib.sha256(payload).hexdigest()
    prefix=SRC.read_text().replace("b2bbf3fff79a340f393d39dd548507750ed13416ef256e0f026ab6e93f9f8b4f",digest)
    for name in ("/dev/block/by-name","/proc/cmdline","/proc/bootconfig","/sys/firmware/devicetree/base"):
        prefix=prefix.replace(name,str(p)+name)
    (m/"capabilities.sh").write_text(prefix);(m/"display-modes.awk").write_text(awk.read_text())
    dtbo=p/"dev/block/by-name/dtbo_b"
    def image(offset=544,idx=0,blob=payload):
        entries=[struct.pack(">8I",len(blob),offset,0,0,0,0,0,0)]*(idx+1)
        return struct.pack(">8I",0xd7b7ab1e,offset+len(blob),32,32,idx+1,32,4096,0)+b"".join(entries)+bytes(offset-32-len(entries)*32)+blob
    dtbo.write_bytes(image())
    (p/"driver").write_bytes(b"known");(p/"hal").write_bytes(b"known")
    # Use a test-private stub for privileged boundaries. The production DTBO
    # parser reads exact bytes and checks the actual SHA of the sliced payload.
    source=f'''
MODDIR='{m}'
DRIVER='{p/"driver"}'
HAL='{p/"hal"}'
DRIVER_SHA='{hashlib.sha256(b"known").hexdigest()}'
HAL_SHA="$DRIVER_SHA"
getprop() {{
  case "$1" in
    ro.boot.slot_suffix) echo "${{SLOT:-_b}}" ;;
    ro.boot.dtbo_idx) echo "${{IDX:-0}}" ;;
    ro.build.fingerprint) echo "${{FP:-fixture}}" ;;
    *) echo fixture ;;
  esac
}}
u_route() {{ echo native17; }}
u_hash() {{ local h; h=$(sha256sum "$1") && echo "${{h%% *}}"; }}
hash_matches() {{ [ "$(u_hash "$1")" = "$2" ]; }}
u_regular() {{ [ -f "$1" ] && [ ! -L "$1" ]; }}
valid_sha() {{ [ "${{#1}}" = 64 ]; }}
u_atomic() {{ printf '%s\\n' "$2" > "$1" && chmod 0600 "$1"; }}
stat() {{
  case "$1:$2" in -Lc:%u:%a) echo "0:$(/usr/bin/stat -Lc %a "$3")" ;; *) /usr/bin/stat "$@" ;; esac
}}
timeout() {{ printf '%s\\n' "$DUMP"; [ "${{BAD_DUMP:-0}}" = 0 ]; }}
. "$MODDIR/capabilities.sh"
'''
    def cmd(a,ok=True,**env):
        z=subprocess.run(["sh","-c",source+"\n"+a],capture_output=True,text=True,env={**os.environ,**env})
        assert (z.returncode==0)==ok,(a,z.returncode,z.stdout,z.stderr,env)
        return z.stdout.strip()
    cmd("cap_dtbo");cmd("cap_floor");cmd("cap_app")
    p201=bytes.fromhex("d00dfeed")+struct.pack(">I",1502102)+bytes(1502094)
    changed=prefix.replace("216fd83079f36c4db81602c97a1ab25f9bc76b294cd99b876268817d32525edf",hashlib.sha256(p201).hexdigest())
    (m/"capabilities.sh").write_text(changed)
    dtbo.write_bytes(image(blob=p201));cmd("cap_dtbo");cmd("cap_floor")
    # Real independently reviewed .201 driver (synthetic remap in the test copy).
    driver201=b"stock201-driver-fixture"
    changed=changed.replace("8c1589700eecfcb04d901b2287ee9e52f14b634736dcdacabfdd681b1f2c3212",hashlib.sha256(driver201).hexdigest())
    (m/"capabilities.sh").write_text(changed)
    (p/"driver").write_bytes(driver201);cmd("cap_app");cmd("cap_floor")
    (p/"driver").write_bytes(b"other driver");cmd("cap_app",False);cmd("cap_floor",False)
    (p/"driver").write_bytes(b"known")
    dtbo.write_bytes(image(blob=p201[:-1]+b"z"));cmd("cap_dtbo",False)
    (m/"capabilities.sh").write_text(prefix)

    cmd("cap_dtbo",False,IDX="1")
    cmd("cap_dtbo",False,SLOT="_a")
    dtbo.write_bytes(image(offset=4099,idx=2))
    cmd("cap_dtbo",IDX="2")
    dtbo.write_bytes(image(blob=payload[:-1]+b"z"))
    cmd("cap_floor",False);cmd("cap_app",False)
    dtbo.write_bytes(image()[:-1]);cmd("cap_dtbo",False)
    # Changed unrelated FDT, but identical *applied* panel/supply subtrees
    # and precisely re-bound GPIO references. Reference digests are remapped
    # only in this test's shell copy to synthetic independent data.
    tree=p/"sys/firmware/devicetree/base"
    panel=tree/"qcom,mdss_dsi_panel_AA601_P_7_A0020_dsc_cmd"
    supply=tree/"oplus_dsi_panel_custom_pwr_supply"
    gpio1=tree/"pmk8850@0/pinctrl@b800"
    gpio2=tree/"pmh0101@1/pinctrl@8800"
    tlmm=tree/"pinctrl@1"
    def prop(node,key,val):
        node.mkdir(parents=True,exist_ok=True);(node/key).write_bytes(val)
    def cell(n):return struct.pack(">I",n)
    prop(tree/"__symbols__","mdss_mdp",b"/\0")
    prop(tree/"__symbols__","soc",b"/\0")
    # Use realistic path symbols instead of a root alias.
    panel=tree/"mdss"/panel.name
    supply=tree/"soc"/supply.name
    prop(tree/"__symbols__","mdss_mdp",b"/mdss\0")
    prop(tree/"__symbols__","soc",b"/soc\0")
    for symbol,node,handle in [
        ("dsi_panel_AA601_P_7_A0020_dsc_cmd",panel,11),
        ("oplus_dsi_panel_custom_pwr_supply",supply,12),
        ("pmk8850_gpios",gpio1,13),("pmh0101_gpios",gpio2,14),("tlmm",tlmm,15)]:
        prop(tree/"__symbols__",symbol,b"/"+str(node.relative_to(tree)).encode()+b"\0")
        prop(node,"phandle",cell(handle))
    for node,name in [(gpio1,"qcom,pmk8850-gpio"),(gpio2,"qcom,pmh0101-gpio"),(tlmm,"qcom,fixture-tlmm")]:
        prop(node,"gpio-controller",b"");prop(node,"#gpio-cells",cell(2));prop(node,"compatible",name.encode()+b"\0")
    prop(gpio1,"reg",cell(0xb800));prop(gpio2,"reg",cell(0x8800))
    for key,vals in [
        ("qcom,panel-supply-entries",[12]),("oplus,panel-gpio1",[13,1,0]),
        ("oplus,panel-gpio2",[14,4,0]),("qcom,platform-te-gpio",[15,86,0]),
        ("qcom,platform-reset-gpio",[15,171,0]),("oplus,adfr-test-te-gpio",[15,85,0])]:
        prop(panel,key,b"".join(cell(x) for x in vals))
    prop(panel,"oplus,pwm-switch-config",cell(0x02000067))
    timing=panel/"qcom,mdss-dsi-display-timings/timing@sdc_fhd_165"
    prop(timing,"qcom,mdss-dsi-panel-framerate",cell(165))
    prop(timing,"qcom,mdss-dsi-hpwm-adfr-min-fps-6-command",b"fixture-payload")
    prop(supply/"qcom,panel-supply-entry@0","qcom,supply-min-voltage",cell(1800000))
    def tree_oracle(root,skip):
        rows=["!complete","."]
        for path in root.rglob("*"):
            rel="./"+str(path.relative_to(root))
            if path.is_dir():rows.append(rel)
            elif path.name not in skip:rows.append(hashlib.sha256(path.read_bytes()).hexdigest()+"  "+rel)
        return hashlib.sha256(("\n".join(sorted(rows))+"\n").encode()).hexdigest()
    a=tree_oracle(panel,{"phandle","qcom,panel-supply-entries","oplus,panel-gpio1","oplus,panel-gpio2","qcom,platform-te-gpio","qcom,platform-reset-gpio","oplus,adfr-test-te-gpio"})
    b=tree_oracle(supply,{"phandle"})
    live=prefix.replace("c77238452773165a33054cc4df5a52033171f097ece5e1cd33229d9daf702edc",a).replace("1a51b1805ca599e8d009f2f37ebeb2d873e604bd21570c33050b55cb6e3c80cf",b)
    (m/"capabilities.sh").write_text(live)
    dtbo.write_bytes(image(blob=payload[:-1]+b"z"))
    cmd("cap_dtbo",False);cmd("cap_live_floor");cmd("cap_floor")
    prop(tree/"new-unrelated-node","whatever",b"new")
    cmd("cap_floor")
    prop(timing,"qcom,mdss-dsi-hpwm-adfr-min-fps-6-command",b"changed")
    cmd("cap_floor",False)
    prop(timing,"qcom,mdss-dsi-hpwm-adfr-min-fps-6-command",b"fixture-payload")
    prop(panel,"qcom,platform-te-gpio",cell(15)+cell(99)+cell(0))
    cmd("cap_floor",False)
    prop(panel,"qcom,platform-te-gpio",cell(15)+cell(86)+cell(0))
    prop(panel,"status",b"disabled\0");cmd("cap_floor",False)
    prop(panel,"status",b"okay\0");cmd("cap_floor")
    prop(timing,"qcom,mdss-dsi-bigdc-adfr-min-fps-6-command",b"new command")
    cmd("cap_floor",False)
    (m/"capabilities.sh").write_text(prefix)
    # Remove the AA601 live timing so subsequent fallback tests are isolated.
    import shutil
    shutil.rmtree(panel)
    dtbo.write_bytes(image())
    (p/"proc/cmdline").write_text("androidboot.panel=AA601 possible=AD296")
    cmd("cap_floor",False)
    (p/"proc/cmdline").write_text("androidboot.panel=AD296")
    cmd("cap_floor",False);cmd("cap_app",False)
    mode=p/"sys/firmware/devicetree/base/qcom,mdss_dsi_panel_AD296_P_3_A0020_dsc_cmd/qcom,mdss-dsi-display-timings/timing@165"
    mode.mkdir(parents=True);rate=mode/"qcom,mdss-dsi-panel-framerate"
    rate.write_bytes(bytes.fromhex("000000a5"));cmd("cap_app");cmd("cap_floor",False)
    higher=mode.parent/"timing@180";prop(higher,rate.name,cell(180));cmd("cap_app",False)
    shutil.rmtree(higher)
    rate.write_bytes(bytes.fromhex("000000a4"));cmd("cap_app",False)
    cmd("cap_capture",DUMP=disp());cmd("cap_app");cmd("cap_app",False,FP="updated")
    cmd("cap_capture",False,DUMP=disp("60.0"),BAD_DUMP="1");cmd("cap_app")
    cmd("cap_capture",DUMP=disp("120.0"));cmd("cap_app",False)
    (p/"proc/cmdline").write_text("androidboot.panel=AA601")
    cmd("cap_capture",DUMP=disp("120.0"));cmd("cap_app",False);cmd("cap_floor",False)
    cmd("cap_capture",DUMP=disp());cmd("cap_app");cmd("cap_floor")
    (p/"hal").write_bytes(b"changed")
    cmd("cap_app");cmd("cap_floor",False)
    (p/"driver").write_bytes(b"changed")
    cmd("cap_app",False);cmd("cap_capture",DUMP=disp());cmd("cap_app");cmd("cap_floor",False)
    cache=m/".display-capability";cache.chmod(0o644);cmd("cap_app",False)
print("PASS selected DTBO offsets/index/slot/bounds/digest, active panel, safe APP vs FLOOR qualification, negative and OTA/driver-keyed cache")
