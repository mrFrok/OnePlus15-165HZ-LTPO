#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = native17 ] || { echo "Unsupported route for native17." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
. "$MODDIR/common.sh" || exit 0
command -v flock >/dev/null 2>&1 || { say "flock unavailable; stock unchanged"; exit 0; }
[ ! -L "$MODDIR/.boot-lock" ] || exit 0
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
provenance_ok || exit 0
# Keep the hard-coded digest of the *static* template independent of the
# dynamic output for this phone. No command substitutions from package data.
ROOT=${MODDIR%/*}
BASE_SHA=$EXPECTED_PATCH
APP_COUNT=0
WORK=$(mktemp -d "$MODDIR/.app-policy.XXXXXX") || { say "private workspace unavailable"; exit 0; }
cleanup_work() { [ -z "$WORK" ] || rm -rf "$WORK"; }
trap cleanup_work EXIT
mkdir -p "$MODDIR/patched" || { say "cannot create patch directory"; exit 0; }
DST="$PATCH.tmp.$$"
ADFR_DST="$ADFR_PATCH.tmp.$$"
MT="$MARK.tmp.$$"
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
    rollback_one "$ADFR_SRC" "$ADFR_PATCH" "$ADFR_STOCK_SHA" || failed=1
  fi
  if [ "$NATIVE_ATTEMPT" = 1 ]; then
    rollback_one "$SRC" "$PATCH" "$STOCK_SHA" || failed=1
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
# Build, hash and label BOTH files before the first live mount.
LC_ALL=C awk -v profile="$PROFILE" -v boost="$BOOST_165" -v camera="$CAMERA_165" -f "$MODDIR/patch.awk" "$SRC" > "$DST" 2>>"$LOG" || abort "Native patch generation failed"
hash_matches "$DST" "$EXPECTED_PATCH" || abort "Native output SHA-256 mismatch"
if [ "$PROFILE" = all-app-max ]; then
  . "$MODDIR/inventory.sh" || abort "app policy functions unavailable"
  if rc2_inventory && rc2_camera_names; then
    mv "$DST" "$WORK/base" || abort "cannot stage verified template"
    hash_matches "$WORK/base" "$BASE_SHA" || abort "untrusted intermediate template"
    LC_ALL=C awk -v apps="$WORK/names" -v cams="$WORK/cams" -v camera="$CAMERA_165" -f "$MODDIR/app-rules.awk" "$WORK/base" > "$DST" || abort "app policy generation failed"
    LC_ALL=C awk -v base="$WORK/base" -v apps="$WORK/names" -v cams="$WORK/cams" -v camera="$CAMERA_165" -f "$MODDIR/check-app-rules.awk" "$DST" || abort "app policy structural validation failed"
    APP_COUNT=$(awk 'END{print NR+0}' "$WORK/names") && EXPECTED_PATCH=$(u_hash "$DST") && valid_sha "$EXPECTED_PATCH" || abort "invalid app policy result"
  else
    say "PM inventory unavailable/invalid; static rc1 policy only. No package overrides."
  fi
fi
prepare_metadata "$SRC" "$DST" "$EXPECTED_PATCH" || abort "Native output metadata failed"
ADFR_MARK=off
if [ "$ADFR_ENABLED" = 1 ]; then
  LC_ALL=C awk -v high="$HIGHNIT_1HZ" -v dim="$DIM15" -v trial="$TRIAL" -f "$MODDIR/patch-adfr.awk" "$ADFR_SRC" > "$ADFR_DST" 2>>"$LOG" || abort "ADFR2 patch generation failed"
  hash_matches "$ADFR_DST" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 output SHA-256 mismatch"
  prepare_metadata "$ADFR_SRC" "$ADFR_DST" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 output metadata failed"
  ADFR_MARK=$ADFR_EXPECTED_PATCH
fi
native_original || abort "Native source/RUS/mount changed before commit"
if [ "$ADFR_ENABLED" = 1 ]; then adfr_original || abort "ADFR2 source/RUS/mount changed before commit"; fi
mv -f "$DST" "$PATCH" || abort "cannot commit Native patch file"
if [ "$ADFR_ENABLED" = 1 ]; then mv -f "$ADFR_DST" "$ADFR_PATCH" || abort "cannot commit ADFR2 patch file"; fi
printf '%s\n' "$BOOT" "$BASE_SHA" "$ADFR_MODE" "$ADFR_MARK" "$EXPECTED_PATCH" "$APP_COUNT" > "$MT" || abort "cannot prepare verified marker"
# Commit each mount only after rechecking the stock target. Any later failure
# attempts rollback of both; the verified marker exists only on full success.
native_original && hash_matches "$PATCH" "$EXPECTED_PATCH" || abort "Native pre-bind verification failed"
NATIVE_ATTEMPT=1
mount -o bind "$PATCH" "$SRC" 2>>"$LOG" || abort "Native bind failed"
verify_target "$SRC" "$PATCH" "$EXPECTED_PATCH" || abort "Native bind verification failed"
if [ "$ADFR_ENABLED" = 1 ]; then
  adfr_original && hash_matches "$ADFR_PATCH" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 pre-bind verification failed"
  ADFR_ATTEMPT=1
  mount -o bind "$ADFR_PATCH" "$ADFR_SRC" 2>>"$LOG" || abort "ADFR2 bind failed"
  verify_target "$ADFR_SRC" "$ADFR_PATCH" "$ADFR_EXPECTED_PATCH" || abort "ADFR2 bind verification failed"
fi
mv -f "$MT" "$MARK" || abort "marker commit failed"
verified_mount || abort "final transaction verification failed"
trap - HUP INT TERM
say "verified combined XML transaction: $PROFILE, BOOST_165=$BOOST_165, CAMERA_165=$CAMERA_165, HIGHNIT_1HZ=$HIGHNIT_1HZ, DIM15=$DIM15, persistent-floor=$floor; regular app packages=$APP_COUNT; no setting writes or daemon"
exit 0
