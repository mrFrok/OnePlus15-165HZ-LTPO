#!/system/bin/sh
# One bounded PackageManager query, never camera usage history/a watcher.
MODDIR=${0%/*}
ROOT=${MODDIR%/*}
. "$ROOT/platform.sh" || exit 1
[ "$(u_route)" = native17 ] || exit 1
case "$1" in
  install) [ "$ROOT" = "$U_PENDING/$U_ID" ] && u_conflicts_clear || exit 1 ;;
  boot|now) [ "$ROOT" = "$U_MODS/$U_ID" ] && u_live "$ROOT" || exit 1 ;;
  *) exit 1 ;;
esac
. "$MODDIR/common.sh" && read_config || exit 1
if [ "$1" = boot ]; then
  i=0
  while [ "$(getprop sys.boot_completed)" != 1 ] && [ "$i" -lt 30 ]; do sleep 2; i=$((i+1)); done
fi
[ "$(getprop sys.boot_completed)" = 1 ] || exit 1
# One bounded hardware-capability sample, including when CAMERA scan is off.
# Keep binder out of post-fs-data. Next boot uses build-bound evidence only.
cap_capture || :
[ "$PROFILE/$CAMERA_165" = all-app-max/1 ] || exit 0
u_no_file "$MODDIR/.camera-lock" || u_regular "$MODDIR/.camera-lock" || exit 1
exec 8<>"$MODDIR/.camera-lock" || exit 1
flock -n 0 <&8 || exit 1
WORK=$(mktemp -d "$MODDIR/.camera-scan.XXXXXX") || exit 1
cleanup_camera() { rm -f "$WORK/endpoints" "$WORK/names.raw" "$WORK/keys" "$WORK/names" "$WORK/next"; rmdir "$WORK" 2>/dev/null || :; }
trap cleanup_camera EXIT
trap 'exit 1' HUP INT TERM
. "$MODDIR/inventory.sh" && rc2_inventory || exit 1
# DumpHelper's 'permission' command restricts the server-side dump. Parse only
# own requested-permissions entries of the actual Packages: section (not a
# shared UID, historical use, permission owner or a string in another field).
# Never place any raw dumpsys output on disk. A successful producer must finish.
{ if timeout -k 1 12 dumpsys -t 9 package permission android.permission.CAMERA 2>/dev/null; then printf '\nRC2_CAMERA_PIPE_COMPLETE\n'; fi; } |
LC_ALL=C awk '
  /^Packages:[ \t\r]*$/ { section=1; saw=1; pkg=""; req=0; next }
  /^RC2_CAMERA_PIPE_COMPLETE$/ { done=1; next }
  /^[^ \t]/ { section=0; pkg=""; req=0; next }
  section && /^[ \t]+Package \[/ {
    pkg=$0; sub(/^.*Package \[/,"",pkg);sub(/\].*$/,"",pkg);req=0;next
  }
  section && /^[ \t]+requested permissions:[ \t\r]*$/ {req=1;next}
  section && req && /^[ \t]+android[.]permission[.]CAMERA[ \t\r]*$/ {
    if(pkg ~ /^[A-Za-z][A-Za-z0-9_]*([.][A-Za-z][A-Za-z0-9_]*)+$/ && length(pkg)<=255 && !(pkg in seen)){
      if(++n>4096){bad=1;exit 1};seen[pkg]=1;print pkg
    }
    req=0;next
  }
  /:[ \t\r]*$/ {req=0}
  END{if(bad||!saw||!done||!n)exit 1}
' > "$WORK/endpoints" || { echo "Camera query unavailable; existing private cache unchanged."; exit 1; }
LC_ALL=C awk -v cand="$WORK/endpoints" 'BEGIN{while((s=getline p<cand)>0)cam[p]=1;close(cand);if(s<0)exit 1} $1 in cam && NF==3 && $3!="-"{print}' "$WORK/keys" > "$WORK/next" || exit 1
[ -s "$WORK/next" ] && [ ! -L "$MODDIR/.camera-candidates" ] || exit 1
case "$1" in install) u_conflicts_clear || exit 1 ;; *) u_live "$ROOT" || exit 1 ;; esac
chmod 0600 "$WORK/next" && mv -f "$WORK/next" "$MODDIR/.camera-candidates" || exit 1
echo "Camera permission snapshot saved for the next boot. No live changes."
