#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = native17 ] || { echo "Unsupported route for native17." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
. "$MODDIR/common.sh" || exit 0
# Never follow a stale runtime symlink / special file, including the log
# itself, the marker, lock, and final mv destinations in a damaged module.
u_no_file "$MODDIR/patched" || { [ -d "$MODDIR/patched" ] && [ ! -L "$MODDIR/patched" ]; } || exit 0
for state in "$LOG" "$MARK" "$MODDIR/.boot-lock" "$PATCH" "$ADFR_PATCH"; do
  u_no_file "$state" || u_regular "$state" || { echo "Unexpected native state object; boot hook skipped" >&2; exit 0; }
done
command -v flock >/dev/null 2>&1 || { say "flock unavailable; stock unchanged"; exit 0; }
# Android mksh may set FD_CLOEXEC on persistent descriptors above 2.
# Retain the same open-file-description in the parent and hand a duplicate
# to external flock on stdin. <> opens read/write without truncating, allowing
# the input duplication in POSIX shells as well as Magisk's BusyBox ash.
exec 8<>"$MODDIR/.boot-lock" || exit 0
flock -n 0 <&8 || { printf "%s\n" "Native165: cannot acquire module lock; boot hook skipped" >&2; exit 0; }
if verified_mount; then exit 0; fi
# Previous-boot or incomplete markers cannot authorize mounting or unmounting.
: > "$LOG" || exit 0
rm -f "$MARK" || exit 0
read_config || { say "invalid native165.conf; stock unchanged"; exit 0; }
floor=$(u_oneline "$MODDIR/floor.conf") || { say "invalid floor.conf; stock unchanged"; exit 0; }
TRIAL=off
case "$floor" in
  1|15)
    [ "$HIGHNIT_1HZ" = 1 ] || { say "persistent dim policy requires high-nit option; stock unchanged"; exit 0; }
    # Reuse EXACTLY the two verified v1.5.1 byte generators and digests.
    TRIAL="T$floor"; ADFR_MODE=1/$TRIAL; ADFR_ENABLED=1
    ADFR_EXPECTED_PATCH=$(adfr_hash "$ADFR_MODE") && valid_sha "$ADFR_EXPECTED_PATCH" || exit 0 ;;
  stock) HIGHNIT_1HZ=0; DIM15=0; ADFR_MODE=0/0; ADFR_ENABLED=0; ADFR_EXPECTED_PATCH=off ;;
  baseline) : ;;
  *) say "invalid floor.conf; stock unchanged"; exit 0 ;;
esac
boot_valid && u_live "${MODDIR%/*}" && command -v sha256sum >/dev/null 2>&1 || { say "unstable boot identity or competing module"; exit 0; }
ROOT=${MODDIR%/*}
APP_COUNT=0
WORK=$(mktemp -d "$MODDIR/.app-policy.XXXXXX") || { say "private workspace unavailable"; exit 0; }
cleanup_work() { [ -z "$WORK" ] || rm -rf "$WORK"; }
trap cleanup_work EXIT
mkdir -p "$MODDIR/patched" || { say "cannot create patch directory"; exit 0; }
DST="$WORK/refresh"
ADFR_DST="$WORK/adfr"
MT="$WORK/marker"
NATIVE_ATTEMPT=0
ADFR_ATTEMPT=0
rollback_one() {
  local target="$1" patch="$2" hash="$3"
  # Never unmount any object that is not the precise file we attempted to bind.
  if same_file "$target" "$patch"; then
    mount_present "$target" && umount "$target" 2>>"$LOG" || return 1
  fi
  mount_clear "$target" && hash_matches "$target" "$hash"
}
abort() {
  # Roll back in reverse commit order. Do not retry unknown or foreign mounts.
  trap '' HUP INT TERM
  local failed=0
  if [ "$ADFR_ATTEMPT" = 1 ]; then
    rollback_one "$ADFR_SRC" "$ADFR_PATCH" "$ADFR_ORIG" || failed=1
  fi
  if [ "$NATIVE_ATTEMPT" = 1 ]; then
    rollback_one "$SRC" "$PATCH" "$REFRESH_ORIG" || failed=1
  fi
  rm -f "$DST" "$ADFR_DST" "$MT" "$MARK"
  if [ "$failed" = 0 ]; then
    say "$*; transaction aborted, attempted binds rolled back"
  else
    say "$*; CRITICAL: rollback not verified, disable this module and reboot"
  fi
  exit 0
}
trap 'abort "boot hook interrupted"' HUP INT TERM
prepare_metadata() {
  local src="$1" dst="$2" expected="$3" ctx
  ctx=$(/system/bin/ls -ZLd "$src" 2>/dev/null | awk '{print $1}')
  case "$ctx" in u:object_r:*) ;; *) return 1 ;; esac
  if [ "$src" = "$SRC" ] && [ "$APP_COUNT" -gt 0 ]; then
    # Consumer is system_server (UID/GID system); do not inadvertently publish
    # installed package names to ordinary apps in a globally readable overlay.
    chown 0:1000 "$dst" && chmod 0640 "$dst" &&
      [ "$(stat -Lc '%u:%g:%a' "$dst")" = 0:1000:640 ] || return 1
  else
    chown 0:0 "$dst" && chmod 0644 "$dst" || return 1
  fi
  /system/bin/chcon "$ctx" "$dst" 2>>"$LOG" || return 1
  [ "$(/system/bin/ls -ZLd "$dst" 2>/dev/null | awk '{print $1}')" = "$ctx" ] && hash_matches "$dst" "$expected"
}
# Independently qualify *features* before committing anything. A policy the
# device cannot prove is never mounted, unmounted, or used to select a daemon.
prepare_refresh() {
  local schema
  REFRESH_ORIG=$(source_digest "$SRC" "$RUS" 4194304) || { say "Apps: skipped (missing/ambiguous stock XML, RUS, or existing mount)"; return 1; }
  cap_app || { say "Apps: skipped (no trusted internal 165 Hz capability for this firmware)"; return 1; }
  if [ "$REFRESH_ORIG" = "$STOCK_SHA" ]; then
    REFRESH_KIND=exact; schema=0
    LC_ALL=C awk -v profile="$PROFILE" -v boost="$BOOST_165" -v camera="$CAMERA_165" -f "$MODDIR/patch.awk" "$SRC" > "$DST" 2>>"$LOG" &&
      hash_matches "$DST" "$EXPECTED_PATCH" || abort "qualified refresh generator/output checksum failed"
  else
    REFRESH_KIND=schema; schema=1
    factory_backing "$SRC" || { say "Apps: skipped (unverified backing filesystem)"; return 1; }
    snapshot_xml "$SRC" "$WORK/refresh.in" "$REFRESH_ORIG" || { say "Apps: skipped (invalid/changing XML bytes)"; return 1; }
    LC_ALL=C awk -v profile="$PROFILE" -v boost="$BOOST_165" -v camera="$CAMERA_165" -f "$MODDIR/schema-refresh.awk" "$WORK/refresh.in" > "$DST" 2>>"$LOG" ||
      { say "Apps: skipped (unrecognized refresh policy layout/rate mapping)"; return 1; }
    EXPECTED_PATCH=$(u_hash "$DST") || abort "cannot checksum generated refresh XML"
  fi
  BASE_SHA=$EXPECTED_PATCH
  if [ "$PROFILE" = all-app-max ]; then
    . "$MODDIR/inventory.sh" || abort "app policy functions unavailable"
    if rc2_inventory && rc2_camera_names; then
      mv "$DST" "$WORK/base" || abort "cannot stage verified template"
      hash_matches "$WORK/base" "$BASE_SHA" || abort "intermediate template changed"
      if LC_ALL=C awk -v schema="$schema" -v apps="$WORK/names" -v cams="$WORK/cams" -v camera="$CAMERA_165" -f "$MODDIR/app-rules.awk" "$WORK/base" > "$DST" 2>>"$LOG" &&
         LC_ALL=C awk -v schema="$schema" -v base="$WORK/base" -v apps="$WORK/names" -v cams="$WORK/cams" -v camera="$CAMERA_165" -f "$MODDIR/check-app-rules.awk" "$DST" 2>>"$LOG"; then
        APP_COUNT=$(awk -v schema="$schema" '!(schema && $0=="com.antutu.benchmark.full"){n++} END{print n+0}' "$WORK/names") && EXPECTED_PATCH=$(u_hash "$DST") || abort "cannot checksum per-app XML"
      else
        # A new vendor-specific window rule must not suppress all other features.
        mv "$WORK/base" "$DST" && hash_matches "$DST" "$BASE_SHA" || abort "cannot restore checked static template"
        EXPECTED_PATCH=$BASE_SHA; APP_COUNT=0
        say "Apps: installed-package additions skipped (OEM entry semantics not recognized); validated static policy retained."
      fi
    else
      say "Apps: inventory unavailable; static policy only."
    fi
  fi
  prepare_metadata "$SRC" "$DST" "$EXPECTED_PATCH" || abort "refresh output metadata failed"
  PROFILE_KEY="$PROFILE/$BOOST_165/$CAMERA_165"
}
prepare_adfr() {
  [ "$ADFR_ENABLED" = 1 ] || { say "ADFR2: OEM policy selected"; return 1; }
  ADFR_ORIG=$(source_digest "$ADFR_SRC" "$ADFR_RUS" 1048576) || { say "ADFR2: unchanged (missing/ambiguous stock table, RUS, or existing mount)"; return 1; }
  # The panel command ladder and the HAL bin/slot consumer must both be
  # attested. A working high-refresh app rule does not establish either.
  cap_hal || { say "ADFR2: unchanged (unrecognized HAL slot implementation)"; return 1; }
  cap_vrr || { say "ADFR2: unchanged (OEM brightness/PWM envelope not qualified)"; return 1; }
  cap_sf || { say "ADFR2: unchanged (unrecognized SurfaceFlinger consumer)"; return 1; }
  cap_driver || { say "ADFR2: unchanged (driver minfps implementation not recognized)"; return 1; }
  cap_floor_panel || { say "ADFR2: unchanged (active panel/DTBO command ladder not verified)"; return 1; }
  if [ "$ADFR_ORIG" = "$ADFR_STOCK_SHA" ]; then
    ADFR_KIND=exact
    LC_ALL=C awk -v high="$HIGHNIT_1HZ" -v dim="$DIM15" -v trial="$TRIAL" -f "$MODDIR/patch-adfr.awk" "$ADFR_SRC" > "$ADFR_DST" 2>>"$LOG" &&
      hash_matches "$ADFR_DST" "$ADFR_EXPECTED_PATCH" || abort "qualified ADFR2 generator/output checksum failed"
  else
    ADFR_KIND=schema
    factory_backing "$ADFR_SRC" || { say "ADFR2: unchanged (unverified backing filesystem)"; return 1; }
    snapshot_xml "$ADFR_SRC" "$WORK/adfr.in" "$ADFR_ORIG" || { say "ADFR2: unchanged (invalid/changing XML bytes)"; return 1; }
    LC_ALL=C awk -v high="$HIGHNIT_1HZ" -v dim="$DIM15" -v trial="$TRIAL" -f "$MODDIR/schema-adfr.awk" "$WORK/adfr.in" > "$ADFR_DST" 2>>"$LOG" ||
      { say "ADFR2: unchanged (unrecognized OEM schema/calibration)"; return 1; }
    ADFR_EXPECTED_PATCH=$(u_hash "$ADFR_DST") || abort "cannot checksum generated ADFR2 XML"
  fi
  prepare_metadata "$ADFR_SRC" "$ADFR_DST" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 output metadata failed"
}
if ! prepare_refresh; then REFRESH_KIND=off; PROFILE_KEY=off; BASE_SHA=off; EXPECTED_PATCH=off; APP_COUNT=0; fi
if ! prepare_adfr; then ADFR_KIND=off; ADFR_MODE=0/0; ADFR_EXPECTED_PATCH=off; fi
if [ "$REFRESH_KIND/$ADFR_KIND" = off/off ]; then say "No validated native overlay this boot. Both OEM policies untouched; no daemon."; exit 0; fi
# Two genuinely compatible overlays still commit as one transaction. Build and
# label both before first bind; recheck all source identities immediately before.
if [ "$REFRESH_KIND" != off ]; then
  native_original && mv -f "$DST" "$PATCH" || abort "refresh source/RUS/mount changed or staging failed"
fi
if [ "$ADFR_KIND" != off ]; then
  adfr_original && mv -f "$ADFR_DST" "$ADFR_PATCH" || abort "ADFR2 source/RUS/mount changed or staging failed"
fi
printf '%s\n' "$BOOT" "$PROFILE_KEY" "$REFRESH_KIND" "$BASE_SHA" "$EXPECTED_PATCH" "$APP_COUNT" "$ADFR_MODE" "$ADFR_KIND" "$ADFR_EXPECTED_PATCH" > "$MT" && chmod 0600 "$MT" || abort "cannot prepare verified marker"
if [ "$REFRESH_KIND" != off ]; then
  native_original && hash_matches "$PATCH" "$EXPECTED_PATCH" || abort "refresh pre-bind verification failed"
  NATIVE_ATTEMPT=1
  mount -o bind "$PATCH" "$SRC" 2>>"$LOG" && verify_target "$SRC" "$PATCH" "$EXPECTED_PATCH" || abort "refresh bind verification failed"
fi
if [ "$ADFR_KIND" != off ]; then
  adfr_original && hash_matches "$ADFR_PATCH" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 pre-bind verification failed"
  ADFR_ATTEMPT=1
  mount -o bind "$ADFR_PATCH" "$ADFR_SRC" 2>>"$LOG" && verify_target "$ADFR_SRC" "$ADFR_PATCH" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 bind verification failed"
fi
mv -f "$MT" "$MARK" && verified_mount || abort "final native transaction verification failed"
trap - HUP INT TERM
say "Native transaction verified: apps=$REFRESH_KIND profile=$PROFILE_KEY packages=$APP_COUNT; ADFR2=$ADFR_KIND mode=$ADFR_MODE; requested-floor=$floor. No resident daemon."
exit 0
