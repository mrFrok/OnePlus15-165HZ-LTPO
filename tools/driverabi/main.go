// SPDX-License-Identifier: GPL-3.0-or-later
// Native17 component compatibility verifier. Standard library only, no writes.
package main

import (
	"fmt"
	"os"
)

func main() {
	if len(os.Args) != 4 {
		fmt.Fprintln(os.Stderr, "usage: driver-abi verify|fingerprint driver|hal|sf|vrr PATH")
		os.Exit(2)
	}
	action, kind, path := os.Args[1], os.Args[2], os.Args[3]
	var err error
	var digest string
	switch action {
	case "fingerprint":
		switch kind {
		case "driver":
			digest, err = driverFingerprint(path)
		case "vrr":
			digest, err = vrrFingerprint(path)
		case "hal", "sf":
			digest, err = displayFingerprint(kind, path)
		default:
			err = fmt.Errorf("unknown component")
		}
		if err == nil {
			fmt.Println(digest)
		}
	case "verify":
		switch kind {
		case "driver":
			digest, err = driverFingerprint(path)
			if err == nil && !acceptedDigest(digest, driverAccepted) {
				err = fmt.Errorf("unrecognized DRM ADFR/PWM fingerprint")
			}
		case "vrr":
			digest, err = vrrFingerprint(path)
			if err == nil && !acceptedDigest(digest, vrrAccepted) {
				err = fmt.Errorf("unrecognized VRR semantics")
			}
		case "hal", "sf":
			err = displayVerify(kind, path)
		default:
			err = fmt.Errorf("unknown component")
		}
	default:
		err = fmt.Errorf("unknown action")
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
func acceptedDigest(digest string, list []string) bool {
	for _, v := range list {
		if digest == v {
			return true
		}
	}
	return false
}
