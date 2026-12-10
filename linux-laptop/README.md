# Linux 笔记本休眠与抓包配套配置

适用于 systemd-logind + NetworkManager 的 Linux 笔记本，不是某个发行版或品牌专属。
来源是 2026-12-09 一台 Kali ThinkPad 上真机验证通过的 4 个配置文件；其中
S4 唤醒、合盖策略、WiFi 省电关闭对硬件无特殊要求，只有 `98-wifi-monitor`
按 USB VID/PID 识别 MT7612U 抓包网卡。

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

注意：配置来自一台 ThinkPad 的实测，S4 插电唤醒能力取决于具体硬件/BIOS，
换机器后请重新验证。`98-wifi-monitor` 只识别 MT7612U（0e8d:7612），
其它抓包网卡需按同样模式修改 modalias 匹配。
