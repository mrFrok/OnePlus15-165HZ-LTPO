# OnePlus 15 — 165 Hz with LTPO (Unified)

One Magisk/KernelSU module with two mutually exclusive backends. In **v2.1.0**, supported Android 17 devices use the native path without a daemon or a build-number allowlist.

Русская версия: [README.ru.md](README.ru.md).

| Firmware | Approach | Idle behaviour |
|---|---|---|
| OxygenOS/ColorOS 16, Android 16 (SDK 36) | Guarded legacy touch daemon and generated refresh policy | Return to the OEM adaptive mode after touch inactivity; brightness guards remain stock. |
| Stock OnePlus 15 ColorOS 17, Android 17 (SDK 37) | Native only; app maxima and ADFR2 qualify separately | On compatible hardware and OEM calibration, the 165 Hz mode may idle to 1 Hz. Otherwise OEM LTPO stays in control. |
| Different device, Android version or non-stock identity | Fail closed; never start the other backend as a fallback | Stock behaviour |

[Android 17 feature checks and OTA evidence](docs/native17-qualification.md).

### Install and upgrade

Use a booted Android root manager, not recovery. Update the original module in place (ID `OnePlus15-165HZ-LTPO`), disable any separate Native/HighNit module first, reboot and select **High** refresh rate. Do not execute an older module's uninstaller just to upgrade it. On Android 16, stop a running audited v1.9 daemon with its `stop.sh` before updating. See the [migration details](README.ru.md#миграция).

### Android 17 policy

The installer identifies the OnePlus 15 family (Global/EU CPH2747, India CPH2745, NA CPH2749 and China PLK110) from consistent OEM product/device and Android 17/SDK 37 metadata, not one build number. During native boot the module considers each policy separately:

- **Apps:** require the OEM 165 Hz capability and a recognized refresh-policy layout. The known stock XML uses pinned byte-for-byte output. Other factory XML can qualify by a bounded schema/attribute validator that preserves unrelated settings. The Android display mode ID need not equal the OEM policy rate ID. A complete observation on the internal display is cached per firmware; after an OTA it may take a second reboot to activate if the early-boot hardware probe cannot resolve the mode.
- **ADFR2:** never infer 1 Hz support from an app pointing at 165 Hz. The active panel/timings, driver, ADFR HAL and relevant SurfaceFlinger mode/guard implementation must have attested semantics. The stock reserve calibration and VRR brightness/PWM configuration must match structurally or exactly. Exact component digests are fast paths only; the bundled read-only ARM64 checker tests relevant ELF code/data/relocation and canonical VRR values without tying support to whole binary hashes. .201 and .301 both qualify on verified AA601 inputs, with the same default 1 Hz table. On an unrecognized implementation, panel or layout, leave the OEM floor alone; a validated app policy can still activate. The reverse also holds. Inputs from RUS or another mount are not replaced.
- An install means **the native dispatcher is available**, not that every feature ran or that every physical phone has been measured. After reboot, use **Action** for per-feature results: `exact`, `schema` or `off` plus the reason. Two qualified policies commit together and roll back on a later bind failure. Disable and reboot to remove both overlays; never edit a hash to force support.

- **High refresh across apps:** the native policy now generates entries for installed ordinary applications, including those absent from the OEM list. It changes the fourth user-selectable rate slot to 7, preserving the first three slots. OEM window/view vote controls and package/activity rules prevent downward application preferences for eligible entries. Those boolean controls apply to the entry, not only to the fourth slot; low system modes are not rewritten to 165 Hz. Critical and privileged system components are excluded from the new overrides, except explicitly named known user-facing clients.
- **Video viewfinders:** camera-specific entries are limited to installed apps with a declared CAMERA permission or the original known-client fallback. This does not grant Android permissions, read camera-use history or continuously poll. The install-time query handles existing apps at the first reboot. A one-shot post-boot query prepares newly installed unknown camera apps for the next boot. Alternatively, run `ltpo.sh rescan-camera` after installing the app and before rebooting once.
- **LTPO:** persistent floor settings `1` (default), `15`, `baseline` or `stock`. Allowing a 1 Hz minimum is not a command to scan permanently at 1 Hz. OEM thermal, PWM, HBM, fingerprint/AOD and other display protections are not disabled. Physical panel refresh, logical mode, render rate, actual app FPS and camera capture rates are different quantities.
- No direct sysfs/register writes, binary patching or partition flashing. Unknown input semantics or an OEM override affect only the relevant policy. Incomplete app inventory falls back to the validated static policy.

Read status, rescan or diagnose a foreground app:

```sh
su -c 'sh /data/adb/modules/OnePlus15-165HZ-LTPO/ltpo.sh status'
su -c 'sh /data/adb/modules/OnePlus15-165HZ-LTPO/ltpo.sh rescan-camera'
su -c 'sh /data/adb/modules/OnePlus15-165HZ-LTPO/ltpo.sh check-app'
```

For `check-app`, switch to the app within five seconds; it reports the foreground package's rules, active display mode and render rate separately. No app inventory is printed. If the panel flickers or colours shift at low brightness, select the stock ADFR floor with `ltpo.sh stock` and reboot; disable this module and reboot for fully stock policy.

### Android 16 policy

The previous display mode-switching approach is retained with audited safety fixes: the explicit touch daemon switches between High (165 Hz) and an adaptive-capable OEM mode. This branch is enrolled per installed build, validating the OEM XML. Reinstall after an Android 16 OTA to enroll the changed build. Use `stop.sh` before removal or an OTA so module-owned settings can be restored. The previous historical measurements and DT/driver findings ([English](docs/v1.8-README.md), [Russian](docs/v1.8-README.ru.md)) were for Android 16, not proof that the same mode limitations apply on Android 17.

### Build and tests

```sh
bash tests/run.sh
python3 tests/package.py "$(pwd)/OnePlus15-165HZ-LTPO.zip"
# Optional additional validation using clean exact-stock XMLs, supplied locally:
python3 tests/native_xml.py /path/to/refresh_rate_config_stock.xml /path/to/adfr2-stock.xml
python3 tests/rc2_xml.py /path/to/refresh_rate_config_stock.xml
python3 tests/integration.py /path/to/refresh_rate_config_stock.xml /path/to/adfr2-stock.xml
```

The public tests build a ZIP and use independent synthetic data and mocked Android interfaces to exercise the real installer and boot scripts without privileged operations. No proprietary ROM data is checked into this repository. Optional exact-stock tests verify the production input and output hashes and the exact OLED/ADFR data layout. Automated tests are not physical panel/timing tests; this release has been validated on a real device.

### Credits and licence

Based on the idea and original module by [barsikus007 & 天伞桜](https://github.com/barsikus007/OnePlus15-165HZ) (MIT). This rewrite by mrFrok is licensed under **GPL-3.0**; see [LICENSE](LICENSE). No firmware or proprietary vendor binaries are distributed.
