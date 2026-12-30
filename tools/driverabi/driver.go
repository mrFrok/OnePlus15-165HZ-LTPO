// SPDX-License-Identifier: GPL-3.0-or-later
// Conservative fingerprint of the stock AArch64 msm_drm ADFR/PWM functions,
// immediate internal code/data dependencies, and ELF relocation semantics.
// The allowlist contains *semantic* digests derived independently from real
// .201/.301 inputs. Non-target section bytes, physical symbol offsets, build
// IDs, debug info and unrelated source edits do not determine the digest.
// It is not a proof of safety for arbitrary future driver implementations.
package main

import (
	"bytes"
	"crypto/sha256"
	"debug/elf"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"hash"
	"io"
	"os"
	"regexp"
	"sort"
)

const dMaxSize = 32 << 20
const dMaxSections = 256
const dMaxSymbols = 100000
const dMaxRelocations = 500000
const dMaxCode = 1 << 18
const dMaxObject = 1 << 18

var dNameRE = regexp.MustCompile(`\.llvm\.[0-9]+`)
var dRootRE = regexp.MustCompile(`(?i)oplus.*(adfr|pwm|dsi.*(mode|qsync|fps))|dsi.*min_fps`)

type dRel struct {
	off, sym uint64
	typ      uint32
	add      int64
}
type dELF struct {
	f         *elf.File
	symbols   []elf.Symbol
	section   map[int][]byte
	rel       map[int][]dRel
	byName    map[string][]int
	bySection map[int][]int
}

func dName(s elf.Symbol) string { return dNameRE.ReplaceAllString(s.Name, "") }
func dRead(path string) ([]byte, error) {
	f, e := os.Open(path)
	if e != nil {
		return nil, e
	}
	defer f.Close()
	st, e := f.Stat()
	if e != nil {
		return nil, e
	}
	if !st.Mode().IsRegular() || st.Size() < 64 || st.Size() > dMaxSize {
		return nil, fmt.Errorf("driver ELF size/type")
	}
	b, e := io.ReadAll(io.LimitReader(f, dMaxSize+1))
	if e != nil {
		return nil, e
	}
	if int64(len(b)) != st.Size() {
		return nil, fmt.Errorf("driver ELF changed during read")
	}
	return b, nil
}
func dParse(path string) (*dELF, error) {
	b, e := dRead(path)
	if e != nil {
		return nil, e
	}
	// Prevent huge/extended section tables before stdlib decode.
	if len(b) < 64 || !bytes.Equal(b[:6], []byte{0x7f, 'E', 'L', 'F', 2, 1}) || binary.LittleEndian.Uint16(b[16:18]) != 1 || binary.LittleEndian.Uint16(b[18:20]) != 183 {
		return nil, fmt.Errorf("expected ARM64 ET_REL kernel module")
	}
	shoff := binary.LittleEndian.Uint64(b[40:48])
	esz := binary.LittleEndian.Uint16(b[58:60])
	num := binary.LittleEndian.Uint16(b[60:62])
	if esz != 64 || num == 0 || num > dMaxSections || shoff > uint64(len(b)) || uint64(num)*64 > uint64(len(b))-shoff {
		return nil, fmt.Errorf("invalid section table")
	}
	for i := uint64(0); i < uint64(num); i++ {
		row := b[shoff+i*64 : shoff+(i+1)*64]
		ty := binary.LittleEndian.Uint32(row[4:8])
		flags := binary.LittleEndian.Uint64(row[8:16])
		off := binary.LittleEndian.Uint64(row[24:32])
		sz := binary.LittleEndian.Uint64(row[32:40])
		if flags&uint64(elf.SHF_COMPRESSED) != 0 || sz > dMaxSize || ty != uint32(elf.SHT_NOBITS) && (off > uint64(len(b)) || sz > uint64(len(b))-off) {
			return nil, fmt.Errorf("invalid section bounds/compression")
		}
	}
	ef, e := elf.NewFile(bytes.NewReader(b))
	if e != nil {
		return nil, e
	}
	d := &dELF{f: ef, section: map[int][]byte{}, rel: map[int][]dRel{}, byName: map[string][]int{}, bySection: map[int][]int{}}
	nsyms := 0
	for _, s := range ef.Sections {
		if s.Type == elf.SHT_SYMTAB {
			if s.Entsize != 24 || s.Size%24 != 0 || s.Size/24 > dMaxSymbols {
				return nil, fmt.Errorf("invalid symtab")
			}
			nsyms++
		}
	}
	if nsyms != 1 {
		return nil, fmt.Errorf("expected one symtab")
	}
	syms, e := ef.Symbols()
	if e != nil {
		return nil, e
	}
	d.symbols = append([]elf.Symbol{{}}, syms...)
	for i, s := range d.symbols {
		if i == 0 {
			continue
		}
		t := elf.ST_TYPE(s.Info)
		idx := int(s.Section)
		if (t == elf.STT_FUNC || t == elf.STT_OBJECT) && idx > 0 && idx < len(ef.Sections) && s.Size > 0 {
			if s.Value > ef.Sections[idx].Size || s.Size > ef.Sections[idx].Size-s.Value {
				return nil, fmt.Errorf("symbol out of bounds")
			}
			d.byName[dName(s)] = append(d.byName[dName(s)], i)
			d.bySection[idx] = append(d.bySection[idx], i)
		}
	}
	for si, s := range ef.Sections {
		if s.Type == elf.SHT_REL || uint32(s.Type) == 19 {
			if int(s.Info) >= len(ef.Sections) || ef.Sections[s.Info].Flags&elf.SHF_ALLOC != 0 || s.Flags&elf.SHF_ALLOC != 0 {
				return nil, fmt.Errorf("unexpected runtime REL/RELR relocation encoding")
			}
			continue
		}
		if s.Type != elf.SHT_RELA {
			continue
		}
		if s.Entsize != 24 || s.Size%24 != 0 || s.Size/24 > dMaxRelocations || int(s.Info) >= len(ef.Sections) || int(s.Link) >= len(ef.Sections) || ef.Sections[s.Link].Type != elf.SHT_SYMTAB {
			return nil, fmt.Errorf("invalid RELA table %d", si)
		}
		if _, ok := d.rel[int(s.Info)]; ok {
			return nil, fmt.Errorf("multiple RELA tables for section")
		}
		raw, e := s.Data()
		if e != nil {
			return nil, e
		}
		rr := make([]dRel, 0, len(raw)/24)
		for i := 0; i < len(raw); i += 24 {
			off := binary.LittleEndian.Uint64(raw[i : i+8])
			inf := binary.LittleEndian.Uint64(raw[i+8 : i+16])
			ad := int64(binary.LittleEndian.Uint64(raw[i+16 : i+24]))
			if inf>>32 >= uint64(len(d.symbols)) || off >= ef.Sections[s.Info].Size {
				return nil, fmt.Errorf("out of bounds RELA entry")
			}
			rr = append(rr, dRel{off, inf >> 32, uint32(inf), ad})
		}
		sort.Slice(rr, func(i, j int) bool {
			if rr[i].off != rr[j].off {
				return rr[i].off < rr[j].off
			}
			if rr[i].typ != rr[j].typ {
				return rr[i].typ < rr[j].typ
			}
			if rr[i].sym != rr[j].sym {
				return rr[i].sym < rr[j].sym
			}
			return rr[i].add < rr[j].add
		})
		d.rel[int(s.Info)] = rr
	}
	return d, nil
}
func (d *dELF) data(idx int) ([]byte, error) {
	if a, ok := d.section[idx]; ok {
		return a, nil
	}
	if idx <= 0 || idx >= len(d.f.Sections) {
		return nil, fmt.Errorf("invalid target section")
	}
	s := d.f.Sections[idx]
	if s.Type == elf.SHT_NOBITS {
		return make([]byte, s.Size), nil
	}
	a, e := s.Data()
	if e != nil {
		return nil, e
	}
	d.section[idx] = a
	return a, nil
}
func (d *dELF) relRange(idx int, off, size uint64) []dRel {
	a := d.rel[idx]
	i := sort.Search(len(a), func(i int) bool { return a[i].off >= off })
	j := sort.Search(len(a), func(i int) bool { return a[i].off >= off+size })
	return a[i:j]
}
func dField(h hash.Hash, b []byte) {
	var n [8]byte
	binary.LittleEndian.PutUint64(n[:], uint64(len(b)))
	h.Write(n[:])
	h.Write(b)
}
func dStr(h hash.Hash, s string) { dField(h, []byte(s)) }
func dNum(h hash.Hash, v uint64) {
	var n [8]byte
	binary.LittleEndian.PutUint64(n[:], v)
	dField(h, n[:])
}
func dFn(s elf.Symbol) bool  { return elf.ST_TYPE(s.Info) == elf.STT_FUNC && s.Size > 0 }
func dObj(s elf.Symbol) bool { return elf.ST_TYPE(s.Info) == elf.STT_OBJECT && s.Size > 0 }
func (d *dELF) eligibleFn(i int) bool {
	s := d.symbols[i]
	idx := int(s.Section)
	return dFn(s) && idx > 0 && idx < len(d.f.Sections) && d.f.Sections[idx].Flags&elf.SHF_EXECINSTR != 0
}

// Resolve a section-relative reference by the most precise symbol containing
// the offset. An exact alias needs the same offset/extent; otherwise it is
// ambiguous and will be fingerprinted as a strict section-relative ref.
func (d *dELF) containing(idx int, off uint64, wantFunc bool) (int, bool) {
	best := -1
	for _, k := range d.bySection[idx] {
		s := d.symbols[k]
		if wantFunc && !dFn(s) || off < s.Value || off-s.Value >= s.Size {
			continue
		}
		if best < 0 || s.Size < d.symbols[best].Size {
			best = k
			continue
		}
		if s.Size == d.symbols[best].Size && s.Value == d.symbols[best].Value && dName(s) < dName(d.symbols[best]) {
			best = k
		}
	}
	return best, best >= 0
}
func dAddress(s elf.Symbol, add int64) (uint64, bool) {
	if add < 0 {
		delta := uint64(-(add + 1)) + 1
		if delta > s.Value {
			return 0, false
		}
		return s.Value - delta, true
	}
	if uint64(add) > ^uint64(0)-s.Value {
		return 0, false
	}
	return s.Value + uint64(add), true
}
func dString(a []byte, off uint64) ([]byte, bool) {
	if off >= uint64(len(a)) {
		return nil, false
	}
	rest := a[off:]
	if len(rest) > 1025 {
		rest = rest[:1025]
	}
	j := bytes.IndexByte(rest, 0)
	if j <= 0 {
		return nil, false
	}
	for _, v := range rest[:j] {
		if v != 1 && v != 9 && v != 10 && v != 13 && (v < 32 || v > 126) {
			return nil, false
		}
	}
	return rest[:j+1], true
}

// Explicit local references are resolved by symbol and section. Internal data
// bytes and their own relocation descriptors are included (bounded depth).
// Immediate local branch targets from all audited root functions are included
// below as code records; no unbounded recursion into unrelated encoder code.
func (d *dELF) target(h hash.Hash, r dRel, depth int) error {
	s := d.symbols[r.sym]
	idx := int(s.Section)
	t := elf.ST_TYPE(s.Info)
	if r.sym == 0 {
		return fmt.Errorf("unresolved null symbol")
	}
	if idx == 0 || idx >= len(d.f.Sections) {
		dStr(h, "external")
		dStr(h, dName(s))
		dNum(h, uint64(s.Info))
		dNum(h, uint64(s.Section))
		dNum(h, uint64(s.Value))
		dNum(h, uint64(r.add))
		return nil
	}
	sec := d.f.Sections[idx]
	if t == elf.STT_SECTION {
		pos, ok := dAddress(s, r.add)
		if !ok || pos >= sec.Size {
			return fmt.Errorf("section reference out of bounds")
		}
		if sec.Flags&elf.SHF_EXECINSTR != 0 {
			if k, ok := d.containing(idx, pos, true); ok {
				q := d.symbols[k]
				dStr(h, "section-function")
				dStr(h, dName(q))
				dStr(h, sec.Name)
				dNum(h, pos-q.Value)
				return nil
			}
		}
		a, e := d.data(idx)
		if e != nil {
			return e
		}
		if sec.Name == ".rodata" {
			if v, ok := dString(a, pos); ok {
				dStr(h, "string")
				dField(h, v)
				return nil
			}
		}
		if k, ok := d.containing(idx, pos, false); ok {
			q := d.symbols[k]
			dStr(h, "section-object")
			dStr(h, dName(q))
			dStr(h, sec.Name)
			dNum(h, pos-q.Value)
			if dObj(q) && depth < 1 {
				return d.object(h, q)
			}
			return nil
		}
		// An unnamed non-string data constant lacks a stable semantic boundary.
		// Pin its offset plus bounded content, preserving conservative behavior.
		// This is intentionally not an unchecked relocation just because it's local.
		dStr(h, "section-strict")
		dStr(h, sec.Name)
		dNum(h, pos)
		end := pos + 128
		if end > uint64(len(a)) {
			end = uint64(len(a))
		}
		dField(h, a[pos:end])
		if depth < 1 {
			rr := d.relRange(idx, pos, end-pos)
			dNum(h, uint64(len(rr)))
			for _, q := range rr {
				dNum(h, q.off-pos)
				dNum(h, uint64(q.typ))
				if e := d.target(h, q, 1); e != nil {
					return e
				}
			}
		}
		return nil
	}
	dStr(h, "named")
	dStr(h, dName(s))
	dStr(h, sec.Name)
	dNum(h, uint64(s.Info))
	dNum(h, uint64(r.add))
	if dObj(s) && depth < 1 {
		return d.object(h, s)
	}
	if depth < 1 && sec.Flags&elf.SHF_ALLOC != 0 && sec.Flags&elf.SHF_EXECINSTR == 0 {
		pos, ok := dAddress(s, r.add)
		if !ok || pos >= sec.Size {
			return fmt.Errorf("named data reference beyond section")
		}
		if k, ok := d.containing(idx, pos, false); ok && dObj(d.symbols[k]) {
			q := d.symbols[k]
			dStr(h, dName(q))
			dNum(h, pos-q.Value)
			return d.object(h, q)
		}
		a, e := d.data(idx)
		if e != nil {
			return e
		}
		if sec.Name == ".rodata" {
			if v, ok := dString(a, pos); ok {
				dField(h, v)
				return nil
			}
		}
		end := pos + 128
		if end > uint64(len(a)) {
			end = uint64(len(a))
		}
		dNum(h, pos)
		dField(h, a[pos:end])
		rr := d.relRange(idx, pos, end-pos)
		dNum(h, uint64(len(rr)))
		for _, q := range rr {
			dNum(h, q.off-pos)
			dNum(h, uint64(q.typ))
			if e := d.target(h, q, 1); e != nil {
				return e
			}
		}
	}
	return nil
}
func (d *dELF) object(h hash.Hash, s elf.Symbol) error {
	if s.Size > dMaxObject {
		return fmt.Errorf("object too large")
	}
	idx := int(s.Section)
	a, e := d.data(idx)
	if e != nil {
		return e
	}
	if s.Value > uint64(len(a)) || s.Size > uint64(len(a))-s.Value {
		return fmt.Errorf("object data bounds")
	}
	dNum(h, s.Size)
	dField(h, a[s.Value:s.Value+s.Size])
	rr := d.relRange(idx, s.Value, s.Size)
	dNum(h, uint64(len(rr)))
	for _, r := range rr {
		dNum(h, r.off-s.Value)
		dNum(h, uint64(r.typ))
		if e := d.target(h, r, 1); e != nil {
			return e
		}
	}
	return nil
}
func (d *dELF) localFn(r dRel) (int, bool) {
	s := d.symbols[r.sym]
	idx := int(s.Section)
	if d.eligibleFn(int(r.sym)) {
		return int(r.sym), true
	}
	if elf.ST_TYPE(s.Info) == elf.STT_SECTION && idx > 0 && idx < len(d.f.Sections) && d.f.Sections[idx].Flags&elf.SHF_EXECINSTR != 0 {
		if pos, ok := dAddress(s, r.add); ok {
			return d.containing(idx, pos, true)
		}
	}
	return 0, false
}
func (d *dELF) function(h hash.Hash, i int) error {
	s := d.symbols[i]
	idx := int(s.Section)
	if !d.eligibleFn(i) || s.Size > dMaxCode {
		return fmt.Errorf("unsupported code extent")
	}
	a, e := d.data(idx)
	if e != nil {
		return e
	}
	dStr(h, dName(s))
	dStr(h, d.f.Sections[idx].Name)
	dNum(h, s.Size)
	dField(h, a[s.Value:s.Value+s.Size])
	rr := d.relRange(idx, s.Value, s.Size)
	dNum(h, uint64(len(rr)))
	for _, r := range rr {
		dNum(h, r.off-s.Value)
		dNum(h, uint64(r.typ))
		if e := d.target(h, r, 0); e != nil {
			return e
		}
	}
	return nil
}

// These are the kernel's ARM64 runtime patch/branch metadata records.
// They refer *back* into machine code through relocations; changing one can
// change effective code without changing any bytes inside the ELF function.
// Include complete records when their patch site belongs to audited code,
// including the alternate instruction payload where an alternative is used.
func (d *dELF) reversePatch(h hash.Hash, chosen map[int]bool) error {
	sizes := map[string]uint64{".altinstructions": 12, "__jump_table": 16, "__bug_table": 12}
	suspicious := map[string]bool{"__static_call_sites": true, ".static_call_sites": true, "__patchable_function_entries": true, "__mcount_loc": true, ".return_sites": true, ".call_sites": true, ".smp_locks": true, ".parainstructions": true, "__ex_table": true}
	for _, s := range d.f.Sections {
		if suspicious[s.Name] && s.Size > 0 {
			return fmt.Errorf("unsupported runtime reverse-patch metadata %s", s.Name)
		}
	}
	names := []string{".altinstructions", "__jump_table", "__bug_table"}
	for _, name := range names {
		dStr(h, name)
		idx := -1
		for i, s := range d.f.Sections {
			if s.Name == name {
				if idx >= 0 {
					return fmt.Errorf("duplicate patch section")
				}
				idx = i
			}
		}
		if idx < 0 {
			dNum(h, 0)
			continue
		}
		a, e := d.data(idx)
		if e != nil {
			return e
		}
		size := sizes[name]
		if uint64(len(a))%size != 0 {
			return fmt.Errorf("invalid reverse metadata record extent")
		}
		// Every stock record starts with a relocation pointing to its code
		// site. Missing/ambiguous record-site relocations are not evidence.
		records := []string{}
		for off := uint64(0); off < uint64(len(a)); off += size {
			rr := d.relRange(idx, off, size)
			if len(rr) < 1 || rr[0].off != off || (len(rr) > 1 && rr[1].off == off) {
				return fmt.Errorf("missing reverse metadata patch site")
			}
			k, ok := d.localFn(rr[0])
			if !ok {
				continue
			}
			if !chosen[k] {
				continue
			}
			rHash := sha256.New()
			dField(rHash, a[off:off+size])
			dNum(rHash, uint64(len(rr)))
			for _, r := range rr {
				dNum(rHash, r.off-off)
				dNum(rHash, uint64(r.typ))
				if e := d.target(rHash, r, 0); e != nil {
					return e
				}
			}
			if name == ".altinstructions" {
				if len(rr) < 2 || rr[1].off != off+4 {
					return fmt.Errorf("alternative replacement missing")
				}
				r := rr[1]
				s := d.symbols[r.sym]
				si := int(s.Section)
				pos, ok := dAddress(s, r.add)
				length := uint64(a[off+11])
				// ARM64 callback alternatives (high capability bit) call
				// the known kernel NOP-patcher; there is no replacement blob.
				if length == 0 && binary.LittleEndian.Uint16(a[off+8:off+10])&0x8000 != 0 && si == 0 && dName(s) == "alt_cb_patch_nops" && r.add == 0 && a[off+10] > 0 {
					dStr(rHash, "kernel-alt_cb_patch_nops")
					records = append(records, hex.EncodeToString(rHash.Sum(nil)))
					continue
				}
				if !ok || length == 0 || si <= 0 || si >= len(d.f.Sections) || d.f.Sections[si].Flags&elf.SHF_EXECINSTR == 0 || pos > d.f.Sections[si].Size || length > d.f.Sections[si].Size-pos {
					return fmt.Errorf("alternative replacement bounds: feature=%x length=%d sym=%s sh=%d pos=%d add=%d", a[off+8:off+10], length, dName(s), si, pos, r.add)
				}
				v, e := d.data(si)
				if e != nil {
					return e
				}
				dField(rHash, v[pos:pos+length])
				ar := d.relRange(si, pos, length)
				dNum(rHash, uint64(len(ar)))
				for _, z := range ar {
					dNum(rHash, z.off-pos)
					dNum(rHash, uint64(z.typ))
					if e := d.target(rHash, z, 0); e != nil {
						return e
					}
				}
			}
			records = append(records, hex.EncodeToString(rHash.Sum(nil)))
		}
		sort.Strings(records)
		dNum(h, uint64(len(records)))
		for _, r := range records {
			dStr(h, r)
		}
	}
	return nil
}
func driverFingerprint(path string) (string, error) {
	d, e := dParse(path)
	if e != nil {
		return "", e
	}
	defer d.f.Close()
	roots := map[int]bool{}
	selected := map[int]bool{}
	for name, ids := range d.byName {
		if !dRootRE.MatchString(name) {
			continue
		}
		for _, i := range ids {
			if d.eligibleFn(i) {
				roots[i] = true
				selected[i] = true
			}
		}
	}
	if len(roots) < 80 || len(roots) > 256 {
		return "", fmt.Errorf("unexpected ADFR/PWM function inventory")
	}
	for i := range roots {
		s := d.symbols[i]
		for _, r := range d.relRange(int(s.Section), s.Value, s.Size) {
			if k, ok := d.localFn(r); ok {
				selected[k] = true
			}
		}
	}
	if len(selected) > 1024 {
		return "", fmt.Errorf("unexpected direct function graph")
	}
	// Canonicalize by function record digest, not linked address or symtab order.
	// Root-vs-helper classification and multiplicity stay part of the digest.
	type rec struct {
		name string
		root bool
		sum  string
	}
	records := make([]rec, 0, len(selected))
	for i := range selected {
		h := sha256.New()
		if e := d.function(h, i); e != nil {
			return "", fmt.Errorf("%s: %w", dName(d.symbols[i]), e)
		}
		records = append(records, rec{dName(d.symbols[i]), roots[i], hex.EncodeToString(h.Sum(nil))})
	}
	sort.Slice(records, func(i, j int) bool {
		a, b := records[i], records[j]
		if a.name != b.name {
			return a.name < b.name
		}
		if a.root != b.root {
			return a.root
		}
		return a.sum < b.sum
	})
	h := sha256.New()
	dStr(h, "oneplus15-drm-adfr-v2")
	dNum(h, uint64(len(roots)))
	dNum(h, uint64(len(records)))
	for _, r := range records {
		dStr(h, r.name)
		if r.root {
			dNum(h, 1)
		} else {
			dNum(h, 0)
		}
		dStr(h, r.sum)
	}
	if e := d.reversePatch(h, selected); e != nil {
		return "", e
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// Filled only from independently reviewed exact stock drivers.
var driverAccepted = []string{
	// CPH2747 17.0.1.201 (8c158970...): verified AA601, direct ADFR/PWM path.
	"f927682e388c5a2fa9c64085a3777ce2f14fbebefe37775016c07c6c230e7d67",
	// CPH2747 17.0.2.301 (1a3801ed...): same direct algorithm, changed DRM context.
	"ad3586805c985cc4f87ca499fc393072d77b5947311d84f209d19618623957df",
}
