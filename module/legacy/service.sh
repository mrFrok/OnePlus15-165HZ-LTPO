#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
u_pin16 "$MODDIR" || { echo "Legacy build changed; reinstall to enroll this Android 16 OTA." >&2; exit 1; }
ROLE=service
. "$MODDIR/common.sh" || exit 0
i=0
while [ "$(getprop sys.boot_completed)" != 1 ] && [ "$i" -lt 120 ]; do
  sleep 2; i=$((i + 1))
done
[ "$(getprop sys.boot_completed)" = 1 ] || { say "boot did not complete; daemon not started"; exit 0; }
sleep 5
runtime_init || { say "private state/locking unavailable; daemon not started"; exit 0; }
# Restore pending previous-boot ownership even if today's XML or configuration
# is invalid. No new setting writes are allowed until both checks succeed.
if ! lock_try; then say "daemon/cleanup already owns lock"; exit 0; fi
old=$(cat "$STOP" 2>/dev/null)
case "$old" in
  ""|"$BOOT") ;;
  *[!0-9a-f-]*) say "invalid stop request; automatic start suspended" ;;
  *) rm -f "$STOP" ;;
esac
if ! restore_owned; then lock_release; exit 0; fi
lock_release
stop_requested && exit 0
load_config || { say "invalid configuration"; exit 0; }
policy_available || { say "verified mount not visible; daemon not started"; exit 0; }
if [ "$DAEMON" != 1 ]; then say "DAEMON=0; no automatic setting writes"; exit 0; fi
if [ "$CAMERA_165" = 1 ] && [ "$SCAN_CAMERA_PKGS" = 1 ]; then
  sh "$MODDIR/scan_camera_pkgs.sh" >/dev/null 2>&1 || say "camera scan unavailable; using existing list"
fi
stop_requested && exit 0
nohup sh "$MODDIR/vrrd.sh" </dev/null >/dev/null 2>&1 &
say "daemon start requested (single instance guarded by flock)"
exit 0
