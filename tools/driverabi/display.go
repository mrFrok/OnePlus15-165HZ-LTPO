package main

// Conservative runtime-recognition profiles for the Android 17 display policy.
//
// The dedicated ADFR HAL profiles cover every file-backed PT_LOAD byte, except
// ELF section-table coordinates and the nonfunctional GNU build identifier.
// The larger SurfaceFlinger profiles cover audited dispatch, ADFR/QSync,
// refresh selector, touch idle and frame finder code; direct dependencies;
// referenced immutable pages; and the linker tables, vtables and init array.
// The profile coordinates are tied to the audited program-header layout.
// Unrelated unselected functional sections / build metadata may vary, but a
// changed or moved targeted implementation does not implicitly qualify.
// This is an ABI/compatibility recognizer, NOT a boot-integrity verifier.

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"io"
	"os"
)

const displayMaxELF = 32 << 20

type displaySpan struct {
	off  int
	size int
}

type displayProfile struct {
	kind     string
	build    string // provenance only; never read current build properties
	layout   string
	expected string
	spans    []displaySpan
}

func displayHeader(raw []byte) (string, error) {
	if len(raw) < 64 || len(raw) > displayMaxELF ||
		!bytes.Equal(raw[:4], []byte{0x7f, 'E', 'L', 'F'}) ||
		raw[4] != 2 || raw[5] != 1 || raw[6] != 1 {
		return "", fmt.Errorf("invalid bounded ELF64 LE")
	}
	u16 := binary.LittleEndian.Uint16
	u32 := binary.LittleEndian.Uint32
	u64 := binary.LittleEndian.Uint64
	if u16(raw[16:]) != 3 || u16(raw[18:]) != 183 || u32(raw[20:]) != 1 ||
		u16(raw[52:]) != 64 || u16(raw[54:]) != 56 || u16(raw[58:]) != 64 {
		return "", fmt.Errorf("unsupported ELF type/machine/header")
	}
	phoff, shoff := u64(raw[32:]), u64(raw[40:])
	phn, shn := uint64(u16(raw[56:])), uint64(u16(raw[60:]))
	total := uint64(len(raw))
	if phoff < 64 || phoff > total || phn == 0 || phn > 128 || phn*56 > total-phoff ||
		shoff < 64 || shoff > total || shn == 0 || shn > 1024 || shn*64 > total-shoff ||
		uint64(u16(raw[62:])) >= shn {
		return "", fmt.Errorf("invalid ELF table coordinates")
	}
	load := false
	for i := uint64(0); i < phn; i++ {
		p := raw[phoff+i*56 : phoff+(i+1)*56]
		// Every file-backed segment must actually be present; a truncated ELF may
		// otherwise accidentally contain all selected byte spans.
		off, size := u64(p[8:]), u64(p[32:])
		if off > total || size > total-off {
			return "", fmt.Errorf("truncated ELF segment")
		}
		if u32(p) == 1 { // PT_LOAD
			load = true
			mem, addr := u64(p[40:]), u64(p[16:])
			if size > mem || addr+mem < addr {
				return "", fmt.Errorf("invalid PT_LOAD")
			}
		}
	}
	if !load {
		return "", fmt.Errorf("missing PT_LOAD")
	}
	// Ignore fields locating non-runtime section-table metadata.
	h := sha256.New()
	h.Write(raw[:40])
	h.Write(raw[48:58])
	h.Write(raw[phoff : phoff+phn*56])
	return hex.EncodeToString(h.Sum(nil)), nil
}

func displayBytes(path string) ([]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !st.Mode().IsRegular() || st.Size() < 64 || st.Size() > displayMaxELF {
		return nil, fmt.Errorf("display component is not a bounded regular ELF")
	}
	raw, err := io.ReadAll(io.LimitReader(f, displayMaxELF+1))
	if err != nil {
		return nil, err
	}
	if int64(len(raw)) != st.Size() || len(raw) > displayMaxELF {
		return nil, fmt.Errorf("display component changed/truncated")
	}
	return raw, nil
}

func displayDigest(raw []byte, p displayProfile) (string, error) {
	layout, err := displayHeader(raw)
	if err != nil {
		return "", err
	}
	if layout != p.layout {
		return "", fmt.Errorf("unrecognized targeted ELF layout")
	}
	l, err := hex.DecodeString(layout)
	if err != nil || len(l) != 32 {
		return "", fmt.Errorf("bad layout fingerprint")
	}
	h := sha256.New()
	h.Write([]byte("display-abi-v1\x00"))
	h.Write(l)
	prevEnd := 0
	for _, s := range p.spans {
		if s.off < prevEnd || s.size <= 0 || s.off > len(raw) || s.size > len(raw)-s.off {
			return "", fmt.Errorf("truncated or invalid profile span")
		}
		var head [8]byte
		binary.LittleEndian.PutUint32(head[:4], uint32(s.off))
		binary.LittleEndian.PutUint32(head[4:], uint32(s.size))
		h.Write(head[:])
		h.Write(raw[s.off : s.off+s.size])
		prevEnd = s.off + s.size
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func displayCandidate(kind, path string) (string, *displayProfile, error) {
	if kind != "hal" && kind != "sf" {
		return "", nil, fmt.Errorf("unknown display component kind")
	}
	raw, err := displayBytes(path)
	if err != nil {
		return "", nil, err
	}
	layout, err := displayHeader(raw)
	if err != nil {
		return "", nil, err
	}
	for i := range displayProfiles {
		p := &displayProfiles[i]
		if kind != p.kind || layout != p.layout {
			continue
		}
		d, err := displayDigest(raw, *p)
		return d, p, err
	}
	return "", nil, fmt.Errorf("unrecognized %s code/address profile", kind)
}

// displayFingerprint is offline diagnostic only; runtime calls displayVerify.
func displayFingerprint(kind, path string) (string, error) {
	d, _, err := displayCandidate(kind, path)
	return d, err
}

func displayVerify(kind, path string) error {
	d, p, err := displayCandidate(kind, path)
	if err != nil {
		return err
	}
	if d != p.expected {
		return fmt.Errorf("unrecognized %s code/data fingerprint", kind)
	}
	return nil
}
