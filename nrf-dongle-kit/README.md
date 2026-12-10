# nrf-dongle-kit

原独立仓库：https://github.com/liwmj/nrf-dongle-kit
2026-12-10 起以 `git subtree` 并入 `liwmj/scripts` 的 `nrf-dongle-kit/` 子目录，
保留原有提交历史与 v0.3.0 / v0.4.0 tag 语义。独立仓库暂保留，安装 URL 未改。

开箱即用的 **nRF52840 Dongle** 固件切换工具：内置 BLE Sniffer、Zigbee/802.15.4 Sniffer、MicroPython 三个已在真机验证过的 DFU 包，不需要另外依赖 `nrf-dongle-toolkit`，也不需要手工编辑绝对路径。

> 状态：v0.4.0（tag `v0.4.0`）。补丁引擎、内置固件校验、干净环境 `setup`、页对齐打包、受控固件更新均已自动化验证；真机刷写切换已在 Kali + nRF52840 Dongle 上验证。macOS/Windows 设备检测为代码支持，未做真机验证。
>
> 从本子目录安装：`pip install -e ./nrf-dongle-kit`（在 scripts 仓库根目录执行）。

## 它解决什么

同一块 nRF52840 Dongle 可以在多种固件间切换，但 legacy DFU 路径有几个坑：

1. `nrfutil device program`（v7+）不适用于这块板的 Open DFU Bootloader；必须用 nrfutil 5.2 的 `dfu usb-serial`。
2. nrfutil 5.2 有大量 Python 2 遗留问题。
3. 上次失败会留下 flash 残留，nrfutil 误判为续传，导致 CRC 永远不匹配。
4. 最后一个 DFU object 必须是完整 4096 字节页，短尾会被截断。
5. 进 DFU 必须物理按 BOOT，软件无法绕过。

本项目把这些坑封装成：内置固件 + SHA256 校验 + 幂等补丁 + 自动环境准备 + 跨平台设备检测。

## 安装

```bash
python3 -m pip install -e .
```

或从源码直接运行：

```bash
PYTHONPATH=src python3 -m nrf_dongle --help
```

安装后命令为：

```bash
nrf-dongle
```

## 开箱即用流程

```bash
nrf-dongle verify        # 校验内置固件 SHA256
nrf-dongle doctor        # 检查 Python / venv / 固件 / 当前设备
nrf-dongle status        # 查看 Dongle 当前固件
nrf-dongle flash zigbee  # 刷 Zigbee；自动等待 DFU
```

首次 `flash`、`setup` 或 `pack` 会自动创建/修复 patched nrfutil 5.2 环境。环境目录默认在 `~/.nrf-dongle-venv`，缓存目录默认在 `~/.nrf-dongle-cache`。

进入 DFU 时按提示操作：

```text
拔掉 Dongle → 按住 BOOT → 插入 USB → 约 1 秒后松开
```

## 固件更新

更新是**用户显式触发**的，工具不会在 `flash` 时偷偷联网。

```bash
nrf-dongle update --check
```

工具会从仓库的 `firmware-sources.json` 读取受控版本清单，列出：

```text
  NAME             CURRENT      AVAILABLE    STATUS
  ble              4.1.1        4.1.1        current
  zigbee           0.8.0        0.8.0        current
  micropython      1.29.0       1.29.0       current
  zigbee-from-hex  0.8.0        0.8.0        current
```

含义：

- `CURRENT`：当前实际使用的版本（内置版本或已安装更新）
- `AVAILABLE`：仓库审核过的最新版本
- `STATUS`：`current` / `UPGRADE` / `LOCAL_NEWER` / `unknown`
- `zigbee-from-hex` 跟随 `zigbee` 版本，不会单独发新版

安装更新：

```bash
nrf-dongle update --install ble
nrf-dongle update --install zigbee
nrf-dongle update --install micropython
nrf-dongle update --install all
```

工具会自动完成下载、上游 SHA256 校验、hex 提取、页对齐打包、输出校验和本地缓存写入；用户不需要手动下载、解压或算哈希。之后的 `flash` 默认使用缓存中的更新版本，不会再次联网。

`--offline` 可以强制只用本地打包的清单；`--source PATH_OR_URL` 可以指向替代清单。nrfutil 版本仍然固定为 5.2.0，不参与自动更新。

## 内置固件

| 名称 | 配置键 | 刷后 VID:PID | 内置文件 |
|---|---|---|---|
| BLE Sniffer 4.1.1 | `ble` | `1915:522a` | `ble_sniffer_4.1.1_dfu.zip` |
| Zigbee/802.15.4 Sniffer | `zigbee` | `1915:154b` | `zigbee_sniffer_dfu.zip` |
| MicroPython v1.29.0 | `micropython` | `f055:9802` | `micropython_v1.29.0_dfu.zip` |
| Zigbee 源 hex（可选） | `zigbee-from-hex` | `1915:154b` | `zigbee_original.hex` |

内置固件默认配置在 `src/nrf_dongle/firmwares.json`，路径相对该配置文件解析。无论从源码树运行还是 `pip install` 后运行，都不需要手填绝对路径。

`firmwares.example.json` 是给用户复制改写的示例配置文件，不是默认配置。

## 命令

| 命令 | 用途 |
|---|---|
| `status` | 显示当前 Dongle 固件及串口 |
| `list` | 列出固件清单 |
| `verify` | 校验内置固件 SHA256 |
| `update --check` | 列出当前版本与可用版本 |
| `update --install NAME` | 自动下载、校验、打包并安装固件更新 |
| `doctor` | 检查 Python、venv、固件、设备 |
| `setup` | 创建/修复 patched nrfutil 5.2 环境（幂等） |
| `flash NAME` | 刷指定固件；自动等待 DFU 并校验结果 PID |
| `pack HEX ZIP` | 将 hex 打包为页对齐 DFU zip |

常用例子：

```bash
nrf-dongle flash ble
nrf-dongle flash zigbee
nrf-dongle flash micropython
```

## 固件校验

默认配置已写入 SHA256：

```text
edb818f2703d662d212561368d1396780190bc475e020080b58dbeeadab6a628  ble_sniffer_4.1.1_dfu.zip
8fbc7ab2b52c481a3f02d5d50e6da5e1e6b398966c39534d2d561a5757312e91  zigbee_sniffer_dfu.zip
4213eda21323774acd70a4b4d6c8d41ee473c03c1a7802e34ab5e3a3794ffa78  micropython_v1.29.0_dfu.zip
13f957ca685e47b0c87f5088847dc729a8b7d17432327599bf1b61f3d357800a  zigbee_original.hex
```

`flash` 在刷写前会校验对应文件；`zigbee-from-hex` 会校验源 hex 再现场打包。校验失败直接停止，不写设备。

## 自定义固件

复制示例配置后修改：

```bash
cp firmwares.example.json my-firmwares.json
nrf-dongle -c my-firmwares.json list
```

配置中相对路径按配置文件所在目录解析：

```json
"myfw": {
  "name": "My Firmware",
  "usb_id": "1915:1234",
  "dfu_zip": "firmwares/myfw.zip",
  "sha256": "<sha256>",
  "hint": "serial REPL at 115200"
}
```

也可以用 `hex_file` 让工具现场打包页对齐 DFU zip。

## 环境策略

nrfutil 5.2 需要 Python 3.7-3.10。工具会按顺序寻找：

1. `python3.8` / `python3.9` / `python3.10`
2. `/usr/bin/python3`、`/usr/local/bin/python3`
3. `uv python find 3.10|3.9|3.8`
4. 如仍没有且安装了 `uv`，自动 `uv python install 3.8`

依赖版本固定为已验证集合：

```text
nrfutil 5.2.0
protobuf 3.20.3
pyserial 3.5
click 7.1.2
pc-ble-driver-py 0.11.4
enum34 1.1.10
```

补丁引擎是幂等的；重复 `setup` 不会重复改文件。

## 跨平台检测

设备检测优先使用 pyserial，按 VID:PID 直接返回正确串口；pyserial 不可用时回退：

- Linux：`lsusb`
- macOS：`system_profiler SPUSBDataType`
- Windows：PowerShell `Get-PnpDevice`

状态：

- Linux/Kali：真机已验证。
- macOS/Windows：代码路径已实现，但未做真机验证。

## 已知边界

- “开箱即用”指**当前内置版本**开箱即用；不会在 `flash` 时联网。更新只按仓库审核过的 `firmware-sources.json` 执行，不直接信任任意上游“latest”。
- 不建议为了“更新”而升级 nrfutil：新版 nrfutil 不适合这块 Dongle 的 legacy DFU 路径。
- 进 DFU 必须物理按 BOOT。
- 如果系统既没有 Python 3.7-3.10，也没有 `uv`，`setup` 会明确报错并给出安装方法。

## 项目结构

```text
src/nrf_dongle/
  cli.py          命令行入口
  device.py       跨平台 VID:PID / 串口检测
  env.py          patched nrfutil 5.2 环境自动构建
  patches.py      精确、幂等的 nrfutil 补丁
  pack.py         hex -> 页对齐 DFU zip
  flash.py        DFU 刷写 + SHA256 + PID 校验
  update.py       受控固件更新：下载、校验、打包、缓存
  config.py       配置加载与路径解析
  firmwares.json  默认内置固件清单
  firmware-sources.json  包内离线更新清单
  firmwares/      内置 DFU zip 和 hex
tests/            单测
scripts/          获取测试用上游 fixture 的辅助脚本
```

Upstream nrfutil source fixture 不随公开仓库分发。若要跑补丁单测，先执行：

```bash
./scripts/fetch-nrfutil-fixture.sh
```

## License

工具本体 MIT，见 `LICENSE`。内置固件来自 Nordic Semiconductor / MicroPython 等上游项目，遵循各自原始许可，见 `THIRD_PARTY_NOTICES.md`；本项目只做打包与分发，不声称拥有其版权。

## 背景

排障与原理记录见 `docs/nrf52840-dongle-dfu-实战记录.md`。
