#!/system/bin/sh
# Shared platform dispatch. Constants are not overridable through environment variables.
# No platform is chosen by marketing strings or a saved installer flag alone.
U_MODS=/data/adb/modules
U_PENDING=/data/adb/modules_update
U_ID=OnePlus15-165HZ-LTPO
u_regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
u_no_file() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
u_oneline() {
  local l extra
  u_regular "$1" || return 1
  { IFS= read -r l && ! IFS= read -r extra && [ -z "$extra" ]; } < "$1" || return 1
  [ -n "$l" ] && printf '%s\n' "$l"
}
u_atomic() {
  # Atomic, private to this module. Never follow existing links or retain old temp files.
  local dst="$1" data="$2" tmp
  [ ! -L "$dst" ] && { u_no_file "$dst" || u_regular "$dst"; } || return 1
  tmp=$(mktemp "${dst}.new.XXXXXX") || return 1
  if printf '%s\n' "$data" > "$tmp" && chmod 0600 "$tmp" && mv -f "$tmp" "$dst"; then return 0; fi
  rm -f "$tmp"; return 1
}
u_hash() {
  local s
  s=$(sha256sum "$1" 2>/dev/null) || return 1
  s=${s%% *}
  [ "${#s}" = 64 ] || return 1
  case "$s" in *[!0-9a-f]*) return 1 ;; esac
  printf '%s\n' "$s"
}
u_route() {
  local sdk rel rom brand model dev display fp ota inc product
  sdk=$(getprop ro.build.version.sdk) && rel=$(getprop ro.build.version.release) &&
  brand=$(getprop ro.product.brand) && model=$(getprop ro.product.model) &&
  dev=$(getprop ro.product.device) && rom=$(getprop ro.build.version.oplusrom) &&
  display=$(getprop ro.build.display.id) && fp=$(getprop ro.build.fingerprint) &&
  ota=$(getprop ro.build.version.ota) && inc=$(getprop ro.build.version.incremental) || return 1
  case "$brand" in OnePlus|ONEPLUS|oneplus) ;; *) return 1 ;; esac
  [ -n "$inc" ] && [ -n "$ota" ] || return 1
  case "$rel:$sdk" in
    16:36)
      case "$rom" in V16.*) ;; *) return 1 ;; esac
      # Product/device pairs from stock OTA metadata; China/India do not use
      # the same product/device string as the global firmware.
      product=$model
      case "$model/$dev" in
        CPH2745/OP611FL1|CPH2747/OP611FL1|CPH2749/OP611FL1)
          [ "$model" != CPH2745 ] || product=CPH2745IN
          case "$display" in "$model"_16.*'(EX01)') ;; *) return 1 ;; esac ;;
        PLK110/OP60FFL1) case "$display" in PLK110_16.*'(CN01)') ;; *) return 1 ;; esac ;;
        *) return 1 ;;
      esac
      case "$fp" in "OnePlus/$product/$dev:16/"*":user/release-keys") ;; *) return 1 ;; esac
      case "$ota" in "$model"_*) ;; *) return 1 ;; esac
      printf '%s\n' legacy16 ;;
    17:37)
      # Identity is the stock product / device family, not a particular release.
      case "$rom" in V17.*) ;; *) return 1 ;; esac
      product=$model
      case "$model/$dev" in
        CPH2745/OP611FL1|CPH2747/OP611FL1|CPH2749/OP611FL1)
          [ "$model" != CPH2745 ] || product=CPH2745IN
          case "$display" in "$model"_17.*'(EX01)'*) ;; *) return 1 ;; esac ;;
        PLK110/OP60FFL1)
          case "$display" in PLK110_17.*'(CN01)'*) ;; *) return 1 ;; esac ;;
        *) return 1 ;;
      esac
      case "$ota" in "$model"_*) ;; *) return 1 ;; esac
      case "$fp" in "OnePlus/$product/$dev:17/"*"/$inc:user/release-keys") ;; *) return 1 ;; esac
      printf '%s\n' native17 ;;
    *) return 1 ;;
  esac
}
u_conflicts_clear() {
  local id p
  for id in OnePlus15-165HZ-Native OnePlus15-ADFR165-HighNit OnePlus15-165HZ OnePlus15_165Hz; do
    p="$U_MODS/$id"
    u_no_file "$U_PENDING/$id" || { echo "Pending competing update: $id" >&2; return 1; }
    u_no_file "$p" && continue
    [ -d "$p" ] && [ ! -L "$p" ] && u_regular "$p/disable" && u_no_file "$p/remove" ||
      { echo "Disable the competing module $id; do not mark it for removal." >&2; return 1; }
  done
}
u_live() {
  [ -d "$1" ] && [ ! -L "$1" ] && u_regular "$1/module.prop" && u_no_file "$1/disable" &&
    u_no_file "$1/remove" && u_conflicts_clear
}
u_key16() {
  local k val all
  [ "$(u_route)" = legacy16 ] || return 1
  all=
  for k in ro.product.model ro.product.device ro.build.fingerprint ro.build.display.id ro.build.version.oplusrom ro.build.version.ota ro.build.version.incremental; do
    val=$(getprop "$k") && [ -n "$val" ] || return 1
    all="$all|$k=$val"
  done
  val=$(printf '%s\n' "$all" | sha256sum) || return 1
  val=${val%% *}
  [ "${#val}" = 64 ] || return 1
  case "$val" in *[!0-9a-f]*) return 1 ;; esac
  printf '%s\n' "$val"
}
u_pin16() {
  local have want
  have=$(u_oneline "$1/build.sha256") && want=$(u_key16) && [ "$have" = "$want" ]
}
