#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 1
u_conflicts_clear || exit 1
case "$(u_route)" in
 legacy16) exec sh "$ROOT/legacy/stop.sh" ;;
 native17)
   if u_regular /data/adb/oneplus15_vrr/settings.state && [ "$(u_oneline "$ROOT/.legacy-owner")" = owned-v1 ]; then
     sh "$ROOT/recover-owned.sh" || { echo "Old owned setting not restored, keep journal and retry."; exit 1; }
   fi
   echo "No daemon on ColorOS 17. Disable Unified and reboot to remove XML overlays." ;;
 *) echo "Unsupported OS; no settings changed. Disable and reboot." ;;
esac
