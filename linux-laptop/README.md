# Linux 笔记本休眠与抓包配套配置

适用于 systemd-logind + NetworkManager 的 Linux 笔记本，不是某个发行版或品牌专属。
来源是 2026-12-09 一台 Kali ThinkPad 上真机验证通过的配置；其中
S4 唤醒、合盖策略、WiFi 省电关闭对硬件无特殊要求，只有 `98-wifi-monitor`
按 USB VID/PID 识别抓包网卡。

## 适用范围与兼容性

- **只能用于 Linux**：依赖 systemd-logind、udev、NetworkManager dispatcher
  和 `/sys/class/ieee80211`，以及 `iw`/`ip`/`busctl`。macOS、Windows 不适用。
- **`restore.sh` 本身可跨平台运行**（只需 ssh/scp），但目标主机必须是 Linux。
- **换 WiFi 抓包网卡**：改 `wifi-monitor.conf`，每行一个 `vid:pid`（小写十六进制），
  不用改脚本。默认只有 MT7612U（`0e8d:7612`）。查看新网卡 VID/PID：
  `lsusb`，modalias：`cat /sys/class/ieee80211/phy*/device/uevent`。
- **BLE / Zigbee 抓包卡不在这里**：那是 nRF52840 Dongle，归同仓库的
  `nrf-dongle-kit/` 管理（固件切换、VID/PID 检测都在那个 Python 包里）。
  本目录的 `98-wifi-monitor` 只处理 WiFi 网卡。
- **S4 插电唤醒**取决于硬件/BIOS，换机器必须重新验证，不是配置本身能保证的。

## 已验证结论

- 合盖不睡眠：PASS，logind `HandleLidSwitch=ignore`
- S4 hibernate 后插电唤醒：PASS，插着两块抓包网卡也能恢复
- S3 suspend 后插电唤醒：不支持，不要再按 S3 测
- MT7612U WiFi 网卡：按 USB modalias `v0E8Dp7612` 自动切 monitor，不依赖固定接口名

## 文件

| 文件 | 目标路径 | 权限 |
|---|---|---|
| `99-lid-ignore.conf` | `/etc/systemd/logind.conf.d/99-lid-ignore.conf` | 644 |
| `99-power-wakeup.rules` | `/etc/udev/rules.d/99-power-wakeup.rules` | 644 |
| `99-disable-wifi-powersave` | `/etc/NetworkManager/dispatcher.d/99-disable-wifi-powersave` | 755 |
| `98-wifi-monitor` | `/etc/NetworkManager/dispatcher.d/98-wifi-monitor` | 755 |
| `wifi-monitor.conf` | `/etc/NetworkManager/dispatcher.d/wifi-monitor.conf` | 644 |

## 恢复

```bash
./restore.sh <ssh-host>
```

默认 SSH host 为 `kali`。

```bash
./restore.sh kali
```

脚本会用 `scp -p` 上传，再用 `sudo install` 设置正确权限。

## 验证

```bash
ssh kali 'busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitch'
# s "ignore"

ssh kali 'cat /sys/class/power_supply/AC/power/wakeup'
# enabled
```

`98-wifi-monitor` 的匹配白名单在 `wifi-monitor.conf`，换网卡时在那里改 VID:PID
即可，不需要改脚本。未部署该配置文件时回退到内置默认 MT7612U（0e8d:7612）。
