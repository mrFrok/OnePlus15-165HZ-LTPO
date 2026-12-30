# Host tests

Linux/Python 3, Go 1.24.5, POSIX sh, GNU core utilities, awk, util-linux flock. No need for root. Never execute module entrypoints directly on a regular host.

```sh
bash tests/run.sh
# With two local, unmodified OEM XMLs from the exact qualified firmware:
bash tests/run.sh --stock /path/to/refresh_rate_config_stock.xml /path/to/adfr2-stock.xml
# Test Android-like mksh and BusyBox ash (existing local binaries):
TEST_SHELL=mksh TEST_FLOCK='toybox flock' bash tests/run.sh
TEST_SHELL='busybox ash' TEST_FLOCK='toybox flock' bash tests/run.sh
```

The public test runner packages the release ZIP and extracts it in a temporary directory. In the default synthetic mode, independent generated XMLs match the relevant parser structure/cardinalities; only test-copy stock/static-output hash literals are replaced to qualify that synthetic data, with all original parser and transactional boot logic. All metadata/input checks, RUS conflicts, mock mount rollback, settings ownership/restoration and camera rules are tested through the actual shell entry points. The production digest tables and ZIP are never modified. The test runner intentionally does not claim that synthetic fixtures verify firmware.

The optional exact-stock mode verifies the production hashes and exact ADFR2 schema with original unmodified OEM files supplied locally. Never include these in commits or release assets. All binary HAL/service/driver hashes used by host integration are mocked; device boot, real panel measurements, hardware safety, root manager behaviour, OTA and settings availability are separate from host test outcomes. The small legacy18.conf is the published project's original editable text configuration, used only in an upgrade test.

To independently build the same flat installable ZIP from this repository or from the source ZIP:

```sh
python3 tests/package.py "$(pwd)/OnePlus15-165HZ-LTPO.zip"
```

Only the explicit release file list is packed. The target must not already exist. Firmware, local state and captures are not included.


Android 17 qualification is per feature. The integration harness exercises actual staged `META-INF/com/google/android/update-binary` → `customize.sh`, native boot hook, Action and rollback on Android 16/17, regional products, .201 metadata and an invented future OTA. Both known and changed XML bytes, the panel proof, malformed schemas, conflicting RUS and independent failures are covered. A synthetic pass is not an on-device test of all releases.

To replay an additional privately obtained ROM, extract the candidate release ZIP locally and run `python3 tests/check-rom17.py /path/to/inputs --expect schema/exact` from that tree (see `--help` for names and simulation options). The caller supplies OEM user-release product metadata and selected DTBO slot/index, panel and mounted Android services are mocked, and production capability/output hash constants are not remapped in this mode. Do not distribute OTA inputs with the patch.


Reference from the Global CPH2747 17.0.1.201 (EX01) OTA: the factory refresh XML is SHA-256 `cdc53b759d29d40762f993ce47086861390309187465232d9f8697266beb8689` (2,164 items); it passes the schema-based generator and app checker. The stock ADFR2 XML is byte-identical to the .301 reference, `5c36bf15f858634d7fdd9c3110caadc7d8029dfa5c092725db7b6b41b247d4a8`. XML compatibility alone does not qualify different HAL, driver or display-service code.


RC2 builds the static Linux/AArch64 compatibility checker with Go 1.24.5. Its complete source is in tools/driverabi and also in the ZIP. Existing known component checks are fast paths; non-identical binaries must pass the checked implementation profile. A future host replay can build a host copy of the exact source with `(cd tools/driverabi && CGO_ENABLED=0 go build -trimpath -buildvcs=false -o /tmp/driver-abi .)` and supply `--host-helper /tmp/driver-abi --future --expect schema/schema` to check-rom17.py with privately obtained actual inputs. The future OTA in this test changes version metadata, harmless ELF non-loaded data, and VRR formatting. It is not a measurement of a released future ROM. Use `--break-driver --observed-165 --expect schema/off` for incompatible driver behavior.

Both original .201 and .301 replay on their actual stock inputs; actual Android hardware observations and mount operations are still mocked. No physical test on .201 is claimed.
