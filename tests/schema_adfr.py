#!/usr/bin/env python3
"""Known-ABI, release-independent ADFR2 schema tests (no device operations).

Run with no OEM data for synthetic fixtures, or pass private stock .301 XML
to also check an actual previously qualified XML and innocuous release drift.
TEST_AWK optionally specifies another AWK executable (e.g. 'busybox awk').
"""
import os
import re
import shlex
import subprocess as sp
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

tree = Path(__file__).resolve().parents[1]
native = tree / "module/native" if (tree / "module/native").is_dir() else tree / "native"
parser = native / "schema-adfr.awk"
awk = shlex.split(os.environ.get("TEST_AWK", "awk"))
tr = shlex.split(os.environ.get("TEST_TR", "tr"))
total = 0


def ok(test, msg):
    global total
    assert test, msg
    total += 1


def run(x, high="1", dim="0", trial="T1"):
    # Match the caller's byte preflight. BusyBox awk treats NUL as newline.
    clean = sp.run(tr + ["-d", r"\000"], input=x, capture_output=True)
    if clean.returncode != 0 or clean.stdout != x:
        return sp.CompletedProcess(tr, 1, b"", b"NUL-byte preflight rejected input")
    return sp.run(awk + ["-v", "high=" + high, "-v", "dim=" + dim, "-v",
                         "trial=" + trial, "-f", str(parser)],
                  input=x, capture_output=True, env={**os.environ, "LC_ALL": "C"})


# Authored synthetic fixture using the independently known numeric wire ABI.
base = b"""<?xml version='1.0' encoding='utf-8'?>
<root>
  <oplsadfrCfg>
    <version>20261001</version>
    <mode name="adfr2minfps_config">
      <enable>1</enable>
      <debug_enable>0</debug_enable>
      <sensor_enable>0</sensor_enable>
      <panelnit_enable>1</panelnit_enable>
      <gray_enable>1</gray_enable>
      <tracking_switch>1</tracking_switch>
      <gray_cal>0</gray_cal>
      <sampleInterval>0</sampleInterval>
      <sensor_inlux>15</sensor_inlux>
      <sensor_outlux>40</sensor_outlux>
      <sensor_gaptime>10</sensor_gaptime>
      <fullscreen_aod>15</fullscreen_aod>
      <reserve_mode>165</reserve_mode>
      <panelnit_level>50 30 20 10</panelnit_level>
      <Y_l_level>0 0 0 0</Y_l_level>
      <Y_h_level>5 5 9 12</Y_h_level>
      <sum_level>70 70 50 20</sum_level>
      <max_level>70 70 25 10</max_level>
      <minfps120_level>1 1 30 1 120 1 120 10 120 10</minfps120_level>
      <minfps90_level>1 1 30 1 90 1 90 10 90 10</minfps90_level>
      <minfps60_level>1 1 30 1 60 1 60 10 60 10</minfps60_level>
      <aod_panelnit_level>50 30 20</aod_panelnit_level>
      <aod_Y_l_level>0 0 0</aod_Y_l_level>
      <aod_Y_h_level>4 4 4</aod_Y_h_level>
      <aod_sum_level>70 70 70</aod_sum_level>
      <aod_max_level>70 70 70</aod_max_level>
      <aod_minfps120_level>1 1 30 1 120 1 120 10</aod_minfps120_level>
      <aod_minfps90_level>1 1 30 1 90 1 90 10</aod_minfps90_level>
      <aod_minfps60_level>1 1 30 1 60 1 60 10</aod_minfps60_level>
      <reserve_panelnit_level>50 30 20 10</reserve_panelnit_level>
      <reserve_Y_l_level>0 0 0 0</reserve_Y_l_level>
      <reserve_Y_h_level>7 11 12 12</reserve_Y_h_level>
      <reserve_sum_level>70 70 50 20</reserve_sum_level>
      <reserve_max_level>70 70 25 10</reserve_max_level>
      <reserve_minfps_level1>33 33 165 33 165 33 165 33 165 33</reserve_minfps_level1>
      <reserve_minfps_level2>1 1 1 1 1 1 1 1 1 1</reserve_minfps_level2>
      <reserve_minfps_level3>1 1 1 1 1 1 1 1 1 1</reserve_minfps_level3>
    </mode>
    <app_list>
      <type id="1" name="game">
        <app>com.fixture.game</app>
      </type>
    </app_list>
  </oplsadfrCfg>
</root>
"""
vector = re.compile(rb"(?m)^(\s*<reserve_minfps_level1>)[0-9 \t]+(</reserve_minfps_level1>)")


def accepts(src):
    # Independent XML-tree oracle + direct-byte oracle. Content outside the
    # authorized field, including blacklist and threshold/fallback, must match.
    for high, dim, trial in [("0", "0", "off"), ("0", "1", "off"),
                             ("1", "0", "off"), ("1", "1", "off"),
                             ("1", "0", "T1"), ("1", "1", "T1"),
                             ("1", "0", "T15"), ("1", "1", "T15")]:
        result = run(src, high, dim, trial)
        ok(result.returncode == 0, (high, dim, trial, result.stderr))
        pairs = {"T1": [1, 1], "T15": [15, 15],
                 "off": [165, 15 if dim == "1" else 33]}
        expected = [1 if high == "1" else 33] * 2 + pairs[trial] * 4
        expected_bytes = " ".join(map(str, expected)).encode()
        # The stock/comment variants include exactly one targeted *leaf*.
        oracle, changed = vector.subn(lambda m: m[1]+expected_bytes+m[2], src)
        ok(changed == 1 and oracle == result.stdout, "byte-exact delta")
        original = ET.fromstring(src)
        output = ET.fromstring(result.stdout)
        leaf = original.find(".//reserve_minfps_level1")
        leaf.text = expected_bytes.decode()
        ok(ET.tostring(original) == ET.tostring(output), "independent tree oracle")


if __name__ == "__main__":
    accepts(base)
    accepts(base.replace(b"20261001", b"20290304")
            .replace(b"com.fixture.game", b"com.my.game")
            .replace(b"</type>", b"<app>org.new.game</app>\n      </type>")
            .replace(b'<type id="1" name="game">', b"<type name='game' id = '1' >")
            .replace(b'<mode name="adfr2minfps_config">', b"<mode name = 'adfr2minfps_config' >")
            .replace(b"<reserve_mode>", b"<!-- this mode\n            comment -->\n      <reserve_mode>")
            .replace(b"50 30 20 10", b"50\t30  20 10")
            .replace(b"33 33 165", b"33\t 33 165")
            .replace(b"\n", b"\r\n"))

    if len(sys.argv) > 1:
        src = Path(sys.argv[1]).read_bytes()
        accepts(src)
        # Simulate another build carrying unchanged ABI and panel calibration.
        accepts(re.sub(rb"<version>[0-9]{8}</version>",
                      b"<version>20281109</version>", src, count=1)
                .replace(b"</type>", b"<app>com.fixture.regionalgame</app>\n           </type>", 1))


    def rejects(data, label):
        result = run(data)
        ok(result.returncode != 0, ("unexpectedly accepted", label))


    # Change every wire field independently; reject unfamiliar hardware policy.
    for element in ET.fromstring(base).find(".//mode"):
        current = element.text
        first = current.split()[0]
        altered = str(int(first) + 1) + current[len(first):]
        old = f"<{element.tag}>{current}</{element.tag}>".encode()
        new = f"<{element.tag}>{altered}</{element.tag}>".encode()
        rejects(base.replace(old, new), element.tag)

    for old, new in [
        (b'<mode name="adfr2minfps_config">', b'<mode name="other">'),
        (b'<mode name="adfr2minfps_config">', b'<mode name="adfr2minfps_config\'>'),
        (b'<mode name="adfr2minfps_config">', b'<mode name="adfr2minfps_config" alias="extra">'),
        (b'<sensor_enable>', b'<unknownFlag>0</unknownFlag>\n      <sensor_enable>'),
        (b'<sensor_enable>', b'<sensor_enable>0</sensor_enable>\n      <sensor_enable>'),
        (b'      <reserve_mode>165</reserve_mode>', b'<!-- reserve missing -->'),
        (b'      <reserve_mode>165</reserve_mode>', b'<reserve_mode>165<child/></reserve_mode>'),
        (b'      <reserve_mode>165</reserve_mode>', b'<reserve_mode>&#49;65</reserve_mode>'),
        (b'      <reserve_mode>165</reserve_mode>', b'<reserve_mode>0165</reserve_mode>'),
        (b'      <reserve_mode>165</reserve_mode>', b'<reserve_mode>165 165</reserve_mode>'),
        (b'<type id="1" name="game">', b'<type id="2" name="game">'),
        (b'</type>', b'</type>\n<type id="1" name="game">\n</type>'),
        (b'<app>com.fixture.game</app>', b'<app>bad;pkg</app>'),
        (b'<app>com.fixture.game</app>', b'<app>com.fixture.game</app>\n<app>com.fixture.game</app>'),
        (b'<app>com.fixture.game</app>', b'<app>com.fixture.game<extra/></app>'),
        (b'</root>', b''),
        (b'</root>', b'</root>\n<root/>'),
        (b'</root>', b'</root>\n<!DOCTYPE root [<!ENTITY x "x">]>'),
        (b'</root>', b'</root>\n<!-- unclosed comment'),
        (b'</root>', b'</root>\n<!-- invalid -- comment -->'),
        (b'<version>20261001</version>', b'<version>not-a-version</version>'),
        (b'<version>20261001</version>', b'<version>20269901</version>'),
        (b'<version>20261001</version>', b'<version>20260201</version>\n<version>20260201</version>'),
        (b'      <enable>1</enable>', b'      <?evil?>\n      <enable>1</enable>'),
        (b'      <enable>1</enable>', b'      \x00<enable>1</enable>'),
    ]:
        rejects(base.replace(old, new, 1), new)

    for hi, dim, trial in [("2", "0", "off"), ("1", "2", "off"), ("0", "0", "T1"),
                            ("1", "1", "T5"), ("1", "1", "")]:
        ok(run(base, hi, dim, trial).returncode != 0, "invalid mode arguments")
    print("ADFR2 schema adapter:", total, "checks passed;", " ".join(awk))
