# 一张 nRF52840 Dongle 刷成 Zigbee 嗅探器：我踩穿了 5 个 DFU 坑

> 摘要：把一张 nRF52840 Dongle 从 BLE 抓包固件刷成 802.15.4/Zigbee 抓包固件，本以为是一条命令的事，结果连踩 5 个坑：工具选错、Python 3 兼容、flash 残留假续传、页对齐、软件进 DFU 不可行。本文把每个坑的现象、根因、解法讲清楚，并给出一套一键切换三种固件（BLE / Zigbee / MicroPython）的工具实现思路。

## 背景与目标

nRF52840 Dongle（PCA10059 或兼容板）是硬件安全圈很常用的小工具：同一块板子，刷不同固件就能变成

- BLE 空口抓包器（Nordic nRF Sniffer for Bluetooth LE）
- Zigbee / Thread 抓包器（nRF Sniffer for 802.15.4）
- 甚至一块能跑 Python 的小板子（MicroPython）

我想让同一张卡在这几种固件间切换。刷 Zigbee 固件时，一路从 `Error: One or more program tasks failed` 走到了最后抓到真实的 ZigBee 数据帧。下面按踩坑顺序复盘。

## 坑 1：工具选错——`device program` 对不上 Open DFU Bootloader

最自然的想法是用 Nordic 新一代命令行工具：

```bash
nrfutil device program --firmware fw.zip --serial-number XXX
```

结果只报一句：

```
Error: One or more program tasks failed
```

没有更多信息。根因是：`nrfutil device` 系列命令面向的是 **nRF Connect SDK 生态（MCUboot / J-Link / SWD）**，而 Dongle 上的是 **nRF5 SDK 的 legacy secure DFU bootloader**（USB 枚举为 `1915:521f`，产品名 "Open DFU Bootloader"）。两者协议完全不同。

**正确工具**是 nrfutil 5.x 的老命令：

```bash
nrfutil dfu usb-serial -pkg fw.zip -p /dev/ttyACM0 -b 115200
```

> 一句话：`device program` 和 `dfu usb-serial` 不是新旧替代关系，而是对应两套不同的 bootloader。先用 `lsusb` 看 PID，`521f` 就必须走后者。

## 坑 2：nrfutil 5.2 跑在 Python 3 上一堆 Python 2 遗留问题

nrfutil 5.2 是 2019 年的代码。在 Python 3 下逐个爆雷，我按顺序修了这些：

| 现象 | 根因 | 修法 |
|------|------|------|
| `TypeError: can only concatenate list (not "map") to list` | `map(ord, bytes)` 在 py3 返回迭代器 | 改成 `list(struct.pack(...))`；注意 py3 迭代 bytes 得到的是 int，`ord()` 反而会错 |
| `TypeError: write() argument must be bytes-like` | `Slip.encode()` 返回 int 列表，pyserial 3.5 不接受 | `packet = bytes(bytearray(packet))` 再写串口 |
| `TypeError: 'float' object cannot be interpreted as an integer` | `(self.mtu-1)/2 - 1` 在 py3 是浮点 | 改成 `//` 整除（range 步长必须是 int） |
| `TypeError: '' has type str, but expected bytes` | protobuf 3.20 的 `BootValidation.bytes` 要 bytes | 对 str 做 `.encode()` |
| `iteritems / xrange / unicode` 找不到 | 全目录 py2 遗留 | 批量替换成 `.items()` / `range()` / `str()` |

依赖也要锁版本，否则装不上或跑不起来。实测可用组合：

```
nrfutil==5.2.0  protobuf==3.20.3  pyserial==3.5
click==7.1.2  pc-ble-driver-py==0.11.4  enum34==1.1.10
Python 3.8
```

## 坑 3：flash 残留导致的"假续传"

修完兼容性后，刷写能跑起来了，但卡在 CRC：

```
Streaming Data: len:815 offset:124928 crc:0xA8D4A6DC
Failed CRC validation. Expected: 296603394 Recieved: 2832508636
```

关键线索是 `offset:124928`——固件总长 125743，差 815 字节。原来上一次失败的 `device program` 在 flash 里留下了 124928 字节，bootloader 认为那是有效的旧 object。nrfutil 的 `try_to_recover()` 一看 offset 非零，就判定"续传"，只发剩下的 815 字节；但设备上残留数据的 CRC 和当前固件对不上，永远校验失败。

我试过 USB 端口复位（`USBDEVFS_RESET` ioctl）——没用，因为残留数据在 flash 里，不在 RAM。

**解法**：patch 掉 `try_to_recover()`，强制从头刷：

```python
response = self.__select_data()
response['offset'] = 0
response['crc'] = 0
# try_to_recover()  # 禁用
```

## 坑 4（最关键）：页对齐——最后不足 4096 字节的 object 会被丢弃

强制从头刷之后，30 个 4096 字节的数据块全部 CRC 通过，只剩最后一块失败：

```
DIAG crc check: pc_crc=... dev_crc=... pc_off=125743 dev_off=124928 dlen=2863
```

PC 认为发了 2863 字节（offset 应到 125743），设备却只收到 2048 字节（offset 卡在 124928）。

根因：**nRF52840 Open DFU Bootloader 对每个 DFU object 有 4096 字节的页大小约束，最后一个 object 必须是完整页**；不足一页时它只接收部分，剩下的直接丢。

固件 hex 从 `0x1000` 开始、原长 125740 字节。必须用 `0xFF`（擦除态）补到 4096 的整数倍（126976 = 31×4096）。

这里还有个隐藏坑：**nrfutil 5.2 从 hex 生成 bin 时，长度 = hex 跨度 + 3 字节**（它把最后一条 Intel-HEX 记录多算了 3 字节）。所以打包时要让 hex 跨度 = `4096k - 3`，生成的 bin 才正好是 `4096k`。补多补少 3 字节都会回到坑 4。

补对之后：

```
DIAG crc check: ... pc_off=126976 dev_off=126976 dlen=4096
Device programmed.
```

`lsusb` 里设备从 `1915:521f` 变成 `1915:154b` — "nRF 802154 Sniffer"。成功。

## 坑 5：进 DFU 模式无法软件触发

刷完想做一键切换工具，自然会想：能不能用程序让设备回到 DFU 模式？我试了三种：

| 方法 | 结果 |
|------|------|
| 1200-baud touch（串口 1200 波特率开合） | 无效 |
| `nrfutil device reset --reset-kind RESET_PIN` | `One or more reset tasks failed` |
| `nrfutil device reset --reset-kind RESET_SYSTEM` | 同上 |

根因：Dongle 只有 USB CDC 接口，没有 DFU trigger interface（`nrfutil device list` 的 trait 里没有 `nordicDfu`），也没有 SWD。这些命令够不到芯片。

**结论**：进 DFU 必须物理操作——按住板子上的 BOOT 按钮插 USB。这是硬件设计，绕不过去。所以工具只能做成"半自动"：脚本负责等待 DFU 出现、刷写、校验；用户按一下按钮。

## 顺带发现的细节：MicroPython 用非 Nordic 的 VID/PID

把 MicroPython（v1.29.0，官方 PCA10059 构建）也纳入工具时，发现它枚举为 `f055:9802`——MicroPython 自己的通用 VID/PID，不是 Nordic 的 `1915:xxxx`。所以设备检测逻辑不能只匹配 `1915`，要按 VID:PID 完整匹配。

## 工具化：把 5 个坑封装掉

最终做成了一个脚本，命令就三个：

```bash
sudo nrf-dongle status            # 看当前固件
sudo nrf-dongle zigbee            # 切 Zigbee 抓包
sudo nrf-dongle ble               # 切 BLE 抓包
sudo nrf-dongle micropython       # 切 MicroPython REPL
```

脚本做的事：

1. 按 VID:PID 检测当前固件（含 MicroPython 的 `f055:9802`）
2. 已是目标就跳过；否则提示按 BOOT 进 DFU，然后轮询等待
3. 用打过补丁的 nrfutil 5.2 刷页对齐 DFU 包
4. 按 VID:PID 校验结果，给出抓包 / REPL 命令

端到端验证：Zigbee → BLE → MicroPython → Zigbee 各刷一次，PID 全部校验通过；MicroPython 里 `print(sys.platform)` 输出 `nrf`，`print(1+1)` 输出 `2`，还能点亮板上 LED。Zigbee 接口实测抓到真实的 `ZigBee 45 Command` 广播帧。

## 可复用要点清单

把最值钱的经验浓缩成这几条：

1. **看 PID 选工具**：`1915:521f` = nRF5 legacy DFU → 用 `nrfutil dfu usb-serial`；MCUboot 设备才用 `device program`。
2. **nrfutil 5.2 + Python 3 必须用补丁**，依赖锁版本（见上文）。
3. **刷前强制从头**：patch 掉 `try_to_recover()`，否则 flash 残留会让你调一晚上 CRC。
4. **页对齐是硬约束**：固件补 0xFF 到 4096 倍数；注意 nrfutil 的 `bin = hex跨度 + 3` 怪癖。
5. **进 DFU 靠按钮**：别浪费时间找软件触发方法。
6. **VID 不只有 1915**：第三方固件（如 MicroPython）用自己的 VID。

这 6 条对任何在 nRF52840 上刷 legacy DFU 固件的人都适用。

## 延伸：这张卡还能干什么

nRF52840 Dongle 是硬件玩家的热门载体，社区固件很多：

- **硬件安全密钥**：Google 的 OpenSK、CanoKey-nRF52 都能把它变成 FIDO2/U2F 密钥（支持 OpenPGP/PIV/OTP 的更多）。但首次刷需要 SWD 调试器先写 UF2 bootloader，且 DIY 密钥不建议用于重要账户。
- **BLE HID 键盘 / KVM**：把蓝牙键鼠转到 USB 口。
- **MicroPython**（本文已验证）：GPIO/I2C/SPI/PWM/ADC 都能玩，但 BLE 在该端口不可用。

对多数场景，先把抓包和 MicroPython 玩熟就够本了。

---

*本文基于 2026-12-09 的真实排错过程。配套的开源脚手架项目（配置驱动、跨平台设备检测、幂等补丁引擎）见 `nrf-dongle-oss/`。*
