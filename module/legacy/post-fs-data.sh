#!/system/bin/sh
# Build from stock, validate before a single bind mount, fail closed.
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
u_pin16 "$MODDIR" || { echo "Legacy build changed; reinstall to enroll this Android 16 OTA." >&2; exit 1; }
ROLE=post-fs-data
. "$MODDIR/common.sh" || exit 0
[ ! -L "$MODDIR/.boot-lock" ] || exit 0
exec 8<>"$MODDIR/.boot-lock" || exit 0
flock -n 0 <&8 || exit 0
if mounted_path >/dev/null; then exit 0; fi
rm -f "$MARK" || exit 0
: > "$LOG"
load_config || { say "invalid configuration; stock unchanged"; exit 0; }
[ -n "$BOOT" ] || { say "boot identity unavailable"; exit 0; }

# The user must reboot to apply revised policy; never unmount another module.
# Distinct competing files are ambiguous without knowing the OEM loader.
SRC=""
for p in /my_product/etc /my_stock/etc /product/etc /system/etc /vendor/etc; do
  candidate="$p/refresh_rate_config.xml"
  [ -f "$candidate" ] || continue
  if [ -z "$SRC" ]; then SRC="$candidate"; else
    same_file "$SRC" "$candidate" || { say "multiple distinct stock configs; stock unchanged"; exit 0; }
  fi
done
[ -n "$SRC" ] || { say "stock refresh config not found"; exit 0; }
target_clear() { awk -v p="$SRC" 'NF>=6{seen=1} $5==p{found=1} END{exit !(seen&&!found)}' /proc/self/mountinfo; }
if ! target_clear; then
  say "target is already a mount; stock unchanged"; exit 0
fi
# Never suppress an OEM RUS update with a fake far-future version. Even an
# identical RUS copy may take precedence, so do not write settings against
# a config whose selection is ambiguous.
if ! u_no_file /data/system/refresh_rate_config.xml; then
  say "RUS config present; stock unchanged (no version override)"
  exit 0
fi
N=$(wc -c < "$SRC") || exit 0
[ "$N" -gt 0 ] && [ "$N" -le 1048576 ] || { say "unsupported XML size"; exit 0; }
# Some Android awks treat NUL as a C-string terminator.
NN=$(LC_ALL=C tr -d '\000' < "$SRC" | wc -c)
[ "$NN" = "$N" ] || { say "NUL in XML; stock unchanged"; exit 0; }
source_sum=$(u_hash "$SRC") || { say "cannot hash stock XML"; exit 0; }
if u_no_file "$MODDIR/stock.sha256"; then
  at_install=$(u_oneline "$MODDIR/pin-pending") && [ "$at_install" = "$(u_key16)" ] ||
    { say "no trusted XML or enrollment ticket; stock unchanged"; exit 0; }
else
  [ "$(u_oneline "$MODDIR/stock.sha256")" = "$source_sum" ] ||
    { say "legacy firmware XML changed; stock unchanged"; exit 0; }
fi
mkdir -p "$MODDIR/patched" || exit 0
DST="$PATCH.tmp"
CAM="$MODDIR/patched/camera.list"
WIN="$MODDIR/patched/window.list"
abort() {
  say "$*; stock unchanged"
  rm -f "$DST" "$CAM" "$WIN" "$MARK.tmp"
  exit 0
}
rm -f "$DST" "$CAM" "$WIN" "$MARK.tmp"
# Build camera lists privately. The known defaults are enough for a first
# boot; additional observed package history is opt-in.
: > "$CAM" && : > "$WIN" || abort "cannot create camera lists"
if [ "$CAMERA_165" = 1 ]; then
  for p in $CAMERA_PKGS; do
    valid_pkg "$p" || continue
    printf '%s\n' "$p" >> "$CAM"; printf '%s\n' "$p" >> "$WIN"
  done
  for f in "$MODDIR/camera_pkgs.default"; do
    [ -r "$f" ] || continue
    while IFS= read -r p; do valid_pkg "$p" && printf '%s\n' "$p" >> "$CAM"; done < "$f"
  done
  if [ "$SCAN_CAMERA_PKGS" = 1 ] && [ -r "$CAMERA_LIST" ]; then
    while IFS= read -r p; do valid_pkg "$p" && printf '%s\n' "$p" >> "$CAM"; done < "$CAMERA_LIST"
  fi
  if [ "$LEARN_CAMERA_USERS" = 1 ] && [ -r "$CAMERA_USED" ]; then
    while IFS= read -r p; do
      valid_pkg "$p" || continue
      printf '%s\n' "$p" >> "$CAM"; printf '%s\n' "$p" >> "$WIN"
    done < "$CAMERA_USED"
  fi
fi
sort -u "$CAM" -o "$CAM" && sort -u "$WIN" -o "$WIN" || abort "camera list sorting failed"
# Use exactly one strict parser for generation, then parse again independently.
LC_ALL=C awk -v mode=patch -v force="$FORCE_ALL" -v camera="$CAMERA_165" -v winmode="$WIN_OVERRIDE" -v cams="$CAM" -v wins="$WIN" -f "$MODDIR/xml_patch.awk" "$SRC" > "$DST" 2>>"$LOG" || abort "XML generation failed"
LC_ALL=C awk -v mode=check -v force="$FORCE_ALL" -v camera="$CAMERA_165" -v winmode="$WIN_OVERRIDE" -v cams="$CAM" -v wins="$WIN" -f "$MODDIR/xml_patch.awk" "$DST" >/dev/null 2>>"$LOG" || abort "generated XML validation failed"
cmp -s "$SRC" "$DST" && abort "no expected modification"
rm -f "$CAM" "$WIN"
# Metadata must match the source, not a guessed fallback context.
CTX=$(/system/bin/ls -ZLd "$SRC" 2>/dev/null | awk '{print $1}')
case "$CTX" in u:object_r:*) ;; *) abort "source SELinux label unavailable" ;; esac
chown 0:0 "$DST" && chmod 0644 "$DST" && /system/bin/chcon "$CTX" "$DST" 2>>"$LOG" || abort "output ownership/label failed"
[ "$(/system/bin/ls -ZLd "$DST" 2>/dev/null | awk '{print $1}')" = "$CTX" ] || abort "output label verification failed"
mv -f "$DST" "$PATCH" || abort "cannot commit generated file"
printf '%s\n%s\n' "$BOOT" "$SRC" > "$MARK.tmp" || abort "cannot prepare mount marker"
target_clear && u_no_file /data/system/refresh_rate_config.xml &&
  [ "$source_sum" = "$(u_hash "$SRC")" ] || abort "stock XML changed before commit"
if u_no_file "$MODDIR/stock.sha256"; then
  u_atomic "$MODDIR/stock.sha256" "$source_sum" || abort "cannot enroll validated stock XML"
fi
[ "$(u_oneline "$MODDIR/stock.sha256")" = "$source_sum" ] || abort "stock pin mismatch"
rm -f "$MODDIR/pin-pending" || abort "cannot consume enrollment"
if ! mount -o bind "$PATCH" "$SRC" 2>>"$LOG"; then
  # A failed command must not be retried if it unexpectedly did mount.
  if ! same_file "$PATCH" "$SRC"; then rm -f "$MARK.tmp"; say "bind mount failed"; exit 0; fi
fi
if ! same_file "$PATCH" "$SRC" ||
   ! awk -v p="$SRC" '$5==p{found=1} END{exit !found}' /proc/self/mountinfo; then
  # Unmount only if our exact file identity is visible.
  same_file "$PATCH" "$SRC" && umount "$SRC" 2>>"$LOG"
  rm -f "$MARK.tmp"
  say "bind mount verification failed; daemon disabled"
  exit 0
fi
if ! mv -f "$MARK.tmp" "$MARK"; then
  umount "$SRC" 2>>"$LOG"
  say "mount marker commit failed; daemon disabled"
  exit 0
fi
say "verified bind mount over $SRC"
exit 0
