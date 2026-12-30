#!/system/bin/sh
# Magisk / KernelSU booted-manager installation. Do not remove, disable, source
# or execute scripts from another installed module. All writes are within MODPATH.
. "$MODPATH/platform.sh" || abort "Unified: source extraction incomplete."
[ "${BOOTMODE:-true}" = true ] || abort "Install from a booted Android root manager, not recovery."
[ -d "$MODPATH" ] && [ ! -L "$MODPATH" ] && u_regular "$MODPATH/module.prop" || abort "Invalid module staging path."
u_conflicts_clear || abort "Disable other 165/HighNit modules, clear pending upgrades, and retry."
route=$(u_route) || abort "Not a recognized stock OnePlus 15 Android 16/17 product and SDK. No cross-version fallback."
active="$U_MODS/$U_ID"
[ "$MODPATH" != "$active" ] || abort "A staged manager update is required."
[ ! -L "$active" ] && u_no_file "$active/remove" || abort "Removing/ambiguous previous module; cancel removal first."
[ ! -L "$active/legacy" ] && [ ! -L "$active/native" ] || abort "Ambiguous old module directory."
if [ "$route" = legacy16 ]; then
  key=$(u_key16) || abort "Cannot pin this OS16 build."
  u_atomic "$MODPATH/legacy/build.sha256" "$key" && u_atomic "$MODPATH/legacy/pin-pending" "$key" ||
    abort "OS16 build enrollment failed."
  if u_regular "$active/legacy/stock.sha256" && [ "$(u_oneline "$active/legacy/build.sha256")" = "$key" ]; then
    # Updating the same firmware must not silently re-enroll changed XML.
    pin=$(u_oneline "$active/legacy/stock.sha256") || abort "Invalid previous OS16 XML pin."
    [ "${#pin}" = 64 ] || abort "Invalid previous OS16 XML pin."
    case "$pin" in *[!0-9a-f]*) abort "Invalid previous OS16 XML pin." ;; esac
    u_atomic "$MODPATH/legacy/stock.sha256" "$pin" && rm -f "$MODPATH/legacy/pin-pending" || abort "Cannot preserve stock XML pin."
  fi
fi
# If this is the OS transition itself, retain evidence of ownership for an
# existing legacy journal. This does not start a daemon on OS17.
if u_regular "$active/legacy/build.sha256" || { u_regular "$active/module.prop" && grep -Fxq 'id=OnePlus15-165HZ-LTPO' "$active/module.prop" && grep -Fxq 'versionCode=10900' "$active/module.prop"; } ||
  { u_regular "$active/.legacy-owner" && [ "$(u_oneline "$active/.legacy-owner")" = owned-v1 ]; }; then
  u_atomic "$MODPATH/.legacy-owner" owned-v1 || abort "Cannot preserve rollback eligibility."
fi
if [ "$route" = legacy16 ]; then u_atomic "$MODPATH/.legacy-owner" owned-v1 || abort "Cannot record legacy enrollment."; fi
# Use our trusted parsers; never source the old module's shell or copy its caches.
(
  MODDIR="$MODPATH/legacy"; . "$MODDIR/common.sh" || exit 1
  cf="$active/legacy/vrr.conf"
  if u_no_file "$cf" && [ "$route" = legacy16 ]; then cf="$active/vrr.conf"; fi
  if ! u_no_file "$cf"; then
    load_config "$cf" || { echo "Unsupported old vrr.conf. Preserve your copy, reset it to audited v1.9 format and retry." >&2; exit 1; }
    temp=$(mktemp "$MODDIR/.legacy-cfg.XXXXXX") || exit 1
    trap 'rm -f "$temp"' EXIT
    if [ "$cf" = "$active/vrr.conf" ] && u_regular "$active/module.prop" && grep -Fxq 'versionCode=10800' "$active/module.prop"; then
      # v1.8 enabled camera history/debug by default. Don't silently treat those
      # defaults as enrollment in v2's optional per-package diagnostics.
      awk '/^(SCAN_CAMERA_PKGS|LEARN_CAMERA_USERS|DEBUG)=/{next} {print} END{print "SCAN_CAMERA_PKGS=0";print "LEARN_CAMERA_USERS=0";print "DEBUG=0"}' "$cf" > "$temp" || exit 1
    else
      cat "$cf" > "$temp" || exit 1
    fi
    load_config "$temp" && chmod 0600 "$temp" && mv -f "$temp" "$MODDIR/vrr.conf" || exit 1
  fi
) || abort "Unsafe/incompatible legacy config; update not applied."
(
  MODDIR="$MODPATH/native"; . "$MODDIR/common.sh" || exit 1
  cf="$active/native/native165.conf"
  if u_no_file "$cf" && [ "$route" = native17 ]; then cf="$U_MODS/OnePlus15-165HZ-Native/native165.conf"; fi
  if ! u_no_file "$cf"; then
    CONFIG="$cf"; read_config || exit 1
    data=$(printf '%s\n' "PROFILE=$PROFILE" "BOOST_165=$BOOST_165" "CAMERA_165=$CAMERA_165" "HIGHNIT_1HZ=$HIGHNIT_1HZ" "DIM15=$DIM15")
    u_atomic "$MODDIR/native165.conf" "$data" || exit 1
  else
    read_config || exit 1
  fi
  floor=1
  [ "$HIGHNIT_1HZ" = 1 ] || floor=baseline
  if ! u_no_file "$active/native/floor.conf"; then
    floor=$(u_oneline "$active/native/floor.conf") || exit 1
    case "$floor" in 1|15) [ "$HIGHNIT_1HZ" = 1 ] || exit 1 ;; baseline|stock) ;; *) exit 1 ;; esac
  fi
  u_atomic "$MODDIR/floor.conf" "$floor" || exit 1
) || abort "Unsafe/incompatible native configuration; update not applied."
# Native helper is optional on already-audited exact components and on OS16.
# Magisk extractors may not preserve archive Unix exec mode.
if [ "$route" = native17 ] && u_regular "$MODPATH/native/driver-abi"; then
  chmod 0755 "$MODPATH/native/driver-abi" || abort "Cannot prepare native compatibility checker."
fi
if [ "$route" = native17 ]; then
  sh "$MODPATH/native/camera-scan.sh" install || ui_print "- CAMERA inventory temporarily unavailable; known installed clients + OEM fallback on boot."
fi
ui_print "- Unified: $route. Branch selected anew every boot."
if [ "$route" = native17 ]; then ui_print "- Requested ADFR2 floor (boot qualification required): $(u_oneline "$MODPATH/native/floor.conf"). Disable + reboot to return to full stock."; fi
ui_print "- Only this module should be enabled. Reboot after installation."
