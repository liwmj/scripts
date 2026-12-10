# scripts

可复用运维脚本集合。由原来的 `liwmj/scripts`（fork）和 `liwmj/deploy` 筛选融合而来。

目标：**只保留当前仍通用、可重复执行、无私有凭证的内容**。

## 收录原则

- 过时发行版初始化脚本不收：CentOS 6/8、Ubuntu 14/16 等已 EOL。
- 私有账号、私钥、个人邮箱、特定域名/容器名不收。
- 已被上游官方工具替代的遗留脚本不收：旧 DDNS、旧 Let's Encrypt、旧 nginx 升级脚本等。
- 二进制工具包、字体、过期 GeoIP 库不收。
- 保留的脚本必须能在新机器上按 README 独立使用。

## 目录

```text
ssl/             acme.sh + DNS-01 证书签发/部署/卸载
linux-laptop/    Linux 笔记本合盖不睡眠、S4 休眠唤醒与 WiFi 抓包配置
macos-backup/    macOS 开发环境备份 / 恢复（Intel↔ARM 换机迁移）
utils/           源自 fork、重写后通用的小工具（详见 utils/README.md）
nrf-dongle-kit/  nRF52840 Dongle 固件切换工具（Python 包，subtree 并入，含历史）
AUDIT.md         融合取舍明细
```

## 快速使用

```bash
# 签发并部署证书
sudo ./ssl/install-acme.sh \
  --email admin@example.com \
  --dns aliyun \
  --ali-key "$ALI_KEY" \
  --ali-secret "$ALI_SECRET" \
  --domain example.com \
  --domain api.example.com \
  --nginx-container my-nginx

# 卸载 acme.sh（保留已部署证书）
sudo ./ssl/uninstall-acme.sh

# 恢复笔记本休眠/抓包配置到指定 SSH 主机
./linux-laptop/restore.sh kali

# macOS 换机备份 / 恢复（详见 macos-backup/README.md）
./macos-backup/macos_backup_arm.sh ~/iCloud/
./macos-backup/macos_restore_arm2arm.sh dev_backup_xxx.tar.gz --dry-run

# 通用小工具（autoindex 链接提取、aria2 提交、批量归档等）
./utils/autoindex-links.sh https://example.com/downloads/

# nRF52840 Dongle 固件切换（在 scripts 仓库根目录）
pip install -e ./nrf-dongle-kit
nrf-dongle status
```

## 关于 nrf-dongle-kit

它是独立 Python 包，与 `linux-laptop/` 不重叠：后者管笔记本电源与 WiFi 网卡，
前者管外接 USB dongle 的 BLE/Zigbee/MicroPython 固件。以 `git subtree` 并入，
保留 `38cccba`/`a4763e4` 提交和 v0.3.0/v0.4.0 tag 语义；独立仓库与安装 URL
暂不改动，避免影响 Kali 上已安装的 v0.4.0。详见 `nrf-dongle-kit/README.md`。

## 注意

- 不要把 AccessKey、SecretKey、邮箱、域名等敏感信息写进仓库；用命令行参数或环境变量传入。
- `linux-laptop/` 是 systemd-logind + NetworkManager 的笔记本配置样板；S4 唤醒能力取决于硬件，复用时请重新验证。
## 仓库

- 地址：https://github.com/liwmj/scripts
- 克隆：`git clone git@github.com:liwmj/scripts.git`
- 本仓库为自有仓库，不再是 fork；默认分支 `main`。
- 融合取舍见 `AUDIT.md`。
