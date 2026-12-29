#!/system/bin/sh
# Sourced only inside the post-fs-data transaction, never exec'd on its own.
# No PM service is available this early. PM itself maintains this base file.
rc2_inventory() {
  local src=/data/system/packages.list attr size
  u_regular "$src" && u_no_file "$src.tmp" || return 1
  case "$(stat -Lc '%u:%a' "$src" 2>/dev/null)" in 1000:640|1000:600|1000:644|0:640|0:600|0:644) ;; *) return 1 ;; esac
  size=$(stat -Lc '%s' "$src") || return 1
  [ "$size" -gt 0 ] && [ "$size" -le 4194304 ] || return 1
  u_regular "$ROOT/legacy/camera_pkgs.default" || return 1
  LC_ALL=C awk -v known="$ROOT/legacy/camera_pkgs.default" -f "$MODDIR/app-list.awk" "$src" > "$WORK/names.raw" || return 1
  LC_ALL=C sort -u "$WORK/names.raw" > "$WORK/keys" || return 1
  LC_ALL=C awk '{print $1}' "$WORK/keys" > "$WORK/names" || return 1
  [ -s "$WORK/names" ]
}
rc2_camera_names() {
  local cc="$MODDIR/.camera-candidates" fb="$ROOT/legacy/camera_pkgs.default"
  : > "$WORK/cams" || return 1
  [ "$CAMERA_165" = 1 ] || return 0
  u_regular "$cc" && [ "$(stat -Lc '%s' "$cc")" -le 1048576 ] || cc=/dev/null
  u_regular "$fb" || return 1
  # The cache contains only names, uid and version, not permission grants or
  # activity history. Match an exact record from today's installed set.
  LC_ALL=C awk -v cache="$cc" -v fb="$fb" '
    BEGIN{
      while((s=getline l<cache)>0){if(++n>4096)exit 1;cached[l]=1};close(cache);if(s<0)exit 1
      while((s=getline p<fb)>0)fallback[p]=1;close(fb);if(s<0)exit 1
    }
    ($1 in fallback)||($0 in cached) {print $1}
  ' "$WORK/keys" > "$WORK/cams"
}
