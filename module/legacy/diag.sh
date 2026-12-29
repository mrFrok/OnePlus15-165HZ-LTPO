#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
ROLE=diag
. "$MODDIR/common.sh" || exit 1
echo "=== module ==="
SRC=$(mounted_path) && echo "verified mount: $SRC" || echo "mount not verified"
PID=$(identity_valid) && echo "daemon identity verified: $PID" || echo "daemon identity not verified"
U=$(current_user)
if [ -n "$U" ]; then
  echo "Android user: $U"
  value=$(read_setting "$U") && echo "OEM setting: $value" || echo "OEM setting: unavailable/unsupported"
  echo "peak_refresh_rate: $(timeout -k 1 3 cmd settings --user "$U" get system peak_refresh_rate 2>/dev/null)"
fi
[ ! -e "$JOURNAL" ] || echo "rollback journal present"
echo
# Do not store an entire SurfaceFlinger dump in argv: Android mksh can invoke
# external printf and fail with E2BIG. The manager's status path needs no dump.
echo "=== panel (read-only, vendor-dependent) ==="
for n in min_fps adfr_config dynamic_float_te high_precision_rscc_set power_status; do
  [ -r "/sys/kernel/oplus_display/$n" ] && echo "$n = $(cat "/sys/kernel/oplus_display/$n" 2>/dev/null)"
done
echo
echo "=== module log (tail) ==="
tail -n 25 "$LOG" 2>/dev/null
