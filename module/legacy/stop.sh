#!/system/bin/sh
# Optional safe stop before uninstall, while Android SettingsProvider is up.
# Remains paused until a new boot. Does not remove or unmount the module.
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
ROLE=stop
. "$MODDIR/common.sh" || exit 1
runtime_init || { echo "Rollback lock unavailable; no setting changed."; exit 1; }
request_stop && lock_wait 35 || { echo "Cannot confirm daemon stopped; journal retained."; exit 1; }
if restore_owned; then
  echo "Daemon stopped. Owned setting restored or safely relinquished."
  lock_release
  exit 0
fi
echo "Restore not verified. Rollback journal retained; retry while Android is running."
lock_release
exit 1
