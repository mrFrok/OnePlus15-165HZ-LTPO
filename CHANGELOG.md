# Changelog

## v2.1.0 — broader native Android 17 support
- Enable the same native 1 Hz reserve floor on both qualified .201 and .301 AA601 component sets after targeted ELF and OEM policy comparison.
- Recognize compatible changes outside the checked DRM/ADFR/HWC code and data with a read-only ARM64 checker; preserve OEM floors for actually unknown semantics or unsupported panel timing.
- Keep Android 16 and the stock-floor rollback unchanged. No resident daemon on Android 17.

- Remove the single-build gate at installation. Select the native path for recognized stock OnePlus 15 SDK 37 ROMs; never select the touch daemon on 17.
- Verify app high-refresh and ADFR2 compatibility independently against local OEM capabilities and policy. Unknown floors remain stock; unknown refresh policies do not prevent an independently qualified ADFR2 overlay.
- Understand compatible stock XML revisions without replacing ROM files wholesale. Preserve the existing exact-byte checks on known inputs, rollback on bind failure, and report which features actually ran.

## v2.0.0

* One package selects the guarded Android 16 or native Android 17 backend at each boot.
* Android 16: audited touch daemon with module-owned settings recovery, per-build enrollment, conflict checks and no stale PID reuse.
* Android 17: native high-mode and persistent ADFR2 floor policy for the exact qualified firmware. No resident daemon or global refresh-setting writes.
* Restore explicit installed-app/activity high-slot rules, disable downward window/view preferences for eligible ordinary packages, and automatically prepare camera overrides from the legacy allowlist plus declared CAMERA permission. Critical/system packages remain excluded.
* Verify the fixed source/template hashes, dynamic policy structure, SELinux metadata and both bind mounts; fail closed and roll back partial transactions.
* Add read-only per-app diagnostics, synthetic public CI, and optional exact-stock fixture tests. No firmware binaries or proprietary configuration files are distributed.
* Stable release, validated on a real device. See the [Russian changelog](CHANGELOG.ru.md) for additional details.

## v1.8

* The two camera fixes are no longer handed out together:
  * `<cameraOverride>` goes to every app holding the camera permission — it is
    free, the policy only consults it while the app actually holds a camera;
  * `enableWinOverride="false"` goes only to packages the daemon has actually
    seen streaming (`/data/adb/vrr_camera_used`) plus `CAMERA_PKGS`, because
    that flag also stops an app from requesting its own refresh rate.
  On a real config this shrinks the side effect from ~80 apps to the three that
  actually use a camera.
* `LEARN_CAMERA_USERS`: the daemon records the packages it sees streaming, so a
  newly used camera app is fully covered from the next boot.

## v1.7

* `KEEP_ACTIVE_CAMERA` now checks whether a camera is **actually streaming**
  (`dumpsys media.camera` → `Active Camera Clients`), instead of whether the
  foreground app merely holds the camera permission. About 80 apps hold that
  permission — browsers, maps, messengers, banking apps — so the previous check
  kept the panel at 165 Hz almost everywhere and the idle drop never happened.
  Now the high rate is held only while a viewfinder is live.

## v1.6.1

* Everything the user can see is in English now: module description, action
  button output, `diag.sh`, log lines and the comments in `vrr.conf`.
  Russian is kept in `README.ru.md` only.
* The action button report counted lines instead of tags for the 165 Hz entries.

## v1.6

* The camera app list moved to `/data/adb/vrr_camera_pkgs`, so it now survives
  a module reinstall.
* `KEEP_ACTIVE_CAMERA`: the daemon no longer drops to the idle state while a
  viewfinder is open — nobody swipes the screen in a camera app, and the idle
  state would cap the panel at 120 Hz.
* The camera scanner is invoked through `sh`: installing via `ksud` strips the
  execute bit, so it was silently never running.
* The action button report counted lines instead of tags.

## v1.5

* Built-in list of common camera apps, used on the very first boot — the device
  can only collect its own list after boot has completed.

## v1.4

* Both camera caps are lifted for every app holding `android.permission.CAMERA`;
  the list is collected on the device.
* Action button in the KernelSU manager: rebuilds the patch and prints a report.
* `WIN_OVERRIDE=camera` replaces the blanket ban, so the side effect (an app can
  no longer request its own refresh rate) is limited to camera apps.

## v1.3

* `enableWinOverride="false"` — skips the window-request revision that dragged
  viewfinders down to 60 Hz.

## v1.2

* `<cameraOverride>` and `highLightCameraRate="7"` — the "camera is open → 60 Hz"
  rule and the drop to 90 Hz at high brightness.

## v1.1

* `defaultMaxRate="165"` — app-switch animations are no longer clamped to 120 Hz.

## v1.0

* The patch is generated on the device; nothing is pinned to a firmware version.
* The daemon switches 165 ↔ 120 Hz on touch; the stock ADFR takes over when idle.
