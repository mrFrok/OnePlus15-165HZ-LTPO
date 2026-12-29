#!/system/bin/sh
# Cooperative stop and compare-before-restore. Never kill a saved PID.
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
ROLE=uninstall
. "$MODDIR/common.sh" || exit 1
runtime_init || { say "rollback lock unavailable; no setting changed"; exit 1; }
# Do not clear the stop request in this boot; another service invocation
# might otherwise race uninstall. The lock inode remains on disk.
request_stop || exit 1
if ! lock_wait 35; then
  say "daemon did not release lock; rollback journal retained"
  exit 1
fi
rc=0
restore_owned || rc=1
rm -f "$IDENTITY" "$IDENTITY.tmp" "$MODDIR/.vrrd.pid" "$CAMERA_USED"
# Camera scan has its own lock, so it cannot repopulate history after
# cleanup. A bounded scan may still be winding down.
if [ ! -L "$RUNTIME/camera.lock" ]; then
  exec 8<>"$RUNTIME/camera.lock"
  i=0
  while ! flock -n 0 <&8 && [ "$i" -lt 20 ]; do i=$((i + 1)); sleep 1; done
  if flock -n 0 <&8; then rm -f "$CAMERA_LIST"; flock -u 0 <&8; else rc=1; fi
  exec 8>&-
fi
rm -f "$MODDIR/patched/camera.list" "$MODDIR/patched/window.list" "$MODDIR/.camscan.tmp" "$MODDIR/.camscan.tmp.list" "$MODDIR/camera_pkgs.auto"
[ "$rc" != 0 ] || rm -f "$MODDIR/vrrd.log"
# The bind mount is boot-scoped; manager removal/reboot restores stock.
# No blind unmount of an arbitrary path or another module's mount.
lock_release
exit "$rc"
