#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 1
u_conflicts_clear || { echo "Competing module active; no unmount or setting writes, journal retained."; exit 1; }
case "$(u_route)" in
 legacy16) exec sh "$ROOT/legacy/uninstall.sh" ;;
 native17)
   if [ "$(u_oneline "$ROOT/.legacy-owner")" = owned-v1 ] && u_regular /data/adb/oneplus15_vrr/settings.state; then
     [ "$(getprop sys.boot_completed)" = 1 ] || { echo "Rollback journal retained; SettingsProvider not ready."; exit 1; }
     exec sh "$ROOT/recover-owned.sh"
   fi ;;
 *) echo "Unknown OS: no settings, signals or unmounts. Retained any old rollback journal." ;;
esac
exit 0
