#!/usr/bin/env python3
"""Deterministic ZIP. Do not package generated state, caches, personal configs or ROMs."""
from pathlib import Path
import sys,zipfile,stat
root=Path(__file__).resolve().parents[1]
files=['module.prop','skip_mount','LICENSE','README.ru.md','CHANGELOG.ru.md','platform.sh','customize.sh','post-fs-data.sh','service.sh','action.sh','stop.sh','recover-owned.sh','ltpo.sh','uninstall.sh','META-INF/com/google/android/update-binary','META-INF/com/google/android/updater-script']
files+=['legacy/'+n for n in ('action.sh','camera_pkgs.default','common.sh','diag.sh','post-fs-data.sh','scan_camera_pkgs.sh','service.sh','stop.sh','uninstall.sh','vrr.conf','vrrd.sh','xml_patch.awk')]
files+=['native/'+n for n in ('action.sh','common.sh','expected.sha256','expected-adfr.sha256','native165.conf','floor.conf','patch.awk','patch-adfr.awk','app-list.awk','app-rules.awk','check-app-rules.awk','inventory.sh','app-check.sh','camera-scan.sh','post-fs-data.sh')]
files+=['tests/'+n for n in ('README.md','integration.py','legacy_unit.py','native_xml.py','rc2_xml.py','legacy18.conf','package.py')]
# Use explicit sources in the public module/ layout and keep the flat
# installable ZIP layout unchanged. The packaged source can repackage itself.
repo=(root/'module/module.prop').is_file()
target=Path(sys.argv[1]).resolve()
source=lambda n: (root/'module'/n if repo and not n.startswith(('tests/','docs/')) and n not in ('LICENSE','README.ru.md','CHANGELOG.ru.md','README.md','CHANGELOG.md') else root/n)
files += [n for n in ('README.md','CHANGELOG.md','tests/ci.py','tests/run.sh','docs/v1.8-README.md','docs/v1.8-README.ru.md') if source(n).is_file()]
assert all(target != source(n).resolve() for n in files)
with zipfile.ZipFile(target,'x',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for n in sorted(files):
  p=source(n);assert p.is_file() and not p.is_symlink()
  i=zipfile.ZipInfo(n,(2026,12,29,0,0,0));i.create_system=3;i.compress_type=zipfile.ZIP_DEFLATED
  i.external_attr=(stat.S_IFREG|(0o755 if n.endswith('.sh') or n.endswith('update-binary') else 0o644))<<16
  z.writestr(i,p.read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
with zipfile.ZipFile(target) as z:assert z.testzip() is None and sorted(z.namelist())==sorted(files)
print(target)
