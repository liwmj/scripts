# Third-party notices

This project bundles firmware images and patches tooling from upstream projects.
Those assets remain under their original licenses; this repository does not claim
ownership of them.

## Bundled firmware

| Asset | Upstream | SHA256 |
|---|---|---|
| `ble_sniffer_4.1.1_dfu.zip` | Nordic nRF Sniffer for Bluetooth LE 4.1.1 | `edb818f2703d662d212561368d1396780190bc475e020080b58dbeeadab6a628` |
| `zigbee_sniffer_dfu.zip` | Nordic nRF Sniffer for 802.15.4 | `8fbc7ab2b52c481a3f02d5d50e6da5e1e6b398966c39534d2d561a5757312e91` |
| `micropython_v1.29.0_dfu.zip` | MicroPython v1.29.0 PCA10059 build, page-aligned with this project's packer | `4213eda21323774acd70a4b4d6c8d41ee473c03c1a7802e34ab5e3a3794ffa78` |
| `zigbee_original.hex` | Nordic nRF Sniffer for 802.15.4 upstream firmware | `13f957ca685e47b0c87f5088847dc729a8b7d17432327599bf1b61f3d357800a` |

Please consult the corresponding upstream project for the applicable license text.

## Tooling

- `nrfutil 5.2.0` and its bundled Nordic Python modules are installed from PyPI at setup time. They are **not** vendored in this repository.
- `pyserial` and `intelhex` are installed as normal Python dependencies.
- The patch engine contains exact string replacements derived from nrfutil 5.2.0 source; the upstream source fixture is intentionally excluded from the repository and can be fetched on demand for running the patch tests.

## Trademarks

Nordic Semiconductor, nRF52840, nRF Sniffer, MicroPython, and other names are
trademarks or registered trademarks of their respective owners.
