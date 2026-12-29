import os, pathlib, shutil, subprocess, tempfile, xml.etree.ElementTree as ET
TREE=pathlib.Path(__file__).resolve().parents[1]
ROOT=(TREE/"module" if (TREE/"module/module.prop").is_file() else TREE)/"legacy"
COUNT=0
def ok(c,msg):
 global COUNT
 assert c,msg
 COUNT+=1
 print("PASS",msg)
def run(args,**kw):
 import shlex
 if args[0]=="sh":args=shlex.split(os.environ.get("TEST_SHELL","sh"))+args[1:]
 return subprocess.run(args, text=True, capture_output=True, **kw)
def fixture():
 return '<?xml version="1.0" encoding="UTF-8"?>\n<refresh_rate_config version="20260830">\n<!-- keep me -->\n<config defaultRateId="1-3-2-3" defaultMaxRate="120" vendorFlag="foo&amp;bar" />\n' + ''.join(f'<item package="com.test.p{i}" rateId="1-3-2-{x}" flags="safe" />\n' for i,x in enumerate([3,4,0,1,2,5,6,7,8,9,3,7])) + '<cameraOverride package="com.existing.camera" />\n<vendorNode value="x"><value data="1" /></vendorNode>\n</refresh_rate_config>\n'
with tempfile.TemporaryDirectory(prefix="vrr-tests-") as work:
 W=pathlib.Path(work)
 cams=W/"cams"; wins=W/"wins"; src=W/"src.xml"; out=W/"out.xml"
 cams.write_text("com.test.p1\ncom.foo.new\ncom.existing.camera\ncom.test.p10\n")
 wins.write_text("com.test.p1\ncom.foo.new\n")
 def awk(mode,force=1,camera=1,winmode="camera",path=src):
  return run(["awk","-v",f"mode={mode}","-v",f"force={force}","-v",f"camera={camera}","-v",f"winmode={winmode}","-v",f"cams={cams}","-v",f"wins={wins}","-f",str(ROOT/"xml_patch.awk"),str(path)],env={**os.environ,"LC_ALL":"C"})
 src.write_text(fixture())
 for force in [0,1]:
  for camera in [0,1]:
   for winmode in ["off","camera","all"]:
    r=awk("patch",force,camera,winmode)
    ok(r.returncode==0, f"generate {force}/{camera}/{winmode}: {r.stderr.strip()}")
    out.write_text(r.stdout)
    a=ET.fromstring(fixture()); b=ET.fromstring(r.stdout)
    ok(a.attrib==b.attrib and a.find("vendorNode").attrib==b.find("vendorNode").attrib and b.find("config").attrib["vendorFlag"]=="foo&bar","unchanged firmware version and unrelated XML")
    assert b.find("config").attrib["defaultMaxRate"]=="165"
    expected=lambda d: f"1-{3 if d in [3,4,7] else d}-2-{7 if force or d in [3,7] else d}"
    for i,d in enumerate([3,4,0,1,2,5,6,7,8,9,3,7]):
     elem=b.find(f'item[@package="com.test.p{i}"]')
     assert elem.attrib["rateId"]==expected(d),(elem.attrib,expected(d))
     want=winmode=="all" or (bool(camera) and winmode=="camera" and i==1)
     assert (elem.attrib.get("enableWinOverride")=="false")==want
     assert elem.attrib["flags"]=="safe"
    ok(True,"exact rate transformation and exact package matching")
    if camera:
     assert b.find('cameraOverride[@package="com.foo.new"]') is not None
     assert len(b.findall('cameraOverride[@package="com.existing.camera"]'))==1
     assert (b.find('item[@package="com.foo.new"]') is not None)==(winmode=="camera")
    else:
     assert b.find('cameraOverride[@package="com.foo.new"]') is None
    r=awk("check",force,camera,winmode,out)
    ok(r.returncode==0,f"independent parse of generated XML: {r.stderr.strip()}")
 # Missing attributes are inserted, not silently dropped by awk array reads.
 src.write_text(fixture().replace(' defaultMaxRate="120"',''))
 r=awk("patch")
 ok(r.returncode==0 and ET.fromstring(r.stdout).find("config").attrib["defaultMaxRate"]=="165","insert missing max attribute")
 invalid={
  "missing closing root":fixture().replace("</refresh_rate_config>",""),
  "duplicate attribute":fixture().replace('defaultMaxRate="120"','defaultMaxRate="120" defaultMaxRate="100"'),
  "bad rate format":fixture().replace('rateId="1-3-2-8"','rateId="1-3-2"'),
  "no evidence ID7 exists":fixture().replace('1-3-2-7','1-3-2-3'),
  "legacy version":fixture().replace("20260830","20991231"),
  "DOCTYPE":fixture().replace("<refresh_rate_config", "<!DOCTYPE a><refresh_rate_config",1),
  "unknown entity":fixture().replace("foo&amp;bar","foo&bad;bar"),
  "invalid numeric entity":fixture().replace("foo&amp;bar","foo&#0;bar"),
  "duplicate root":fixture()+"<refresh_rate_config/>",
  "multiple config":fixture().replace("<!-- keep me -->","<config defaultRateId=\"1-3-2-7\"/>"),
  "malformed quote":fixture().replace('flags="safe"','flags="safe'),
  "mismatched declaration":fixture().replace('version="1.0"',"version='1.0\""),
  "mixed content":fixture().replace("<!-- keep me -->","nonwhitespace"),
  "illegal comment ending":fixture().replace("<!-- keep me -->","<!--oops--->"),
  "declaration after whitespace":" "+fixture(),
  "space after self-closing slash":fixture().replace(" />"," / >",1),
  "space after closing slash":fixture().replace("</refresh_rate_config>","</ refresh_rate_config>"),
  "already transformed": None,
 }
 r=awk("patch")
 # Already transformed source has no meaningful changes for the canonical
 # respect paths; use a fixture composed only of 7 high-slot entries.
 invalid["already transformed"]=fixture().replace('defaultRateId="1-3-2-3"','defaultRateId="1-3-2-7"')
 for x in range(10): invalid["already transformed"]=invalid["already transformed"].replace(f' rateId="1-3-2-{x}"',' rateId="1-3-2-7"')
 for name,data in invalid.items():
  src.write_text(data)
  r=awk("patch")
  ok(r.returncode!=0 and not r.stdout,f"reject {name}")
 # Valid UTF-8 comments and attributes are preserved; invalid UTF-8 fails closed.
 src.write_text(fixture().replace("keep me","保留").replace('flags="safe"','flags="安全"'),encoding="utf-8")
 rr=awk("patch")
 ok(rr.returncode==0 and "安全" in rr.stdout and "保留" in rr.stdout,"preserve valid UTF-8")
 src.write_bytes(fixture().encode().replace(b"keep me",b"\xc0\xaf"))
 ok(awk("patch").returncode!=0,"reject overlong UTF-8")
 # Validate generated policy rejects lost camera additions and damaged high slot.
 src.write_text(fixture())
 patched=awk("patch").stdout
 out.write_text(patched.replace('<cameraOverride package="com.foo.new" />',''))
 ok(awk("check",path=out).returncode!=0,"reject lost camera addition")
 out.write_text(patched.replace('rateId="1-4-2-7"','rateId="1-4-2-4"').replace('rateId="1-3-2-7"','rateId="1-3-2-4"',1))
 ok(awk("check",path=out).returncode!=0,"reject unexpected high slot")
 # Mock SettingsProvider and current user: no privileged operation runs.
 shell=r'''
MODDIR="$1"
. "$MODDIR/common.sh" || exit 99
D="$2"
RUNTIME="$D"; LOG="$D/log"; JOURNAL="$D/settings.state"; LOCK="$D/lock"; IDENTITY="$D/identity"
BOOT=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
MOCK_USER=10
stat() { if [ "$1:$2" = "-c:%u" ]; then echo 0; else command stat "$@";fi; }
fsync() { [ "$1" = "$JOURNAL" ] && [ "$2" = "$RUNTIME" ]; }
sync() { [ "$1" = -f ] && [ "$2" = "$JOURNAL" ]; }
timeout() { shift 3; "$@"; }
cmd() {
  if [ "$1" = activity ]; then printf '%s\n' "$MOCK_USER"; return; fi
  [ "$1" = settings ] && [ "$2" = --user ] && [ "$5" = secure ] || exit 90
  u="$3"; act="$4"; db="$D/u$u"
  case "$u" in 0|10|11) ;; *) exit 91 ;; esac
  case "$act" in
   get) [ ! -e "$D/failread" ] || return 1
        if [ -e "$db" ]; then cat "$db"; else echo null; fi ;;
   list) [ ! -e "$D/failread" ] || return 1
        echo android_id=fixture
        [ ! -e "$db" ] || printf '%s=%s\n' "$KEY" "$(cat "$db")" ;;
   put) [ ! -e "$D/failwrite" ] || return 1
        printf '%s\n' "$7" > "$db" ;;
   delete) [ ! -e "$D/failwrite" ] || return 1
        rm -f "$db" ;;
   *) exit 92 ;;
  esac
}
settings() { cmd settings "$@"; }
must() { "$@" || { echo "failed: $*" >&2; exit 1; }; }
equals() { [ "$1" = "$2" ] || { echo "expected $2 got $1" >&2; exit 1; }; }
absent() { [ ! -e "$1" ] || { echo "expected absent $1" >&2; exit 1; }; }
printf '3\n' > "$D/u0"
# Explicit secondary user and original present.
printf '4\n' > "$D/u10"; ORIGINAL=$(read_setting 10); equals "$ORIGINAL" 4
must transition 10 7; equals "$(cat "$D/u10")" 7; equals "$(cat "$D/u0")" 3
must transition 10 1; equals "$(cat "$D/u10")" 1
must restore_owned; equals "$(cat "$D/u10")" 4; absent "$JOURNAL"
echo present-and-explicit-user
# Absent original journal restores deletion, not literal string "null".
rm -f "$D/u10"; ORIGINAL=$(read_setting 10); equals "$ORIGINAL" ABSENT
must transition 10 7; must restore_owned; absent "$D/u10"; absent "$JOURNAL"
echo absent-restored-by-delete
# A stored "null" is not absent and cannot be overwritten.
echo null > "$D/u10"
if read_setting 10; then exit 2; fi
echo literal-null-not-claimed
# Failed command is never verified; pending record retained.
echo 4 > "$D/u10"; ORIGINAL=4; : > "$D/failwrite"
if transition 10 7; then exit 3; fi
equals "$(cat "$D/u10")" 4; [ -e "$JOURNAL" ] || exit 4
rm "$D/failwrite"; must transition 10 7; must restore_owned
equals "$(cat "$D/u10")" 4
echo failure-retry-and-restore
# External change relinquishes ownership without overwriting.
ORIGINAL=4; must transition 10 7; echo 2 > "$D/u10"
transition 10 1; equals "$?" 2; equals "$(cat "$D/u10")" 2; absent "$JOURNAL"
echo external-override
# Crash after put before verified commit: pending target is recoverable.
echo 7 > "$D/u10"; must journal_write 10 4 4 7; must restore_owned; equals "$(cat "$D/u10")" 4
echo crash-pending-target
# Crash before put: no modification; journal removed.
must journal_write 10 4 4 7; must restore_owned; absent "$JOURNAL"
echo crash-before-put
# Another Android user: don't write the inactive user.
ORIGINAL=4; MOCK_USER=11
if transition 10 7; then exit 5; fi
equals "$(cat "$D/u10")" 4; must restore_owned
echo no-write-on-user-change
# External change before restore is preserved.
MOCK_USER=10; ORIGINAL=4; must transition 10 7; echo 5 > "$D/u10"; must restore_owned
equals "$(cat "$D/u10")" 5; absent "$JOURNAL"
echo compare-before-restore
# Unavailable rollback keeps the journal for later recovery.
ORIGINAL=5; must transition 10 7; : > "$D/failread"
if restore_owned; then exit 6; fi
[ -e "$JOURNAL" ] || exit 7; rm "$D/failread"; must restore_owned; equals "$(cat "$D/u10")" 5
echo retained-failed-rollback
# Corrupted state must not be trusted.
printf 'x\n' > "$JOURNAL"; if restore_owned; then exit 8; fi
equals "$(cat "$D/u10")" 5; rm "$JOURNAL"
echo corrupt-journal-fail-closed
# A stale PID record with wrong boot cannot be considered live.
printf 'wrongboot\n%s\n123\n' "$$" > "$IDENTITY"; if identity_valid; then exit 9; fi
echo stale-identity-rejected
# flock rejects a second independent open; unlock enables new owner.
must lock_try
if (exec 9>&-; lock_try); then exit 10; fi
lock_release; must lock_try; lock_release
echo lock-exclusion
'''
 # Run the actual state transition function (not the hardware main loop).
 function_text=(ROOT/"vrrd.sh").read_text().split("set_state() {",1)[1].split("\nDEV=$(find_touch)",1)[0]
 shell+="\nset_state() {"+function_text+r"""
stop_requested() { return 1; }
policy_available() { return 0; }
camera_in_use() { return 1; }
keep_active_pkg() { return 1; }
monotonic_s() { echo "$MOCK_NOW"; }
USER_ID=10; ORIGINAL=5; PAUSED=0; FAILURES=0; RETRY_AT=0
ACTIVE_MODE=7; IDLE_MODE=1; DEBUG=0; state=active; MOCK_NOW=100
: > "$D/failwrite"
if set_state idle; then exit 11; fi
equals "$state" active; equals "$FAILURES" 1; equals "$RETRY_AT" 101
if set_state idle; then exit 12; fi
equals "$FAILURES" 1
rm "$D/failwrite"; MOCK_NOW=101
must set_state idle; equals "$state" idle; equals "$(cat "$D/u10")" 1
must restore_owned; equals "$(cat "$D/u10")" 5
echo state-only-after-success-and-backoff
# Retry cap and pause without pretending a failed write succeeded.
state=active; PAUSED=0; FAILURES=0; RETRY_AT=0; : > "$D/failwrite"
for MOCK_NOW in 200 201 203 207; do if set_state idle; then exit 13; fi; done
equals "$state" active; equals "$PAUSED" 1; equals "$FAILURES" 4
rm "$D/failwrite"; must restore_owned; equals "$(cat "$D/u10")" 5
echo bounded-retry-cap
"""
 r=run(["sh","-c",shell,"test",str(ROOT),str(W)])
 ok(r.returncode==0,"mock settings, rollback, PID and locking: "+r.stdout.strip().replace("\n",", ")+r.stderr)

print("TOTAL",COUNT,"legacy XML and journal-state checks")
