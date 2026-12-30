#!/usr/bin/env python3
"""Exercise the actual host-built semantic verifier, no Android writes.
A fully synthetic ARM64 ET_REL fixture proves relocation/data/function
coverage without redistributing OEM code. Optional exact stock inputs run
production allowlist and mutation tests on real .201/.301 files.
"""
import argparse
import json
import struct
import subprocess
import tempfile
from pathlib import Path
U16=lambda x:struct.pack("<H",x)
ELF_HDR="<16sHHIQQQIHHHHHH"
SEC_HDR="<IIQQQQIIQQ"
SYM="<IBBHQQ"
RELA="<QQq"
ALIGN=lambda n,a:(n+a-1)&~(a-1)

class Image:
    def __init__(self, data):
        self.data=bytearray(data)
        h=struct.unpack_from(ELF_HDR,data)
        so,es,n,si=h[6],h[-3],h[-2],h[-1]
        self.sections=[struct.unpack_from(SEC_HDR,data,so+i*es) for i in range(n)]
        row=self.sections[si]
        names=data[row[4]:row[4]+row[5]]
        self.names=[names[r[0]:names.index(0,r[0])].decode() for r in self.sections]
        self.byname=dict(zip(self.names,self.sections))
        r=self.byname[".strtab"]; sn=data[r[4]:r[4]+r[5]]
        r=self.byname[".symtab"]
        self.symbols={}
        self.symbol_list=[]
        for i in range(r[4],r[4]+r[5],r[9]):
            no,it,vis,sidx,val,size=struct.unpack_from(SYM,data,i)
            name=sn[no:sn.index(0,no)].decode()
            self.symbols.setdefault(name,[]).append((it,sidx,val,size))
            self.symbol_list.append((it,sidx,val,size))
    def code(self,name):
        it,idx,v,n=next(s for s in self.symbols[name] if s[0]&15==2 and s[3]>0)
        return self.sections[idx][4]+v,n,idx,v
    def changed_at(self,pos):
        a=bytearray(self.data);a[pos]^=1;return a
    def first_reloc_in(self,name):
        off,n,idx,v=self.code(name)
        for t in self.sections:
            if t[1]==4 and t[7]==idx:
                for p in range(t[4],t[4]+t[5],t[9]):
                    q,info,a=struct.unpack_from(RELA,self.data,p)
                    if v<=q<v+n:return p
        raise AssertionError("no relocations for "+name)
    def reverse_patch_site(self,name):
        _,n,idx,v=self.code(name)
        t=self.byname[".rela__jump_table"]
        for p in range(t[4],t[4]+t[5],t[9]):
            q,info,a=struct.unpack_from(RELA,self.data,p)
            if q%16:continue
            ty,si,sv,sz=self.symbol_list[info>>32]
            if si==idx and v<=sv+a<v+n:
                return self.byname["__jump_table"][4]+q+8,p+16
        raise AssertionError("no reverse branch record for "+name)
    def section_offset(self,name):
        return self.byname[name][4]

def synth():
    # 99 uniquely named target functions + one direct internal helper and one
    # unrelated decoder. These instruction bytes are toy fixtures, not OEM.
    roots=["oplus_adfr_fixture_%03d"%i for i in range(98)]+["oplus_adfr_min_fps_update"]
    code_names=roots+["fixture_helper","fixture_unrelated"]
    code=bytearray()
    for i,n in enumerate(code_names):
        code+=struct.pack("<IIII",0xd503201f,0x94000000,0xd503201f,0xd65f03c0)
    ro=b"sample-stock-string\0"+b"noise-after\0"
    data=bytes(range(16))
    sn=bytearray(b"\0"); sh=bytearray(b"\0")
    def add(pool,s):
        p=len(pool);pool.extend(s.encode()+b"\0");return p
    idx_names=["",".text",".rodata",".data",".rela.text",".symtab",".strtab",".shstrtab",".note.build"]
    shoffs={n:add(sh,n) for n in idx_names[1:]}
    syms=[struct.pack(SYM,0,0,0,0,0,0)]
    # Section symbols, then global named functions and a referenced data object.
    for i in (1,2,3):syms.append(struct.pack(SYM,0,3,0,i,0,0))
    code_idx={}
    for i,name in enumerate(code_names):
        code_idx[name]=len(syms);syms.append(struct.pack(SYM,add(sn,name),0x12,0,1,i*16,16))
    obj_idx=len(syms);syms.append(struct.pack(SYM,add(sn,"fixture_data"),0x11,0,3,0,16))
    rr=bytearray()
    for i,n in enumerate(roots):
        rr+=struct.pack(RELA,i*16+4,(code_idx["fixture_helper"]<<32)|283,0)
        rr+=struct.pack(RELA,i*16+8,(2<<32)|275,0) # section-relative stock string
    rr+=struct.pack(RELA,len(roots)*16+8,(obj_idx<<32)|275,0)
    sections=[b"",bytes(code),ro,data,bytes(rr),b"".join(syms),bytes(sn),bytes(sh),b"synthetic-checkpoint-note"]
    types=[0,1,1,1,4,2,3,3,7]
    flags=[0,6,2,3,0,0,0,0,0]
    links=[0,0,0,0,5,6,0,0,0]; infos=[0,0,0,0,1,4,0,0,0]
    aligns=[0,4,1,8,8,8,1,1,4]; ents=[0,0,0,0,24,24,0,0,0]
    f=bytearray(64);sheaders=[bytes(64)]
    for i in range(1,len(sections)):
        off=ALIGN(len(f),aligns[i]);f.extend(bytes(off-len(f)));f.extend(sections[i])
        sheaders.append(struct.pack(SEC_HDR,shoffs[idx_names[i]],types[i],flags[i],0,off,len(sections[i]),links[i],infos[i],aligns[i],ents[i]))
    so=ALIGN(len(f),8);f.extend(bytes(so-len(f)));f.extend(b"".join(sheaders))
    f[:64]=struct.pack(ELF_HDR,b"\x7fELF\x02\x01\x01"+bytes(9),1,183,1,0,0,so,0,64,0,0,64,len(sections),7)
    return bytes(f)

def run(host,action,kind,p,ok):
    z=subprocess.run([str(host),action,kind,str(p)],capture_output=True,text=True,timeout=15)
    assert (z.returncode==0)==ok,(action,kind,str(p),z.stderr,z.stdout)
    return z.stdout.strip()
def main():
    a=argparse.ArgumentParser()
    a.add_argument("host",type=Path,help="host-built driverabi helper")
    a.add_argument("--stock-201",type=Path)
    a.add_argument("--stock-301",type=Path)
    a.add_argument("--vrr",type=Path)
    q=a.parse_args();host=q.host.resolve()
    with tempfile.TemporaryDirectory() as td:
        t=Path(td)
        def file(data,n="fixture"):
            p=t/n;p.write_bytes(data);return p
        a=Image(synth())
        baseline=run(host,"fingerprint","driver",file(a.data),True)
        assert len(baseline)==64
        run(host,"verify","driver",file(a.data),False)
        for off in [a.section_offset(".note.build"),a.code("fixture_unrelated")[0]]:
            assert run(host,"fingerprint","driver",file(a.changed_at(off)),True)==baseline
        for off in [a.code("oplus_adfr_min_fps_update")[0],a.code("fixture_helper")[0],a.first_reloc_in("oplus_adfr_min_fps_update")+16,a.section_offset(".data"),a.section_offset(".rodata")]:
            result=run(host,"fingerprint","driver",file(a.changed_at(off)),True)
            assert result!=baseline,hex(off)
        run(host,"fingerprint","driver",file(a.data[:-17]),False)
        print("PASS synthetic ELF: target/relocation/helper/data changes detected; irrelevant function/note ignored")
        for p in (q.stock_201,q.stock_301):
            if not p:continue
            img=Image(p.read_bytes())
            run(host,"verify","driver",p,True)
            base=run(host,"fingerprint","driver",p,True)
            for off in [img.section_offset(".note.gnu.build-id"),img.section_offset(".comment")]:
                assert run(host,"fingerprint","driver",file(img.changed_at(off)),True)==base
                run(host,"verify","driver",file(img.changed_at(off)),True)
            # Locate one nonselected ordinary function, independent of symbol
            # address / build ordering. All candidates must be irrelevant;
            # choose first verified as outside the fingerprint scope.
            candidates=[n for n in img.symbols if n.startswith(("msm_gem_","hdmi_","dp_")) and any(s[0]&15==2 and s[3]>0 for s in img.symbols[n])]
            ignored=None
            for n in candidates[:20]:
                changed=file(img.changed_at(img.code(n)[0]))
                if run(host,"fingerprint","driver",changed,True)==base:
                    run(host,"verify","driver",changed,True);ignored=n;break
            assert ignored
            # Preserve file structure, mutate one target instruction and one
            # actual relocation addend. Both must fail strict allowlist.
            for off in [img.code("oplus_adfr_min_fps_update")[0],img.first_reloc_in("oplus_adfr_min_fps_update")+16,img.code("oplus_adfr_panel_cmd_set")[0]]:
                run(host,"verify","driver",file(img.changed_at(off)),False)
            for off in img.reverse_patch_site("oplus_adfr_update_display_id"):
                run(host,"verify","driver",file(img.changed_at(off)),False)
            print("PASS real driver + runtime reverse branch records",p.name,base,"unrelated code",ignored)
        src=q.vrr.read_bytes() if q.vrr else b'[{"z":9,"a":{"foo":[1,2],"bar":true}}]'
        v=json.loads(src)
        base=run(host,"fingerprint","vrr",file(src),True)
        assert run(host,"fingerprint","vrr",file(json.dumps(v,sort_keys=True,indent=2).encode()),True)==base
        run(host,"fingerprint","vrr",file(b'[{"x":1,"x":1}]'),False)
        run(host,"fingerprint","vrr",file(src+b" null"),False)
        run(host,"fingerprint","vrr",file(b'[{"a":"\xff"}]'),False)
        if q.vrr:
            run(host,"verify","vrr",q.vrr,True)
            run(host,"verify","vrr",file(json.dumps(v,sort_keys=True,indent=2).encode()),True)
            modified=list(v);modified.append({"test-extra-property":0})
            run(host,"verify","vrr",file(json.dumps(modified).encode()),False)
        print("PASS strict VRR semantic JSON: whitespace/key ordering accepted, duplicate/trailing/invalid rejected")
if __name__=="__main__":main()
