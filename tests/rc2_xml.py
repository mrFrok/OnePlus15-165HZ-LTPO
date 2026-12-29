#!/usr/bin/env python3
"""Independent, host-only rc2 positive/differential and negative verification."""
import hashlib, os, re, shlex, subprocess as sp, sys, tempfile
from pathlib import Path
from xml.etree import ElementTree as ET
TREE=Path(__file__).resolve().parents[1]
N=(TREE/'module' if (TREE/'module/module.prop').is_file() else TREE)/'native'
fixture=Path(sys.argv[1]).resolve(); data=fixture.read_bytes()
assert hashlib.sha256(data).hexdigest()=='a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb'
awk=shlex.split(os.environ.get('TEST_AWK','awk')); count=0
def ok(c, s):
    global count
    assert c, s
    print('PASS',s);count+=1
def run(prog,path,**variables):
    opt=[s for k,v in variables.items() for s in ('-v',f'{k}={v}')]
    return sp.run(awk+opt+['-f',str(N/prog),str(path)],capture_output=True,env={**os.environ,'LC_ALL':'C'})
def repl(b,old,new):
    assert old in b,old; return b.replace(old,new,1)
with tempfile.TemporaryDirectory() as td:
    t=Path(td);a,b,c,o=[t/n for n in ('apps','base','cams','output')]
    names={'com.chess','com.jetstartgames.chess','uk.co.aifactory.chessfree','com.new.viewfinder','com.new.reader','com.tencent.mm'}
    a.write_text('\n'.join(sorted(names))+'\n');c.write_text('com.new.viewfinder\ncom.tencent.mm\n')
    for camera in ('0','1'):
        r=run('patch.awk',fixture,profile='all-app-max',boost='1',camera=camera);r.check_returncode();b.write_bytes(r.stdout)
        key=f'all-app-max/1/{camera}'
        hashes={l.split()[1]:l.split()[0] for l in (N/'expected.sha256').read_text().splitlines()}
        ok(hashlib.sha256(r.stdout).hexdigest()==hashes[key],'exact pinned rc1 template '+key)
        kw={'apps':a,'cams':c,'camera':camera}
        r=run('app-rules.awk',b,**kw);r.check_returncode();final=r.stdout;o.write_bytes(final)
        root=ET.fromstring(final);ref=ET.fromstring(b.read_bytes())
        ok(run('check-app-rules.awk',o,base=b,**kw).returncode==0,'independent verifier accepts complete output '+key)
        # Compare ordered original XML node structure; no omission, duplicate,
        # reordering, child changes or new attributes except the policy deltas.
        for old,new in zip(ref,root):
            olda=dict(old.attrib); p=olda.get('package');act=olda.get('activity')
            if old.tag=='item' and p in names:
                olda.update(rateId=olda['rateId'][:-1]+'7',enableWinOverride='false',disableViewOverride='true')
                if olda.get('appreqfirst')=='true':olda['appreqfirst']='false'
                if p=='com.tencent.mm' and act=='com.tencent.mm.plugin.voip.ui.VideoActivity' and camera=='1':
                    del olda['applowRefreshRate'],olda['lowRateWinType']
            assert old.tag==new.tag and olda==new.attrib and old.text==new.text
            assert [ET.tostring(x) for x in old]==[ET.tostring(x) for x in new]
        ok(len(ref)>2000,'ordered independent diff for >2000 OEM elements, including nonselected policies '+key)
        for chess in ('com.chess','com.jetstartgames.chess','uk.co.aifactory.chessfree'):
            nodes=[i for i in root.findall('item') if i.get('package')==chess and i.get('activity') is None]
            ok(len(nodes)==1 and nodes[0].get('rateId')=='2-2-2-7' and nodes[0].get('enableWinOverride')=='false' and nodes[0].get('disableViewOverride')=='true','factory chess entry on High; lower slots unchanged: '+chess+' '+key)
        cams={i.get('package') for i in root.findall('cameraOverride')}
        ok('com.chess' not in cams and 'com.new.reader' not in cams and ('com.new.viewfinder' in cams)==(camera=='1'),'camera opt-in narrowly scoped '+key)
        corrupt=[
            ('thermal',repl(final,b'appSwitchBoostMaxTemperature="47"',b'appSwitchBoostMaxTemperature="85"')),
            ('glob',repl(final,b'</refresh_rate_config>',b'<item package="*" rateId="7-7-7-7"/>\n</refresh_rate_config>')),
            ('new ordinary first slot',repl(final,b'<item package="com.new.reader" rateId="1-1-2-7"',b'<item package="com.new.reader" rateId="7-1-2-7"')),
            ('foreign entry',repl(final,b'</refresh_rate_config>',b'  <cameraOverride package="com.not.installed" />\r\n</refresh_rate_config>')),
            ('duplicate new ordinary app',repl(final,b'</refresh_rate_config>',b'  <item package="com.new.reader" rateId="1-1-2-7" enableWinOverride="false" disableViewOverride="true" />\r\n</refresh_rate_config>')),
            ('remove ordinary app',re.sub(rb'[^\n]*<item package="com\.new\.reader"[^\n]*\n',b'',final)),
            ('change window rule',repl(final,b'<item package="com.new.reader" rateId="1-1-2-7" enableWinOverride="false"',b'<item package="com.new.reader" rateId="1-1-2-7" enableWinOverride="true"')),
            ('unmarked active rate',repl(final,b'<item package="com.chess" rateId="2-2-2-7"',b'<item package="com.chess" rateId="2-2-2-3"')),
        ]
        if camera=='1':
            corrupt += [
                ('removed camera rule',repl(final,b'  <cameraOverride package="com.new.viewfinder" />\r\n',b'')),
                ('spurious CAMERA',repl(final,b'</refresh_rate_config>',b'  <cameraOverride package="com.new.reader" />\r\n</refresh_rate_config>'))]
        for label,x in corrupt:
            assert x!=final
            o.write_bytes(x);ok(run('check-app-rules.awk',o,base=b,**kw).returncode!=0,'reject '+label+' '+key)
    def row(n,uid=11000,ver='42'):return f'{n} {uid} 0 /data/user/0/{n} default none 0 {ver} 1 @null\n'
    f=t/'packages.list'
    f.write_text(row('com.valid.name')+row('android.view.cts')+row('com.android.systemui',11000)+row('com.fake.thermal')+row('com.no.uid',1000)+row('bad$name.a')+row('com.valid.name'))
    ok(run('app-list.awk',f).stdout==b'com.valid.name 11000 42\n','typed UID filter, exclusions, safe names and deduplication')
    known=N.parent/'legacy/camera_pkgs.default'
    f.write_text(row('com.chess')+row('com.vendor.someprivileged').replace('@null','@system')+row('com.preloaded.admin').replace('@null','@product')+row('com.oplus.power').replace('@null','@unknown')+row('com.oplus.camera').replace('@null','@system')+row('com.android.chrome').replace('@null','@system'))
    ok(run('app-list.awk',f,known=known).stdout.splitlines()==[b'com.chess 11000 42',b'com.oplus.camera 11000 42',b'com.android.chrome 11000 42'],'unrelated @system, @product and OEM tools excluded; named user-facing camera clients retained')
    for name,x in [('huge field',row('com.x.'+'a'*18000)),('invalid uid',row('com.ok.app','1;zz')),('malformed last row',row('com.ok.app')+'incomplete\n'),('empty',''),('excessive apps',''.join(row(f'com.test.p{i}') for i in range(4097)))]:
        f.write_text(x);ok(run('app-list.awk',f).returncode!=0,'reject broken inventory '+name)
print('TOTAL',count,'independent rc2 XML/input checks passed',awk)
