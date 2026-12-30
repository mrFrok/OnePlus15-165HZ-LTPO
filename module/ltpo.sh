#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 1
[ "$(u_route)" = native17 ] && u_live "$ROOT" || { echo "Only available on supported ColorOS 17 with Unified enabled."; exit 1; }
MODDIR="$ROOT/native"; . "$MODDIR/common.sh" || exit 1
case "$#:$1" in
  1:rescan-camera) exec sh "$MODDIR/camera-scan.sh" now ;;
  1:check-app) exec sh "$MODDIR/app-check.sh" ;;
  1:status) exec sh "$MODDIR/action.sh" ;;
  1:1|1:15|1:baseline|1:stock) ;;
  *) echo "Usage: ltpo.sh status|check-app|rescan-camera|1|15|baseline|stock"; exit 1 ;;
esac
u_no_file "$MODDIR/.boot-lock" || u_regular "$MODDIR/.boot-lock" || exit 1
exec 8<>"$MODDIR/.boot-lock" || exit 1
flock -n 0 <&8 || { echo "Module busy; no change."; exit 1; }
case "$1" in 1|15)
  read_config && [ "$HIGHNIT_1HZ" = 1 ] && verified_mount &&
    cap_floor && cap_sf && cap_vrr || { echo "Verified native mount, qualified panel/HAL and HIGHNIT_1HZ=1 required; unchanged."; exit 1; } ;;
esac
u_atomic "$MODDIR/floor.conf" "$1" || { echo "Policy save failed."; exit 1; }
echo "Saved floor policy: $1. Reboot to apply; no live changes."
