#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 0
u_live "$ROOT" || exit 0
case "$(u_route)" in
 legacy16)
   if u_pin16 "$ROOT/legacy"; then exec sh "$ROOT/legacy/service.sh"; fi
   # Only undo outstanding module-owned legacy state on recognized same-family
   # OS16 OTA. No new daemon/settings transitions on an unenrolled build.
   ;;
 native17)
   if u_regular /data/adb/oneplus15_vrr/settings.state && [ "$(u_oneline "$ROOT/.legacy-owner")" = owned-v1 ]; then
     sh "$ROOT/recover-owned.sh" || exit 1
   fi
   # Only prepares data for NEXT boot; no live bind, history or resident daemon.
   exec sh "$ROOT/native/camera-scan.sh" boot ;;
 *) exit 0 ;;
esac
u_regular /data/adb/oneplus15_vrr/settings.state && [ "$(u_oneline "$ROOT/.legacy-owner")" = owned-v1 ] || exit 0
exec sh "$ROOT/recover-owned.sh"
