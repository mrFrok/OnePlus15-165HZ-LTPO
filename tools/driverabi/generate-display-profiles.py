"""Private offline generator of reviewed, bounded ELF code/data coverage ranges.
Only digests/coordinates are shipped; no proprietary ROM content is included."""
from hashlib import sha256
import argparse
from pathlib import Path
from elftools.elf.elffile import ELFFile
from capstone import Cs,CS_ARCH_ARM64,CS_MODE_ARM
from capstone.arm64 import ARM64_OP_IMM
from collections import defaultdict
import io,lzma,struct

def merge(ranges):
 out=[]
 for p,n in sorted(ranges):
  if n<=0:continue
  if out and p<=out[-1][0]+out[-1][1]:
   prev,m=out[-1];out[-1]=(prev,max(prev+m,p+n)-prev)
  else:out.append((p,n))
 return out

def subtract(ranges,exclude):
 for p,n in exclude:
  nxt=[]
  for a,k in ranges:
   if a+k<=p or a>=p+n:nxt.append((a,k))
   else:
    if a<p:nxt.append((a,p-a))
    if a+k>p+n:nxt.append((p+n,a+k-p-n))
  ranges=nxt
 return merge(ranges)

def layout(data):
 phoff=struct.unpack_from('<Q',data,32)[0]; phsize,phnum=struct.unpack_from('<HH',data,54)
 return sha256(data[:40]+data[48:58]+data[phoff:phoff+phsize*phnum]).hexdigest()
def digest(data,ranges):
 h=sha256()
 h.update(b'display-abi-v1\0')
 h.update(bytes.fromhex(layout(data)))
 for p,n in ranges:
  h.update(struct.pack('<II',p,n));h.update(data[p:p+n])
 return h.hexdigest()
def compute(path,kind):
 data=Path(path).read_bytes(); e=ELFFile(io.BytesIO(data))
 loads=[(p['p_vaddr'],p['p_offset'],p['p_filesz'],p['p_memsz']) for p in e.iter_segments() if p['p_type']=='PT_LOAD']
 ranges=[]
 def add_va(addr,n):
  for v,p,size,mem in loads:
   st=max(addr,v); en=min(addr+n,v+size)
   if st<en:ranges.append((p+st-v,en-st))
 def sec_add(name):
  sec=e.get_section_by_name(name)
  assert sec is not None, name
  ranges.append((sec['sh_offset'],sec['sh_size']))
 if kind=='hal':
  for v,p,size,mem in loads:ranges.append((p,size))
  # Building identifiers and section-table coordinates are metadata. Keep all
  # executable/load segment bytes, loader metadata, constants and unwind info.
  note=e.get_section_by_name('.note.gnu.build-id')
  n=note.data(); sz,desc,type_=struct.unpack_from('<III',n)
  assert n[12:16]==b'GNU\0' and type_==3 and sz==4 and desc==16
  ranges=subtract(ranges,[(0,64),(note['sh_offset']+16,16)])
 else:
  # Select the actual SF mode/ADFR utility, dispatch+selector and touch-idle
  # path symbols using the OEM supplied mini debug symbol table.
  mini=ELFFile(io.BytesIO(lzma.decompress(e.get_section_by_name('.gnu_debugdata').data())))
  sym=defaultdict(list)
  for s in mini.get_section_by_name('.symtab').iter_symbols():
   if s['st_info']['type']=='STT_FUNC' and s['st_value'] and s['st_size']:
    sym[s['st_value']].append((s.name,s['st_size']))
  def relevant(n):
   return n in ('main','_start') or any(x in n for x in ('SurfaceFlinger4initEv','OplusSurfaceFlingerC1','SurfaceFlingerC1','OPlusAdfrUtil','OPlusRefreshRateSelector','OTIAdfrStrategy',
       'OplusTouchIdle','OPlusFrameFinder','OplusSurfaceFlinger10onTransact',
       'OplusSurfaceFlinger30onTransactAfterPermissionCheck','OplusSurfaceFlinger17onTransactVRRMisc',
       'OplusSurfaceFlinger14isAdfrModeType','14SurfaceFlinger10onTransact'))
  selected={v:max(k for n,k in sy) for v,sy in sym.items() if any(relevant(n) for n,k in sy)}
  assert len(selected)>30
  cd=Cs(CS_ARCH_ARM64,CS_MODE_ARM);cd.detail=True
  text=e.get_section_by_name('.text')
  text_start=text['sh_addr'];text_end=text_start+text['sh_size']; textdata=text.data()
  def code(addr,n):
   assert text_start<=addr<text_end and addr+n<=text_end
   return cd.disasm(textdata[addr-text_start:addr-text_start+n],addr)
  deps={}
  def analyze(addr,n,discover=False):
   add_va(addr,n)
   for i in code(addr,n):
    o=i.operands;m=i.mnemonic
    if not o or o[-1].type!=ARM64_OP_IMM:continue
    dest=o[-1].imm
    if m in ('adrp','adr') or m.startswith('ldr'):
     # Complete referenced aligned pages including addressable vector/jump
     # tables, shared constants and GOT/vtable areas. Include next page when
     # the instruction is ADRP (conservative for multi-access).
     page=dest&~0xfff
     add_va(page,8192 if m=='adrp' else 4096)
    if discover and m in ('bl','b') and not addr<=dest<addr+n and text_start<=dest<text_end:
     if dest in sym:deps[dest]=max(k for _,k in sym[dest])
     else:add_va(dest&~0xfff,4096)
  for a,n in selected.items():analyze(a,n,True)
  for a,n in deps.items():
   if a not in selected:analyze(a,n)
  # Pin all linker resolution/relocations (not just raw branch opcodes),
  # vtable pointers and static initialization. Otherwise unchanged call
  # instructions might invoke different linked functions or data.
  for name in ('.dynsym','.dynstr','.gnu.version','.gnu.version_r','.gnu.hash',
      '.rela.dyn','.relr.dyn','.rela.plt','.plt','.init_array','.data.rel.ro',
      '.dynamic','.got','.got.plt'):
   sec_add(name)
  print(path,'selected',len(selected),'direct deps',len(deps),'ranges before merge',len(ranges))
  ranges=merge(ranges)
  note=e.get_section_by_name('.note.gnu.build-id')
  n=note.data(); sz,desc,type_=struct.unpack_from('<III',n)
  assert n[12:16]==b'GNU\0' and type_==3 and sz==4 and desc==16
  ranges=subtract(ranges,[(0,64),(note['sh_offset']+16,16)])
 print(path,'coverage',sum(n for _,n in ranges),'/',len(data),'ranges',len(ranges),'layout',layout(data),'fingerprint',digest(data,ranges))
 return layout(data),digest(data,ranges),ranges

# This reproduces the already audited .201/.301 profiles. Qualifying another
# binary requires a separate control/ABI/data-path audit first; generating a
# hash from an unknown sample is not qualification.
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('rom_dir',type=Path,help='private directory containing rom-replay-201 and rom-replay-301')
parser.add_argument('--output',type=Path,required=True,help='write generated Go declarations')
args=parser.parse_args()
output=args.output
expected={
 ('hal','201'):'74f6ed32b4d8d0aae1c6e02ae581322ad9a1546db0a17a266d465de33bab482c',
 ('hal','301'):'23ba526d83655242292b5b6409f53df2fdeccecd31975ae7d63a98654d6461c2',
 ('sf','201'):'aba1a55bd7e84b307d5658f156b49341649559fa4d1a130d4339a3e71211606e',
 ('sf','301'):'fbd441fb79541687580cf785a2126bcbd4feeb1e55778a993b2ad110b4cc6839',
}
out=['// Generated from signed OEM artifact analysis; only hashes/coordinates are retained.','package main','','var displayProfiles = []displayProfile{']
for kind,filename in [('hal','HAL.so'),('sf','surfaceflinger')]:
 for build in ('201','301'):
  p=args.rom_dir / f'rom-replay-{build}' / filename
  if sha256(p.read_bytes()).hexdigest()!=expected[kind,build]:
   raise SystemExit(f'Artifact SHA mismatch: {p}')
  l,d,regions=compute(p,kind)
  out.append(f'{{kind: "{kind}", build: "{build}", layout: "{l}", expected: "{d}", spans: []displaySpan{{')
  for pos,n in regions:out.append(f'{{0x{pos:x}, 0x{n:x}}},')
  out.append('}},')
out.append('}')
output.write_text('\n'.join(out)+'\n')
