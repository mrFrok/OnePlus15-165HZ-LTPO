// SPDX-License-Identifier: GPL-3.0-or-later
package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"unicode/utf8"
)

func vrrValue(d *json.Decoder, depth int) (any, error) {
	if depth > 64 {
		return nil, fmt.Errorf("VRR nesting limit")
	}
	t, e := d.Token()
	if e != nil {
		return nil, e
	}
	switch q := t.(type) {
	case json.Delim:
		switch q {
		case '{':
			o := map[string]any{}
			for d.More() {
				tk, e := d.Token()
				if e != nil {
					return nil, e
				}
				k, ok := tk.(string)
				if !ok {
					return nil, fmt.Errorf("VRR object key")
				}
				if _, ok := o[k]; ok {
					return nil, fmt.Errorf("duplicate VRR JSON key")
				}
				v, e := vrrValue(d, depth+1)
				if e != nil {
					return nil, e
				}
				o[k] = v
			}
			end, e := d.Token()
			if e != nil || end != json.Delim('}') {
				return nil, fmt.Errorf("VRR object end")
			}
			return o, nil
		case '[':
			a := []any{}
			for d.More() {
				v, e := vrrValue(d, depth+1)
				if e != nil {
					return nil, e
				}
				a = append(a, v)
			}
			end, e := d.Token()
			if e != nil || end != json.Delim(']') {
				return nil, fmt.Errorf("VRR array end")
			}
			return a, nil
		default:
			return nil, fmt.Errorf("unexpected VRR delimiter")
		}
	case string, json.Number, bool, nil:
		return q, nil
	default:
		return nil, fmt.Errorf("unexpected VRR token")
	}
}
func vrrFingerprint(path string) (string, error) {
	f, e := os.Open(path)
	if e != nil {
		return "", e
	}
	defer f.Close()
	st, e := f.Stat()
	if e != nil || !st.Mode().IsRegular() || st.Size() < 2 || st.Size() > 1<<20 {
		return "", fmt.Errorf("VRR source bounds")
	}
	a, e := io.ReadAll(io.LimitReader(f, 1<<20+1))
	if e != nil || int64(len(a)) != st.Size() {
		return "", fmt.Errorf("VRR source changed")
	}
	if !utf8.Valid(a) {
		return "", fmt.Errorf("invalid VRR UTF-8")
	}
	d := json.NewDecoder(bytes.NewReader(a))
	d.UseNumber()
	v, e := vrrValue(d, 0)
	if e != nil {
		return "", e
	}
	if _, ok := v.([]any); !ok {
		return "", fmt.Errorf("VRR root must be stock configuration array")
	}
	if _, e = d.Token(); e != io.EOF {
		return "", fmt.Errorf("trailing VRR data")
	}
	c, e := json.Marshal(v)
	if e != nil {
		return "", e
	}
	sum := sha256.Sum256(c)
	return hex.EncodeToString(sum[:]), nil
}

// Both audited OEM stock VRR JSON files are byte-identical; preserve every
// parameter, array order and JSON number spelling, but permit object-key order
// and whitespace changes.
var vrrAccepted = []string{"aa54e8d74e62ac9f08092a5730dbf270235192834c3935a9ca80162488582e04"}
