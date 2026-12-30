package main

import (
	"bytes"
	"debug/elf"
	"os"
	"path/filepath"
	"testing"
)

func TestDisplayInvalidELF(t *testing.T) {
	p := filepath.Join(t.TempDir(), "fake")
	if err := os.WriteFile(p, make([]byte, 128), 0600); err != nil {
		t.Fatal(err)
	}
	if displayVerify("hal", p) == nil {
		t.Fatal("invalid ELF admitted")
	}
	if displayVerify("sf", p) == nil {
		t.Fatal("invalid ELF admitted")
	}
	if displayVerify("unknown", p) == nil {
		t.Fatal("unknown component admitted")
	}
	if displayVerify("sf", t.TempDir()) == nil {
		t.Fatal("directory admitted")
	}
}

// Set DISPLAY_ROM_DIR to private workspace containing authenticated
// rom-replay-201 and rom-replay-301 directories. No OEM artifacts in source.
func TestDisplayRealProfiles(t *testing.T) {
	root := os.Getenv("DISPLAY_ROM_DIR")
	if root == "" {
		t.Skip("private audited ROM artifacts not provided")
	}
	for _, build := range []string{"201", "301"} {
		for _, kind := range []string{"hal", "sf"} {
			t.Run(build+"_"+kind, func(t *testing.T) {
				name := "HAL.so"
				if kind == "sf" {
					name = "surfaceflinger"
				}
				src := filepath.Join(root, "rom-replay-"+build, name)
				raw, err := os.ReadFile(src)
				if err != nil {
					t.Fatal(err)
				}
				d, p, err := displayCandidate(kind, src)
				if err != nil || d != p.expected || p.build != build {
					t.Fatalf("stock fingerprint: %v", err)
				}
				if err = displayVerify(kind, src); err != nil {
					t.Fatal(err)
				}
				ef, err := elf.NewFile(bytes.NewReader(raw))
				if err != nil {
					t.Fatal(err)
				}
				defer ef.Close()
				note := ef.Section(".note.gnu.build-id")
				text := ef.Section(".text")
				rel := ef.Section(".rela.plt")
				if note == nil || text == nil || rel == nil {
					t.Fatal("expected ELF sections missing")
				}
				altered := filepath.Join(t.TempDir(), "mutated")
				check := func(off int, want bool) {
					if off < 0 || off >= len(raw) {
						t.Fatalf("bad test offset %x", off)
					}
					changed := append([]byte(nil), raw...)
					changed[off] ^= 1
					if err := os.WriteFile(altered, changed, 0600); err != nil {
						t.Fatal(err)
					}
					got := displayVerify(kind, altered) == nil
					if got != want {
						t.Fatalf("mutation offset %x accepted=%v, expected=%v", off, got, want)
					}
				}
				check(int(note.Offset)+16, true) // build-id metadata is irrelevant
				check(int(rel.Offset), false)    // link targets are not optional
				if kind == "hal" {
					check(int(text.Offset)+0x16dc, false) // calculateMinfps
				} else {
					off := 0x432b70
					if build == "301" {
						off = 0x435620
					}
					check(off, false) // actual ADFR transaction parser
					// Explicit unrelated gui::SurfaceChangedInfo::readFromParcel
					// (not a display mode/ADFR dispatch or initialization function).
					unselected := 0x5b120c
					entry := 0x35c47c
					if build == "301" {
						unselected = 0x5b4194
						entry = 0x35c910
					}
					check(entry, false)
					check(unselected, true)
				}
				// A truncated program image cannot qualify even if changed tail bytes
				// are not inside any selected code interval.
				if err = os.WriteFile(altered, raw[:len(raw)/2], 0600); err != nil {
					t.Fatal(err)
				}
				if displayVerify(kind, altered) == nil {
					t.Fatal("truncated file qualified")
				}
			})
		}
	}
}
