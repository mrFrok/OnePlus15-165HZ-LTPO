#!/usr/bin/env python3
"""Exercise the actual release ZIP privately, without redistribution of OEM XML.

The default fixture is wholly synthetic. Replace only the stock / static-output
SHA-256 literals in a temporary *test copy* of the release, never production
files or deliverables. Expected synthetic output bytes are computed independently
of the AWK implementation. Exact-stock testing is a separate, optional mode.
"""
import argparse, hashlib, os, re, shutil, subprocess as sp, sys, tempfile
from pathlib import Path
from zipfile import ZipFile

ROOT=Path(__file__).resolve().parents[1]
def sha(b): return hashlib.sha256(b).hexdigest()
def run(*a): sp.run([str(x) for x in a], check=True)

def fixtures():
    # Match the production parser's deliberately fixed cardinalities without
    # any stock rows or copied contents. The named examples below are authored
    # minimal cases for the documented regression tests.
    normal={1:209, 2:528, 3:1216}; items=[]
    for p in ('com.chess','com.jetstartgames.chess','uk.co.aifactory.chessfree','com.tencent.mm'):
        items.append(f'  <item package="{p}" rateId="2-2-2-2" />');normal[2]-=1
    items.append('  <item package="com.android.systemui" rateId="1-2-2-3" />');normal[3]-=1
    items.append('  <item package="com.tencent.mm" activity="com.tencent.mm.plugin.voip.ui.VideoActivity" rateId="2-2-2-3" applowRefreshRate="30" lowRateWinType="1" />')
    for slot,n in normal.items():
        items.extend(f'  <item package="com.fixture.slot{slot}.p{i}" rateId="1-1-2-{slot}" />' for i in range(n))
    items.extend(f'  <item package="com.fixture.activity.p{i}" activity="com.fixture.A" rateId="1-1-2-3" appreqfirst="true" />' for i in range(25))
    items.extend(f'  <item package="com.fixture.p{i}" rateId="1-1-2-4" />' for i in range(2174-len(items)))
    assert len(items)==2174
    lines=['<?xml version="1.0" encoding="UTF-8"?>','<refresh_rate_config version="20980101">',
           '  <config defaultRateId="1-1-2-3" maxrefreshsettings="3" appSwitchBoostMaxTemperature="47" />',
           '  <cameraOverride package="com.fixture.stockcamera" />']+items+['  <extremeHighRate package="com.fixture.game" rateId="7" />','</refresh_rate_config>']
    a='\r\n'.join(lines).encode()
    b_lines=['<?xml version="1.0"?>','<syntheticAdfr>','  <version>20250925</version>',
             '  <sensor_enable>0</sensor_enable>','  <reserve_mode>165</reserve_mode>',
             '  <reserve_minfps_level1>33 33 165 33 165 33 165 33 165 33</reserve_minfps_level1>']
    b_lines+=['  <!-- synthetic filler; not from firmware -->']*(166-len(b_lines))+['</syntheticAdfr>']
    b=('\n'.join(b_lines)+'\n').encode()
    assert len(b.splitlines())==167
    return a,b

def refresh_oracle(a,profile,boost,camera):
    result=[]
    for ln in a.split(b'\n'):
        if ln.lstrip().startswith(b'<config '):
            ln=ln.replace(b'defaultRateId="1-1-2-3"',b'defaultRateId="1-1-2-7"').replace(b'maxrefreshsettings="3"',b'maxrefreshsettings="7"')
            if boost=='1':ln=ln.replace(b' maxrefreshsettings=',b' defaultMaxRate="165" maxrefreshsettings=')
            if camera=='1':
                ln=ln.replace(b'<config ',b'<config highLightCameraRate="7" ').replace(b'/>',b'/><cameraOverride package="com.oplus.camera" /><item package="com.oplus.camera" rateId="1-1-2-7" enableWinOverride="false" />')
        elif ln.lstrip().startswith(b'<item '):
            r=re.search(rb'rateId="([0-9]-[0-9]-[0-9]-)([0-9])"',ln);assert r
            slot=r[2]
            if ((profile=='stock-caps' and slot==b'3') or
                (profile=='all-app-max' and slot in (b'1',b'2',b'3') and
                 not any(b' '+x+b'="' in ln for x in (b'activity',b'appreqfirst',b'applowRefreshRate',b'lowRateWinType')))):
                ln=ln[:r.start(2)]+b'7'+ln[r.end(2):]
        result.append(ln)
    return b'\n'.join(result)

def adfr_oracle(b,k):
    high, dim=k.split('/')
    vals=['1' if high=='1' else '33']*2
    tail={'0':['165','33'],'1':['165','15'],'T1':['1','1'],'T15':['15','15']}[dim]
    vals+=tail*4
    src=b'<reserve_minfps_level1>33 33 165 33 165 33 165 33 165 33</reserve_minfps_level1>'
    dst=('<reserve_minfps_level1>'+' '.join(vals)+'</reserve_minfps_level1>').encode()
    assert b.count(src)==1
    return b.replace(src,dst)

def synthetic(tree, inputs):
    a,b=fixtures(); s=inputs/'refresh.xml';d=inputs/'adfr.xml'
    s.write_bytes(a);d.write_bytes(b)
    native=tree/'native'; common=(native/'common.sh').read_text()
    remap={'a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb':sha(a),
           '5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8':sha(b)}
    for old in remap: assert old in common, 'exact stock gate must be present in production'
    for name,input_data,oracle in [('expected.sha256',a,lambda x,k:refresh_oracle(x,*k.split('/'))),
                                   ('expected-adfr.sha256',b,adfr_oracle)]:
        keys=set()
        for row in (native/name).read_text().splitlines():
            old,key=row.split()
            assert old in common and re.fullmatch('[a-f0-9]{64}',old)
            if key=='0/0' and name=='expected-adfr.sha256':
                assert remap[old]==sha(b); keys.add(key); continue
            assert old not in remap
            keys.add(key);remap[old]=sha(oracle(input_data,key))
        expected=({f'{p}/{v}/{c}' for p in ('stock-caps','all-app-max') for v in '01' for c in '01'}
                  if name=='expected.sha256' else {'0/0','0/1','1/0','1/1','1/T1','1/T15'})
        assert keys==expected
    # All alterations are limited to these explicit files in a temporary copy.
    # This never touches the production package or sources.
    for rel in ('native/common.sh','native/expected.sha256','native/expected-adfr.sha256',
                'tests/integration.py','tests/rc2_xml.py'):
        p=tree/rel;txt=p.read_text()
        for old,new in remap.items(): txt=txt.replace(old,new)
        p.write_text(txt)
    return s,d

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stock',nargs=2,type=Path,metavar=('REFRESH_XML','ADFR_XML'))
    args=parser.parse_args()
    stock=[p.resolve(strict=True) for p in args.stock] if args.stock else None
    with tempfile.TemporaryDirectory(prefix='ltpo-ci-') as td:
        w=Path(td); z=w/'module.zip'; tree=w/'zip-extracted';tree.mkdir()
        run(sys.executable,ROOT/'tests/package.py',z)
        with ZipFile(z) as archive:
            assert archive.testzip() is None
            archive.extractall(tree)
        run(sys.executable,tree/'tests/legacy_unit.py')
        run(sys.executable,tree/'tests/schema_refresh.py',*([stock[0]] if stock else []))
        run(sys.executable,tree/'tests/schema_adfr.py',*([stock[1]] if stock else []))
        run(sys.executable,tree/'tests/capabilities.py')
        # Always build/test the actual source helper on the host. A device
        # checker is never executed on the host in an emulated Android path.
        go=os.environ.get('GO','go')
        subprocess_env={**os.environ,'CGO_ENABLED':'0','GO111MODULE':'on','GOTOOLCHAIN':'local','GOWORK':'off'}
        subprocess_env.pop('GOOS',None);subprocess_env.pop('GOARCH',None)
        sp.run([go,'test','.'],cwd=tree/'tools/driverabi',env=subprocess_env,check=True)
        host_helper=w/'driver-abi-host'
        sp.run([go,'build','-trimpath','-buildvcs=false','-o',str(host_helper),'.'],cwd=tree/'tools/driverabi',env=subprocess_env,check=True)
        run(sys.executable,tree/'tests/driver_abi.py',host_helper)
        if stock:
            a,b=stock
            run(sys.executable,tree/'tests/native_xml.py',a,b)
        else:
            print('SYNTHETIC AND MOCKED: no claim of actual ROM validation.',flush=True)
            test_tree=w/'synthetic-only';shutil.copytree(tree,test_tree)
            inputs=w/'fixture-inputs';inputs.mkdir();a,b=synthetic(test_tree, inputs)
            tree=test_tree
        run(sys.executable,tree/'tests/rc2_xml.py',a)
        run(sys.executable,tree/'tests/integration.py',a,b)
    print('Release archive checks passed.',flush=True)

if __name__=='__main__':main()
