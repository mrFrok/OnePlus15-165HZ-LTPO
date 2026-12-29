# Host tests

Linux/Python 3, POSIX sh, GNU core utilities, awk, util-linux flock. No need for root. Never execute module entrypoints directly on a regular host.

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
