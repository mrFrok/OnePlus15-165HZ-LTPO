#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = native17 ] || { echo "Unsupported route for native17." >&2; exit 1; }
. "$MODDIR/common.sh" || exit 1
echo "ColorOS 17: native ADFR2, no daemon."
if verified_mount; then
  case "$ACTIVE_ADFR:$ACTIVE_DIM15" in off:*) active="unchanged by this module" ;; *:T1) active="1 Hz, all ten slots" ;; *:T15) active="15 Hz in dim slots; 1 Hz at high luminance" ;; *) active="configured baseline ($ACTIVE_HIGHNIT/$ACTIVE_DIM15)" ;; esac
  echo "Apps: $ACTIVE_REFRESH ($ACTIVE_PROFILE; $ACTIVE_APPS installed-package rules). ADFR2: $ACTIVE_ADFR ($active)."
else
  echo "No verified native overlay for this boot. See reasons below."
fi
echo "Configured persistent floor: $(cat "$MODDIR/floor.conf" 2>/dev/null)"
tail -n 8 "$LOG" 2>/dev/null
echo "Use ltpo.sh stock + reboot for OEM ADFR2, or disable this module + reboot for full stock."
