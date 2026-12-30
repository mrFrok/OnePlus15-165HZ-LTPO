# What “Android 17 supported” means

On a stock OnePlus 15, SDK 37 selects native Android display policy. An OTA version is **not** an installer gate. Android 16 uses the existing legacy backend only on its own supported products. Unknown Android versions have no fallback.

There are two independent early-boot decisions:

1. **App high-refresh:** prove a 165-Hz mode on the built-in panel; accept only a known stock policy or a strictly recognized OEM XML schema. In the latter case the source must come from the read-only OEM filesystem. Validate dynamic package rules against their checked static template. RUS/another mount, an inconsistent mode mapping or malformed XML means this overlay is not used.
2. **165-Hz idle floor:** require the stock classifier/calibration and positive evidence for the selected panel's 165/55/33/15/11/5/1 ladder **and its command implementation**. This includes the display driver, brightness/PWM envelope, ADFR2 HAL and qualified SurfaceFlinger runtime. Do not deduce the 1-Hz path from the display's advertised maximum. A changed OEM HAL or driver is not declared equivalent by name.

Only admitted features are staged. For two valid features the mounts remain transactional: if the second bind fails, the module verifies rollback of the first. The module does not write driver registers or edit partitions. A new APK or thermal restriction can affect rendered FPS even when a policy is active.

### Compatible future component revisions

The new checker opens files read-only, recognizes bounded ELF formats, compares qualified ADFR/PWM code and relocation dependencies, compares HAL/SF consumer profiles, and canonicalizes OEM VRR JSON. Unrelated or non-loaded metadata and some changes outside the qualified code/data no longer cause an automatic floor refusal. If required code/data moves or differs in an unrecognized way, or the OEM calibration schema or active panel command ladder changes, do not apply the override without reviewing those semantics. All classifiers, other mode vectors and thermal/PWM/FOD/HBM/AOD policies remain OEM. No check can promise identical physical behaviour on an arbitrary new panel or firmware. AA601 is the currently qualified brightness-floor calibration. AD296 has a nominal OEM 165→1 timing table but different PWM configuration and distinct 1-Hz DSI commands (different payload lengths); the dim-floor optical behaviour is not established for that panel. AC180 does not expose a matching 165-Hz timing in the examined overlay. These unknown or unsupported hardware configurations must keep the OEM floor. The adaptive app policy still applies when an actual built-in 165-Hz mode is established.

## Reproducible Global firmware observations

| Component (SHA-256) | 17.0.1.201 (EX01) | 17.0.2.301 (EX01) |
|---|---|---|
| Stock app-policy XML | cdc53b759d29d40762f993ce47086861390309187465232d9f8697266beb8689 (2164 items) | a6affc6ba9dcde17171a1444c2910a31a504d6b653f441f0977b09eb041d5ceb (2174 items) |
| ADFR2 XML | 5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8 | identical |
| Stock VRR JSON | c4fc6209262ba1f2f235dadfe53a0ce05d293aa7053254296b2868f9ecf91051 | identical |
| DTBO, selected FDT index 0 | 216fd83079f36c4db81602c97a1ab25f9bc76b294cd99b876268817d32525edf | b2bbf3fff79a340f393d39dd548507750ed13416ef256e0f026ab6e93f9f8b4f |
| ADFR2 HAL | 74f6ed32b4d8d0aae1c6e02ae581322ad9a1546db0a17a266d465de33bab482c | 23ba526d83655242292b5b6409f53df2fdeccecd31975ae7d63a98654d6461c2 |
| Kernel display module | 8c1589700eecfcb04d901b2287ee9e52f14b634736dcdacabfdd681b1f2c3212 | 1a3801ed7d9fd3dddb4cff82715b7e1ae11097ef1a8251d9b52967344f92a31e |
| SurfaceFlinger | aba1a55bd7e84b307d5658f156b49341649559fa4d1a130d4339a3e71211606e | fbd441fb79541687580cf785a2126bcbd4feeb1e55778a993b2ad110b4cc6839 |

The selected AA601 timings, panel command data and power supply tree agree in both DTBOs; the other FDT contents differ. HAL code comparison found the same table offsets, controls, classifier and floor selection; code differences are aligned with changes in logging literals. The ADFR mode-selection and QSync paths in SurfaceFlinger are also equivalent. In the .201 kernel module, however, several encoder, atomic modeset and panel-probe functions actually changed. Equal ADFR helpers alone do not prove equal transition behaviour. The subsequent targeted driver review found 99 ADFR/PWM/min-fps functions and their directly examined dependencies equivalent; changes to other paths involve pointer/list checks, encoder reset handling and command queue flags. Native RC2 therefore qualifies both verified component sets by default. Host replay yields **.201 Apps=schema, ADFR2=exact** and **.301 Apps=exact, ADFR2=exact** with the same ten 1-Hz values. This does not establish physical display safety or prove arbitrary later revisions compatible. The SHA-256s document what was compared, not a way to skip qualification for a new build.

Metadata for the [manufacturer's Global .201 rollout](https://community.oneplus.com/thread/2266198511584280578) was checked against the OTA (CPH2747_11.C.80_1800_202610290518, OP611FL1, SDK 37). The two OTA metadata signatures were verified against the matching certificate embedded in both packages, and selected payload extents against those signed manifests. This checks cross-release continuity, not an independently verified certificate chain or the checksum of a complete download. The stock .201 first-stage fstab mounts the read-only logical my_product partition at /my_product; the supplied image is EROFS. No vendor firmware is redistributed. A host install/boot replay uses actual OTA inputs but simulated Android mounts/services and selected panel; it is not a physical phone test. See [the test instructions](../tests/README.md).

After installing from the root manager and rebooting, use **Action** or run:

~~~sh
su -c 'sh /data/adb/modules/OnePlus15-165HZ-LTPO/ltpo.sh status'
~~~

Apps and ADFR2 each report exact, schema, or off. “Requested floor” is a saved preference, not the applied minimum or a panel measurement. Unknown or partially supported OTAs still never start the legacy daemon on Android 17.
