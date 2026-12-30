#!/system/bin/sh
# No settings, no daemon, no sysfs writes; two independently qualified, native XML overlays.
umask 077
STOCK_SHA=a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb
DRIVER_SHA=1a3801ed7d9fd3dddb4cff82715b7e1ae11097ef1a8251d9b52967344f92a31e
SRC=/my_product/etc/refresh_rate_config.xml
VRR=/my_product/etc/oplus_vrr_config.json
VRR_SHA=c4fc6209262ba1f2f235dadfe53a0ce05d293aa7053254296b2868f9ecf91051
DRIVER=/vendor/lib/modules/msm_drm.ko
SF=/system/bin/surfaceflinger
SF_SHA=fbd441fb79541687580cf785a2126bcbd4feeb1e55778a993b2ad110b4cc6839
ADFR_SRC=/my_product/vendor/etc/multimedia_display_adfr2minfps_config.xml
ADFR_RUS=/data/system/multimedia_display_adfr2minfps_config.xml
ADFR_STOCK_SHA=5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8
HAL=/odm/lib64/libdisplayadfr2minfps_qcom.so
HAL_SHA=23ba526d83655242292b5b6409f53df2fdeccecd31975ae7d63a98654d6461c2
# The experimental dim policy was reverse-engineered from this exact HAL.
adfr_hash() {
  case "$1" in
    0/1) echo e01bec5171ac43d9ffa1ab0104940d06b710efc8fcb164874a6774b4a6cbda21 ;;
    1/0) echo c861ab7c21f08c2d079a0326dc3919def9196ae886180a30195c8c6212598371 ;;
    1/1) echo d998d5ee78843a1f7d0533d13c8fc94dc6a9f211466c9ec28ae15ec31a04f640 ;;
    1/T15) echo e3f972231bb1cf37cd6a57d4b2b7b7b34a579153cfdf0fcefaada4c44f5c1c08 ;;
    1/T1) echo 24319b3b370ebdba9aacd53ac5f69db407651d7ff8a53835f18a49fda9826d4d ;;
    0/0) echo off ;;
    *) return 1 ;;
  esac
}
ADFR_PATCH="$MODDIR/patched/multimedia_display_adfr2minfps_config.xml"
RUS=/data/system/refresh_rate_config.xml
PATCH="$MODDIR/patched/refresh_rate_config.xml"
MARK="$MODDIR/.mounted"
LOG="$MODDIR/native165.log"
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
CONFIG="$MODDIR/native165.conf"
profile_hash() {
  case "$1" in
    all-app-max/0/0) echo 20bc53a2141f41992d914c6b81b2eee1b247bebed4c72a1cace0892b7798048c ;;
    all-app-max/0/1) echo e6272beac37a1767d1fa43031a572b00021fe40425f531571b97185468b01ed0 ;;
    all-app-max/1/0) echo 485738f16f270523fa6318a4e06a9d98651990ce35d5c88e5c5d361d3babc2b8 ;;
    all-app-max/1/1) echo 7b1e698964fc02f212d7ffb360ec8abbb381993c57039d046f8155521874d84a ;;
    stock-caps/0/0) echo 0662b6fdf18b9e1c4a774764d32822cfb40bde97450f5def5b3d9b03b582a749 ;;
    stock-caps/0/1) echo c74958400d132bb858b37d94862db626b5d3f221441beabd90b4dad91bf0c480 ;;
    stock-caps/1/0) echo 0eb5df30e237e6f546c4b616be14001e95dafd1794fb14717b4f6740d5f248c3 ;;
    stock-caps/1/1) echo bedd92ca6759f3c90246f5de2772e18a9513526ed3921164a923ac232c54979c ;;
    *) return 1 ;;
  esac
}
read_config() {
  local p b c h d extra
  [ -f "$CONFIG" ] && [ ! -L "$CONFIG" ] || return 1
  # Treat config as data. Existing two/three/four-line schemas retain choices;
  # a missing DIM15 is always safe default OFF, never an implicit opt-in.
  {
    IFS= read -r p && IFS= read -r b || return 1
    c=; h=; d=; extra=
    if IFS= read -r c; then
      if IFS= read -r h; then
        if IFS= read -r d; then
          ! IFS= read -r extra && [ -z "$extra" ] || return 1
        else
          [ -z "$d" ] || return 1
          d=DIM15=0
        fi
      else
        [ -z "$h" ] || return 1
        h=HIGHNIT_1HZ=1
        d=DIM15=0
      fi
    else
      [ -z "$c" ] || return 1
      c=CAMERA_165=1
      h=HIGHNIT_1HZ=1
      d=DIM15=0
    fi
  } < "$CONFIG" || return 1
  case "$p" in PROFILE=all-app-max|PROFILE=stock-caps) PROFILE=${p#PROFILE=} ;; *) return 1 ;; esac
  case "$b" in BOOST_165=0|BOOST_165=1) BOOST_165=${b#BOOST_165=} ;; *) return 1 ;; esac
  case "$c" in CAMERA_165=0|CAMERA_165=1) CAMERA_165=${c#CAMERA_165=} ;; *) return 1 ;; esac
  case "$h" in HIGHNIT_1HZ=0|HIGHNIT_1HZ=1) HIGHNIT_1HZ=${h#HIGHNIT_1HZ=} ;; *) return 1 ;; esac
  case "$d" in DIM15=0|DIM15=1) DIM15=${d#DIM15=} ;; *) return 1 ;; esac
  EXPECTED_PATCH=$(profile_hash "$PROFILE/$BOOST_165/$CAMERA_165") || return 1
  ADFR_MODE="$HIGHNIT_1HZ/$DIM15"
  ADFR_EXPECTED_PATCH=$(adfr_hash "$ADFR_MODE") || return 1
  ADFR_ENABLED=1
  [ "$ADFR_MODE" != 0/0 ] || ADFR_ENABLED=0
  valid_sha "$EXPECTED_PATCH" && { [ "$ADFR_ENABLED" = 0 ] || valid_sha "$ADFR_EXPECTED_PATCH"; }
}
say() { printf '[%s] %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$LOG"; }
valid_sha() {
  case "$1" in ""|*[!0-9a-f]*) return 1 ;; esac
  [ "${#1}" = 64 ]
}
hash_matches() {
  local sum
  [ -f "$1" ] && valid_sha "$2" || return 1
  sum=$(sha256sum "$1" 2>/dev/null) || return 1
  [ "${sum%% *}" = "$2" ]
}
same_file() {
  local a b
  a=$(stat -Lc '%d:%i' "$1" 2>/dev/null) || return 1
  b=$(stat -Lc '%d:%i' "$2" 2>/dev/null) || return 1
  [ -n "$a" ] && [ "$a" = "$b" ]
}
mount_present() {
  [ -r /proc/self/mountinfo ] || return 1
  awk -v p="$1" '$5==p{found=1} END{exit !found}' /proc/self/mountinfo
}
mount_clear() {
  # An unreadable/empty mountinfo is not evidence that the target is clear.
  [ -r /proc/self/mountinfo ] || return 1
  awk -v p="$1" 'NF>=6{seen=1} $5==p{found=1} END{exit !(seen&&!found)}' /proc/self/mountinfo
}
boot_valid() {
  case "$BOOT" in ""|*[!0-9a-f-]*) return 1 ;; esac
  [ "${#BOOT}" = 36 ]
}
verify_target() {
  hash_matches "$2" "$3" && same_file "$1" "$2" &&
    mount_present "$1" && hash_matches "$1" "$3"
}
# Require a previously unseen policy to be an actual read-only OEM file.
# A root-owned XML from another module is NOT a factory policy. Reject file and
# ancestor submounts, symlinks, tmpfs, overlayfs, and writable source volumes.
OEM_ROOT=/my_product
factory_backing() {
  local canonical
  canonical=$(readlink -f "$1") && [ "$canonical" = "$1" ] || return 1
  LC_ALL=C awk -v p="$1" -v part="$OEM_ROOT" '
    $5=="/" || $5==p || index(p,$5 "/")==1 {
      if(length($5)>=len){
        if(length($5)==len && $5==part)ambiguous=1
        len=length($5); n=$5; r=$4; opt=$6; fs=""; dev=""
        for(i=7;i<=NF;i++)if($i=="-"){fs=$(i+1);dev=$(i+2);break}
      }
    }
    END{exit !(n==part && !ambiguous && r=="/" && opt ~ /(^|,)ro(,|$)/ &&
         (fs=="erofs" || fs=="ext4") && dev ~ /^\/dev\/block\//)}' /proc/self/mountinfo
}
source_check() {
  # $1 XML, $2 observed original SHA, $3 conflicting RUS path, $4 kind
  u_no_file "$3" && u_regular "$1" && mount_clear "$1" &&
    { [ "$4" = exact ] || factory_backing "$1"; } && hash_matches "$1" "$2"
}
native_original() { source_check "$SRC" "$REFRESH_ORIG" "$RUS" "$REFRESH_KIND"; }
adfr_original() { source_check "$ADFR_SRC" "$ADFR_ORIG" "$ADFR_RUS" "$ADFR_KIND"; }
source_digest() {
  # Bound memory/time for the portable schema adapters and reject special files.
  local sz
  u_no_file "$2" && u_regular "$1" && mount_clear "$1" || return 1
  sz=$(stat -Lc %s "$1") || return 1
  case "$sz" in ""|*[!0-9]*|?????????*) return 1 ;; esac
  [ "$sz" -gt 0 ] && [ "$sz" -le "$3" ] && u_hash "$1"
}
snapshot_xml() {
  # Some Android AWKs treat NUL as a newline. Require the exact input bytes
  # to survive a NUL filter, then parse only the verified private snapshot.
  LC_ALL=C tr -d '\000' < "$1" > "$2" && hash_matches "$2" "$3"
}
verified_mount() {
  local b key rk base full apps mode ak out expect extra kind
  boot_valid && u_regular "$MARK" && [ "$(stat -Lc '%u:%a' "$MARK")" = 0:600 ] || return 1
  { IFS= read -r b && IFS= read -r key && IFS= read -r rk && IFS= read -r base &&
    IFS= read -r full && IFS= read -r apps && IFS= read -r mode && IFS= read -r ak &&
    IFS= read -r out && ! IFS= read -r extra && [ -z "$extra" ]; } < "$MARK" || return 1
  [ "$b" = "$BOOT" ] || return 1
  case "$apps" in ''|*[!0-9]*|?????*) return 1 ;; esac
  [ "$apps" -le 4096 ] || return 1
  case "$rk" in
    off) [ "$key/$base/$full/$apps" = off/off/off/0 ] || return 1 ;;
    exact|schema)
      expect=$(profile_hash "$key") || return 1
      valid_sha "$full" && valid_sha "$base" && { [ "$rk" = schema ] || [ "$expect" = "$base" ]; } || return 1
      if [ "$apps" -eq 0 ]; then [ "$full" = "$base" ] || return 1
      else
        case "$key" in all-app-max/*) ;; *) return 1 ;; esac
        [ "$(stat -Lc '%u:%g:%a' "$PATCH")" = 0:1000:640 ] || return 1
      fi
      u_regular "$PATCH" && verify_target "$SRC" "$PATCH" "$full" || return 1 ;;
    *) return 1 ;;
  esac
  expect=$(adfr_hash "$mode") || return 1
  case "$ak" in
    off) [ "$mode/$out" = 0/0/off ] && [ "$rk" != off ] || return 1 ;;
    exact|schema)
      [ "$mode" != 0/0 ] && valid_sha "$out" && { [ "$ak" = schema ] || [ "$out" = "$expect" ]; } &&
        u_regular "$ADFR_PATCH" && verify_target "$ADFR_SRC" "$ADFR_PATCH" "$out" || return 1 ;;
    *) return 1 ;;
  esac
  ACTIVE_PROFILE=$key; ACTIVE_APPS=$apps; ACTIVE_SHA=$full
  ACTIVE_REFRESH=$rk; ACTIVE_ADFR=$ak; ACTIVE_HIGHNIT=${mode%/*}; ACTIVE_DIM15=${mode#*/}
}
. "$MODDIR/capabilities.sh" || return 1
