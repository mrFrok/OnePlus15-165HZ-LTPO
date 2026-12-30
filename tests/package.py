#!/usr/bin/env python3
"""Deterministic ZIP. Do not package generated state, caches, personal configs or ROMs."""
from pathlib import Path
import sys,zipfile,stat,subprocess,tempfile,os,struct
root=Path(__file__).resolve().parents[1]
files=['module.prop','skip_mount','LICENSE','README.ru.md','CHANGELOG.ru.md','platform.sh','customize.sh','post-fs-data.sh','service.sh','action.sh','stop.sh','recover-owned.sh','ltpo.sh','uninstall.sh','META-INF/com/google/android/update-binary','META-INF/com/google/android/updater-script']
files+=['legacy/'+n for n in ('action.sh','camera_pkgs.default','common.sh','diag.sh','post-fs-data.sh','scan_camera_pkgs.sh','service.sh','stop.sh','uninstall.sh','vrr.conf','vrrd.sh','xml_patch.awk')]
files+=['native/'+n for n in ('action.sh','common.sh','expected.sha256','expected-adfr.sha256','capabilities.sh','schema-refresh.awk','schema-adfr.awk','native165.conf','floor.conf','patch.awk','patch-adfr.awk','app-list.awk','app-rules.awk','check-app-rules.awk','inventory.sh','app-check.sh','camera-scan.sh','post-fs-data.sh')]
files+=['tests/'+n for n in ('README.md','integration.py','schema_refresh.py','schema_adfr.py','capabilities.py','check-rom17.py','legacy_unit.py','native_xml.py','rc2_xml.py','legacy18.conf','package.py')]
# Use explicit sources in the public module/ layout and keep the flat
# installable ZIP layout unchanged. The packaged source can repackage itself.
repo=(root/'module/module.prop').is_file()
target=Path(sys.argv[1]).resolve()
source=lambda n: (root/'module'/n if repo and not n.startswith(('tests/','docs/')) and n not in ('LICENSE','README.ru.md','CHANGELOG.ru.md','README.md','CHANGELOG.md') else root/n)
files += [n for n in ('native/display-modes.awk','README.md','CHANGELOG.md','tests/ci.py','tests/run.sh','docs/v1.8-README.md','docs/v1.8-README.ru.md','docs/native17-qualification.md') if source(n).is_file()]
assert all(target != source(n).resolve() for n in files)
# Build the read-only compatibility checker from the included Go source.
# The APK/module release ZIP contains the Linux/AArch64 static executable and
# the exact source code. Firmware and private reference files are NOT packaged.
go_src=root/'tools/driverabi'
helper_sources=sorted(p.relative_to(root).as_posix() for pattern in ('*.go','go.mod','generate-display-profiles.py') for p in go_src.glob(pattern))
assert helper_sources and all(not (root/n).is_symlink() for n in helper_sources)
files+=helper_sources
files.append('tests/driver_abi.py')
orig_source=source
source=lambda n: root/n if n.startswith('tools/') else orig_source(n)
def build_helper(temp):
 prebuilt=root/'native/driver-abi'
 dst=Path(temp)/'driver-abi'
 if not repo and prebuilt.is_file():
  # A release archive can repack its own validated binary without Go installed.
  dst.write_bytes(prebuilt.read_bytes())
 else:
  go=os.environ.get('GO','go')
  env={**os.environ,'CGO_ENABLED':'0','GOOS':'linux','GOARCH':'arm64','GOTOOLCHAIN':'local','GO111MODULE':'on','GOWORK':'off'}
  subprocess.run([go,'build','-trimpath','-buildvcs=false','-ldflags','-s -w -buildid=','-o',str(dst),'.'],cwd=go_src,env=env,check=True)
 # ELF64 little endian, EM_AARCH64. Never silently package a host executable.
 a=dst.read_bytes();assert a[:6]==b"\x7fELF\x02\x01" and a[18:20]==b"\xb7\x00" and len(a)<8<<20
 phoff=struct.unpack_from('<Q',a,32)[0];psz,pnum=struct.unpack_from('<HH',a,54)
 assert psz==56 and 0<pnum<32 and phoff+pnum*psz<=len(a)
 assert all(struct.unpack_from('<I',a,phoff+i*psz)[0] not in (2,3) for i in range(pnum)), 'helper must be static, no host/Android linker dependency'
 return a
with tempfile.TemporaryDirectory(prefix='ltpo-abi-build-') as td:
 helper=build_helper(td)
 with zipfile.ZipFile(target,'x',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
  for n in sorted(files+['native/driver-abi']):
   if n=='native/driver-abi':data=helper
   else:
    p=source(n);assert p.is_file() and not p.is_symlink();data=p.read_bytes()
   i=zipfile.ZipInfo(n,(2026,12,29,0,0,0));i.create_system=3;i.compress_type=zipfile.ZIP_DEFLATED
   i.external_attr=(stat.S_IFREG|(0o755 if n.endswith('.sh') or n.endswith('update-binary') or n=='native/driver-abi' else 0o644))<<16
   z.writestr(i,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
with zipfile.ZipFile(target) as z:assert z.testzip() is None and sorted(z.namelist())==sorted(files+['native/driver-abi'])
print(target)
