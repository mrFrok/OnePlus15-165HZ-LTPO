#!/usr/bin/env python3
"""Exercise final ZIP scripts with synthetic Android paths/services. No privileged operations.
Usage: python3 tests/integration.py <exact-stock-refresh.xml> <exact-stock-adfr2.xml>
TEST_SHELL and TEST_FLOCK accept e.g. '/path/mksh' and '/path/toybox flock'.
"""
import os,sys,stat,subprocess,shlex,tempfile,shutil,re,hashlib,uuid,fcntl,time,struct
from pathlib import Path
TREE=Path(__file__).resolve().parents[1]
R=TREE/"module" if (TREE/"module/module.prop").is_file() else TREE
sha=lambda b:hashlib.sha256(b).hexdigest()
A=B=b""
if __name__=="__main__":
 A,B=[Path(x).read_bytes() for x in sys.argv[1:]]
 assert sha(A)=='a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb' and sha(B)=='5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8'
sh=shlex.split(os.environ.get('TEST_SHELL','/bin/sh'))
fl=shlex.split(os.environ.get('TEST_FLOCK','/usr/bin/flock'))
tool=lambda a:' '.join(shlex.quote(x) for x in a)
fp17='OnePlus/CPH2747/OP611FL1:17/CP2A.260605.016/B.R4T3.9e0c88_1d54cf4_1d4dd3d:user/release-keys'
props17={'ro.product.brand':'OnePlus','ro.build.version.release':'17','ro.build.version.sdk':'37','ro.product.model':'CPH2747','ro.product.device':'OP611FL1','ro.build.version.oplusrom':'V17.0.0','ro.build.display.id':'CPH2747_17.0.2.301(EX01)','ro.build.version.ota':'CPH2747_11.C.86_1860_202611250543','ro.build.version.incremental':'B.R4T3.9e0c88_1d54cf4_1d4dd3d','ro.build.fingerprint':fp17,'ro.boot.dtbo_idx':'0','ro.boot.slot_suffix':'_b','sys.boot_completed':'1'}
def props16(cn):
 m,d,r=('PLK110','OP60FFL1','CN01') if cn else ('CPH2747','OP611FL1','EX01')
 return {**props17,'ro.build.version.release':'16','ro.build.version.sdk':'36','ro.product.model':m,'ro.product.device':d,'ro.build.version.oplusrom':'V16.1.0','ro.build.display.id':f'{m}_16.0.9.400({r})','ro.build.version.ota':m+'_11.A.43_0430_202606250030','ro.build.version.incremental':'fixture16','ro.build.fingerprint':f'OnePlus/{m}/{d}:16/BP2A.250605.015/fixture16:user/release-keys'}
legacy=b'<?xml version="1.0" encoding="UTF-8"?>\n<refresh_rate_config version="20260830">\n<config defaultRateId="1-3-2-3" defaultMaxRate="120" />\n'+b''.join(f'<item package="com.test.p{i}" rateId="1-3-2-{x}" />\n'.encode() for i,x in enumerate((3,4,0,1,2,5,6,7,8,9,3,7)))+b'<cameraOverride package="com.existing.camera" />\n</refresh_rate_config>\n'
count=0
def ok(c,m):
 global count
 assert c,m
 count+=1;print('PASS',m,flush=True)
def write(p,v):
 p.parent.mkdir(parents=True,exist_ok=True)
 if isinstance(v,bytes):p.write_bytes(v)
 else:p.write_text(v)
def shellscript(p,s):
 write(p,'#!/bin/sh\n'+s+'\n');p.chmod(0o755)
mock=r'''
op=${0##*/}
case "$op" in
 getprop) /bin/cat "$U/properties/$1" 2>/dev/null || : ;;
 mock_ls) printf 'u:object_r:product_file:s0 %s\n' "$2" ;;
 chown|mock_chcon) [ "$FAIL_OP" != "$op" ] ;;
 stat)
   case "$1:$2:$3" in
      -Lc:%u:%a:"$U/data/system/packages.list") printf '1000:%s\n' "$(/usr/bin/stat -Lc %a "$3")";;
      -Lc:%u:%a:*) printf '0:%s\n' "$(/usr/bin/stat -Lc %a "$3")";;
      -Lc:%u:%g:%a:*) printf '0:1000:%s\n' "$(/usr/bin/stat -Lc %a "$3")";;
      -c:%u:*) echo 0 ;;
      *) exec /usr/bin/stat "$@" ;;
   esac ;;
 sleep) case "$1" in 5|2|10) exit 0 ;; esac; exec /bin/sleep "$@" ;;
 cmd)
   if [ "$1" = activity ]; then echo 10; exit 0; fi
   [ "$1:$2:$3:$5:$6" = 'settings:--user:10:secure:oplus_customize_screen_refresh_rate' ] || exit 95
   case "$4" in
     get) cat "$U/setting" 2>/dev/null || echo null ;;
     put) printf '%s\n' "$7" > "$U/setting"; echo "put:$7" >> "$U/writes" ;;
     delete) rm -f "$U/setting"; echo delete >> "$U/writes" ;;
     *) exit 96 ;; esac ;;
 fsync) exit 0 ;;
 dumpsys)
   case "$*" in
     "-t 9 package permission android.permission.CAMERA") [ -f "$U/camera-dump" ] || exit 92;cat "$U/camera-dump";[ ! -f "$U/failcamera" ];;
     "window windows") echo "mCurrentFocus=Window{ffff u0 com.chess/.Chess}";;
     display) echo 'DisplayDeviceInfo{"private hardware name": uniqueId="not for output", 1300 x 2400, modeId 6, renderFrameRate 60.0, supportedModes [{id=3, width=4, fps=120.0}, {id=6, width=4, fps=165.0}], colorMode 0, type INTERNAL, state ON}';;
     thermalservice) echo 'Thermal Status: 0';;
     *) echo dumpsys >> "$U/forbidden";exit 91;;
   esac ;;
 pidof) [ "$1" = system_server ] && echo "$TEST_PARENT_PID" ;;
 settings|killall|setprop|insmod|reboot) echo "$op" >> "$U/forbidden"; exit 91 ;;
 getevent) case "$1" in
   -pl) echo ABS_MT_POSITION_X ;;
   *) [ "$TEST_DAEMON_SEQUENCE" = 1 ] || exit 124
      cnt=$(cat "$U/events" 2>/dev/null || echo 0);cnt=$((cnt+1));echo "$cnt" > "$U/events"
      case "$cnt" in 1) exit 124 ;; 2) exit 0 ;; *) echo stop > "$U/data/adb/oneplus15_vrr/stop.request";exit 124 ;; esac ;; esac ;;
 nohup) echo "$*" >> "$U/launches"; exit 0 ;;
 mount) [ "$#" != 1 ] || { [ "$1" = /data ]; exit; }
   [ "$1" = -o ] && [ "$2" = bind ] || exit 91
   case "$3:$4" in "$U"/*:"$U"/*) ;; *) exit 92 ;; esac
   if [ "$FAIL_OP" = adfr-mount ] && [ "$4" = "$U/my_product/vendor/etc/multimedia_display_adfr2minfps_config.xml" ]; then exit 1;fi
   mv "$4" "$4.stock" && ln "$3" "$4" || exit 93
   echo "11 22 0:0 / $4 rw - mock mock rw" >> "$U/proc/self/mountinfo"
   echo "$4" >> "$U/mounts" ;;
 umount) case "$1" in "$U"/*) ;; *) exit 92 ;; esac
   [ "$FAIL_OP" != umount ] || exit 1
   rm -f "$1"; mv "$1.stock" "$1" || exit 94
   awk -v p="$1" '$5!=p' "$U/proc/self/mountinfo" > "$U/mi.tmp" && mv "$U/mi.tmp" "$U/proc/self/mountinfo" ;;
 sha256sum) case "$1" in
   "$U/vendor/lib/modules/msm_drm.ko"|"$U/my_product/etc/oplus_vrr_config.json"|"$U/my_product/etc/sys_dynamic_frame_config.xml"|"$U/system/framework/oplus-services.jar"|"$U/system/bin/surfaceflinger"|"$U/odm/lib64/libdisplayadfr2minfps_qcom.so")
      [ "$FAIL_OP" != "${1##*/}" ] || { echo "wrong $1"; exit 0; }
      [ "$TEST_REAL_ARTIFACTS" != 1 ] || exec /usr/bin/sha256sum "$@"
      printf '%s  %s\n' "$(cat "$1")" "$1" ;;
   *) exec /usr/bin/sha256sum "$@" ;; esac ;;
 *) exit 97 ;;
esac
'''
sources={'vendor/lib/modules/msm_drm.ko':'1a3801ed7d9fd3dddb4cff82715b7e1ae11097ef1a8251d9b52967344f92a31e','my_product/etc/oplus_vrr_config.json':'c4fc6209262ba1f2f235dadfe53a0ce05d293aa7053254296b2868f9ecf91051','my_product/etc/sys_dynamic_frame_config.xml':'1383515636309ef7e9d95de8e54811c78f75f0204aee5f5e7e3aedf365bb4302','system/framework/oplus-services.jar':'1da2e5db394eb808612cbaa4c15c29f1c0492f3bebc72522e4f34de720874000','system/bin/surfaceflinger':'fbd441fb79541687580cf785a2126bcbd4feeb1e55778a993b2ad110b4cc6839','odm/lib64/libdisplayadfr2minfps_qcom.so':'23ba526d83655242292b5b6409f53df2fdeccecd31975ae7d63a98654d6461c2'}
class FW:
 def __init__(self,path,props,dtbo=None):
  self.u=path;self.b=path/'bin';self.b.mkdir(parents=True);self.props(props)
  self.env={**os.environ,'PATH':str(self.b)+':/usr/bin:/bin','U':str(path),'LC_ALL':'C','TEST_PARENT_PID':str(os.getpid())}
  for k in ('getprop','mock_ls','mock_chcon','chown','stat','sleep','cmd','fsync','settings','killall','setprop','insmod','reboot','dumpsys','getevent','nohup','mount','umount','pidof','sha256sum'):
   shellscript(self.b/k,mock)
  shellscript(self.b/'sh','exec '+tool(sh)+' "$@"');shellscript(self.b/'flock','exec '+tool(fl)+' "$@"')
  self.tree=path/'tree';shutil.copytree(R,self.tree)
  # Mock only the hardware artifact/digest. Exercise actual selected-slot DT table parsing.
  dlen=1502177
  dt=b'\xd0\x0d\xfe\xed'+struct.pack('>I',dlen)+bytes(dlen-8)
  blob=struct.pack('>8I',0xd7b7ab1e,dlen+544,32,32,1,32,4096,0)+struct.pack('>8I',dlen,544,0,0,0,0,0,0)+bytes(480)+dt
  write(path/'dev/block/by-name/dtbo_b',blob if dtbo is None else dtbo)
  cap=self.tree/'native/capabilities.sh';old='b2bbf3fff79a340f393d39dd548507750ed13416ef256e0f026ab6e93f9f8b4f'
  assert old in cap.read_text()
  if dtbo is None:cap.write_text(cap.read_text().replace(old,sha(dt)))
  # Relocate each production absolute path; actual control flow remains intact.
  names=['/proc/sys/kernel/random/boot_id','/proc/self/mountinfo','/proc/cmdline','/proc/bootconfig','/dev/block/by-name','/sys/firmware/devicetree/base','/proc/device-tree','/sys/class/drm','/data/adb','/data/system','/my_product','/my_stock','/product/etc','/system/etc','/vendor/etc','/vendor/lib/modules','/system/framework','/odm/lib64','/system/bin/surfaceflinger','/dev/input','/sys/kernel/oplus_display']
  paths=re.compile(r'(?<![a-zA-Z0-9_])(?:'+'|'.join(map(re.escape,sorted(names,key=len,reverse=True)))+')')
  for f in [*self.tree.rglob('*.sh'),self.tree/'META-INF/com/google/android/update-binary']:
   text=f.read_text();body=paths.sub(lambda m:str(path)+m[0],text).replace('/system/bin/ls','mock_ls').replace('/system/bin/chcon','mock_chcon')
   # BusyBox builds may prefer compiled applets to PATH entries. Intercept every
   # Android/privileged boundary explicitly, including the fd handed to flock.
   first,sep,rest=body.partition('\n')
   intercept='\n'.join(f'{x}() {{ "$U/bin/{x}" "$@"; }}' for x in ('getprop','mock_ls','mock_chcon','chown','stat','sleep','cmd','fsync','settings','killall','setprop','insmod','reboot','dumpsys','getevent','nohup','mount','umount','pidof','sha256sum','flock'))
   f.write_text(first+sep+intercept+'\ntimeout() { /usr/bin/timeout "$@"; }\n'+rest)
  self.mods=path/'data/adb/modules';self.mod=self.mods/'OnePlus15-165HZ-LTPO';self.mods.mkdir(parents=True)
  self.stage=path/'data/adb/modules_update/OnePlus15-165HZ-LTPO'
  self.src=path/'my_product/etc/refresh_rate_config.xml';self.ad=path/'my_product/vendor/etc/multimedia_display_adfr2minfps_config.xml'
  write(self.src,A if props['ro.build.version.release']=='17' else legacy);write(self.ad,B)
  for n,s in sources.items():write(path/n,s)
  self.mi=path/'proc/self/mountinfo';self.bootfile=path/'proc/sys/kernel/random/boot_id';self.reboot()
  write(path/'proc/cmdline','fixture=AA601')
  self.journal=path/'data/adb/oneplus15_vrr/settings.state';self.setting=path/'setting'
  write(path/'data/adb/magisk/util_functions.sh','MAGISK_VER_CODE=27000\nui_print() { echo "$*"; }\nabort() { echo "$*" >&2; exit 1; }\ninstall_module() { . "$MODPATH/customize.sh"; }\n')
 def props(self,props):
  for k,v in props.items():write(self.u/'properties'/k,v+'\n')
 def run(self,path,args=(),env=None):
  return subprocess.run([*sh,str(path),*args],capture_output=True,text=True,timeout=22,env={**self.env,**(env or {})})
 def install(self,success=True):
  if self.stage.exists():shutil.rmtree(self.stage)
  shutil.copytree(self.tree,self.stage)
  z=self.run(self.stage/'META-INF/com/google/android/update-binary',['3','1','fixture.zip'],{'MODPATH':str(self.stage),'BOOTMODE':'true'})
  assert (z.returncode==0)==success,(z.stdout,z.stderr)
  if success:
   if self.mod.exists():shutil.rmtree(self.mod)
   self.stage.rename(self.mod)
  else:shutil.rmtree(self.stage)
  return z
 def boot(self,fail=''):return self.run(self.mod/'post-fs-data.sh',env={'FAIL_OP':fail})
 def reboot(self):
  for p in (self.src,self.ad):
   orig=Path(str(p)+'.stock')
   if orig.exists():p.unlink();orig.rename(p)
  write(self.mi,f'1 2 0:0 / / rw - mock mock rw\n8 1 0:2 / {self.u}/my_product ro,seclabel - erofs /dev/block/dm-12 ro\n');write(self.bootfile,str(uuid.uuid4())+'\n')
 def svc(self):return self.run(self.mod/'service.sh')
 def plain(self,n):return (self.u/n).read_text() if (self.u/n).is_file() else ''
 def nomutate(self):
  return not any((self.u/x).exists() for x in ['writes','forbidden','launches','mounts'])
 def log(self):return self.plain(str(self.mod.relative_to(self.u)/'native/native165.log'))+self.plain(str(self.mod.relative_to(self.u)/'legacy/vrrd.log'))
 def owned(self,n):
  write(self.journal,'10\n4\n7\nNONE\n');write(self.setting,str(n)+'\n')
def run_tests(W):
 for n,props in [('17',props17),('16-global',props16(False)),('16-cn',props16(True))]:
  f=FW(W/n,props);f.install();ok(f.nomutate(),'installer never mounts or writes settings '+n)
  z=f.boot();assert z.returncode==0,(z.stderr,z.stdout,f.log())
  if n=='17':
   H=lambda p:sha(p.read_bytes())
   t1='24319b3b370ebdba9aacd53ac5f69db407651d7ff8a53835f18a49fda9826d4d'
   t15='e3f972231bb1cf37cd6a57d4b2b7b7b34a579153cfdf0fcefaada4c44f5c1c08'
   ok(H(f.src)=='7b1e698964fc02f212d7ffb360ec8abbb381993c57039d046f8155521874d84a' and H(f.ad)==t1,'17: exact persistent T1 and all-app-max + camera + boost bytes: '+f.log()+z.stderr)
   rows=f.plain('mounts');f.boot();ok(f.plain('mounts')==rows,'17 repeat entry idempotent')
   f.svc();ok(not f.plain('launches') and not f.plain('writes') and not f.plain('forbidden'),'17 no daemon, settings or controls')
   ok(f.run(f.mod/'legacy/vrrd.sh').returncode!=0 and f.run(f.mod/'legacy/service.sh').returncode!=0,'17 direct legacy entry points guarded')
   f.reboot();f.boot();ok(H(f.ad)==t1,'ordinary reboot keeps 1 Hz table')
   for mode,checksum in [('15',t15),('baseline','c861ab7c21f08c2d079a0326dc3919def9196ae886180a30195c8c6212598371'),('stock',sha(B)),('1',t1)]:
    live=H(f.ad);z=f.run(f.mod/'ltpo.sh',[mode]);assert z.returncode==0,z.stderr+z.stdout
    ok(H(f.ad)==live,'save '+mode+' does not touch live mount')
    f.reboot();f.boot();ok(H(f.ad)==checksum,'reboot applies exact '+mode)
   with (f.mod/'native/.boot-lock').open('rb') as lock:
    fcntl.flock(lock,fcntl.LOCK_EX);ok(f.run(f.mod/'ltpo.sh',['stock']).returncode!=0,'real nonblocking kernel mutex')
   f.reboot();z=f.boot('adfr-mount');ok(f.src.read_bytes()==A and f.ad.read_bytes()==B and not (f.mod/'native/.mounted').exists(),'failed second bind restores first')
   hf=f.u/'odm/lib64/libdisplayadfr2minfps_qcom.so';prior=hf.read_bytes()
   f.reboot();write(hf,'74f6ed32b4d8d0aae1c6e02ae581322ad9a1546db0a17a266d465de33bab482c')
   f.boot();ok(H(f.ad)==t1,'audited functionally identical .201 HAL accepted independently of OS number')
   sf=f.u/'system/bin/surfaceflinger';saved_sf=sf.read_bytes()
   f.reboot();write(sf,'aba1a55bd7e84b307d5658f156b49341649559fa4d1a130d4339a3e71211606e')
   f.boot();ok(H(f.ad)==t1,'audited .201 SurfaceFlinger accepted with verified remaining components')
   driver=f.u/'vendor/lib/modules/msm_drm.ko';saved_driver=driver.read_bytes()
   f.reboot();write(driver,'8c1589700eecfcb04d901b2287ee9e52f14b634736dcdacabfdd681b1f2c3212')
   f.boot();ok(H(f.ad)==t1,'all three audited .201 native implementations accepted and default 1Hz matches .301')
   write(driver,saved_driver)
   write(sf,saved_sf);write(hf,prior)
   for fail in ['libdisplayadfr2minfps_qcom.so','msm_drm.ko','surfaceflinger','oplus-services.jar','oplus_vrr_config.json','sys_dynamic_frame_config.xml','mock_chcon']:
    f.reboot();f.boot(fail)
    app_expected = fail not in ('mock_chcon','msm_drm.ko') # a changed display-driver identity invalidates the capability cache until the next complete observation
    floor_expected = fail in ('oplus-services.jar','sys_dynamic_frame_config.xml')
    ok((f.src.read_bytes()!=A)==app_expected and (f.ad.read_bytes()!=B)==floor_expected,'17 independently qualifies '+fail+': '+f.log())
   for p in ['data/system/refresh_rate_config.xml','data/system/multimedia_display_adfr2minfps_config.xml']:
    write(f.u/p,'RUS');f.reboot();f.boot();app_rus=p.endswith('system/refresh_rate_config.xml')
    ok((f.src.read_bytes()==A)==app_rus and (f.ad.read_bytes()!=B)==app_rus,'17 refuses only conflicting policy '+p);(f.u/p).unlink()
   for attr,val in [('ro.build.version.incremental','new'),('ro.build.fingerprint','mismatch'),('ro.product.device','other'),('ro.build.version.sdk','36'),('ro.build.version.release','18')]:
    f.props({attr:val});f.reboot();f.boot();f.svc();ok(f.src.read_bytes()==A and f.ad.read_bytes()==B and not f.plain('launches') and not f.plain('writes'),'17 mismatch no fallback '+attr);f.props({attr:props[attr]})
   f.reboot();write(f.src,A+b'<foreign/>');f.boot();ok(f.src.read_bytes()==A+b'<foreign/>' and f.ad.read_bytes()!=B,'unrecognized refresh XML does not disable independently qualified ADFR2')
   f.reboot();write(f.src,A);write(f.u/'proc/cmdline','OTHER');f.boot();ok(f.src.read_bytes()==A and f.ad.read_bytes()==B,'unknown panel cannot borrow previous hardware observation');f.reboot();write(f.u/'proc/cmdline','panel=AA601')
   ok(f.run(f.mod/'ltpo.sh',['bogus']).returncode!=0,'invalid floor cannot be saved')
   for val in ['1\nEXTRA\n','-1\n','$(touch NEVER)\n','1']:
    write(f.mod/'native/floor.conf',val);f.boot();ok(f.src.read_bytes()==A and f.ad.read_bytes()==B,'bad floor fails closed: '+repr(val))
   write(f.mod/'native/floor.conf','stock\n');f.install();f.reboot();f.boot();ok(H(f.ad)==sha(B),'manager upgrade preserves opt-out')
   f.run(f.mod/'uninstall.sh');f.reboot();ok(f.src.read_bytes()==A and f.ad.read_bytes()==B and not f.plain('writes'),'native removal has no settings side effects')
  else:
   ok((f.mod/'legacy/.mounted').exists() and (f.mod/'legacy/stock.sha256').read_text().strip()==sha(legacy) and f.ad.read_bytes()==B,'native untouched; legacy validated & pinned '+n+': '+f.log())
   ok(not (f.mod/'legacy/pin-pending').exists(),'OS16 enrollment ticket consumed')
   f.svc();time.sleep(.03);ok('legacy/vrrd.sh' in f.plain('launches') and not f.plain('writes'),'16 only verified daemon start requested')
   # Run actual daemon entry: no touchscreen -> orderly cleanup, no setting writes.
   z=f.run(f.mod/'legacy/vrrd.sh');ok(not f.plain('writes') and 'touchscreen not found' in f.log(),'legacy daemon real entry fails closed without input device')
   ok(f.run(f.mod/'native/post-fs-data.sh').returncode!=0 and f.run(f.mod/'ltpo.sh',['1']).returncode!=0,'16 rejects native controls')
   # Run the unmodified production event state machine, including the actual
   # SettingsProvider readback/journal/cleanup flow, with only hardware edges mocked.
   cf=f.mod/'legacy/vrr.conf';cf.write_text(cf.read_text().replace('KEEP_ACTIVE_CAMERA=1','KEEP_ACTIVE_CAMERA=0'))
   write(f.u/'dev/input/event0','mock touchscreen');write(f.setting,'4\n');z=f.run(f.mod/'legacy/vrrd.sh',env={'TEST_DAEMON_SEQUENCE':'1'})
   ok(z.returncode==0 and f.plain('writes').splitlines()==['put:7','put:1','put:7','put:4'] and f.setting.read_text().strip()=='4' and not f.journal.exists(),'actual 16 event loop: active / idle / touch / restore, user 10; '+f.log()+z.stderr)
   cf.write_text(cf.read_text().replace('KEEP_ACTIVE_CAMERA=0','KEEP_ACTIVE_CAMERA=1'));(f.u/'data/adb/oneplus15_vrr/stop.request').unlink()

   f.owned(7);z=f.run(f.mod/'stop.sh');ok(z.returncode==0 and f.setting.read_text().strip()=='4' and not f.journal.exists(),'legacy stop restores owned value')
   f.owned(5);z=f.run(f.mod/'uninstall.sh');ok(z.returncode==0 and f.setting.read_text().strip()=='5' and not f.journal.exists(),'legacy stop preserves external user change')
   f.reboot();write(f.src,legacy+b' ');f.boot();ok(f.src.read_bytes()==legacy+b' ' and not (f.mod/'legacy/.mounted').exists(),'unannounced XML drift rejected')
   f.props({'ro.build.version.incremental':'after16ota'});write(f.src,legacy);countlaunch=f.plain('launches');f.boot();f.svc()
   ok(f.src.read_bytes()==legacy and f.plain('launches')==countlaunch,'OS16 OTA refuses daemon until reinstall')
   f.install();f.reboot();f.boot();ok((f.mod/'legacy/.mounted').exists(),'OS16 reinstall enrolls changed build')
   # OTA to exact native builds (global only), or unsupported 17: never start legacy daemon.
   f.reboot();f.props(props17 if n=='16-global' else {**props17,'ro.product.model':'PLK110'});write(f.src,A);f.owned(7)
   launches=f.plain('launches');f.boot();f.svc()
   if n=='16-global':
    ok(sha(f.ad.read_bytes())==t1 and not f.journal.exists() and f.setting.read_text().strip()=='4','16 to qualified 17 native plus one-time compare and restore')
    writes=f.plain('writes');f.svc();ok(f.plain('writes')==writes,'OS17 migration exactly once')
   else:ok(f.src.read_bytes()==A and f.ad.read_bytes()==B and f.journal.exists() and f.setting.read_text().strip()=='7','unknown 17 keeps journal with zero policy/settings changes')
   ok(f.plain('launches')==launches,'16->17 never starts legacy daemon')
 # Real staged Magisk installer + post-fs-data on older/global and future/China variants.
 # The .201 properties (including unobserved values where labelled fixture) and
 # component fixture here demonstrate routing, not physical .201 panel behaviour.
 for prefix,m,device,product,region in [
   ('201','CPH2747','OP611FL1','CPH2747','EX01'),('next','CPH2747','OP611FL1','CPH2747','EX01'),
   ('cn','PLK110','OP60FFL1','PLK110','CN01'),('in','CPH2745','OP611FL1','CPH2745IN','EX01'),
   ('na','CPH2749','OP611FL1','CPH2749','EX01')]:
  version='17.0.1.201' if prefix=='201' else '17.4.11.987'
  inc='B.R4T3.50a3663-29f0eba-29fce1c' if prefix=='201' else 'fixture_'+prefix; build_id='CP2A.260605.016' if prefix=='201' else 'CP2A.test'; ota=m+('_11.C.80_1800_202610290518' if prefix=='201' else '_11.D.99_future')
  pp={**props17,'ro.product.model':m,'ro.product.device':device,'ro.build.version.oplusrom':'V17.0.0' if prefix=='201' else 'V17.4.0','ro.build.display.id':f'{m}_{version}({region})','ro.build.version.ota':ota,'ro.build.version.incremental':inc,'ro.build.fingerprint':f'OnePlus/{product}/{device}:17/{build_id}/{inc}:user/release-keys'}
  f=FW(W/('native-'+prefix),pp)
  result=f.install();ok('native17' in result.stdout and f.nomutate(),'installer selects native without release-number allowlist: '+prefix)
  f.boot();f.svc();managed=f.run(f.mod/'ltpo.sh',['status'])
  ok('Apps: exact' in managed.stdout and 'ADFR2: exact' in managed.stdout and f.run(f.mod/'legacy/service.sh').returncode!=0 and not f.plain('launches') and not f.plain('writes'), 'binary-compatible components work, no OS17 daemon: '+prefix+': '+f.log())
  if prefix not in ('next','201'):continue
  # Different *bytes*, valid schema. Same four slot meanings, hardware bounds,
  # temperature and privileged scope; no exact hashes for this input.
  candidate=b"""<?xml version="1.0"?>
<refresh_rate_config version="2098010101">
  <config defaultRateId="1-1-2-3" extremeHighEnable="true" maxrefreshsettings="3" appSwitchBoostMaxTemperature="43" />
  <item package="com.example.chess" rateId="1-1-2-2" />
  <item package="com.example.native" rateId="7-1-2-7" />
  <extremeHighRate package="com.example.native" rateId="7" />
</refresh_rate_config>"""
  f.reboot();write(f.src,candidate);f.boot('libdisplayadfr2minfps_qcom.so')
  managed=f.run(f.mod/'action.sh')
  ok('Apps: schema' in managed.stdout and 'ADFR2: off' in managed.stdout and b'appSwitchBoostMaxTemperature="43"' in f.src.read_bytes() and b'package="com.example.chess" rateId="1-1-2-7"' in f.src.read_bytes() and f.ad.read_bytes()==B and 'unrecognized HAL' in managed.stdout+f.log(), 'compatible future app XML + incompatible HAL: usable native app feature; ADFR2 is OEM only: '+managed.stdout+f.log())
  f.reboot();write(f.src,candidate.replace(b'extremeHighEnable="true"',b'extremeHighEnable="false"'));f.boot()
  managed=f.run(f.mod/'action.sh')
  ok('Apps: off' in managed.stdout and 'ADFR2: exact' in managed.stdout and f.run(f.mod/'ltpo.sh',['check-app']).returncode!=0,'ADFR2-only when app schema differs: '+managed.stdout)
  # A bind, writable or unknown backing fs cannot authorize a new schema.
  f.reboot();write(f.src,candidate);write(f.mi,f'1 2 0:0 / / rw - mock mock rw\n8 1 0:2 / {f.u}/my_product rw - ext4 /dev/block/dm-12 rw\n');f.boot()
  ok(f.src.read_bytes()==candidate and f.ad.read_bytes()!=B, 'untrusted writable partition does not qualify generic refresh')
  f.reboot();write(f.src,candidate.replace(b'com.example.chess',b'com.example.chess\0x'));f.boot()
  ok(f.src.read_bytes().count(b'\0')==1 and f.ad.read_bytes()!=B,'binary injection is not treated as an XML newline')
  # Both semantically compatible overlays can activate together, and second-bind failure still restores originals.
  from schema_adfr import base as drifted_table
  f.reboot();write(f.src,candidate);write(f.ad,drifted_table);f.boot()
  managed=f.run(f.mod/'ltpo.sh',['status'])
  ok('Apps: schema' in managed.stdout and 'ADFR2: schema' in managed.stdout and b'1 1 1 1 1 1 1 1 1 1</reserve_minfps_level1>' in f.ad.read_bytes(),'full native path on structurally compatible unseen XML: '+managed.stdout)
  f.reboot();f.boot('adfr-mount');ok(f.src.read_bytes()==candidate and f.ad.read_bytes()==drifted_table and not (f.mod/'native/.mounted').exists(),'runtime second-bind failure restores both dynamic stock identities')
  f.reboot();write(f.src,candidate);f.ad.write_bytes(b'<unknown/>');(f.u/'data/system').mkdir(parents=True,exist_ok=True);(f.u/'data/system/refresh_rate_config.xml').symlink_to('missing')
  f.boot();f.svc();ok(f.src.read_bytes()==candidate and f.ad.read_bytes()==b'<unknown/>' and not f.plain('launches') and not f.plain('writes'),'neither policy compatible: no native changes and no legacy fallback')
 for tag,overrides in [('bad-sdk17',{'ro.build.version.sdk':'36'}),('other17',{'ro.product.model':'CPH2700'}),('custom17',{'ro.build.fingerprint':'lineage/foo/device:17/custom:userdebug/test-keys'}),('wrong-rom17',{'ro.build.version.oplusrom':'V16.2.0'}),('wrong-display17',{'ro.build.display.id':'PLK110_17.0.1.201(CN01)'}),('mixed-cn17',{'ro.product.model':'PLK110','ro.product.device':'OP611FL1'})]:
  f=FW(W/tag,{**props17,**overrides});f.install(False);ok(f.nomutate(),'installer rejects mismatched 17 '+tag)
 for m,product in [('CPH2745','CPH2745IN'),('CPH2749','CPH2749')]:
  pp={k:v.replace('CPH2747',m) for k,v in props16(False).items()};pp['ro.build.fingerprint']=f'OnePlus/{product}/OP611FL1:16/BP2A.250605.015/fixture16:user/release-keys'
  f=FW(W/('16-'+m),pp);f.install();f.boot();ok((f.mod/'legacy/.mounted').is_file() and f.ad.read_bytes()==B,'OS16 variant gated by real product/device identity: '+m)
 for tag,overrides in [('bad-sdk',{'ro.build.version.sdk':'35'}),('other',{'ro.product.model':'Other'}),('custom',{'ro.build.fingerprint':'lineage/foo/device:16/custom:userdebug/test-keys'}),('wrong-rom',{'ro.build.version.oplusrom':'V17.0.0'}),('wrong-display',{'ro.build.display.id':'CPH2747_16.0.1.2(CN01)'})]:
  f=FW(W/tag,{**props16(False),**overrides});f.install(False);ok(f.nomutate(),'installer rejects '+tag)
 f=FW(W/'unsafe-state',props17);f.install()
 for path in ('native/native165.log','native/.boot-lock','native/.mounted','native/patched/refresh_rate_config.xml','native/patched/multimedia_display_adfr2minfps_config.xml'):
  link=f.mod/path;link.parent.mkdir(parents=True,exist_ok=True);canary=f.u/'state-test-canary';write(canary,'keep')
  link.symlink_to(canary);f.boot();ok(canary.read_text()=='keep' and f.nomutate(),'damaged/symlinked runtime state stays untouched: '+path);link.unlink()
 f=FW(W/'conflicts',props17);other=f.mods/'OnePlus15-165HZ-Native';other.mkdir();write(other/'native165.conf','PROFILE=stock-caps\nBOOST_165=0\n')
 f.install(False);ok(f.nomutate() and not (other/'disable').exists(),'active Native is rejected, never disabled by installer')
 write(other/'disable','');write(other/'.ltpo-next-boot','not to be copied');f.install();f.boot()
 ok((f.mod/'native/native165.conf').read_text().startswith('PROFILE=stock-caps\nBOOST_165=0\n') and not list(f.mod.rglob('.ltpo-next-boot')),'only validated old Native preferences survive')
 f.reboot();(other/'disable').unlink();f.boot();ok(f.src.read_bytes()==A and f.ad.read_bytes()==B,'active competing module blocks boot')
 write(other/'disable','');(f.u/'data/adb/modules_update/OnePlus15-ADFR165-HighNit').mkdir()
 f.boot();f.install(False);ok(f.src.read_bytes()==A and f.ad.read_bytes()==B,'pending competing update blocks install and boot')
 f=FW(W/'19migration',props16(False));write(f.mod/'module.prop','id=OnePlus15-165HZ-LTPO\nversionCode=10900\n')
 write(f.mod/'vrr.conf','DAEMON=0\nCAMERA_PKGS="com.oplus.camera"\n');write(f.mod/'.vrrd.pid','1\n');write(f.mod/'uninstall.sh','exit 65\n')
 f.install();f.boot();f.svc();ok(not f.plain('launches') and not (f.mod/'.vrrd.pid').exists() and (f.mod/'.legacy-owner').exists() and (f.mod/'legacy/vrr.conf').read_text().startswith('DAEMON=0'),'in-place audited legacy upgrade retains disabled daemon without stale PID')
 for corrupt in ['DAEMON=$(false)\n','DAEMON=1\nDAEMON=0\n','UNKNOWN=1\n','CAMERA_PKGS="foo/bar"\n']:
  write(f.mod/'legacy/vrr.conf',corrupt);f.install(False);ok(not f.plain('launches'),'invalid config never sourced: '+repr(corrupt))
 f=FW(W/'18migration',props16(False));write(f.mod/'module.prop','id=OnePlus15-165HZ-LTPO\nversionCode=10800\n')
 write(f.mod/'vrr.conf',(TREE/'tests/legacy18.conf').read_bytes());write(f.mod/'uninstall.sh','exit 65\n');write(f.mod/'.vrrd.pid','1\n');f.install();f.boot();f.svc()
 ok('legacy/vrrd.sh' in f.plain('launches') and (f.mod/'legacy/.mounted').is_file() and not (f.mod/'.vrrd.pid').exists(),'exact shipped v1.8 preferences migrate in place; no stale PID or previous uninstaller')
 ok('LEARN_CAMERA_USERS=0' in (f.mod/'legacy/vrr.conf').read_text() and 'DEBUG=1' not in (f.mod/'legacy/vrr.conf').read_text(),'v1.8 implicit camera history/debug defaults not migrated as opt-ins')
 f=FW(W/'fresh-badjournal',props17);f.owned(7);f.install();f.boot();f.svc()
 ok(f.journal.exists() and f.setting.read_text().strip()=='7' and not f.plain('writes'),'no legacy ownership: native leaves journal and settings alone')
 # Real install/boot/late refresh/diagnostic flow on supplied OEM XML.
 import xml.etree.ElementTree as ET
 f=FW(W/'app-policies',props17);g=f.u/'data/system/packages.list'; d=f.u/'camera-dump'
 names={'com.chess':(11001,5),'io.newgame.checkmate':(11002,42),'com.fresh.camera':(11003,1),'org.telegram.messenger':(11004,33),'com.tencent.mm':(11005,100),'com.android.systemui':(1000,1),'com.android.settings':(1000,1),'com.oplus.aod':(12222,1),'com.fake.thermal':(12000,17),'com.quiet.reader':(12001,4),'com.bad.noperms':(12002,4),'android.view.cts':(12003,1),'com.oplus.camera':(11123,17)}
 def catalogue():
  write(g,''.join(f'{n} {uid} 0 /data/user/0/{n} default none 0 {ver} 1 @null\n' for n,(uid,ver) in names.items()))
 def dump(cams):
  return 'Permissions:\n  Owner: com.bad.noperms\nPackages:\n'+''.join('  Package ['+n+'] (1):\n    requested permissions:\n      android.permission.CAMERA\n    User 0: installed=true\n' for n in cams)+'  Package [com.bad.noperms] (2):\n    requested permissions:\n      android.permission.CAMERA2\n    runtime permissions:\n      android.permission.CAMERA: granted=true\nShared users:\n  Package [com.quiet.reader] (4):\n    requested permissions:\n      android.permission.CAMERA\n'
 def policies():
  root=ET.fromstring(f.src.read_bytes()); am={}
  for n in root.findall('item'):am[(n.get('package'),n.get('activity'))]=dict(n.attrib)
  cs={n.get('package') for n in root.findall('cameraOverride')}
  return am,cs
 def base(f,pr='all-app-max',cam='1'):
  return subprocess.run(['awk','-v','profile='+pr,'-v','camera='+cam,'-v','boost=1','-f',str(f.mod/'native/patch.awk'),str(f.src)+'.stock'],check=True,capture_output=True).stdout
 catalogue();write(d,dump(['com.fresh.camera','com.tencent.mm']))
 f.install();ok((f.mod/'native/.camera-candidates').is_file(), 'installation scans actual requested CAMERA before first reboot')
 z=f.boot();am,cs=policies();assert f.plain('mounts'),(z.stderr,f.log())
 actual=f.src.read_bytes();ref=ET.fromstring(base(f));rows={ (n.get('package'),n.get('activity')):dict(n.attrib) for n in ref.findall('item') }
 candidate=f.mod/'native/patched/refresh_rate_config.xml'
 ok((candidate.stat().st_mode&0o777)==0o640 and ((f.mod/'native/.camera-candidates').stat().st_mode&0o777)==0o600,'generated inventory private (system-group XML and root-only snapshot)')
 ok(sha(f.ad.read_bytes())==t1 and ref.find('config').attrib==ET.fromstring(actual).find('config').attrib,'all 165 ADFR2 floor bytes and config/FOD/temperature controls unchanged')
 selected={'com.chess','io.newgame.checkmate','com.fresh.camera','org.telegram.messenger','com.tencent.mm','com.quiet.reader','com.bad.noperms','com.oplus.camera'}
 for n in selected:
  a=am[n,None];ok(a['rateId'][-1]=='7' and a['enableWinOverride']=='false' and a['disableViewOverride']=='true','explicit package rules '+n)
 for key,a in rows.items():
  b=am[key];n,activity=key
  if n not in selected:assert a==b,(key,a,b)
  else:
   exp={**a,'rateId':a['rateId'][:-1]+'7','enableWinOverride':'false','disableViewOverride':'true'}
   if a.get('appreqfirst')=='true':exp['appreqfirst']='false'
   if key==('com.tencent.mm','com.tencent.mm.plugin.voip.ui.VideoActivity'):
    del exp['lowRateWinType'],exp['applowRefreshRate']
   assert b==exp,(key,b,exp)
 ok(True,'full independent OEM item attribute diff including all selected activities, stock thermal/system apps and lower 3 slots')
 ok(set(am)-set(rows)=={(n,None) for n in selected if (n,None) not in rows},'missing normal package rules added exactly once')
 for n in ['com.fresh.camera','org.telegram.messenger','com.tencent.mm','com.oplus.camera']:ok(n in cs,'CAMERA or shipped known camera '+n)
 ok(cs==({e.get('package') for e in ref.findall('cameraOverride')}|{'com.fresh.camera','org.telegram.messenger','com.tencent.mm','com.oplus.camera'}),'no camera overrides for chess, all-UID, lookalike or shared section')
 v=am['com.tencent.mm','com.tencent.mm.plugin.voip.ui.VideoActivity']
 ok(v['rateId']=='2-2-2-7' and 'applowRefreshRate' not in v and 'lowRateWinType' not in v,'WeChat video activity no longer asks for 30/60 on High')
 msg=f.run(f.mod/'ltpo.sh',['check-app'])
 assert msg.returncode==0,(msg.stdout,msg.stderr,f.log())
 ok(all(x in msg.stdout for x in ['foreground=com.chess','high_slot=7','window_vote_block=1','camera_override=0','active_mode_hz=165.0','render_rate=60.0']) and 'private hardware name' not in msg.stdout,'delayed read-only diagnostic matches active mode ID (not first mode), separates render rate')
 ok(not f.plain('writes') and not f.plain('launches') and not f.plain('forbidden'),'native uses no settings write, daemon or unrestricted dump')
 # Unknown camera app installed after update. User can rescan + one reboot;
 # normal boot worker also refreshes this list ONCE without a live mount.
 names['com.newly.installed']=(11990,7);del names['com.fresh.camera'];catalogue();write(d,dump(['com.newly.installed','com.tencent.mm']))
 z=f.run(f.mod/'ltpo.sh',['rescan-camera']);ok(z.returncode==0 and f.src.read_bytes()==actual,'explicit CAMERA refresh neither mutates live overlay nor needs second install')
 f.reboot();f.boot();am,cs=policies()
 ok('com.newly.installed'in cs and ('com.newly.installed',None)in am and 'com.fresh.camera'not in cs and ('com.fresh.camera',None)not in am,'new client covered on next reboot; removed private package no longer in XML')
 names['com.newly.installed']=(11990,8);catalogue();write(d,dump(['com.tencent.mm']))
 f.reboot();f.boot();am,cs=policies()
 ok('com.newly.installed' not in cs and am['com.newly.installed',None]['rateId'][-1]=='7','new app version does not inherit old CAMERA classification')
 before=f.src.read_bytes();names['com.after.update']=(11550,8);catalogue();write(d,dump(['com.after.update','com.tencent.mm']));cache=f.mod/'native/.camera-candidates'
 cached=cache.read_bytes();write(f.u/'failcamera','');ok(f.run(f.mod/'ltpo.sh',['rescan-camera']).returncode!=0 and cache.read_bytes()==cached,'partial/truncated PM query does not replace previous private cache')
 (f.u/'failcamera').unlink();f.svc();ok(f.src.read_bytes()==before and 'com.after.update' in cache.read_text(),'late boot snapshot updates next run only, no resident process')
 f.reboot();f.boot();am,cs=policies();ok('com.after.update' in cs,'late boot scan automatically applied on following boot')
 for k,v in [('link',''),('corrupt','malformed candidate = fake\n'),('inflight','')]:
  f.reboot();catalogue()
  if k=='link':
   real=g.with_suffix('.save');g.rename(real);g.symlink_to(real)
  elif k=='inflight': write(Path(str(g)+'.tmp'),'unfinished')
  else:write(g,v)
  f.boot();ok(sha(f.src.read_bytes())=='7b1e698964fc02f212d7ffb360ec8abbb381993c57039d046f8155521874d84a' and sha(f.ad.read_bytes())==t1,'bad package input -> fixed rc1 policy; 1Hz remains '+k)
  if k=='link':g.unlink();real.rename(g)
  if k=='inflight':Path(str(g)+'.tmp').unlink()
 f.reboot();catalogue();z=f.boot('adfr-mount')
 ok(f.src.read_bytes()==A and f.ad.read_bytes()==B,'private dynamic first bind rolls back if second mount fails')
 f.reboot();cfg=f.mod/'native/native165.conf';cfg.write_text(cfg.read_text().replace('CAMERA_165=1','CAMERA_165=0'));f.boot()
 am,cs=policies();ok(cs=={n.get('package') for n in ET.fromstring(A).findall('cameraOverride')} and am['io.newgame.checkmate',None]['rateId'][-1]=='7','CAMERA opt-out preserves normal app max without injecting any exemption')
 f.reboot();cfg.write_text(cfg.read_text().replace('PROFILE=all-app-max','PROFILE=stock-caps'));f.boot()
 ok(sha(f.src.read_bytes())=='0eb5df30e237e6f546c4b616be14001e95dafd1794fb14717b4f6740d5f248c3','stock-caps profile never injects per-app inventory or disables window votes')
 for stub in (p for p in R.rglob('*.sh')):
  z=subprocess.run([*sh,'-n',str(stub)],capture_output=True)
  ok(z.returncode==0,'syntax '+str(stub.relative_to(R)))
if __name__=='__main__':
 with tempfile.TemporaryDirectory(prefix='op15-unified-') as td:run_tests(Path(td))
 print('TOTAL',count,'checks passed',sh,fl)
